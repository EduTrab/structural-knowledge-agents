#!/bin/bash
#SBATCH --job-name=nca-download
#SBATCH --account=nca-course
#SBATCH --partition=batch
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --time=03:00:00
#SBATCH --output=logs/download-%j.out
#SBATCH --error=logs/download-%j.err

# Usage: sbatch download.slurm <hf_repo> [revision] [mistral]
#   mistral: also fetch Mistral's native format (consolidated*.safetensors, params.json), needed by
#   --config-format/--load-format mistral as the model card recommends
# Downloads the weights of one model into $BASE/models (Hugging Face cache layout), pinned to
# a commit: the given revision, or the current head of the repository, resolved once here.
# refs/main is written with that commit, so select_model (common.sh) and run_info see the same
# snapshot as for the models in /models/hub. Duplicate weight formats are skipped
# (consolidated*.safetensors of the Mistral repositories, original/ of gpt-oss).
# no set -e: the EXIT trap of common.sh waits on finished processes, which returns non-zero
set -uo pipefail
source ./common.sh
REPO=${1:?hf repo, e.g. Qwen/Qwen3.5-9B}
REV=${2:-}
FORMAT=${3:-}
ROOT="$BASE/models"
CACHE="$ROOT/models--${REPO//\//--}"
mkdir -p "$ROOT"
setup_job
source "$BASE/.venv/bin/activate"

if [ -z "$REV" ]; then
    REV=$(python -c "import sys, huggingface_hub as h; print(h.HfApi().model_info(sys.argv[1]).sha)" "$REPO")
fi
[ -n "$REV" ] || { echo "could not resolve the revision of $REPO"; exit 1; }
echo "repo: $REPO"
echo "revision: $REV"
# refs/main is written last, after the checks: until then the gate and select_model treat the
# model as absent, so a failed or cancelled download can never be served half-complete.
T0=$(date +%s)
run_step hf download "$REPO" --revision "$REV" --cache-dir "$ROOT" \
    --exclude 'original/*' $([ "$FORMAT" = mistral ] || echo "--exclude consolidated*") > "$TMPDIR/hf.log" 2>&1 || { tail -30 "$TMPDIR/hf.log"; exit 1; }

SNAP="$CACHE/snapshots/$REV"
[ -f "$SNAP/config.json" ] || { echo "no config.json in $SNAP"; exit 1; }
n=$(ls "$SNAP" | grep -c '\.safetensors$' || true)
[ "$n" -gt 0 ] || { echo "no safetensors weights in $SNAP"; exit 1; }
mkdir -p "$CACHE/refs"
printf '%s' "$REV" > "$CACHE/refs/main"
{
    echo "repo: $REPO"
    echo "revision: $REV"
    echo "job_id: $SLURM_JOB_ID"
    echo "downloaded_utc: $(date -u +%FT%TZ)"
    echo "seconds: $(( $(date +%s) - T0 ))"
    echo "safetensors_files: $n"
    echo "size: $(du -shL "$SNAP" | cut -f1)"
} | tee "$CACHE/download_info.yaml"
