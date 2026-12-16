#!/bin/bash
#SBATCH --job-name=nca-perf
#SBATCH --account=nca-course
#SBATCH --partition=gpu
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --time=00:55:00
#SBATCH --signal=B:TERM@120
#SBATCH --output=logs/perf-%j.out
#SBATCH --error=logs/perf-%j.err

# Throughput benchmark of the agent pipeline (one GPU, one vLLM server). Configuration through
# environment variables:
#   NAME (output folder), WORKERS (agents), MAX_NUM_SEQS (vLLM batch), ENV_MODE (sandbox|overlay),
#   SPEC (vLLM --speculative-config JSON or empty), WINDOW (seconds of agent work measured),
#   IDS, ARMS, REPEATS. Model: MODEL, REASONING_PARSER, TOOL_PARSER (default Qwen3.8-27B).
# Usage: NAME=w24 WORKERS=24 sbatch --gres=gpu:1 --cpus-per-task=16 perf.slurm
set -uo pipefail
source ./common.sh

NAME=${NAME:?}; WORKERS=${WORKERS:-12}; MAX_NUM_SEQS=${MAX_NUM_SEQS:-64}
ENV_MODE=${ENV_MODE:-overlay}; SPEC=${SPEC:-}; WINDOW=${WINDOW:-1800}
IDS=${IDS:-ids_main.txt}; ARMS=${ARMS:-A}; REPEATS=${REPEATS:-2}
OUT="$BASE/perf/$NAME"; rm -rf "$OUT"; mkdir -p "$OUT"

setup_job
require_sifs "$IDS"
select_model
source "$BASE/.venv/bin/activate"
SPEC_ARGS=(); [ -n "$SPEC" ] && SPEC_ARGS=(--speculative-config "$SPEC")
start_vllm "$OUT/vllm-0.log" "$MAX_NUM_SEQS" ${SPEC_ARGS[@]+"${SPEC_ARGS[@]}"} || exit 1

{ echo "name: $NAME"; echo "job: $SLURM_JOB_ID"; echo "node: $(hostname)"; code_version
  echo "model: $HF_MODEL_NAME"; echo "model_snapshot: $MODEL_SNAPSHOT"; echo "ngpus: 1"; echo "workers: $WORKERS"
  echo "max_num_seqs: $MAX_NUM_SEQS"; echo "env_mode: $ENV_MODE"; echo "spec: '$SPEC'"; echo "window_s: $WINDOW"
  echo "arms: $ARMS"; echo "repeats: $REPEATS"; echo "agent_start_epoch: $(date +%s)"; } > "$OUT/perf_info.yaml"

run_step timeout --signal=INT --kill-after=90 "$WINDOW" python arms.py --ids "$IDS" --arms "$ARMS" \
    --repeats "$REPEATS" --first-repeat 101 --out "$OUT/run" --dataset "$BASE/data/swebench_verified_v2.parquet" \
    --model "$HF_MODEL_NAME" --api-base "$VLLM_API_BASE" --workers "$WORKERS" --env-mode "$ENV_MODE" \
    --run-info "$OUT/perf_info.yaml" > "$OUT/arms.log" 2>&1
echo "agent_end_epoch: $(date +%s)" >> "$OUT/perf_info.yaml"
stop_job_processes
mkdir -p "$KEEP/perf"; rsync -a "$OUT/" "$KEEP/perf/$NAME/" --exclude 'run/*/r*/*/*.img'
