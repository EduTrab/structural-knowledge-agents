# Performance study of the agent pipeline (HPC style)

**Goal:** reduce the GPU time needed per model (Part 2 measured at about 7 GPU-hours for
Qwen3.8-27B, 30 tasks × 4 arms × 3 repeats). Lower cost lets us run 3 repeats per model,
more models, and keeps the shared cluster free for others.

**Method** (HPC course: *measure first, find the bottleneck, compare with the theoretical bound*):
1. Measure where time goes in the production runs.
2. Build a performance model (roofline) for the best achievable time.
3. Change one factor at a time, measure throughput on a fixed workload, keep what helps.

## 1. Where the time goes (production run `main_qwen38`, 22 Nov)

| Quantity | Value | Source |
|---|---|---|
| Agent steps | 9,965 (450 episodes) | trajectories |
| Generated tokens | 4.01 M (≈ 300 per step) | usage records |
| Prompt tokens | 151.8 M, prefix-cache hit 91% → ≈ 13.7 M actually computed | vLLM log |
| Mean context per step | 15.2 k tokens (median 11.1 k) | usage records |
| Concurrent requests on the GPU | 7.6 of 12 agents (mean) | vLLM log |
| KV cache used | 32% (max 73%) | vLLM log |
| Generation throughput | 135 tok/s per GPU | vLLM log |
| Time per agent step | 16.8 s median | trajectories |
| Per shell command in sandbox on /scratch (BeeGFS) | 3.3 s (build 17.8 s, delete 9.7 s) | micro-benchmark |
| Same with SIF + overlay file | ≈ 0.4 s (0.15 s / 0.01 s) | micro-benchmark |
| CPU use of agent jobs | ≈ 1 of 8 cores | sacct |
| Longest 10% of episodes | 32% of all episode time | trajectories |

**Reading:** agents spend most time waiting for tokens; the GPU serves too few requests at once
(memory-bound decoding wastes bandwidth at small batch), and a part of each step is file-system
overhead. The tail of long episodes leaves GPUs idle at the end of each job.

## 2. Performance model (roofline, HPC lecture 1)

Hardware (measured with nvidia-smi on node18): RTX PRO 6000 Blackwell **Max-Q** (300 W), 96 GB
GDDR7, 512-bit at 14 GHz effective ×2 → **memory bandwidth B ≈ 1.79 TB/s**. Peak BF16 tensor
throughput P is not published for the Max-Q variant; we use a range of 250–500 TFLOP/s (it only
matters for prefill).

Model (config.json): Qwen3.8-27B, 64 layers, of which **16 full-attention** (4 KV heads × 256) and 48
linear-attention layers (fixed-size state). Weights W ≈ 54.8 GB (bf16, as loaded by vLLM).
- KV cache per token = 16 layers × 2 × 4 × 256 × 2 B = **64 KiB**; linear-attention state ≈ 0.1 GB per sequence.
- At the mean context (15.2 k) one sequence needs ≈ 1.1 GB; vLLM had 36.6 GB for KV → **at most ≈ 33 concurrent sequences**.

**Decoding is memory-bound.** One decoding step for a batch of b sequences reads the weights once
plus each sequence's KV: bytes(b) = W + b·1.1 GB, FLOPs(b) = b·2·27e9. Operational intensity at b = 33
is ≈ 20 FLOP/B, far below the machine balance P/B ≈ 140–280 FLOP/B → **bandwidth-bound**.

| Batch b | time/step = bytes/B | tokens/s = b / time |
|---|---|---|
| 7.6 (measured) | 35 ms | 216 (measured: 135, i.e. 62% of the roofline at that batch) |
| 16 | 41 ms | 390 |
| 24 | 45 ms | 530 |
| 33 (KV limit) | 51 ms | **650** |

**Prefill** (13.7 M tokens × 2 × 27e9 FLOP = 7.4e17 FLOP) is compute-bound: 0.4–0.8 h at peak.

**Best achievable per model (Part 2, one GPU):**
decode 4.0 M tok / 650 tok/s ≈ 1.7 h + prefill 0.4–0.8 h ≈ **2.1–2.5 GPU-hours**.
With speculative decoding (Qwen3.8 has a built-in multi-token-prediction head; one weight read verifies
several tokens) the decode part divides by the mean acceptance length L: with L = 2,
≈ **1.3–1.7 GPU-hours**.

Measured today: ≈ 7–9 GPU-hours → **about 25–30% of the bound**. The gap is mainly the small batch
(agents not ready to send a request, too few agents), not the kernels (62% of roofline at the observed batch).

## 3. Experiments (fixed workload: the 30 main tasks, arm A, 2 repeats, 30-min window after a 5-min warm-up)

| ID | Question | Configurations |
|---|---|---|
| E1 | File system: sandbox directory vs SIF + overlay | sandbox w12, overlay w12 |
| E2 | Strong scaling of agents per GPU (KV-limited) | overlay w12, w24, w32, w48 |
| E3 | Speculative decoding (lossless) | overlay w32 + MTP (2 tokens), + n-gram (3 tokens) |
| E4 | ~~One job with 4 GPUs~~ not allowed: the course account limits each job to 1 GPU and the course to 4 GPUs in total (sacctmgr). Longest-first ordering is still applied in production. | — |

**Metric:** agent steps per minute per GPU (all agents), plus generated tokens/s, median time per
step, vLLM running requests and KV usage. Each configuration runs on its own GPU; the jobs run at the
same time, so they share the parallel file system (this penalizes the sandbox configuration as in
production). Results: `results/perf_summary.json`, plots in `plots/`.

**Not tried on purpose:** FP8 weights or KV cache, smaller reasoning effort, fewer steps. They change
the model or the experiment, not only the speed.

## Files
- `perf.slurm`: benchmark job (vLLM servers + `cluster/arms.py` for a fixed time window).
- `analyze_perf.py`: computes the metrics from trajectories and vLLM logs.
- `results/`, `plots/`: outputs.

## 4. Results so far (22 Nov, batch 1: valid; batch 2: invalid, rerun scheduled)

Steady-state window of about 30 min after 5 min warm-up, arm A, 30 main tasks, one GPU per configuration, 4 jobs at the same time on node17.

| Configuration | agent steps/min | generated tok/s | requests on GPU (mean) | KV used | median s/step |
|---|---|---|---|---|---|
| sandbox, 12 agents | 15.1 | 88 | 4.4 | 12% | 12.1 |
| overlay, 12 agents | 15.7 | 100 | 5.6 | 16% | 13.3 |
| overlay, 24 agents | **33.6** | **188** | 13.3 | 41% | 15.4 |
| overlay, 32 agents | 31.4 | 175 | 16.6 | 51% | 16.1 |

**Reading**
- **About half of every agent's time is spent outside the GPU** (running commands and tests): with N agents only about N/2 requests are on the GPU. To keep the GPU busy we must oversubscribe (about 2 agents per desired request), the same latency-hiding idea as many threads per core.
- **Overlay vs sandbox** (same 12 agents): +20% tokens/s, because agents return to the GPU sooner; on the shared file system it also replaces thousands of small files by one file per episode.
- **Strong scaling of agents per GPU:** 12 → 24 agents doubles the throughput (×2.1); 32 agents brings no further gain in this workload (the queue of 60 episodes also emptied before the end, so 32 is slightly under-measured). Sweet spot: about 24 agents per GPU.
- **Against the roofline:** at 13 concurrent requests the bound is about 340 tok/s; measured 188 (56%). The rest goes to prefill of each step's new tokens (tool outputs) interleaved with decoding.
- **Speculative decoding (batch 2, preliminary):** the built-in MTP head reached a mean acceptance length of **2.50 tokens per step**, n-gram 1.58. Throughput could not be measured because half of the tasks failed (missing images, Docker Hub rate limit). Rerun scheduled after a new prefetch.

**Estimate for production:** overlay + 24 agents per GPU ≈ ×2.2 throughput over the configuration used on 22 Nov, so about **3 GPU-hours per model** instead of 7. If MTP holds up, decoding would be faster again, approaching the 2.1–2.5 GPU-hour bound.

![scaling](plots/scaling.png)
