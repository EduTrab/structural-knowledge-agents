"""Independent manual check of structural extraction on real repository code.

Samples localized target functions from a Part 2 run. The sheet shows only the code (blind
labelling: the extractors' answers are hidden so they cannot anchor the human). The answers of
B (LLM) and C (deterministic: calls and writes from ast, callers from PyCG) are stored apart in answers.json.
`score` computes precision/recall/F1 of B, C and D against the human labels, comparing names by
their last component (`numpy.array` = `array`, `path.py::Cls.meth` = `meth`), because the
extractors name things differently. Benchmarks use toy programs; this is the check on real code.

  uv run python -m nca.manual_sheet make  <run> [--n 25] [--seed 2026]
  uv run python -m nca.manual_sheet score <run>

Output: data/manual_check/<run>/sheet.md (to read) and labels.csv (to fill: column `truth`,
items separated by ';', exactly as they should appear; leave `truth` = "-" for an empty list).
"""
from __future__ import annotations

import argparse
import csv
import json
import random
import re
from pathlib import Path

from nca.structure import extract_file, pycg_callees

DATA = Path(__file__).resolve().parents[2] / "data"
FIELDS = ("calls", "called_by", "writes")
PYCG = DATA / "ext" / "tools_env" / ".venv" / "bin" / "pycg"
WHO = ("B", "C")


def files_from_prompt(prompt: str) -> dict[str, str]:
    return {m.group(1): m.group(2) for m in re.finditer(r"### (\S+)\n```python\n(.*?)\n```", prompt, re.S)}


def make(run: str, n: int, seed: int) -> None:
    run_dir = DATA / "results" / "runs" / run / "loc"
    cands = []
    for b_file in sorted(run_dir.glob("r1/*/struct_B.json")):
        c_file = b_file.with_name("struct_C.json")
        if not c_file.exists():
            continue
        b, c = json.loads(b_file.read_text()), json.loads(c_file.read_text())
        files = files_from_prompt(b["prompt"])
        b_items = {i["id"]: i for i in b.get("parsed", [])}
        for item in c.get("items", []):
            if item["id"] in (b.get("targets") or []):
                cands.append((b_file.parent.name, item, b_items.get(item["id"]), files))
    rng = random.Random(seed)
    # at most one target per task first, for diversity, then fill up
    by_task: dict[str, list] = {}
    for cnd in cands:
        by_task.setdefault(cnd[0], []).append(cnd)
    picked = [rng.choice(v) for v in by_task.values()]
    rest = [c for c in cands if c not in picked]
    rng.shuffle(rest)
    picked = (picked + rest)[:n]
    out = DATA / "manual_check" / run
    out.mkdir(parents=True, exist_ok=True)
    md = [f"# Manual check of structural extraction ({run}, {len(picked)} functions)\n",
          "Blind labelling: judge only from the code. For each function fill labels.csv, column `truth`,",
          "one row per field, items separated by `;`, `-` for an empty list:",
          "- `calls`: functions/methods it calls (`self.foo()` -> `foo`, `mod.bar()` -> `bar`);",
          "- `called_by`: functions in the shown file(s) that call it or use it (properties count);",
          "- `writes`: variables and attributes it assigns (`self.x` for attributes of self).",
          "Only the last name matters for scoring (`numpy.array` = `array`).\n"]
    rows, answers = [], {}
    for k, (task, c_item, b_item, files) in enumerate(picked, 1):
        path, _, qual = c_item["id"].partition("::")
        src = files.get(path, "")
        fn = next((f for f in extract_file(src, path)["functions"] if f["id"] == c_item["id"]), None) if src else None
        body = "\n".join(src.splitlines()[fn["lines"][0] - 1: fn["lines"][1]]) if fn else "(source not found)"
        fdir = out / "files" / task
        for fp, fsrc in files.items():
            (fdir / fp).parent.mkdir(parents=True, exist_ok=True)
            (fdir / fp).write_text(fsrc)
        tool_item = dict(c_item)  # arm C: calls and writes from ast, callers from PyCG
        callees, status = pycg_callees(files, str(PYCG))
        if callees is not None:
            tool_item["called_by"] = sorted(c for c, cs in callees.items() if c_item["id"] in cs and c != c_item["id"])
        answers[str(k)] = {"function": c_item["id"], "task": task, "pycg": status,
                           "B": b_item or {}, "C": tool_item}
        md += [f"## {k}. `{c_item['id']}`  (task {task})\n",
               f"Whole file (for called_by): `files/{task}/{path}`\n", "```python", body, "```\n"]
        rows += [{"n": k, "task": task, "function": c_item["id"], "field": fld, "truth": ""} for fld in FIELDS]
    (out / "sheet.md").write_text("\n".join(md))
    (out / "answers.json").write_text(json.dumps(answers, indent=2))
    with (out / "labels.csv").open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["n", "task", "function", "field", "truth"])
        w.writeheader()
        w.writerows(rows)
    print(f"{len(picked)} functions from {len(by_task)} tasks -> {out}")


def _last(name: str) -> str:
    return name.split("::")[-1].split(".")[-1].strip()


def _set(s) -> set[str]:
    items = s if isinstance(s, list) else ([] if s.strip() in ("", "-") else s.split(";"))
    return {_last(x) for x in items if str(x).strip()}


def _prf(pairs) -> dict:
    tp = fp = fn = 0
    for t, p in pairs:
        tp, fp, fn = tp + len(t & p), fp + len(p - t), fn + len(t - p)
    pr = tp / (tp + fp) if tp + fp else 0.0
    rc = tp / (tp + fn) if tp + fn else 0.0
    return {"precision": round(pr, 3), "recall": round(rc, 3), "f1": round(2 * pr * rc / (pr + rc), 3) if pr + rc else 0.0}


def _read(path: Path) -> dict:
    return {(r["n"], r["field"]): r["truth"] for r in csv.DictReader(path.open()) if r["truth"].strip()}


def score(run: str) -> None:
    """Reference = the human labels (labels.csv) where present; otherwise the majority vote of
    the annotator files agent_labels_*.csv (an item counts if at least 2 of 3 list it).
    Agreement between annotators is reported, so the reference's own noise is visible."""
    base = DATA / "manual_check" / run
    answers = json.loads((base / "answers.json").read_text())
    human = _read(base / "labels.csv")
    agents = [_read(f) for f in sorted(base.glob("agent_labels_*.csv"))]
    keys = sorted({k for a in agents for k in a} | set(human), key=lambda k: (int(k[0]), k[1]))
    ref, source = {}, {}
    for k in keys:
        if k in human:
            ref[k], source[k] = _set(human[k]), "human"
        elif len(agents) >= 2:
            votes = [_set(a[k]) for a in agents if k in a]
            items = {x for v in votes for x in v}
            ref[k], source[k] = {x for x in items if sum(x in v for v in votes) * 2 > len(votes)}, "majority"
    res = {"reference": {"human": sum(v == "human" for v in source.values()),
                         "agent_majority": sum(v == "majority" for v in source.values())}}
    # agreement: each annotator scored against the majority of the others (pairwise F1 mean)
    if len(agents) >= 2:
        pair = []
        for i in range(len(agents)):
            for j in range(i + 1, len(agents)):
                common = [k for k in agents[i] if k in agents[j]]
                pair.append(_prf([(_set(agents[i][k]), _set(agents[j][k])) for k in common])["f1"])
        res["annotator_pairwise_f1"] = round(sum(pair) / len(pair), 3)
    for who in WHO:
        for fld in (*FIELDS, "all"):
            pairs = [(ref[k], _set(answers[k[0]][who].get(k[1], []))) for k in ref if fld in ("all", k[1])]
            res[f"{who}_{fld}"] = _prf(pairs)
    (base / "scores.json").write_text(json.dumps(res, indent=2))
    print(json.dumps(res, indent=2))


# ---------------------------------------------------------------- dependences (condition C2)

def _pairs(s: str) -> set[tuple[str, str]]:
    """'total <- a, b; x <- a' -> {(total, a), (total, b), (x, a)}; '-' = no dependences."""
    out = set()
    for part in s.split(";"):
        if "<-" not in part:
            continue
        v, srcs = part.split("<-", 1)
        out |= {(_last(v), _last(u)) for u in srcs.split(",") if u.strip()}
    return out


def make_deps(run: str) -> None:
    """Same 25 functions; the tool's summaries go to deps_answers.json (hidden from annotators)."""
    from nca.dep_tool import dependence_summary
    base = DATA / "manual_check" / run
    answers = json.loads((base / "answers.json").read_text())
    rows, tool = [], {}
    for n, a in answers.items():
        path, _, qual = a["function"].partition("::")
        src = (base / "files" / a["task"] / path).read_text()
        fn = next((f for f in extract_file(src, path)["functions"] if f["id"] == a["function"]), None)
        summ = dependence_summary(src, fn["lines"][0], fn["name"]) if fn else None
        tool[n] = {"function": a["function"], "deps": summ}
        rows.append({"n": n, "task": a["task"], "function": a["function"], "dependences": ""})
    (base / "deps_answers.json").write_text(json.dumps(tool, indent=2))
    with (base / "deps_labels.csv").open("w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["n", "task", "function", "dependences"])
        w.writeheader()
        w.writerows(rows)
    print(f"{len(rows)} functions; tool analysed {sum(v['deps'] is not None for v in tool.values())}")


def score_deps(run: str) -> None:
    base = DATA / "manual_check" / run
    tool = json.loads((base / "deps_answers.json").read_text())
    agents = [{r["n"]: _pairs(r["dependences"]) for r in csv.DictReader(f.open()) if r["dependences"].strip()}
              for f in sorted(base.glob("deps_agent_*.csv"))]
    pairs_ref, pw = [], []
    for n, a in tool.items():
        votes = [ag[n] for ag in agents if n in ag]
        if len(votes) < 2:
            continue
        ref = {x for x in set().union(*votes) if sum(x in v for v in votes) * 2 > len(votes)}
        pred = {(_last(v), _last(u)) for v, us in (a["deps"] or {}).items() for u in us}
        pairs_ref.append((ref, pred))
    for i in range(len(agents)):
        for j in range(i + 1, len(agents)):
            common = [k for k in agents[i] if k in agents[j]]
            pw.append(_prf([(agents[i][k], agents[j][k]) for k in common])["f1"])
    res = {"functions": len(pairs_ref), "tool_vs_majority": _prf(pairs_ref),
           "annotator_pairwise_f1": round(sum(pw) / len(pw), 3) if pw else None,
           "tool_failed": sum(v["deps"] is None for v in tool.values())}
    (base / "deps_scores.json").write_text(json.dumps(res, indent=2))
    print(json.dumps(res, indent=2))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", choices=["make", "score", "make-deps", "score-deps"])
    ap.add_argument("run")
    ap.add_argument("--n", type=int, default=25)
    ap.add_argument("--seed", type=int, default=2026)
    a = ap.parse_args()
    {"make": lambda: make(a.run, a.n, a.seed), "score": lambda: score(a.run),
     "make-deps": lambda: make_deps(a.run), "score-deps": lambda: score_deps(a.run)}[a.cmd]()


if __name__ == "__main__":
    main()
