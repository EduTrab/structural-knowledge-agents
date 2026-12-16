"""Do the arm effects survive SWE-ABS? Per model: resolve rate per arm under the original tests and
under SWE-ABS (resolved AND abs_pass), and arm−A with a per-task paired sign-flip test (tasks are the
unit; repeats averaged within a task). Writes data/results/warehouse/abs_effects.csv.

Usage: uv run python -m nca.abs_effects
"""
from __future__ import annotations

from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "data" / "results"
RNG = np.random.default_rng(0)


def signflip(d: np.ndarray, n: int = 20000) -> float:
    d = d[d != 0]
    if len(d) == 0:
        return 1.0
    obs = abs(d.mean())
    s = RNG.choice([-1, 1], size=(n, len(d)))
    return float(((np.abs((s * d).mean(axis=1)) >= obs - 1e-12).sum() + 1) / (n + 1))


def main() -> None:
    ep = pd.read_csv(RES / "warehouse" / "episodes.csv", low_memory=False)
    ep = ep[ep.run != "main_qwen38"].copy()
    ep["model"] = ep.run.str.removeprefix("main_").replace({"qwen38_v2": "qwen38"})
    ep = ep[["model", "arm", "repeat", "instance_id", "resolved"]]
    from nca.oracle_analysis import outcomes
    orc = []
    for m in ep.model.unique():
        o = outcomes(f"oracle_{m}", ["O", "OC", "OB"])
        if not o.empty:
            o["model"] = m
            orc.append(o[["model", "arm", "repeat", "instance_id", "resolved"]])
    ep = pd.concat([ep, *orc])
    ep["resolved"] = ep.resolved.astype(float)
    ab = pd.read_csv(RES / "warehouse" / "abs.csv")[["model", "arm", "repeat", "instance_id", "abs_pass"]]
    df = ep.merge(ab, on=["model", "arm", "repeat", "instance_id"], how="left")
    graded = set(map(tuple, ab[["model", "arm", "repeat"]].drop_duplicates().to_numpy()))
    df = df[[(m, a, r) in graded for m, a, r in zip(df.model, df.arm, df.repeat)]]  # ungraded runs left out
    df["abs_resolved"] = (df.resolved == 1) & (df.abs_pass == True)  # noqa: E712
    rows = []
    for m, g in df.groupby("model"):
        t = g.groupby(["instance_id", "arm"])[["resolved", "abs_resolved"]].mean().unstack("arm")
        for arm in [a for a in ["L", "B", "C", "O", "OC", "OB"] if a in t["resolved"]]:
            row = {"model": m, "arm": arm}
            for col in ["resolved", "abs_resolved"]:
                x = t[col][[arm, "A"]].dropna()
                d = (x[arm] - x["A"]).to_numpy()
                row[f"A_{col}"] = round(float(x["A"].mean()), 3)
                row[f"arm_{col}"] = round(float(x[arm].mean()), 3)
                row[f"diff_{col}"] = round(float(d.mean()), 3)
                row[f"p_{col}"] = round(signflip(d), 3)
            row["tasks"] = len(t[["resolved"]].droplevel(0, axis=1)[[arm, "A"]].dropna())
            row["repeats"] = int(g[g.arm == arm].repeat.nunique())
            rows.append(row)
    out = pd.DataFrame(rows)
    out.to_csv(RES / "warehouse" / "abs_effects.csv", index=False)
    with pd.option_context("display.width", 220):
        print(out.to_string(index=False))


if __name__ == "__main__":
    main()
