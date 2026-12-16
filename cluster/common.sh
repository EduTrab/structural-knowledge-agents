#!/bin/bash
# Shared paths, environment and helpers for all jobs. Sourced from the jobs directory.
BASE=/scratch/nca-course/$USER/nca
KEEP=/project/nca-course/$USER/nca
MSWEA_COMMIT=bc85a45654e6348dcc6e4c5a40ad146ed0bb144d
VLLM_VERSION=0.32.0

export UV_CACHE_DIR="$BASE/.uv-cache"
export UV_PYTHON_INSTALL_DIR="$BASE/.uv-python"
export APPTAINER_CACHEDIR="$BASE/.apptainer"
# Model weights are read from /models/hub by local path; the HF cache below only
# holds the SWE-bench dataset download.
export HF_HOME="$BASE/.cache/huggingface"
export HF_DATASETS_CACHE="$HF_HOME/datasets"
export XDG_CACHE_HOME="$BASE/.cache"
export VLLM_CACHE_ROOT="$BASE/.cache/vllm"
export TRITON_CACHE_DIR="$BASE/.cache/triton"

# no telemetry from vLLM / HF; nothing written to $HOME
export VLLM_NO_USAGE_STATS=1 DO_NOT_TRACK=1 HF_HUB_DISABLE_TELEMETRY=1
export VLLM_CONFIG_ROOT="$BASE/.config/vllm"
export LITELLM_SUPPRESS_DEBUG_INFO=True
export MINISWEAGENT_LOG_LEVEL=DEBUG
export MSWEA_COST_TRACKING=ignore_errors
export MSWEA_SINGULARITY_EXECUTABLE=apptainer

module load uv/0.12.7
# nvcc for kernels that vLLM/FlashInfer compile on first use; their cache stays on scratch
module load cuda/13.2
export CUDA_HOME=/apps/cuda/13.2
export FLASHINFER_WORKSPACE_BASE="$BASE"

# ---------------------------------------------------------------- job lifecycle

# Per-job temporary directory: node-local disk when it exists and is writable,
# otherwise a job directory on scratch.
make_job_tmp() {
    local cand="/local_scratch/$USER/${SLURM_JOB_ID:-manual}"
    if mkdir -p "$cand" 2>/dev/null && [ -w "$cand" ]; then
        echo "$cand"
    else
        cand="$BASE/tmp/${SLURM_JOB_ID:-manual}"
        mkdir -p "$cand" && echo "$cand"
    fi
}

JOB_TMP=""
JOB_PIDS=()           # background processes of the job (vLLM, agent runner)
JOB_CLEANUP_PATHS=()  # extra files to delete if the job stops early
JOB_STOPPED=0         # 1 after SIGTERM/SIGINT
IN_STEP=0             # 1 while run_step waits for its command

stop_job_processes() {
    local p
    for p in ${JOB_PIDS[@]+"${JOB_PIDS[@]}"}; do kill "$p" 2>/dev/null; done
    for p in ${JOB_PIDS[@]+"${JOB_PIDS[@]}"}; do wait "$p" 2>/dev/null; done
    JOB_PIDS=()
}

job_cleanup() {
    stop_job_processes
    [ ${#JOB_CLEANUP_PATHS[@]} -gt 0 ] && rm -rf "${JOB_CLEANUP_PATHS[@]}"
    [ -n "$JOB_TMP" ] && rm -rf "$JOB_TMP"
    return 0
}

# On scancel (SIGTERM to the whole job), on Ctrl-C, and on the warning signal sent before the
# time limit (#SBATCH --signal=B:TERM@<s>): stop the job processes and delete the temporary
# files at once. If the signal arrived while run_step was waiting, the script then continues
# with its final steps (run info, health report, copy to /project); otherwise it exits.
on_signal() {
    echo "$(date -u +%T) received $1: stopping job processes, removing $JOB_TMP"
    JOB_STOPPED=1
    job_cleanup
    [ "$IN_STEP" = 1 ] || exit 143
}

# Create the job temporary directory, export it as TMPDIR, and install the traps.
# Bash does not run an EXIT trap when it is killed by an untrapped SIGTERM, hence the
# explicit TERM/INT traps.
setup_job() {
    JOB_TMP="$(make_job_tmp)"
    export TMPDIR="$JOB_TMP"
    echo "TMPDIR=$TMPDIR"
    trap job_cleanup EXIT
    trap 'on_signal SIGTERM' TERM
    trap 'on_signal SIGINT' INT
}

# run_step <command...>: run a long command in the background and wait for it, so that a
# signal is handled immediately instead of after the command ends. Returns its exit code
# (143 if the job was stopped by a signal).
run_step() {
    "$@" &
    local pid=$! status
    JOB_PIDS+=("$pid")
    IN_STEP=1
    wait "$pid"; status=$?
    IN_STEP=0
    [ "$JOB_STOPPED" = 1 ] && status=143
    return $status
}

# ---------------------------------------------------------------- provenance

# YAML lines describing the deployed code. VERSION is written by deploy.sh on the local
# side (the jobs directory is not a git checkout).
code_version() {
    local v="${SLURM_SUBMIT_DIR:-.}/VERSION"
    if [ -f "$v" ]; then sed 's/^/code_/' "$v"; else echo "code_commit: unknown"; fi
}

# ---------------------------------------------------------------- task images

sif_path() {  # local SIF image of a SWE-bench instance (built by prefetch.slurm)
    echo "$BASE/sif/sweb.eval.x86_64.$(echo "${1//__/_1776_}" | tr 'A-Z' 'a-z')_latest.sif"
}

# require_sifs <ids_file>: abort if any task lacks its local SIF image; episodes would
# otherwise pull from Docker Hub, which is rate limited.
require_sifs() {
    local iid missing=0
    while read -r iid; do
        [ -z "$iid" ] && continue
        [ -s "$(sif_path "$iid")" ] || { echo "missing SIF for $iid"; missing=$((missing + 1)); }
    done < "$1"
    if [ "$missing" -gt 0 ]; then
        echo "abort: $missing SIF images missing, run prefetch.slurm first"
        exit 2
    fi
}

# ---------------------------------------------------------------- vLLM

# Model served by vLLM: MODEL, REASONING_PARSER, TOOL_PARSER env vars (default Qwen3.8-27B);
# VLLM_EXTRA_ARGS: serving options from the model card (e.g. --tokenizer-mode mistral).
select_model() {
    HF_MODEL_NAME="${MODEL:-Qwen/Qwen3.8-27B}"
    # only an unset variable gets the default: an empty one means "no reasoning parser"
    REASONING_PARSER="${REASONING_PARSER-qwen3}"
    TOOL_PARSER="${TOOL_PARSER:-qwen3_coder}"
    # weights: the shared hub first, then our own downloads (download.slurm); refs/main exists
    # only for a complete download
    local root
    MODEL_CACHE=""
    for root in /models/hub "$BASE/models"; do
        if [ -f "$root/models--${HF_MODEL_NAME//\//--}/refs/main" ]; then
            MODEL_CACHE="$root/models--${HF_MODEL_NAME//\//--}"; break
        fi
    done
    [ -n "$MODEL_CACHE" ] || { echo "abort: $HF_MODEL_NAME not in /models/hub or $BASE/models"; exit 2; }
    MODEL_SNAPSHOT="$(cat "$MODEL_CACHE/refs/main")"
    LOCAL_MODEL_PATH="$MODEL_CACHE/snapshots/$MODEL_SNAPSHOT"
    MAX_MODEL_LEN=${MAX_MODEL_LEN:-65536}  # per model (models.tsv); 64k in every grid and oracle run
    VLLM_PORT=$((8200 + ${SLURM_JOB_ID:-0} % 500))  # from the job id: no collision on a shared node
    VLLM_API_BASE="http://localhost:$VLLM_PORT/v1"
}

# start_vllm <log_file> <max_num_seqs> [extra vllm args...]: start the server for the selected
# model and wait until it answers (at most 15 min). Returns 1 if it fails to start.
start_vllm() {
    local log=$1 seqs=$2 pid start gen=()
    shift 2
    if [ -n "${SAMPLING:-}" ]; then  # card sampling for models without their own generation_config.json
        mkdir -p "$JOB_TMP/genconfig"
        python3 -c 'import json, sys; print(json.dumps({k: float(v) if "." in v else int(v) for k, v in (x.split("=") for x in sys.argv[1].split(","))}))' \
            "$SAMPLING" > "$JOB_TMP/genconfig/generation_config.json" || return 1
        echo "generation config: $(cat "$JOB_TMP/genconfig/generation_config.json")"
        gen=(--generation-config "$JOB_TMP/genconfig")
    fi
    vllm serve "$LOCAL_MODEL_PATH" \
        --served-model-name "$HF_MODEL_NAME" \
        --port "$VLLM_PORT" \
        --max-model-len "$MAX_MODEL_LEN" \
        --max-num-seqs "$seqs" \
        ${REASONING_PARSER:+--reasoning-parser "$REASONING_PARSER"} \
        --enable-auto-tool-choice \
        --tool-call-parser "$TOOL_PARSER" \
        ${VLLM_EXTRA_ARGS:-} \
        ${gen[@]+"${gen[@]}"} \
        "$@" > "$log" 2>&1 &
    pid=$!
    JOB_PIDS+=("$pid")
    start=$(date +%s)
    until curl -fsS "$VLLM_API_BASE/models" > /dev/null 2>&1; do
        if ! kill -0 "$pid" 2>/dev/null; then echo "vLLM exited during startup"; tail -50 "$log"; return 1; fi
        if (( $(date +%s) - start >= 900 )); then echo "vLLM startup timed out"; tail -50 "$log"; return 1; fi
        sleep 5
    done
    echo "vLLM ready after $(( $(date +%s) - start )) s"
}
