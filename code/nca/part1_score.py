"""Score Part 1 outputs against ground truth (labels are read only here, never by the runner).

CoRe Lite Python ("trace" prompts): binary dependence answer vs CoRe groundtruth.
  accuracy, precision, recall, F1 per task type, majority-class baseline, and a 95% CI
  from a bootstrap clustered by function (CoRe Python has only 60 distinct functions,
  so items of the same function are not independent).
PyCG micro-benchmark: call-graph edges vs callgraph.json; precision, recall, F1 per program,
  micro-averaged per feature category; unparsable answers count as empty graphs.

Usage: uv run python -m nca.part1_score <part1_run_dir> [--core-dir ...] [--pycg-snippets ...]
"""
from __future__ import annotations

import argparse
import json
import random
from collections import defaultdict
from pathlib import Path

DATA = Path(__file__).resolve().parents[2] / "data"


def read_jsonl(p: Path) -> list[dict]:
    return [json.loads(l) for l in p.read_text().splitlines() if l.strip()] if p.exists() else []


def prf(tp: int, fp: int, fn: int) -> tuple[float, float, float]:
    p = tp / (tp + fp) if tp + fp else 0.0
    r = tp / (tp + fn) if tp + fn else 0.0
    return p, r, (2 * p * r / (p + r) if p + r else 0.0)


def binary_metrics(rows: list[tuple[bool, bool | None]]) -> dict:
    tp = sum(1 for g, a in rows if g and a is True)
    fp = sum(1 for g, a in rows if not g and a is True)
    fn = sum(1 for g, a in rows if g and a is not True)
    tn = sum(1 for g, a in rows if not g and a is False)
    p, r, f1 = prf(tp, fp, fn)
    n = len(rows)
    return {"n": n, "accuracy": (tp + tn) / n if n else 0.0, "precision": p, "recall": r, "f1": f1,
            "unparsed": sum(1 for _, a in rows if a is None),
            "majority_baseline_acc": max(sum(g for g, _ in rows), n - sum(g for g, _ in rows)) / n if n else 0.0}


def clustered_ci(items: list[dict], metric: str, n_boot: int = 2000, seed: int = 0) -> tuple[float, float]:
    by_fn = defaultdict(list)
    for it in items:
        by_fn[it["function"]].append((it["gt"], it["answer"]))
    fns = list(by_fn)
    rng = random.Random(seed)
    vals = []
    for _ in range(n_boot):
        rows = [r for f in (rng.choice(fns) for _ in fns) for r in by_fn[f]]
        vals.append(binary_metrics(rows)[metric])
    vals.sort()
    return vals[int(0.025 * n_boot)], vals[int(0.975 * n_boot) - 1]


def score_core(run: Path, core_dir: Path) -> dict:
    out = read_jsonl(run / "core_lite_python.jsonl")
    if not out:
        return {}
    want = {o["id"] for o in out}
    gt = {}
    with (core_dir / "data.jsonl").open() as f:
        for line in f:
            d = json.loads(line)
            if d["task_id"] in want and d["category"] == "trace":
                gt[d["task_id"]] = str(d["groundtruth"]).lower() == "true"
    items = [{"id": o["id"], "task_type": o["task_type"], "function": o["function"], "gt": gt[o["id"]],
              "answer": (o["parsed"] or {}).get("answer")} for o in out]
    res = {}
    for tt in ["data", "control", "infoflow", "all"]:
        sub = [i for i in items if tt == "all" or i["task_type"] == tt]
        if not sub:
            continue
        m = binary_metrics([(i["gt"], i["answer"]) for i in sub])
        m["f1_ci95"] = clustered_ci(sub, "f1")
        m["accuracy_ci95"] = clustered_ci(sub, "accuracy")
        m["n_functions"] = len({i["function"] for i in sub})
        res[tt] = m
    return res


def edges(g: dict) -> set[tuple[str, str]]:
    return {(k, v) for k, vs in g.items() for v in vs}


def score_pycg(run: Path, snippets: Path) -> dict:
    out = read_jsonl(run / "pycg_micro.jsonl")
    if not out:
        return {}
    per_cat = defaultdict(lambda: [0, 0, 0])
    per_prog, exact = [], 0
    for o in out:
        truth = edges(json.loads((snippets / o["id"] / "callgraph.json").read_text()))
        pred = edges(o["parsed"] or {})
        tp, fp, fn = len(truth & pred), len(pred - truth), len(truth - pred)
        cat = o["id"].split("/")[0]
        for i, v in enumerate((tp, fp, fn)):
            per_cat[cat][i] += v
        p, r, f1 = prf(tp, fp, fn)
        exact += pred == truth
        per_prog.append({"id": o["id"], "precision": p, "recall": r, "f1": f1, "parsed": o["parsed"] is not None})
    tot = [sum(c[i] for c in per_cat.values()) for i in range(3)]
    p, r, f1 = prf(*tot)
    return {
        "n": len(out), "unparsed": sum(not x["parsed"] for x in per_prog), "exact_match": exact / len(out),
        "micro": {"precision": p, "recall": r, "f1": f1},
        "macro_f1": sum(x["f1"] for x in per_prog) / len(per_prog),
        "per_category_f1": {c: round(prf(*v)[2], 3) for c, v in sorted(per_cat.items())},
    }


def reasoning_stats(run: Path) -> dict:
    res = {}
    for name in ["core_lite_python.jsonl", "pycg_micro.jsonl"]:
        out = read_jsonl(run / name)
        if out:
            r = [len((o["responses"][-1].get("reasoning_content") or "")) for o in out]
            toks = [((o["responses"][-1].get("usage") or {}).get("completion_tokens") or 0) for o in out]
            trunc = sum(o["responses"][-1].get("finish_reason") == "length" for o in out)
            res[name] = {"mean_reasoning_chars": sum(r) / len(r), "mean_completion_tokens": sum(toks) / len(toks),
                         "truncated_by_max_tokens": trunc, "retries": sum(len(o["responses"]) - 1 for o in out)}
    return res


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("run", type=Path)
    ap.add_argument("--core-dir", type=Path, default=DATA / "ext" / "core")
    ap.add_argument("--pycg-snippets", type=Path, default=DATA / "ext" / "pycg" / "micro-benchmark" / "snippets")
    a = ap.parse_args()
    res = {"core": score_core(a.run, a.core_dir), "pycg": score_pycg(a.run, a.pycg_snippets),
           "reasoning": reasoning_stats(a.run)}
    (a.run / "scores.json").write_text(json.dumps(res, indent=2))
    print(json.dumps(res, indent=2))


if __name__ == "__main__":
    main()
