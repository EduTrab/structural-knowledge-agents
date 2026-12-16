"""Score the contamination probe of Part 2 (cluster/part1.py --bench contam).

The model saw only the repository name and the issue text and guessed the files to change.
Gold files come from the evaluation-only selection files and are read only here.

A file can be guessed without memorization when the issue names it, so every task is also
marked "mentioned" if the issue contains a gold file's path, its dotted module name or its
file name. Accuracy well above chance on issues that do NOT mention the file is the
contamination signal; compare it with the localization phase, which sees the repository.

Usage: uv run python -m nca.contam_score <part1 run name>   (e.g. qwen38_contam_part1)
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import pandas as pd

DATA = Path(__file__).resolve().parents[2] / "data"
RES = DATA / "results"


def norm(p: str) -> str:
    return p.strip().removeprefix("/testbed/").lstrip("./")


def mentioned(issue: str, gold_files: list[str]) -> bool:
    text = issue.lower()
    for f in gold_files:
        f = norm(f).lower()
        dotted = f.removesuffix(".py").replace("/", ".")
        if f in text or dotted in text or f.rsplit("/", 1)[-1] in text:
            return True
    return False


def score(records: list[dict], gold: pd.DataFrame, issues: pd.Series) -> pd.DataFrame:
    rows = []
    for r in records:
        iid = r["id"]
        if iid not in gold.index:
            continue
        g = {norm(f) for f in json.loads(gold.loc[iid, "gold_files"])}
        guess = [norm(f) for f in (r.get("parsed") or [])]
        rows.append({"instance_id": iid, "parsed": r.get("parsed") is not None,
                     "hit1": bool(guess) and guess[0] in g, "hit3": any(f in g for f in guess),
                     "mentioned": mentioned(issues[iid], sorted(g))})
    return pd.DataFrame(rows)


def summary(df: pd.DataFrame) -> dict:
    def block(d):
        return {"n": int(len(d)), "hit1": round(float(d.hit1.mean()), 3) if len(d) else None,
                "hit3": round(float(d.hit3.mean()), 3) if len(d) else None}
    return {"all": block(df), "issue_mentions_file": block(df[df.mentioned]),
            "issue_does_not_mention_file": block(df[~df.mentioned]),
            "unparsed": int((~df.parsed).sum())}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("run")
    a = ap.parse_args()
    run_dir = RES / "part1" / a.run
    records = [json.loads(l) for l in (run_dir / "contam_files.jsonl").read_text().splitlines() if l.strip()]
    gold = pd.concat([pd.read_csv(DATA / "selection" / f"eval_only_{s}.csv") for s in ("main", "reserve")])
    gold = gold.drop_duplicates("instance_id").set_index("instance_id")
    issues = pd.read_parquet(DATA / "swebench_verified_v2.parquet").set_index("instance_id").problem_statement
    df = score(records, gold, issues)
    df.to_csv(run_dir / "contam_scores.csv", index=False)
    out = summary(df)
    (run_dir / "contam_scores.json").write_text(json.dumps(out, indent=2))
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
