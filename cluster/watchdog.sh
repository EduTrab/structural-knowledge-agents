#!/usr/bin/env bash
# Cluster-rules watchdog, run locally (e.g. every 10 min while jobs run).
# Prints one line per problem and nothing when everything is fine; exit 1 if a problem was found.
# Only safe automatic action: delete the temp directory of a job that is no longer in the queue.
#   cluster/watchdog.sh            check once
#   cluster/watchdog.sh --loop 600 check every 600 s until no job of ours is left
set -uo pipefail
cd "$(dirname "$0")/.."
source cluster/production.env

check() {
    ssh -o BatchMode=yes -o ConnectTimeout=15 bre "MAX_DAY=$MAX_GPUS_DAY MAX_NIGHT=$MAX_GPUS_NIGHT bash -s" <<'REMOTE'
B=/scratch/nca-course/$USER/nca
problems=0
say() { echo "WATCHDOG $(date -u +%H:%M) $*"; problems=$((problems + 1)); }

# 1. GPU share and job settings
h=$(date +%H); limit=$MAX_NIGHT; { [ "$h" -ge 8 ] && [ "$h" -lt 20 ]; } && limit=$MAX_DAY
gpus=$(squeue -u "$USER" -h -t R -p gpu -o '%b' | grep -c gpu)
[ "$gpus" -le "$limit" ] || say "using $gpus GPUs, policy now $limit"
squeue -u "$USER" -h -o '%i %a %l' | while read -r id acct lim; do
    [ "$acct" = nca-course ] || echo "WATCHDOG job $id runs on account $acct (must be nca-course)"
    case "$lim" in *-*|UNLIMITED) echo "WATCHDOG job $id has time limit $lim (max 4 h)";; esac
done | while read -r l; do echo "$l"; done

# 2. leftovers of finished jobs: remove
for d in "$B"/tmp/*; do
    [ -d "$d" ] || continue
    id=$(basename "$d")
    squeue -h -j "$id" 2>/dev/null | grep -q . && continue
    sz=$(du -sh "$d" 2>/dev/null | cut -f1)
    rm -rf "$d" && echo "WATCHDOG removed leftover temp dir of finished job $id ($sz)"
done

# 3. home must not grow with caches
home_new=$(find "$HOME" -newer "$B/jobs/common.sh" -type f -size +1M 2>/dev/null | grep -v "/.ssh/" | head -3)
[ -z "$home_new" ] || say "new large files in \$HOME: $home_new"

# 4. stop signals from running jobs
for log in $(squeue -u "$USER" -h -t R -o '%i' | sed "s#^#$B/jobs/logs/*-#; s#\$#.out#"); do
    [ -f "$log" ] || continue
    grep -q "CIRCUIT BREAKER" "$log" && say "circuit breaker tripped in $(basename "$log")"
    grep -q "abort:" "$log" && say "job aborted: $(grep -m1 abort: "$log")"
done
for log in $(ls -t "$B"/jobs/logs/eval-*.err 2>/dev/null | head -20); do
    grep -q "EVALUATION INCOMPLETE" "$log" && say "incomplete evaluation: $(basename "$log")"
done

# 5. storage
used=$(du -s "$B" 2>/dev/null | cut -f1)
[ "${used:-0}" -lt $((300 * 1024 * 1024)) ] || say "scratch usage above 300 GB ($((used / 1024 / 1024)) GB)"

[ "$problems" -eq 0 ]
REMOTE
}

if [ "${1:-}" = --loop ]; then
    every=${2:-600}
    while :; do
        check
        ssh -o BatchMode=yes bre 'squeue -u $USER -h | grep -q .' || { echo "WATCHDOG no jobs left, stopping"; break; }
        sleep "$every"
    done
else
    check
fi
