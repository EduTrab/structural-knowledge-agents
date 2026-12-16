"""Report statistics: the planned inference on arm effects.

  P1  per-model paired effects and a random-effects meta-analysis over models (pooled, tau, I2, Q)
  P2  equivalence (90% CI inside +-bound) and minimum detectable effects
  P3  global null: arm labels permuted within model x task
  P4  noise floor: repeat-to-repeat vs arm-to-arm differences
  P5  variance decomposition (task, model, arm, interactions, residual)
  P6  robustness across tests (original / SWE-ABS), task sets (main / reserve / pooled) and settings
  S   subgroups (reasoning vs not), leave-one-model/task-out, exclusion of memorized tasks
  RQ3 Part 1 vs Part 2 across models, exact permutation p over all 7! orderings, Holm

  cd code && uv run python -m nca.report_stats
"""
from __future__ import annotations

import itertools

import numpy as np
import pandas as pd
from scipy import stats

from nca.report_data import ORDER, OUT, REASONING, RES, grid_only

CONTRASTS = [("L", "A"), ("B", "A"), ("C", "A"), ("B", "L"), ("C", "L"), ("C", "B"),
             ("O", "A"), ("OC", "A"), ("OB", "A"), ("OC", "O"), ("OB", "O"), ("L", "O")]
MEMORIZED = ["django__django-13658", "sympy__sympy-21847", "matplotlib__matplotlib-23314",
             "matplotlib__matplotlib-13989", "scikit-learn__scikit-learn-26323"]  # see report_explore X10


def load(metric="resolved"):
    m = pd.read_parquet(OUT / "episodes.parquet")
    m["y"] = m[metric]
    return m


def task_rates(m: pd.DataFrame) -> pd.DataFrame:
    """(set, variant, model, instance_id) x arm -> mean over repeats (NaN-aware)."""
    g = m.copy()
    g.loc[g.set == "oracle", "set"] = "main"  # oracle arms run on the main tasks
    return g.pivot_table(index=["set", "variant", "model", "instance_id"], columns="arm", values="y", aggfunc="mean")


def signflip_p(d: np.ndarray, n=20000) -> float:
    RNG = np.random.default_rng(1)
    d = d[~np.isnan(d)]
    if len(d) == 0 or np.all(d == 0):
        return 1.0
    obs = abs(d.mean())
    s = RNG.choice([-1, 1], size=(n, len(d)))
    return float(((np.abs((s * d).mean(1)) >= obs - 1e-12).sum() + 1) / (n + 1))


def per_model_effects(tr: pd.DataFrame, set_="main", variant="grid") -> pd.DataFrame:
    rows = []
    sub = tr.xs((set_, variant), level=("set", "variant"))
    for model, t in sub.groupby(level="model"):
        for a, b in CONTRASTS:
            if a not in t or b not in t or t[a].isna().all() or t[b].isna().all():
                continue
            d = (t[a] - t[b]).dropna().to_numpy()
            n = len(d)
            se = d.std(ddof=1) / np.sqrt(n) if n > 1 else np.nan
            tcrit90 = stats.t.ppf(0.95, n - 1)
            tcrit95 = stats.t.ppf(0.975, n - 1)
            rows.append(dict(model=model, contrast=f"{a}-{b}", n_tasks=n, diff=d.mean(), se=se,
                             ci95_lo=d.mean() - tcrit95 * se, ci95_hi=d.mean() + tcrit95 * se,
                             ci90_lo=d.mean() - tcrit90 * se, ci90_hi=d.mean() + tcrit90 * se,
                             p=signflip_p(d), informative=int((d != 0).sum())))
    return pd.DataFrame(rows)


def meta(eff: pd.DataFrame) -> pd.DataFrame:
    """DerSimonian-Laird random effects across models, per contrast."""
    rows = []
    for c, g in eff.groupby("contrast"):
        g = g[g.se > 0]
        y, v = g["diff"].to_numpy(), g["se"].to_numpy() ** 2
        w = 1 / v
        fe = (w * y).sum() / w.sum()
        q = (w * (y - fe) ** 2).sum()
        k = len(y)
        c_ = w.sum() - (w ** 2).sum() / w.sum()
        tau2 = max(0.0, (q - (k - 1)) / c_)
        wr = 1 / (v + tau2)
        re = (wr * y).sum() / wr.sum()
        se = np.sqrt(1 / wr.sum())
        i2 = max(0.0, (q - (k - 1)) / q) if q > 0 else 0.0
        rows.append(dict(contrast=c, k=k, pooled=re, ci_lo=re - 1.96 * se, ci_hi=re + 1.96 * se,
                         p=2 * stats.norm.sf(abs(re / se)), tau=np.sqrt(tau2), I2=i2, Q=q,
                         Q_p=stats.chi2.sf(q, k - 1), fixed=fe,
                         pred_lo=re - 1.96 * np.sqrt(se ** 2 + tau2), pred_hi=re + 1.96 * np.sqrt(se ** 2 + tau2)))
    return pd.DataFrame(rows)


def tost(eff: pd.DataFrame, bounds=(0.05, 0.10)) -> pd.DataFrame:
    e = eff.copy()
    for b in bounds:
        e[f"equiv_{b:.2f}"] = (e.ci90_lo > -b) & (e.ci90_hi < b)
    return e


def mde(eff: pd.DataFrame, meta: pd.DataFrame) -> pd.DataFrame:
    """MDE at alpha .05 two-sided, power .80: (z.975 + z.80) * SE."""
    k = stats.norm.ppf(.975) + stats.norm.ppf(.80)
    per = eff[eff.contrast.isin(["L-A", "B-A", "C-A", "B-L", "O-A"])].groupby("contrast").se.median() * k
    pooled = meta.set_index("contrast").apply(lambda r: k * (r.ci_hi - r.ci_lo) / (2 * 1.96), axis=1)
    return pd.DataFrame({"per_model_MDE (median SE)": per, "pooled_MDE": pooled}).dropna(how="all")


def global_null(m: pd.DataFrame, arms=("A", "L", "B", "C"), n_perm=2000) -> dict:
    """Permute arm labels among the episodes of each (model, task); statistic = number of
    model x contrast cells with |t| > 2.05 and sum of t^2, over contrasts vs A."""
    RNG = np.random.default_rng(3)
    g = m[m.set.isin(["main", "oracle"]) & (m.variant == "grid") & m.arm.isin(arms)].dropna(subset=["y"])
    models = sorted(set.intersection(*[set(g[g.arm == a].model) for a in arms]))
    # arrays per model: tasks x episodes
    blocks = []
    for mo in models:
        gm = g[g.model == mo]
        for iid, gt in gm.groupby("instance_id"):
            blocks.append((mo, iid, gt.arm.to_numpy(), gt.y.to_numpy()))

    def stat(perm: bool):
        recs = {}
        for mo, iid, arm, y in blocks:
            lab = RNG.permutation(arm) if perm else arm
            for a in arms:
                sel = lab == a
                recs.setdefault((mo, a), []).append(y[sel].mean() if sel.any() else np.nan)
        cnt, s2 = 0, 0.0
        for mo in models:
            base = np.array(recs[(mo, "A")])
            for a in arms[1:]:
                d = np.array(recs[(mo, a)]) - base
                d = d[~np.isnan(d)]
                sd = d.std(ddof=1)
                t = d.mean() / (sd / np.sqrt(len(d))) if sd > 0 else 0.0
                cnt += abs(t) > 2.05
                s2 += t * t
        return cnt, s2

    obs = stat(False)
    null = np.array([stat(True) for _ in range(n_perm)])
    return dict(obs_count=obs[0], obs_sumt2=obs[1], cells=len(models) * (len(arms) - 1),
                null_count_mean=null[:, 0].mean(), null_count_95=np.quantile(null[:, 0], .95),
                p_count=float(((null[:, 0] >= obs[0]).sum() + 1) / (n_perm + 1)),
                null_sumt2_mean=null[:, 1].mean(),
                p_sumt2=float(((null[:, 1] >= obs[1]).sum() + 1) / (n_perm + 1)))


def noise_floor(m: pd.DataFrame) -> pd.DataFrame:
    """Per model: run-level resolve rates (arm x repeat). Compare repeat-to-repeat spread within an
    arm with the spread between arm means (one-way ANOVA on run rates, and task-level version)."""
    g = m[(m.variant == "grid") & (m.set.isin(["main", "oracle"]))]
    rows = []
    for mo, gm in g.groupby("model"):
        runs = gm.groupby(["arm", "repeat"]).y.mean().reset_index()
        grid = runs[runs.arm.isin(["A", "L", "B", "C"])]
        rep_diff = grid.groupby("arm").y.agg(lambda x: abs(x.max() - x.min())).mean()
        arm_means = grid.groupby("arm").y.mean()
        f, p = stats.f_oneway(*[x.y.to_numpy() for _, x in grid.groupby("arm")])
        # task level: A r1 vs A r2 per task disagreement vs A vs arm disagreement
        piv = gm.pivot_table(index="instance_id", columns=["arm", "repeat"], values="y")
        def dis(a, b):
            x = (piv[a] != piv[b]) & piv[a].notna() & piv[b].notna()
            return x.mean()
        rep_dis = np.nanmean([dis((a, 1), (a, 2)) for a in "ALBC" if (a, 1) in piv and (a, 2) in piv])
        arm_dis = np.nanmean([dis(("A", r), (a, r)) for a in "LBC" for r in (1, 2) if (a, r) in piv and ("A", r) in piv])
        rows.append(dict(model=mo, mean_abs_repeat_diff=rep_diff, arm_range=arm_means.max() - arm_means.min(),
                         anova_F=f, anova_p=p, task_disagree_repeat=rep_dis, task_disagree_arm_vs_A=arm_dis))
    return pd.DataFrame(rows)


def variance_decomposition(m: pd.DataFrame) -> pd.DataFrame:
    import statsmodels.formula.api as smf
    from statsmodels.stats.anova import anova_lm
    g = m[(m.set == "main") & (m.variant == "grid") & m.arm.isin(["A", "L", "B", "C"])].dropna(subset=["y"])
    fit = smf.ols("y ~ C(instance_id) * C(model) + C(arm) + C(arm):C(model) + C(arm):C(instance_id)", data=g).fit()
    a = anova_lm(fit, typ=1)
    a["share"] = a["sum_sq"] / a["sum_sq"].sum()
    return a[["df", "sum_sq", "share", "F", "PR(>F)"]]


def robustness(m_orig: pd.DataFrame, m_abs: pd.DataFrame) -> pd.DataFrame:
    """Key contrasts across every setting where both arms exist."""
    rows = []
    for label, mm in (("original", m_orig), ("ABS", m_abs)):
        tr = task_rates(mm)
        for (set_, variant), _ in tr.groupby(level=["set", "variant"]):
            eff = per_model_effects(tr, set_, variant)
            eff["set"], eff["variant"], eff["tests"] = set_, variant, label
            rows.append(eff)
    out = pd.concat(rows)
    # pooled main+reserve where reserve exists
    for label, mm in (("original", m_orig), ("ABS", m_abs)):
        tr = task_rates(mm).reset_index()
        tr = tr[tr.variant == "grid"]
        for mo in ("qwen38", "qwen35_9b"):
            t = tr[tr.model == mo]
            if (t.set == "reserve").sum() == 0:
                continue
            for a, b in [("L", "A"), ("B", "A"), ("C", "A")]:
                tt = t[t.set.isin(["main", "reserve"])]
                if a not in tt or tt[a].isna().all():
                    continue
                d = (tt[a] - tt[b]).dropna().to_numpy()
                if len(d) < 40:
                    continue
                se = d.std(ddof=1) / np.sqrt(len(d))
                out = pd.concat([out, pd.DataFrame([dict(model=mo, contrast=f"{a}-{b}", n_tasks=len(d), diff=d.mean(), se=se,
                                                         ci95_lo=d.mean() - 1.98 * se, ci95_hi=d.mean() + 1.98 * se,
                                                         p=signflip_p(d), set="pooled60", variant="grid", tests=label)])])
    return out


def subgroup(eff: pd.DataFrame, groups: dict) -> pd.DataFrame:
    rows = []
    for c, g in eff.groupby("contrast"):
        g = g.assign(grp=g.model.map(groups)).dropna(subset=["grp"])
        sub = {k: meta(x.assign(contrast=c)).iloc[0] for k, x in g.groupby("grp") if len(x) >= 2}
        if len(sub) < 2:
            continue
        # Q-between with fixed-effect weights of subgroup estimates
        est = np.array([s.pooled for s in sub.values()])
        se = np.array([(s.ci_hi - s.ci_lo) / (2 * 1.96) for s in sub.values()])
        w = 1 / se ** 2
        mu = (w * est).sum() / w.sum()
        qb = (w * (est - mu) ** 2).sum()
        row = dict(contrast=c, Q_between=qb, p_between=stats.chi2.sf(qb, len(sub) - 1))
        for k, s in sub.items():
            row[f"{k}"] = f"{s.pooled:+.3f} [{s.ci_lo:+.2f},{s.ci_hi:+.2f}] k{int(s.k)} I2 {s.I2:.2f}"
        rows.append(row)
    return pd.DataFrame(rows)


def leave_one_out(eff: pd.DataFrame, contrasts) -> pd.DataFrame:
    rows = []
    for c in contrasts:
        g = eff[eff.contrast == c]
        for mo in g.model:
            r = meta(g[g.model != mo]).iloc[0]
            rows.append(dict(contrast=c, dropped=mo, pooled=r.pooled, lo=r.ci_lo, hi=r.ci_hi, p=r.p))
    return pd.DataFrame(rows)


def leave_task_out(m: pd.DataFrame, model: str, a: str, b: str) -> pd.DataFrame:
    tr = task_rates(m).xs(("main", "grid"), level=("set", "variant")).loc[model]
    d = (tr[a] - tr[b]).dropna()
    rows = [dict(dropped=t, diff=d.drop(t).mean(), contribution=d[t] / len(d)) for t in d.index]
    return pd.DataFrame(rows).sort_values("contribution", ascending=False)


def exact_spearman(x, y):
    x, y = np.asarray(x, float), np.asarray(y, float)
    obs = stats.spearmanr(x, y).statistic
    perms = [stats.spearmanr(x, np.array(p)).statistic for p in itertools.permutations(y)]
    return obs, float(np.mean(np.abs(perms) >= abs(obs) - 1e-12))


def rq3() -> pd.DataFrame:
    ov = grid_only(pd.read_csv(RES / "warehouse/overview.csv")).set_index("model")
    p1 = pd.read_csv(RES / "warehouse/part1.csv")
    core = p1[p1.benchmark.str.startswith("CoRe")].pivot_table(index="model", columns="property", values="accuracy")
    ov = ov.join(core.add_prefix("core_"), rsuffix="_p1")
    ov["B_minus_A"] = ov["B"] - ov["A"]
    ov["L_minus_A"] = ov["L"] - ov["A"]
    ov["C_minus_A"] = ov["C"] - ov["A"]
    ov["mean_help"] = ov[["L", "B", "C"]].mean(axis=1) - ov["A"]
    xs = ["core_acc", "core_data", "core_control", "core_infoflow", "pycg_f1", "submit_rate_A", "A"]
    ys = ["A", "B_minus_A", "L_minus_A", "C_minus_A", "mean_help", "oracle_headroom"]
    rows = []
    for x in xs:
        for y in ys:
            if x == y or x not in ov or y not in ov:
                continue
            d = ov[[x, y]].dropna()
            r, p = exact_spearman(d[x], d[y])
            rows.append(dict(x=x, y=y, n=len(d), rho=r, p_exact=p))
    out = pd.DataFrame(rows)
    out["p_holm"] = np.minimum(1, np.sort(out.p_exact.values)[np.argsort(np.argsort(out.p_exact.values))] *
                               (len(out) - np.argsort(np.argsort(out.p_exact.values))))
    return out


def by_delivery(m: pd.DataFrame) -> pd.DataFrame:
    """Arm contrasts within strata of structure delivery. Unit = (repeat, task) cell, paired across arms.
    'given': the localization found code and B/C got a structure block; 'empty': L, B and C got the
    identical empty note, so B-L, C-L, C-B there are placebo comparisons (identical prompts)."""
    dl = pd.read_csv(OUT / "delivery.csv")
    g = m[(m.set == "main") & (m.variant == "grid") & m.arm.isin(["A", "L", "B", "C"])]
    piv = g.pivot_table(index=["model", "repeat", "instance_id"], columns="arm", values="y").reset_index()
    piv = piv.merge(dl[["model", "repeat", "instance_id", "structure_given", "identical_LBC"]],
                    on=["model", "repeat", "instance_id"], how="inner")
    piv["stratum"] = np.where(piv.structure_given, "given", np.where(piv.identical_LBC, "empty", "other"))
    rows = []
    for (mo, st), x in piv.groupby(["model", "stratum"]):
        for a, b in [("L", "A"), ("B", "A"), ("C", "A"), ("B", "L"), ("C", "L"), ("C", "B")]:
            # average the repeats of a task inside the stratum, so the unit stays the task
            d = (x.groupby("instance_id")[a].mean() - x.groupby("instance_id")[b].mean()).dropna().to_numpy()
            if len(d) < 3:
                continue
            se = d.std(ddof=1) / np.sqrt(len(d))
            rows.append(dict(model=mo, stratum=st, contrast=f"{a}-{b}", n_tasks=len(d), cells=len(x),
                             diff=d.mean(), se=se if se > 0 else np.nan, p=signflip_p(d)))
    return pd.DataFrame(rows)


def placebo_calibration(bd: pd.DataFrame) -> pd.DataFrame:
    """Among identical-prompt comparisons (empty stratum, B-L, C-L, C-B) every difference is noise:
    how often does the per-model test reach p < .05, and how large do differences get?"""
    pl = bd[(bd.stratum == "empty") & bd.contrast.isin(["B-L", "C-L", "C-B"])]
    real = bd[(bd.stratum == "given") & bd.contrast.isin(["B-L", "C-L", "C-B"])]
    out = []
    for name, x in (("placebo (identical prompts)", pl), ("structure delivered", real)):
        out.append(dict(comparisons=name, k=len(x), share_p05=(x.p < .05).mean(), mean_abs_diff=x["diff"].abs().mean(),
                        max_abs_diff=x["diff"].abs().max(), sd_diff=x["diff"].std()))
    return pd.DataFrame(out)


def mantel_haenszel(m: pd.DataFrame, models=None) -> pd.DataFrame:
    """Binary-outcome cross-check of P1: Mantel-Haenszel common odds ratio of arm vs reference, strata =
    model x task (repeats as binomial counts); concordant strata carry no information and are skipped."""
    from statsmodels.stats.contingency_tables import StratifiedTable
    g = m[m.set.isin(["main", "oracle"]) & (m.variant == "grid")].dropna(subset=["y"])
    if models is not None:
        g = g[g.model.isin(models)]
    rows = []
    for a, b in CONTRASTS:
        tabs = []
        for _, s in g[g.arm.isin([a, b])].groupby(["model", "instance_id"]):
            ya, yb = s[s.arm == a].y, s[s.arm == b].y
            if len(ya) == 0 or len(yb) == 0:
                continue
            t = np.array([[ya.sum(), len(ya) - ya.sum()], [yb.sum(), len(yb) - yb.sum()]])
            if not (t.sum(0) == 0).any():
                tabs.append(t)
        if len(tabs) < 5:
            continue
        st = StratifiedTable(tabs)
        lo, hi = st.oddsratio_pooled_confint()
        rows.append(dict(contrast=f"{a}-{b}", strata=len(tabs), OR=st.oddsratio_pooled, lo=lo, hi=hi,
                         p=st.test_null_odds().pvalue))
    return pd.DataFrame(rows)


def main():
    m, m_abs = load("resolved"), load("abs_resolved")
    md = []
    def show(title, df, **kw):
        md.append(f"## {title}\n\n{df.round(3).to_markdown(**kw)}\n")

    eff = tost(per_model_effects(task_rates(m)))
    eff.to_csv(OUT / "p1_effects_per_model.csv", index=False)
    mt, mt_abs = meta(eff), meta(per_model_effects(task_rates(m_abs)))
    mt.to_csv(OUT / "p1_meta.csv", index=False)
    mt_abs.to_csv(OUT / "p1_meta_abs.csv", index=False)
    show("P1 pooled arm differences (random effects over 7 models)", mt, index=False)
    show("P1 pooled, SWE-ABS", mt_abs[["contrast", "k", "pooled", "ci_lo", "ci_hi", "p", "I2", "Q_p"]], index=False)
    ci = eff[eff.contrast.isin(["L-A", "B-A", "C-A", "B-L", "O-A"])].assign(
        v=lambda d: d.apply(lambda r: f"{r['diff']:+.3f} [{r.ci95_lo:+.2f},{r.ci95_hi:+.2f}] p{r.p:.3f}", axis=1))
    md.append("## P1 per model\n\n" + ci.pivot(index="model", columns="contrast", values="v").reindex(ORDER).to_markdown() + "\n")
    mh = pd.concat([mantel_haenszel(m).assign(models="all"), mantel_haenszel(m, REASONING).assign(models="reasoning")])
    mh.to_csv(OUT / "p1_mantel_haenszel.csv", index=False)
    show("P1 cross-check: Mantel-Haenszel odds ratios (strata model x task)", mh, index=False)
    show("P2 minimum detectable effect (80% power)", mde(eff, mt))
    gn = pd.DataFrame([dict(arms="A/L/B/C", **global_null(m)), dict(arms="A/O/OC", **global_null(m, ("A", "O", "OC")))])
    gn.to_csv(OUT / "p3_global_null.csv", index=False)
    show("P3 global null", gn, index=False)
    nf = noise_floor(m)
    nf.to_csv(OUT / "p4_noise_floor.csv", index=False)
    show("P4 noise floor", nf, index=False)
    vd = variance_decomposition(m)
    vd.to_csv(OUT / "p5_variance.csv")
    show("P5 variance decomposition", vd)
    rb = robustness(m, m_abs)
    rb.to_csv(OUT / "p6_robustness.csv", index=False)
    key = rb[((rb.model == "qwen35_9b") & rb.contrast.isin(["B-A", "L-A", "C-A"])) |
             ((rb.model == "qwen38") & rb.contrast.isin(["L-A", "B-A", "C-A"])) |
             ((rb.model == "gemma4_31b") & rb.contrast.isin(["L-A", "O-A"])) |
             ((rb.model == "gemma4_12b") & rb.contrast.isin(["OB-A", "O-A", "B-A"]))]
    key = key.assign(v=lambda d: d.apply(lambda r: f"{r['diff']:+.3f} (p{r.p:.3f}, n{r.n_tasks})", axis=1))
    md.append("## P6 robustness\n\n" + key.pivot_table(index=["model", "contrast"], columns=["set", "variant", "tests"],
                                                       values="v", aggfunc="first").to_markdown() + "\n")
    groups = {mo: ("reasoning" if mo in REASONING else "no reasoning") for mo in ORDER}
    for label, mm in (("original", m), ("ABS", m_abs)):
        sg = subgroup(per_model_effects(task_rates(mm)), groups)
        sg.to_csv(OUT / f"s_reasoning_{label}.csv", index=False)
        show(f"S subgroups reasoning vs not ({label})", sg, index=False)
    lo = leave_one_out(eff, ["B-A", "L-A", "B-L", "C-B", "O-A", "OC-A"])
    show("S leave one model out", lo.groupby("contrast").agg(min_pooled=("pooled", "min"), max_pooled=("pooled", "max"),
                                                             min_p=("p", "min"), max_p=("p", "max")))
    lt = leave_task_out(m, "qwen35_9b", "B", "A")
    md.append(f"## S leave one task out, Qwen3.5-9B B-A\n\nrange {lt['diff'].min():.3f} to {lt['diff'].max():.3f}\n")
    show("S without the 5 memorized tasks", meta(per_model_effects(task_rates(m[~m.instance_id.isin(MEMORIZED)])))[
        ["contrast", "pooled", "ci_lo", "ci_hi", "p", "I2"]], index=False)
    bd = by_delivery(m)
    bd.to_csv(OUT / "d_by_delivery.csv", index=False)
    pooled = []
    for st in ("given", "empty"):
        x = bd[(bd.stratum == st)].dropna(subset=["se"])
        mt_st = meta(x)
        mt_st.insert(0, "stratum", st)
        pooled.append(mt_st)
        for grp, members in (("reasoning", REASONING), ("no reasoning", set(ORDER) - REASONING)):
            y = x[x.model.isin(members)]
            if y.model.nunique() >= 2:
                mg = meta(y)
                mg.insert(0, "stratum", f"{st} / {grp}")
                pooled.append(mg)
    pooled = pd.concat(pooled)
    pooled.to_csv(OUT / "d_pooled_by_delivery.csv", index=False)
    show("D delivery share per model", pd.read_csv(OUT / "delivery.csv").groupby("model")[["structure_given", "identical_LBC"]].mean().reindex(ORDER))
    show("D pooled contrasts by delivery stratum", pooled[["stratum", "contrast", "k", "pooled", "ci_lo", "ci_hi", "p", "I2"]], index=False)
    v = bd.assign(v=lambda d: d.apply(lambda r: f"{r['diff']:+.3f} (n{r.n_tasks}, p{r.p:.2f})", axis=1))
    md.append("## D per model and stratum\n\n" + v.pivot_table(index=["model", "stratum"], columns="contrast", values="v",
                                                                aggfunc="first").to_markdown() + "\n")
    pc = placebo_calibration(bd)
    pc.to_csv(OUT / "d_placebo.csv", index=False)
    show("D placebo calibration", pc, index=False)
    r = rq3()
    r.to_csv(OUT / "rq3_models.csv", index=False)
    show("RQ3 across models (exact permutation, Holm)", r, index=False)
    (OUT / "report_stats.md").write_text("\n".join(md))
    print("\n".join(md))



if __name__ == "__main__":
    main()
