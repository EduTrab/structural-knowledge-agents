"""Benchmark static call-graph tools (candidates for condition C+) on the PyCG micro-benchmark,
with the same edge-level scoring used for the LLMs, and test combinations of two tools.

Tools
  ast   our extractor (name-based resolution: a call maps to every function with that name)
  pycg  the PyCG tool (2026 redesign), whole-program value-flow analysis
  jedi  Jedi, IDE-style name resolution: each call expression is resolved with goto()
Combinations: union (higher recall) and intersection (higher precision) of the edge sets.

Caveat for the report: the micro-benchmark was written by the PyCG authors, so PyCG has a
home advantage on it; the manual labels on repository code are the independent check.

Run with the isolated tools environment (has jedi and the pycg CLI), from the code folder:
  cd code && ../data/ext/tools_env/.venv/bin/python -m nca.tools_on_pycg
"""
from __future__ import annotations

import argparse
import ast
import builtins
import json
import subprocess
import tempfile
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from nca.structure import _FuncVisitor, extract_file
from nca.part1_score import edges, prf

DATA = Path(__file__).resolve().parents[2] / "data"
SNIPPETS = DATA / "ext" / "pycg" / "micro-benchmark" / "snippets"
PYCG_BIN = DATA / "ext" / "tools_env" / ".venv" / "bin" / "pycg"
BUILTINS = set(dir(builtins))


def module_name(rel: Path) -> str:
    parts = list(rel.with_suffix("").parts)
    if parts[-1] == "__init__":
        parts = parts[:-1]
    return ".".join(parts)


def ast_graph(case: Path) -> dict[str, list[str]]:
    funcs, classes, raw = {}, {}, defaultdict(set)
    for p in sorted(case.rglob("*.py")):
        mod = module_name(p.relative_to(case))
        src = p.read_text()
        try:
            info = extract_file(src, mod)
            tree = ast.parse(src)
        except SyntaxError:
            continue
        v = _FuncVisitor()
        for stmt in tree.body:
            v.visit(stmt)
        raw[mod] |= v.calls
        for f in info["functions"]:
            node = f["id"].replace("::", ".")
            funcs[node] = f["name"]
            raw[node] |= set(f["calls"])
        for c in info["classes"]:
            classes[c["id"].replace("::", ".")] = c["id"].split("::")[-1].split(".")[-1]
    by_name = defaultdict(list)
    for node, name in funcs.items():
        by_name[name].append(node)
    cls_init = defaultdict(list)
    for cnode, cname in classes.items():
        if f"{cnode}.__init__" in funcs:
            cls_init[cname].append(f"{cnode}.__init__")
    graph = {}
    for caller, calls in raw.items():
        out = set()
        for c in calls:
            last = c.split(".")[-1]
            if last in cls_init:
                out |= set(cls_init[last])
            elif last in by_name:
                out |= set(by_name[last])
            elif c in BUILTINS:
                out.add(f"<builtin>.{c}")
            elif "." in c and last not in classes.values():
                out.add(c)
        graph[caller] = sorted(out)
    for node in funcs:
        graph.setdefault(node, [])
    return graph


def pycg_graph(case: Path) -> dict[str, list[str]]:
    with tempfile.TemporaryDirectory() as d:
        out = Path(d) / "cg.json"
        entries = [str(p) for p in sorted(case.rglob("*.py"))]
        r = subprocess.run([str(PYCG_BIN), "--package", str(case), *entries, "-o", str(out)],
                           capture_output=True, text=True, timeout=120)
        if r.returncode != 0 or not out.exists():
            return {}
        cg = json.loads(out.read_text())
    graph: dict[str, set] = defaultdict(set)
    for caller, sites in cg.get("calls", {}).items():
        for s in sites:
            graph[caller].update(s.get("callees", []))
    for name, d in cg.get("definitions", {}).items():
        if d.get("kind") in ("function", "module"):
            graph.setdefault(name, set())
    return {k: sorted(v) for k, v in graph.items()}


class _Scopes(ast.NodeVisitor):
    """Collect (caller node name, call expression) pairs with benchmark naming
    (class bodies belong to the enclosing scope; classes are part of qualified names)."""

    def __init__(self, mod: str):
        self.mod, self.stack, self.calls, self.defs = mod, [], [], []

    def _qual(self, name: str) -> str:
        return ".".join([self.mod] + [n for n, _ in self.stack] + [name])

    def _caller(self) -> str:
        funcs = [i for i, (_, kind) in enumerate(self.stack) if kind == "func"]
        if not funcs:
            return self.mod
        return ".".join([self.mod] + [n for n, _ in self.stack[: funcs[-1] + 1]])

    def visit_FunctionDef(self, node):
        self.defs.append(self._qual(node.name))
        for dec in node.decorator_list:
            self.visit(dec)
        self.stack.append((node.name, "func"))
        for stmt in node.body:
            self.visit(stmt)
        self.stack.pop()

    visit_AsyncFunctionDef = visit_FunctionDef

    def visit_ClassDef(self, node):
        for b in node.bases:
            self.visit(b)
        self.stack.append((node.name, "class"))
        for stmt in node.body:
            self.visit(stmt)
        self.stack.pop()

    def visit_Call(self, node):
        self.calls.append((self._caller(), node))
        self.generic_visit(node)


def _callee_pos(call: ast.Call) -> tuple[int, int] | None:
    f = call.func
    if isinstance(f, ast.Name):
        return f.lineno, f.col_offset
    if isinstance(f, ast.Attribute):
        return f.end_lineno, f.end_col_offset - len(f.attr)
    return None


def jedi_graph(case: Path) -> dict[str, list[str]]:
    import jedi  # only in the tools environment
    project = jedi.Project(str(case))
    mods = {module_name(p.relative_to(case)) for p in case.rglob("*.py")}
    graph: dict[str, set] = defaultdict(set)
    for p in sorted(case.rglob("*.py")):
        src = p.read_text()
        mod = module_name(p.relative_to(case))
        try:
            tree = ast.parse(src)
        except SyntaxError:
            continue
        v = _Scopes(mod)
        v.visit(tree)
        graph.setdefault(mod, set())
        for d in v.defs:
            graph.setdefault(d, set())
        script = jedi.Script(src, path=str(p), project=project)
        for caller, call in v.calls:
            pos = _callee_pos(call)
            if not pos:
                continue
            try:
                defs = script.goto(*pos, follow_imports=True, follow_builtin_imports=True)
            except Exception:
                continue
            for d in defs:
                full = d.full_name
                if not full:
                    continue
                top = full.split(".")[0]
                if top == "builtins":
                    graph[caller].add("<builtin>." + full.split(".", 1)[1])
                elif d.type == "class" and top in mods:
                    graph[caller].add(full + ".__init__")
                else:
                    graph[caller].add(full)
    # keep __init__ callees only if that method exists in the program
    defined = set(graph)
    for k in graph:
        graph[k] = {c for c in graph[k] if not (c.endswith(".__init__") and c.split(".")[0] in mods and c not in defined)}
    return {k: sorted(v) for k, v in graph.items()}


TOOLS = {"ast": ast_graph, "pycg": pycg_graph, "jedi": jedi_graph}  # CodeQL tested 22 Nov (F1 0.57), removed


def run_case(cg_path: str) -> dict:
    case = Path(cg_path).parent
    truth = edges(json.loads(Path(cg_path).read_text()))
    out = {"case": f"{case.parent.name}/{case.name}", "truth": sorted(map(list, truth))}
    for name, fn in TOOLS.items():
        try:
            out[name] = sorted(map(list, edges(fn(case))))
        except Exception as e:
            out[name] = []
            out[name + "_error"] = f"{type(e).__name__}: {e}"
    return out


def internal(edges_set: set, r: dict) -> set:
    """Edges whose callee is defined in the program (no builtins, no external libraries)."""
    defined = {e[0] for e in r["truth"]} | {e[1] for e in r["truth"] if not e[1].startswith("<builtin>")}
    top = {n.split(".")[0] for n in defined}
    return {e for e in edges_set if e[1].split(".")[0] in top and not e[1].startswith("<builtin>")}


def score(rows: list[dict], pred_fn, internal_only: bool = False) -> dict:
    tp = fp = fn = exact = 0
    per_cat = defaultdict(lambda: [0, 0, 0])
    for r in rows:
        t = {tuple(e) for e in r["truth"]}
        p = pred_fn(r)
        if internal_only:
            t, p = internal(t, r), internal(p, r)
        a, b, c = len(t & p), len(p - t), len(t - p)
        tp, fp, fn = tp + a, fp + b, fn + c
        exact += p == t
        for i, v in enumerate((a, b, c)):
            per_cat[r["case"].split("/")[0]][i] += v
    pr, rc, f1 = prf(tp, fp, fn)
    return {"precision": round(pr, 3), "recall": round(rc, 3), "f1": round(f1, 3),
            "exact": round(exact / len(rows), 3),
            "per_category_f1": {k: round(prf(*v)[2], 3) for k, v in sorted(per_cat.items())}}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--out", type=Path, default=DATA / "results" / "tools_on_pycg.json")
    a = ap.parse_args()
    cases = [str(p) for p in sorted(SNIPPETS.glob("*/*/callgraph.json"))]
    with ProcessPoolExecutor(a.workers) as ex:
        rows = list(ex.map(run_case, cases, chunksize=8))
    S = lambda name: (lambda r: {tuple(e) for e in r[name]})
    variants = {n: S(n) for n in TOOLS}
    for x, y in [("pycg", "jedi"), ("pycg", "ast"), ("jedi", "ast")]:
        variants[f"{x}|{y}"] = (lambda x, y: lambda r: S(x)(r) | S(y)(r))(x, y)
        variants[f"{x}&{y}"] = (lambda x, y: lambda r: S(x)(r) & S(y)(r))(x, y)
    res = {name: score(rows, fn) for name, fn in variants.items()}
    res |= {name + " (internal)": score(rows, variants[name], internal_only=True) for name in TOOLS}
    errors = {n: sum(1 for r in rows if r.get(n + "_error")) for n in TOOLS}
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text(json.dumps({"n_cases": len(rows), "errors": errors, "scores": res}, indent=2))
    print(f"{len(rows)} cases, errors: {errors}")
    print(f"{'variant':12s} {'P':>6s} {'R':>6s} {'F1':>6s} {'exact':>6s}")
    for name, s in res.items():
        print(f"{name:12s} {s['precision']:6.3f} {s['recall']:6.3f} {s['f1']:6.3f} {s['exact']:6.3f}")


if __name__ == "__main__":
    main()
