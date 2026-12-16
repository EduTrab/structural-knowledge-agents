#!/usr/bin/env bash
# Copy all runs and evaluations saved on the cluster (/project) into data/results/.
# Safe to re-run: rsync only transfers new or changed files and never deletes local ones.
set -euo pipefail
cd "$(dirname "$0")/.."
source cluster/remote.sh
REMOTE=$REMOTE_HOST:$CLUSTER_KEEP
mkdir -p data/results
rsync -av --exclude 'vllm-*.log' "$REMOTE/runs" "$REMOTE/eval" "$REMOTE/part1" data/results/
# performance benchmarks keep the vLLM logs (throughput, KV usage)
rsync -av "$REMOTE/perf" data/results/ 2>/dev/null || true
