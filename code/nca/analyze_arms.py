"""Join agent runs, evaluation results and gold metadata into one table, then run the
pre-registered paired comparisons.

Inputs
  runs/<run>/<arm>/r<k>/...            from cluster/arms.py (copied by pull_results.sh)
  eval/<run>_<arm>_r<k>/<iid>/result.json   from cluster/evaluate.py
  data/selection/eval_only_<set>.csv   gold files/functions (evaluation only)
  data/swebench_verified_v2.parquet    gold patches (evaluation only)

Outputs (in runs/<run>/analysis/)
  runs.csv     one row per (instance, arm, repeat), tokens split by phase
               (fix, localization, B extraction call) and in total
  tasks.csv    per-task means per arm (resolve rate etc.)
  tests.json   summary per arm, cost relative to A, pre-registered paired permutation
               tests on per-task resolve rate (Holm over PRIMARY), exploratory paired
               tests on SECONDARY metrics (Holm within that family), power note

Usage: uv run python -m nca.analyze_arms <run> --set main
"""
from __future__ import annotations

import argparse
import json
import random
import re
from pathlib import Path

import pandas as pd

from nca.exact_funcs import exact_functions

MODEL_FAILURES = {"patch_apply_failed"}  # evaluation "errors" caused by the submitted patch itself
from nca.patch_metrics import compare_to_gold, localization_scores
from nca.trajectory import load, stats

DATA = Path(__file__).resolve().parents[2] / "data"
RES = DATA / "results"
ARMS = ["A", "L", "B", "C", "C2", "D"]  # display order; D = arm of the 22 Nov pilot
MAIN_ARMS = {"A", "L", "B", "C"}       # pre-registered design; C2 is analysed separately
COMPARISONS = [("L", "A"), ("B", "L"), ("C", "L"), ("C", "B"), ("B", "A"), ("C", "A")]
PRIMARY = {("L", "A"), ("B", "L"), ("C", "L"), ("C", "B")}
# Exploratory / secondary outcomes: same paired test, same 4 comparisons, own Holm family.
SECONDARY = ["agent_churn", "extra_functions_exact", "func_exact_f1", "total_tokens"]



def norm_fn(fn: str) -> str:
    path, _, qual = fn.partition("::")
    return f"{path.strip().removeprefix('/testbed/').lstrip('./')}::{qual.strip()}"


def manipulation(traj: dict, targets: list[str]) -> dict:
    """Did the fix phase look at the functions it was told about?"""
    if not targets:
        return {"targets": 0, "targets_mentioned": None}
    text = " ".join(" ".join(str(a.get("command", "")) for a in (m.get("extra") or {}).get("actions") or [])
                    + " " + (m.get("reasoning_content") or "") + " " + str(m.get("content") or "")
                    for m in traj["messages"] if m.get("role") == "assistant")
    names = {t.split("::")[-1].split(".")[-1] for t in targets}
    hit = sum(bool(re.search(rf"\b{re.escape(n)}\b", text)) for n in names)
    return {"targets": len(names), "targets_mentioned": hit / len(names)}


def phase_tokens(path: Path) -> dict:
    """Tokens / steps / time of the localization phase (shared by L, B and C of one repeat)."""
    if not path.exists():
        return {}
    s = stats(load(path))
    return {"loc_prompt_tokens": s["prompt_tokens"], "loc_completion_tokens": s["completion_tokens"],
            "loc_seconds": s["seconds"], "loc_reasoning_chars": s["reasoning_chars"]}


def extraction_tokens(path: Path) -> dict:
    """Tokens of the single LLM structure-extraction call (arm B only)."""
    usage = (json.loads(path.read_text()).get("usage") or {}) if path.exists() else {}
    return {"extract_prompt_tokens": usage.get("prompt_tokens") or 0,
            "extract_completion_tokens": usage.get("completion_tokens") or 0}


def add_totals(df: pd.DataFrame) -> pd.DataFrame:
    """Full cost of one episode: fix + localization (L/B/C) + extraction call (B)."""
    for c in ["loc_prompt_tokens", "loc_completion_tokens", "extract_prompt_tokens", "extract_completion_tokens"]:
        df[c] = df.get(c, pd.Series(0, index=df.index)).fillna(0).astype(int)
    df["fix_tokens"] = df.prompt_tokens + df.completion_tokens
    df["loc_tokens"] = df.loc_prompt_tokens + df.loc_completion_tokens
    df["extract_tokens"] = df.extract_prompt_tokens + df.extract_completion_tokens
    df["total_prompt_tokens"] = df.prompt_tokens + df.loc_prompt_tokens + df.extract_prompt_tokens
    df["total_completion_tokens"] = df.completion_tokens + df.loc_completion_tokens + df.extract_completion_tokens
    df["total_tokens"] = df.total_prompt_tokens + df.total_completion_tokens
    df["total_steps"] = df.steps + df.get("loc_steps", pd.Series(0, index=df.index)).fillna(0)
    return df


def _names(xs) -> set[str]:
    return {str(x).split("::")[-1].split(".")[-1] for x in (xs or [])}


def _f1(ref: set, pred: set) -> float | None:
    if not ref and not pred:
        return None  # nothing to judge
    tp = len(ref & pred)
    p = tp / len(pred) if pred else 0.0
    r = tp / len(ref) if ref else 0.0
    return 2 * p * r / (p + r) if p + r else 0.0


def b_agreement(loc_dir: Path) -> dict:
    """RQ3: accuracy of the model's own structural analysis (B) for this task and repeat, against
    the deterministic reference on the same code, i.e. the structure arm C receives (calls and
    writes from ast, callers from PyCG; validated on 25 real functions). Runs made before 22 Nov
    stored ast-only C and PyCG in struct_D.json: callers are then taken from struct_D.
    Names are compared by their last component."""
    def load(name):
        f = loc_dir / name
        return json.loads(f.read_text()) if f.exists() else None
    b, c, d = load("struct_B.json"), load("struct_C.json"), load("struct_D.json")
    if not b or not c:
        return {}
    bi = {i["id"]: i for i in b.get("parsed", [])}
    ci = {i["id"]: i for i in c.get("items", [])}
    callers = ci if "pycg" in c else ({i["id"]: i for i in d.get("items", [])} if d else {})
    scores = {"calls": [], "called_by": [], "writes": []}
    for fid, ref in ci.items():
        bb = bi.get(fid, {})
        for fld in ("calls", "writes"):
            s = _f1(_names(ref.get(fld)), _names(bb.get(fld)))
            if s is not None:
                scores[fld].append(s)
        if fid in callers:
            s = _f1(_names(callers[fid].get("called_by")), _names(bb.get("called_by")))
            if s is not None:
                scores["called_by"].append(s)
    out = {f"b_agree_{k}": sum(v) / len(v) for k, v in scores.items() if v}
    vals = [x for v in scores.values() for x in v]
    if vals:
        out["b_agree"] = sum(vals) / len(vals)
    return out


def rq3(df: pd.DataFrame) -> dict:
    """Is the model's own structural accuracy (b_agree, per task and repeat) associated with
    repair success? Reported per arm that saw the same localization: point-biserial correlation
    and a permutation test on the difference of mean b_agree between resolved and unresolved
    episodes. Cross-model questions use the warehouse (one row per model)."""
    out = {}
    if "b_agree" not in df:
        return out
    for arm, g in df[df.b_agree.notna() & df.resolved.notna()].groupby("arm"):
        y = g.resolved.astype(float).tolist()
        x = g.b_agree.tolist()
        if len(set(y)) < 2 or len(x) < 10:
            continue
        diff = g[g.resolved.astype(bool)].b_agree.mean() - g[~g.resolved.astype(bool)].b_agree.mean()
        rng = random.Random(0)
        hits = 0
        for _ in range(5000):
            yy = y[:]
            rng.shuffle(yy)
            a = [xi for xi, yi in zip(x, yy) if yi == 1.0]
            b = [xi for xi, yi in zip(x, yy) if yi == 0.0]
            hits += abs(sum(a) / len(a) - sum(b) / len(b)) >= abs(diff) - 1e-12
        out[arm] = {"n": len(g), "mean_b_agree_resolved_minus_unresolved": round(diff, 3),
                    "corr": round(pd.Series(x).corr(pd.Series(y)), 3), "p_perm": round((hits + 1) / 5001, 4)}
    return out


def collect(run: str, set_name: str) -> pd.DataFrame:
    run_dir = RES / "runs" / run
    gold = pd.read_csv(DATA / "selection" / f"eval_only_{set_name}.csv").set_index("instance_id")
    ds = pd.read_parquet(DATA / "swebench_verified_v2.parquet").set_index("instance_id")
    patches = ds.patch
    rows = []
    for traj_path in sorted(run_dir.glob("*/r*/*/*.traj.json")):
        arm, rep, iid = traj_path.parts[-4], int(traj_path.parts[-3][1:]), traj_path.parts[-2]
        if arm not in ARMS or iid not in gold.index:
            continue
        traj = load(traj_path)
        s = stats(traj)
        res_file = RES / "eval" / f"{run}_{arm}_r{rep}" / iid / "result.json"
        # an evaluation that failed for infrastructure reasons (e.g. image download) is MISSING,
        # never "unresolved": it must be re-run, not counted. A patch that does not apply is the
        # model's failure (code snippet, prose, malformed diff): unresolved, as in SWE-bench.
        res = json.loads(res_file.read_text()) if res_file.exists() else {}
        err = res.get("error")
        resolved = (None if not res or (err and err not in MODEL_FAILURES)
                    else False if err else res.get("resolved"))
        g_files = json.loads(gold.loc[iid, "gold_files"])
        g_exact = set(json.loads(gold.loc[iid, "gold_functions_exact"])) if "gold_functions_exact" in gold else set()
        a_exact = exact_functions(s["submission"], ds.loc[iid, "repo"], ds.loc[iid, "base_commit"])
        row = {"instance_id": iid, "arm": arm, "repeat": rep, "resolved": resolved,
               **{k: s[k] for k in ("exit_status", "steps", "prompt_tokens", "completion_tokens",
                                     "peak_prompt_tokens", "seconds", "reasoning_chars", "format_errors",
                                     "context_overflow")},
               "suspicious": json.dumps(s["suspicious_commands"]) if s["suspicious_commands"] else "",
               "susp_network": "network" in s["suspicious_commands"],
               "susp_git_history": "git_history" in s["suspicious_commands"],
               **compare_to_gold(s["submission"], patches[iid]),
               "func_exact_f1": localization_scores(a_exact, g_exact)["f1"] if g_exact else None,
               "extra_functions_exact": len(set(a_exact) - g_exact)}
        if arm != "A":
            loc_dir = run_dir / "loc" / f"r{rep}" / iid
            loc = json.loads((loc_dir / "loc.json").read_text()) if (loc_dir / "loc.json").exists() else {}
            span = json.loads((loc_dir / "span.json").read_text()) if (loc_dir / "span.json").exists() else {}
            lf = localization_scores(loc.get("files", []), g_files)
            lfn = localization_scores([norm_fn(f) for f in loc.get("functions", [])], g_exact)
            row |= {"loc_steps": loc.get("steps"), "loc_file_f1": lf["f1"], "loc_file_hit1": lf.get("hit@1"),
                    "loc_func_f1": lfn["f1"], "loc_func_hit5": lfn.get("hit@5"),
                    **manipulation(traj, span.get("targets", [])), **phase_tokens(loc_dir / "loc.traj.json"),
                    **b_agreement(loc_dir)}
            if arm == "B":
                row |= extraction_tokens(loc_dir / "struct_B.json")
        rows.append(row)
    return add_totals(pd.DataFrame(rows))


def perm_test(diff: list[float], n: int = 20000, seed: int = 0) -> float:
    """Two-sided paired sign-flip permutation test on per-task differences."""
    obs = abs(sum(diff))
    rng = random.Random(seed)
    hits = sum(abs(sum(d if rng.random() < 0.5 else -d for d in diff)) >= obs - 1e-12 for _ in range(n))
    return (hits + 1) / (n + 1)


def holm(pvals: dict) -> dict:
    order = sorted(pvals, key=pvals.get)
    m, out, running = len(order), {}, 0.0
    for i, k in enumerate(order):
        running = max(running, min(1.0, (m - i) * pvals[k]))
        out[k] = running
    return out


def complete_blocks(df: pd.DataFrame) -> pd.DataFrame:
    """Keep only (task, repeat) blocks evaluated in EVERY arm present, so all arms are compared
    on exactly the same repeats; a missing evaluation drops the whole block, never one arm."""
    arms = set(df.arm)
    ok = df[df.resolved.notna()].groupby(["instance_id", "repeat"]).arm.agg(lambda a: set(a) >= arms)
    keep = ok[ok].index
    return df.set_index(["instance_id", "repeat"]).loc[lambda x: x.index.isin(keep)].reset_index()


def coverage(df: pd.DataFrame) -> dict:
    """How much of the planned design has an evaluation; reported next to every test."""
    blocks = df.groupby(["instance_id", "repeat"]).ngroups
    full = complete_blocks(df).groupby(["instance_id", "repeat"]).ngroups
    return {"episodes": int(len(df)), "missing_evaluations": int(df.resolved.isna().sum()),
            "blocks": int(blocks), "complete_blocks": int(full),
            "complete_share": round(full / blocks, 3) if blocks else 0.0}


def task_means(df: pd.DataFrame) -> pd.DataFrame:
    """Per-task, per-arm means over the complete (task, repeat) blocks: the unit of the paired tests."""
    num = complete_blocks(df)
    num = num.assign(resolved=num.resolved.astype(float))
    return num.groupby(["instance_id", "arm"]).mean(numeric_only=True).reset_index()


def paired_tests(tasks: pd.DataFrame, metric: str, comparisons=COMPARISONS, family=PRIMARY) -> dict:
    """Paired sign-flip tests of `metric` between arms; Holm over the comparisons in `family`."""
    wide = tasks.pivot(index="instance_id", columns="arm", values=metric)
    tests, pvals = {}, {}
    for x, y in comparisons:
        if x in wide and y in wide:
            paired = wide[[x, y]].dropna()
            d = (paired[x] - paired[y]).tolist()
            p = perm_test(d) if d else None
            tests[f"{x}-{y}"] = {"n_tasks": len(d), "mean_diff": sum(d) / len(d) if d else None, "p": p,
                                 "wins": sum(v > 0 for v in d), "losses": sum(v < 0 for v in d)}
            if (x, y) in family and p is not None:
                pvals[f"{x}-{y}"] = p
    for k, v in holm(pvals).items():
        tests[k]["p_holm"] = v
    return tests


def secondary_tests(tasks: pd.DataFrame, metrics=SECONDARY) -> dict:
    """Exploratory: PRIMARY comparisons on each secondary metric, Holm over the whole family."""
    out = {m: paired_tests(tasks, m, [c for c in COMPARISONS if c in PRIMARY], family=set()) for m in metrics}
    adj = holm({(m, c): t["p"] for m, ts in out.items() for c, t in ts.items() if t["p"] is not None})
    for (m, c), v in adj.items():
        out[m][c]["p_holm_family"] = v
    return out


def power_note(tasks: pd.DataFrame) -> dict:
    """Tasks solved in every episode or in none carry no information for a paired difference."""
    rate = tasks.groupby("instance_id").resolved.mean()
    return {"n_tasks": len(rate), "always_solved": int((rate == 1).sum()), "never_solved": int((rate == 0).sum()),
            "informative": int(((rate > 0) & (rate < 1)).sum())}


def cost_table(df: pd.DataFrame) -> pd.DataFrame:
    """Mean tokens per episode by phase and arm, and total cost relative to arm A."""
    cols = ["fix_tokens", "loc_tokens", "extract_tokens", "total_prompt_tokens", "total_completion_tokens",
            "total_tokens", "steps", "total_steps"]
    cost = df.groupby("arm")[cols].mean()
    if "A" in cost.index:
        cost["total_vs_A"] = cost.total_tokens / cost.loc["A", "total_tokens"]
        cost["fix_vs_A"] = cost.fix_tokens / cost.loc["A", "fix_tokens"]
    cost["tokens_per_resolved"] = df.groupby("arm").total_tokens.sum() / df.resolved.astype(float).groupby(df.arm).sum()
    return cost.reindex([a for a in ARMS if a in cost.index])


def summarize(df: pd.DataFrame) -> pd.DataFrame:
    num = df.assign(resolved=df.resolved.astype(float))
    return num.groupby("arm").agg(
        runs=("resolved", "size"), resolve_rate=("resolved", "mean"), steps=("steps", "mean"),
        churn=("agent_churn", "mean"), func_exact_f1=("func_exact_f1", "mean"),
        extra_functions=("extra_functions_exact", "mean"), churn_ratio=("churn_ratio", "median"),
        extra_src_files=("extra_src_files", "mean"), file_f1=("file_overlap", "mean"),
        reasoning_chars=("reasoning_chars", "mean"), total_tokens=("total_tokens", "mean"),
        overflow=("context_overflow", "sum"), format_errors=("format_errors", "sum")).round(3)


def exploratory_c2(df: pd.DataFrame) -> dict | None:
    """C2 vs C on the (task, repeat) blocks evaluated in both: exploratory, own test, no Holm family."""
    sub = df[df.arm.isin({"C", "C2"})]
    if set(sub.arm) != {"C", "C2"}:
        return None
    tasks = task_means(sub)
    return {"coverage": coverage(sub), "tests": paired_tests(tasks, "resolved", [("C2", "C")], family=set()),
            "secondary": {m: paired_tests(tasks, m, [("C2", "C")], family=set()) for m in SECONDARY}}


def analyze(df: pd.DataFrame) -> dict:
    """All per-run statistics, as stored in tests.json. The pre-registered tests use only the
    main arms; summaries and costs include every arm present."""
    c2 = exploratory_c2(df)
    df_all, df = df, df[df.arm.isin(MAIN_ARMS)]
    tasks = task_means(df)
    return {"coverage": coverage(df), "exploratory_C2": c2,
            "summary_all_arms": summarize(df_all).reindex([a for a in ARMS if a in set(df_all.arm)]).reset_index().to_dict("records"),
            "summary": summarize(df).reset_index().to_dict("records"),
            "cost": cost_table(df).round(3).reset_index().to_dict("records"),
            "tests": paired_tests(tasks, "resolved"),
            "secondary_tests_exploratory": secondary_tests(tasks),
            "power": power_note(tasks),
            "rq3": rq3(complete_blocks(df))}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("run")
    ap.add_argument("--set", default="main")
    a = ap.parse_args()
    df = collect(a.run, a.set)
    out = RES / "runs" / a.run / "analysis"
    out.mkdir(parents=True, exist_ok=True)
    df.to_csv(out / "runs.csv", index=False)
    task_means(df).to_csv(out / "tasks.csv", index=False)
    res = analyze(df)
    (out / "tests.json").write_text(json.dumps(res, indent=2))
    print(summarize(df).to_string())
    print(cost_table(df).round(2).to_string())
    print(json.dumps({k: res[k] for k in ("tests", "power")}, indent=2))

if __name__ == "__main__":
    main()
