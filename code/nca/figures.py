"""Report figures from the results warehouse (run nca.warehouse first).

  resolve_rate.png  per-task resolve rate per arm (grey paired lines) + mean with 95% bootstrap CI
  precision.png     churn, extra functions outside gold, exact function F1 per arm (mean, 95% CI)
  cost.png          mean tokens per episode per arm, stacked by phase (fix, localization, B extraction)
  part1.png         Part 1 F1 per property with 95% CI (CoRe by dependence type, PyCG call graph)

One panel row per model, so new models appear without code changes.
Usage: uv run --with matplotlib python -m nca.figures
"""
from __future__ import annotations

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd

from nca.analyze_arms import task_means
from nca.warehouse import OUT

FIG = OUT / "figures"
ARMS = ["A", "L", "B", "C", "D"]
ARM_LABEL = {"A": "A\nbaseline", "L": "L\nlocalize", "B": "B\n+LLM struct", "C": "C\n+tool struct",
             "C2": "C2\n+tool struct\n+dependences"}
COLOR = {"A": "#2a78d6", "L": "#eb6834", "B": "#1baf7a", "C": "#eda100", "C2": "#8a5cd1"}  # fixed categorical order
PHASE_COLOR = {"fix_tokens": "#2a78d6", "loc_tokens": "#eb6834", "extract_tokens": "#1baf7a"}
INK, MUTED, GRID = "#1f1f1d", "#6b6a64", "#e1e0d9"

plt.rcParams.update({"font.size": 9, "axes.edgecolor": "#c3c2b7", "axes.labelcolor": INK, "xtick.color": MUTED,
                     "ytick.color": MUTED, "axes.spines.top": False, "axes.spines.right": False,
                     "axes.grid": True, "axes.grid.axis": "y", "grid.color": GRID, "grid.linewidth": 0.6,
                     "axes.axisbelow": True, "savefig.dpi": 200, "savefig.bbox": "tight"})


def boot_ci(x, n: int = 5000, seed: int = 0) -> tuple[float, float]:
    """95% bootstrap CI of the mean over tasks (tasks are the independent unit)."""
    x = np.asarray(pd.Series(x).dropna(), float)
    if len(x) == 0:
        return np.nan, np.nan
    m = np.random.default_rng(seed).choice(x, (n, len(x))).mean(1)
    return tuple(np.percentile(m, [2.5, 97.5]))


def arms_of(df: pd.DataFrame) -> list[str]:
    return [a for a in ARMS if a in set(df.arm)]


def mean_ci_bars(ax, tasks: pd.DataFrame, metric: str, arms: list[str]) -> None:
    for i, a in enumerate(arms):
        v = tasks.loc[tasks.arm == a, metric]
        lo, hi = boot_ci(v)
        ax.errorbar(i, v.mean(), yerr=[[v.mean() - lo], [hi - v.mean()]], fmt="o", ms=7, color=COLOR[a],
                    ecolor=COLOR[a], elinewidth=2, capsize=0)
        ax.annotate(f"{v.mean():.2f}", (i, v.mean()), xytext=(8, 0), textcoords="offset points", va="center",
                    color=INK, fontsize=8)
    ax.set_xticks(range(len(arms)), [ARM_LABEL[a] for a in arms])
    ax.set_xlim(-0.5, len(arms) - 0.3)


def fig_resolve(ep: pd.DataFrame) -> None:
    models = sorted(ep.model.unique())
    fig, axes = plt.subplots(1, len(models), figsize=(4.2 * len(models), 3.6), squeeze=False)
    for ax, model in zip(axes[0], models):
        tasks = task_means(ep[ep.model == model])
        arms = arms_of(tasks)
        wide = tasks.pivot(index="instance_id", columns="arm", values="resolved")[arms]
        jitter = np.random.default_rng(1).uniform(-0.015, 0.015, len(wide))
        for (_, row), j in zip(wide.iterrows(), jitter):
            ax.plot(range(len(arms)), row.values + j, color="#c3c2b7", lw=0.7, alpha=0.6, zorder=1)
        mean_ci_bars(ax, tasks, "resolved", arms)
        ax.set_ylim(-0.05, 1.05)
        ax.set_ylabel("resolve rate (per task, 3 repeats)")
        ax.set_title(f"{model}: resolve rate per arm (n = {len(wide)} tasks)", loc="left", color=INK)
    fig.savefig(FIG / "resolve_rate.png")
    plt.close(fig)


def fig_precision(ep: pd.DataFrame) -> None:
    metrics = [("agent_churn", "lines changed (churn)"), ("extra_functions_exact", "extra functions (not in gold)"),
               ("func_exact_f1", "exact function F1 vs gold")]
    models = sorted(ep.model.unique())
    fig, axes = plt.subplots(len(models), 3, figsize=(12.5, 3.4 * len(models)), squeeze=False)
    for r, model in enumerate(models):
        tasks = task_means(ep[ep.model == model])
        for ax, (m, label) in zip(axes[r], metrics):
            mean_ci_bars(ax, tasks, m, arms_of(tasks))
            ax.set_title(f"{model}: {label}", loc="left", color=INK)
    fig.text(0.01, -0.02, "Mean over tasks with 95% bootstrap CI over tasks.", color=MUTED, fontsize=8)
    fig.tight_layout()
    fig.savefig(FIG / "precision.png")
    plt.close(fig)


def fig_cost(arms: pd.DataFrame) -> None:
    models = sorted(arms.model.unique())
    fig, axes = plt.subplots(1, len(models), figsize=(4.6 * len(models), 3.6), squeeze=False)
    for ax, model in zip(axes[0], models):
        t = arms[arms.model == model].set_index("arm").reindex(arms_of(arms[arms.model == model]))
        bottom = np.zeros(len(t))
        for col, label in [("fix_tokens", "fix phase"), ("loc_tokens", "localization"),
                           ("extract_tokens", "B extraction call")]:
            v = t[col].to_numpy() / 1e3
            ax.bar(range(len(t)), v, bottom=bottom, width=0.6, color=PHASE_COLOR[col], label=label,
                   edgecolor="white", linewidth=1)
            bottom += v
        for i, (tot, rel) in enumerate(zip(bottom, t.total_vs_A)):
            ax.annotate(f"{tot:.0f}k\n({rel:.2f}x A)", (i, tot), xytext=(0, 3), textcoords="offset points",
                        ha="center", va="bottom", fontsize=8, color=INK)
        ax.set_xticks(range(len(t)), [ARM_LABEL[a] for a in t.index])
        ax.set_ylim(0, bottom.max() * 1.25)
        ax.set_ylabel("mean tokens per episode (thousands)")
        ax.set_title(f"{model}: full cost per episode", loc="left", color=INK)
        ax.legend(frameon=False, fontsize=8, loc="upper right")
    fig.savefig(FIG / "cost.png")
    plt.close(fig)


def fig_part1(p1: pd.DataFrame) -> None:
    rows = p1[p1.f1_ci_low.notna()].copy()
    rows["label"] = np.where(rows.benchmark.str.startswith("CoRe"), "CoRe: " + rows.property, "PyCG: call graph")
    labels = list(dict.fromkeys(rows.label))
    models = sorted(rows.model.unique())
    w = 0.8 / len(models)
    fig, ax = plt.subplots(figsize=(6.5, 3.4))
    for k, model in enumerate(models):
        t = rows[rows.model == model].set_index("label").reindex(labels)
        x = np.arange(len(labels)) + (k - (len(models) - 1) / 2) * w
        color = list(COLOR.values())[k % 4]
        ax.errorbar(x, t.f1, yerr=[t.f1 - t.f1_ci_low, t.f1_ci_high - t.f1], fmt="o", ms=7, color=color,
                    elinewidth=2, capsize=0, label=model)
        for xi, f in zip(x, t.f1):
            ax.annotate(f"{f:.2f}", (xi, f), xytext=(8, 0), textcoords="offset points", va="center", fontsize=8)
    ax.set_xticks(range(len(labels)), [l.replace(": ", "\n") for l in labels])
    ax.set_ylim(0.5, 1.0)
    ax.set_ylabel("F1 (95% CI)")
    ax.set_title("Part 1: structural properties", loc="left", color=INK)
    if len(models) > 1:
        ax.legend(frameon=False, fontsize=8)
    else:
        ax.text(1, 1.02, models[0], transform=ax.transAxes, ha="right", color=MUTED, fontsize=8)
    fig.savefig(FIG / "part1.png")
    plt.close(fig)


def main() -> None:
    FIG.mkdir(parents=True, exist_ok=True)
    ep = pd.read_parquet(OUT / "episodes.parquet")
    fig_resolve(ep)
    fig_precision(ep)
    fig_cost(pd.read_parquet(OUT / "arms.parquet"))
    fig_part1(pd.read_parquet(OUT / "part1.parquet"))
    print("figures in", FIG)


if __name__ == "__main__":
    main()
