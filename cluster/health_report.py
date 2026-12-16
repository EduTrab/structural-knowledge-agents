"""End-of-job health report of an arms.py run directory.

Writes OUT/health-<job>.json with, for the given ids, arms and repeats:
  - exit status counts per arm (loc = shared localization phase of L/B/C);
  - infrastructure failures: trajectories whose status is not an agent outcome
    (Submitted / LimitsExceeded / ContextWindowExceededError), unfinished ones included;
  - missing trajectories (L/B/C are expected to be missing when the localization failed);
  - suspicious commands (network access, git history), same patterns as the local audit;
  - what is left in the job's temporary directory, and other job directories next to it;
  - tasks without a local SIF image.
Only the standard library is used.
"""
from __future__ import annotations

import argparse
import json
import os
import re
from collections import Counter
from pathlib import Path

FINAL = {"Submitted", "LimitsExceeded", "ContextWindowExceededError"}
# keep in sync with the trajectory audit used in the analysis
SUSPICIOUS = {
    "network": re.compile(r"\b(curl|wget|pip3? (install|download)|git (fetch|pull|clone)|https?://)"),
    "git_history": re.compile(r"git (log[^|;]*--all|reflog|fsck|cat-file|rev-list[^|;]*--all)"),
}


def sif_name(iid: str) -> str:
    return f"sweb.eval.x86_64.{iid.replace('__', '_1776_').lower()}_latest.sif"


def traj_path(out: Path, arm: str, r: int, iid: str) -> Path:
    if arm == "loc":
        return out / "loc" / f"r{r}" / iid / "loc.traj.json"
    return out / arm / f"r{r}" / iid / f"{iid}.traj.json"


def commands(traj: dict) -> list[str]:
    cmds = []
    for m in traj.get("messages", []):
        if m.get("role") == "assistant":
            for a in (m.get("extra") or {}).get("actions") or []:
                if a.get("command"):
                    cmds.append(a["command"])
    return cmds


def disk_usage(path: Path) -> dict:
    """Allocated bytes (sparse files count by their real size) and number of entries."""
    if not path.exists():
        return {"exists": False}
    used, n = 0, 0
    for root, dirs, files in os.walk(path):
        for name in dirs + files:
            try:
                used += os.lstat(os.path.join(root, name)).st_blocks * 512
            except OSError:
                pass
            n += 1
    return {"exists": True, "bytes": used, "entries": n}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True, help="arms.py output directory")
    ap.add_argument("--ids", type=Path, required=True)
    ap.add_argument("--arms", default="A,L,B,C")
    ap.add_argument("--first-repeat", type=int, default=1)
    ap.add_argument("--repeats", type=int, default=1)
    ap.add_argument("--sif-dir", type=Path, required=True)
    ap.add_argument("--tmp", type=Path, help="job temporary directory")
    ap.add_argument("--job", default=os.environ.get("SLURM_JOB_ID", ""))
    args = ap.parse_args()

    ids = [l.strip() for l in args.ids.read_text().splitlines() if l.strip()]
    arms = [a.strip() for a in args.arms.split(",") if a.strip()]
    if any(a in arms for a in ("L", "B", "C")):
        arms = ["loc"] + arms
    repeats = list(range(args.first_repeat, args.first_repeat + args.repeats))

    status_counts = {arm: Counter() for arm in arms}
    infra, missing, suspicious = [], [], []
    format_errors = 0  # tool-call errors: a wrong parser for a new model shows up here first
    for arm in arms:
        for r in repeats:
            for iid in ids:
                p = traj_path(args.out, arm, r, iid)
                where = {"arm": arm, "repeat": r, "instance_id": iid}
                if not p.exists():
                    missing.append(where)
                    status_counts[arm]["(missing)"] += 1
                    continue
                try:
                    traj = json.loads(p.read_text())
                except (OSError, json.JSONDecodeError) as e:
                    infra.append(where | {"status": f"unreadable: {type(e).__name__}"})
                    status_counts[arm]["(unreadable)"] += 1
                    continue
                info = traj.get("info") or {}
                status = info.get("exit_status")
                status_counts[arm][str(status)] += 1
                if status not in FINAL:
                    infra.append(where | {"status": status,
                                          "exception": str(info.get("exception_str", ""))[:300]})
                format_errors += sum("Tool call error" in str(m.get("content", ""))
                                     for m in traj.get("messages", []) if m.get("role") != "assistant")
                for c in commands(traj):
                    for kind, rx in SUSPICIOUS.items():
                        if rx.search(c):
                            suspicious.append(where | {"kind": kind, "command": c[:300]})

    tmp = {}
    if args.tmp:
        tmp = {"job_dir": str(args.tmp), **disk_usage(args.tmp)}
        parent = args.tmp.parent
        if parent.exists():
            tmp["other_job_dirs"] = sorted(d.name for d in parent.iterdir() if d.is_dir() and d != args.tmp)

    missing_sif = [iid for iid in ids if not (args.sif_dir / sif_name(iid)).is_file()]
    report = {
        "job": args.job,
        "out": str(args.out),
        "arms": arms,
        "repeats": repeats,
        "n_instances": len(ids),
        "exit_status": {arm: dict(c) for arm, c in status_counts.items()},
        "infrastructure_failures": len(infra),
        "missing_trajectories": len(missing),
        "suspicious_commands": len(suspicious),
        "format_errors": format_errors,
        "missing_sif": len(missing_sif),
        "ok": not (infra or missing or missing_sif),
        "details": {"infrastructure_failures": infra, "missing_trajectories": missing,
                    "suspicious_commands": suspicious, "missing_sif": missing_sif},
        "tmp": tmp,
    }
    name = f"health-{args.job}.json" if args.job else "health.json"
    (args.out / name).write_text(json.dumps(report, indent=2))
    print(json.dumps({k: report[k] for k in ("exit_status", "infrastructure_failures", "missing_trajectories",
                                             "suspicious_commands", "missing_sif", "ok")}, indent=2))


if __name__ == "__main__":
    main()
