#!/bin/bash
#SBATCH --job-name=nca-arms
#SBATCH --account=nca-course
#SBATCH --partition=gpu
#SBATCH --gres=gpu:1
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=8
#SBATCH --time=03:50:00
#SBATCH --signal=B:TERM@300
#SBATCH --output=logs/arms-%j.out
#SBATCH --error=logs/arms-%j.err

# Usage: sbatch run_arms.slurm <run_name> <instance_ids_file> <arms> <repeats> [first_repeat] [workers]
#   e.g. sbatch run_arms.slurm smoke ids_pilot.txt A,L,B,C 1
# Model selection (default Qwen3.8-27B): MODEL, REASONING_PARSER, TOOL_PARSER env vars.
# Runtime settings (defaults as in the 22 Nov runs): ENV_MODE=sandbox|overlay,
#   ORDER=given|longest-first, MAX_NUM_SEQS=16.
# 5 min before the time limit the job stops the agents and still saves run info, health
# report and results; a resubmission resumes unfinished episodes.
set -uo pipefail
source ./common.sh

RUN_NAME=${1:?run name}
IDS_FILE=${2:?file with one instance id per line}
ARMS=${3:?arms, e.g. A,L,B,C}
REPEATS=${4:?number of repeats}
FIRST_REPEAT=${5:-1}
WORKERS=${6:-8}
ENV_MODE=${ENV_MODE:-sandbox}
ORDER=${ORDER:-given}
MAX_NUM_SEQS=${MAX_NUM_SEQS:-16}

TEMPERATURE=${TEMPERATURE:-1.0}  # per model, from its model card (models.tsv)
REASONING_EFFORT=${REASONING_EFFORT:-medium}  # per model (models.tsv); empty below for models without a reasoning parser
STEP_LIMIT=${STEP_LIMIT:-75}  # per model (models.tsv); 75 in every grid and oracle run

OUT="$BASE/runs/$RUN_NAME"
INFO="$OUT/run_info-$SLURM_JOB_ID.yaml"
mkdir -p "$OUT"

setup_job
require_sifs "$IDS_FILE"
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
    echo "step_limit: $STEP_LIMIT"
    echo "max_model_len: $MAX_MODEL_LEN"
    echo "max_num_seqs: $MAX_NUM_SEQS"
    echo "workers: $WORKERS"
    echo "env_mode: $ENV_MODE"
    echo "order: $ORDER"
    echo "span_mode: ${SPAN_MODE:-file}"
    echo "arms: $ARMS"
    echo "repeats: $FIRST_REPEAT..$((FIRST_REPEAT + REPEATS - 1))"
    echo "agent_network: none"
    echo "mini_swe_agent_commit: $MSWEA_COMMIT"
    echo "vllm: $VLLM_VERSION"
    echo "instances: $(paste -sd',' "$IDS_FILE")"
    echo "start_utc: $(date -u +%FT%TZ)"
} > "$INFO"

# arms O/OC: gold locations of the same task set (ids_<set>.txt -> oracle_<set>.json)
ORACLE_ARGS=()
case ",$ARMS," in *,O,*|*,OC,*|*,OB,*)
    set_name=${IDS_FILE#ids_}; set_name=${set_name%.txt}
    ORACLE_ARGS=(--oracle "oracle_${set_name}.json")
    echo "oracle: oracle_${set_name}.json" >> "$INFO" ;;
esac

T0=$(date +%s)
run_step python arms.py \
    --ids "$IDS_FILE" \
    --arms "$ARMS" \
    --repeats "$REPEATS" \
    --first-repeat "$FIRST_REPEAT" \
    --out "$OUT" \
    --dataset "$BASE/data/swebench_verified_v2.parquet" \
    --model "$HF_MODEL_NAME" \
    --api-base "$VLLM_API_BASE" \
    --temperature "$TEMPERATURE" \
    --reasoning-effort "$REASONING_EFFORT" \
    --step-limit "$STEP_LIMIT" \
    --workers "$WORKERS" \
    --env-mode "$ENV_MODE" \
    --order "$ORDER" \
    --span-mode "${SPAN_MODE:-file}" \
    --model-timeout "${MODEL_TIMEOUT:-0}" \
    --run-info "$INFO" \
    ${ORACLE_ARGS[@]+"${ORACLE_ARGS[@]}"}
STATUS=$?
stop_job_processes  # free the GPU before the final steps

{
    echo "end_utc: $(date -u +%FT%TZ)"
    echo "agent_seconds: $(( $(date +%s) - T0 ))"
    echo "agent_exit_code: $STATUS"
    echo "stopped_by_signal: $JOB_STOPPED"
    echo "apptainer_cache: $(du -sh "$APPTAINER_CACHEDIR" 2>/dev/null | cut -f1)"
} >> "$INFO"

python health_report.py --out "$OUT" --ids "$IDS_FILE" --arms "$ARMS" \
    --first-repeat "$FIRST_REPEAT" --repeats "$REPEATS" --sif-dir "$BASE/sif" \
    --tmp "$JOB_TMP" --job "$SLURM_JOB_ID" || echo "health report failed"

mkdir -p "$KEEP/runs"
rsync -a --exclude 'vllm-*.log' "$OUT/" "$KEEP/runs/$RUN_NAME/"
exit $STATUS
