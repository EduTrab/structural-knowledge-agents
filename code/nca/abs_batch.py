"""SWE-ABS re-grading of all finished runs, in two steps.

manifest: for every valid evaluation (data/results/eval/<run>_<arm>_r<r>, run = main_/oracle_/reserve_<model>, no set-aside names with a
  ".", no old main_qwen38, no smoke/pilot) that has no abs_<name> yet, write the preds of the
  ORIGINALLY RESOLVED instances only (the SWE-ABS rule ignores the others) to
  data/results/abs_preds/<name>.json and list it in data/results/abs_preds/manifest.tsv.
collect: grade every abs_<name> dir with nca.swe_abs.grade (--orig = the original eval, --gold =
  abs_gold) and write data/results/warehouse/abs.csv (one row per resolved episode).

Usage: uv run python -m nca.abs_batch manifest | collect
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "data" / "results"
EVAL = RES / "eval"
OUTP = RES / "abs_preds"
NAME = re.compile(r"^(main|oracle|reserve)_(.+)_(A|L|B|C|O|OC|OB)_r(\d)$")


def runs() -> list[tuple[str, str, str, str]]:
    out = []
    for d in sorted(EVAL.iterdir()):
        m = NAME.match(d.name)
        if not m or "." in d.name or not (d / "summary.json").exists():
            continue
        kind, model, arm, r = m.groups()
        if kind == "main" and model == "qwen38":
            continue  # the first Qwen3.8 run, superseded by main_qwen38_v2
        out.append((d.name, f"{kind}_{model}", arm, r))
    return out


def preds_path(run: str, arm: str, r: str) -> Path:
    return RES / "runs" / run / arm / f"r{r}" / "preds.json"


def manifest() -> None:
    OUTP.mkdir(parents=True, exist_ok=True)
    lines, total = [], 0
    for name, run, arm, r in runs():
        if (EVAL / f"abs_{name}" / "summary.json").exists():
            continue
        per = json.loads((EVAL / name / "summary.json").read_text())["per_instance"]
        ok = {i for i, v in per.items() if v.get("resolved")}
        preds = json.loads(preds_path(run, arm, r).read_text())
        sel = {i: p for i, p in preds.items() if i in ok}
        if len(sel) != len(ok):
            print(f"WARN {name}: {len(ok)} resolved but {len(sel)} preds")
        if not sel:
            continue
        (OUTP / f"{name}.json").write_text(json.dumps(sel))
        lines.append(f"abs_{name}\t{name}.json\t{len(sel)}")
        total += len(sel)
    (OUTP / "manifest.tsv").write_text("".join(l + "\n" for l in lines))
    print(f"{len(lines)} runs, {total} patches -> {OUTP / 'manifest.tsv'}")


def collect() -> None:
    from nca.swe_abs import grade
    gold = EVAL / "abs_gold"
    if not (gold / "abs_grade.json").exists():
        grade(gold, None)
    rows = []
    for name, run, arm, r in runs():
        d = EVAL / f"abs_{name}"
        if not (d / "summary.json").exists():
            continue
        s = grade(d, EVAL / name, gold_dir=gold)
        # reserve runs keep their prefix so they never merge with the main-task rows
        model = run if run.startswith("reserve_") else run.split("_", 1)[1]
        model = model.replace("qwen38_v2", "qwen38")
        for iid, v in s["per_instance"].items():
            rows.append({"model": model, "arm": arm, "repeat": int(r), "instance_id": iid,
                         "abs_error": v["abs_error"], "orig_error": v.get("orig_error"),
                         "abs_pass": v["abs_pass"], "abs_pass_vs_gold": v.get("abs_pass_vs_gold"),
                         "n_tests": v.get("n_tests")})
    df = pd.DataFrame(rows)
    df.to_csv(RES / "warehouse" / "abs.csv", index=False)
    ok = df[df.abs_error.isna() & df.orig_error.isna()]
    print(f"{len(df)} resolved episodes graded, {len(ok)} valid")
    with pd.option_context("display.width", 200):
        print(ok.groupby(["model", "arm"]).agg(resolved=("abs_pass", "size"), abs_pass=("abs_pass", "mean"),
                                                vs_gold=("abs_pass_vs_gold", "mean")).round(3).to_string())


if __name__ == "__main__":
    {"manifest": manifest, "collect": collect}[sys.argv[1]]()
