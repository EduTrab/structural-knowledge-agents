#!/bin/bash
#SBATCH --job-name=nca-eval
#SBATCH --account=nca-course
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=8
#SBATCH --time=03:00:00
#SBATCH --signal=B:TERM@120
#SBATCH --output=logs/eval-%j.out

# Usage: sbatch eval.slurm <out_name> --preds <preds.json> | --gold --ids <file> | --empty --ids <file>
# Container per instance: EVAL_ENV_MODE=overlay (default) or sandbox; extra arguments override it.
set -uo pipefail
source ./common.sh
OUT_NAME=${1:?output name}; shift
EVAL_ENV_MODE=${EVAL_ENV_MODE:-overlay}

setup_job
source "$BASE/.venv/bin/activate"
OUT="$BASE/eval/$OUT_NAME"
mkdir -p "$OUT"
{
    echo "job_id: $SLURM_JOB_ID"
    echo "node: $(hostname)"
    code_version
    echo "env_mode: $EVAL_ENV_MODE"
    echo "dataset: ${DATASET:-v2}"
    echo "args: $*"
    echo "start_utc: $(date -u +%FT%TZ)"
} > "$OUT/eval_info-$SLURM_JOB_ID.yaml"

DATASET=${DATASET:-$BASE/data/swebench_verified_v2.parquet}  # SWE-ABS: DATASET=$BASE/data/swebench_verified_abs.parquet
run_step python evaluate.py --dataset "$DATASET" --out "$OUT" --workers 4 \
    --env-mode "$EVAL_ENV_MODE" "$@"
STATUS=$?
{
    echo "end_utc: $(date -u +%FT%TZ)"
    echo "exit_code: $STATUS"
    echo "stopped_by_signal: $JOB_STOPPED"
} >> "$OUT/eval_info-$SLURM_JOB_ID.yaml"
mkdir -p "$KEEP/eval"
rsync -a "$OUT/" "$KEEP/eval/$OUT_NAME/"
exit $STATUS
