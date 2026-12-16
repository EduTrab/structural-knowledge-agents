"""Benchmark the static dependence tool (dep_tool.py) on CoRe Lite Python "trace" items,
scored exactly like the LLMs (part1_score.binary_metrics, clustered bootstrap CI by function).

The tool reads only the prompt's code block, the function name / start line and the queried
(variable, line) pairs (fields src_transformed / dst_transformed); the label is used only for scoring.

Unanswerable items: when the queried variable does not occur at the queried line (CoRe contains a
few such instances, e.g. a misspelled name), the tool cannot map the question onto the program.
The main score answers these "no dependence" (a non-existent instance cannot depend on anything);
the strict score counts them as unanswered (answer None, like an unparsable LLM output).

Ablations (same items): loop_carried=False (no dependences through loop back edges) and
store_reads_base=True (a store a[i] = v also reads the old a).

Usage: python -I -c "import sys,runpy; sys.path.insert(0,'code'); runpy.run_module('nca.dep_on_core', run_name='__main__')"
"""
from __future__ import annotations

import argparse
import json
from collections import Counter
from pathlib import Path

from nca.dep_tool import analyze_snippet
from nca.part1_score import binary_metrics, clustered_ci

DATA = Path(__file__).resolve().parents[2] / "data"
VARIANTS = {"main": {}, "no_loop_carried": {"loop_carried": False}, "store_reads_base": {"store_reads_base": True}}


def core_items(core_dir: Path) -> list[dict]:
    """Same selection as cluster/part1.py: Lite ids, Python, category trace."""
    lite = json.loads((core_dir / "lite.json").read_text())
    ids = {i for t in lite for i in lite[t].get("Python", [])}
    out = []
    with (core_dir / "data.jsonl").open() as f:
        for line in f:
            d = json.loads(line)
            if d["task_id"] in ids and d["category"] == "trace":
                out.append(d)
    return out


def code_block(prompt: str) -> str:
    return prompt.split("[YOUR TURN]", 1)[1].split("```Python\n", 1)[1].split("```", 1)[0]


def answer(d: dict, cache: dict, opts: dict) -> tuple[bool | None, list | None, dict]:
    key = (d["pid"], d["sid"], d["funname"], d["start"])
    if key not in cache:
        cache[key] = analyze_snippet(code_block(d["prompt"]), d["funname"], d["start"], **opts)
    fa, info = cache[key]
    if fa is None:
        return None, None, info
    tt = d["task_id"].split("_")[0]
    s, t = d["src_transformed"], d["dst_transformed"]
    fa.last_trace = None
    if tt == "control":
        ans = fa.control(s["line"], t["line"])
    else:
        src, dst = (s["name"], s["line"]), (t["name"], t["line"])
        ans = fa.data(src, dst) if tt == "data" else fa.infoflow(src, dst)
    return ans, (fa.last_trace if ans else None), info


def scores(rows: list[dict], key: str) -> dict:
    res = {}
    for tt in ["data", "control", "infoflow", "all"]:
        sub = [{**r, "answer": r[key]} for r in rows if tt == "all" or r["task_type"] == tt]
        m = binary_metrics([(r["gt"], r["answer"]) for r in sub])
        m["f1_ci95"] = clustered_ci(sub, "f1")
        m["accuracy_ci95"] = clustered_ci(sub, "accuracy")
        m["n_functions"] = len({r["function"] for r in sub})
        res[tt] = m
    return res


def run(items: list[dict], opts: dict) -> tuple[list[dict], dict]:
    cache: dict = {}
    rows = []
    for d in items:
        ans, trace, info = answer(d, cache, opts)
        rows.append({"id": d["task_id"], "task_type": d["task_id"].split("_")[0],
                     "function": f"{d['pid']}_{d['sid']}_{d['funname']}",
                     "gt": str(d["groundtruth"]).lower() == "true",
                     "answer": False if ans is None and info["error"] is None else ans,
                     "answer_strict": ans, "trace": trace,
                     "error": info["error"], "py2_fixed_lines": info["py2_fixed_lines"]})
    return rows, {k: v[1] for k, v in cache.items()}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--core-dir", type=Path, default=DATA / "ext" / "core")
    ap.add_argument("--out", type=Path, default=DATA / "results" / "dep_on_core.json")
    a = ap.parse_args()
    items = core_items(a.core_dir)
    rows, fns = run(items, {})
    out = {"scores": scores(rows, "answer"), "scores_strict": scores(rows, "answer_strict"),
           "functions": {"n": len(fns), "parse_errors": sum(1 for v in fns.values() if v["error"]),
                         "py2_rewritten": sum(1 for v in fns.values() if v["py2_fixed_lines"])},
           "unanswered_by_type": dict(Counter(r["task_type"] for r in rows if r["answer_strict"] is None)),
           "ablations": {}}
    for name, opts in VARIANTS.items():
        if name == "main":
            continue
        vrows, _ = run(items, opts)
        out["ablations"][name] = {tt: {k: m[k] for k in ("accuracy", "precision", "recall", "f1")}
                                  for tt, m in scores(vrows, "answer").items()}
    out["items"] = rows
    a.out.write_text(json.dumps(out, indent=1))
    print(json.dumps({k: v for k, v in out.items() if k != "items"}, indent=1))


if __name__ == "__main__":
    main()
