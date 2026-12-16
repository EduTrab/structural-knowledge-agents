#!/usr/bin/env bash
# One entry point for the whole experiment, run locally.
#
#   cluster/pipeline.sh check  <model_id> [ids_file]          gate only: refuses if anything is missing
#   cluster/pipeline.sh smoke  <model_id>                     5 pilot tasks, all arms, 1 repeat + evaluation (required once per model)
#   cluster/pipeline.sh run    <model_id> [repeats] [ids_file] gate (incl. passed smoke) -> deploy -> Part 1, Part 2, evaluation
#     env: RUN_NAME (default main_<model>), PART1_RUN (default <model>_part1; "skip" = no Part 1),
#          ARMS (default A,L,B,C; e.g. ARMS=C2 adds C2 to a finished run with the same RUN_NAME)
#     Every arms job gets a chained resume job (the course limits jobs to 4 h); the evaluation
#     of a repeat starts after its resume, so each repeat is evaluated once, complete.
#   New models (weights downloaded to our scratch, one model at a time; a canary replaces the smoke run):
#   cluster/pipeline.sh download <model_id>                   CPU job: weights -> \$BASE/models, pinned to a commit
#   cluster/pipeline.sh canary   <model_id>                   repeat 1 of main_<model> on one GPU, nothing else
#   cluster/pipeline.sh watch    <model_id>                   canary check of the live repeat 1: PASS / FAIL / WAIT
#   cluster/pipeline.sh inspect  <model_id>                   content check of all repeats and Part 1 (any time)
#   cluster/pipeline.sh release  <model_id>                   after PASS: repeats 2..MODEL_REPEATS and Part 1
#   cluster/pipeline.sh repeat   <model_id> <r>               after PASS: one more repeat on one GPU
#   cluster/pipeline.sh part1    <model_id>                   after PASS: Part 1 on one GPU (resumes finished items)
#   cluster/pipeline.sh reset    <model_id> <reason>          set the model's run aside (renamed, kept); new canary next
#   Oracle runs (arms O/OC, upper bound of localization): SET=oracle ARMS=O,OC with canary / watch / repeat
#   cluster/pipeline.sh delete   <model_id>                   remove downloaded weights once all evaluations exist
#   cluster/pipeline.sh contam <model_id>                     contamination probe of Part 2 (issue text only -> files)
#   cluster/pipeline.sh status                                 jobs, health reports, rule checks
#   cluster/pipeline.sh pull                                   results -> warehouse -> figures
#
# Models: cluster/models.tsv. Runtime settings: cluster/production.env (only validated values).
# Every submission is appended to data/results/ledger.tsv (provenance).
set -euo pipefail
cd "$(dirname "$0")/.."
source cluster/remote.sh
JOBS=$CLUSTER_BASE/jobs
AGENT_CODE="cluster/arms.py cluster/overlay.py cluster/run_arms.slurm cluster/common.sh code/nca/structure.py code/nca/dep_tool.py"  # a change here needs a new smoke run
source cluster/production.env

die() { echo "GATE FAILED: $*" >&2; exit 1; }
ok() { echo "  ok  $*"; }
rsh() { ssh -o BatchMode=yes -o ConnectTimeout=15 "$REMOTE_HOST" "$@"; }
BASE_REMOTE=$CLUSTER_BASE
model_dir() { echo "models--${1//\//--}"; }  # HF cache directory name of a repo

model_field() {  # model_field <id> <column 1-based>
    awk -F'\t' -v id="$1" -v c="$2" '$1 == id {print $c}' cluster/models.tsv
}

model_env() {  # environment of every job of a model (registry + validated settings)
    local model=$1 hf rp tp to temp extra
    hf=$(model_field "$model" 2); rp=$(model_field "$model" 3); tp=$(model_field "$model" 4); to=$(model_field "$model" 9)
    temp=$(model_field "$model" 10); extra=$(model_field "$model" 11); samp=$(model_field "$model" 12); eff=$(model_field "$model" 14); steps=$(model_field "$model" 15); mlen=$(model_field "$model" 16)
    [ "$samp" = - ] && samp=""
    [ "$rp" = - ] && rp=""
    [ "$to" = - ] && to=""
    [ "$extra" = - ] && extra=""
    # sampling and serving as recommended on each model card (Eduardo, 2 Dec); top_p/top_k come from
    # the model's generation_config.json, which vLLM applies by default
    echo "MODEL=$hf REASONING_PARSER=$rp TOOL_PARSER=$tp MODEL_TIMEOUT=$to TEMPERATURE=${temp:-1.0} VLLM_EXTRA_ARGS='$extra' SAMPLING=$samp REASONING_EFFORT=${eff:-medium} STEP_LIMIT=${steps:-75} MAX_MODEL_LEN=${mlen:-65536} ENV_MODE=$ENV_MODE ORDER=$ORDER SPAN_MODE=$SPAN_MODE MAX_NUM_SEQS=$MAX_NUM_SEQS EVAL_ENV_MODE=$EVAL_ENV_MODE"
}

smoke_passed() {  # the model's smoke run exists, finished cleanly, used the tools correctly, and was evaluated
    local model=$1
    rsh "python3 - <<'PY'
import json, glob, sys
h = sorted(glob.glob('$CLUSTER_BASE/runs/smoke_${model}/health-*.json'))
ev = glob.glob('$CLUSTER_BASE/eval/smoke_${model}_*/summary.json')
if not h or not ev: print('no smoke run or evaluation yet'); sys.exit(1)
r = json.load(open(h[-1])); s = [json.load(open(e)) for e in ev]
problems = []
if not r.get('ok'): problems.append('health not ok')
if r.get('format_errors', 0) > 5: problems.append(f\"{r['format_errors']} tool-call format errors (parser?)\")
if any(x['errors'] for x in s): problems.append('evaluation errors')
if sum(x['resolved'] for x in s) == 0: problems.append('nothing resolved in the smoke run')
ctx = [json.load(open(f)) for f in glob.glob('$CLUSTER_BASE/runs/smoke_${model}/loc/r1/*/contexts.json')]
given = sum(bool(c.get('structure_given')) for c in ctx)
if ctx and given * 2 < len(ctx): problems.append(f'structure delivered in only {given}/{len(ctx)} localizations')
print('; '.join(problems) or 'ok'); sys.exit(1 if problems else 0)
PY"
}

gate() {
    local model=$1 ids=${2:-data/selection/ids_main.txt} gpus_needed=${3:-1}
    echo "== gate for $model"
    # 1. provenance: deployed code must be committed
    [ -z "$(git status --porcelain -- cluster code/nca/structure.py code/nca/dep_tool.py perf/perf.slurm data/selection)" ] \
        || die "uncommitted changes in deployed code (commit first)"
    ok "code committed ($(git rev-parse --short HEAD))"
    # 2. model registered, available, on the cluster
    local hf status
    hf=$(model_field "$model" 2); status=$(model_field "$model" 5)
    [ -n "$hf" ] || die "model '$model' not in cluster/models.tsv"
    case "$status" in available|downloadable) ;; *) die "model '$model' has status '$status'" ;; esac
    if [ "${SKIP_MODEL_CHECK:-0}" != 1 ]; then
        rsh "test -f /models/hub/$(model_dir "$hf")/refs/main || test -f $BASE_REMOTE/models/$(model_dir "$hf")/refs/main" \
            || die "$hf not in /models/hub nor downloaded (run: pipeline.sh download $model)"
        ok "model $hf available"
    fi
    if [ "${CANARY_CHECK:-0}" = 1 ]; then
        canary_passed "$model" || die "canary of $model has not passed (pipeline.sh watch $model)"
        local canary_commit
        canary_commit=$(rsh "ls -t $BASE_REMOTE/runs/${RUNSET}_$model/run_info-*.yaml | tail -1 | xargs grep -h '^code_commit:' | cut -d' ' -f2")
        [ -n "$canary_commit" ] || die "canary run of $model has no code_commit"
        if [ "${ALLOW_CODE_CHANGE:-0}" = 1 ]; then
            # only to resume an existing run after a change that leaves its arms untouched; arms.py still
            # refuses to mix agent configurations (config fingerprint), so a real change cannot slip in
            echo "  WARN agent code changed since the canary ($canary_commit): allowed by ALLOW_CODE_CHANGE=1"
        else
            git diff --quiet "$canary_commit" HEAD -- $AGENT_CODE \
                || die "agent code changed since the canary ($canary_commit): start a new canary under a new RUN_NAME"
        fi
        ok "canary passed with the current agent code ($canary_commit)"
    elif [ "${SKIP_SMOKE_CHECK:-0}" != 1 ]; then
        smoke_passed "$model" || die "smoke test of $model not passed (run: pipeline.sh smoke $model)"
        # the smoke must have run the agent code we are about to deploy
        local smoke_commit
        smoke_commit=$(rsh "ls -t $CLUSTER_BASE/runs/smoke_$model/run_info-*.yaml | head -1 | xargs grep -h '^code_commit:' | cut -d' ' -f2")
        [ -n "$smoke_commit" ] || die "smoke run of $model has no code_commit"
        git diff --quiet "$smoke_commit" HEAD -- $AGENT_CODE \
            || die "agent code changed since the smoke run ($smoke_commit): run pipeline.sh smoke $model again"
        ok "smoke test passed with the current agent code ($smoke_commit)"
    fi
    # 3. validated settings only
    [ "$ENV_MODE" = sandbox ] || [ "$VALIDATED_OVERLAY_AGENT" = yes ] || die "ENV_MODE=overlay not validated"
    [ "$EVAL_ENV_MODE" = sandbox ] || [ "$VALIDATED_OVERLAY_EVAL" = yes ] || die "EVAL_ENV_MODE=overlay not validated"
    ok "settings validated (env=$ENV_MODE eval=$EVAL_ENV_MODE workers=$WORKERS order=$ORDER)"
    # 4. every task image present (no Docker Hub at run time)
    local missing
    missing=$(rsh "cd $JOBS && source ./common.sh >/dev/null 2>&1; n=0; while read -r i; do [ -z \"\$i\" ] && continue; [ -s \"\$(sif_path \$i)\" ] || n=\$((n+1)); done < $(basename "$ids"); echo \$n")
    [ "$missing" = 0 ] || die "$missing task images (SIF) missing: run prefetch.slurm first"
    ok "all task images present"
    # 5. cluster rules: GPU share, leftovers, free space
    local hour used limit
    hour=$(date +%H); limit=$MAX_GPUS_NIGHT; { [ "$hour" -ge 8 ] && [ "$hour" -lt 20 ]; } && limit=$MAX_GPUS_DAY
    limit=${GPU_LIMIT:-$limit}  # the orchestrator raises it to 4 after midnight when the course GPUs are free
    # GPUs that can run now: running jobs and pending jobs not waiting for another job (chained
    # resume jobs only start when their job ends, so they never add to the share)
    used=$(rsh "squeue -u \$USER -h -t R,PD -p gpu -o '%b %r' | grep gpu | grep -vc Dependency || true")
    [ $((used + gpus_needed)) -le "$limit" ] || die "would use $((used + gpus_needed)) GPUs, limit now $limit"
    ok "GPU share: $used running/startable + $gpus_needed new <= $limit"
    local course
    course=$(rsh "squeue -A nca-course -h -t R -p gpu -o '%b' | grep -c gpu || true")
    echo "  info course GPUs running now: $course of 4 (jobs beyond the free ones wait in the queue)"
    local leftovers
    leftovers=$(rsh "cd $CLUSTER_BASE/tmp 2>/dev/null && for d in *; do [ -d \"\$d\" ] || continue; squeue -h -j \"\$d\" 2>/dev/null | grep -q . || echo \$d; done | wc -l")
    [ "$leftovers" = 0 ] || die "$leftovers temp dirs of finished jobs in \$BASE/tmp (run: pipeline.sh status)"
    ok "no leftover temp dirs"
    local free_tb
    free_tb=$(rsh "df -P /scratch | awk 'NR==2 {print int(\$4/1024/1024/1024)}'")
    [ "$free_tb" -ge 1 ] || die "less than 1 TB free on /scratch"
    ok "/scratch free: ${free_tb} TB"
}

submit() {  # submit <model> <first_repeat> <last_repeat> <ids_file>
    local model=$1 first=$2 last=$3 ids=$4
    local env run WORKERS=$WORKERS w
    w=$(model_field "$model" 13); [ -n "$w" ] && [ "$w" != - ] && WORKERS=$w  # per model: KV memory
    run="${RUN_NAME:-main_${model}}"  # a new name for a new design: arms.py refuses to mix configurations
    env=$(model_env "$model")
    echo "== submitting $run (repeats $first..$last)"
    rsh "cd $JOBS && set -e
        if [ \"${PART1_RUN:-}\" != skip ]; then
            P=\$(env $env sbatch --parsable part1.slurm ${PART1_RUN:-${model}_part1} 0)
            echo \"part1 \$P\"
        fi
        for r in \$(seq $first $last); do
            J=\$(env $env sbatch --parsable run_arms.slurm $run $(basename "$ids") ${ARMS:-A,L,B,C} 1 \$r $WORKERS)
            R=\$(env $env sbatch --parsable --dependency=afterany:\$J run_arms.slurm $run $(basename "$ids") ${ARMS:-A,L,B,C} 1 \$r $WORKERS)
            echo \"arms r\$r \$J\"
            echo \"resume r\$r \$R\"
            for a in $(echo ${ARMS:-A,L,B,C} | tr , " "); do
                E=\$(env $env sbatch --parsable --dependency=afterany:\$R eval.slurm ${run}_\${a}_r\$r --preds $CLUSTER_BASE/runs/$run/\$a/r\$r/preds.json)
                echo \"eval \$a r\$r \$E\"
            done
        done" | tee /dev/stderr | awk -v m="$([ "$RUNSET" = main ] && echo "$model" || echo "$RUNSET:$model")" -v c="$(git rev-parse --short HEAD)" -v d="$(date -u +%FT%TZ)" \
        'BEGIN{OFS="\t"} {print d, c, m, $1, $2, $3}' >> data/results/ledger.tsv
}

smoke() {
    local model=$1 env
    env=$(model_env "$model")
    # move an earlier smoke run aside, otherwise arms.py would resume its finished episodes
    rsh "set -e; ts=\$(date +%Y%m%dT%H%M%S); cd $CLUSTER_BASE
        if [ -d runs/smoke_$model ]; then mv runs/smoke_$model runs/smoke_$model.prev-\$ts; fi
        for d in eval/smoke_${model}_*; do [ -d \"\$d\" ] && mv \"\$d\" \"\$d.prev-\$ts\"; done; true"
    rsh "cd $JOBS && set -e
        J=\$(env $env sbatch --parsable --time=01:00:00 run_arms.slurm smoke_$model ids_pilot.txt ${ARMS:-A,L,B,C} 1 1 $WORKERS)
        echo \"smoke \$J\"
        for a in $(echo ${ARMS:-A,L,B,C} | tr , " "); do
            env $env sbatch --parsable --dependency=afterany:\$J eval.slurm smoke_${model}_\${a} --preds $CLUSTER_BASE/runs/smoke_$model/\$a/r1/preds.json
        done" | tee -a /dev/stderr | awk -v m="$model" -v c="$(git rev-parse --short HEAD)" -v d="$(date -u +%FT%TZ)" 'BEGIN{OFS="\t"} {print d, c, m, "smoke", $0}' >> data/results/ledger.tsv
}

RUNSET=${SET:-main}  # IDS: task list for canary/repeat (default ids_main.txt; reserve runs: data/selection/ids_reserve.txt); run prefix: main_<model> (A/L/B/C) or oracle_<model> (SET=oracle ARMS=O,OC)
canary_passed() {  # also checks content: reasoning (if the model has a parser), diffs, Part 1 answers
    local flags=""
    case "$(model_field "$1" 3)" in -|gemma4) ;; *) flags="--reasoning" ;; esac  # Gemma: thinking off by default
    rsh "p=$BASE_REMOTE/part1/${1}_part1; python3 $JOBS/canary_check.py --out $BASE_REMOTE/runs/${RUNSET}_$1 --repeat 1 $flags \$([ $RUNSET = main ] && test -d \$p && echo --part1 \$p)"
}
watch_all() {  # content check of every repeat of a running model
    local flags="" r
    case "$(model_field "$1" 3)" in -|gemma4) ;; *) flags="--reasoning" ;; esac  # Gemma: thinking off by default
    for r in $(seq 1 "$MODEL_REPEATS"); do
        rsh "test -d $BASE_REMOTE/runs/main_$1/A/r$r && python3 $JOBS/canary_check.py --out $BASE_REMOTE/runs/main_$1 --repeat $r $flags" || true
    done
    rsh "p=$BASE_REMOTE/part1/${1}_part1; test -d \$p && python3 $JOBS/canary_check.py --out $BASE_REMOTE/runs/main_$1 --repeat 1 --part1 \$p | grep part1" || true
}

download() {
    local model=$1 hf
    hf=$(model_field "$model" 2)
    local fmt=""
    case "$(model_field "$model" 11)" in *"load-format mistral"*) fmt=mistral ;; esac  # native Mistral weights
    rsh "cd $JOBS && J=\$(sbatch --parsable download.slurm $hf '' $fmt) && echo \"download \$J\"" | tee /dev/stderr \
        | awk -v m="$model" -v c="$(git rev-parse --short HEAD)" -v d="$(date -u +%FT%TZ)" 'BEGIN{OFS="\t"} {print d, c, m, $1, $2}' >> data/results/ledger.tsv
}

delete_model() {  # only our own downloads; only once every evaluation of the model's run exists
    local model=$1 hf dir r a missing=0
    hf=$(model_field "$model" 2); dir=$BASE_REMOTE/models/$(model_dir "$hf")
    rsh "test -d $dir" || die "$dir does not exist"
    for r in $(seq 1 "$MODEL_REPEATS"); do for a in A L B C; do
        rsh "test -f $CLUSTER_KEEP/eval/main_${model}_${a}_r$r/summary.json" || { echo "  missing evaluation main_${model}_${a}_r$r"; missing=1; }
    done; done
    rsh "test -d $CLUSTER_KEEP/part1/${model}_part1" || { echo "  missing Part 1 results"; missing=1; }
    [ "$missing" = 0 ] || die "results incomplete: weights kept"
    rsh "cat $dir/download_info.yaml; du -sh $dir; rm -rf $dir && echo deleted $dir"
    echo -e "$(date -u +%FT%TZ)\t$(git rev-parse --short HEAD)\t$model\tdelete\t$dir" >> data/results/ledger.tsv
}

contam() {  # Part 1 runner with the contamination bench only; one GPU, about 15 min
    local model=$1 env
    env=$(model_env "$model")
    rsh "cd $JOBS && set -e
        P=\$(env $env BENCH=contam sbatch --parsable --time=01:00:00 part1.slurm ${model}_contam 0)
        echo \"contam \$P\"" | tee /dev/stderr | awk -v m="$model" -v c="$(git rev-parse --short HEAD)" -v d="$(date -u +%FT%TZ)" \
        'BEGIN{OFS="\t"} {print d, c, m, $1, $2}' >> data/results/ledger.tsv
}

status() {
    rsh 'squeue -u $USER -o "%.8i %.12j %.8T %.10M %.10l %.6D %b %R"
         echo "-- health reports (last 5)"; ls -t /scratch/nca-course/$USER/nca/runs/*/health-*.json 2>/dev/null | head -5 | xargs -r -n1 sh -c "echo \$0; head -c 400 \$0; echo"
         echo "-- storage"; du -sh /scratch/nca-course/$USER/nca 2>/dev/null; du -sh /scratch/nca-course/$USER/nca/tmp 2>/dev/null
         echo "-- leftover temp dirs (finished jobs)"; cd /scratch/nca-course/$USER/nca/tmp 2>/dev/null && for d in *; do [ -d "$d" ] || continue; squeue -h -j "$d" 2>/dev/null | grep -q . || echo "  $d $(du -sh $d | cut -f1)"; done'
}

pull() {
    cluster/pull_results.sh > /dev/null
    for d in data/results/part1/*_part1; do  # score every Part 1 run (labels read only here)
        [ -f "$d/core_lite_python.jsonl" ] && (cd code && uv run python -m nca.part1_score "../$d" > /dev/null)
    done
    for d in data/results/part1/*_contam; do  # contamination probe (gold files read only here)
        [ -f "$d/contam_files.jsonl" ] && (cd code && uv run python -m nca.contam_score "$(basename "$d")" > /dev/null)
    done
    (cd code && uv run python -m nca.warehouse && uv run python -m nca.figures)
}

case "${1:-}" in
    check)  gate "${2:?model}" "${3:-data/selection/ids_main.txt}" ;;
    smoke)  m=${2:?model}; SKIP_SMOKE_CHECK=1 gate "$m" data/selection/ids_pilot.txt 1; cluster/deploy.sh; smoke "$m" ;;
    run)    m=${2:?model}; reps=${3:-$REPEATS_DEFAULT}; ids=${4:-data/selection/ids_main.txt}
            gate "$m" "$ids" $((reps + $([ "${PART1_RUN:-}" = skip ] && echo 0 || echo 1)))
            cluster/deploy.sh
            submit "$m" 1 "$reps" "$ids" ;;
    download) m=${2:?model}; cluster/deploy.sh > /dev/null; download "$m" ;;
    canary) m=${2:?model}; RUN_NAME=${RUNSET}_$m PART1_RUN=skip SKIP_SMOKE_CHECK=1 gate "$m" ${IDS:-data/selection/ids_main.txt} 1
            rsh "test ! -d $BASE_REMOTE/runs/${RUNSET}_$m" || die "runs/${RUNSET}_$m exists already (canary started before?)"
            cluster/deploy.sh; RUN_NAME=${RUNSET}_$m PART1_RUN=skip submit "$m" 1 1 ${IDS:-data/selection/ids_main.txt} ;;
    watch)  canary_passed "${2:?model}" ;;
    inspect) watch_all "${2:?model}" ;;
    release) m=${2:?model}; CANARY_CHECK=1 gate "$m" data/selection/ids_main.txt "$MODEL_REPEATS"
            cluster/deploy.sh; RUN_NAME=main_$m submit "$m" 2 "$MODEL_REPEATS" data/selection/ids_main.txt ;;
    delete) delete_model "${2:?model}" ;;
    reset)  m=${2:?model}; why=${3:?reason}  # set a model's run aside (kept, renamed) so it can start again
            [ -z "$(rsh "squeue -u \$USER -h -o %j" | grep -v -E 'nca-download')" ] || echo "  note: jobs are queued; cancel this model's jobs first"
            rsh "ts=\$(date +%Y%m%dT%H%M%S); for root in $BASE_REMOTE $CLUSTER_KEEP; do
                    for d in \$root/runs/main_$m \$root/part1/${m}_part1 \$root/eval/main_${m}_?_r[0-9] \$root/eval/main_${m}_C2_r[0-9]; do
                        [ -e \"\$d\" ] && mv \"\$d\" \"\$d.$why-\$ts\" && echo \"moved \$d\"; done; done; true"
            ts=$(date +%Y%m%dT%H%M%S)  # local copies too, so a later pull never merges two runs
            for d in data/results/runs/main_$m data/results/part1/${m}_part1 data/results/eval/main_${m}_?_r[0-9] data/results/eval/main_${m}_C2_r[0-9]; do
                [ -e "$d" ] && mv "$d" "$d.$why-$ts" && echo "moved local $d"; done
            for f in data/results/orchestrator/$m.analysis.txt data/results/orchestrator/$m.inspect.txt; do [ -e "$f" ] && mv "$f" "$f.$why-$ts"; done
            rm -f data/results/orchestrator/$m.passed data/results/orchestrator/$m.skipped data/results/orchestrator/$m.finalized
            echo -e "$(date -u +%FT%TZ)\t$(git rev-parse --short HEAD)\t$m\treset\t$why" >> data/results/ledger.tsv ;;
    repeat) m=${2:?model}; r=${3:?repeat}; CANARY_CHECK=1 gate "$m" ${IDS:-data/selection/ids_main.txt} 1  # one more repeat, one GPU
            cluster/deploy.sh > /dev/null; RUN_NAME=${RUNSET}_$m PART1_RUN=skip submit "$m" "$r" "$r" ${IDS:-data/selection/ids_main.txt} ;;
    part1)  m=${2:?model}; CANARY_CHECK=1 gate "$m" data/selection/ids_main.txt 1  # Part 1 alone (it resumes finished items)
            cluster/deploy.sh > /dev/null
            rsh "cd $JOBS && P=\$(env $(model_env "$m") sbatch --parsable part1.slurm ${m}_part1 0) && echo \"part1 \$P\"" | tee /dev/stderr \
                | awk -v m="$m" -v c="$(git rev-parse --short HEAD)" -v d="$(date -u +%FT%TZ)" 'BEGIN{OFS="\t"} {print d, c, m, $1, $2}' >> data/results/ledger.tsv ;;
    contam) m=${2:?model}; SKIP_SMOKE_CHECK=1 gate "$m" data/selection/ids_main.txt 1; cluster/deploy.sh; contam "$m" ;;
    status) status ;;
    pull)   pull ;;
    *) sed -n '2,20p' "$0"; exit 2 ;;
esac
