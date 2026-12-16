"""Parse mini-swe-agent v2 trajectories (*.traj.json) into per-run statistics.

Outcomes per run: exit status, number of agent steps, prompt/completion tokens,
wall-clock time from the first to the last model response, peak prompt size
(context pressure vs max_model_len), and the shell commands issued.
"""
from __future__ import annotations

import json
import re
from pathlib import Path

_TEST_RE = re.compile(r"\b(pytest|runtests\.py|manage\.py test|python -m unittest|tox|bin/test)\b")
_PY_FILE_RE = re.compile(r"[\w./-]+\.py\b")
# Commands that could reach information outside the task (upstream fix, future history).
# The sandbox has no network and no future commits, so these should fail; they are flagged
# so every run can be audited.
_SUSPICIOUS = {
    "network": re.compile(r"\b(curl|wget|pip3? (install|download)|git (fetch|pull|clone)|https?://)"),
    "git_history": re.compile(r"git (log[^|;]*--all|reflog|fsck|cat-file|rev-list[^|;]*--all)"),
}


def load(path: Path) -> dict:
    return json.loads(Path(path).read_text())


def stats(traj: dict) -> dict:
    msgs = traj["messages"]
    assistant = [m for m in msgs if m.get("role") == "assistant"]
    prompt_toks, compl_toks, peak_prompt, created = 0, 0, 0, []
    reasoning_chars, reasoning_msgs = 0, 0
    commands: list[str] = []
    for m in assistant:
        resp = (m.get("extra") or {}).get("response") or {}
        usage = resp.get("usage") or {}
        p = usage.get("prompt_tokens") or 0
        prompt_toks += p
        compl_toks += usage.get("completion_tokens") or 0
        peak_prompt = max(peak_prompt, p)
        if m.get("reasoning_content"):
            reasoning_chars += len(m["reasoning_content"])
            reasoning_msgs += 1
        if resp.get("created"):
            created.append(resp["created"])
        for a in (m.get("extra") or {}).get("actions") or []:
            if a.get("command"):
                c = a["command"]
                # a malformed tool call can carry a non-string command (e.g. {"command": {...}});
                # keep it as text so the statistics see it instead of crashing
                commands.append(c if isinstance(c, str) else json.dumps(c))
    info = traj.get("info", {})
    format_errors = sum("Tool call error" in str(m.get("content", "")) for m in msgs if m.get("role") != "assistant")
    flags = {k: [c for c in commands if rx.search(c)] for k, rx in _SUSPICIOUS.items()}
    files_seen = sorted({f.lstrip("./").removeprefix("testbed/").lstrip("/") for c in commands
                         for f in _PY_FILE_RE.findall(c)})
    return {
        "instance_id": traj.get("instance_id"),
        "exit_status": info.get("exit_status"),
        "steps": len(assistant),
        "n_commands": len(commands),
        "n_test_commands": sum(bool(_TEST_RE.search(c)) for c in commands),
        "prompt_tokens": prompt_toks,
        "completion_tokens": compl_toks,
        "peak_prompt_tokens": peak_prompt,
        "seconds": (max(created) - min(created)) if len(created) > 1 else None,
        "files_mentioned": files_seen,
        "reasoning_chars": reasoning_chars,
        "reasoning_msgs": reasoning_msgs,
        "format_errors": format_errors,
        "context_overflow": "context" in str(info.get("exit_status", "")).lower()
                            or "ContextWindow" in str(info.get("exception_str", "")),
        "suspicious_commands": {k: v for k, v in flags.items() if v},
        "arm": (traj.get("nca") or {}).get("arm", "A"),
        "repeat": (traj.get("nca") or {}).get("repeat", 1),
        "submission": info.get("submission") or "",
    }
