"""Report data: one table of every evaluated episode, task features, and agent behaviour parsed from
trajectories. Inputs are the pulled cluster results (data/results/eval, runs, warehouse) and the
SWE-bench Verified parquet; outputs go to data/results/final/.

  cd code && uv run python -m nca.report_data      # then nca.report_stats, nca.report_explore
"""
from __future__ import annotations

import json
import re
from pathlib import Path

import numpy as np
import pandas as pd

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "data/results"
OUT = RES / "final"
ORDER = ["qwen38", "gemma4_31b", "devstral24b", "gptoss120b", "qwen35_9b", "gemma4_12b", "ministral8b"]
REASONING = {"qwen38", "gemma4_31b", "gptoss120b", "qwen35_9b", "gemma4_12b"}  # emit reasoning text
CATS = ["search", "read", "edit", "run", "test", "other"]
# follow-up runs that are not part of the 7-model grid (analysed in nca.followups)
FOLLOWUP_MODELS = {"gemma4_31b_nothink"}


def grid_only(df: pd.DataFrame, col: str = "model") -> pd.DataFrame:
    """Drop follow-up runs from a warehouse table (column `col` holds the model or the run name)."""
    return df[~df[col].str.removeprefix("main_").str.removeprefix("oracle_").isin(FOLLOWUP_MODELS)]

# eval/<set>_<model>_<arm>_r<k>[.<variant>]; variant "grid" is the pre-registered setting
RUN_RE = re.compile(r"^(main|oracle|reserve)_(.+?)_(A|L|B|C|O|OC|OB)_r(\d+)(?:\.(.+))?$")


def parse_name(name: str):
    m = RUN_RE.match(name)
    if not m:
        return None
    setname, model, arm, rep, suffix = m.groups()
    variant = "grid"
    if suffix:
        variant = suffix.split("-2026")[0]
    if model == "qwen38":  # first Qwen3.8 run: pilot design, sandbox evaluator
        variant = "v1" if setname == "main" else variant
    if model == "qwen38_v2":
        model = "qwen38"
    if model in FOLLOWUP_MODELS:
        return None
    return setname, model, arm, int(rep), variant


def load_abs() -> pd.DataFrame:
    """Per-episode SWE-ABS verdicts (only originally resolved episodes are graded)."""
    a = pd.read_csv(RES / "warehouse/abs.csv")
    a["set"] = a["model"].str.startswith("reserve_").map({True: "reserve", False: "main"})
    a["model"] = a["model"].str.replace("reserve_", "", regex=False)
    a["variant"] = "grid"
    return a[["set", "model", "arm", "repeat", "variant", "instance_id", "abs_pass"]]


def tasks() -> pd.DataFrame:
    frames = []
    for s in ("main", "reserve"):
        t = pd.read_csv(ROOT / f"data/selection/tasks_{s}.csv")
        t["set"] = s
        frames.append(t[["instance_id", "repo", "difficulty", "set"]])
    return pd.concat(frames)


def build() -> pd.DataFrame:
    rows = []
    for d in sorted((RES / "eval").iterdir()):
        p = parse_name(d.name)
        if not p or not (d / "summary.json").exists():
            continue
        setname, model, arm, rep, variant = p
        s = json.loads((d / "summary.json").read_text())
        # patch_apply_failed is a model outcome (unresolved); anything else is an infrastructure loss (NaN)
        errs = {k for k, v in (s.get("errors") or {}).items() if "patch_apply_failed" not in str(v)}
        for iid, r in s.get("per_instance", {}).items():
            res = r.get("resolved")
            rows.append(dict(set=setname, model=model, arm=arm, repeat=rep, variant=variant,
                             instance_id=iid,
                             resolved=float("nan") if (iid in errs or res is None) else float(bool(res))))
    df = pd.DataFrame(rows)
    df = df.merge(load_abs(), on=["set", "model", "arm", "repeat", "variant", "instance_id"], how="left")
    df = df.merge(tasks(), on=["instance_id", "set"], how="left")
    df["abs_resolved"] = df["resolved"]
    have = df["abs_pass"].notna()
    df.loc[have, "abs_resolved"] = ((df.loc[have, "resolved"] == 1) & (df.loc[have, "abs_pass"].astype(bool))).astype(float)
    return df


# ---------------------------------------------------------------- task features
def gold_structure() -> pd.DataFrame:
    """Tool structure of the gold span (from any oracle run's struct_C.json; deterministic)."""
    rows = {}
    for f in sorted((RES / "runs").glob("oracle_*/oracle/r*/*/struct_C.json")):
        iid = f.parent.name
        if iid in rows:
            continue
        d = json.loads(f.read_text())
        items = d.get("items", [])
        rows[iid] = dict(instance_id=iid, n_targets=len(d.get("targets", [])),
                         callers=sum(len(i.get("called_by", [])) for i in items),
                         calls=sum(len(i.get("calls", [])) for i in items),
                         writes=sum(len(i.get("writes", [])) for i in items),
                         params=sum(len(i.get("params", [])) for i in items),
                         struct_chars=len(json.dumps(items)))
    return pd.DataFrame(rows.values())


def task_features() -> pd.DataFrame:
    ev = pd.read_csv(ROOT / "data/selection/eval_only_main.csv")
    sw = pd.read_parquet(ROOT / "data/swebench_verified_v2.parquet").set_index("instance_id")
    ev["churn"] = ev.added + ev.removed
    def named(r):
        ps = sw.loc[r.instance_id, "problem_statement"]
        funcs = json.loads(r.gold_functions_exact)
        names = {f.split("::")[-1].split(".")[-1] for f in funcs}
        files = json.loads(r.gold_files)
        return pd.Series(dict(
            issue_names_function=any(re.search(rf"\b{re.escape(n)}\b", ps) for n in names),
            issue_names_file=any(f.split("/")[-1] in ps or f in ps for f in files),
            issue_len=len(ps), has_code=("```" in ps) or ("Traceback" in ps)))
    ev = pd.concat([ev, ev.apply(named, axis=1)], axis=1)
    t = pd.read_csv(ROOT / "data/selection/tasks_main.csv")[["instance_id", "repo", "difficulty"]]
    return t.merge(ev[["instance_id", "n_files", "n_hunks", "churn", "issue_names_function", "issue_names_file",
                       "issue_len", "has_code"]], on="instance_id").merge(gold_structure(), on="instance_id", how="left")


# ---------------------------------------------------------------- behaviour from trajectories
def classify(cmd: str) -> str:
    c = (" ".join(map(str, cmd)) if isinstance(cmd, list) else str(cmd or "")).strip()
    if re.search(r"(sed\s+-i|perl\s+-pi|>\s*\S+\.py|cat\s*<<|tee\s|python3?\s+-\s*<<|\.write\(|str_replace|apply|patch\s)", c):
        return "edit"
    if re.search(r"\b(pytest|unittest|runtests|tox|manage\.py\s+test)\b", c):
        return "test"
    if re.search(r"^\s*(cd\s+\S+\s*&&\s*)?(python3?|bash)\s", c):
        return "run"
    if re.search(r"^\s*(cd\s+\S+\s*&&\s*)?(grep|rg|find|ls|git\s+(grep|log|show)|tree)\b", c):
        return "search"
    if re.search(r"^\s*(cd\s+\S+\s*&&\s*)?(cat|sed\s+-n|head|tail|nl|less|awk)\b", c):
        return "read"
    return "other"


def parse(path) -> dict | None:
    try:
        d = json.loads(path.read_text())
    except Exception:
        return None
    cmds = []
    for msg in d.get("messages", []):
        if msg.get("role") != "assistant":
            continue
        for tc in msg.get("tool_calls") or []:
            try:
                cmds.append(json.loads(tc["function"]["arguments"]).get("command", ""))
            except Exception:
                cmds.append("")
    cmds = [" ".join(map(str, c)) if isinstance(c, list) else str(c or "") for c in cmds]
    cats = [classify(c) for c in cmds]
    n = len(cats)
    first_edit = next((i for i, c in enumerate(cats) if c == "edit"), None)
    out = dict(n_cmds=n, first_edit=first_edit if first_edit is not None else np.nan,
               reads_before_edit=sum(1 for c in cats[: first_edit or n] if c in ("read", "search")),
               files_read=len({m for c in cmds for m in re.findall(r"[\w/]+\.py", c) if not c.startswith("grep")}),
               edits_count=cats.count("edit"))
    for c in CATS:
        out[f"share_{c}"] = cats.count(c) / n if n else np.nan
    # after the first edit: does the agent verify (run/test) before submitting?
    out["verifies_after_edit"] = (first_edit is not None) and any(c in ("run", "test") for c in cats[first_edit:])
    return out


def collect() -> pd.DataFrame:
    m = pd.read_parquet(OUT / "episodes.parquet")
    g = m[m.set.isin(["main", "oracle"]) & (m.variant == "grid")]
    rows = []
    for (mo, arm, rep), x in g.groupby(["model", "arm", "repeat"]):
        oracle = arm in ("O", "OC", "OB")
        run = f"oracle_{mo}" if oracle else ("main_qwen38_v2" if mo == "qwen38" else f"main_{mo}")
        for _, r in x.iterrows():
            p = RES / "runs" / run / arm / f"r{rep}" / r.instance_id / f"{r.instance_id}.traj.json"
            if not p.exists():
                continue
            f = parse(p)
            if f:
                rows.append(dict(model=mo, arm=arm, repeat=rep, instance_id=r.instance_id, resolved=r.resolved, **f))
    return pd.DataFrame(rows)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    df = build()
    df.to_parquet(OUT / "episodes.parquet")
    task_features().to_csv(OUT / "task_features.csv", index=False)
    collect().to_parquet(OUT / "behaviour.parquet")
    delivery().to_csv(OUT / "delivery.csv", index=False)
    structure_use().to_parquet(OUT / "structure_use.parquet")
    print(df.groupby(["set", "variant", "model", "arm"]).agg(n=("resolved", "size"), rate=("resolved", "mean"),
                                                             lost=("resolved", lambda x: x.isna().sum())).to_string())



# ---------------------------------------------------------------- manipulation check: is the structure block used?
GENERIC = {"self", "super", "len", "str", "int", "list", "dict", "set", "tuple", "getattr", "setattr", "hasattr",
           "isinstance", "append", "extend", "format", "join", "split", "strip", "items", "keys", "values", "get",
           "update", "pop", "copy", "range", "print", "type", "next", "iter", "sorted", "replace", "startswith",
           "endswith", "lower", "upper", "add", "remove", "result", "value", "name", "args", "kwargs", "data", "args",
           "float", "bool", "repr", "zip", "enumerate", "max", "min", "sum", "any", "all", "map", "filter", "open",
           "object", "none", "true", "false", "warn", "warnings", "error", "raise", "return", "key", "self_"}


def block_items(block: str) -> dict[str, set[str]]:
    """Names listed in a rendered structure block, by kind (bare last component, lower case)."""
    out = {"calls": set(), "called_by": set(), "writes": set()}
    for line in block.splitlines():
        m = re.match(r"\s*(calls|called by|writes):\s*(.*)", line)
        if not m:
            continue
        kind = m.group(1).replace(" ", "_")
        for raw in m.group(2).split(","):
            n = re.split(r"::|\.", raw.strip().rstrip("[]").strip())[-1].strip("[]() ").lower()
            if len(n) >= 4 and n not in GENERIC and re.fullmatch(r"[a-z_][a-z0-9_]*", n):
                out[kind].add(n)
    return out


def first_use(path: Path, items: set[str]) -> dict[str, int]:
    """For each item: 1 if the agent wrote it (text, reasoning or command) before any tool output showed it,
    0 if a tool output showed it first or it never appeared."""
    d = json.loads(path.read_text())
    seen, used = set(), set()
    pats = {i: re.compile(rf"\b{re.escape(i)}\b", re.I) for i in items}
    for msg in d.get("messages", [])[2:]:  # skip system + task prompt (the prompt holds the block itself)
        role = msg.get("role")
        if role == "assistant":
            txt = " ".join(str(msg.get(k) or "") for k in ("content", "reasoning_content", "tool_calls"))
            for i, p in pats.items():
                if i not in seen and i not in used and p.search(txt):
                    used.add(i)
        elif role in ("tool", "user"):
            txt = str(msg.get("content") or "")
            for i, p in pats.items():
                if i not in used and p.search(txt):
                    seen.add(i)
    return {i: int(i in used) for i in items}


def structure_use() -> pd.DataFrame:
    """Per fix episode of A/L/B/C: how many items of the B and C blocks of the same (model, repeat, task) the
    agent names before seeing them. A and L never saw a block: their rate is the chance baseline."""
    m = pd.read_parquet(OUT / "episodes.parquet")
    g = m[(m.set == "main") & (m.variant == "grid") & m.arm.isin(["A", "L", "B", "C"])]
    sw = pd.read_parquet(ROOT / "data/swebench_verified_v2.parquet").set_index("instance_id")
    rows = []
    for (mo, rep, iid), x in g.groupby(["model", "repeat", "instance_id"]):
        run = "main_qwen38_v2" if mo == "qwen38" else f"main_{mo}"
        cpath = RES / "runs" / run / "loc" / f"r{rep}" / iid / "contexts.json"
        if not cpath.exists():
            continue
        c = json.loads(cpath.read_text())
        if not c.get("structure_given"):
            continue
        issue = sw.loc[iid, "problem_statement"].lower()
        loc_line = re.search(r"Likely functions:(.*)", c["contexts"].get("L", ""))
        targets = {re.split(r"::|\.", t.strip())[-1].lower() for t in loc_line.group(1).split(",")} if loc_line else set()
        lists = {}
        for src in ("B", "C"):
            it = block_items(c["contexts"].get(src, ""))
            lists[src] = {k: {i for i in v if i not in targets and not re.search(rf"\b{re.escape(i)}\b", issue)}
                          for k, v in it.items()}
        for _, r in x.iterrows():
            p = RES / "runs" / run / r.arm / f"r{rep}" / iid / f"{iid}.traj.json"
            if not p.exists():
                continue
            for src in ("B", "C"):
                allit = set().union(*lists[src].values())
                if not allit:
                    continue
                u = first_use(p, allit)
                rows.append(dict(model=mo, repeat=rep, instance_id=iid, arm=r.arm, block=src, resolved=r.resolved,
                                 shown=(r.arm == src), n_items=len(allit), n_used=sum(u.values()),
                                 used_any=int(any(u.values())),
                                 callers=len(lists[src]["called_by"]),
                                 callers_used=sum(u[i] for i in lists[src]["called_by"]),
                                 writes_used=sum(u[i] for i in lists[src]["writes"])))
    return pd.DataFrame(rows)


def delivery() -> pd.DataFrame:
    """Per (model, repeat, task) of the main grid: was a structure block delivered to B/C? Decided in the
    localization phase, before the arms split, and shared by L, B and C (so conditioning on it is clean)."""
    rows = []
    for mo in ORDER:
        run = "main_qwen38_v2" if mo == "qwen38" else f"main_{mo}"
        for f in sorted((RES / "runs" / run / "loc").glob("r*/*/contexts.json")):
            c = json.loads(f.read_text())
            ctx = c.get("contexts", {})
            rows.append(dict(model=mo, repeat=int(f.parent.parent.name[1:]), instance_id=f.parent.name,
                             structure_given=bool(c.get("structure_given")), loc_exit=c.get("loc_exit"),
                             loc_empty="Likely files: (none)" in ctx.get("L", ""),
                             identical_LBC=len({re.sub(r"\s+", " ", ctx.get(a, "")).strip() for a in "LBC"}) == 1,
                             chars_B=len(ctx.get("B", "")) - len(ctx.get("L", "")),
                             chars_C=len(ctx.get("C", "")) - len(ctx.get("L", ""))))
    return pd.DataFrame(rows)


if __name__ == "__main__":
    main()
