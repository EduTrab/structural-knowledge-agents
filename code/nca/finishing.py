"""Finishing analysis: who runs out of steps, where unfinished agents were working, and whether
structure helps among the episodes that finish.

1. outcomes   every grid + oracle episode (2,760): exit status (submitted / step limit / context limit),
              steps, seconds per step and wall time (from the per-step timestamps in the trajectory).
2. speed      per model: steps per episode, seconds per step, minutes per episode, steps to a resolved patch.
3. where      unfinished vs finished episodes of the same model: did the agent edit code, and did it edit a
              gold file? Edited files are read from the agent's shell commands (sed -i, redirections,
              Python scripts that write a file), so this is an approximation.
4. finished   resolve rate among submitted episodes per arm (conditional on finishing: descriptive only,
              because finishing can itself depend on the arm).
5. groups     resolve rate per arm by model size and family.
6. snapshots  the step-75 snapshots of the 150-step runs, scored with the official tests
              (data/results/eval/snap75_*), against the final outcome of the same episode.

Run: cd code && uv run python -m nca.finishing   (writes data/results/final/fin_*.csv and fin_summary.md)
"""
from __future__ import annotations

import json
import re

import numpy as np
import pandas as pd

from nca.report_data import OUT, RES, ROOT

MODELS = ["qwen38", "gemma4_31b", "devstral24b", "gptoss120b", "qwen35_9b", "gemma4_12b", "ministral8b"]
ARMS = ["A", "L", "B", "C", "O", "OC", "OB"]
SIZE = {"qwen38": "medium (24-31B)", "gemma4_31b": "medium (24-31B)", "devstral24b": "medium (24-31B)",
        "gptoss120b": "large (120B)", "qwen35_9b": "small (8-12B)", "gemma4_12b": "small (8-12B)",
        "ministral8b": "small (8-12B)"}
FAMILY = {"qwen38": "Qwen", "qwen35_9b": "Qwen", "gemma4_31b": "Gemma", "gemma4_12b": "Gemma",
          "devstral24b": "Mistral", "ministral8b": "Mistral", "gptoss120b": "OpenAI"}
EDIT = re.compile(r"sed\s+-i|>\s*[\w./-]+\.py|open\([^)]*['\"]w|write_text|str_replace|patch\s+-p")
PYPATH = re.compile(r"[\w.-]+(?:/[\w.-]+)+\.py")


def gold_files() -> dict[str, set[str]]:
    sw = pd.read_parquet(ROOT / "data/swebench_verified_v2.parquet")
    return {r.instance_id: set(re.findall(r"^diff --git a/(\S+)", r.patch, re.M)) for r in sw.itertuples()}


def outcomes() -> pd.DataFrame:
    gold = gold_files()
    rows = []
    for m in MODELS:
        for run in (f"main_{m}", f"oracle_{m}"):
            for f in (RES / "runs" / run).glob("*/r[12]/*/*.traj.json"):
                arm, rep, iid = f.parts[-4], int(f.parts[-3][1]), f.parts[-2]
                if arm not in ARMS:
                    continue
                t = json.loads(f.read_text())
                acts = [m_ for m_ in t["messages"] if m_["role"] == "assistant"]
                ts = [a["extra"]["timestamp"] for a in acts if a.get("extra", {}).get("timestamp")]
                cmds = [c["command"] if isinstance(c["command"], str) else " ".join(map(str, c["command"]))
                        for a in acts for c in a.get("extra", {}).get("actions", [])]
                edited = {re.sub(r"^(/?testbed/|\./)", "", p) for c in cmds if EDIT.search(c) for p in PYPATH.findall(c)}
                g = gold.get(iid, set())
                rows.append(dict(model=m, arm=arm, repeat=rep, instance_id=iid, exit=t["info"]["exit_status"],
                                 steps=t["info"]["model_stats"]["api_calls"],
                                 sec_step=float(np.median(np.diff(ts))) if len(ts) > 2 else np.nan,
                                 wall_min=(ts[-1] - ts[0]) / 60 if len(ts) > 1 else np.nan,
                                 edited_any=bool(edited), edited_gold=bool(edited & g)))
    d = pd.DataFrame(rows)
    fe = pd.read_parquet(OUT / "episodes.parquet")
    fe = fe[fe.variant == "grid"][["model", "arm", "repeat", "instance_id", "resolved"]]
    d = d.merge(fe, on=["model", "arm", "repeat", "instance_id"], how="inner")
    d["status"] = np.select([d.resolved == 1, d.exit == "Submitted", d.exit == "LimitsExceeded"],
                            ["resolved", "wrong patch", "step limit"], "context limit")
    return d


def speed(d: pd.DataFrame) -> pd.DataFrame:
    g = d[d.arm.isin(list("ALBC"))]
    s = g.groupby("model").agg(steps_median=("steps", "median"), sec_per_step=("sec_step", "median"),
                               min_per_episode=("wall_min", "median"))
    s["steps_to_resolved"] = g[g.resolved == 1].groupby("model").steps.median()
    s["min_to_resolved"] = g[g.resolved == 1].groupby("model").wall_min.median()
    return s.loc[MODELS]


def status_table(d: pd.DataFrame) -> pd.DataFrame:
    t = pd.crosstab([d.model, d.arm], d.status, normalize="index")
    t = t.reindex(columns=["resolved", "wrong patch", "step limit", "context limit"], fill_value=0)
    t["n"] = d.groupby(["model", "arm"]).size()
    return t


def where(d: pd.DataFrame) -> pd.DataFrame:
    g = d[d.arm.isin(list("ALBC"))]
    return g.groupby(["model", "status"]).agg(n=("resolved", "size"), edited_any=("edited_any", "mean"),
                                              edited_gold=("edited_gold", "mean"))


def finished(d: pd.DataFrame) -> pd.DataFrame:
    s = d[d.exit == "Submitted"]
    per = s.groupby(["model", "arm"]).resolved.agg(["size", "mean"]).unstack("arm")
    pooled = s.groupby("arm").resolved.agg(["size", "mean"]).T
    pooled.index = pd.MultiIndex.from_tuples([(c, "all models") for c in pooled.index])
    return per, s.groupby("arm").resolved.agg(n="size", resolved_if_submitted="mean").reindex(ARMS)


def finished_contrasts(d: pd.DataFrame, n_boot: int = 4000, seed: int = 0) -> pd.DataFrame:
    """Exploratory: arm contrasts among submitted episodes only, paired by model x task (cells where both
    arms submitted at least once), task-cluster bootstrap CI. Conditioning on finishing is post-treatment,
    so this describes the quality of finished patches, not the causal effect of the arm."""
    s = d[d.exit == "Submitted"]
    sub = d.assign(sub=(d.exit == "Submitted").astype(float)).groupby(["model", "instance_id", "arm"])["sub"].mean().unstack("arm")
    rows = []
    for a, b in [("L", "A"), ("B", "L"), ("C", "L"), ("O", "A"), ("OC", "O"), ("OB", "O")]:
        rng = np.random.default_rng(seed)
        x = s[s.arm.isin([a, b])].groupby(["model", "instance_id", "arm"]).resolved.mean().unstack("arm").dropna()
        diff = x[a] - x[b]
        by_task = {t: g.values for t, g in diff.groupby(level=1)}
        tasks = list(by_task)
        boot = [np.concatenate([by_task[t] for t in rng.choice(tasks, len(tasks))]).mean() for _ in range(n_boot)]
        rows.append(dict(contrast=f"{a}-{b}", cells=len(diff), diff_if_submitted=diff.mean(),
                         ci_lo=np.percentile(boot, 2.5), ci_hi=np.percentile(boot, 97.5),
                         submit_rate_diff=(sub[a] - sub[b]).mean()))
    return pd.DataFrame(rows)


def groups(d: pd.DataFrame) -> pd.DataFrame:
    d = d.assign(size=d.model.map(SIZE), family=d.model.map(FAMILY))
    out = []
    for col in ("size", "family"):
        t = d.groupby([col, "arm"]).resolved.mean().unstack("arm").reindex(columns=ARMS)
        t["models"] = d.groupby(col).model.nunique()
        t.index = [f"{col}: {i}" for i in t.index]
        out.append(t)
    return pd.concat(out)


def snapshots() -> pd.DataFrame:
    """Step-75 snapshots of the 150-step runs: passing at 75 vs final outcome of the same episode."""
    from nca.followups import budget_episodes
    b = budget_episodes()
    rows = []
    for f in (RES / "eval").glob("snap75_budget_*_s150_*_r*/summary.json"):
        name = f.parent.name.removeprefix("snap75_budget_")
        model, rest = name.split("_s150_")
        arm, rep = rest.split("_r")
        res = json.loads(f.read_text())
        for iid, r in res.get("per_instance", {}).items():
            if isinstance(r, dict) and "resolved" in r:
                rows.append(dict(model=model, arm=arm, repeat=int(rep), instance_id=iid, snap75_resolved=int(r["resolved"])))
    if not rows:
        return pd.DataFrame()
    s = pd.DataFrame(rows).merge(b, on=["model", "arm", "repeat", "instance_id"], how="left")
    return s


def main():
    d = outcomes()
    d.to_csv(OUT / "fin_episodes.csv", index=False)
    md = []

    def show(title, df):
        md.append(f"## {title}\n\n{df.round(3).to_markdown()}\n")
        return df

    show("Speed (grid arms A-C, medians)", speed(d)).to_csv(OUT / "fin_speed.csv")
    show("Outcome per model and arm (shares)", status_table(d)).to_csv(OUT / "fin_status.csv")
    show("Outcome per arm, all models", pd.crosstab(d.arm, d.status, normalize="index").reindex(ARMS))
    show("Where agents worked: edited code / edited a gold file, by outcome (grid arms A-C)", where(d)).to_csv(OUT / "fin_where.csv")
    per, pooled = finished(d)
    show("Resolved among submitted episodes, per arm (all models)", pooled).to_csv(OUT / "fin_finished.csv")
    show("Resolved among submitted episodes, per model and arm (n, share)", per)
    show("Arm contrasts among submitted episodes (exploratory, paired model x task, task bootstrap)",
         finished_contrasts(d).set_index("contrast")).to_csv(OUT / "fin_finished_contrasts.csv")
    show("Resolve rate per arm by size and family", groups(d)).to_csv(OUT / "fin_groups.csv")
    s = snapshots()
    if len(s):
        s.to_csv(OUT / "fin_snapshots.csv", index=False)
        t = s.groupby(["model", "arm"]).agg(episodes=("snap75_resolved", "size"), passing_at_75=("snap75_resolved", "mean"),
                                            resolved_by_150=("resolved", "mean"))
        show("Step-75 snapshots of episodes still running at step 75 (150-step runs)", t)
        md.append(f"Overall: {len(s)} episodes, passing at step 75 {s.snap75_resolved.mean():.3f}, "
                  f"resolved by step 150 {s.resolved.mean():.3f}; passing at 75 and resolved later "
                  f"{((s.snap75_resolved == 1) & (s.resolved == 1)).sum()}, passing at 75 but not resolved "
                  f"{((s.snap75_resolved == 1) & (s.resolved == 0)).sum()}.\n")
    (OUT / "fin_summary.md").write_text("\n".join(md))
    print("\n".join(md))


if __name__ == "__main__":
    main()
