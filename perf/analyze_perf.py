"""Analyze the throughput benchmarks in data/results/perf/<config>/.

For each configuration, inside the steady-state window [start + warm-up, end]:
  steps_per_min      agent steps completed per minute (all agents together)  <- main metric
  gen_tok_s          generated tokens per second (from the agents' usage records)
  sec_per_step       median wall time of one agent step (model + command)
  episodes_done      episodes finished in the window
and from the vLLM logs: mean running requests, mean KV-cache usage, mean generation
throughput, speculative-decoding acceptance length (if used).

Usage: uv run --with pandas python perf/analyze_perf.py [--warmup 300]
"""
from __future__ import annotations

import argparse
import json
import re
import statistics as st
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "data" / "results" / "perf"
VLLM_RE = re.compile(r"Avg generation throughput: ([\d.]+).*Running: (\d+) reqs.*KV cache usage: ([\d.]+)%")
ACC_RE = re.compile(r"Mean acceptance length: ([\d.]+)")


def info(d: Path) -> dict:
    out = {}
    for line in (d / "perf_info.yaml").read_text().splitlines():
        k, _, v = line.partition(":")
        out[k.strip()] = v.strip().strip("'")
    return out


def analyze(d: Path, warmup: float) -> dict:
    meta = info(d)
    t0 = float(meta["agent_start_epoch"]) + warmup
    t1 = float(meta.get("agent_end_epoch", 0)) or None
    stamps, toks, durs, done = [], 0, [], 0
    # steady state ends when the queue is empty: after the last episode has started,
    # fewer agents than configured are active and throughput drops (tail effect)
    starts = []
    for f in d.glob("run/*/r*/*/*.traj.json"):
        try:
            tr = json.loads(f.read_text())
        except Exception:
            continue
        ts = [m.get("extra", {}).get("timestamp") for m in tr.get("messages", []) if m.get("role") == "assistant"]
        ts = [x for x in ts if x]
        if ts:
            starts.append(min(ts))
    workload = len(list(d.glob("run/*/r*/*/*.traj.json")))
    queue_empty = max(starts) if starts and workload >= int(meta.get("repeats", 1)) * 30 else None
    if queue_empty and (t1 is None or queue_empty < t1):
        t1 = queue_empty
    for f in d.glob("run/*/r*/*/*.traj.json"):
        try:
            tr = json.loads(f.read_text())
        except Exception:
            continue
        ts = [m.get("extra", {}).get("timestamp") for m in tr.get("messages", []) if m.get("role") == "assistant"]
        ts = [x for x in ts if x]
        for a, b in zip(ts, ts[1:]):
            if a >= t0 and (t1 is None or b <= t1):
                durs.append(b - a)
        for m in tr.get("messages", []):
            if m.get("role") == "assistant" and (x := m.get("extra", {}).get("timestamp")) and x >= t0 and (t1 is None or x <= t1):
                stamps.append(x)
                toks += ((m["extra"].get("response") or {}).get("usage") or {}).get("completion_tokens") or 0
        end = tr.get("info", {}).get("exit_status")
        if end in ("Submitted", "LimitsExceeded", "ContextWindowExceededError") and ts and t0 <= ts[-1] <= (t1 or ts[-1]):
            done += 1
    t1 = t1 or (max(stamps) if stamps else t0 + 1)
    minutes = (t1 - t0) / 60
    run, kv, gen, acc = [], [], [], []
    for log in d.glob("vllm-*.log"):
        for line in log.read_text(errors="replace").splitlines():
            if m := VLLM_RE.search(line):
                gen.append(float(m.group(1))); run.append(int(m.group(2))); kv.append(float(m.group(3)))
            if m := ACC_RE.search(line):
                acc.append(float(m.group(1)))
    ngpus = int(meta.get("ngpus", 1))
    return {
        "name": meta["name"], "ngpus": ngpus, "workers": int(meta["workers"]), "env": meta["env_mode"],
        "spec": meta.get("spec") or "-",
        "steps_per_min": round(len(stamps) / minutes, 1),
        "steps_per_min_per_gpu": round(len(stamps) / minutes / ngpus, 1),
        "gen_tok_s": round(toks / (minutes * 60), 1),
        "sec_per_step_median": round(st.median(durs), 1) if durs else None,
        "episodes_done": done,
        "vllm_running_mean": round(st.mean(run), 1) if run else None,
        "vllm_kv_mean_pct": round(st.mean(kv), 1) if kv else None,
        "vllm_gen_tok_s_mean": round(st.mean(gen), 1) if gen else None,
        "spec_accept_len": round(st.mean(acc), 2) if acc else None,
        "window_min": round(minutes, 1),
        "queue_emptied": queue_empty is not None and queue_empty == t1,
    }


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--warmup", type=float, default=300)
    a = ap.parse_args()
    rows = [analyze(d, a.warmup) for d in sorted(ROOT.iterdir()) if (d / "perf_info.yaml").exists()]
    out = Path(__file__).resolve().parent / "results" / "perf_summary.json"
    out.write_text(json.dumps(rows, indent=2))
    keys = ["name", "ngpus", "workers", "env", "steps_per_min_per_gpu", "gen_tok_s", "sec_per_step_median",
            "episodes_done", "vllm_running_mean", "vllm_kv_mean_pct", "spec_accept_len"]
    print(" | ".join(keys))
    for r in rows:
        print(" | ".join(str(r[k]) for k in keys))


if __name__ == "__main__":
    main()
