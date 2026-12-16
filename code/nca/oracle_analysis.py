"""Oracle localization (arms O and OC) against each model's main run (A, L, B, C).

Inputs (pulled by pipeline.sh pull):
  eval/main_<model>_<arm>_r<k>/<iid>/result.json     arms A, L, B, C
  eval/oracle_<model>_<arm>_r<k>/<iid>/result.json   arms O (gold locations), OC (gold + C structure),
                                                     OB (gold + B's LLM-extracted structure)

Per model: resolve rate per arm (mean over the available repeats, then over tasks), and paired
sign-flip tests on per-task resolve rates (tasks are the unit; repeats are averaged first):
  O-A    the most any localization can add (upper bound of localization)
  L-A    what our own localization adds
  O-L    what is left on the table by our localization
  OC-O   does structure help when the localization is perfect
  OC-C   structure on perfect vs on our localization
  OB-O   does the LLM-extracted structure (B's block) help when the localization is perfect
  OB-B   gold vs own localization, both with the LLM-extracted structure
  OB-A   gold localization + LLM structure vs no help (OB exists for 4 models only)
captured = (L-A)/(O-A): share of the localization headroom that our localization recovers
(only reported when O-A >= 0.05, i.e. real headroom). Exploratory: no multiplicity correction (pre-registered tests
are in analyze_arms).

Same evaluation rule as analyze_arms: a patch that does not apply is unresolved; any other
evaluation error is missing.

Usage: uv run python -m nca.oracle_analysis [--models qwen38 gemma4_12b ...]
Writes data/results/warehouse/oracle.csv and oracle.json and prints a table.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import pandas as pd

from nca.analyze_arms import MODEL_FAILURES, perm_test

RES = Path(__file__).resolve().parents[2] / "data" / "results"
MAIN_ARMS, ORACLE_ARMS = ["A", "L", "B", "C"], ["O", "OC", "OB"]
COMPARISONS = [("O", "A"), ("L", "A"), ("O", "L"), ("OC", "O"), ("OC", "C"),
               ("OB", "O"), ("OB", "B"), ("OB", "A")]
# the main run of each model; Qwen3.8's valid one is main_qwen38_v2 (main_qwen38 is the pilot design)
MAIN_RUN = {"qwen38": "main_qwen38_v2"}


def outcomes(run: str, arms: list[str]) -> pd.DataFrame:
    rows = []
    for arm in arms:
        for d in sorted((RES / "eval").glob(f"{run}_{arm}_r[0-9]")):
            rep = int(d.name.rsplit("_r", 1)[1])
            for res in d.glob("*/result.json"):
                r = json.loads(res.read_text())
                err = r.get("error")
                resolved = (None if err and err not in MODEL_FAILURES
                            else False if err else bool(r.get("resolved")))
                rows.append({"arm": arm, "repeat": rep, "instance_id": res.parent.name, "resolved": resolved})
    return pd.DataFrame(rows)


def model_table(model: str) -> dict | None:
    main = outcomes(MAIN_RUN.get(model, f"main_{model}"), MAIN_ARMS)
    orc = outcomes(f"oracle_{model}", ORACLE_ARMS)
    if main.empty or orc.empty:
        return None
    df = pd.concat([main, orc]).dropna(subset=["resolved"])
    df["resolved"] = df.resolved.astype(float)
    reps = df.groupby("arm").repeat.nunique().to_dict()
    tasks = df.groupby(["instance_id", "arm"]).resolved.mean().unstack()
    out = {"model": model, "repeats": reps, "n_tasks": int(tasks.dropna(how="all").shape[0])}
    for arm in MAIN_ARMS + ORACLE_ARMS:
        if arm in tasks:
            out[f"rate_{arm}"] = round(float(tasks[arm].mean()), 3)
    tests = {}
    for x, y in COMPARISONS:
        if x in tasks and y in tasks:
            pair = tasks[[x, y]].dropna()
            d = (pair[x] - pair[y]).tolist()
            tests[f"{x}-{y}"] = {"n_tasks": len(d), "diff": round(sum(d) / len(d), 3) if d else None,
                                 "p": round(perm_test(d), 4) if d else None}
    out["tests"] = tests
    oa, la = tests.get("O-A", {}).get("diff"), tests.get("L-A", {}).get("diff")
    # only meaningful with real headroom: at least 0.05 (3 of 60 episodes) between O and A
    out["captured"] = round(la / oa, 2) if oa is not None and oa >= 0.05 and la is not None else None
    return out


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--models", nargs="*")
    a = ap.parse_args()
    models = a.models or sorted({p.name.split("_", 1)[1].rsplit("_", 2)[0]
                                 for p in (RES / "eval").glob("oracle_*_O_r[0-9]")})
    results = [r for m in models if (r := model_table(m))]
    out = RES / "warehouse"
    out.mkdir(parents=True, exist_ok=True)
    (out / "oracle.json").write_text(json.dumps(results, indent=2))
    flat = [{k: v for k, v in r.items() if k not in ("tests", "repeats")}
            | {f"{c} diff": t["diff"] for c, t in r["tests"].items()}
            | {f"{c} p": t["p"] for c, t in r["tests"].items()}
            | {"repeats": " ".join(f"{k}:{v}" for k, v in sorted(r["repeats"].items()))} for r in results]
    table = pd.DataFrame(flat)
    table.to_csv(out / "oracle.csv", index=False)
    with pd.option_context("display.width", 200, "display.max_columns", 40):
        print(table.to_string(index=False))


if __name__ == "__main__":
    main()
