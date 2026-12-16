"""Seeded selection, stratified by difficulty and capped per repository, of SWE-bench Verified tasks.

Outputs two files so that gold-patch information can never leak into prompts:
  - tasks_<name>.csv       : what the agent pipeline may see (ids, repo, commit, difficulty)
  - eval_only_<name>.csv   : gold-patch metadata (files/functions touched), for evaluation only

Selection uses only benchmark metadata (repo, human difficulty annotation, gold patch
size), never treatment outcomes. Run:  uv run python -m nca.select_tasks --help
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path

import pandas as pd

from nca.patch_metrics import patch_stats

DATA = Path(__file__).resolve().parents[2] / "data"
DEFAULT_DIFFICULTIES = ["<15 min fix", "15 min - 1 hour", "1-4 hours"]
# The 5 pilot tasks were drawn on 19 Nov (seed 2026, easy+medium) and used to develop the
# pipeline; they are kept fixed and excluded from the evaluation sets.
PILOT_IDS = ["django__django-15127", "sympy__sympy-13031", "sphinx-doc__sphinx-9320",
             "matplotlib__matplotlib-22719", "scikit-learn__scikit-learn-10844"]


def allocate(counts: pd.Series, n: int, cap_share: float, min_per_repo: int) -> dict[str, int]:
    """Largest-remainder proportional allocation with a cap on any single repo."""
    counts = counts[counts > 0]
    cap = max(1, math.floor(cap_share * n))
    alloc = {r: 0 for r in counts.index}
    # guarantee a minimum for repos that can supply it
    for r, c in counts.items():
        alloc[r] = min(min_per_repo, c)
    remaining = n - sum(alloc.values())
    while remaining > 0:
        open_repos = [r for r in counts.index if alloc[r] < min(cap, counts[r])]
        if not open_repos:
            break
        total = sum(counts[r] for r in open_repos)
        quotas = {r: remaining * counts[r] / total for r in open_repos}
        floors = {r: min(math.floor(q), min(cap, counts[r]) - alloc[r]) for r, q in quotas.items()}
        if sum(floors.values()) == 0:  # hand out one by largest remainder
            r = max(open_repos, key=lambda r: quotas[r] - math.floor(quotas[r]))
            alloc[r] += 1
            remaining -= 1
            continue
        for r, f in floors.items():
            alloc[r] += f
            remaining -= f
    return {r: k for r, k in alloc.items() if k > 0}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--seed", type=int, default=2026)
    ap.add_argument("--n-per-stratum", type=int, default=10, help="core tasks per difficulty stratum")
    ap.add_argument("--n-reserve-per-stratum", type=int, default=10, help="frozen reserve tasks per stratum")
    ap.add_argument("--difficulties", nargs="+", default=DEFAULT_DIFFICULTIES)
    ap.add_argument("--max-gold-files", type=int, default=3, help="drop tasks whose gold patch touches more files")
    ap.add_argument("--cap-share", type=float, default=0.35, help="max share of a stratum from one repo")
    ap.add_argument("--min-per-repo", type=int, default=0)
    ap.add_argument("--min-repo-size", type=int, default=5, help="ignore repos with fewer eligible tasks")
    ap.add_argument("--out", type=Path, default=DATA / "selection")
    args = ap.parse_args()

    df = pd.read_parquet(DATA / "swebench_verified_v2.parquet")
    stats = pd.DataFrame([patch_stats(p) for p in df.patch])
    df = pd.concat([df.reset_index(drop=True), stats], axis=1)

    elig = df[df.difficulty.isin(args.difficulties) & (df.n_files <= args.max_gold_files)]
    sizes = elig.repo.value_counts()
    elig = elig[elig.repo.isin(sizes[sizes >= args.min_repo_size].index)]
    elig = elig.sample(frac=1.0, random_state=args.seed).reset_index(drop=True)
    pool = elig[~elig.instance_id.isin(PILOT_IDS)]

    def draw(sub: pd.DataFrame, n: int) -> tuple[list[str], dict[str, int]]:
        """Repo-capped proportional draw; top up from the largest repos if the cap blocks n."""
        # Diversity floor: the n//2 largest repos of the stratum get one task each, the rest is
        # allocated proportionally to repo size (capped), so the set stays close to the benchmark's
        # repo mix without being dominated by django/sympy.
        counts = sub.repo.value_counts()
        floor_repos = list(counts.index[: n // 2])
        rest = sub[~sub.instance_id.isin([sub[sub.repo == r].instance_id.iloc[0] for r in floor_repos])]
        alloc = {r: 1 for r in floor_repos}
        for r, k in allocate(rest.repo.value_counts(), n - len(floor_repos), args.cap_share, 0).items():
            alloc[r] = min(alloc.get(r, 0) + k, max(1, int(args.cap_share * n)), counts[r])
        while sum(alloc.values()) < min(n, len(sub)):
            counts = sub.repo.value_counts()
            r = max((r for r in counts.index if alloc.get(r, 0) < counts[r]),
                    key=lambda r: counts[r] - alloc.get(r, 0))
            alloc[r] = alloc.get(r, 0) + 1
        ids = [i for r, k in alloc.items() for i in sub[sub.repo == r].instance_id.head(k)]
        return ids, alloc

    sets = {"main": [], "reserve": []}
    allocation = {}
    for diff in args.difficulties:
        sub = pool[pool.difficulty == diff]
        core, a1 = draw(sub, args.n_per_stratum)
        reserve, a2 = draw(sub[~sub.instance_id.isin(core)], args.n_reserve_per_stratum)
        sets["main"] += core
        sets["reserve"] += reserve
        allocation[diff] = {"main": a1, "reserve": a2, "eligible": int(len(sub))}

    args.out.mkdir(parents=True, exist_ok=True)
    visible_cols = ["instance_id", "repo", "base_commit", "version", "difficulty"]
    gold_cols = ["instance_id", "n_files", "added", "removed", "n_hunks", "gold_files", "gold_functions"]
    for name, ids in [("pilot", PILOT_IDS), *sets.items()]:
        sub = df.set_index("instance_id").loc[ids].reset_index()
        sub["order"] = range(len(sub))
        sub[["order", *visible_cols]].to_csv(args.out / f"tasks_{name}.csv", index=False)
        (args.out / f"ids_{name}.txt").write_text("\n".join(ids) + "\n")
        g = sub[gold_cols].copy()
        g["gold_files"] = g.gold_files.map(json.dumps)
        g["gold_functions"] = g.gold_functions.map(json.dumps)
        g.to_csv(args.out / f"eval_only_{name}.csv", index=False)

    report = {
        "seed": args.seed,
        "criteria": {k: (str(v) if isinstance(v, Path) else v) for k, v in vars(args).items()},
        "eligible_tasks": int(len(pool)),
        "allocation_per_stratum": allocation,
        "pilot": PILOT_IDS,
        "main": sets["main"],
        "reserve": sets["reserve"],
    }
    (args.out / "selection_report.json").write_text(json.dumps(report, indent=2))
    print(json.dumps({k: v for k, v in report.items() if k not in ("main", "reserve")}, indent=2))


if __name__ == "__main__":
    main()
