#!/bin/bash
#SBATCH --job-name=nca-abs
#SBATCH --account=nca-course
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=8
#SBATCH --time=03:00:00
#SBATCH --signal=B:TERM@120
#SBATCH --output=logs/abs-%j.out

# SWE-ABS re-grading of filtered preds (originally resolved instances only).
# Usage: sbatch abs_regrade.slurm <manifest.tsv>   (lines: out_name <TAB> preds file in $BASE/abs_preds <TAB> n)
set -uo pipefail
source ./common.sh
MANIFEST=${1:?manifest}
setup_job
source "$BASE/.venv/bin/activate"
DATASET=$BASE/data/swebench_verified_abs.parquet
STATUS=0
while IFS=$'\t' read -r name preds n; do
    [ -n "$name" ] || continue
    OUT="$BASE/eval/$name"
    [ -f "$OUT/summary.json" ] && { echo "skip $name (done)"; continue; }
    mkdir -p "$OUT"
    { echo "job_id: $SLURM_JOB_ID"; echo "node: $(hostname)"; code_version
      echo "dataset: $DATASET"; echo "preds: $preds ($n)"; echo "start_utc: $(date -u +%FT%TZ)"; } > "$OUT/eval_info-$SLURM_JOB_ID.yaml"
    run_step python evaluate.py --dataset "$DATASET" --out "$OUT" --workers 4 --env-mode overlay \
        --preds "$BASE/abs_preds/$preds" || STATUS=1
    echo "end_utc: $(date -u +%FT%TZ)" >> "$OUT/eval_info-$SLURM_JOB_ID.yaml"
    mkdir -p "$KEEP/eval"; rsync -a "$OUT/" "$KEEP/eval/$name/"
    [ "$JOB_STOPPED" = "1" ] && break
done < "$MANIFEST"
exit $STATUS
