"""Deterministic structural extraction for Python code (stdlib `ast` only).

The output schema is the SAME one the LLM is asked to produce in the LLM-extraction
condition, so the extractions of B (LLM), C (ast) and D (PyCG + ast) can be scored against the same human labels:

    {"file": str,
     "functions": [{"id": "path::Qual.name", "params": [...], "calls": [...],
                    "called_by": [...], "writes": [...], "lines": [start, end]}],
     "classes":   [{"id": "path::Class", "bases": [...], "methods": [...]}],
     "imports":   [...]}

Limitations (report them): calls are resolved by NAME only (`self.foo()` -> `foo`,
`mod.bar()` -> `mod.bar`), so the call graph over-/under-approximates dynamic dispatch;
`called_by` is computed over the files given to `repo_index`, not the whole program.

"""
from __future__ import annotations

import ast
import json
import warnings
from collections import defaultdict
from pathlib import Path


def _call_name(node: ast.AST) -> str | None:
    if isinstance(node, ast.Name):
        return node.id
    if isinstance(node, ast.Attribute):
        base = node.value
        if isinstance(base, ast.Name) and base.id in {"self", "cls"}:
            return node.attr
        inner = _call_name(base)
        return f"{inner}.{node.attr}" if inner else node.attr
    if isinstance(node, ast.Call):
        return _call_name(node.func)
    return None


def _target_names(t: ast.AST) -> list[str]:
    if isinstance(t, ast.Name):
        return [t.id]
    if isinstance(t, ast.Attribute):
        n = _call_name(t)
        if isinstance(t.value, ast.Name) and t.value.id in {"self", "cls"}:
            return [f"self.{t.attr}"]
        return [n] if n else []
    if isinstance(t, (ast.Tuple, ast.List)):
        return [n for e in t.elts for n in _target_names(e)]
    if isinstance(t, ast.Starred):
        return _target_names(t.value)
    if isinstance(t, ast.Subscript):
        return [f"{n}[]" for n in _target_names(t.value)]
    return []


class _FuncVisitor(ast.NodeVisitor):
    """Collect calls and writes in one function body, not descending into nested defs."""

    def __init__(self) -> None:
        self.calls: set[str] = set()
        self.writes: set[str] = set()

    def visit_FunctionDef(self, node):  # nested defs are reported separately
        pass

    visit_AsyncFunctionDef = visit_FunctionDef
    visit_ClassDef = visit_FunctionDef

    def visit_Call(self, node: ast.Call):
        if (n := _call_name(node.func)):
            self.calls.add(n)
        self.generic_visit(node)

    def visit_Assign(self, node: ast.Assign):
        for t in node.targets:
            self.writes.update(_target_names(t))
        self.generic_visit(node)

    def visit_AugAssign(self, node: ast.AugAssign):
        self.writes.update(_target_names(node.target))
        self.generic_visit(node)

    def visit_AnnAssign(self, node: ast.AnnAssign):
        if node.value is not None:
            self.writes.update(_target_names(node.target))
        self.generic_visit(node)

    def visit_For(self, node):
        self.writes.update(_target_names(node.target))
        self.generic_visit(node)

    visit_AsyncFor = visit_For

    def visit_With(self, node):
        for it in node.items:
            if it.optional_vars is not None:
                self.writes.update(_target_names(it.optional_vars))
        self.generic_visit(node)

    visit_AsyncWith = visit_With

    def visit_NamedExpr(self, node: ast.NamedExpr):
        self.writes.update(_target_names(node.target))
        self.generic_visit(node)


def extract_file(source: str, path: str) -> dict:
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", SyntaxWarning)
        tree = ast.parse(source)
    functions, classes, imports = [], [], []

    def walk(node: ast.AST, prefix: str) -> None:
        for child in ast.iter_child_nodes(node):
            if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)):
                qual = f"{prefix}{child.name}"
                v = _FuncVisitor()
                for stmt in child.body:
                    v.visit(stmt)
                a = child.args
                params = [x.arg for x in (*a.posonlyargs, *a.args, *a.kwonlyargs)]
                if a.vararg:
                    params.append("*" + a.vararg.arg)
                if a.kwarg:
                    params.append("**" + a.kwarg.arg)
                functions.append({
                    "id": f"{path}::{qual}", "name": child.name, "params": params,
                    "calls": sorted(v.calls), "called_by": [], "writes": sorted(v.writes),
                    "lines": [child.lineno, child.end_lineno],
                })
                walk(child, f"{qual}.")
            elif isinstance(child, ast.ClassDef):
                qual = f"{prefix}{child.name}"
                classes.append({
                    "id": f"{path}::{qual}",
                    "bases": [b for b in (_call_name(x) for x in child.bases) if b],
                    "methods": [c.name for c in child.body if isinstance(c, (ast.FunctionDef, ast.AsyncFunctionDef))],
                    "lines": [child.lineno, child.end_lineno],
                })
                walk(child, f"{qual}.")
            elif isinstance(child, ast.Import) and not prefix:
                imports.extend(a.name for a in child.names)
            elif isinstance(child, ast.ImportFrom) and not prefix:
                mod = "." * child.level + (child.module or "")
                imports.extend(f"{mod}.{a.name}" for a in child.names)
            elif isinstance(child, (ast.If, ast.Try)):  # defs under `if`/`try` at any level
                walk(child, prefix)

    walk(tree, "")
    return {"file": path, "functions": functions, "classes": classes, "imports": sorted(set(imports))}


def enclosing_functions(source: str, path: str, lines: list[int]) -> list[str]:
    """Innermost function (or class, or <module>) enclosing each line, for exact patch attribution."""
    info = extract_file(source, path)
    spans = [(f["lines"][0], f["lines"][1], f["id"]) for f in info["functions"]]
    spans += [(c["lines"][0], c["lines"][1], c["id"]) for c in info["classes"]]
    out = []
    for ln in lines:
        inside = [s for s in spans if s[0] <= ln <= s[1]]
        out.append(min(inside, key=lambda s: s[1] - s[0])[2] if inside else f"{path}::<module>")
    return sorted(set(out))



def _module(path: str) -> str:
    parts = path[:-3].split("/") if path.endswith(".py") else path.split("/")
    return ".".join(parts[:-1] if parts[-1] == "__init__" else parts)


def pycg_callees(span: dict[str, str], pycg_bin: str, timeout: int = 300) -> tuple[dict | None, str]:
    """Call graph of the given files (path -> source) computed by the PyCG tool, with nodes
    named like this module's ids ("path::Qual.name"; outside names stay dotted).
    Returns ({caller_id: {callee_id}}, "ok") or (None, "failed: <reason>")."""
    import subprocess
    import tempfile
    with tempfile.TemporaryDirectory() as d:
        for rel, src in span.items():
            (Path(d) / rel).parent.mkdir(parents=True, exist_ok=True)
            (Path(d) / rel).write_text(src)
        out = Path(d) / "cg.json"
        try:
            r = subprocess.run([str(pycg_bin), "--package", d, *[str(Path(d) / f) for f in span], "-o", str(out)],
                               capture_output=True, text=True, timeout=timeout)
            if r.returncode != 0 or not out.exists():
                return None, f"failed: {r.stderr[-300:]}"
            cg = json.loads(out.read_text())
        except Exception as e:
            return None, f"failed: {type(e).__name__}: {e}"
    mods = {_module(p): p for p in span}

    def to_id(node: str) -> str:
        for m in sorted(mods, key=len, reverse=True):
            if node == m or node.startswith(m + "."):
                return f"{mods[m]}::{node[len(m) + 1:] or '<module>'}"
        return node

    callees: dict[str, set] = {}
    for caller, sites in cg.get("calls", {}).items():
        for site in sites:
            callees.setdefault(to_id(caller), set()).update(to_id(c) for c in site.get("callees", []))
    return callees, "ok"


def apply_callees(items: list[dict], callees: dict) -> list[dict]:
    """Replace calls/called_by of extracted items with those of a call graph."""
    for it in items:
        it["calls"] = sorted(callees.get(it["id"], set()))
        it["called_by"] = sorted(c for c, cs in callees.items() if it["id"] in cs and c != it["id"])
    return items


def repo_index(repo_root: Path, files: list[str] | None = None) -> dict[str, dict]:
    """Extract every given file (default: all non-test .py under repo_root) and fill `called_by`."""
    repo_root = Path(repo_root)
    paths = files or [str(p.relative_to(repo_root)) for p in repo_root.rglob("*.py")]
    index: dict[str, dict] = {}
    for rel in paths:
        try:
            index[rel] = extract_file((repo_root / rel).read_text(errors="replace"), rel)
        except (SyntaxError, ValueError):
            continue
    callers: dict[str, set[str]] = defaultdict(set)
    for info in index.values():
        for f in info["functions"]:
            for c in f["calls"]:
                callers[c.split(".")[-1]].add(f["id"])
    for info in index.values():
        for f in info["functions"]:
            f["called_by"] = sorted(callers.get(f["name"], set()) - {f["id"]})
    return index
