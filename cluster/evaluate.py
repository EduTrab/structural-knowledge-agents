"""Evaluate SWE-bench predictions with Apptainer instead of Docker.

Follows swebench.harness.run_evaluation.run_instance: same instance images, same
patch-apply fallbacks, same eval_script and the same grading code. Only the
container runtime differs.

Container per instance (--env-mode):
  overlay  the task's local SIF image (read-only) plus one sparse overlay file for writes
           (as in arms.py). Instances without a local SIF fall back to a sandbox.
  sandbox  the image unpacked into a writable sandbox directory (slow on the parallel FS).

Usage:
  python evaluate.py --preds preds.json --dataset verified.parquet --out eval_dir [--workers 4]
  python evaluate.py --gold  --ids ids.txt --dataset verified.parquet --out eval_dir
  python evaluate.py --empty --ids ids.txt --dataset verified.parquet --out eval_dir
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pandas as pd
from swebench.harness.grading import get_eval_report
from swebench.harness.run_evaluation import GIT_APPLY_CMDS
from swebench.harness.utils import make_test_spec

from overlay import create_overlay

APPTAINER = os.environ.get("MSWEA_SINGULARITY_EXECUTABLE", "apptainer")
WORKDIR = "/testbed"
PATCH_FILE = "/swebench_patch.diff"
SIF_DIR = Path(__file__).resolve().parent.parent / "sif"


def local_sif(image: str) -> Path:
    return SIF_DIR / (image.split("/")[-1].replace(":", "_") + ".sif")


class Container:
    """Writable container of one instance: SIF + overlay file, or a sandbox directory."""

    def __init__(self, image: str, mode: str):
        sif = local_sif(image)
        if mode == "overlay" and sif.exists():
            self.mode, self.image, self.path = "overlay", str(sif), create_overlay(APPTAINER, prefix="eval")
        else:
            self.mode, self.image, self.path = "sandbox", None, build_sandbox(image)

    def target(self) -> list[str]:
        if self.mode == "overlay":
            return ["--overlay", str(self.path), self.image]
        return ["--writable", str(self.path)]

    def write(self, dest: str, text: str) -> None:
        """Write a file at an absolute path inside the container."""
        if self.mode == "overlay":
            code, out, _ = sh(self, f"cat > {dest}", input=text)
            if code != 0:
                raise RuntimeError(f"cannot write {dest} in the container: {out[-500:]}")
        else:
            (self.path / dest.lstrip("/")).parent.mkdir(parents=True, exist_ok=True)
            (self.path / dest.lstrip("/")).write_text(text)

    def cleanup(self) -> None:
        if self.mode == "overlay":
            self.path.unlink(missing_ok=True)
        else:
            shutil.rmtree(self.path, ignore_errors=True)


def sh(box: Container, command: str, timeout: int = 600, input: str | None = None) -> tuple[int, str, bool]:
    cmd = [APPTAINER, "--quiet", "exec", "--contain", "--cleanenv", "--fakeroot",
           "--pwd", WORKDIR, *box.target(), "bash", "-c", command]
    try:
        r = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=timeout, encoding="utf-8", errors="replace", input=input)
        return r.returncode, r.stdout, False
    except subprocess.TimeoutExpired as e:
        out = e.output if isinstance(e.output, str) else (e.output or b"").decode("utf-8", "replace")
        return -1, out, True


def build_sandbox(image: str, retries: int = 3) -> Path:
    """Sandbox from the local SIF image built by prefetch.slurm (never from Docker Hub)."""
    sif = local_sif(image)
    if not sif.exists():
        # no Docker Hub at evaluation time (rate limits made evaluations fail silently before)
        raise RuntimeError(f"missing local image {sif.name}: run prefetch.slurm first")
    src = str(sif)
    for attempt in range(retries):
        d = Path(tempfile.gettempdir()) / f"eval-{uuid.uuid4().hex[:8]}"
        r = subprocess.run([APPTAINER, "build", "--sandbox", str(d), src],
                           capture_output=True, text=True)
        if r.returncode == 0:
            return d
        shutil.rmtree(d, ignore_errors=True)
        if attempt == retries - 1:
            raise RuntimeError(f"sandbox build failed for {image}: {r.stderr[-2000:]}")
        time.sleep(30 * (attempt + 1))
    raise AssertionError


def evaluate_one(instance: dict, pred: dict, out_dir: Path, timeout: int, env_mode: str) -> dict:
    iid = instance["instance_id"]
    log_dir = out_dir / iid
    log_dir.mkdir(parents=True, exist_ok=True)
    log = []
    result = {"instance_id": iid, "resolved": False, "patch_applied": False, "error": None}
    test_spec = make_test_spec(instance)
    t0 = time.time()
    sandbox = None
    try:
        sandbox = Container(instance["image"], env_mode)
        result["env_mode"] = sandbox.mode
        patch = pred.get("model_patch") or ""
        (log_dir / "patch.diff").write_text(patch)
        sandbox.write(PATCH_FILE, patch)

        applied = False
        if patch.strip():
            for attempt, apply_cmd in enumerate(GIT_APPLY_CMDS):
                if attempt:
                    sh(sandbox, "git checkout -- . ; git clean -fd")
                code, out, _ = sh(sandbox, f"{apply_cmd} {PATCH_FILE}")
                log.append(f"$ {apply_cmd}\n{out}")
                if code == 0:
                    applied = True
                    break
            if not applied:
                code, _, _ = sh(sandbox, f"git apply --check --reverse {PATCH_FILE}")
                applied = code == 0
        result["patch_applied"] = applied
        if patch.strip() and not applied:
            result["error"] = "patch_apply_failed"
            return result

        _, diff_before, _ = sh(sandbox, "git -c core.fileMode=false diff")
        sandbox.write("/eval.sh", test_spec.eval_script)
        (log_dir / "eval.sh").write_text(test_spec.eval_script)
        code, test_output, timed_out = sh(sandbox, "/bin/bash /eval.sh", timeout=timeout)
        test_log = log_dir / "test_output.txt"
        test_log.write_text(test_output + (f"\n\nTimeout error: {timeout} seconds exceeded." if timed_out else ""))
        if timed_out:
            result["error"] = "timeout"
            return result
        _, diff_after, _ = sh(sandbox, "git -c core.fileMode=false diff")
        result["diff_changed_by_eval"] = diff_after.strip() != diff_before.strip()

        report = get_eval_report(test_spec=test_spec,
                                 prediction={"instance_id": iid, "model_patch": patch or None},
                                 test_log_path=str(test_log), include_tests_status=True)[iid]
        result.update(resolved=bool(report["resolved"]), report=report)
        return result
    except Exception as e:  # recorded, never silently dropped
        result["error"] = f"{type(e).__name__}: {e}"
        return result
    finally:
        result["seconds"] = round(time.time() - t0, 1)
        (log_dir / "apply.log").write_text("\n".join(log))
        (log_dir / "result.json").write_text(json.dumps(result, indent=2))
        if sandbox is not None:
            sandbox.cleanup()


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dataset", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--preds", type=Path)
    src.add_argument("--gold", action="store_true")
    src.add_argument("--empty", action="store_true")
    ap.add_argument("--ids", type=Path)
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--timeout", type=int, default=1800)
    ap.add_argument("--env-mode", choices=["overlay", "sandbox"], default="sandbox")  # overlay: after validation
    args = ap.parse_args()

    df = pd.read_parquet(args.dataset)
    instances = {r["instance_id"]: r for r in df.to_dict("records")}
    if args.preds:
        raw = json.loads(args.preds.read_text())
        preds = {iid: {"model_patch": v.get("model_patch")} for iid, v in raw.items()}
    else:
        ids = [l.strip() for l in args.ids.read_text().splitlines() if l.strip()]
        preds = {iid: {"model_patch": instances[iid]["patch"] if args.gold else ""} for iid in ids}

    args.out.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(args.workers) as pool:
        results = list(pool.map(lambda i: evaluate_one(instances[i], preds[i], args.out, args.timeout,
                                                       args.env_mode), preds))

    summary = {
        "n": len(results),
        "env_mode": {m: sum(r.get("env_mode") == m for r in results) for m in ("overlay", "sandbox")},
        "resolved": sum(r["resolved"] for r in results),
        "errors": {r["instance_id"]: r["error"] for r in results if r["error"]},
        "per_instance": {r["instance_id"]: {"resolved": r["resolved"], "seconds": r["seconds"]} for r in results},
    }
    (args.out / "summary.json").write_text(json.dumps(summary, indent=2))
    print(json.dumps(summary, indent=2))
    if summary["errors"]:
        # an instance that could not be evaluated is missing data, never "unresolved":
        # fail loudly so the job is marked FAILED and the evaluation is re-run
        print(f"EVALUATION INCOMPLETE: {len(summary['errors'])} instance(s) not evaluated", file=sys.stderr)
        sys.exit(3)


if __name__ == "__main__":
    main()
