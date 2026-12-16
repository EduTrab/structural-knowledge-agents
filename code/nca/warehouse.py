"""Results warehouse: every run and every model found on disk, in a few tidy tables.

Discovery (no code change needed when a model is added):
  Part 2  data/results/runs/<set>_<model>/   with <arm>/r*/<iid>/<iid>.traj.json (arms A, L, B, C, C2)  (default set: main)
  Part 1  data/results/part1/<model>_part1/  with scores.json

Outputs in data/results/warehouse/ (each as .parquet and .csv):
  episodes   one row per (model, run, arm, repeat, instance): outcome, steps, tokens per phase
             (fix, localization, B extraction) and total, time, reasoning, churn, exact function
             F1, extra functions/files, localization metrics, manipulation check, suspicious-command
             flags, structure_given (B/C actually received structure), difficulty, repo
  arms       per (model, arm): summary means and full cost per episode, relative to arm A
  tests      per (model, family, metric, comparison): paired sign-flip tests; family "primary"
             = pre-registered resolve-rate tests (Holm over L-A, B-L, C-L, C-B), "secondary" =
             exploratory tests on churn, extra functions, exact function F1, total tokens
             (Holm within that family), "descriptive" = B-A, C-A (not corrected)
  power      per model: tasks always / never solved and informative tasks
  part1      per (model, benchmark, property): F1, accuracy, precision, recall, 95% CI, n

Usage: uv run python -m nca.warehouse [--set main]
"""
from __future__ import annotations

import argparse
import json
import random
from pathlib import Path

import pandas as pd

from nca.analyze_arms import (ARMS, PRIMARY, RES, DATA, collect, cost_table, paired_tests,
                              power_note, secondary_tests, summarize, task_means)
from nca.part1_score import edges, prf, read_jsonl

OUT = RES / "warehouse"
# PyCG micro-benchmark ground truth (Apache-2.0) for the programs we ran, extracted from
# data/ext/pycg/micro-benchmark/snippets/*/callgraph.json
PYCG_TRUTH = DATA / "selection" / "pycg_micro_truth.json"


def discover_runs(set_name: str) -> list[Path]:
    return sorted(d for d in (RES / "runs").glob(f"{set_name}_*")
                  if "." not in d.name  # runs set aside by `pipeline.sh reset` (name.<reason>-<ts>) are not pooled
                  and any(d.glob("[ALBC]*/r*/*/*.traj.json"))
                  and (RES / "eval" / f"{d.name}_A_r1" / "summary.json").exists())  # evaluated, not still running


def model_of(run_dir: Path, set_name: str) -> tuple[str, str]:
    """Short model name from the run name, full name from the run's arms_config.json."""
    cfg = run_dir / "arms_config.json"
    full = json.loads(cfg.read_text()).get("model", "") if cfg.exists() else ""
    return run_dir.name.removeprefix(f"{set_name}_"), full


def episodes(set_name: str) -> pd.DataFrame:
    tasks = pd.read_csv(DATA / "selection" / f"tasks_{set_name}.csv").set_index("instance_id")
    frames = []
    for run_dir in discover_runs(set_name):
        model, full = model_of(run_dir, set_name)
        df = collect(run_dir.name, set_name)
        df.insert(0, "model", model)
        df.insert(1, "model_full", full)
        df.insert(2, "run", run_dir.name)
        df["repo"] = df.instance_id.map(tasks.repo)
        df["difficulty"] = df.instance_id.map(tasks.difficulty)
        df["resolved"] = df.resolved.astype(float)  # NaN = no evaluation result
        # B/C only differ from L when the localized span had target functions; files larger than
        # the span limit, or an empty localization, leave the structure block empty.
        targets = df["targets"] if "targets" in df.columns else pd.Series(0, index=df.index)
        df["structure_given"] = (targets > 0).where(df.arm != "A")
        frames.append(df)
    return pd.concat(frames, ignore_index=True) if frames else pd.DataFrame()


def tests_table(ep: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    tests, power = [], []
    for (model, run), df in ep.groupby(["model", "run"]):
        tasks = task_means(df)
        for comp, t in paired_tests(tasks, "resolved").items():
            fam = "primary" if tuple(comp.split("-")) in PRIMARY else "descriptive"
            tests.append({"model": model, "run": run, "family": fam, "metric": "resolved", "comparison": comp,
                          **t})
        for metric, ts in secondary_tests(tasks).items():
            for comp, t in ts.items():
                tests.append({"model": model, "run": run, "family": "secondary", "metric": metric,
                              "comparison": comp, **{k.replace("p_holm_family", "p_holm"): v for k, v in t.items()}})
        power.append({"model": model, "run": run, **power_note(tasks)})
    return pd.DataFrame(tests), pd.DataFrame(power)


def arms_table(ep: pd.DataFrame) -> pd.DataFrame:
    rows = []
    for (model, run), df in ep.groupby(["model", "run"]):
        t = summarize(df).join(cost_table(df).drop(columns=["total_tokens", "steps"]))
        t = t.reindex([a for a in ARMS if a in t.index]).reset_index()
        rows.append(t.assign(model=model, run=run))
    out = pd.concat(rows, ignore_index=True)
    return out[["model", "run"] + [c for c in out if c not in ("model", "run")]]


def pycg_ci(run: Path, n_boot: int = 2000, seed: int = 0) -> dict:
    """Micro P/R/F1 of the call graph with a bootstrap CI over programs."""
    out = read_jsonl(run / "pycg_micro.jsonl")
    if not out:
        return {}
    gt = json.loads(PYCG_TRUTH.read_text())
    counts = []
    for o in out:
        truth = edges(gt[o["id"]])
        pred = edges(o["parsed"] or {})
        counts.append((len(truth & pred), len(pred - truth), len(truth - pred), pred == truth))
    rng = random.Random(seed)
    boot = sorted(prf(*[sum(c[i] for c in s) for i in range(3)])[2]
                  for s in ([rng.choice(counts) for _ in counts] for _ in range(n_boot)))
    p, r, f1 = prf(*[sum(c[i] for c in counts) for i in range(3)])
    return {"n": len(counts), "precision": p, "recall": r, "f1": f1,
            "accuracy": sum(c[3] for c in counts) / len(counts),  # exact call graph
            "f1_ci_low": boot[int(0.025 * n_boot)], "f1_ci_high": boot[int(0.975 * n_boot) - 1]}


def part1_table() -> pd.DataFrame:
    rows = []
    for run in sorted((RES / "part1").glob("*_part1")):
        if run.name.startswith("smoke") or not (run / "scores.json").exists():
            continue
        model = run.name.removesuffix("_part1")
        sc = json.loads((run / "scores.json").read_text())
        for prop, m in sc.get("core", {}).items():
            rows.append({"model": model, "benchmark": "CoRe Lite Python", "property": prop, "n": m["n"],
                         "f1": m["f1"], "f1_ci_low": m["f1_ci95"][0], "f1_ci_high": m["f1_ci95"][1],
                         "accuracy": m["accuracy"], "acc_ci_low": m["accuracy_ci95"][0],
                         "acc_ci_high": m["accuracy_ci95"][1], "precision": m["precision"],
                         "recall": m["recall"], "baseline_acc": m["majority_baseline_acc"],
                         "unparsed": m["unparsed"]})
        if pycg := pycg_ci(run):
            rows.append({"model": model, "benchmark": "PyCG micro", "property": "call graph",
                         "unparsed": sc.get("pycg", {}).get("unparsed"), **pycg})
            for cat, f1 in sc.get("pycg", {}).get("per_category_f1", {}).items():
                rows.append({"model": model, "benchmark": "PyCG micro", "property": f"call graph: {cat}", "f1": f1})
    return pd.DataFrame(rows)


def save(df: pd.DataFrame, name: str) -> None:
    df.to_parquet(OUT / f"{name}.parquet", index=False)
    df.to_csv(OUT / f"{name}.csv", index=False)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--set", default="main")
    a = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    ep = episodes(a.set)
    tests, power = tests_table(ep)
    arms = arms_table(ep)
    for df, name in [(ep, "episodes"), (arms, "arms"), (tests, "tests"), (power, "power"), (part1_table(), "part1")]:
        save(df, name)
        print(f"{name}: {len(df)} rows")
    pd.set_option("display.width", 200)
    print(arms[["model", "arm", "runs", "resolve_rate", "fix_tokens", "loc_tokens", "extract_tokens",
                "total_tokens", "total_vs_A"]].round(3).to_string(index=False))
    print(tests.round(4).to_string(index=False))
    print(power.to_string(index=False))


if __name__ == "__main__":
    main()
