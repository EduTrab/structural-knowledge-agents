#!/bin/bash
#SBATCH --job-name=nca-part1
#SBATCH --account=nca-course
#SBATCH --partition=gpu
#SBATCH --gres=gpu:1
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=8
#SBATCH --time=03:00:00
#SBATCH --signal=B:TERM@180
#SBATCH --output=logs/part1-%j.out
#SBATCH --error=logs/part1-%j.err

# Usage: sbatch part1.slurm <run_name> [limit]   (limit = first N items per benchmark, 0 = all)
# BENCH env var: benchmarks to run (default "core pycg"; "contam" = contamination probe of Part 2)
# Model selection (default Qwen3.8-27B): MODEL, REASONING_PARSER, TOOL_PARSER env vars.
# Concurrency: WORKERS (concurrent requests, default 128) and MAX_NUM_SEQS (vLLM batch, default
# equal to WORKERS). Requests are single-turn, so more of them fit on the GPU at once.
set -uo pipefail
source ./common.sh

RUN_NAME=${1:?run name}
LIMIT=${2:-0}
WORKERS=${WORKERS:-128}
MAX_NUM_SEQS=${MAX_NUM_SEQS:-$WORKERS}

TEMPERATURE=${TEMPERATURE:-1.0}  # per model, from its model card (models.tsv)
REASONING_EFFORT=${REASONING_EFFORT:-medium}  # per model (models.tsv); empty below for models without a reasoning parser

OUT="$BASE/part1/$RUN_NAME"
INFO="$OUT/run_info-$SLURM_JOB_ID.yaml"
mkdir -p "$OUT"

setup_job
select_model
[ -n "$REASONING_PARSER" ] || REASONING_EFFORT=""
source "$BASE/.venv/bin/activate"
start_vllm "$OUT/vllm-$SLURM_JOB_ID.log" "$MAX_NUM_SEQS" || exit 1

{
    echo "job_id: $SLURM_JOB_ID"
    echo "node: $(hostname)"
    code_version
    echo "model: $HF_MODEL_NAME"
    echo "model_snapshot: $MODEL_SNAPSHOT"
    echo "model_path: $LOCAL_MODEL_PATH"
    echo "temperature: $TEMPERATURE"
    echo "vllm_extra_args: ${VLLM_EXTRA_ARGS:-}"
    echo "sampling: ${SAMPLING:-model generation_config}"
    echo "reasoning_effort: $REASONING_EFFORT"
    echo "max_model_len: $MAX_MODEL_LEN"
    echo "max_num_seqs: $MAX_NUM_SEQS"
    echo "workers: $WORKERS"
    echo "mini_swe_agent_commit: $MSWEA_COMMIT"
    echo "vllm: $VLLM_VERSION"
    echo "limit: $LIMIT"
    echo "bench: ${BENCH:-core pycg}"
    echo "start_utc: $(date -u +%FT%TZ)"
} > "$INFO"

T0=$(date +%s)
run_step python part1.py \
    --core-dir "$BASE/data/core" \
    --pycg-snippets "$BASE/data/pycg/snippets" \
    --out "$OUT" \
    --model "$HF_MODEL_NAME" \
    --api-base "$VLLM_API_BASE" \
    --temperature "$TEMPERATURE" \
    --reasoning-effort "$REASONING_EFFORT" \
    --workers "$WORKERS" \
    --limit "$LIMIT" \
    --run-info "$INFO" \
    --bench ${BENCH:-core pycg} \
    --contam-ids ids_main.txt ids_reserve.txt \
    --dataset "$BASE/data/swebench_verified_v2.parquet"
STATUS=$?
stop_job_processes

{
    echo "end_utc: $(date -u +%FT%TZ)"
    echo "agent_seconds: $(( $(date +%s) - T0 ))"
    echo "agent_exit_code: $STATUS"
    echo "stopped_by_signal: $JOB_STOPPED"
} >> "$INFO"

mkdir -p "$KEEP/part1"
rsync -a --exclude 'vllm-*.log' "$OUT/" "$KEEP/part1/$RUN_NAME/"
exit $STATUS
