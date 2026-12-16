"""Run the Part 2 arms on SWE-bench Verified with mini-swe-agent.

Arms
  A  baseline: the standard mini-swe-agent SWE-bench prompt.
  L  localization phase, then fix with the localized files/functions as context.
  B  localization phase, the LLM extracts structure of the localized code, then fix.
  C  localization phase, deterministic tools extract the structure of the same code (calls and
     writes from ast, callers from PyCG), then fix.
  C2 (exploratory) C plus the data/control flow inside each localized function (dep_tool).
     Can be added to a finished run (--arms C2): it reuses the saved localizations.
  O  oracle localization (upper bound): no localization phase; the context names the files and
     functions the gold patch changes (--oracle file), in exactly the format and wording of L.
     Locations only: never the patch, the tests or the fix.
  OC oracle localization plus the deterministic structure of C, computed on the oracle locations.
  OB oracle localization plus the LLM-extracted structure of B on the same oracle span (same
     extraction prompt and call as B). Can be added to a finished oracle run (--arms OB).

For each (task, repeat) the localization phase runs once and is shared by L, B and C,
so B and C differ only in who extracts the structure. Every arm has the same fix budget
(--step-limit steps); L, B and C also run the shared localization phase, capped at
--loc-steps and reported separately as preparation cost. The agent never
sees gold patches, tests or evaluation data: only the issue text and the repository.

Output layout (OUT = --out):
  OUT/<arm>/r<k>/<instance>/<instance>.traj.json   fix trajectories (incl. reasoning)
  OUT/<arm>/r<k>/preds.json                         patches, SWE-bench format
  OUT/loc/r<k>/<instance>/                          localization trajectory, loc.json,
                                                    span, B and C extraction, contexts
"""
from __future__ import annotations

import argparse
import ast
import concurrent.futures as cf
import copy
import hashlib
import json
import re
import tempfile
import threading
import subprocess
import sys
import time
import traceback
from pathlib import Path

import litellm
import pandas as pd
import yaml
from minisweagent.agents.default import DefaultAgent
from minisweagent.config import builtin_config_dir
from minisweagent.models import get_model
from minisweagent.environments import get_environment
from minisweagent.environments.singularity import SingularityEnvironment
from minisweagent.run.benchmarks.swebench import get_swebench_docker_image_name, update_preds_file

import dep_tool
import structure
from overlay import create_overlay

FINAL = {"Submitted", "LimitsExceeded", "ContextWindowExceededError"}  # agent outcomes, not infrastructure failures
BUDGET_RULE = "equal_fix_budget"  # every arm fixes with --step-limit steps; localization is extra (since 27 Nov)


class CircuitBreaker:
    """Stops the whole run when infrastructure failures (any outcome not in FINAL) become
    frequent: at least MIN_FAILS failures and at least RATE of all finished units. A broken
    environment must not burn GPU hours or produce wrong results quietly."""
    MIN_FAILS, RATE = 5, 0.2

    def __init__(self):
        self.done = self.failed = 0
        self.tripped = False
        self.lock = threading.Lock()

    def record(self, status: str, what: str) -> None:
        with self.lock:
            self.done += 1
            if status not in FINAL:
                self.failed += 1
            if not self.tripped and self.failed >= self.MIN_FAILS and self.failed >= self.RATE * self.done:
                self.tripped = True
                log(f"CIRCUIT BREAKER: {self.failed} infrastructure failures in {self.done} units "
                    f"(last: {what} -> {status}); no new units will start")


BREAKER = CircuitBreaker()
ORACLE: dict[str, dict] = {}  # arms O/OC: gold files and functions per task (--oracle)
SIF_DIR = Path(__file__).resolve().parent.parent / "sif"
# working-tree diff through a temporary index, so the agent's own git index is not touched
SNAPSHOT_DIFF = ("cd /testbed && cp .git/index /tmp/nca_snap_index && GIT_INDEX_FILE=/tmp/nca_snap_index git add -A "
                 "&& GIT_INDEX_FILE=/tmp/nca_snap_index git diff --cached; rm -f /tmp/nca_snap_index")
MAX_OUTPUT = 1_000_000  # characters kept of one command output (head + tail)


def cap_output(out: dict) -> dict:
    text = out.get("output") or ""
    if len(text) > MAX_OUTPUT:
        half = MAX_OUTPUT // 2
        out["output"] = text[:half] + f"\n[... {len(text) - MAX_OUTPUT} characters removed ...]\n" + text[-half:]
    return out


def sif_name(instance: dict) -> str:
    return get_swebench_docker_image_name(instance).split("/")[-1].replace(":", "_") + ".sif"


class OverlayEnvironment(SingularityEnvironment):
    """Runs commands on the read-only SIF image plus one sparse overlay file for the agent's
    writes, instead of unpacking the image into a sandbox directory. On the parallel file
    system this replaces thousands of small files by two big ones (measured: setup 17.8 s ->
    0.15 s, per command 3.3 s -> about 0.4 s, cleanup 9.7 s -> 0.01 s)."""

    def _build_sandbox(self) -> Path:
        return create_overlay(self.config.executable)

    def execute(self, action: dict, cwd: str = "", *, timeout: int | None = None) -> dict:
        command = action.get("command", "")
        cmd = [self.config.executable, *self.config.global_args, "exec", *self.config.exec_args]
        work_dir = cwd or self.config.cwd
        if work_dir and work_dir != "/":
            cmd.extend(["--pwd", work_dir])
        for key, value in self.config.env.items():
            cmd.extend(["--env", f"{key}={value}"])
        cmd.extend(["--overlay", str(self.sandbox_dir), self.config.image, "bash", "-c", command])
        try:
            r = subprocess.run(cmd, text=True, timeout=timeout or self.config.timeout, encoding="utf-8",
                               errors="replace", stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            output = {"output": r.stdout, "returncode": r.returncode, "exception_info": ""}
        except Exception as e:
            raw = getattr(e, "output", None)
            raw = raw.decode("utf-8", errors="replace") if isinstance(raw, bytes) else (raw or "")
            output = {"output": raw, "returncode": -1,
                      "exception_info": f"An error occurred while executing the command: {e}",
                      "extra": {"exception_type": type(e).__name__, "exception": str(e)}}
        self._check_finished(output)
        return output

    def cleanup(self):
        Path(self.sandbox_dir).unlink(missing_ok=True)


ENV_MODE = "sandbox"


def get_sb_environment(cfg: dict, instance: dict):
    """Like mini-swe-agent's, but builds the environment from a local SIF image when available:
    many parallel pulls from Docker Hub into one Apptainer cache fail at job start."""
    env_config = dict(cfg["environment"])
    sif = SIF_DIR / sif_name(instance)
    if not sif.exists():  # never pull from Docker Hub at run time (rate limits)
        raise RuntimeError(f"missing local image {sif.name}: run prefetch.slurm first")
    env_config["image"] = str(sif)
    if ENV_MODE == "overlay":
        env_config.pop("environment_class", None)
        env = OverlayEnvironment(**env_config)
    else:
        env = get_environment(env_config)
    # cap pathological command outputs (one sphinx episode printed > 1 GB): the agent sees at
    # most 10k characters anyway, but the full output was stored in the trajectory
    _execute = env.execute

    def capped(action, *a, **kw):
        return cap_output(_execute(action, *a, **kw))

    env.execute = capped
    # health check: an environment that cannot run a command is an infrastructure failure,
    # not an agent failure (otherwise the agent burns its steps on errors)
    probe = env.execute({"command": "cd /testbed && git status --porcelain >/dev/null && echo ENV_OK"})
    if "ENV_OK" not in probe.get("output", ""):
        env.cleanup()
        raise RuntimeError(f"environment health check failed: {probe.get('output', '')[:300]}")
    return env


PRINT_LOCK = threading.Lock()

LOC_TEMPLATE = """<pr_description>
Consider the following PR description:
{{task}}
</pr_description>

<instructions>
# Task Instructions

This is the LOCALIZATION phase. Your only job is to find the code that has to be changed to
resolve the issue in the PR description. Do NOT modify any file in the repository.

Explore the repository in /testbed with shell commands (grep, find, ls, sed -n, cat, python).
Each response must contain reasoning text and at least one bash tool call. Every command runs
in a new subshell in /testbed.

When you are done, write your answer to /testbed/loc.json in this exact format, ranked from
most to least likely, with at most 3 files and 5 functions, source files only (no tests):

{"files": ["path/relative/to/testbed.py"], "functions": ["path/relative/to/testbed.py::Class.method", "path/relative/to/testbed.py::function"]}

Then submit with this EXACT command, as a separate command:

echo COMPLETE_TASK_AND_SUBMIT_FINAL_OUTPUT && cat /testbed/loc.json

You have at most {{step_limit}} steps in this phase.
</instructions>
"""

EXTRACT_PROMPT = """You are given Python source files from a repository and a list of target functions.
Extract the structure of each target function from the code below. Output ONLY a JSON list, one
object per target, in this exact schema:

[{{"id": "<file>::<Qualified.name>", "params": ["..."], "calls": ["..."], "called_by": ["<file>::<Qualified.name>"], "writes": ["..."]}}]

Rules:
- calls: names of the functions or methods it calls (for self.foo() write "foo", for mod.bar() write "mod.bar").
- called_by: ids of functions IN THE GIVEN FILES that call it.
- writes: variables and attributes it assigns (attributes of self as "self.x").
- If the target list is empty, return one object per function or method defined in the files,
  with only the "id" field filled and empty lists elsewhere.

Target functions:
{targets}

Files:
{files}
"""

CONTEXT_HEADER = "<localization>\nA previous analysis phase identified the code most likely to need changes.\n"


def log(msg: str) -> None:
    with PRINT_LOCK:
        print(time.strftime("%H:%M:%S"), msg, flush=True)


def build_config(args) -> dict:
    cfg = yaml.safe_load((builtin_config_dir / "benchmarks" / "swebench.yaml").read_text())
    tpl = cfg["agent"]["instance_template"]
    anchor = "</pr_description>\n"
    assert anchor in tpl
    cfg["agent"]["instance_template"] = tpl.replace(
        anchor, anchor + "{% if context %}\n{{context}}\n{% endif %}", 1)
    cfg["environment"]["environment_class"] = "singularity"
    # no network inside the agent sandbox: the agent cannot fetch upstream fixes
    cfg["environment"]["exec_args"] = ["--contain", "--cleanenv", "--fakeroot", "--net", "--network", "none"]
    # --cleanenv + non-interactive bash leaves the base conda python on PATH, without the
    # project's dependencies. Use the task's own environment (the one the tests run in).
    cfg["environment"]["env"]["PATH"] = ("/opt/miniconda3/envs/testbed/bin:/opt/miniconda3/bin:"
                                         "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin")
    cfg["model"]["model_name"] = f"hosted_vllm/{args.model}"
    cfg["model"]["model_kwargs"] = {
        "api_base": args.api_base, "drop_params": False, "temperature": args.temperature,
        "parallel_tool_calls": True,
    }
    if args.reasoning_effort:  # empty for models without a reasoning mode (they may reject it)
        cfg["model"]["model_kwargs"]["reasoning_effort"] = args.reasoning_effort
    if args.model_timeout:  # client patience for one model call; unset = litellm default (600 s)
        cfg["model"]["model_kwargs"]["timeout"] = args.model_timeout
    cfg["model"]["cost_tracking"] = "ignore_errors"
    return cfg


def config_fingerprint(args, cfg: dict) -> str:
    """sha256 of everything that defines agent behaviour: the mini-swe-agent config (without the
    job-specific server address), our prompts and the budgets. Equal hashes = same agent setup."""
    agent_cfg = copy.deepcopy(cfg)
    agent_cfg["model"]["model_kwargs"].pop("api_base", None)
    keys = ("model", "temperature", "reasoning_effort", "step_limit", "loc_steps", "span_chars",
            "struct_chars", "env_mode", "span_mode")
    blob = {"agent_config": agent_cfg, "prompts": [LOC_TEMPLATE, EXTRACT_PROMPT, CONTEXT_HEADER],
            "budget_rule": BUDGET_RULE, **{k: getattr(args, k) for k in keys}}
    return hashlib.sha256(json.dumps(blob, sort_keys=True, default=str).encode()).hexdigest()


def run_agent(cfg: dict, instance: dict, template: str | None, step_limit: int,
              traj_path: Path, meta: dict, context: str = "") -> tuple[dict, object, DefaultAgent | None]:
    """Run one agent episode; returns (info, env, agent). The caller cleans up env."""
    cfg = copy.deepcopy(cfg)
    agent_cfg = dict(cfg["agent"], step_limit=step_limit, output_path=traj_path)  # saved after every step
    if template is not None:
        agent_cfg["instance_template"] = template
    env, agent, info = None, None, {}
    exit_status, submission, extra, snap = None, "", {}, {}
    try:
        env = get_sb_environment(cfg, instance)
        agent = DefaultAgent(get_model(config=cfg["model"]), env, **agent_cfg)
        if step_limit > 75:  # budget test: the edits as they stood when the grid budget would have ended
            inner_step = agent.step

            def step():
                out = inner_step()
                if agent.n_calls == 75 and not snap:
                    snap["diff"] = env.execute({"command": SNAPSHOT_DIFF}).get("output", "")
                return out
            agent.step = step
        info = agent.run(instance["problem_statement"], context=context)
        exit_status, submission = info.get("exit_status"), info.get("submission") or ""
        if exit_status in ("LimitsExceeded", "ContextWindowExceededError"):  # edits left at the limit
            extra["limit_diff"] = env.execute({"command": SNAPSHOT_DIFF}).get("output", "")
        if snap:
            extra["diff_at_75"] = snap["diff"]
    except Exception as e:
        exit_status = type(e).__name__
        extra = {"traceback": traceback.format_exc(), "exception_str": str(e)}
    finally:
        if agent is not None:
            agent.save(traj_path, {"info": {"exit_status": exit_status, "submission": submission, **extra},
                                   "instance_id": instance["instance_id"], "nca": meta})
        else:
            traj_path.parent.mkdir(parents=True, exist_ok=True)
            traj_path.write_text(json.dumps({"info": {"exit_status": exit_status, "submission": "", **extra},
                                             "instance_id": instance["instance_id"], "nca": meta, "messages": []}))
    return {"exit_status": exit_status, "submission": submission,
            "steps": agent.n_calls if agent else 0}, env, agent


def done(traj_path: Path) -> bool:
    if not traj_path.exists():
        return False
    try:
        return json.loads(traj_path.read_text())["info"]["exit_status"] in FINAL
    except Exception:
        return False


def parse_json_obj(text: str, kind=dict):
    """First JSON object (or list) found in text, else None."""
    opener, closer = ("{", "}") if kind is dict else ("[", "]")
    for m in re.finditer(re.escape(opener), text):
        depth = 0
        for j in range(m.start(), len(text)):
            depth += text[j] == opener
            depth -= text[j] == closer
            if depth == 0:
                try:
                    obj = json.loads(text[m.start(): j + 1])
                    if isinstance(obj, kind):
                        return obj
                except json.JSONDecodeError:
                    pass
                break
    return None


def norm_path(p: str) -> str:
    p = p.strip().removeprefix("/testbed/").removeprefix("testbed/").lstrip("./")
    return p


# ---------------------------------------------------------------- localization + extraction

def reduce_source(src: str, names: set[str]) -> str | None:
    """Parseable excerpt of a large file: its imports, plus every top-level function whose
    subtree defines one of `names`, plus, for classes, the class header and only the matching
    methods. Used when a localized file does not fit the span, instead of skipping the file."""
    try:
        tree = ast.parse(src)
    except SyntaxError:
        return None
    lines = src.splitlines()
    keep: list[tuple[int, int]] = []

    def span(node):  # include decorators
        start = min([node.lineno] + [d.lineno for d in getattr(node, "decorator_list", [])])
        return start, node.end_lineno

    def defines(node) -> bool:
        return any(isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)) and n.name in names
                   for n in ast.walk(node))

    for node in tree.body:
        if isinstance(node, (ast.Import, ast.ImportFrom)):
            keep.append((node.lineno, node.end_lineno))
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)) and defines(node):
            keep.append(span(node))
        elif isinstance(node, ast.ClassDef) and defines(node):
            first = node.body[0]
            keep.append((span(node)[0], min([first.lineno] + [d.lineno for d in getattr(first, "decorator_list", [])]) - 1))
            for m in node.body:
                if isinstance(m, (ast.FunctionDef, ast.AsyncFunctionDef)) and (m.name in names or m.name == "__init__"):
                    keep.append(span(m))
    if not any(b - a > 0 for a, b in keep):
        return None
    out = "\n".join("\n".join(lines[a - 1:b]) for a, b in sorted(set(keep)) if b >= a) + "\n"
    try:
        ast.parse(out)
    except SyntaxError:
        return None
    return out


def read_span(env, files: list[str], max_chars: int, mode: str = "file",
              names: set[str] | None = None) -> dict[str, str]:
    """Source of the localized files, in rank order, while the total fits max_chars.
    The same span is given to every extractor (B, C, D). With mode="functions", a file that
    does not fit is reduced to the definitions of the localized functions instead of skipped."""
    span, total = {}, 0
    for f in files:
        if not f.endswith(".py"):
            continue
        out = env.execute({"command": f"test -f '{f}' && cat '{f}'"})
        if out["returncode"] != 0:
            continue
        src = out["output"]
        budget = 2 * max_chars if not span else max_chars - total
        if len(src) > budget and mode == "functions" and names:
            src = reduce_source(src, names) or ""
        if not src or len(src) > budget:
            continue
        span[f] = src
        total += len(src)
    return span


def ast_index(span: dict[str, str]) -> dict[str, dict]:
    with tempfile.TemporaryDirectory() as d:
        for rel, src in span.items():
            (Path(d) / rel).parent.mkdir(parents=True, exist_ok=True)
            (Path(d) / rel).write_text(src)
        return structure.repo_index(Path(d), list(span))


def match_targets(index: dict[str, dict], loc_functions: list[str]) -> list[str]:
    all_funcs = [f for info in index.values() for f in info["functions"]]
    ids = {f["id"] for f in all_funcs}
    targets = []
    for raw in loc_functions:
        raw = raw.strip()
        path, _, qual = raw.partition("::") if "::" in raw else ("", "", raw)
        path = norm_path(path)
        cand = f"{path}::{qual}"
        if cand in ids:
            hit = cand
        else:
            hits = [f["id"] for f in all_funcs if f["id"].endswith("::" + qual) or f["id"].endswith("." + qual)]
            if not hits:
                hits = [f["id"] for f in all_funcs if f["name"] == qual.split(".")[-1]]
            hit = hits[0] if hits else None
        if hit and hit not in targets:
            targets.append(hit)
    return targets[:5]


def ast_structure(index: dict[str, dict], targets: list[str]) -> list[dict]:
    funcs = {f["id"]: f for info in index.values() for f in info["functions"]}
    if not targets:
        return []  # no localized function found in the code: no structure block (logged per episode)
    return [{k: funcs[t][k] for k in ("id", "params", "calls", "called_by", "writes")} for t in targets]


def tool_structure(index: dict[str, dict], span: dict[str, str], targets: list[str],
                   out_dir: Path, timeout: int = 300) -> list[dict]:
    """Condition C: each field from the deterministic tool that is best at it on real code
    (manual check of 25 repository functions): calls, params and writes from the ast
    extractor (calls F1 0.98, writes 0.93), callers from PyCG (F1 0.98 vs 0.35 for name
    matching). Direct calls and callers only, within the same code span as B. If PyCG fails,
    the callers fall back to name matching and the reason is recorded."""
    items = ast_structure(index, targets)
    callees, status = structure.pycg_callees(span, str(Path(sys.executable).with_name("pycg")), timeout)
    if callees is not None:
        for it in items:
            it["called_by"] = sorted(c for c, cs in callees.items() if it["id"] in cs and c != it["id"])
    (out_dir / "struct_C.json").write_text(json.dumps({"targets": targets, "pycg": status, "items": items}, indent=2))
    return items


def llm_structure(args, span: dict[str, str], targets: list[str], out_dir: Path) -> list[dict]:
    files = "\n\n".join(f"### {p}\n```python\n{s}\n```" for p, s in span.items())
    prompt = EXTRACT_PROMPT.format(targets="\n".join(targets) or "(none)", files=files)
    rec = {"prompt": prompt, "targets": targets, "attempts": []}
    extra = {"reasoning_effort": args.reasoning_effort} if args.reasoning_effort else {}
    messages = [{"role": "user", "content": prompt}]
    parsed = []
    for _ in range(2):  # one retry if the answer is not a JSON list (same rule as Part 1)
        try:
            resp = litellm.completion(
                model=f"hosted_vllm/{args.model}", api_base=args.api_base, messages=messages,
                temperature=args.temperature, max_tokens=16384, drop_params=False, **extra)
            msg = resp.choices[0].message
            rec["attempts"].append({"response": msg.content or "",
                                    "reasoning_content": getattr(msg, "reasoning_content", None),
                                    "usage": resp.usage.model_dump() if resp.usage else None})
            parsed = parse_json_obj(msg.content or "", list) or []
        except Exception as e:
            rec["attempts"].append({"error": f"{type(e).__name__}: {e}"})
            parsed = []
        if parsed:
            break
        messages += [{"role": "assistant", "content": rec["attempts"][-1].get("response", "")},
                     {"role": "user", "content": "Your answer could not be parsed. Output ONLY the JSON list, nothing else."}]
    last = rec["attempts"][-1]
    rec |= {"response": last.get("response", ""), "reasoning_content": last.get("reasoning_content"),
            "usage": {"completion_tokens": sum(((a.get("usage") or {}).get("completion_tokens") or 0) for a in rec["attempts"]),
                      "prompt_tokens": sum(((a.get("usage") or {}).get("prompt_tokens") or 0) for a in rec["attempts"])}}
    clean = []
    for o in parsed:
        if isinstance(o, dict) and isinstance(o.get("id"), str):
            clean.append({"id": o["id"], **{k: [str(x) for x in o.get(k, []) if isinstance(x, (str, int))]
                                             for k in ("params", "calls", "called_by", "writes")}})
    rec["parsed"] = clean
    (out_dir / "struct_B.json").write_text(json.dumps(rec, indent=2))
    return clean


def render_structure(items: list[dict], max_chars: int) -> tuple[str, bool]:
    """Same renderer and same truncation rule for B, C and D; empty when there is no structure."""
    if not items:
        return "", False
    lines = ["Structure of the localized code:"]
    for it in items:
        lines.append(f"- {it['id']}({', '.join(it.get('params', []))})")
        for key, label in (("calls", "calls"), ("called_by", "called by"), ("writes", "writes")):
            if it.get(key):
                lines.append(f"    {label}: {', '.join(it[key][:15])}")
    text = "\n".join(lines)
    if len(text) > max_chars:
        return text[:max_chars].rsplit("\n", 1)[0] + "\n    [truncated]", True
    return text, False


def render_dependences(deps: list[dict], max_chars: int) -> tuple[str, bool]:
    """C2 block: for each localized function, which variables can influence each variable it writes."""
    lines = ["Data and control flow inside each localized function "
             "(variable <- variables and parameters that can influence its value):"]
    for dd in deps:
        if dd.get("flows"):
            lines.append(f"- {dd['id']}")
            lines += [f"    {v} <- {', '.join(src[:15])}" for v, src in list(dd["flows"].items())[:20]]
    if len(lines) == 1:
        return "", False
    text = "\n".join(lines)
    if len(text) > max_chars:
        return text[:max_chars].rsplit("\n", 1)[0] + "\n    [truncated]", True
    return text, False


def c2_context(args, cfg: dict, inst: dict, d: Path) -> tuple[str, bool]:
    """Condition C2 (exploratory) = the C block plus intra-function dependences from dep_tool.
    Works from the saved localization, so C2 can be added to a finished run and stays paired with
    L, B and C: the span is read again from a fresh environment (same base commit, same rule),
    the C items are the saved ones, and struct_C2.json records whether the span was identical."""
    loc = json.loads((d / "loc.json").read_text())
    names = {f.split("::")[-1].split(".")[-1].strip() for f in loc["functions"]}
    span = {}
    if loc["files"]:
        env = get_sb_environment(cfg, inst)
        try:
            span = read_span(env, loc["files"], args.span_chars, args.span_mode, names)
        finally:
            env.cleanup()
    index = ast_index(span) if span else {}
    targets = match_targets(index, loc["functions"]) if index else []
    saved = json.loads((d / "span.json").read_text())
    same_span = saved.get("files") == list(span) and saved.get("targets") == targets
    c_file = d / "struct_C.json"
    c_items = (json.loads(c_file.read_text())["items"] if c_file.exists()
               else tool_structure(index, span, targets, d) if span else [])
    c_items = [it for it in c_items if it.get("id") in targets]  # only the functions of this span
    funcs = {f["id"]: (rel, f) for rel, info in index.items() for f in info["functions"]}
    deps = [{"id": t, "flows": dep_tool.dependence_summary(span[funcs[t][0]], funcs[t][1]["lines"][0],
                                                          funcs[t][1]["name"]) or {}}
            for t in targets if t in funcs]
    (d / "struct_C2.json").write_text(json.dumps({"targets": targets, "same_span_as_C": same_span,
                                                  "deps": deps}, indent=2))
    c_text, c_trunc = render_structure(c_items, args.struct_chars)
    d_text, d_trunc = render_dependences(deps, args.struct_chars)
    block = "\n".join(t for t in (c_text, d_text) if t)
    return loc_context(loc) + ("\n" + block if block else "") + "\n</localization>", c_trunc or d_trunc


def loc_context(loc: dict) -> str:
    return (CONTEXT_HEADER
            + "Likely files: " + (", ".join(loc.get("files", [])) or "(none)") + "\n"
            + "Likely functions: " + (", ".join(loc.get("functions", [])) or "(none)") + "\n")


# ---------------------------------------------------------------- units of work

def arm_paths(out: Path, arm: str, r: int, iid: str) -> tuple[Path, Path]:
    d = out / arm / f"r{r}"
    return d / iid / f"{iid}.traj.json", d / "preds.json"


def fix_unit(args, cfg, inst, arm: str, r: int, step_limit: int, context: str, extra_meta: dict):
    iid = inst["instance_id"]
    traj, preds = arm_paths(args.out, arm, r, iid)
    if done(traj) or BREAKER.tripped:
        return
    meta = {"arm": arm, "repeat": r, "step_limit": step_limit, **extra_meta}
    t0 = time.time()
    info, env, _ = run_agent(cfg, inst, None, step_limit, traj, meta, context)
    if env is not None:
        env.cleanup()
    update_preds_file(preds, iid, cfg["model"]["model_name"], info["submission"])
    log(f"{arm} r{r} {iid}: {info['exit_status']} steps={info['steps']} {time.time() - t0:.0f}s")
    BREAKER.record(info["exit_status"], f"{arm} r{r} {iid}")


def oracle_unit(args, cfg, inst, r: int, pool: cf.ThreadPoolExecutor, futures: list):
    """O and OC: the localization is the gold one; OC adds the structure of C on the same span."""
    iid = inst["instance_id"]
    if BREAKER.tripped:
        return
    d = args.out / "oracle" / f"r{r}" / iid
    d.mkdir(parents=True, exist_ok=True)
    state_file = d / "contexts.json"
    st = json.loads(state_file.read_text()) if state_file.exists() else None
    if st is None:
        loc = ORACLE[iid]
        st = {"loc": loc, "contexts": {"O": loc_context(loc) + "</localization>"}}
        if "OC" in args.arms:
            try:
                env = get_sb_environment(cfg, inst)
            except Exception as e:  # infrastructure: no OC context now, a rerun retries
                BREAKER.record(type(e).__name__, f"oracle r{r} {iid}")
                log(f"oracle r{r} {iid}: {type(e).__name__}: {e} (rerun will retry)")
                return
            names = {f.split("::")[-1].split(".")[-1].strip() for f in loc["functions"]}
            span = read_span(env, loc["files"], args.span_chars, args.span_mode, names)
            env.cleanup()
            index = ast_index(span) if span else {}
            targets = match_targets(index, loc["functions"]) if index else []
            items = tool_structure(index, span, targets, d) if span else []
            text, trunc = render_structure(items, args.struct_chars)
            st["contexts"]["OC"] = loc_context(loc) + ("\n" + text if text else "") + "\n</localization>"
            st.update({"truncated_OC": trunc, "structure_given": bool(targets), "span_files": list(span),
                       "targets": targets})
        state_file.write_text(json.dumps(st, indent=2))
        log(f"oracle r{r} {iid}: files={len(st['loc']['files'])} targets={len(st.get('targets', []))}")
    if "OB" in args.arms and "OB" not in st["contexts"]:
        loc = st["loc"]
        try:
            env = get_sb_environment(cfg, inst)
        except Exception as e:  # infrastructure: no OB context now, a rerun retries
            BREAKER.record(type(e).__name__, f"oracle OB r{r} {iid}")
            log(f"oracle OB r{r} {iid}: {type(e).__name__}: {e} (rerun will retry)")
            return
        names = {f.split("::")[-1].split(".")[-1].strip() for f in loc["functions"]}
        span = read_span(env, loc["files"], args.span_chars, args.span_mode, names)
        env.cleanup()
        index = ast_index(span) if span else {}
        targets = match_targets(index, loc["functions"]) if index else []
        items = llm_structure(args, span, targets, d) if span else []
        text, trunc = render_structure(items, args.struct_chars)
        st["contexts"]["OB"] = loc_context(loc) + ("\n" + text if text else "") + "\n</localization>"
        st.update({"truncated_OB": trunc, "structure_given_OB": bool(items)})
        state_file.write_text(json.dumps(st, indent=2))
        log(f"oracle OB r{r} {iid}: targets={len(targets)} items={len(items)}")
    for arm in ("O", "OC", "OB"):
        if arm in args.arms and arm in st["contexts"]:
            futures.append(pool.submit(fix_unit, args, cfg, inst, arm, r, args.step_limit, st["contexts"][arm],
                                       {"oracle": True}))


def loc_unit(args, cfg, inst, r: int, pool: cf.ThreadPoolExecutor, futures: list):
    iid = inst["instance_id"]
    if BREAKER.tripped:
        return
    d = args.out / "loc" / f"r{r}" / iid
    d.mkdir(parents=True, exist_ok=True)
    state_file = d / "contexts.json"
    st = json.loads(state_file.read_text()) if state_file.exists() else None
    if st is not None and st.get("loc_exit") not in FINAL:
        st = None  # saved by an earlier version after an infrastructure failure: redo
    if st is None:
        t0 = time.time()
        info, env, _ = run_agent(cfg, inst, LOC_TEMPLATE, args.loc_steps, d / "loc.traj.json",
                                 {"arm": "loc", "repeat": r})
        BREAKER.record(info["exit_status"], f"loc r{r} {iid}")
        if info["exit_status"] not in FINAL:
            if env is not None:
                env.cleanup()
            log(f"loc r{r} {iid}: {info['exit_status']} (not saved, rerun will retry)")
            return
        loc = parse_json_obj(info["submission"] or "", dict) or {}
        loc = {"files": [norm_path(f) for f in loc.get("files", []) if isinstance(f, str)][:3],
               "functions": [f for f in loc.get("functions", []) if isinstance(f, str)][:5]}
        names = {f.split("::")[-1].split(".")[-1].strip() for f in loc["functions"]}
        span = read_span(env, loc["files"], args.span_chars, args.span_mode, names) if env is not None else {}
        if env is not None:
            env.cleanup()
        index = ast_index(span) if span else {}
        targets = match_targets(index, loc["functions"]) if index else []
        (d / "loc.json").write_text(json.dumps({**loc, "exit_status": info["exit_status"],
                                                 "steps": info["steps"]}, indent=2))
        (d / "span.json").write_text(json.dumps({"files": list(span), "chars": sum(map(len, span.values())),
                                                  "targets": targets}, indent=2))
        st = {"loc_steps": info["steps"], "loc_exit": info["exit_status"], "contexts": {},
              "structure_given": bool(targets)}
        base = loc_context(loc)
        st["contexts"]["L"] = base + "</localization>"
        if "C" in args.arms:
            c_items = tool_structure(index, span, targets, d) if span else []
            c_text, c_trunc = render_structure(c_items, args.struct_chars)
            st["contexts"]["C"] = base + ("\n" + c_text if c_text else "") + "\n</localization>"
            st["truncated_C"] = c_trunc
        if "B" in args.arms:
            b_items = llm_structure(args, span, targets, d) if span else []
            b_text, b_trunc = render_structure(b_items, args.struct_chars)
            st["contexts"]["B"] = base + ("\n" + b_text if b_text else "") + "\n</localization>"
            st["truncated_B"] = b_trunc
        state_file.write_text(json.dumps(st, indent=2))
        log(f"loc r{r} {iid}: {info['exit_status']} steps={info['steps']} files={len(span)} "
            f"targets={len(targets)} {time.time() - t0:.0f}s")
    if "C2" in args.arms and "C2" not in st["contexts"]:
        try:
            st["contexts"]["C2"], st["truncated_C2"] = c2_context(args, cfg, inst, d)
        except Exception as e:  # infrastructure (environment) failure: no C2 episode now, a rerun retries
            BREAKER.record(type(e).__name__, f"C2 context r{r} {iid}")
            log(f"C2 context r{r} {iid}: {type(e).__name__}: {e} (rerun will retry)")
        else:
            state_file.write_text(json.dumps(st, indent=2))
    fix_steps = args.step_limit  # same fix budget as A; localization is extra, reported as cost
    for arm in ("L", "B", "C", "C2"):
        if arm in args.arms and arm in st["contexts"]:
            futures.append(pool.submit(fix_unit, args, cfg, inst, arm, r, fix_steps, st["contexts"][arm],
                                       {"loc_steps": st["loc_steps"], "loc_exit": st["loc_exit"]}))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--ids", type=Path, required=True)
    ap.add_argument("--arms", default="A,L,B,C")
    ap.add_argument("--repeats", type=int, default=1)
    ap.add_argument("--first-repeat", type=int, default=1)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--dataset", type=Path, required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--api-base", required=True)
    ap.add_argument("--temperature", type=float, default=1.0)
    ap.add_argument("--reasoning-effort", default="medium")
    ap.add_argument("--model-timeout", type=int, default=0,
                    help="seconds per model call (0 = litellm default 600 s; kept for the Qwen runs)")
    ap.add_argument("--step-limit", type=int, default=75)
    ap.add_argument("--loc-steps", type=int, default=25)
    ap.add_argument("--span-chars", type=int, default=60000)
    ap.add_argument("--struct-chars", type=int, default=8000)
    ap.add_argument("--span-mode", choices=["file", "functions"], default="file",
                    help="functions: reduce a localized file that does not fit instead of skipping it")
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--env-mode", choices=["sandbox", "overlay"], default="sandbox")
    ap.add_argument("--oracle", type=Path, help="gold locations per task (files, functions) for arms O/OC")
    ap.add_argument("--order", choices=["given", "longest-first"], default="given",
                    help="longest-first: hardest difficulty first (load balancing of the tail)")
    ap.add_argument("--run-info", type=Path, help="YAML file of the job; the config hash is appended")
    args = ap.parse_args()
    args.arms = [a.strip() for a in args.arms.split(",")]
    global ENV_MODE, ORACLE
    if any(a in args.arms for a in ("O", "OC", "OB")):
        if not args.oracle:
            raise SystemExit("arms O/OC/OB need --oracle <gold locations json>")
        ORACLE = json.loads(args.oracle.read_text())
    ENV_MODE = args.env_mode

    ids = [l.strip() for l in args.ids.read_text().splitlines() if l.strip()]
    df = pd.read_parquet(args.dataset).set_index("instance_id")
    instances = [dict(df.loc[i], instance_id=i) for i in ids]
    if args.order == "longest-first":
        rank = {"1-4 hours": 0, "15 min - 1 hour": 1, "<15 min fix": 2}
        instances.sort(key=lambda x: rank.get(x.get("difficulty"), 3))
    cfg = build_config(args)
    fingerprint = config_fingerprint(args, cfg)
    # resuming is only safe with the same agent setup: never mix episodes of different configurations
    for old in sorted(args.out.glob("arms_config*.json")):
        old_fp = json.loads(old.read_text()).get("agent_config_sha256")
        if old_fp != fingerprint:
            raise SystemExit(f"{args.out} holds a run with another agent configuration ({old.name}: "
                             f"{old_fp}); use a new --out")
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / f"arms_config-r{args.first_repeat}.json").write_text(json.dumps(
        {k: (str(v) if isinstance(v, Path) else v) for k, v in vars(args).items()}
        | {"agent_config": cfg, "agent_config_sha256": fingerprint}, indent=2))
    if args.run_info:
        with args.run_info.open("a") as f:
            f.write(f"agent_config_sha256: {fingerprint}\n")
    log(f"agent_config_sha256 {fingerprint}")

    repeats = range(args.first_repeat, args.first_repeat + args.repeats)
    futures: list[cf.Future] = []
    with cf.ThreadPoolExecutor(args.workers) as pool:
        for r in repeats:
            for inst in instances:
                if any(a in args.arms for a in ("L", "B", "C", "C2")):
                    futures.append(pool.submit(loc_unit, args, cfg, inst, r, pool, futures))
                if any(a in args.arms for a in ("O", "OC", "OB")):
                    futures.append(pool.submit(oracle_unit, args, cfg, inst, r, pool, futures))
                if "A" in args.arms:
                    futures.append(pool.submit(fix_unit, args, cfg, inst, "A", r, args.step_limit, "",
                                               {}))
        i = 0
        while i < len(futures):  # futures grows while loc units schedule fix units
            try:
                futures[i].result()
            except Exception:
                log("unit failed:\n" + traceback.format_exc())
            i += 1
    if BREAKER.tripped:
        log("run stopped by the circuit breaker: fix the infrastructure, then resubmit (finished units are kept)")
        sys.exit(4)
    log("all units finished")


if __name__ == "__main__":
    main()
