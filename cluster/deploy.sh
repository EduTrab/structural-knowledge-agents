#!/usr/bin/env bash
# Copy the job code to the cluster jobs directory (run locally, from anywhere).
# Only the files listed below are sent. A VERSION file records the git commit, whether the
# sent files differ from that commit, and a hash of their content; every job copies it into
# its run_info / perf_info / eval_info.
# Usage: cluster/deploy.sh [--dry-run]
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in ""|--dry-run) ;; *) echo "usage: $0 [--dry-run]"; exit 2 ;; esac
source cluster/remote.sh
REMOTE=$REMOTE_HOST:$CLUSTER_BASE/jobs/

FILES=(
    cluster/common.sh
    cluster/setup.slurm
    cluster/prefetch.slurm
    cluster/download.slurm
    cluster/canary_check.py
    cluster/run_arms.slurm
    cluster/part1.slurm
    cluster/eval.slurm
    cluster/abs_regrade.slurm
    cluster/arms.py
    cluster/overlay.py
    cluster/evaluate.py
    cluster/health_report.py
    cluster/part1.py
    cluster/core_parse.py
    code/nca/structure.py
    code/nca/dep_tool.py
    perf/perf.slurm
    perf/launch_e1_e3.sh
    data/selection/ids_main.txt
    data/selection/ids_pilot.txt
    data/selection/ids_reserve.txt
    data/selection/oracle_main.json
    data/selection/oracle_reserve.json
    data/selection/oracle_pilot.json
    data/selection/ids_budget.txt
    data/selection/oracle_budget.json
)

for f in "${FILES[@]}"; do
    [ -f "$f" ] || { echo "missing file: $f"; exit 1; }
    case "$f" in
        *.py) python3 -c "import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])" "$f" ;;
        *.sh|*.slurm) bash -n "$f" ;;
    esac
done

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
DIRTY="$(git status --porcelain -- "${FILES[@]}" | awk '{print $NF}' | paste -sd' ' -)"
{
    echo "commit: $(git rev-parse HEAD)"
    if [ -n "$DIRTY" ]; then echo "dirty: true"; echo "dirty_files: $DIRTY"; else echo "dirty: false"; fi
    echo "files_sha256: $(for f in "${FILES[@]}"; do shasum -a 256 "$f"; done | shasum -a 256 | cut -d' ' -f1)"
    echo "deployed_utc: $(date -u +%FT%TZ)"
} > "$STAGE/VERSION"
cat "$STAGE/VERSION"
[ -n "$DIRTY" ] && echo "warning: uncommitted changes in deployed files; commit first for exact provenance"

# rsync writes each file under a temporary name and renames it, so jobs that are already
# running keep reading the old version of a script.
rsync -av ${1:+"$1"} "${FILES[@]}" "$STAGE/VERSION" "$REMOTE"
