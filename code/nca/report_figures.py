"""Report figures from data/results/final (run report_data, report_stats, report_explore first).

  fig1_effects.png     pooled arm contrasts with per-model points (reasoning vs not)
  fig2_variance.png    what explains whether an episode is resolved
  fig3_placebo.png     B/C/L differences between identical prompts vs delivered structure
  fig4_outcomes.png    outcome classes per model

  cd code && uv run python -m nca.report_figures
"""
from __future__ import annotations

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402

from nca.report_data import ORDER, OUT, REASONING  # noqa: E402

FIG = OUT / "figures"
TEXT, TEXT2, GRID, SURF = "#191919", "#666666", "#e6e6e6", "#ffffff"
BLUE, ORANGE, AQUA, YELLOW = "#257de0", "#f47230", "#00b894", "#f2a600"
NAMES = {"qwen38": "Qwen3.8-27B", "gemma4_31b": "Gemma-4-31B", "devstral24b": "Devstral-24B",
         "gptoss120b": "gpt-oss-120b", "qwen35_9b": "Qwen3.5-9B", "gemma4_12b": "Gemma-4-12B",
         "ministral8b": "Ministral-3-8B"}


def style(ax):
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.spines["bottom"].set_color(GRID)
    ax.tick_params(colors=TEXT2, length=0, labelsize=9)
    ax.grid(axis="x", color=GRID, lw=0.8)
    ax.set_axisbelow(True)


def fig_effects():
    eff = pd.read_csv(OUT / "p1_effects_per_model.csv")
    meta = pd.read_csv(OUT / "p1_meta.csv").set_index("contrast")
    rows = [("O-A", "gold location vs none"), ("L-A", "own localization vs none"), ("B-A", "+ LLM structure vs none"),
            ("C-A", "+ tool structure vs none"), ("B-L", "LLM structure on top of localization"),
            ("C-L", "tool structure on top of localization"), ("OC-O", "tool structure on top of gold location"),
            ("OB-O", "LLM structure on top of gold location")]
    fig, ax = plt.subplots(figsize=(8, 5), dpi=200)
    for i, (c, label) in enumerate(rows):
        y = len(rows) - 1 - i
        e = eff[eff.contrast == c]
        for _, r in e.iterrows():
            reas = r.model in REASONING
            ax.plot(r["diff"], y + (0.13 if reas else -0.13), "o", ms=5, mfc=BLUE if reas else ORANGE,
                    mec=SURF, mew=1, alpha=0.9, zorder=3)
        m = meta.loc[c]
        ax.plot([m.ci_lo, m.ci_hi], [y, y], color=TEXT, lw=2, solid_capstyle="round", zorder=4)
        ax.plot(m.pooled, y, "D", ms=7, color=TEXT, mec=SURF, mew=1.5, zorder=5)
        ax.text(0.33, y, f"{m.pooled:+.3f} [{m.ci_lo:+.2f}, {m.ci_hi:+.2f}]", va="center", fontsize=8, color=TEXT2)
        if i == 4:
            ax.axhline(y + 0.5, color=GRID, lw=1)
    ax.axvline(0, color=TEXT2, lw=1)
    ax.set_yticks(range(len(rows)))
    ax.set_yticklabels([r[1] for r in rows][::-1], fontsize=9, color=TEXT)
    ax.set_xlim(-0.35, 0.55)
    ax.set_xlabel("difference in resolve rate (paired by task)", color=TEXT2, fontsize=9)
    style(ax)
    ax.plot([], [], "o", color=BLUE, label="reasoning model")
    ax.plot([], [], "o", color=ORANGE, label="non-reasoning model")
    ax.plot([], [], "D", color=TEXT, label="pooled over 7 models, 95% CI")
    ax.legend(loc="upper center", bbox_to_anchor=(0.45, -0.13), ncol=3, frameon=False, fontsize=8, labelcolor=TEXT)
    ax.set_title("Structure on top of a location adds nothing", loc="left", fontsize=11, color=TEXT)
    fig.tight_layout()
    fig.savefig(FIG / "fig1_effects.png")


def fig_variance():
    v = pd.read_csv(OUT / "p5_variance.csv", index_col=0)["share"]
    lab = {"C(instance_id)": "which task", "Residual": "sampling noise (same everything)",
           "C(instance_id):C(model)": "task × model", "C(model)": "which model",
           "C(arm):C(instance_id)": "arm × task", "C(arm):C(model)": "arm × model", "C(arm)": "which arm"}
    v = v.rename(lab).sort_values()
    fig, ax = plt.subplots(figsize=(7, 3.2), dpi=200)
    colors = [BLUE if "arm" in k else "#b8b8b8" for k in v.index]
    ax.barh(v.index, v.values, color=colors, height=0.6)
    for i, (k, x) in enumerate(v.items()):
        ax.text(x + 0.005, i, f"{100 * x:.1f}%", va="center", fontsize=8, color=TEXT)
    style(ax)
    ax.set_xlabel("share of variance in resolved (1,680 grid episodes)", color=TEXT2, fontsize=9)
    ax.tick_params(axis="y", labelcolor=TEXT, labelsize=9)
    ax.set_title("The arm is a small lever next to task, model and noise", loc="left", fontsize=11, color=TEXT)
    fig.tight_layout()
    fig.savefig(FIG / "fig2_variance.png")


def fig_placebo():
    bd = pd.read_csv(OUT / "d_by_delivery.csv")
    x = bd[bd.contrast.isin(["B-L", "C-L", "C-B"]) & bd.stratum.isin(["empty", "given"])]
    fig, ax = plt.subplots(figsize=(7, 3), dpi=200)
    rng = np.random.default_rng(0)
    for j, (st, col, lab) in enumerate((("empty", "#9c9c9c", "identical prompts (placebo)"),
                                        ("given", BLUE, "structure delivered"))):
        s = x[x.stratum == st]
        ax.scatter(s["diff"], j + rng.uniform(-0.15, 0.15, len(s)), s=np.clip(s.n_tasks, 5, 30) * 3, color=col,
                   edgecolor=SURF, lw=1, zorder=3, label=lab)
        ax.text(0.40, j, f"{len(s)} comparisons, mean |diff| {s['diff'].abs().mean():.3f}", va="center",
                fontsize=8, color=TEXT2)
    ax.axvline(0, color=TEXT2, lw=1)
    ax.set_yticks([0, 1])
    ax.set_yticklabels(["identical prompts\n(L = B = C)", "structure\ndelivered"], fontsize=9, color=TEXT)
    ax.set_xlim(-0.35, 0.75)
    ax.set_ylim(-0.6, 1.6)
    ax.set_xlabel("per-model difference between arms B, C, L (point size = tasks)", color=TEXT2, fontsize=9)
    style(ax)
    ax.set_title("Arms with identical prompts differ by up to 21 points", loc="left", fontsize=11, color=TEXT)
    fig.tight_layout()
    fig.savefig(FIG / "fig3_placebo.png")


def fig_outcomes():
    f = pd.read_csv(OUT / "x14_failures_by_model.csv", index_col=0).reindex(ORDER)
    cols = {"resolved": BLUE, "right function, wrong fix": ORANGE, "right file, wrong function": AQUA,
            "wrong file": YELLOW, "no patch": "#c8c8c8"}
    fig, ax = plt.subplots(figsize=(8, 3.6), dpi=200)
    left = np.zeros(len(f))
    names = [NAMES[m] + ("" if m in REASONING else " *") for m in f.index]
    for c, col in cols.items():
        ax.barh(names, f[c], left=left, color=col, height=0.62, edgecolor=SURF, lw=2, label=c)
        for i, v in enumerate(f[c]):
            if v > 0.07:
                ax.text(left[i] + v / 2, i, f"{100 * v:.0f}%", ha="center", va="center", fontsize=7.5,
                        color=SURF if col == BLUE else TEXT)
        left += f[c].to_numpy()
    ax.invert_yaxis()
    ax.set_xlim(0, 1)
    style(ax)
    ax.grid(False)
    ax.tick_params(axis="y", labelcolor=TEXT)
    ax.set_xticks([])
    ax.legend(ncol=5, loc="upper center", bbox_to_anchor=(0.5, -0.03), frameon=False, fontsize=7.5, labelcolor=TEXT)
    ax.set_title("Agents rarely fail by editing the wrong file; they fail by not finishing",
                 loc="left", fontsize=11, color=TEXT)
    fig.text(0.01, 0.01, "* non-reasoning model. Grid arms A/L/B/C, 240 episodes per model.", fontsize=7, color=TEXT2)
    fig.tight_layout()
    fig.savefig(FIG / "fig4_outcomes.png")


def main():
    FIG.mkdir(parents=True, exist_ok=True)
    for f in (fig_effects, fig_variance, fig_placebo, fig_outcomes):
        f()
    print("figures in", FIG)


if __name__ == "__main__":
    main()
