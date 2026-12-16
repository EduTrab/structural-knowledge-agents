"""Patch-size and localization metrics, independent of the experimental condition.

- patch_stats(diff)              : files, lines added/removed, hunks, touched files/functions
- localization_scores(pred, gold): precision/recall/F1 + hit@k for files or functions
- compare_to_gold(agent, gold)   : patch-precision summary of an agent patch vs the gold patch

Function attribution comes in two levels:
  * approximate: from the hunk header context (`@@ ... @@ def foo(`), needs no source;
  * exact: `nca.structure.enclosing_functions(source, lines)` on the pre-patch file.
Gold-patch data must only be used for evaluation, never in prompts.
"""
from __future__ import annotations

import re
from collections.abc import Iterable, Sequence

from unidiff import PatchSet
from unidiff.errors import UnidiffParseError

_DEF_RE = re.compile(r"^\s*(?:async\s+)?(def|class)\s+([A-Za-z_]\w*)")
_HUNK_RE = re.compile(r"^@@ -\d+(?:,(\d+))? \+\d+(?:,(\d+))? @@")


def _trim_hunks(patch_text: str) -> str:
    """Drop lines after a hunk's declared length until the next header, as `git apply` does.

    Agents sometimes leave stray lines after a hunk; git ignores them (the evaluation applies
    the patch), unidiff refuses the whole patch. Trimming makes the metrics see the patch that
    was actually evaluated.
    """
    out, old_left, new_left, skipping = [], 0, 0, False
    for line in patch_text.splitlines(keepends=True):
        m = _HUNK_RE.match(line)
        if m:
            old_left = int(m.group(1)) if m.group(1) is not None else 1
            new_left = int(m.group(2)) if m.group(2) is not None else 1
            skipping = False
            out.append(line)
        elif old_left > 0 or new_left > 0:
            if line.startswith("-"):
                old_left -= 1
            elif line.startswith("+"):
                new_left -= 1
            elif line.startswith("\\"):
                pass  # "\ No newline at end of file"
            else:
                old_left -= 1
                new_left -= 1
            out.append(line)
        elif line.startswith(("diff ", "--- ", "+++ ", "index ", "new file", "deleted file",
                              "similarity", "rename ", "old mode", "new mode")):
            skipping = False
            out.append(line)
        elif not skipping and line.startswith("\\"):
            out.append(line)
        else:
            skipping = True  # stray line outside any hunk
    return "".join(out)


UNPARSABLE: list[str] = []  # patches neither unidiff nor the git-style trim could read (reported, not fatal)


def parse_patch(patch_text: str) -> PatchSet:
    """unidiff, then the git-style trim of lines beyond each hunk's declared length; a patch that is
    still malformed (a weak model's hand-written diff) yields an empty PatchSet, so its metrics are
    zero/missing instead of crashing the whole analysis. Such patches also fail `git apply`."""
    try:
        return PatchSet(patch_text)
    except UnidiffParseError:
        pass
    try:
        return PatchSet(_trim_hunks(patch_text))
    except UnidiffParseError:
        UNPARSABLE.append(patch_text[:200])
        return PatchSet("")


def _is_test_path(path: str) -> bool:
    p = path.lower()
    return "/tests/" in p or p.startswith("tests/") or "/test_" in p or p.split("/")[-1].startswith("test_") or p.endswith("_test.py") or "/testing/" in p


def changed_old_lines(patch_text: str) -> dict[str, list[int]]:
    """Map file -> line numbers in the ORIGINAL file that were removed or next to an insertion."""
    out: dict[str, list[int]] = {}
    for f in parse_patch(patch_text):
        lines: list[int] = []
        for h in f:
            last_old = h.source_start
            for ln in h:
                if ln.is_removed:
                    lines.append(ln.source_line_no)
                    last_old = ln.source_line_no
                elif ln.is_context:
                    last_old = ln.source_line_no
                elif ln.is_added:
                    lines.append(last_old)  # insertion point
        out[f.path] = sorted(set(lines))
    return out


def patch_stats(patch_text: str) -> dict:
    ps = parse_patch(patch_text)
    files, funcs = [], []
    for f in ps:
        files.append(f.path)
        for h in f:
            m = _DEF_RE.match(h.section_header or "")
            if m:
                funcs.append(f"{f.path}::{m.group(2)}")
            # definitions edited inside the hunk itself
            for ln in h:
                if (ln.is_added or ln.is_removed) and (m2 := _DEF_RE.match(ln.value)):
                    funcs.append(f"{f.path}::{m2.group(2)}")
    src = [f for f in files if not _is_test_path(f)]
    return {
        "n_files": len(ps),
        "n_src_files": len(src),
        "n_test_files": len(files) - len(src),
        "n_new_files": sum(1 for f in ps if f.is_added_file),
        "added": sum(f.added for f in ps),
        "removed": sum(f.removed for f in ps),
        "n_hunks": sum(len(f) for f in ps),
        "gold_files": files,
        "gold_functions": sorted(set(funcs)),
    }


def localization_scores(pred: Sequence[str], gold: Iterable[str], ks: Sequence[int] = (1, 3, 5)) -> dict:
    """pred is ranked (best first); gold is a set of files or `file::function` ids."""
    gold = set(gold)
    seen, ranked = set(), []
    for p in pred:
        if p not in seen:
            seen.add(p)
            ranked.append(p)
    tp = len(set(ranked) & gold)
    prec = tp / len(ranked) if ranked else 0.0
    rec = tp / len(gold) if gold else 0.0
    f1 = 2 * prec * rec / (prec + rec) if prec + rec else 0.0
    res = {"precision": prec, "recall": rec, "f1": f1, "n_pred": len(ranked), "n_gold": len(gold)}
    for k in ks:
        res[f"hit@{k}"] = float(bool(set(ranked[:k]) & gold))
    return res


def compare_to_gold(agent_patch: str, gold_patch: str) -> dict:
    """Secondary 'patch precision' outcomes. Only meaningful next to test-based resolution."""
    a, g = patch_stats(agent_patch), patch_stats(gold_patch)
    a_src = {f for f in a["gold_files"] if not _is_test_path(f)}
    g_files = set(g["gold_files"])
    a_funcs, g_funcs = set(a["gold_functions"]), set(g["gold_functions"])
    return {
        "agent_added": a["added"],
        "agent_removed": a["removed"],
        "agent_churn": a["added"] + a["removed"],
        "gold_churn": g["added"] + g["removed"],
        "churn_ratio": (a["added"] + a["removed"]) / max(1, g["added"] + g["removed"]),
        "agent_src_files": len(a_src),
        "extra_src_files": len(a_src - g_files),  # touched but not in gold (not necessarily wrong)
        "missed_gold_files": len(g_files - a_src),
        "agent_test_files": a["n_test_files"],
        "agent_new_files": a["n_new_files"],
        "file_overlap": localization_scores(sorted(a_src), g_files)["f1"],
        "function_overlap": localization_scores(sorted(a_funcs), g_funcs)["f1"] if g_funcs else None,
    }
