"""Deterministic intra-procedural dependence analysis for one Python function.

Answers the three CoRe "trace" questions with classic program analysis on the stdlib AST:
  data      (varA, lineA) -> (varB, lineB): transitive closure of def-use edges, where the
            def-use relation comes from reaching definitions on the control-flow graph (CFG).
  control   line S1 -> line S2: transitive closure of direct control dependence, computed from
            post-dominators (Ferrante, Ottenstein, Warren 1987) on the CFG.
  infoflow  (varA, lineA) -> (varB, lineB): reachability over explicit flows (def-use) and implicit
            flows (a definition read by a branch condition flows to every definition, and every
            nested condition, directly control dependent on that branch).

Modelling choices (all fixed a priori from the CoRe prompt definitions, not from the labels):
  * Granularity: one CFG node per simple statement and per compound-statement header
    (if/elif/while/for/with/try/except/match-case). Lines map to nodes.
  * A variable instance (var, line) is a definition of var written at that line. Definitions:
    assignment / augmented / annotated targets, for and with targets, imports, except-as, walrus,
    nested def/class names, parameters (at the def line). Writes through a subscript or attribute
    (a[i] = x, a.f = x, del a[i]) and in-place method calls (a.append(x) as a statement, or a known
    mutating method such as pop/put/heappush) are weak definitions of the base variable: they do
    not kill earlier definitions. Following the CoRe definition ("lineB reads varA"), a store reads
    only its value and indices, while a method call also reads its receiver (the object is passed
    to the method).
  * Static path semantics: every branch may go either way, except literal `while True` (no exit
    edge) and calls to exit()/quit()/sys.exit()/os._exit(), which end the function.
  * Exceptions: every statement of a try body has an edge to each handler (for reaching
    definitions); for post-dominance only the try header branches to the handlers.
  * Intra-procedural: calls are opaque (a call reads its arguments, nothing more), nested
    functions and lambdas are not entered except for the free names they read.
"""
from __future__ import annotations

import ast
import re
from collections import defaultdict, deque
from dataclasses import dataclass, field

TERMINATORS = {"exit", "quit", "sys.exit", "os._exit"}
MUTATING_METHODS = {"append", "extend", "insert", "pop", "remove", "sort", "reverse", "clear", "add",
                    "update", "discard", "setdefault", "popitem", "put", "put_nowait", "get_nowait",
                    "appendleft", "popleft", "extendleft", "rotate", "push", "difference_update",
                    "intersection_update", "symmetric_difference_update", "fill", "write"}
HEAP_FUNCS = {"heappush", "heappop", "heapify", "heappushpop", "heapreplace", "shuffle", "insort",
              "insort_left", "insort_right"}


_OPTS = {"store_reads_base": False}   # ablation switch, set by FunctionAnalysis(store_reads_base=...)

# ---------------------------------------------------------------- source handling

def strip_line_numbers(snippet: str) -> list[str]:
    """CoRe prints `str(n)` padded to width max(4, len(str(n)) + 2) before each source line."""
    out = []
    for i, line in enumerate(snippet.splitlines(), 1):
        if not line.startswith(str(i)):
            raise ValueError(f"line {i} not numbered: {line[:20]!r}")
        out.append(line[max(4, len(str(i)) + 2):])
    return out


_PY2_FIXES = [
    (re.compile(r"^(\s*)print\s*$"), r"\1print()"),
    (re.compile(r"^(\s*)print\s+>>\s*([\w.]+)\s*,\s*(.*?)(,?)\s*$"), r"\1print(\3, file=\2)"),
    (re.compile(r"^(\s*)print\b(?!\s*\()\s*(.*?)\s*(,?)\s*$"), r"\1print(\2)"),
    (re.compile(r"^(\s*)print\s+(\(.*\).+)$"), r"\1print(\2)"),
    (re.compile(r"except\s+([\w.()\s,]+?)\s*,\s*(\w+)\s*:"), r"except \1 as \2:"),
    (re.compile(r"<>"), "!="),
    (re.compile(r"`([^`]*)`"), r"repr(\1)"),
    (re.compile(r"\b0([0-7]+)\b"), r"0o\1"),
    (re.compile(r"(\d+)[lL]\b"), r"\1"),
    (re.compile(r"^(\s*)exec\s+(.+)$"), r"\1exec(\2)"),
    (re.compile(r"\bur(['\"])"), r"u\1"),
]


def parse_lines(lines: list[str], max_fixes: int = 200) -> tuple[ast.Module, int]:
    """Parse; on a SyntaxError rewrite the offending line with Python-2 -> 3 fixes (line count kept).
    Returns the tree and the number of rewritten lines."""
    lines = list(lines)
    fixed = 0
    for _ in range(max_fixes):
        try:
            return ast.parse("\n".join(lines)), fixed
        except SyntaxError as e:
            i = (e.lineno or 1) - 1
            if i >= len(lines):
                raise
            old = lines[i]
            new = old
            for pat, rep in _PY2_FIXES:
                cand = pat.sub(rep, new)
                if cand != new:
                    new = cand
                    if pat.pattern.startswith("^(\\s*)print"):
                        break
            if new == old:  # unknown construct: neutralise the line, keep indentation
                ind = re.match(r"\s*", old).group(0)
                new = ind + "pass"
                if new == old:
                    raise
            lines[i] = new
            fixed += 1
    raise SyntaxError("too many fixes")


def find_function(tree: ast.AST, name: str, start: int):
    best = None
    for n in ast.walk(tree):
        if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) and n.name == name:
            if n.lineno == start or (n.decorator_list and n.decorator_list[0].lineno == start):
                return n
            if best is None or abs(n.lineno - start) < abs(best.lineno - start):
                best = n
    return best


# ---------------------------------------------------------------- expression helpers

def base_name(e: ast.AST) -> ast.Name | None:
    while isinstance(e, (ast.Subscript, ast.Attribute, ast.Starred)):
        e = e.value
    return e if isinstance(e, ast.Name) else None


def reads(e: ast.AST | None) -> set[str]:
    """Names read by an expression; names bound inside comprehensions / lambdas are excluded."""
    if e is None:
        return set()
    out: set[str] = set()

    def visit(n, bound: frozenset):
        if isinstance(n, ast.Name):
            if isinstance(n.ctx, ast.Load) and n.id not in bound:
                out.add(n.id)
            return
        if isinstance(n, (ast.ListComp, ast.SetComp, ast.GeneratorExp, ast.DictComp)):
            b = set(bound)
            for g in n.generators:
                visit(g.iter, frozenset(b))
                b |= {t.id for t in ast.walk(g.target) if isinstance(t, ast.Name)}
                for c in g.ifs:
                    visit(c, frozenset(b))
            elts = [n.key, n.value] if isinstance(n, ast.DictComp) else [n.elt]
            for x in elts:
                visit(x, frozenset(b))
            return
        if isinstance(n, ast.Lambda):
            a = n.args
            b = set(bound) | {x.arg for x in a.posonlyargs + a.args + a.kwonlyargs}
            b |= {x.arg for x in (a.vararg, a.kwarg) if x}
            for d in a.defaults + [d for d in a.kw_defaults if d]:
                visit(d, bound)
            visit(n.body, frozenset(b))
            return
        if isinstance(n, ast.NamedExpr):
            visit(n.value, bound)
            return
        for c in ast.iter_child_nodes(n):
            visit(c, bound)

    visit(e, frozenset())
    return out


def call_name(c: ast.Call) -> str:
    f = c.func
    if isinstance(f, ast.Name):
        return f.id
    if isinstance(f, ast.Attribute):
        b = f.value
        return f"{b.id}.{f.attr}" if isinstance(b, ast.Name) else f".{f.attr}"
    return ""


# ---------------------------------------------------------------- definitions

@dataclass(frozen=True)
class Def:
    var: str
    line: int
    node: int
    weak: bool = False


@dataclass
class Node:
    id: int
    line: int
    kind: str                     # entry, exit, stmt, branch
    stmt: ast.AST | None = None
    defs: list[tuple[Def, set[str]]] = field(default_factory=list)   # (def, names it reads)
    cond_reads: set[str] = field(default_factory=set)                # names read by a branch test
    conditional: bool = False     # if / while / for / match-case header (a "conditional statement")


def target_defs(t: ast.AST, value_reads: set[str], value: ast.AST | None = None):
    """Yield (name, line, weak, reads) for an assignment target."""
    if isinstance(t, ast.Name):
        yield t.id, t.lineno, False, set(value_reads)
    elif isinstance(t, ast.Starred):
        yield from target_defs(t.value, value_reads, None)
    elif isinstance(t, (ast.Tuple, ast.List)):
        pairwise = (isinstance(value, (ast.Tuple, ast.List)) and len(value.elts) == len(t.elts)
                    and not any(isinstance(x, ast.Starred) for x in value.elts + t.elts))
        for i, el in enumerate(t.elts):
            if pairwise:
                yield from target_defs(el, reads(value.elts[i]), value.elts[i])
            else:
                yield from target_defs(el, value_reads, None)
    elif isinstance(t, (ast.Subscript, ast.Attribute)):
        b = base_name(t)
        if b is not None:
            # weak update: a store a[i] = v reads v and the indices, not the old object (the old
            # definitions of a are not killed, so they still reach later reads of a)
            yield b.id, b.lineno, True, set(value_reads) | index_reads(t) | (
                {b.id} if _OPTS["store_reads_base"] else set())


def index_reads(t: ast.AST) -> set[str]:
    """Names read by the subscripts along an access chain a[i].f[j] (not the base object)."""
    out = set()
    while isinstance(t, (ast.Subscript, ast.Attribute, ast.Starred)):
        if isinstance(t, ast.Subscript):
            out |= reads(t.slice)
        t = t.value
    return out


def arg_reads(c: ast.Call) -> set[str]:
    out = set()
    for x in c.args + [k.value for k in c.keywords]:
        out |= reads(x)
    return out


def heap_reads(c: ast.Call) -> set[str]:
    """heappush(h, x): the new h reads the old h, x and any indices into h."""
    out = reads(c.args[0])
    for x in c.args[1:] + [k.value for k in c.keywords]:
        out |= reads(x)
    return out


def mutation_defs(e: ast.AST, discarded: bool):
    """Weak definitions of objects mutated by method calls inside expression e."""
    for c in ast.walk(e):
        if not isinstance(c, ast.Call):
            continue
        f = c.func
        if isinstance(f, ast.Attribute):
            b = base_name(f.value)
            if b is None:
                continue
            is_module_call = isinstance(f.value, ast.Name) and f.attr in HEAP_FUNCS
            if is_module_call and c.args:
                tb = base_name(c.args[0])
                if tb is not None:
                    yield tb.id, tb.lineno, True, heap_reads(c)
                continue
            if (discarded and c is e) or f.attr in MUTATING_METHODS:
                yield b.id, b.lineno, True, arg_reads(c) | index_reads(f.value) | {b.id}
        elif isinstance(f, ast.Name) and f.id in HEAP_FUNCS and c.args:
            tb = base_name(c.args[0])
            if tb is not None:
                yield tb.id, tb.lineno, True, heap_reads(c)


def walrus_defs(e: ast.AST | None):
    if e is None:
        return
    for n in ast.walk(e):
        if isinstance(n, ast.NamedExpr):
            yield n.target.id, n.target.lineno, False, reads(n.value)


def is_terminator(s: ast.AST) -> bool:
    return (isinstance(s, ast.Expr) and isinstance(s.value, ast.Call)
            and call_name(s.value) in TERMINATORS)


def is_true_const(e: ast.AST) -> bool:
    return isinstance(e, ast.Constant) and bool(e.value) is True and e.value is not None


# ---------------------------------------------------------------- CFG

class FunctionAnalysis:
    def __init__(self, func: ast.FunctionDef | ast.AsyncFunctionDef, loop_carried: bool = True,
                 store_reads_base: bool = False):
        """Ablations: loop_carried=False drops loop back edges from reaching definitions (only
        dependences along acyclic paths; control dependence unaffected); store_reads_base=True makes
        a store a[i] = v also read the old a."""
        _OPTS["store_reads_base"] = store_reads_base
        self.func = func
        self.loop_carried = loop_carried
        self.back: set[tuple[int, int]] = set()
        self.nodes: list[Node] = []
        self.succ: dict[int, set[int]] = defaultdict(set)      # full CFG (reaching definitions)
        self.csucc: dict[int, set[int]] = defaultdict(set)     # structural CFG (post-dominance)
        self.entry = self._new(func.lineno, "entry")
        self.exit = self._new(func.end_lineno or func.lineno, "exit")
        self._params()
        self.loops: list[dict] = []
        self.trys: list[list[int]] = []
        outs = self._block(func.body, [self.entry])
        for p in outs:
            self._edge(p, self.exit)
        self._fix_nonterminating()
        self._postdominators()
        self._control_dependence()
        self._reaching_definitions()
        self._index()

    # -- construction
    def _new(self, line, kind, stmt=None) -> int:
        n = Node(len(self.nodes), line, kind, stmt)
        self.nodes.append(n)
        return n.id

    def _edge(self, a, b, structural=True):
        self.succ[a].add(b)
        if structural:
            self.csucc[a].add(b)

    def _params(self):
        a = self.func.args
        e = self.nodes[self.entry]
        for x in a.posonlyargs + a.args + a.kwonlyargs + [v for v in (a.vararg, a.kwarg) if v]:
            e.defs.append((Def(x.arg, x.lineno, self.entry), set()))

    def _stmt_node(self, s, preds, kind="stmt") -> int:
        n = self._new(s.lineno, kind, s)
        for p in preds:
            self._edge(p, n)
        if self.trys:
            self.trys[-1].append(n)
        return n

    def _add(self, n, gen):
        node = self.nodes[n]
        for var, line, weak, rd in gen:
            node.defs.append((Def(var, line, n, weak), rd))

    def _simple(self, s, n):
        if isinstance(s, ast.Assign):
            r = reads(s.value)
            for t in s.targets:
                self._add(n, target_defs(t, r, s.value))
            self._add(n, walrus_defs(s.value))
            self._add(n, mutation_defs(s.value, False))
        elif isinstance(s, ast.AnnAssign):
            if s.value is not None:
                self._add(n, target_defs(s.target, reads(s.value), s.value))
                self._add(n, mutation_defs(s.value, False))
        elif isinstance(s, ast.AugAssign):
            r = reads(s.value)
            t = s.target
            if isinstance(t, ast.Name):
                self._add(n, [(t.id, t.lineno, False, r | {t.id})])
            else:
                b = base_name(t)
                self._add(n, target_defs(t, r | ({b.id} if b else set())))
            self._add(n, mutation_defs(s.value, False))
        elif isinstance(s, ast.Expr):
            self._add(n, walrus_defs(s.value))
            self._add(n, mutation_defs(s.value, True))
        elif isinstance(s, ast.Delete):
            for t in s.targets:
                if isinstance(t, (ast.Subscript, ast.Attribute)):
                    self._add(n, target_defs(t, set()))
        elif isinstance(s, (ast.Import, ast.ImportFrom)):
            for a in s.names:
                nm = (a.asname or a.name).split(".")[0]
                if nm != "*":
                    self._add(n, [(nm, s.lineno, False, set())])
        elif isinstance(s, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            free = set()
            for x in ast.walk(s):
                if isinstance(x, ast.Name) and isinstance(x.ctx, ast.Load):
                    free.add(x.id)
            self._add(n, [(s.name, s.lineno, False, free)])
        elif isinstance(s, (ast.Return, ast.Raise)):
            v = s.value if isinstance(s, ast.Return) else s.exc
            if v is not None:
                self._add(n, walrus_defs(v))
                self._add(n, mutation_defs(v, False))

    def _block(self, stmts, preds) -> list[int]:
        for s in stmts:
            preds = self._statement(s, preds)
        return preds

    def _statement(self, s, preds) -> list[int]:
        if isinstance(s, ast.If):
            n = self._stmt_node(s, preds, "branch")
            node = self.nodes[n]
            node.conditional, node.cond_reads = True, reads(s.test)
            self._add(n, walrus_defs(s.test))
            self._add(n, mutation_defs(s.test, False))
            outs = self._block(s.body, [n])
            outs += self._block(s.orelse, [n]) if s.orelse else [n]
            return outs
        if isinstance(s, (ast.While, ast.For, ast.AsyncFor)):
            n = self._stmt_node(s, preds, "branch")
            node = self.nodes[n]
            node.conditional = True
            if isinstance(s, ast.While):
                node.cond_reads = reads(s.test)
                self._add(n, walrus_defs(s.test))
                self._add(n, mutation_defs(s.test, False))
                infinite = is_true_const(s.test)
            else:
                node.cond_reads = reads(s.iter)
                self._add(n, target_defs(s.target, reads(s.iter), None))
                self._add(n, mutation_defs(s.iter, False))
                infinite = False
            ctx = {"header": n, "breaks": [], "infinite": infinite}
            self.loops.append(ctx)
            body_out = self._block(s.body, [n])
            for p in body_out:
                self._edge(p, n)
                self.back.add((p, n))
            self.loops.pop()
            exits = [] if infinite else [n]
            if s.orelse:
                exits = self._block(s.orelse, exits) if exits else []
            return exits + ctx["breaks"]
        if isinstance(s, ast.Break):
            n = self._stmt_node(s, preds)
            if self.loops:
                self.loops[-1]["breaks"].append(n)
            return []
        if isinstance(s, ast.Continue):
            n = self._stmt_node(s, preds)
            if self.loops:
                self._edge(n, self.loops[-1]["header"])
                self.back.add((n, self.loops[-1]["header"]))
            return []
        if isinstance(s, (ast.Return, ast.Raise)) or is_terminator(s):
            n = self._stmt_node(s, preds)
            self._simple(s, n)
            self._edge(n, self.exit)
            return []
        if isinstance(s, (ast.With, ast.AsyncWith)):
            n = self._stmt_node(s, preds)
            for it in s.items:
                r = reads(it.context_expr)
                if it.optional_vars is not None:
                    self._add(n, target_defs(it.optional_vars, r, None))
            return self._block(s.body, [n])
        if isinstance(s, (ast.Try, getattr(ast, "TryStar", ast.Try))):
            n = self._stmt_node(s, preds)
            self.trys.append([n])
            body_out = self._block(s.body, [n])
            body_nodes = self.trys.pop()
            if self.trys:
                self.trys[-1].extend(body_nodes)
            outs = self._block(s.orelse, body_out) if s.orelse else body_out
            for h in s.handlers:
                hn = self._new(h.lineno, "stmt", h)
                if self.trys:
                    self.trys[-1].append(hn)
                self._edge(n, hn)
                for b in body_nodes[1:]:
                    self._edge(b, hn, structural=False)
                if h.name:
                    self._add(hn, [(h.name, h.lineno, False, reads(h.type))])
                outs += self._block(h.body, [hn])
            if s.finalbody:
                outs = self._block(s.finalbody, outs)
            return outs
        if isinstance(s, ast.Match):
            n = self._stmt_node(s, preds, "branch")
            self.nodes[n].conditional = True
            self.nodes[n].cond_reads = reads(s.subject)
            outs, prev = [], n
            for c in s.cases:
                cn = self._new(c.pattern.lineno, "branch", c)
                self.nodes[cn].conditional = True
                self.nodes[cn].cond_reads = reads(c.guard)
                self._edge(prev, cn)
                for x in ast.walk(c.pattern):
                    nm = getattr(x, "name", None)
                    if isinstance(nm, str):
                        self._add(cn, [(nm, c.pattern.lineno, False, reads(s.subject))])
                outs += self._block(c.body, [cn])
                prev = cn
            return outs + [prev]
        n = self._stmt_node(s, preds)
        self._simple(s, n)
        return [n]

    def _fix_nonterminating(self):
        """Nodes that cannot reach the exit (e.g. `while True` without break) get a pseudo exit edge
        from their loop header, so post-dominance is defined."""
        while True:
            pred = defaultdict(set)
            for a, bs in self.csucc.items():
                for b in bs:
                    pred[b].add(a)
            seen, stack = {self.exit}, [self.exit]
            while stack:
                for p in pred[stack.pop()]:
                    if p not in seen:
                        seen.add(p)
                        stack.append(p)
            missing = [n.id for n in self.nodes if n.id not in seen and self._reachable_from_entry(n.id)]
            if not missing:
                return
            heads = [m for m in missing if self.nodes[m].kind == "branch"] or missing
            self.csucc[min(heads, key=lambda m: self.nodes[m].line)].add(self.exit)

    def _reachable_from_entry(self, x) -> bool:
        if not hasattr(self, "_reach_set"):
            seen, stack = {self.entry}, [self.entry]
            while stack:
                for s in self.csucc[stack.pop()]:
                    if s not in seen:
                        seen.add(s)
                        stack.append(s)
            self._reach_set = seen
        return x in self._reach_set

    # -- analyses
    def _postdominators(self):
        ids = [n.id for n in self.nodes if self._reachable_from_entry(n.id) or n.id == self.exit]
        allset = set(ids)
        pdom = {i: set(allset) for i in ids}
        pdom[self.exit] = {self.exit}
        changed = True
        while changed:
            changed = False
            for i in ids:
                if i == self.exit:
                    continue
                ss = [pdom[s] for s in self.csucc[i] if s in pdom]
                new = (set.intersection(*ss) if ss else set()) | {i}
                if new != pdom[i]:
                    pdom[i], changed = new, True
        self.pdom = pdom
        ipdom = {}
        for i in ids:
            strict = pdom[i] - {i}
            for c in strict:  # immediate: the strict post-dominator post-dominated by all others
                if all(o in pdom[c] for o in strict):
                    ipdom[i] = c
                    break
        self.ipdom = ipdom

    def _control_dependence(self):
        cd = defaultdict(set)  # cd[a] = nodes directly control dependent on a
        for a in self.pdom:
            succs = self.csucc[a]
            if len(succs) < 2:
                continue
            stop = self.ipdom.get(a)
            for b in succs:
                x = b
                while x is not None and x != stop:
                    cd[a].add(x)
                    x = self.ipdom.get(x)
        self.cd = cd

    def _reaching_definitions(self):
        defs_of = defaultdict(set)
        for n in self.nodes:
            for d, _ in n.defs:
                defs_of[d.var].add(d)
        pred = defaultdict(set)
        for a, bs in self.succ.items():
            for b in bs:
                if self.loop_carried or (a, b) not in self.back:
                    pred[b].add(a)
        # statements unreachable from the entry (dead code, e.g. after break/return) define nothing
        live, stack = {self.entry}, [self.entry]
        while stack:
            for b in self.succ[stack.pop()]:
                if b not in live:
                    live.add(b)
                    stack.append(b)
        IN = {n.id: frozenset() for n in self.nodes}
        OUT = {n.id: frozenset() for n in self.nodes}
        order = sorted(range(len(self.nodes)), key=lambda i: self.nodes[i].line)
        changed = True
        while changed:
            changed = False
            for i in order:
                inn = frozenset().union(*(OUT[p] for p in pred[i])) if pred[i] else frozenset()
                node = self.nodes[i]
                strong = {d.var for d, _ in node.defs if not d.weak}
                gen = {d for d, _ in node.defs} if i in live else set()
                out = frozenset({d for d in inn if d.var not in strong} | gen)
                if inn != IN[i] or out != OUT[i]:
                    IN[i], OUT[i], changed = inn, out, True
        self.IN = IN
        # explicit (data) edges between definitions
        self.dd = defaultdict(set)
        reach_by_var = {}
        for n in self.nodes:
            rv = defaultdict(set)
            for d in IN[n.id]:
                rv[d.var].add(d)
            reach_by_var[n.id] = rv
            for d, rd in n.defs:
                for v in rd:
                    for src in rv.get(v, ()):
                        self.dd[src].add(d)
        self.reach_by_var = reach_by_var

    def _index(self):
        self.defs_at = defaultdict(set)   # (var, line) -> defs
        self.nodes_at = defaultdict(set)  # line -> node ids (every physical line of the statement)
        self.node_reads = {}              # node id -> all names the node reads
        for n in self.nodes:
            if n.kind in ("stmt", "branch"):
                lo, hi, rd = self._span_reads(n)
                for ln in range(lo, hi + 1):
                    self.nodes_at[ln].add(n.id)
                self.node_reads[n.id] = rd
            for d, _ in n.defs:
                self.defs_at[(d.var, d.line)].add(d)
        self.cond_in = defaultdict(set)   # def -> conditions reading it
        self.defs_in_node = defaultdict(set)
        for n in self.nodes:
            if n.conditional:
                for v in n.cond_reads:
                    for d in self.reach_by_var[n.id].get(v, ()):
                        self.cond_in[d].add(n.id)
            for d, _ in n.defs:
                self.defs_in_node[n.id].add(d)

    def _span_reads(self, n: Node) -> tuple[int, int, set[str]]:
        s = n.stmt
        if isinstance(s, (ast.If, ast.While)):
            return s.lineno, s.test.end_lineno, reads(s.test)
        if isinstance(s, (ast.For, ast.AsyncFor)):
            return s.lineno, s.iter.end_lineno, reads(s.iter) | index_reads(s.target)
        if isinstance(s, (ast.With, ast.AsyncWith)):
            return s.lineno, s.items[-1].context_expr.end_lineno, set().union(
                *(reads(it.context_expr) for it in s.items))
        if isinstance(s, ast.ExceptHandler):
            return s.lineno, (s.type.end_lineno if s.type else s.lineno), reads(s.type)
        if isinstance(s, ast.Match):
            return s.lineno, s.subject.end_lineno, reads(s.subject)
        if isinstance(s, ast.match_case):
            return s.pattern.lineno, (s.guard or s.pattern).end_lineno, reads(s.guard)
        if isinstance(s, (ast.Try, getattr(ast, "TryStar", ast.Try))):
            return s.lineno, s.lineno, set()
        if isinstance(s, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            return s.lineno, s.lineno, set()
        return s.lineno, s.end_lineno or s.lineno, reads(s)

    # -- queries (None = the tool cannot map the question onto the program)
    def control(self, s1: int, s2: int) -> bool | None:
        a_nodes = [i for i in self.nodes_at.get(s1, ()) if self.nodes[i].conditional]
        b_nodes = self.nodes_at.get(s2, set())
        if not self.nodes_at.get(s1) or not b_nodes:
            return None
        if not a_nodes:
            return False
        seen, stack = set(a_nodes), list(a_nodes)
        while stack:
            x = stack.pop()
            for y in self.cd.get(x, ()):
                if y in b_nodes:
                    return True
                if y not in seen and self.nodes[y].conditional:
                    seen.add(y)
                    stack.append(y)
        return False

    def _instance(self, var, line, infoflow: bool):
        """Map (var, line) to (start set, target set, kind).
        kind 'def': definitions of var written on that line (the CoRe notion of a variable instance).
        kind 'use': var is only read on that line; as a source it stands for the value read there
        (it flows into what the line computes from it), as a target for the value that reaches it."""
        defs = set(self.defs_at.get((var, line), ()))
        for nid in self.nodes_at.get(line, ()):          # target written on another physical line
            defs |= {d for d in self.defs_in_node[nid] if d.var == var}
        if defs:
            return defs, defs, "def"
        starts, targets = set(), set()
        for nid in self.nodes_at.get(line, ()):
            if var not in self.node_reads.get(nid, ()):
                continue
            node = self.nodes[nid]
            starts |= {d for d, rd in node.defs if var in rd}
            if infoflow and node.conditional and var in node.cond_reads:
                starts.add(nid)
            targets |= self.reach_by_var[nid].get(var, set())
        if not targets and not starts:
            return None
        return starts, targets, "use"

    def _query(self, src, dst, nxt, infoflow) -> bool | None:
        a, b = self._instance(*src, infoflow), self._instance(*dst, infoflow)
        if a is None or b is None:
            return None
        (starts, src_set, _), (_, targets, dkind) = a, b
        if dkind == "use" and src_set & targets:   # the source definition itself reaches the use
            self.last_trace = [self._label(next(iter(src_set & targets))), (dst[0], dst[1])]
            return True
        return self._reach(starts, targets, nxt)

    def data(self, src, dst) -> bool | None:
        return self._query(src, dst, self.dd.get, False)

    def infoflow(self, src, dst) -> bool | None:
        # condition nodes are represented by their node id (int), definitions by Def objects
        def nxt(x):
            if isinstance(x, Def):
                return self.dd.get(x, set()) | self.cond_in.get(x, set())
            out = set()
            for y in self.cd.get(x, ()):
                out |= self.defs_in_node[y]
                if self.nodes[y].conditional:
                    out.add(y)
            return out

        return self._query(src, dst, nxt, True)

    def _reach(self, starts, targets, nxt) -> bool:
        """Breadth-first search; the shortest witness chain is kept in self.last_trace as a list of
        (var, line) for definitions and ("<cond>", line) for branch conditions."""
        parent = {x: None for x in starts}
        queue = deque(starts)
        self.last_trace = None
        while queue:
            x = queue.popleft()
            for y in nxt(x) or ():
                if y in parent:
                    if y not in targets:
                        continue
                if y in targets:
                    chain, z = [y], x
                    while z is not None:
                        chain.append(z)
                        z = parent[z]
                    self.last_trace = [self._label(c) for c in reversed(chain)]
                    return True
                parent[y] = x
                queue.append(y)
        return False

    def _label(self, x):
        if isinstance(x, Def):
            return (x.var, x.line)
        return ("<cond>", self.nodes[x].line)


# ---------------------------------------------------------------- convenience

def analyze_snippet(snippet: str, funname: str, start: int,
                    **opts) -> tuple[FunctionAnalysis | None, dict]:
    info = {"py2_fixed_lines": 0, "error": None}
    try:
        lines = strip_line_numbers(snippet)
        tree, info["py2_fixed_lines"] = parse_lines(lines)
        f = find_function(tree, funname, start)
        if f is None:
            info["error"] = "function not found"
            return None, info
        return FunctionAnalysis(f, **opts), info
    except Exception as e:  # noqa: BLE001 - reported as unanswered
        info["error"] = f"{type(e).__name__}: {e}"
        return None, info


def dependence_summary(source: str, start_line: int, name: str) -> dict[str, list[str]] | None:
    """Per-function summary for the agent (condition C2) and for the manual check: for every
    variable the function writes, the variables and parameters whose values can influence it,
    through data or control dependence (information flow, transitive, within the function).
    Returns {variable: sorted sources} or None if the function cannot be analysed."""
    try:
        tree = ast.parse(source)
    except SyntaxError:
        return None
    f = find_function(tree, name, start_line)
    if f is None:
        return None
    try:
        fa = FunctionAnalysis(f)
    except Exception:  # noqa: BLE001 - unanalysable function: no summary
        return None
    params = {a.arg for a in (*f.args.posonlyargs, *f.args.args, *f.args.kwonlyargs)} | \
        {a.arg for a in (f.args.vararg, f.args.kwarg) if a}
    instances = sorted(fa.defs_at)                       # (var, line) definitions, params included
    out: dict[str, set[str]] = defaultdict(set)
    for v, lv in instances:
        if v in params or v == "_":
            continue
        for u, lu in instances:
            if u != v and fa.infoflow((u, lu), (v, lv)):
                out[v].add(u)
    return {v: sorted(s) for v, s in sorted(out.items())}
