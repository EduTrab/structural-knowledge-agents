"""The two follow-up tests run after the main grid (14 Dec; predictions in docs/decision_log.md, 13 Dec).

1. Thinking off. Gemma-4-31B again with its thinking phase switched off (run main_gemma4_31b_nothink,
   oracle_gemma4_31b_nothink, part1 gemma4_31b_nothink_part1), compared with the thinking run:
   - Part 2: resolve rates per arm, L-A and O-A in each mode, and the change (interaction).
   - Part 1: CoRe accuracy per property, paired by item (exact McNemar), and PyCG F1.
2. Step budget. Gemma-4-12B, Qwen3.5-9B and Devstral ran arms A and O with 150 instead of 75 fix steps
   on the 11 tasks of data/selection/ids_budget.txt (runs budget_<model>_s150). Compared with the same
   tasks at 75 steps (main_<model> arm A, oracle_<model> arm O): gain per arm and gain(O) - gain(A).

Unit of analysis: the task. Repeats are averaged per task first; differences get a 95% percentile
bootstrap CI over tasks (4,000 resamples, fixed seed). Same evaluation rule as oracle_analysis:
a patch that does not apply is unresolved, any other evaluation error is missing.

Usage: cd code && uv run python -m nca.followups
Writes data/results/warehouse/followups_*.csv and prints the tables used in the report.
"""
from __future__ import annotations

import json

import numpy as np
import pandas as pd
from scipy.stats import binomtest

from nca.oracle_analysis import RES, outcomes
from nca.report_explore import core_items

LIMIT_EXITS = ["LimitsExceeded", "ContextWindowExceededError"]
BUDGET_MODELS = ["gemma4_12b", "qwen35_9b", "devstral24b"]
OUT = RES / "warehouse"


def boot_ci(d: np.ndarray, n: int = 4000, seed: int = 0) -> tuple[float, float, float]:
    """Mean of d and its 95% percentile bootstrap CI (resampling the entries of d)."""
    d = np.asarray(d, dtype=float)
    d = d[~np.isnan(d)]
    rng = np.random.default_rng(seed)
    means = rng.choice(d, (n, len(d))).mean(axis=1)
    lo, hi = np.percentile(means, [2.5, 97.5])
    return d.mean(), lo, hi


def task_rates(df: pd.DataFrame, by: list[str]) -> pd.DataFrame:
    """Resolve rate per task (mean over repeats), arms as columns."""
    df = df.dropna(subset=["resolved"]).assign(resolved=lambda x: x.resolved.astype(float))
    return df.groupby(by + ["instance_id", "arm"]).resolved.mean().unstack()


def fmt(m: float, lo: float, hi: float) -> str:
    return f"{m:+.3f} [{lo:+.2f}, {hi:+.2f}]"


# ---------------------------------------------------------------- 1. thinking off

def thinking_part2() -> pd.DataFrame:
    rates, rows = {}, []
    for mode, model in [("on", "gemma4_31b"), ("off", "gemma4_31b_nothink")]:
        df = pd.concat([outcomes(f"main_{model}", list("ALBC")), outcomes(f"oracle_{model}", ["O"])])
        reps = df.groupby("arm").repeat.nunique().to_dict()
        rates[mode] = t = task_rates(df, [])
        row = {"mode": mode, **{f"rate_{a}": t[a].mean() for a in "ALBCO"},
               **{f"repeats_{a}": reps.get(a) for a in "ALBCO"}}
        for a, b in [("L", "A"), ("O", "A"), ("B", "L"), ("C", "L")]:
            row[f"{a}-{b}"], row[f"{a}-{b} lo"], row[f"{a}-{b} hi"] = boot_ci(t[a] - t[b])
        rows.append(row)
    change = {"mode": "change (off - on)"}
    for a, b in [("L", "A"), ("O", "A")]:
        d = (rates["off"][a] - rates["off"][b]) - (rates["on"][a] - rates["on"][b])
        change[f"{a}-{b}"], change[f"{a}-{b} lo"], change[f"{a}-{b} hi"] = boot_ci(d)
    return pd.DataFrame(rows + [change])


def thinking_reasoning_dose() -> pd.DataFrame:
    """Reasoning characters per episode in the agent: the switch reduces reasoning, it does not remove it."""
    e = pd.read_parquet(OUT / "episodes.parquet")
    e = e[e.run.isin(["main_gemma4_31b", "main_gemma4_31b_nothink"])]
    return (e.groupby(["run", "arm"])
            .agg(resolved=("resolved", "mean"), submitted=("exit_status", lambda s: (s == "Submitted").mean()),
                 median_reasoning_chars=("reasoning_chars", "median"), median_steps=("steps", "median"))
            .reset_index())


def thinking_part1() -> pd.DataFrame:
    on, off = (core_items(r).set_index("id") for r in ("gemma4_31b_part1", "gemma4_31b_nothink_part1"))
    ids = on.index.intersection(off.index)
    on, off = on.loc[ids], off.loc[ids]
    rows = []
    for prop in ["all"] + sorted(on.prop.unique()):
        m = on.prop.notna() if prop == "all" else on.prop == prop
        a, b = on.correct[m], off.correct[m]
        on_only, off_only = int(((a == 1) & (b == 0)).sum()), int(((a == 0) & (b == 1)).sum())
        p = binomtest(on_only, on_only + off_only).pvalue if on_only + off_only else 1.0
        rows.append(dict(property=prop, n=len(a), acc_on=a.mean(), acc_off=b.mean(), right_only_on=on_only,
                         right_only_off=off_only, mcnemar_p=p, median_reasoning_on=on.reasoning_chars[m].median(),
                         median_reasoning_off=off.reasoning_chars[m].median()))
    w = pd.read_parquet(OUT / "part1.parquet")
    pycg = w[(w.benchmark == "PyCG micro") & (w.property == "call graph")].set_index("model").f1
    rows.append(dict(property="PyCG call-graph F1", acc_on=pycg["gemma4_31b"], acc_off=pycg["gemma4_31b_nothink"]))
    return pd.DataFrame(rows)


# ---------------------------------------------------------------- 2. step budget

def budget_episodes() -> pd.DataFrame:
    """150-step episodes with their outcome, steps used and exit status."""
    parts = []
    for model in BUDGET_MODELS:
        run = f"budget_{model}_s150"
        df = outcomes(run, ["A", "O"]).dropna(subset=["resolved"]).assign(model=model)
        steps, exits = [], []
        for r in df.itertuples():
            traj = RES / "runs" / run / r.arm / f"r{r.repeat}" / r.instance_id / f"{r.instance_id}.traj.json"
            info = json.loads(traj.read_text()).get("info", {})
            steps.append(info.get("model_stats", {}).get("api_calls"))
            exits.append(info.get("exit_status"))
        parts.append(df.assign(steps=steps, exit_status=exits))
    b = pd.concat(parts, ignore_index=True)
    b["resolved"] = b.resolved.astype(bool)
    b["resolved_by_75"] = b.resolved & (b.steps <= 75)
    b["hit_limit"] = b.exit_status.isin(LIMIT_EXITS)
    return b


def baseline_75(ids: list[str]) -> pd.DataFrame:
    """The same tasks in the 75-step grid: arm A from the main run, arm O from the oracle run."""
    parts = [pd.concat([outcomes(f"main_{m}", ["A"]), outcomes(f"oracle_{m}", ["O"])]).assign(model=m)
             for m in BUDGET_MODELS]
    g = pd.concat(parts, ignore_index=True)
    return g[g.instance_id.isin(ids)]


def budget_tables() -> tuple[pd.DataFrame, pd.DataFrame]:
    ids = [s for s in (RES.parents[0] / "selection" / "ids_budget.txt").read_text().split() if s]
    b, g = budget_episodes(), baseline_75(ids)
    per_run = (b.groupby(["model", "arm", "repeat"])
               .agg(n=("resolved", "size"), resolved=("resolved", "mean"),
                    resolved_by_75=("resolved_by_75", "mean"), hit_limit=("hit_limit", "mean"))
               .reset_index())
    grid = (g.dropna(subset=["resolved"]).assign(resolved=lambda x: x.resolved.astype(float))
            .groupby(["model", "arm"]).resolved.agg(["size", "mean"])
            .rename(columns={"size": "n", "mean": "resolved"}).reset_index().assign(repeat="75-step grid"))
    per_run = pd.concat([per_run, grid], ignore_index=True)

    t150, t75 = task_rates(b, ["model"]), task_rates(g, ["model"])
    gain = t150 - t75
    rows = [dict(contrast="resolve A at 75 / 150", value=f"{t75.A.mean():.2f} / {t150.A.mean():.2f}"),
            dict(contrast="resolve O at 75 / 150", value=f"{t75.O.mean():.2f} / {t150.O.mean():.2f}"),
            dict(contrast="gain(O) - gain(A)  [pre-registered: within +-.10]", value=fmt(*boot_ci(gain.O - gain.A))),
            dict(contrast="O - A at 150 steps", value=fmt(*boot_ci(t150.O - t150.A))),
            dict(contrast="O - A at 75 steps", value=fmt(*boot_ci(t75.O - t75.A)))]
    for m in BUDGET_MODELS:
        rows.append(dict(contrast=f"{m}: gain A / gain O", value=f"{gain.loc[m].A.mean():+.2f} / {gain.loc[m].O.mean():+.2f}"))
    return per_run, pd.DataFrame(rows)


def main() -> None:
    pd.set_option("display.width", 200)
    tables = {"thinking_part2": thinking_part2(), "thinking_dose": thinking_reasoning_dose(),
              "thinking_part1": thinking_part1()}
    tables["budget_runs"], tables["budget_effects"] = budget_tables()
    for name, t in tables.items():
        t.to_csv(OUT / f"followups_{name}.csv", index=False)
        print(f"\n=== {name}\n{t.round(3).to_string(index=False)}")


if __name__ == "__main__":
    main()
