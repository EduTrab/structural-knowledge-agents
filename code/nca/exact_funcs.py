"""Exact attribution of a patch to the functions it changes.

Hunk headers (`@@ ... @@ def foo`) only name the *preceding* definition, so an edit in a
method is often attributed to the wrong function or to none (pilot: correct patches got
function F1 = 0). Here every removed line, and every insertion point, is mapped to the
innermost enclosing function / class / <module> in the PRE-patch file at the task's base
commit, using the same `ast` extractor as condition C. Ids: "path::Qualified.name".

Base-commit sources are fetched once from GitHub (public repositories) and cached under
data/ext/src_cache/. Evaluation only: never used in prompts.

CLI: uv run python -m nca.exact_funcs --set main   (adds gold_functions_exact to eval_only_<set>.csv)
"""
from __future__ import annotations

import argparse
import json
import time
import urllib.request
from pathlib import Path

import pandas as pd

from nca.patch_metrics import _is_test_path, changed_old_lines, parse_patch
from nca.structure import enclosing_functions

DATA = Path(__file__).resolve().parents[2] / "data"
CACHE = DATA / "ext" / "src_cache"


def source_at(repo: str, commit: str, path: str) -> str | None:
    f = CACHE / repo / commit / path
    if f.exists():
        return f.read_text(errors="replace")
    url = f"https://raw.githubusercontent.com/{repo}/{commit}/{path}"
    for attempt in range(3):
        try:
            with urllib.request.urlopen(url, timeout=30) as r:
                text = r.read().decode("utf-8", errors="replace")
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text)
            return text
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
        except Exception:
            pass
        time.sleep(2 * (attempt + 1))
    return None


def exact_functions(patch: str, repo: str, commit: str, include_tests: bool = False) -> list[str]:
    if not patch or not patch.strip():
        return []
    out: set[str] = set()
    new_files = {f.path for f in parse_patch(patch) if f.is_added_file}
    for path, lines in changed_old_lines(patch).items():
        if not path.endswith(".py") or (not include_tests and _is_test_path(path)):
            continue
        if path in new_files:
            out.add(f"{path}::<new file>")
            continue
        src = source_at(repo, commit, path)
        if src is None:
            continue
        try:
            out.update(enclosing_functions(src, path, lines))
        except SyntaxError:
            out.add(f"{path}::<unparsable>")
    return sorted(out)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--set", nargs="+", default=["pilot", "main", "reserve"])
    a = ap.parse_args()
    ds = pd.read_parquet(DATA / "swebench_verified_v2.parquet").set_index("instance_id")
    for name in a.set:
        f = DATA / "selection" / f"eval_only_{name}.csv"
        df = pd.read_csv(f)
        df["gold_functions_exact"] = [
            json.dumps(exact_functions(ds.loc[i, "patch"], ds.loc[i, "repo"], ds.loc[i, "base_commit"]))
            for i in df.instance_id]
        df.to_csv(f, index=False)
        print(name, "done:", sum(df.gold_functions_exact != "[]"), "/", len(df), "with functions")


if __name__ == "__main__":
    main()
