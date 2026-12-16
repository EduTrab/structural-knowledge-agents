"""Run the model grid unattended: keep the allowed GPUs busy with the next sensible job.

Local process (python3 cluster/orchestrate.py); every action goes through cluster/pipeline.sh,
so every submission passes the gate. One cycle every CYCLE seconds:
  1. read the cluster state (one ssh call) and the local ledger (data/results/ledger.tsv);
  2. GPU slots: at most 3 of our GPU jobs running or ready to run; 4 between 00:00 and 08:00
     local time when no other course user runs a GPU job;
  3. per model, in grid order: download ahead (CPU), canary (repeat 1 alone), live check,
     release repeat 2 and Part 1 one GPU at a time, rerun Part 1 if it hit the time limit,
     and when every evaluation and Part 1 exist: pull, score, analyse, then delete the weights;
  4. a canary that fails its check twice in a row is cancelled and the model is skipped;
     anything unexpected is reported and left alone.
Lines starting with EVENT are meant for a human (or a watcher) to act on.
Stop: touch data/results/orchestrator/STOP (running jobs continue).
"""
from __future__ import annotations

import datetime as dt
import json
import os
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STATE = ROOT / "data" / "results" / "orchestrator"
LEDGER = ROOT / "data" / "results" / "ledger.tsv"
ORDER = ["qwen35_9b", "ministral8b", "gemma4_12b", "devstral24b", "gemma4_31b", "gptoss120b"]
# oracle runs (arms O/OC, SET=oracle): after a model's grid run is finalized; Qwen3.8 first (done earlier)
ORACLE_ORDER = ["qwen38", "gemma4_12b", "qwen35_9b", "ministral8b", "devstral24b", "gemma4_31b", "gptoss120b"]
ORACLE_ARMS = ["O", "OC"]
ORACLE_ENV = {"SET": "oracle", "ARMS": ",".join(ORACLE_ARMS)}
# arm OB (oracle + LLM-extracted structure, SET=oracle): models where B helped or the oracle had headroom;
# needs the model's O/OC run (or an OB repeat already submitted by hand)
OB_ORDER = ["qwen35_9b", "gemma4_12b", "gptoss120b", "gemma4_31b"]
OB_ENV = {"SET": "oracle", "ARMS": "OB", "ALLOW_CODE_CHANGE": "1"}
REPEATS, ARMS = 2, ["A", "L", "B", "C"]
PART1_ITEMS = {"core_lite_python.jsonl": 519, "pycg_micro.jsonl": 636}
DRY = "--dry" in sys.argv  # report decisions, change nothing (the read-only canary check still runs)
HEARTBEAT, CRITICAL = 1800, 300  # seconds between status reports; faster while a canary or new job is open
CYCLE, DAY_CAP, NIGHT_CAP, DOWNLOAD_AHEAD, MAX_PART1_JOBS = 90, 3, 4, 2, 3
MAX_OPEN_CANARIES = 2  # undecided canaries at once (one GPU each)
HOST = os.environ.get("REMOTE_HOST", "bre")  # same defaults as cluster/remote.sh
USER = os.environ.get("CLUSTER_USER") or subprocess.run(
    ["ssh", "-o", "BatchMode=yes", HOST, "echo $USER"], capture_output=True, text=True).stdout.strip()
BASE, KEEP = f"/scratch/nca-course/{USER}/nca", f"/project/nca-course/{USER}/nca"

REMOTE = r'''
import json, glob, os, subprocess, sys
models = json.loads(sys.argv[1]); BASE, KEEP = sys.argv[2], sys.argv[3]
q = subprocess.run(["squeue", "-u", os.environ["USER"], "-h", "-o", "%i|%j|%T|%r|%P"], capture_output=True, text=True).stdout
jobs = [dict(zip(["id", "name", "state", "reason", "part"], l.split("|"))) for l in q.splitlines() if l.strip()]
c = subprocess.run(["squeue", "-A", "nca-course", "-h", "-t", "R", "-p", "gpu", "-o", "%u"], capture_output=True, text=True).stdout
others = sum(1 for u in c.split() if u != os.environ["USER"])
out = {"jobs": jobs, "others_running": others, "models": {}}
for m, hf in models.items():
    d = "models--" + hf.replace("/", "--")
    st = {"weights": any(os.path.isfile(f"{r}/{d}/refs/main") for r in ("/models/hub", BASE + "/models")),
          "own_weights": os.path.isdir(f"{BASE}/models/{d}"),
          "run": os.path.isdir(f"{BASE}/runs/main_{m}"), "evals": {}, "part1": {},
          "oracle_run": os.path.isdir(f"{BASE}/runs/oracle_{m}"), "oracle_evals": {}}
    for f in glob.glob(f"{KEEP}/eval/oracle_{m}_O_r[0-9]/summary.json") + glob.glob(f"{KEEP}/eval/oracle_{m}_OC_r[0-9]/summary.json") + glob.glob(f"{KEEP}/eval/oracle_{m}_OB_r[0-9]/summary.json"):
        try:
            s = json.load(open(f))
            st["oracle_evals"][f.split("/")[-2]] = {"resolved": s.get("resolved"), "n": s.get("n"),
                "errors": sum(v != "patch_apply_failed" for v in (s.get("errors") or {}).values())}
        except Exception:
            pass
    for f in glob.glob(f"{KEEP}/eval/main_{m}_?_r[0-9]/summary.json"):  # active runs only, not set-aside ones
        try:
            s = json.load(open(f))
            st["evals"][f.split("/")[-2]] = {"resolved": s.get("resolved"), "errors": sum(v != "patch_apply_failed" for v in (s.get("errors") or {}).values()),
                                            "n": s.get("n"),
                                            "apply_failed": sum(v == "patch_apply_failed" for v in (s.get("errors") or {}).values())}
        except Exception:
            pass
    for f in glob.glob(f"{KEEP}/part1/{m}_part1/*.jsonl"):
        ids = set()
        for line in open(f):
            try:
                ids.add(json.loads(line)["id"])
            except Exception:
                pass
        st["part1"][os.path.basename(f)] = len(ids)
    out["models"][m] = st
print(json.dumps(out))
'''


def log(msg: str) -> None:
    print(f"{dt.datetime.now():%Y-%m-%d %H:%M:%S} {msg}", flush=True)


def event(kind: str, msg: str) -> None:
    log(f"EVENT {kind} {msg}")


def sh(cmd: list[str], timeout: int = 1800) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=timeout)


GPU_LIMIT = DAY_CAP  # set each cycle from the cap; the pipeline gate enforces it


def pipeline(*args: str, timeout: int = 900, env: dict | None = None) -> tuple[int, str]:
    import os
    r = subprocess.run(["cluster/pipeline.sh", *args], cwd=ROOT, capture_output=True, text=True, timeout=timeout,
                       env={**os.environ, "GPU_LIMIT": str(GPU_LIMIT), **(env or {})})
    return r.returncode, (r.stdout + r.stderr).strip()


def hf_names() -> dict[str, str]:
    rows = [l.split("\t") for l in (ROOT / "cluster" / "models.tsv").read_text().splitlines() if not l.startswith("#")]
    return {r[0]: r[1] for r in rows if r[0] in ORDER or r[0] in ORACLE_ORDER}


def ledger() -> dict[str, dict]:
    """Per model: job ids by kind (arms r1, resume r2, part1, download, ...)."""
    out: dict[str, dict] = {}
    for line in LEDGER.read_text().splitlines():
        f = line.split("\t")
        if len(f) < 5:
            continue
        m, kind = f[2], f[3]
        rest = [x for x in f[4:] if x]
        if kind == "reset":  # the model's earlier jobs belong to a run that was set aside
            out[m] = {}
            continue
        d = out.setdefault(m, {})
        if kind in ("arms", "resume") and len(rest) == 2:
            d.setdefault(f"{kind} {rest[0]}", []).append(rest[1])
        elif kind in ("part1", "download") and rest:
            d.setdefault(kind, []).append(rest[0])
    return out


def flag(m: str, name: str) -> Path:
    return STATE / f"{m}.{name}"


class Orchestrator:
    def __init__(self) -> None:
        self.hf = hf_names()
        self.fails: dict[str, int] = {}
        self.backoff: dict[str, float] = {}
        self.reported: set[str] = set()
        self.ssh_failures = 0
        self.last_beat = 0.0
        self.last_critical: dict[str, float] = {}
        self.released: dict[str, float] = {}  # key -> time a job was submitted (critical for 20 min)

    def once(self, key: str, kind: str, msg: str) -> None:
        if key not in self.reported:
            self.reported.add(key)
            event(kind, msg)

    def status(self) -> dict | None:
        r = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20", HOST,
             f"python3 - '{json.dumps(self.hf)}' {BASE} {KEEP}"],
            input=REMOTE, capture_output=True, text=True, timeout=300)
        if r.returncode != 0:
            self.ssh_failures += 1
            if self.ssh_failures in (5, 20):
                event("ATTENTION", f"cluster status failed {self.ssh_failures} times in a row: {r.stderr.strip()[-200:]}")
            return None
        self.ssh_failures = 0
        return json.loads(r.stdout)

    def cap(self, st: dict) -> int:
        # Eduardo (2 Dec, 20:15): use the 4th course GPU whenever no one else runs a GPU job, day or night
        return NIGHT_CAP if st["others_running"] == 0 else DAY_CAP

    @staticmethod
    def active_gpu_jobs(st: dict) -> int:
        """Running GPU jobs and pending ones that can start (chained resumes wait for their job)."""
        return sum(1 for j in st["jobs"] if j["part"] == "gpu" and
                   (j["state"] == "RUNNING" or (j["state"] == "PENDING" and "Dependency" not in j["reason"])))

    @staticmethod
    def queued(st: dict, ids: list[str]) -> bool:
        q = {j["id"] for j in st["jobs"]}
        return any(i in q for i in ids)

    def part1_complete(self, ms: dict) -> bool:
        return all(ms["part1"].get(f, 0) >= n for f, n in PART1_ITEMS.items())

    def evals_complete(self, m: str, ms: dict) -> bool:
        names = [f"main_{m}_{a}_r{r}" for r in range(1, REPEATS + 1) for a in ARMS]
        return all(n in ms["evals"] for n in names)

    def act(self, key: str, *args: str, env: dict | None = None) -> bool:
        """Run one pipeline command; back off 10 min on failure."""
        if time.time() < self.backoff.get(key, 0):
            return False
        if DRY:
            log(f"DRY would run: pipeline {' '.join(args)}")
            return True
        rc, out = pipeline(*args, env=env)
        tail = "\n".join(out.splitlines()[-6:])
        if rc != 0:
            self.backoff[key] = time.time() + 600
            event("ATTENTION", f"pipeline {' '.join(args)} failed (retry in 10 min):\n{tail}")
            return False
        log(f"done: pipeline {' '.join(args)}\n{tail}")
        return True

    def finalize(self, m: str, ms: dict) -> None:
        if DRY:
            log(f"DRY would finalize {m}")
            return
        bad = {k: v for k, v in ms["evals"].items() if v["errors"] or (v["n"] or 0) < 30}
        if bad:
            self.once(f"{m}-evalerr", "ATTENTION", f"{m}: evaluations with errors or fewer than 30 instances {bad}; not finalized")
            return
        rc, out = pipeline("pull", timeout=3600)
        if rc != 0:
            self.once(f"{m}-pull", "ATTENTION", f"{m}: pull/score/warehouse failed:\n{out[-800:]}")
            return
        a = subprocess.run(["uv", "run", "python", "-m", "nca.analyze_arms", f"main_{m}", "--set", "main"],
                           cwd=ROOT / "code", capture_output=True, text=True, timeout=1800)
        (STATE / f"{m}.analysis.txt").write_text(a.stdout + a.stderr)
        _, insp = pipeline("inspect", m)
        (STATE / f"{m}.inspect.txt").write_text(insp)
        resolved = {k.replace(f"main_{m}_", ""): v["resolved"] for k, v in sorted(ms["evals"].items())}
        flag(m, "finalized").write_text(dt.datetime.now().isoformat())
        event("DONE", f"{m}: all evaluations and Part 1 complete; resolved per arm/repeat {resolved}; "
                      f"analysis in data/results/orchestrator/{m}.analysis.txt (exit {a.returncode})")
        if ms["own_weights"] and not flag(m, "keepweights").exists() and flag(f"oracle_{m}", "finalized").exists():
            rc, out = pipeline("delete", m)
            log(f"delete weights of {m}: exit {rc}\n{out[-400:]}")

    def oracle_stage(self, st: dict, led: dict, candidates: list, open_canaries: int) -> tuple[int, bool]:
        """Arms O/OC for each model whose grid run is finalized (Qwen3.8: done before the grid)."""
        pending = False
        for m in ORACLE_ORDER:
            name = f"oracle_{m}"
            if flag(name, "finalized").exists() or flag(name, "skipped").exists() or flag(m, "hold").exists():
                continue
            if m != "qwen38" and not flag(m, "finalized").exists():
                pending = True  # grid run first
                continue
            pending = True
            ms, lm = st["models"][m], led.get(f"oracle:{m}", {})
            if not ms["weights"]:  # deleted after the grid run before this rule: download again (CPU)
                if not self.queued(st, led.get(m, {}).get("download", [])):
                    self.act(f"download-{m}", "download", m)
                continue
            if not ms["oracle_run"]:
                if open_canaries < MAX_OPEN_CANARIES:
                    candidates.append((f"canary-{name}", ("canary", m), ORACLE_ENV))
                    open_canaries += 1
                continue
            chain1 = lm.get("arms r1", []) + lm.get("resume r1", [])
            if not flag(name, "passed").exists():
                rc, out = pipeline("watch", m, env=ORACLE_ENV)
                if rc == 0:
                    flag(name, "passed").write_text(out)
                    event("CANARY_PASS", f"{name}:\n{out}")
                elif rc == 1 and "FAIL" in (out.splitlines() or [""])[-1]:
                    self.fails[name] = self.fails.get(name, 0) + 1
                    if self.fails[name] >= 2:
                        sh(["ssh", HOST, "scancel " + " ".join(sorted({j for v in lm.values() for j in v}))])
                        flag(name, "skipped").write_text(out)
                        event("CANARY_FAIL", f"{name}: failed twice, cancelled, skipped:\n{out}")
                    open_canaries += 1
                    continue
                else:
                    self.fails[name] = 0
                    open_canaries += 1
                    if time.time() - self.last_critical.get(name, 0) >= CRITICAL:
                        self.last_critical[name] = time.time()
                        event("CANARY_PROGRESS", f"{name}:\n" + "\n".join(out.splitlines()[-12:]))
                    if not self.queued(st, chain1):
                        flag(name, "skipped").write_text(out)
                        event("CANARY_FAIL", f"{name}: canary jobs ended without a verdict, skipped:\n{out[-800:]}")
                    continue
            for r in range(2, REPEATS + 1):
                if f"arms r{r}" not in lm:
                    candidates.append((f"r{r}-{name}", ("repeat", m, str(r)), ORACLE_ENV))
            names = [f"oracle_{m}_{a}_r{r}" for r in range(1, REPEATS + 1) for a in ORACLE_ARMS]
            if all(n in ms["oracle_evals"] for n in names):
                bad = {k: v for k, v in ms["oracle_evals"].items() if v["errors"] or (v["n"] or 0) < 30}
                if bad:
                    self.once(f"{name}-evalerr", "ATTENTION", f"{name}: evaluations with errors {bad}")
                    continue
                rc, out = pipeline("pull", timeout=3600)
                if rc != 0:
                    self.once(f"{name}-pull", "ATTENTION", f"{name}: pull failed:\n{out[-800:]}")
                    continue
                resolved = {k.replace(f"oracle_{m}_", ""): v["resolved"] for k, v in sorted(ms["oracle_evals"].items())}
                flag(name, "finalized").write_text(dt.datetime.now().isoformat())
                event("DONE", f"{name}: oracle arms complete; resolved per arm/repeat {resolved}")
                if ms["own_weights"] and not flag(m, "keepweights").exists() and (m == "qwen38" or flag(m, "finalized").exists()):
                    rc, out = pipeline("delete", m)
                    log(f"delete weights of {m}: exit {rc}\n{out[-400:]}")
        return open_canaries, pending

    def ob_stage(self, st: dict, candidates: list) -> bool:
        """Arm OB, repeats 1 and 2, one release per free GPU; finalized when both evaluations exist."""
        pending = False
        later: list = []
        sub = set()
        for line in LEDGER.read_text().splitlines():
            f = line.split("\t")
            if len(f) >= 6 and f[3] == "eval" and f[4] == "OB":
                sub.add((f[2].removeprefix("oracle:"), f[5]))
        for m in OB_ORDER:
            name = f"ob_{m}"
            if flag(name, "finalized").exists() or flag(name, "skipped").exists() or flag(m, "hold").exists():
                continue
            started = any((m, f"r{r}") in sub for r in range(1, REPEATS + 1))
            if not (started or flag(f"oracle_{m}", "finalized").exists()):
                if not flag(f"oracle_{m}", "skipped").exists():
                    pending = True
                continue
            pending = True
            ms = st["models"][m]
            if not ms["weights"]:
                self.once(f"{name}-weights", "ATTENTION", f"{name}: weights missing")
                continue
            for r in range(1, REPEATS + 1):
                if (m, f"r{r}") not in sub:  # repeat 1 of every model before any repeat 2
                    (candidates if r == 1 else later).append((f"r{r}-{name}", ("repeat", m, str(r)), OB_ENV))
            names = [f"oracle_{m}_OB_r{r}" for r in range(1, REPEATS + 1)]
            if all(n in ms["oracle_evals"] for n in names):
                bad = {n: ms["oracle_evals"][n] for n in names
                       if ms["oracle_evals"][n]["errors"] or (ms["oracle_evals"][n]["n"] or 0) < 30}
                if bad:
                    self.once(f"{name}-evalerr", "ATTENTION", f"{name}: evaluations with errors {bad}")
                    continue
                rc, out = pipeline("pull", timeout=3600)
                if rc != 0:
                    self.once(f"{name}-pull", "ATTENTION", f"{name}: pull failed:\n{out[-800:]}")
                    continue
                flag(name, "finalized").write_text(dt.datetime.now().isoformat())
                event("DONE", f"{name}: OB complete; resolved {[ms['oracle_evals'][n]['resolved'] for n in names]}")
        candidates.extend(later)
        return pending

    def heartbeat(self, st: dict, kind: str, note: str) -> None:
        if kind == "HEARTBEAT":
            self.last_beat = time.time()
        jobs = [f"{j['id']} {j['name']} {j['state']}" + (f" ({j['reason']})" if j["state"] == "PENDING" else "")
                for j in st["jobs"]]
        lines = [f"cap {self.cap(st)}, our active GPU jobs {self.active_gpu_jobs(st)}, "
                 f"other course GPU jobs running {st['others_running']}; {note}", "jobs: " + "; ".join(jobs)]
        for m in ORDER:
            ms = st["models"][m]
            state = ("finalized" if flag(m, "finalized").exists() else "skipped" if flag(m, "skipped").exists()
                     else "passed" if flag(m, "passed").exists() else "canary" if ms["run"]
                     else "weights ready" if ms["weights"] else "waiting")
            ev = {k.replace(f"main_{m}_", ""): v["resolved"] for k, v in sorted(ms["evals"].items())}
            lines.append(f"  {m}: {state}; evals {ev or '-'}; part1 {ms['part1'] or '-'}")
            if state in ("passed", "canary"):
                _, out = pipeline("inspect", m)
                keep = [l for l in out.splitlines() if l.startswith("run ") or "infrastructure" in l
                        or "format errors" in l or "fix episodes" in l or "part1" in l
                        or l[:4] in ("PASS", "FAIL", "WAIT") or "warning" in l]
                lines += ["    " + l.strip() for l in keep]
        event(kind, "\n".join(lines))

    def step(self) -> bool:
        """One cycle; returns False when every model is finalized or skipped."""
        if (STATE / "STOP").exists():
            event("STOPPED", "STOP file found; running jobs continue")
            return False
        st = self.status()
        if st is None:
            return True
        led = ledger()
        # temp dirs of jobs that are no longer queued (e.g. cancelled during startup) block the gate
        r = sh(["ssh", "-o", "BatchMode=yes", HOST, "cd " + BASE + "/tmp 2>/dev/null && for d in *; do "
                "[ -d \"$d\" ] || continue; squeue -h -j \"$d\" 2>/dev/null | grep -q . || "
                "{ echo \"$d $(du -sh $d | cut -f1)\"; rm -rf \"$d\"; }; done"], 300)
        if r.stdout.strip():
            event("CLEANUP", "removed temp dirs of finished jobs: " + r.stdout.strip().replace("\n", "; "))
        global GPU_LIMIT
        GPU_LIMIT = self.cap(st)
        slots = GPU_LIMIT - self.active_gpu_jobs(st)
        pending_work = False
        open_canaries = 0
        candidates: list[tuple[str, tuple[str, ...]]] = []
        started = [m for m in ORDER if st["models"][m]["run"]]
        for i, m in enumerate(ORDER):
            ms, lm = st["models"][m], led.get(m, {})
            if flag(m, "finalized").exists() or flag(m, "skipped").exists():
                continue
            pending_work = True
            if flag(m, "hold").exists() and not ms["run"]:  # waiting for a decision: not started, others go first
                continue
            if not ms["run"]:
                # not started: download ahead (CPU), then a canary when no other canary is undecided
                nxt = [x for x in ORDER if not st["models"][x]["run"] and not flag(x, "skipped").exists()
                       and not flag(x, "hold").exists()]
                if not ms["weights"] and m in nxt[:DOWNLOAD_AHEAD] and not self.queued(st, lm.get("download", [])):
                    if len(lm.get("download", [])) >= 2:
                        self.once(f"{m}-dl", "ATTENTION", f"{m}: two downloads did not produce weights; skipped")
                        flag(m, "skipped").write_text("download failed")
                        continue
                    self.act(f"download-{m}", "download", m)
                if ms["weights"] and m in nxt[:max(0, MAX_OPEN_CANARIES - open_canaries)]:
                    candidates.append((f"canary-{m}", ("canary", m)))
                continue
            # started: canary verdict
            r1 = lm.get("arms r1", []) + lm.get("resume r1", [])
            if not flag(m, "passed").exists():
                rc, out = pipeline("watch", m)
                verdict = out.splitlines()[-1] if out else ""
                if rc == 0 and DRY:
                    log(f"DRY {m} canary PASS")
                elif rc == 0:
                    flag(m, "passed").write_text(out)
                    event("CANARY_PASS", f"{m}:\n{out}")
                elif rc == 1 and "FAIL" in verdict:
                    self.fails[m] = self.fails.get(m, 0) + 1
                    log(f"{m} canary FAIL {self.fails[m]}: {verdict}")
                    if self.fails[m] >= 2:
                        ids = sorted({j for k, v in lm.items() if k.endswith("r1") for j in v})
                        if DRY:
                            log(f"DRY would cancel {ids} and skip {m}")
                            continue
                        sh(["ssh", HOST, "scancel " + " ".join(ids)])
                        flag(m, "skipped").write_text(out)
                        event("CANARY_FAIL", f"{m}: failed twice, jobs {ids} cancelled, model skipped:\n{out}")
                    else:
                        open_canaries += 1
                    continue
                else:
                    self.fails[m] = 0
                    open_canaries += 1
                    if time.time() - self.last_critical.get(m, 0) >= CRITICAL:
                        self.last_critical[m] = time.time()
                        event("CANARY_PROGRESS", f"{m}:\n" + "\n".join(out.splitlines()[-12:]))
                    if not self.queued(st, r1) and not DRY:
                        flag(m, "skipped").write_text(out)
                        event("CANARY_FAIL", f"{m}: canary jobs ended without a verdict (vLLM start?), skipped:\n{out[-800:]}")
                    continue
            if flag(m, "hold").exists():  # held after its canary: no releases until the hold is lifted
                continue
            # passed: release what is missing, one GPU each
            for r in range(2, REPEATS + 1):
                if f"arms r{r}" not in lm:
                    candidates.append((f"r{r}-{m}", ("repeat", m, str(r))))
            p1 = lm.get("part1", [])
            if not p1:
                candidates.append((f"part1-{m}", ("part1", m)))
            elif not self.queued(st, p1) and not self.part1_complete(ms):
                if len(p1) >= MAX_PART1_JOBS:
                    self.once(f"{m}-p1", "ATTENTION", f"{m}: Part 1 incomplete after {len(p1)} jobs: {ms['part1']}")
                else:
                    candidates.append((f"part1-{m}-{len(p1)}", ("part1", m)))
            # repeats whose chain ended but whose evaluations are missing or incomplete
            for r in range(1, REPEATS + 1):
                chain = lm.get(f"arms r{r}", []) + lm.get(f"resume r{r}", [])
                names = [f"main_{m}_{a}_r{r}" for a in ARMS]
                if chain and not self.queued(st, chain) and not any(n in ms["evals"] for n in names):
                    evq = any(j["name"] == "nca-eval" for j in st["jobs"])
                    if not evq:
                        self.once(f"{m}-r{r}-noeval", "ATTENTION", f"{m} r{r}: arms chain ended but no evaluation found")
            if self.evals_complete(m, ms) and self.part1_complete(ms):
                self.finalize(m, ms)
        open_canaries, pending_oracle = self.oracle_stage(st, led, candidates, open_canaries)
        pending_ob = self.ob_stage(st, candidates)
        pending_work = pending_work or pending_oracle or pending_ob
        # fill free GPUs: releases first (grid, then oracle), then canaries (oracle before grid)
        candidates.sort(key=lambda c: (c[1][0] == "canary", not (len(c) > 2 and c[2]) if c[1][0] == "canary" else 0))
        for cand in candidates:
            key, args = cand[0], cand[1]
            env = cand[2] if len(cand) > 2 else None
            if slots <= 0:
                break
            if self.act(key, *args, env=env):
                slots -= 1
                self.released[key] = time.time()
                if args[0] == "canary":
                    event("CANARY_START", f"{args[1]} canary submitted")
        fresh = [k for k, t in self.released.items() if time.time() - t < 1200]
        if fresh and time.time() - self.last_critical.get("fresh", 0) >= CRITICAL:
            self.last_critical["fresh"] = time.time()
            self.heartbeat(st, "NEW_JOBS_CHECK", f"recently submitted: {fresh}")
        if time.time() - self.last_beat >= HEARTBEAT:
            self.heartbeat(st, "HEARTBEAT", "")
        if not pending_work:
            event("ALL_DONE", "every model finalized or skipped")
        return pending_work


def main() -> None:
    STATE.mkdir(parents=True, exist_ok=True)
    o = Orchestrator()
    log(f"orchestrator started; order {ORDER}; caps day {DAY_CAP}, night {NIGHT_CAP}")
    if "--once" in sys.argv:
        o.step()
        return
    while True:
        try:
            if not o.step():
                break
        except Exception as e:  # never die silently on a transient error
            event("ATTENTION", f"orchestrator cycle error: {type(e).__name__}: {e}")
        time.sleep(CYCLE)


if __name__ == "__main__":
    main()
