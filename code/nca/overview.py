"""Cross-model overview: one row per model with Part 1, Part 2 (A/L/B/C), oracle (O/OC) and agent
behaviour, plus a first look at RQ3 (does Part 1 accuracy go with repair success or structure gain?).

Inputs: data/results/warehouse/{episodes,part1}.csv (nca.warehouse) and oracle.json (nca.oracle_analysis).
Outputs: data/results/warehouse/overview.csv, overview.md, and figures/rq3_*.png.
Qwen3.8's grid run is main_qwen38_v2 (main_qwen38 is the pilot design and is left out).

Usage: uv run python -m nca.overview
"""
from __future__ import annotations

import json
from pathlib import Path

import pandas as pd

RES = Path(__file__).resolve().parents[2] / "data" / "results" / "warehouse"
ARMS = ["A", "L", "B", "C"]


def spearman(x: pd.Series, y: pd.Series) -> float | None:
    d = pd.concat([x, y], axis=1).dropna()
    return round(float(d.iloc[:, 0].rank().corr(d.iloc[:, 1].rank())), 2) if len(d) >= 3 else None


def build() -> pd.DataFrame:
    ep = pd.read_csv(RES / "episodes.csv", low_memory=False)
    ep = ep[ep.run != "main_qwen38"]
    ep["model"] = ep.run.str.removeprefix("main_").replace({"qwen38_v2": "qwen38"})
    p1 = pd.read_csv(RES / "part1.csv")
    p1 = p1[p1.model.isin(ep.model.unique())]
    oracle = {r["model"]: r for r in json.loads((RES / "oracle.json").read_text())} if (RES / "oracle.json").exists() else {}
    rows = []
    for model, df in ep.groupby("model"):
        row = {"model": model, "episodes": len(df)}
        core = p1[(p1.model == model) & (p1.benchmark == "CoRe Lite Python")].set_index("property")
        pycg = p1[(p1.model == model) & (p1.benchmark == "PyCG micro") & (p1.property == "call graph")]
        row["core_acc"] = round(float(core.loc["all", "accuracy"]), 3) if "all" in core.index else None
        row["core_infoflow"] = round(float(core.loc["infoflow", "accuracy"]), 3) if "infoflow" in core.index else None
        row["pycg_f1"] = round(float(pycg.f1.iloc[0]), 3) if len(pycg) else None
        for arm in ARMS:
            a = df[df.arm == arm]
            row[arm] = round(float(a.resolved.mean()), 3) if len(a) else None
        if model in oracle:
            row["O"], row["OC"], row["OB"] = (oracle[model].get(f"rate_{k}") for k in ("O", "OC", "OB"))
        row["best_structure_gain"] = round(max(row[a] for a in ("B", "C")) - row["A"], 3)
        row["loc_gain"] = round(row["L"] - row["A"], 3)
        row["oracle_headroom"] = round(row["O"] - row["A"], 3) if row.get("O") is not None else None
        row["submit_rate_A"] = round(float((df[df.arm == "A"].exit_status == "Submitted").mean()), 3)
        row["mean_steps_A"] = round(float(df[df.arm == "A"].steps.mean()), 1)
        row["format_error_rate"] = round(float(df.format_errors.sum() / max(df.steps.sum(), 1)), 3)
        lbc = df[df.arm.isin(["L", "B", "C"])]
        row["loc_hit1"] = round(float(lbc.loc_file_hit1.mean()), 3) if "loc_file_hit1" in lbc and lbc.loc_file_hit1.notna().any() else None
        rows.append(row)
    return pd.DataFrame(rows).sort_values("A", ascending=False)


def main() -> None:
    t = build()
    t.to_csv(RES / "overview.csv", index=False)
    rq3 = {
        "core_acc vs A (repair)": spearman(t.core_acc, t.A),
        "pycg_f1 vs A": spearman(t.pycg_f1, t.A),
        "core_acc vs best structure gain": spearman(t.core_acc, t.best_structure_gain),
        "submit_rate_A vs A": spearman(t.submit_rate_A, t.A),
        "loc_hit1 vs oracle headroom": spearman(t.loc_hit1, t.oracle_headroom),
    }
    md = ["| " + " | ".join(t.columns) + " |", "|" + "---|" * len(t.columns)]
    md += ["| " + " | ".join("" if pd.isna(v) else str(v) for v in r) + " |" for r in t.itertuples(index=False)]
    lines = ["# Cross-model overview", "", *md, "",
             f"## RQ3, first look (Spearman across {len(t)} models; descriptive, not a test)", ""]
    lines += [f"- {k}: {v}" for k, v in rq3.items()]
    (RES / "overview.md").write_text("\n".join(lines) + "\n")
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, axes = plt.subplots(1, 3, figsize=(13, 4))
        for ax, (x, y, xl, yl) in zip(axes, [("core_acc", "A", "Part 1 CoRe accuracy", "resolve rate, A"),
                                             ("submit_rate_A", "A", "share of A episodes that submit", "resolve rate, A"),
                                             ("core_acc", "best_structure_gain", "Part 1 CoRe accuracy",
                                              "best of B/C minus A")]):
            ax.scatter(t[x], t[y])
            for _, r in t.iterrows():
                ax.annotate(r.model, (r[x], r[y]), fontsize=8, xytext=(3, 3), textcoords="offset points")
            ax.set_xlabel(xl)
            ax.set_ylabel(yl)
            ax.axhline(0, lw=0.5, color="grey") if y == "best_structure_gain" else None
        fig.tight_layout()
        (RES / "figures").mkdir(exist_ok=True)
        fig.savefig(RES / "figures" / "rq3_overview.png", dpi=150)
    except ImportError:
        pass
    with pd.option_context("display.width", 220, "display.max_columns", 30):
        print(t.to_string(index=False))
    print(json.dumps(rq3, indent=1))


if __name__ == "__main__":
    main()
