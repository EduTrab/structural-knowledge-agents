"""SWE-ABS: a stricter second evaluation of the same agent patches.

Source: HF dataset OpenAgentLab/SWE-Bench_Verified_ABS (Apache-2.0, 500 rows,
revision 79fc07a8, file data/test-00000-of-00001.parquet, sha256 12df02a4...),
downloaded to data/ext/swe_abs/. Paper: arXiv 2603.00520; code: github.com/OpenAgentEval/SWE-ABS.

What the dataset is (checked here, see data/results/swe_abs_prep.json):
- `test_patch` is a model-generated test patch, `original_test_patch` the SWE-bench one.
  All other fields equal SWE-bench Verified.
- FAIL_TO_PASS / PASS_TO_PASS are NOT updated: they are the original lists
  (identical to our v2 parquet for 498/500 rows; 2 rows have an older P2P version).
  Most ABS patches only ADD new test files, so these lists name tests the ABS
  eval script never runs.
- SWE-ABS does not grade with the lists. Its runner (swe-bench/swebench/runtest/
  run_evaluation_test.py) does: (1) keep only patches already resolved by the
  ORIGINAL SWE-bench tests; (2) run the standard SWE-bench eval script built from
  the ABS test_patch; (3) the patch passes if the parsed log is non-empty and every
  test status is PASSED / SKIPPED / OK (anything else, also XFAIL, is a failure).

What `prepare` builds: data/swebench_verified_abs.parquet, same rows and columns as
data/swebench_verified_v2.parquet, with test_patch, FAIL_TO_PASS, PASS_TO_PASS from
ABS and eval_script rebuilt for the ABS test patch (same template as the v2 scripts:
reset the patched test files, apply the patch, run test_cmd + test directives,
reset again; the template is verified by rebuilding all 500 v2 scripts byte-exact
from the original test patches). `image` is unchanged.

IMPORTANT: on this parquet, the `resolved` field written by cluster/evaluate.py is
NOT the SWE-ABS verdict (it checks the original lists, mostly absent from the log).
Use `grade` below, which applies the SWE-ABS rule to evaluate.py's test_output.txt.

Validation to run on the cluster BEFORE trusting it. eval.slurm hard-codes the v2
parquet; the smallest change is one line there:
    DATASET=${DATASET:-$BASE/data/swebench_verified_v2.parquet}  and  --dataset "$DATASET"
(sbatch exports the caller's environment). Then, from cluster/ on bre:
  0. rsync data/swebench_verified_abs.parquet to $BASE/data/ and create
     ids_abs.txt = ids_main.txt + ids_pilot.txt (35 ids) next to eval.slurm.
     export DATASET=$BASE/data/swebench_verified_abs.parquet
  1. Gold must pass under ABS (expected for nearly all tasks; SWE-ABS kept only
     tests the gold patch passes, but in Docker, not Apptainer):
       sbatch eval.slurm abs_gold  --gold  --ids ids_abs.txt
  2. Empty patch must fail (the ABS tests must detect the missing fix):
       sbatch eval.slurm abs_empty --empty --ids ids_abs.txt
     after pull_results.sh, locally:
       uv run python -m nca.swe_abs grade data/results/eval/abs_gold
       uv run python -m nca.swe_abs grade data/results/eval/abs_empty
     Expect abs_pass true for (almost) every gold run, false for every empty run.
     A task failing either check is excluded from the ABS analysis and reported.
     Watch: sphinx-doc__sphinx-11510 (pipeline junk dirs Gold/ and Mutated/, three
     conf.py with the same basename as pytest arguments), sympy__sympy-12419 (two
     test files with the same basename), and new test files at odd places
     (a.py, test_optics.py at the repo root; tests/ in pytest).
  3. Re-grade the existing Qwen patches (12 runs = 4 arms x 3 repeats):
       for arm in A L B C; do for r in 1 2 3; do
         sbatch eval.slurm abs_main_qwen38_${arm}_r$r \
             --preds $BASE/runs/main_qwen38/$arm/r$r/preds.json
       done; done
     then locally, per run:
       uv run python -m nca.swe_abs grade data/results/eval/abs_main_qwen38_A_r1 \
           --orig data/results/eval/main_qwen38_A_r1 [--gold data/results/eval/abs_gold]
     abs_resolved = original resolved AND abs_pass (the SWE-ABS definition);
     --gold adds a variant that ignores tests failing under gold too (environment
     robustness). Only instances whose original AND ABS evaluations have no
     infrastructure error count (n_valid).

Usage (local, no Docker):
  uv run python -m nca.swe_abs prepare      # builds the parquet + swe_abs_prep.json
  uv run python -m nca.swe_abs grade <abs_eval_dir> [--orig <orig_eval_dir>] [--gold <abs_gold_dir>]
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[2]
ABS_RAW = ROOT / "data/ext/swe_abs/test-00000-of-00001.parquet"
V2 = ROOT / "data/swebench_verified_v2.parquet"
OUT = ROOT / "data/swebench_verified_abs.parquet"
REPORT = ROOT / "data/results/swe_abs_prep.json"
SEL = ROOT / "data/selection"
RUNS = ROOT / "data/results/runs/main_qwen38"
SRC_CACHE = ROOT / "data/ext/swe_abs/base_files"

HEREDOC = "EOF_114329324912"
START, END = ": '>>>>> Start Test Output'", ": '>>>>> End Test Output'"
NON_TEST_EXTS = [".json", ".png", "csv", ".txt", ".md", ".jpg", ".jpeg", ".pkl", ".yml", ".yaml", ".toml"]
ROOT_TESTS_REPOS = {"django/django", "sphinx-doc/sphinx", "psf/requests", "pallets/flask", "pylint-dev/pylint"}
ABS_OK = {"OK", "PASSED", "SKIPPED"}  # SWE-ABS analyze_eval_status_map


# ---------------------------------------------------------------- eval script
def patch_files(patch: str) -> list[str]:
    """Files touched by a diff, in order (SWE-bench: `diff --git a/X b/Y` -> Y)."""
    return re.findall(r"^diff --git a/.* b/(.*)$", patch, re.M)


def test_directives(repo: str, patch: str, abs_rule: bool = False) -> list[str]:
    """SWE-bench get_test_directives (python repos). With abs_rule, SWE-ABS's variant
    (swe-bench/swebench/harness/test_spec/python.py): keep only .py files."""
    if abs_rule:
        ds = [d for d in patch_files(patch) if d.endswith(".py")]
    else:
        ds = [d for d in patch_files(patch) if not any(d.endswith(e) for e in NON_TEST_EXTS)]
    if repo == "django/django":
        out = []
        for d in ds:
            d = d[: -len(".py")] if d.endswith(".py") else d
            d = d[len("tests/"):] if d.startswith("tests/") else d
            out.append(d.replace("/", "."))
        ds = out
    return ds


def rebuild_eval_script(row: dict, old_patch: str, new_patch: str, abs_rule: bool = True) -> str:
    """Replace test files, patch body and directives in a v2 eval_script."""
    s = row["eval_script"]
    base = row["base_commit"]
    old_files, new_files = patch_files(old_patch), patch_files(new_patch)
    old_reset = f"git checkout {base} {' '.join(old_files)}"
    new_reset = f"git checkout {base} {' '.join(new_files)}"
    old_apply = f"git apply -v - <<'{HEREDOC}'\n{old_patch}\n{HEREDOC}"
    new_apply = f"git apply -v - <<'{HEREDOC}'\n{new_patch}\n{HEREDOC}"
    assert HEREDOC not in new_patch
    head, sep, tail = s.partition(f"{old_reset}\n{old_apply}\n")
    assert sep, f"{row['instance_id']}: unexpected eval_script shape"
    middle, sep1, tail = tail.partition(f"{START}\n")  # e.g. a pinned pip install
    assert sep1 and START not in tail, row["instance_id"]
    test_line, sep2, rest = tail.partition(f"\n{END}\n")
    assert sep2 and rest.strip() == old_reset, row["instance_id"]
    old_dirs = " ".join(test_directives(row["repo"], old_patch))
    if old_dirs:  # no directives (e.g. only .txt data files): the line is test_cmd alone
        assert test_line.endswith(" " + old_dirs), (row["instance_id"], test_line)
        test_cmd = test_line[: -len(old_dirs) - 1]
    else:
        test_cmd = test_line
    new_line = " ".join([test_cmd, *test_directives(row["repo"], new_patch, abs_rule)])
    return f"{head}{new_reset}\n{new_apply}\n{middle}{START}\n{new_line}\n{END}\n{new_reset}\n" + rest[len(old_reset) + 1:]


def load() -> tuple[pd.DataFrame, pd.DataFrame]:
    return pd.read_parquet(ABS_RAW).set_index("instance_id"), pd.read_parquet(V2)


def build(abs_df: pd.DataFrame, v2: pd.DataFrame) -> tuple[pd.DataFrame, dict]:
    # 1. the template must reproduce every v2 script from the original test patch
    mismatch = [r["instance_id"] for r in v2.to_dict("records")
                if rebuild_eval_script(r, r["test_patch"], r["test_patch"], abs_rule=False) != r["eval_script"]]
    assert not mismatch, mismatch
    rows = []
    for r in v2.to_dict("records"):
        a = abs_df.loc[r["instance_id"]]
        assert a["original_test_patch"] == r["test_patch"] and a["patch"] == r["patch"]
        new = dict(r)
        new["test_patch"] = a["test_patch"]
        new["eval_script"] = rebuild_eval_script(r, r["test_patch"], a["test_patch"])
        new["FAIL_TO_PASS"] = json.loads(a["FAIL_TO_PASS"])
        new["PASS_TO_PASS"] = json.loads(a["PASS_TO_PASS"])
        rows.append(new)
    out = pd.DataFrame(rows)[v2.columns]
    return out, {"template_reproduces_v2_scripts": f"{len(v2) - len(mismatch)}/{len(v2)}"}


# ---------------------------------------------------------------- local checks
def fetch_base(repo: str, commit: str, path: str) -> bytes | None:
    """File at the base commit (GitHub raw), cached; None if it does not exist."""
    f = SRC_CACHE / repo.replace("/", "__") / commit / path
    miss = f.with_name(f.name + ".missing")
    if f.exists():
        return f.read_bytes()
    if miss.exists():
        return None
    url = f"https://raw.githubusercontent.com/{repo}/{commit}/{path}"
    try:
        data = urllib.request.urlopen(url, timeout=30).read()
    except urllib.error.HTTPError as e:
        if e.code != 404:
            raise
        miss.parent.mkdir(parents=True, exist_ok=True)
        miss.touch()
        return None
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_bytes(data)
    return data


def git_apply_check(repo: str, commit: str, patch: str) -> tuple[bool, str]:
    """`git apply --check` of the test patch on the base-commit versions of its files."""
    with tempfile.TemporaryDirectory() as d:
        for p in patch_files(patch):
            data = fetch_base(repo, commit, p)
            if data is not None:
                (Path(d) / p).parent.mkdir(parents=True, exist_ok=True)
                (Path(d) / p).write_bytes(data)
        pf = Path(d) / ".abs_test.diff"
        pf.write_text(patch)
        r = subprocess.run(["git", "apply", "--check", "-v", pf.name], cwd=d,
                           capture_output=True, text=True)
        return r.returncode == 0, (r.stderr or r.stdout)[-500:]


def diff_stats(patch: str) -> dict:
    lines = patch.splitlines()
    return {"files": len(patch_files(patch)),
            "new_files": len(re.findall(r"^new file mode", patch, re.M)),
            "added": sum(l.startswith("+") and not l.startswith("+++") for l in lines),
            "removed": sum(l.startswith("-") and not l.startswith("---") for l in lines)}


def list_test_file(repo: str, test: str) -> str:
    if repo == "django/django":  # "test_x (module.Class)" -> module
        m = re.search(r"\(([\w.]+)\)", test)
        return m.group(1).rsplit(".", 1)[0] if m else test
    return test.split("::")[0]


def check(abs_df: pd.DataFrame, built: pd.DataFrame, v2: pd.DataFrame) -> dict:
    ids = {name: [l.strip() for l in (SEL / f"ids_{name}.txt").read_text().splitlines() if l.strip()]
           for name in ("main", "pilot")}
    b, o = built.set_index("instance_id"), v2.set_index("instance_id")
    preds = {}
    for p in sorted(RUNS.glob("*/r*/preds.json")):
        for iid, v in json.loads(p.read_text()).items():
            preds.setdefault(iid, []).append((f"{p.parts[-3]}/{p.parts[-2]}", v.get("model_patch") or ""))
    per = {}
    for group, lst in ids.items():
        for iid in lst:
            nb, ov = b.loc[iid], o.loc[iid]
            repo = nb["repo"]
            orig_dirs = test_directives(repo, ov["test_patch"])
            abs_dirs = test_directives(repo, nb["test_patch"], abs_rule=True)
            script = nb["eval_script"]
            ok, msg = git_apply_check(repo, nb["base_commit"], nb["test_patch"])
            listed = set(map(lambda t: list_test_file(repo, t), list(nb["FAIL_TO_PASS"])))
            run_mod = {d if repo != "django/django" else d for d in abs_dirs}
            f2p_run = sorted(f for f in listed if f in run_mod)
            abs_files = set(patch_files(nb["test_patch"]))
            touching = sorted({run for run, mp in preds.get(iid, []) if abs_files & set(patch_files(mp))})
            per[iid] = {
                "group": group, "repo": repo,
                "tests_differ": nb["test_patch"] != ov["test_patch"],
                "orig_diff": diff_stats(ov["test_patch"]), "abs_diff": diff_stats(nb["test_patch"]),
                "orig_test_files": patch_files(ov["test_patch"]), "abs_test_files": patch_files(nb["test_patch"]),
                "orig_directives": orig_dirs, "abs_directives": abs_dirs,
                "directives_changed": orig_dirs != abs_dirs,
                "abs_runs_original_test_files": sorted(set(orig_dirs) & set(abs_dirs)),
                "lists_equal_original": (sorted(nb["FAIL_TO_PASS"]) == sorted(ov["FAIL_TO_PASS"])
                                         and sorted(nb["PASS_TO_PASS"]) == sorted(ov["PASS_TO_PASS"])),
                "f2p_files_run_by_abs_script": f2p_run,
                "eval_script_has_abs_patch": f"\n{nb['test_patch']}\n{HEREDOC}" in script,
                "eval_script_has_no_original_patch": ov["test_patch"] not in script,
                "image_unchanged": nb["image"] == ov["image"],
                "abs_patch_applies_on_base": ok, "git_apply_msg": None if ok else msg,
                "qwen_patches_touching_abs_test_files": touching,
                "odd_paths": sorted(f for f in abs_files
                                    if f.startswith(("Gold/", "Mutated/")) or "/" not in f
                                    or f.split("/")[0] == "tests" and repo not in ROOT_TESTS_REPOS),
                "duplicate_basenames_in_directives": sorted(
                    {Path(x).name for x in abs_dirs if [Path(y).name for y in abs_dirs].count(Path(x).name) > 1}),
            }
    vals = list(per.values())
    n = len(vals)
    return {
        "n_tasks": n,
        "tests_differ": sum(v["tests_differ"] for v in vals),
        "directives_changed": sum(v["directives_changed"] for v in vals),
        "abs_only_new_files": sum(v["abs_diff"]["files"] == v["abs_diff"]["new_files"] for v in vals),
        "abs_runs_some_original_test_file": sum(bool(v["abs_runs_original_test_files"]) for v in vals),
        "f2p_tests_run_by_abs_script": sum(bool(v["f2p_files_run_by_abs_script"]) for v in vals),
        "lists_equal_original": sum(v["lists_equal_original"] for v in vals),
        "eval_script_ok": sum(v["eval_script_has_abs_patch"] and v["eval_script_has_no_original_patch"]
                              and v["image_unchanged"] for v in vals),
        "abs_patch_applies_on_base": sum(v["abs_patch_applies_on_base"] for v in vals),
        "abs_added_lines_median": sorted(v["abs_diff"]["added"] for v in vals)[n // 2],
        "orig_added_lines_median": sorted(v["orig_diff"]["added"] for v in vals)[n // 2],
        "tasks_with_odd_paths": {k: v["odd_paths"] for k, v in per.items() if v["odd_paths"]},
        "tasks_with_duplicate_basenames": {k: v["duplicate_basenames_in_directives"] for k, v in per.items()
                                           if v["duplicate_basenames_in_directives"]},
        "tasks_with_qwen_patch_touching_abs_files": sorted(k for k, v in per.items()
                                                          if v["qwen_patches_touching_abs_test_files"]),
        "per_task": per,
    }


def dataset_summary(abs_df: pd.DataFrame, v2: pd.DataFrame) -> dict:
    o = v2.set_index("instance_id")
    same = lambda col: int(sum(sorted(json.loads(abs_df.loc[i, col])) == sorted(o.loc[i, col]) for i in abs_df.index))
    only_new = sum(diff_stats(p)["files"] == diff_stats(p)["new_files"] for p in abs_df["test_patch"])
    return {"rows": len(abs_df), "columns": list(abs_df.reset_index().columns),
            "same_ids_as_v2": set(abs_df.index) == set(o.index),
            "test_patch_changed": int((abs_df["test_patch"] != abs_df["original_test_patch"]).sum()),
            "original_test_patch_equals_v2": int(sum(abs_df.loc[i, "original_test_patch"] == o.loc[i, "test_patch"]
                                                     for i in abs_df.index)),
            "abs_patch_only_adds_new_files": only_new,
            "FAIL_TO_PASS_equal_v2": same("FAIL_TO_PASS"), "PASS_TO_PASS_equal_v2": same("PASS_TO_PASS")}


# ---------------------------------------------------------------- grading
def grade(abs_dir: Path, orig_dir: Path | None, dataset: Path = OUT, gold_dir: Path | None = None) -> dict:
    """SWE-ABS rule on evaluate.py output. With gold_dir (the ABS gold run), also
    `abs_pass_vs_gold`: tests that fail under the gold patch too are ignored
    (robustness check for environment differences, e.g. Apptainer vs Docker)."""
    from swebench.harness.grading import get_logs_eval
    from swebench.harness.utils import make_test_spec
    inst = {r["instance_id"]: r for r in pd.read_parquet(dataset).to_dict("records")}
    gold_fail = {}
    if gold_dir is not None:
        g = json.loads((gold_dir / "abs_grade.json").read_text())["per_instance"]
        gold_fail = {k: set(v.get("failing_all", v["failing"])) for k, v in g.items() if not v["abs_error"]}
    res = {}
    for d in sorted(p for p in abs_dir.iterdir() if (p / "result.json").exists()):
        r = json.loads((d / "result.json").read_text())
        iid = d.name
        log = d / "test_output.txt"
        out = {"abs_error": r.get("error"), "abs_pass": False, "failing": []}
        if not r.get("error") and log.exists():
            sm, found = get_logs_eval(make_test_spec(inst[iid]), str(log))
            fail = sorted(t for t, s in sm.items() if s.upper() not in ABS_OK)
            out.update(abs_pass=bool(found and sm and not fail), n_tests=len(sm), failing=fail[:20],
                       failing_all=fail)
            if iid in gold_fail:
                out["abs_pass_vs_gold"] = bool(found and sm and not set(fail) - gold_fail[iid])
        if orig_dir is not None:
            o = orig_dir / iid / "result.json"
            oj = json.loads(o.read_text()) if o.exists() else {"error": "missing"}
            out["orig_error"] = oj.get("error")
            out["orig_resolved"] = bool(oj.get("resolved"))
            out["abs_resolved"] = out["orig_resolved"] and out["abs_pass"]
            if "abs_pass_vs_gold" in out:
                out["abs_resolved_vs_gold"] = out["orig_resolved"] and out["abs_pass_vs_gold"]
        res[iid] = out
    valid = [v for v in res.values() if not v["abs_error"] and not v.get("orig_error")]
    summary = {"n": len(res), "n_valid": len(valid), "abs_pass": sum(v["abs_pass"] for v in valid)}
    if gold_dir is not None:
        summary["abs_pass_vs_gold"] = sum(v.get("abs_pass_vs_gold", False) for v in valid)
    if orig_dir is not None:
        summary.update(orig_resolved=sum(v["orig_resolved"] for v in valid),
                       abs_resolved=sum(v["abs_resolved"] for v in valid))
    summary["per_instance"] = res
    (abs_dir / "abs_grade.json").write_text(json.dumps(summary, indent=2))
    return summary


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("prepare")
    g = sub.add_parser("grade")
    g.add_argument("abs_dir", type=Path)
    g.add_argument("--orig", type=Path, help="original (v2) eval dir of the same preds")
    g.add_argument("--gold", type=Path, help="ABS gold eval dir, already graded")
    args = ap.parse_args()
    if args.cmd == "prepare":
        abs_df, v2 = load()
        built, info = build(abs_df, v2)
        import pyarrow as pa
        import pyarrow.parquet as pq
        schema = pq.read_schema(V2).remove_metadata()  # same column types as v2
        pq.write_table(pa.Table.from_pandas(built, schema=schema, preserve_index=False), OUT)
        report = {"source": {"hf": "OpenAgentLab/SWE-Bench_Verified_ABS", "revision": "79fc07a8f4ce5e3720e069948073f5f910b7577b",
                             "sha256": "12df02a43cb624a88bbfadf25493f18b7daf551a5d6061d47109cd5b88bc6f97"},
                  "dataset": dataset_summary(abs_df, v2), "build": info,
                  "our_tasks": check(abs_df, built, v2)}
        REPORT.write_text(json.dumps(report, indent=2))
        print(json.dumps({k: v for k, v in report["our_tasks"].items() if k != "per_task"}, indent=2))
        print(json.dumps(report["dataset"], indent=2), info)
    else:
        s = grade(args.abs_dir, args.orig, gold_dir=args.gold)
        print(json.dumps({k: v for k, v in s.items() if k != "per_instance"}, indent=2))


if __name__ == "__main__":
    main()
