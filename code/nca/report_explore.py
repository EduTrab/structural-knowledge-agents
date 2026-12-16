"""Report exploration (X): is the arm informative about *which* tasks get solved, where could structure
matter, what does it cost, does extraction quality matter, how do agents behave, and do patches look
memorized? Exploratory; no multiplicity correction unless stated.

  X1 nested logistic (IRT-style) models, cross-validated     X6 rescued/lost tasks vs a permutation null
  X2 exchangeability of arms in held-out prediction          X7 action mix and behaviour clusters
  X3 Jaccard similarity of solved-task sets                  X8 repeat-to-repeat stability
  X4 task-feature moderators (gold-code structure, issue)    X9 B extraction accuracy vs resolution
  X5 cost (tokens) and pass@2 of A                           X10 agent vs gold added lines (memorization)

  cd code && uv run python -m nca.report_explore
"""
from __future__ import annotations

import difflib
import itertools
import re

import numpy as np
import pandas as pd
from scipy import stats

from nca.report_data import ORDER, OUT, RES, ROOT, grid_only

GRID = ["A", "L", "B", "C"]
ALL = ["A", "L", "B", "C", "O", "OC", "OB"]


def grid(m, arms=ALL):
    g = m[m.set.isin(["main", "oracle"]) & (m.variant == "grid") & m.arm.isin(arms)].dropna(subset=["resolved"])
    return g


# ---------------------------------------------------------------- X2: exchangeability of arms
def logloss(y, p):
    p = np.clip(p, 1e-3, 1 - 1e-3)
    return float(-(y * np.log(p) + (1 - y) * np.log(1 - p)).mean())


def exchangeability(m) -> pd.DataFrame:
    """Predict the repeat-2 outcome of (model, arm, task) from:
      same   = repeat 1 of the same arm (one draw of the same configuration),
      other  = mean over the other arms of the same model (both repeats; several draws),
      other1 = one random episode of another arm (a single draw, same size as `same`),
      task   = task mean over all other models (no model info).
    If arms change which tasks are solved, `same` must beat `other1`."""
    RNG = np.random.default_rng(102)
    g = grid(m)
    piv = g.pivot_table(index=["model", "instance_id"], columns=["arm", "repeat"], values="resolved")
    rows = []
    for mo in g.model.unique():
        pm = piv.loc[mo]
        arms = sorted({a for a, _ in pm.columns if (a, 1) in pm and (a, 2) in pm and pm[(a, 1)].notna().any()})
        for a in arms:
            y = pm[(a, 2)]
            same = pm[(a, 1)]
            others = [c for c in pm.columns if c[0] != a]
            other = pm[others].mean(axis=1)
            draw = pm[others].apply(lambda r: RNG.choice(r.dropna().to_numpy()) if r.notna().any() else np.nan, axis=1)
            task = g[(g.model != mo)].groupby("instance_id").resolved.mean().reindex(pm.index)
            ok = y.notna() & same.notna() & other.notna()
            k = 0.5  # add-k smoothing for single draws
            rows.append(dict(model=mo, arm=a, n=int(ok.sum()),
                             same=logloss(y[ok], (same[ok] + k * 0.5) / (1 + k)),
                             other1=logloss(y[ok], (draw[ok] + k * 0.5) / (1 + k)),
                             other_mean=logloss(y[ok], (other[ok] * len(others) + k * 0.5) / (len(others) + k)),
                             task_only=logloss(y[ok], task[ok]),
                             acc_same=float((y[ok] == same[ok]).mean()),
                             acc_other1=float((y[ok] == draw[ok]).mean())))
    return pd.DataFrame(rows)


# ---------------------------------------------------------------- X1: Rasch / IRT with DIF
def fit_logistic(X_idx: list[np.ndarray], sizes: list[int], y: np.ndarray, l2: list[float], iters=3000, lr=0.05):
    """Additive logistic model: logit p = b0 + sum_k beta_k[idx_k]; L2 per block; full-batch Adam."""
    params = [np.zeros(s) for s in sizes]
    b0 = 0.0
    mo = [np.zeros(s) for s in sizes]
    ve = [np.zeros(s) for s in sizes]
    m0 = v0 = 0.0
    for t in range(1, iters + 1):
        z = b0 + sum(p[i] for p, i in zip(params, X_idx))
        pr = 1 / (1 + np.exp(-z))
        r = pr - y
        g0 = r.mean()
        m0 = .9 * m0 + .1 * g0; v0 = .999 * v0 + .001 * g0 * g0
        b0 -= lr * (m0 / (1 - .9 ** t)) / (np.sqrt(v0 / (1 - .999 ** t)) + 1e-8)
        for k, (p, i) in enumerate(zip(params, X_idx)):
            g = np.bincount(i, weights=r, minlength=len(p)) / len(y) + l2[k] * p
            mo[k] = .9 * mo[k] + .1 * g; ve[k] = .999 * ve[k] + .001 * g * g
            p -= lr * (mo[k] / (1 - .9 ** t)) / (np.sqrt(ve[k] / (1 - .999 ** t)) + 1e-8)
    return b0, params


def irt_cv(m, folds=5, repeats=3) -> pd.DataFrame:
    """Held-out log loss of nested additive models on episodes (grid arms, main tasks):
    M0 task+model, M1 +arm, M2 +arm:model, M3 +task:model, M4 +task:arm, M5 +task:arm:model."""
    RNG = np.random.default_rng(104)
    g = grid(m, GRID).reset_index(drop=True)
    def code(cols):
        key = g[cols].astype(str).agg("|".join, axis=1)
        c, u = pd.factorize(key)
        return c, len(u)
    blocks = {
        "task": code(["instance_id"]), "model": code(["model"]), "arm": code(["arm"]),
        "arm_model": code(["arm", "model"]), "task_model": code(["instance_id", "model"]),
        "task_arm": code(["instance_id", "arm"]), "task_arm_model": code(["instance_id", "arm", "model"]),
    }
    specs = {
        "M0 task+model": ["task", "model"],
        "M1 +arm": ["task", "model", "arm"],
        "M2 +arm:model": ["task", "model", "arm", "arm_model"],
        "M3 +task:model": ["task", "model", "arm", "arm_model", "task_model"],
        "M4 +task:arm": ["task", "model", "arm", "arm_model", "task_model", "task_arm"],
        "M5 +task:arm:model": ["task", "model", "arm", "arm_model", "task_model", "task_arm", "task_arm_model"],
    }
    l2map = {"task": 1e-3, "model": 1e-3, "arm": 1e-3, "arm_model": 2e-3, "task_model": 2e-3,
             "task_arm": 2e-3, "task_arm_model": 2e-3}
    y = g.resolved.to_numpy()
    losses = {name: [] for name in specs}  # one entry per (repeat, fold), paired across models
    for rep in range(repeats):
        fold = RNG.integers(0, folds, len(g))
        for f in range(folds):
            tr, te = fold != f, fold == f
            for name, bl in specs.items():
                b0, ps = fit_logistic([blocks[b][0][tr] for b in bl], [blocks[b][1] for b in bl], y[tr],
                                      [l2map[b] for b in bl], iters=1500)
                z = b0 + sum(p[blocks[b][0][te]] for p, b in zip(ps, bl))
                losses[name].append(logloss(y[te], 1 / (1 + np.exp(-z))))
    prev = None
    rows = []
    for name in specs:
        L = np.array(losses[name])
        row = dict(model=name, cv_logloss=L.mean(), se=L.std(ddof=1) / np.sqrt(len(L)))
        if prev is not None:
            d = L - np.array(losses[prev])
            row["vs_previous"] = d.mean()
            row["vs_previous_se"] = d.std(ddof=1) / np.sqrt(len(d))
        rows.append(row)
        prev = name
    return pd.DataFrame(rows)


# ---------------------------------------------------------------- X3: similarity of solved sets
def jaccard(a: set, b: set) -> float:
    return len(a & b) / len(a | b) if a | b else np.nan


def similarity(m) -> tuple[pd.DataFrame, dict]:
    g = grid(m)
    sets = {k: set(x[x.resolved == 1].instance_id) for k, x in g.groupby(["model", "arm", "repeat"])}
    rows = []
    for (k1, s1), (k2, s2) in itertools.combinations(sets.items(), 2):
        (m1, a1, _), (m2, a2, _) = k1, k2
        kind = ("same model, same arm (repeat)" if m1 == m2 and a1 == a2 else
                "same model, other arm" if m1 == m2 else
                "other model, same arm" if a1 == a2 else "other model, other arm")
        rows.append(dict(kind=kind, m1=m1, m2=m2, a1=a1, a2=a2, jaccard=jaccard(s1, s2)))
    df = pd.DataFrame(rows)
    # hierarchical clustering of the run vectors: do runs group by model or by arm?
    keys = list(sets)
    D = 1 - np.array([[jaccard(sets[a], sets[b]) if sets[a] | sets[b] else 0 for b in keys] for a in keys])
    lab_model = [k[0] for k in keys]
    lab_arm = [k[1] for k in keys]
    # nearest-neighbour agreement: is a run's closest other run the same model / the same arm?
    np.fill_diagonal(D, np.inf)
    nn = D.argmin(1)
    same_model = np.mean([lab_model[i] == lab_model[j] for i, j in enumerate(nn)])
    same_arm = np.mean([lab_arm[i] == lab_arm[j] for i, j in enumerate(nn)])
    same_arm_within = np.mean([lab_arm[i] == lab_arm[j] for i, j in enumerate(nn) if lab_model[i] == lab_model[j]])
    # chance level for "same arm" given the nearest neighbour is the same model
    chance_arm = np.mean([(sum(1 for q, k in enumerate(keys) if k[0] == keys[i][0] and k[1] == keys[i][1] and q != i)) /
                          (sum(1 for q, k in enumerate(keys) if k[0] == keys[i][0] and q != i)) for i in range(len(keys))])
    return df, dict(runs=len(keys), nn_same_model=same_model, nn_same_arm=same_arm,
                    nn_same_arm_given_same_model=same_arm_within, chance_same_arm_given_same_model=chance_arm)


# ---------------------------------------------------------------- X6: rescue/harm vs a permutation null
def rescue_null(m, n_perm=2000) -> pd.DataFrame:
    """'Help without harm': tasks A never solves but the arm solves at least once (rescued) vs tasks A
    always solves but the arm never (lost). Null: shuffle arm labels among the A+arm episodes of a task."""
    RNG = np.random.default_rng(107)
    g = grid(m)
    rows = []
    for arm in ["L", "B", "C", "O", "OC", "OB"]:
        obs_r = obs_l = 0
        null = np.zeros((n_perm, 2))
        blocks = []
        for (mo, iid), x in g[g.arm.isin(["A", arm])].groupby(["model", "instance_id"]):
            if (x.arm == arm).sum() == 0 or (x.arm == "A").sum() == 0:
                continue
            blocks.append((x.arm.to_numpy() == arm, x.resolved.to_numpy()))
        def count(lbls):
            r = l = 0
            for isarm, y in lbls:
                ya, yb = y[~isarm], y[isarm]
                r += (ya.max() == 0) and (yb.max() == 1)
                l += (ya.min() == 1) and (yb.max() == 0)
            return r, l
        obs_r, obs_l = count(blocks)
        for i in range(n_perm):
            null[i] = count([(RNG.permutation(isarm), y) for isarm, y in blocks])
        net_obs = obs_r - obs_l
        net_null = null[:, 0] - null[:, 1]
        rows.append(dict(arm=arm, cells=len(blocks), rescued=obs_r, lost=obs_l, net=net_obs,
                         null_rescued=null[:, 0].mean(), null_lost=null[:, 1].mean(), null_net=net_null.mean(),
                         p_net=float(((net_null >= net_obs).sum() + 1) / (n_perm + 1)),
                         p_lost_low=float(((null[:, 1] <= obs_l).sum() + 1) / (n_perm + 1))))
    return pd.DataFrame(rows)


def capability_cells(m) -> pd.DataFrame:
    """Task x model cells binned by how often the *other* models solve the task in A (difficulty from
    outside the cell, so no regression to the mean on the A estimate itself)."""
    g = grid(m)
    piv = g.pivot_table(index=["model", "instance_id"], columns="arm", values="resolved")
    a_by_model = g[g.arm == "A"].pivot_table(index="instance_id", columns="model", values="resolved")
    diff_out = {}
    for mo in a_by_model.columns:
        diff_out[mo] = a_by_model.drop(columns=mo).mean(axis=1)
    piv = piv.reset_index()
    piv["ext_ease"] = piv.apply(lambda r: diff_out[r.model][r.instance_id], axis=1)
    piv["bin"] = pd.cut(piv.ext_ease, [-0.01, 0.0, 0.2, 0.5, 0.8, 1.0], labels=["never", "≤.2", ".2-.5", ".5-.8", ">.8"])
    out = piv.groupby("bin", observed=True).agg(cells=("A", "size"), A=("A", "mean"), L=("L", "mean"), B=("B", "mean"),
                                                C=("C", "mean"), O=("O", "mean"))
    for a in "LBC":
        out[f"{a}-A"] = out[a] - out["A"]
    out["O-A"] = out["O"] - out["A"]
    return out


# ---------------------------------------------------------------- X8: stability
def stability(m) -> pd.DataFrame:
    g = grid(m)
    piv = g.pivot_table(index=["model", "instance_id"], columns=["arm", "repeat"], values="resolved")
    rows = []
    for a in ALL:
        if (a, 1) not in piv or (a, 2) not in piv:
            continue
        x = piv[[(a, 1), (a, 2)]].dropna()
        p = x.mean(axis=1)
        rows.append(dict(arm=a, cells=len(x), agree=float((x[(a, 1)] == x[(a, 2)]).mean()),
                         mixed_share=float(((p > 0) & (p < 1)).mean()), rate=float(p.mean())))
    return pd.DataFrame(rows)


# ---------------------------------------------------------------- X4 moderators
def moderators(m: pd.DataFrame, feats: pd.DataFrame, n_boot=2000) -> pd.DataFrame:
    RNG = np.random.default_rng(200)
    g = m[m.set.isin(["main", "oracle"]) & (m.variant == "grid")].dropna(subset=["resolved"])
    piv = g.pivot_table(index=["model", "instance_id"], columns="arm", values="resolved").reset_index()
    piv = piv.merge(feats, on="instance_id")
    contrasts = {"L-A": ("L", "A"), "B-A": ("B", "A"), "C-A": ("C", "A"), "B-L": ("B", "L"), "C-L": ("C", "L"),
                 "O-A": ("O", "A"), "OC-O": ("OC", "O")}
    num = ["n_targets", "callers", "calls", "writes", "struct_chars", "n_files", "n_hunks", "churn", "issue_len"]
    binf = ["issue_names_function", "issue_names_file", "has_code"]
    tasks = piv.instance_id.unique()
    rows = []
    for cname, (a, b) in contrasts.items():
        piv["d"] = piv[a] - piv[b]
        for f in num + binf:
            x = piv[[f, "d", "instance_id", "model"]].dropna()
            if f in num:
                stat = lambda df: stats.spearmanr(df[f], df["d"]).statistic
            else:
                stat = lambda df: df.loc[df[f] == True, "d"].mean() - df.loc[df[f] == False, "d"].mean()  # noqa: E712
            obs = stat(x)
            # cluster bootstrap over tasks
            bs = []
            by = {t: x[x.instance_id == t] for t in tasks}
            for _ in range(n_boot):
                samp = pd.concat([by[t] for t in RNG.choice(tasks, len(tasks)) if len(by[t])])
                try:
                    bs.append(stat(samp))
                except Exception:
                    pass
            bs = np.array([v for v in bs if np.isfinite(v)])
            lo, hi = np.quantile(bs, [.025, .975])
            rows.append(dict(contrast=cname, feature=f, kind="spearman" if f in num else "diff(true-false)",
                             estimate=obs, lo=lo, hi=hi, excl0=(lo > 0) or (hi < 0),
                             n_true=int((x[f] == True).sum()) if f in binf else None))  # noqa: E712
    return pd.DataFrame(rows)


# ---------------------------------------------------------------- X5 cost
def cost(m: pd.DataFrame) -> pd.DataFrame:
    e = grid_only(pd.read_parquet(RES / "warehouse/episodes.parquet"))
    e = e[e.run != "main_qwen38"].copy()
    e["model"] = e.model.replace({"qwen38_v2": "qwen38"})
    t = e.groupby(["model", "arm"]).agg(rate=("resolved", "mean"), mtok=("total_tokens", lambda x: x.mean() / 1e6),
                                        steps=("total_steps", "mean")).reset_index()
    a = t[t.arm == "A"].set_index("model")
    t["tok_vs_A"] = t.apply(lambda r: r.mtok / a.loc[r.model, "mtok"], axis=1)
    t["gain_vs_A"] = t.apply(lambda r: r.rate - a.loc[r.model, "rate"], axis=1)
    t["resolved_per_mtok"] = t.rate / t.mtok
    # best-of-2 A (any of the two repeats; an upper bound that needs a perfect verifier) at ~2x A tokens
    g = m[(m.set == "main") & (m.variant == "grid") & (m.arm == "A")]
    p2 = g.groupby(["model", "instance_id"]).resolved.max().groupby("model").mean()
    t["A_pass_at_2"] = t.model.map(p2)
    return t


# ---------------------------------------------------------------- X9 extraction quality
def extraction_quality() -> pd.DataFrame:
    e = grid_only(pd.read_parquet(RES / "warehouse/episodes.parquet"))
    e = e[(e.arm == "B") & (e.run != "main_qwen38") & e.b_agree.notna()].copy()
    # within model x task: demean both
    e["y_dm"] = e.resolved - e.groupby(["model", "instance_id"]).resolved.transform("mean")
    e["x_dm"] = e.b_agree - e.groupby(["model", "instance_id"]).b_agree.transform("mean")
    w = e[e.groupby(["model", "instance_id"]).b_agree.transform("count") > 1]
    slope = (w.x_dm * w.y_dm).sum() / (w.x_dm ** 2).sum() if (w.x_dm ** 2).sum() > 0 else np.nan
    rows = [dict(scope="pooled within model x task", episodes=len(w), slope=slope,
                 spearman=stats.spearmanr(w.x_dm, w.y_dm).statistic)]
    rows.append(dict(scope="pooled raw (between)", episodes=len(e), slope=np.polyfit(e.b_agree, e.resolved, 1)[0],
                     spearman=stats.spearmanr(e.b_agree, e.resolved).statistic))
    for mo, x in e.groupby("model"):
        rows.append(dict(scope=mo, episodes=len(x), slope=np.polyfit(x.b_agree, x.resolved, 1)[0] if x.b_agree.std() > 0 else np.nan,
                         spearman=stats.spearmanr(x.b_agree, x.resolved).statistic))
    return pd.DataFrame(rows)


# ---------------------------------------------------------------- X10 memorization proxy
def added_lines(diff: str) -> list[str]:
    out = []
    for ln in diff.splitlines():
        if ln.startswith("+") and not ln.startswith("+++"):
            s = ln[1:].strip()
            if s and not s.startswith("#"):
                out.append(re.sub(r"\s+", " ", s))
    return out


def memorization(m: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame]:
    sw = pd.read_parquet(ROOT / "data/swebench_verified_v2.parquet").set_index("instance_id")
    gold = {iid: added_lines(sw.loc[iid, "patch"]) for iid in m.instance_id.unique() if iid in sw.index}
    rows = []
    g = m[(m.set.isin(["main", "oracle"])) & (m.variant == "grid")]
    for (mo, arm, rep), x in g.groupby(["model", "arm", "repeat"]):
        prefix = "oracle" if arm in ("O", "OC", "OB") else "main"
        d = RES / "eval" / f"{prefix}_{'qwen38_v2' if mo == 'qwen38' and prefix == 'main' else mo}_{arm}_r{rep}"
        for _, r in x.iterrows():
            p = d / r.instance_id / "patch.diff"
            if not p.exists():
                continue
            ag = added_lines(p.read_text(errors="ignore"))
            gl = gold.get(r.instance_id, [])
            if not ag or not gl:
                continue
            exact = len(set(ag) & set(gl)) / len(set(gl))
            ratio = difflib.SequenceMatcher(None, "\n".join(ag), "\n".join(gl)).ratio()
            rows.append(dict(model=mo, arm=arm, repeat=rep, instance_id=r.instance_id, resolved=r.resolved,
                             gold_line_recall=exact, seq_ratio=ratio, n_added=len(ag), n_gold=len(gl)))
    df = pd.DataFrame(rows)
    res = df[df.resolved == 1]
    summ = res.groupby("model").agg(resolved_patches=("seq_ratio", "size"), verbatim_share=("seq_ratio", lambda x: (x > .95).mean()),
                                    median_ratio=("seq_ratio", "median"), gold_line_recall=("gold_line_recall", "mean")).reindex(ORDER)
    return df, summ


def kmeans(X: np.ndarray, k: int, seed=0, iters=100):
    rng = np.random.default_rng(seed)
    C = X[rng.choice(len(X), k, replace=False)]
    for _ in range(iters):
        lab = ((X[:, None, :] - C[None]) ** 2).sum(-1).argmin(1)
        newC = np.array([X[lab == j].mean(0) if (lab == j).any() else C[j] for j in range(k)])
        if np.allclose(newC, C):
            break
        C = newC
    return lab, C


def behaviour(df: pd.DataFrame) -> tuple[pd.DataFrame, pd.DataFrame, pd.DataFrame]:
    feats = ["share_search", "share_read", "share_edit", "share_run", "share_test", "first_edit", "reads_before_edit",
             "files_read", "edits_count", "verifies_after_edit", "n_cmds"]
    piv = df.groupby(["model", "instance_id", "arm"])[feats].mean()
    rows = []
    for arm in ["L", "B", "C", "O", "OC", "OB"]:
        d = []
        for _, x in piv.groupby(level=[0, 1]):
            x = x.droplevel([0, 1])
            if "A" in x.index and arm in x.index:
                d.append(x.loc[arm] - x.loc["A"])
        d = pd.DataFrame(d)
        rows.append(pd.Series({f: f"{d[f].mean():+.3f}±{1.96 * d[f].std() / np.sqrt(d[f].count()):.3f}" for f in feats}, name=arm))
    X = df[["share_search", "share_read", "share_edit", "share_run", "share_test", "n_cmds"]].fillna(0).to_numpy(float)
    lab, _ = kmeans((X - X.mean(0)) / X.std(0), 4, seed=3)
    df = df.assign(cluster=lab)
    prof = df.groupby("cluster")[["share_search", "share_read", "share_edit", "share_run", "share_test", "n_cmds", "resolved"]].mean()
    prof["size"] = df.cluster.value_counts().sort_index()
    by_model = pd.crosstab(df.model, df.cluster, normalize="index").reindex(ORDER)
    by_arm = pd.crosstab(df.arm, df.cluster, normalize="index")
    return pd.DataFrame(rows), prof, pd.concat({"by_model": by_model, "by_arm": by_arm})


def manipulation_check() -> pd.DataFrame:
    """Does the fix phase mention the functions it was given? (episodes.targets_mentioned / targets)"""
    e = grid_only(pd.read_parquet(RES / "warehouse/episodes.parquet"))
    e = e[(e.run != "main_qwen38") & (e.targets > 0)].copy()
    e["mentioned_share"] = e.targets_mentioned / e.targets
    return e.pivot_table(index=e.model.replace({"qwen38_v2": "qwen38"}), columns="arm", values="mentioned_share").reindex(ORDER)


def patch_size(m: pd.DataFrame) -> pd.DataFrame:
    """X15: size of the agents' patches against the gold patch (grid episodes that produced a patch).
    churn = added + deleted lines; ratio = agent churn / gold churn."""
    g = m[(m.set == "main") & (m.variant == "grid")]
    w = pd.read_parquet(RES / "warehouse" / "episodes.parquet")
    j = g.merge(w[["model", "arm", "repeat", "instance_id", "agent_churn", "gold_churn", "churn_ratio",
                   "extra_src_files"]], on=["model", "arm", "repeat", "instance_id"], how="left")
    j = j[j.agent_churn > 0]
    rows = []
    for name, d in [("all patches", j), ("resolved", j[j.resolved == 1]), ("unresolved", j[j.resolved == 0])]:
        rows.append(dict(subset=name, patches=len(d), agent_churn_median=d.agent_churn.median(),
                         gold_churn_median=d.gold_churn.median(), ratio_median=d.churn_ratio.median(),
                         ratio_le_1=(d.churn_ratio <= 1).mean(), ratio_gt_2=(d.churn_ratio > 2).mean(),
                         extra_src_file=(d.extra_src_files > 0).mean()))
    for arm, d in j[j.resolved == 1].groupby("arm"):
        rows.append(dict(subset=f"resolved, arm {arm}", patches=len(d), agent_churn_median=d.agent_churn.median(),
                         gold_churn_median=d.gold_churn.median(), ratio_median=d.churn_ratio.median(),
                         ratio_le_1=(d.churn_ratio <= 1).mean(), ratio_gt_2=(d.churn_ratio > 2).mean(),
                         extra_src_file=(d.extra_src_files > 0).mean()))
    return pd.DataFrame(rows)


def main():
    m = pd.read_parquet(OUT / "episodes.parquet")
    md = []
    def show(title, df, **kw):
        md.append(f"## {title}\n\n{df.round(3).to_markdown(**kw)}\n")

    ex = exchangeability(m)
    ex.to_csv(OUT / "x2_exchangeability.csv", index=False)
    show("X2 exchangeability (predicting repeat 2; lower log loss is better)",
         ex[["same", "other1", "other_mean", "task_only", "acc_same", "acc_other1"]].mean().to_frame("all cells").T)
    cv = irt_cv(m)
    cv.to_csv(OUT / "x1_irt_cv.csv", index=False)
    show("X1 nested logistic models, 3 x 5-fold CV log loss (vs_previous: paired change from the row above)", cv, index=False)
    sim, nn = similarity(m)
    sim.to_csv(OUT / "x3_jaccard.csv", index=False)
    show("X3 Jaccard of solved-task sets", sim.groupby("kind").jaccard.agg(["count", "mean", "median"]))
    show("X3 nearest neighbour", pd.Series(nn).to_frame("value"))
    feats = pd.read_csv(OUT / "task_features.csv")
    mod = moderators(m, feats)
    mod.to_csv(OUT / "x4_moderators.csv", index=False)
    show("X4 moderators (task-cluster bootstrap 95% CI)", mod, index=False)
    c = cost(m)
    c.to_csv(OUT / "x5_cost.csv", index=False)
    show("X5 cost", c, index=False)
    rn = rescue_null(m)
    rn.to_csv(OUT / "x6_rescue_null.csv", index=False)
    show("X6 rescued/lost vs permutation null", rn, index=False)
    cc = capability_cells(m)
    cc.to_csv(OUT / "x6_cells.csv")
    show("X6 effects by external task ease", cc)
    b = pd.read_parquet(OUT / "behaviour.parquet")
    diffs, prof, clusters = behaviour(b)
    diffs.to_csv(OUT / "x7_behaviour_diffs.csv")
    md.append("## X7 behaviour, arm - A within model x task\n\n" + diffs.to_markdown() + "\n")
    show("X7 behaviour clusters", prof)
    show("X7 cluster shares", clusters)
    show("X8 stability", stability(m), index=False)
    show("X9 extraction accuracy vs resolution", extraction_quality(), index=False)
    sim10, summ = memorization(m)
    sim10.to_csv(OUT / "x10_patch_similarity.csv", index=False)
    show("X10 verbatim-gold share of resolved patches", summ)
    show("X10 by arm", sim10[sim10.resolved == 1].groupby("arm").seq_ratio.agg(lambda x: (x > .95).mean()).to_frame("verbatim"))
    show("X11 block length vs effect (delivered cells)", block_length(m), index=False)
    ps = patch_size(m)
    ps.to_csv(OUT / "x15_patch_size.csv", index=False)
    show("X15 patch size vs gold patch (grid episodes with a patch; churn = added + deleted lines)", ps, index=False)
    su = pd.read_parquet(OUT / "structure_use.parquet")
    su_t = su.groupby(["block", "arm"]).agg(cells=("used_any", "size"), used_any=("used_any", "mean"),
                                            items_named=("n_used", "mean"), callers_named=("callers_used", "mean")).reset_index()
    show("X12 manipulation check: block items the agent names before any tool output showed them (A, L = control)", su_t, index=False)
    sh = su[su.shown].copy()
    for c in ("resolved", "used_any"):
        sh[c + "_dm"] = sh[c] - sh.groupby(["model", "instance_id"])[c].transform("mean")
    md.append(f"X12 within model x task, use vs resolved: r = {np.corrcoef(sh.used_any_dm, sh.resolved_dm)[0, 1]:.3f} "
              f"(n {len(sh)}); resolve rate used {sh[sh.used_any == 1].resolved.mean():.3f} vs not {sh[sh.used_any == 0].resolved.mean():.3f}\n")
    p1 = part1_items()
    md.append(f"## X13 Part 1 items\n\n{p1['items']} CoRe items x 7 models: all right {p1['all_right']:.3f}, all wrong "
              f"{p1['all_wrong']:.3f}, mean pairwise kappa {p1['mean_pairwise_kappa']:.3f}; variance share item "
              f"{p1['share_item']:.3f}, model {p1['share_model']:.3f}, residual {p1['share_resid']:.3f}\n")
    for k in ("errors", "reasoning", "retest", "by_prop"):
        p1[k].to_csv(OUT / f"x13_part1_{k}.csv")
        show(f"X13 Part 1 {k}", p1[k])
    fm, fa = failures()
    fm.to_csv(OUT / "x14_failures_by_model.csv")
    fa.to_csv(OUT / "x14_failures_by_arm.csv")
    show("X14 outcome classes by model", fm)
    show(f"X14 outcome classes by arm (no patch from step/context limit: {fa.attrs['no_patch_from_limit']:.3f})", fa)
    show("manipulation check: share of given functions mentioned in the fix phase", manipulation_check())
    (OUT / "report_explore.md").write_text("\n".join(md))
    print("\n".join(md))



def block_length(m: pd.DataFrame) -> pd.DataFrame:
    """X11: within cells where a block was delivered, is the B-L / C-L difference related to block size?
    Unit = (model, repeat, task); size demeaned within model; Spearman with a task-cluster bootstrap."""
    RNG = np.random.default_rng(311)
    dl = pd.read_csv(OUT / "delivery.csv")
    dl = dl[dl.structure_given]
    g = m[(m.set == "main") & (m.variant == "grid") & m.arm.isin(["L", "B", "C"])]
    piv = g.pivot_table(index=["model", "repeat", "instance_id"], columns="arm", values="resolved").reset_index()
    x = piv.merge(dl, on=["model", "repeat", "instance_id"])
    rows = []
    for arm, col in (("B", "chars_B"), ("C", "chars_C")):
        y = x.assign(d=x[arm] - x["L"], size=x[col] - x.groupby("model")[col].transform("mean")).dropna(subset=["d"])
        obs = stats.spearmanr(y["size"], y["d"]).statistic
        tasks = y.instance_id.unique()
        bs = [stats.spearmanr(s["size"], s["d"]).statistic for s in
              (pd.concat([y[y.instance_id == t] for t in RNG.choice(tasks, len(tasks))]) for _ in range(1000))]
        lo, hi = np.nanquantile(bs, [.025, .975])
        q = y["size"].quantile([1 / 3, 2 / 3]).to_numpy()
        terc = y.groupby(pd.cut(y["size"], [-np.inf, q[0], q[1], np.inf], labels=["short", "mid", "long"]), observed=True).d.mean()
        rows.append(dict(arm=f"{arm}-L", cells=len(y), median_chars=x[col].median(), spearman=obs, lo=lo, hi=hi,
                         **{f"d_{k}": v for k, v in terc.items()}))
    return pd.DataFrame(rows)


# ---------------------------------------------------------------- X13 Part 1 at item level
PART1_RUNS = {"qwen38": "qwen38_r2_part1", "gemma4_31b": "gemma4_31b_part1", "devstral24b": "devstral24b_part1",
              "gptoss120b": "gptoss120b_part1", "qwen35_9b": "qwen35_9b_part1", "gemma4_12b": "gemma4_12b_part1",
              "ministral8b": "ministral8b_part1"}
PART1_RETEST = {"qwen38 (first run)": "qwen38_part1",
                "qwen35_9b (vLLM default sampling)": "qwen35_9b_part1.default-sampling-20261202T181455"}


def core_items(run: str) -> pd.DataFrame:
    import json
    p = RES / "part1" / run / "core_lite_python.jsonl"
    if not p.exists():
        return pd.DataFrame()
    # CoRe ground truth (Apache-2.0) for the items we ran, extracted from data/ext/core/data.jsonl
    truth = pd.read_csv(ROOT / "data/selection/core_lite_python_truth.csv")
    gt = dict(zip(truth.task_id, truth.truth))
    rows = []
    for line in p.read_text().splitlines():
        o = json.loads(line)
        ans = (o.get("parsed") or {}).get("answer")
        r = (o.get("responses") or [{}])[0]
        rows.append(dict(id=o["id"], prop=o["task_type"], function=o["function"], truth=gt[o["id"]], answer=ans,
                         correct=float(ans == gt[o["id"]]) if ans is not None else 0.0,
                         reasoning_chars=len(r.get("reasoning_content") or "")))
    return pd.DataFrame(rows)


def part1_items() -> dict:
    mats = {mo: core_items(run).set_index("id") for mo, run in PART1_RUNS.items()}
    C = pd.DataFrame({mo: d.correct for mo, d in mats.items()}).dropna()
    prop = mats["qwen38"].prop.reindex(C.index)
    out = {}
    k = C.sum(axis=1)
    out["items"] = len(C)
    out["all_right"] = float((k == C.shape[1]).mean())
    out["all_wrong"] = float((k == 0).mean())
    # agreement between models on which items they get right, vs chance (independent with the same accuracy)
    pairs = list(itertools.combinations(C.columns, 2))
    kap = []
    for a, b in pairs:
        po = (C[a] == C[b]).mean()
        pa, pb = C[a].mean(), C[b].mean()
        pe = pa * pb + (1 - pa) * (1 - pb)
        kap.append((po - pe) / (1 - pe))
    out["mean_pairwise_kappa"] = float(np.mean(kap))
    # variance shares (linear, items x models, no replication): item vs model vs residual
    grand = C.values.mean()
    ss_item = C.shape[1] * ((C.mean(axis=1) - grand) ** 2).sum()
    ss_model = C.shape[0] * ((C.mean(axis=0) - grand) ** 2).sum()
    ss_tot = ((C.values - grand) ** 2).sum()
    out.update(share_item=ss_item / ss_tot, share_model=ss_model / ss_tot, share_resid=1 - (ss_item + ss_model) / ss_tot)
    # error direction per property: missed dependences (false negative) vs invented ones (false positive)
    err = []
    for mo, d in mats.items():
        for pr, x in d.groupby("prop"):
            fn = ((x.truth == True) & (x.answer == False)).sum()  # noqa: E712
            fp = ((x.truth == False) & (x.answer == True)).sum()  # noqa: E712
            err.append(dict(model=mo, prop=pr, accuracy=x.correct.mean(), miss=fn / max(1, (x.truth == True).sum()),
                            invent=fp / max(1, (x.truth == False).sum())))
    out["errors"] = pd.DataFrame(err)
    # reasoning length on wrong vs right items, within model (reasoning models only)
    rl = []
    for mo, d in mats.items():
        if d.reasoning_chars.sum() == 0:
            continue
        d = d.assign(z=np.log1p(d.reasoning_chars))
        d["z"] = d.z - d.groupby("function").z.transform("mean")  # within function
        rl.append(dict(model=mo, right=d[d.correct == 1].z.mean(), wrong=d[d.correct == 0].z.mean(),
                       ratio_wrong_vs_right=float(np.exp(d[d.correct == 0].z.mean() - d[d.correct == 1].z.mean()))))
    out["reasoning"] = pd.DataFrame(rl)
    # test-retest: same model, second run
    rt = []
    for label, run in PART1_RETEST.items():
        base = mats[label.split(" ")[0]]
        other = core_items(run)
        if other.empty:
            continue
        j = base.join(other.set_index("id"), rsuffix="_2", how="inner")
        rt.append(dict(comparison=label, items=len(j), acc_1=j.correct.mean(), acc_2=j.correct_2.mean(),
                       item_agreement=(j.correct == j.correct_2).mean()))
    out["retest"] = pd.DataFrame(rt)
    # hardest items by property: share of models wrong
    out["by_prop"] = C.assign(prop=prop).groupby("prop").mean().T.reindex(ORDER)
    return out


# ---------------------------------------------------------------- X14 failure taxonomy
FAIL_ORDER = ["resolved", "no patch", "wrong file", "right file, wrong function", "right function, wrong fix"]


def failure_class(r) -> str:
    if r.resolved == 1:
        return "resolved"
    if r.agent_churn == 0:
        return "no patch"
    if r.file_overlap == 0:
        return "wrong file"
    if r.func_exact_f1 == 0:
        return "right file, wrong function"
    return "right function, wrong fix"


def failures() -> tuple[pd.DataFrame, pd.DataFrame]:
    """Rule-based outcome classes for every grid episode (A/L/B/C; patch metrics from the warehouse)."""
    e = grid_only(pd.read_parquet(RES / "warehouse/episodes.parquet"))
    e = e[e.run != "main_qwen38"].copy()
    e["model"] = e.model.replace({"qwen38_v2": "qwen38"})
    e["cls"] = e.apply(failure_class, axis=1)
    e["limit"] = e.exit_status.isin(["LimitsExceeded", "ContextWindowExceededError"])
    by_model = pd.crosstab(e.model, e.cls, normalize="index").reindex(ORDER)[FAIL_ORDER]
    by_arm = pd.crosstab([e.model.isin(["devstral24b", "ministral8b"]).map({True: "no reasoning", False: "reasoning"}), e.arm],
                         e.cls, normalize="index")[FAIL_ORDER]
    no_patch_limit = e[e.cls == "no patch"].limit.mean()
    by_arm.attrs["no_patch_from_limit"] = no_patch_limit
    return by_model, by_arm


if __name__ == "__main__":
    main()
