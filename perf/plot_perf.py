"""Plots for the performance study: scaling of agents per GPU, and all configurations vs the roofline bound.
Usage: uv run --with matplotlib python perf/plot_perf.py"""
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = Path(__file__).resolve().parent
rows = [r for r in json.loads((HERE / "results" / "perf_summary.json").read_text()) if not r["name"].startswith("check")]
BW, W, KV_SEQ = 1.79e12, 54.8e9, 1.1e9   # bytes/s, weight bytes, KV+state bytes per sequence (15.2k ctx)


def roofline_tok_s(b):
    return b / ((W + b * KV_SEQ) / BW)


scal = sorted([r for r in rows if r["env"] == "overlay" and r["spec"] in ("-", "") and r["ngpus"] == 1],
              key=lambda r: r["workers"])
fig, ax = plt.subplots(1, 2, figsize=(10, 4))
if scal:
    ax[0].plot([r["workers"] for r in scal], [r["steps_per_min_per_gpu"] for r in scal], "o-")
    ax[0].set_xlabel("agents per GPU"); ax[0].set_ylabel("agent steps / min / GPU"); ax[0].set_title("Strong scaling (E2)")
    ax[1].plot([r["vllm_running_mean"] for r in scal], [r["vllm_gen_tok_s_mean"] for r in scal], "o", label="measured")
bs = list(range(1, 34))
ax[1].plot(bs, [roofline_tok_s(b) for b in bs], "-", label="roofline (memory-bound)")
ax[1].set_xlabel("concurrent requests on the GPU"); ax[1].set_ylabel("generated tokens / s"); ax[1].legend()
ax[1].set_title("Decode throughput vs roofline")
fig.tight_layout()
(HERE / "plots").mkdir(exist_ok=True)
fig.savefig(HERE / "plots" / "scaling.png", dpi=150)
print("saved plots/scaling.png")
