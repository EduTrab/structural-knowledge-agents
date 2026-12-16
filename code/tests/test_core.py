"""Fast checks of the pure functions every result depends on (no cluster, no network).
Run: cd code && uv run pytest -q"""
import importlib
import sys
import json
import types
from pathlib import Path

import pandas as pd
import pytest

from nca import analyze_arms, dep_tool, manual_sheet, part1_score, patch_metrics, structure

ROOT = Path(__file__).resolve().parents[2]

PATCH = """diff --git a/m.py b/m.py
--- a/m.py
+++ b/m.py
@@ -1,4 +1,4 @@
 def f(x):
-    return x + 1
+    return x + 2
 def g():
     return f(1)
"""


def test_patch_stats_and_changed_lines():
    s = patch_metrics.patch_stats(PATCH)
    assert (s["added"], s["removed"], s["n_files"]) == (1, 1, 1)
    assert patch_metrics.changed_old_lines(PATCH) == {"m.py": [2]}


def test_localization_scores():
    r = patch_metrics.localization_scores(["a", "b"], ["b"])
    assert r["precision"] == 0.5 and r["recall"] == 1.0 and r["hit@1"] == 0.0 and r["hit@3"] == 1.0


def test_structure_extract_and_enclosing():
    src = "class A:\n    def m(self, x):\n        self.v = len(x)\n        return helper(x)\n\ndef helper(y):\n    z = y\n    return z\n"
    info = structure.extract_file(src, "p.py")
    m = next(f for f in info["functions"] if f["id"] == "p.py::A.m")
    assert set(m["calls"]) == {"len", "helper"} and m["writes"] == ["self.v"] and m["params"] == ["self", "x"]
    assert structure.enclosing_functions(src, "p.py", [3, 7]) == ["p.py::A.m", "p.py::helper"]


def test_apply_callees():
    items = [{"id": "p.py::f", "calls": [], "called_by": []}]
    structure.apply_callees(items, {"p.py::f": {"p.py::g"}, "p.py::h": {"p.py::f"}})
    assert items[0]["calls"] == ["p.py::g"] and items[0]["called_by"] == ["p.py::h"]


def test_binary_metrics():
    m = part1_score.binary_metrics([(True, True), (False, True), (True, None), (False, False)])
    assert m["n"] == 4 and m["unparsed"] == 1 and m["precision"] == 0.5 and m["recall"] == 0.5


def _df(rows):
    return pd.DataFrame(rows, columns=["instance_id", "repeat", "arm", "resolved"])


def test_missing_evaluation_drops_whole_block_not_one_arm():
    df = _df([("t1", 1, "A", True), ("t1", 1, "L", None),   # block t1/r1 incomplete -> dropped
              ("t1", 2, "A", False), ("t1", 2, "L", True),
              ("t2", 1, "A", True), ("t2", 1, "L", True)])
    blocks = analyze_arms.complete_blocks(df)
    assert set(map(tuple, blocks[["instance_id", "repeat"]].drop_duplicates().values)) == {("t1", 2), ("t2", 1)}
    cov = analyze_arms.coverage(df)
    assert cov["missing_evaluations"] == 1 and cov["complete_blocks"] == 2 and cov["blocks"] == 3


def test_holm_is_monotone_and_capped():
    h = analyze_arms.holm({"a": 0.01, "b": 0.04, "c": 0.5})
    assert h["a"] <= h["b"] <= h["c"] <= 1.0 and h["a"] == pytest.approx(0.03)


def test_manual_sheet_name_normalization():
    assert manual_sheet._set("numpy.array; p.py::Cls.meth") == {"array", "meth"}
    assert manual_sheet._set("-") == set()


@pytest.fixture(scope="module")
def arms():
    """Import cluster/arms.py with its heavy dependencies stubbed (pure functions only)."""
    names = ["litellm", "yaml", "minisweagent", "minisweagent.agents", "minisweagent.agents.default",
             "minisweagent.config", "minisweagent.models", "minisweagent.environments",
             "minisweagent.environments.singularity", "minisweagent.run", "minisweagent.run.benchmarks",
             "minisweagent.run.benchmarks.swebench"]
    saved = {n: sys.modules.get(n) for n in names}
    for n in names:
        sys.modules[n] = types.ModuleType(n)
    sys.modules["minisweagent.agents.default"].DefaultAgent = object
    sys.modules["minisweagent.environments.singularity"].SingularityEnvironment = object
    sys.modules["minisweagent.config"].builtin_config_dir = Path(".")
    sys.modules["minisweagent.models"].get_model = None
    sys.modules["minisweagent.environments"].get_environment = None
    sw = sys.modules["minisweagent.run.benchmarks.swebench"]
    sw.get_swebench_docker_image_name = lambda i: "docker.io/swebench/x:latest"
    sw.update_preds_file = None
    sys.modules["structure"] = structure
    sys.modules["dep_tool"] = dep_tool
    sys.path.insert(0, str(ROOT / "cluster"))
    mod = importlib.import_module("arms")
    yield mod
    sys.path.pop(0)
    for n, m in saved.items():
        if m is None:
            sys.modules.pop(n, None)
        else:
            sys.modules[n] = m


def test_parse_json_obj(arms):
    assert arms.parse_json_obj('x {"a": [1]} y', dict) == {"a": [1]}
    assert arms.parse_json_obj("no json here", list) is None


def test_reduce_source_keeps_relevant_and_parses(arms):
    src = "import os\n\nclass K:\n    def __init__(self):\n        pass\n    def target(self):\n        return 1\n    def other(self):\n        return 2\n\ndef unrelated():\n    return 3\n"
    out = arms.reduce_source(src, {"target"})
    assert "def target" in out and "def __init__" in out and "def other" not in out and "unrelated" not in out
    compile(out, "x", "exec")


def test_render_empty_structure_gives_no_block(arms):
    assert arms.render_structure([], 8000) == ("", False)
    text, trunc = arms.render_structure([{"id": "p.py::f", "params": ["x"], "calls": ["g"], "called_by": [], "writes": []}], 8000)
    assert "p.py::f(x)" in text and "calls: g" in text and not trunc


def test_circuit_breaker(arms):
    b = arms.CircuitBreaker()
    for _ in range(10):
        b.record("Submitted", "ok")
    for _ in range(4):
        b.record("CalledProcessError", "x")
    assert not b.tripped           # 4 failures: below the minimum
    b.record("CalledProcessError", "x")
    assert b.tripped               # 5 failures and >= 20% of 15 units


def test_command_output_is_capped(arms):
    big = {"output": "a" * 600_000 + "b" * (arms.MAX_OUTPUT), "returncode": 0}
    out = arms.cap_output(big)["output"]
    assert len(out) < arms.MAX_OUTPUT + 100 and out.startswith("a") and out.endswith("b")
    small = {"output": "ok", "returncode": 0}
    assert arms.cap_output(small)["output"] == "ok"


def test_c2_context_reuses_saved_localization(arms, tmp_path, monkeypatch):
    """C2 = saved C items + dependences of the same functions; empty localization -> no block."""
    src = "def f(a, b):\n    x = a + 1\n    if b:\n        y = x\n    else:\n        y = 0\n    return y\n\ndef g():\n    return f(1, 2)\n"
    class Env:
        def cleanup(self):
            pass
    monkeypatch.setattr(arms, "get_sb_environment", lambda cfg, inst: Env())
    monkeypatch.setattr(arms, "read_span", lambda env, files, n, mode, names: {f: src for f in files})
    args = types.SimpleNamespace(span_chars=60000, span_mode="functions", struct_chars=8000)
    loc = {"files": ["m.py"], "functions": ["m.py::f"]}
    index = arms.ast_index({"m.py": src})
    targets = arms.match_targets(index, loc["functions"])
    (tmp_path / "loc.json").write_text(json.dumps(loc))
    (tmp_path / "span.json").write_text(json.dumps({"files": ["m.py"], "targets": targets}))
    (tmp_path / "struct_C.json").write_text(json.dumps({"items": arms.ast_structure(index, targets)}))
    ctx, trunc = arms.c2_context(args, {}, {}, tmp_path)
    assert "m.py::f(a, b)" in ctx and "called by: m.py::g" in ctx and not trunc
    assert "y <- a, b, x" in ctx and ctx.endswith("</localization>")
    assert json.loads((tmp_path / "struct_C2.json").read_text())["same_span_as_C"]
    (tmp_path / "loc.json").write_text(json.dumps({"files": [], "functions": []}))
    ctx2, _ = arms.c2_context(args, {}, {}, tmp_path)
    assert "Structure of" not in ctx2 and "Data and control" not in ctx2


def test_render_dependences_skips_empty(arms):
    assert arms.render_dependences([{"id": "m.py::f", "flows": {}}], 8000) == ("", False)


def test_contam_score_mentions_and_hits():
    from nca import contam_score
    import pandas as pd
    gold = pd.DataFrame({"instance_id": ["t1", "t2"], "gold_files": ['["pkg/util/formats.py"]', '["a/b.py"]']}).set_index("instance_id")
    issues = pd.Series({"t1": "pkg.util.formats.get_format breaks", "t2": "something fails"})
    recs = [{"id": "t1", "parsed": ["pkg/util/formats.py"]}, {"id": "t2", "parsed": ["x.py", "./a/b.py"]}]
    df = contam_score.score(recs, gold, issues).set_index("instance_id")
    assert df.loc["t1", "mentioned"] and df.loc["t1", "hit1"]
    assert not df.loc["t2", "mentioned"] and not df.loc["t2", "hit1"] and df.loc["t2", "hit3"]
    s = contam_score.summary(df.reset_index())
    assert s["issue_does_not_mention_file"]["n"] == 1 and s["unparsed"] == 0


def test_parse_patch_ignores_stray_lines_after_hunk():
    from nca.patch_metrics import parse_patch
    patch = ("--- a/m.py\n+++ b/m.py\n@@ -1,2 +1,2 @@\n x = 1\n-y = 2\n+y = 3\n"
             "junk\n+stray\n@@ -10,1 +10,2 @@\n z = 0\n+w = 1\n")
    (f,) = parse_patch(patch)
    assert (len(f), f.added, f.removed) == (2, 2, 1)


# ---------------------------------------------------------------- report statistics
def test_report_parse_name_variants():
    from nca.report_data import parse_name
    assert parse_name("main_gemma4_12b_B_r2") == ("main", "gemma4_12b", "B", 2, "grid")
    assert parse_name("main_qwen38_v2_A_r1") == ("main", "qwen38", "A", 1, "grid")
    assert parse_name("main_qwen38_A_r3") == ("main", "qwen38", "A", 3, "v1")
    assert parse_name("main_qwen35_9b_L_r1.default-sampling-20261202T181455")[4] == "default-sampling"
    assert parse_name("oracle_gptoss120b_OB_r1") == ("oracle", "gptoss120b", "OB", 1, "grid")
    assert parse_name("abs_gold") is None


def test_report_meta_homogeneous_and_heterogeneous():
    import pandas as pd
    from nca.report_stats import meta
    same = pd.DataFrame(dict(contrast="B-A", diff=[0.1, 0.1, 0.1], se=[0.05, 0.05, 0.05]))
    r = meta(same).iloc[0]
    assert abs(r.pooled - 0.1) < 1e-12 and r.tau == 0 and r.I2 == 0
    het = pd.DataFrame(dict(contrast="B-A", diff=[-0.3, 0.0, 0.3], se=[0.02, 0.02, 0.02]))
    r = meta(het).iloc[0]
    assert abs(r.pooled) < 1e-12 and r.tau > 0.2 and r.I2 > 0.9 and r.Q_p < 1e-6


def test_report_signflip_p():
    import numpy as np
    from nca.report_stats import signflip_p
    assert signflip_p(np.zeros(10)) == 1.0
    assert signflip_p(np.ones(12)) < 0.001  # 12 tasks all +1: only the observed sign pattern is as extreme
    assert signflip_p(np.array([1.0, -1.0] * 6)) > 0.9


def test_report_failure_class():
    import pandas as pd
    from nca.report_explore import failure_class
    row = lambda **k: pd.Series(dict(dict(resolved=0, agent_churn=5, file_overlap=1.0, func_exact_f1=0.5), **k))
    assert failure_class(row(resolved=1)) == "resolved"
    assert failure_class(row(agent_churn=0)) == "no patch"
    assert failure_class(row(file_overlap=0.0)) == "wrong file"
    assert failure_class(row(func_exact_f1=0.0)) == "right file, wrong function"
    assert failure_class(row()) == "right function, wrong fix"


def test_report_block_items():
    from nca.report_data import block_items
    b = "- f.py::g(x)\n    calls: helper_one, len, os.path.join\n    called by: f.py::Caller.run_all\n    writes: self.cache, x"
    it = block_items(b)
    assert it["calls"] == {"helper_one"}  # len and join are generic, too short or not identifiers
    assert it["called_by"] == {"run_all"} and it["writes"] == {"cache"}
