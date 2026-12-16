#!/bin/bash
#SBATCH --job-name=nca-prefetch
#SBATCH --account=nca-course
#SBATCH --partition=batch
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --time=03:00:00
#SBATCH --output=logs/prefetch-%j.out
#SBATCH --error=logs/prefetch-%j.err

# Usage: sbatch prefetch.slurm <ids_file> [<ids_file> ...]
# Builds one local SIF image per task, sequentially, so that agent jobs never pull from Docker Hub.
set -uo pipefail
source ./common.sh
mkdir -p "$BASE/sif"
setup_job
for f in "$@"; do
  while read -r iid; do
    [ -z "$iid" ] && continue
    sif="$(sif_path "$iid")"
    [ -s "$sif" ] && continue
    name="$(basename "$sif" _latest.sif)"
    JOB_CLEANUP_PATHS=("$sif.tmp")  # a partial image is removed if the job is cancelled
    rm -f "$sif.tmp"
    for attempt in 1 2 3; do
      if apptainer --quiet build "$sif.tmp" "docker://docker.io/swebench/$name:latest" >/dev/null 2>"$TMPDIR/err"; then
        mv "$sif.tmp" "$sif"; echo "ok $iid"; break
      fi
      echo "retry $attempt $iid: $(tail -2 "$TMPDIR/err" | tr '\n' ' ')"; rm -f "$sif.tmp"; sleep 30
    done
  done < "$f"
done
JOB_CLEANUP_PATHS=()
du -sh "$BASE/sif"
