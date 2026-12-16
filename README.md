# NCA project: do LLMs need code structure to repair code? (Eduardo Trabattoni)

**Part 1** measures whether LLMs understand code structure: data/control dependence and information flow
(CoRe Lite, Python) and call graphs (PyCG micro-benchmark). **Part 2** measures whether giving a coding agent
(mini-SWE-agent 2.2.8) structural information about the code it must change helps it fix real issues
(30 SWE-bench Verified tasks, 7 open models, 2 repeats). **RQ3** links the two.

The final report is [report/report.pdf](report/report.pdf) (source `report/report.tex`).
Start with [docs/findings_final.md](docs/findings_final.md) (results and the core message), then
[docs/analysis_design.md](docs/analysis_design.md) (what was fixed, what varied, hypotheses).
Every decision and its reason: [docs/decision_log.md](docs/decision_log.md).

## Arms (Part 2)

| arm | context given to the fix phase | isolates |
|---|---|---|
| A | none (plain agent) | baseline |
| L | the agent's own localization (files, functions) | localizing first |
| B | L + structure of those functions extracted by the LLM (calls, callers, writes, params) | LLM structure |
| C | L + the same structure extracted by static tools (PyCG + `ast`) | tool structure |
| O / OC / OB | gold location / + tool structure / + LLM structure | localization as moderator |

Fixed across arms: tasks, agent and prompt (except the context block), a 75-step fix budget (localization is
25 extra steps, counted as cost), 64k context, structure ≤ 8,000 characters with one renderer, no network,
the same evaluator. Robustness: SWE-ABS stricter tests, 30 reserve tasks, a second sampling setting.

Two follow-up tests after the grid (predictions written before each run, see the decision log of 13 Dec):
**thinking off** (Gemma-4-31B again with its thinking phase disabled; runs `*_gemma4_31b_nothink`) and
**step budget** (3 weaker models, arms A and O, 150 instead of 75 steps on 11 tasks; runs `budget_*_s150`).
Both are analysed by `nca.followups`, not by the grid analysis.

## Folders

| Path | Content |
|---|---|
| `report/` | Final report (LaTeX source and PDF) |
| `proposal/` | Project proposal (submitted version) |
| `docs/` | `findings_final.md` (results), `analysis_design.md` (design, hypotheses), `findings_abs.md` (SWE-ABS details), `findings_ob.md` (oracle + LLM structure), `decision_log.md`, `preflight_checklist.md` (run protocol) |
| `code/nca/` | Local package (uv, Python 3.12), see below |
| `cluster/` | Everything that ran on bre (frozen: the results were produced with this code) |
| `scripts/` | `fetch_external.sh`: downloads the external datasets (see How to replicate) |
| `perf/` | Throughput study that made the 7-model grid feasible (`perf/README.md`) |
| `data/selection/` | Frozen task sets (main 30, reserve 30, pilot 5); gold information only in `eval_only_*` |
| `data/results/` | Pulled from the cluster: `runs/`, `eval/`, `part1/`, `abs_preds/`; derived: `warehouse/`, `final/` |
| `data/manual_check/` | 25-function answer key used to choose and validate C's tools |
| `midway/`, `feedback/` | Midway report and the professors' feedback |

Not versioned: `data/ext/` (external datasets, see [How to replicate](#how-to-replicate), level 2), `data/repos/`, `.env`.

### `code/nca`

| Stage | Modules |
|---|---|
| Task selection | `select_tasks`, `exact_funcs`, `patch_metrics` |
| Structure tools (also used by `cluster/arms.py`) | `structure` (ast extractor), `dep_tool` (intra-procedural dependences); benchmarks `tools_on_pycg`, `dep_on_core`; manual answer key `manual_sheet` |
| Part 1 | `part1_score`; contamination probe `contam_score` |
| Part 2 per run | `trajectory`, `analyze_arms` (pre-registered tests per model, Holm) |
| Cross-model tables | `warehouse`, `oracle_analysis`, `overview`, `figures` |
| Follow-up tests | `followups` (thinking off, step budget) |
| Finishing | `finishing` (how episodes end, speed, where unfinished agents worked, finished-only contrasts, step-75 snapshots) |
| SWE-ABS | `swe_abs`, `abs_batch`, `abs_effects` |
| **Final analysis** | `report_data` (one table of all episodes, task features, behaviour) → `report_stats` (meta-analysis, equivalence, global null, variance decomposition, robustness, subgroups, RQ3) → `report_explore` (exchangeability, IRT, similarity, moderators, cost, behaviour, memorization, manipulation check, Part 1 items, failure classes) → `report_figures` |

## How to replicate

There are three levels. Level 1 is enough to check every number and figure in the report; levels 2 and 3
are only needed to re-run the experiments themselves.

| Level | What it does | Needs | Time |
|---|---|---|---|
| 1. Rebuild the analysis | recomputes every table, statistic and figure from the committed raw results | any laptop, [uv](https://docs.astral.sh/uv/) | ~3 min |
| 2. Fetch the external datasets | downloads CoRe, PyCG and SWE-ABS at the exact revisions used | git, curl, uv, ~400 MB | ~2 min |
| 3. Re-run the experiments | runs the models on the benchmarks again | a Slurm GPU cluster with Apptainer | ~180 GPU-hours (all of it) |

### 1. Rebuild the analysis (CPU only)

```bash
git clone https://github.com/EduTrab/structural-knowledge-agents && cd structural-knowledge-agents/code
uv run pytest -q
uv run python -m nca.warehouse && uv run python -m nca.overview
uv run python -m nca.oracle_analysis
uv run python -m nca.report_data && uv run python -m nca.report_stats && uv run python -m nca.report_explore && uv run python -m nca.report_figures
uv run python -m nca.followups
uv run python -m nca.finishing
```

`uv` installs Python 3.12 and the pinned dependencies (`code/uv.lock`) on the first run. Inputs are the raw
results in `data/results/{runs,eval,part1}` plus three small committed files: the SWE-bench Verified table
(`data/swebench_verified_v2.parquet`), the CoRe answers for the items we ran
(`data/selection/core_lite_python_truth.csv`) and the PyCG call graphs (`data/selection/pycg_micro_truth.json`).

Outputs: `data/results/warehouse/` (one table per level: episodes, arms, Part 1, follow-ups),
`data/results/final/` (`report_stats.md` and `report_explore.md` summaries, CSVs, `figures/`). The outputs
are committed too, so **`git status` after the run should show no changed files**: that is the check that
the numbers in the report are what the code produces. Which output backs which claim: `docs/findings_final.md`.

### 2. Fetch the external datasets

```bash
bash scripts/fetch_external.sh
```

Downloads into `data/ext/` (not versioned) and verifies the checksums of the files used in the study:

| Dataset | Source and revision | Goes to | Used by |
|---|---|---|---|
| CoRe (Part 1 dependence questions) | HF `lt-asset/CoRe` @ `6d2437b`, `lite.json` from GitHub `CoReBench/CoRe` @ `e9f3758` | `data/ext/core/` | `cluster/part1.py`, `nca.part1_score`, `nca.dep_on_core` |
| PyCG micro-benchmark (Part 1 call graphs) and PyCG tool (arm C) | GitHub `vitsalis/PyCG` @ `5a735f7` | `data/ext/pycg/` | `cluster/part1.py`, `nca.tools_on_pycg`, `nca.manual_sheet` |
| Structure-tool environment | PyCG 2.0.0 + Jedi 0.20.1, Python 3.14 | `data/ext/tools_env/` | `nca.tools_on_pycg` |
| SWE-ABS strengthened tests | HF `OpenAgentLab/SWE-Bench_Verified_ABS` @ `79fc07a` | `data/ext/swe_abs/` | `nca.swe_abs prepare` → `data/swebench_verified_abs.parquet` (committed) |

With the data in place, two checks re-derive Part 1 and the choice of C's tools from the raw downloads:

```bash
cd code
uv run python -m nca.part1_score ../data/results/part1/gemma4_31b_part1   # rescoring; scores.json stays identical
../data/ext/tools_env/.venv/bin/python -m nca.tools_on_pycg               # ast / PyCG / Jedi on the PyCG benchmark
```

The tool benchmark rewrites `data/results/tools_on_pycg.json`. Expect two small differences: the CodeQL entry
disappears (CodeQL was tested once, 22 Nov, and then removed from the script; its result is kept in the
committed file), and Jedi can differ in the third decimal. The PyCG and `ast` numbers are identical.

SWE-bench Verified itself comes from HF `SWE-bench/SWE-bench_Verified` and is committed as
`data/swebench_verified_v2.parquet`. Source files at the tasks' base commits are fetched from GitHub on demand
by `nca.exact_funcs` and `nca.swe_abs` and cached in `data/ext/`.

### 3. Re-run the experiments (Slurm cluster)

The study ran on USI's bre cluster (NVIDIA RTX PRO 6000, 1 GPU per job, 4-hour job limit). All experiments
together took about 180 GPU-hours (182 Slurm jobs, about 2.5 days on 3 GPUs) plus about 180 CPU core-hours for
test evaluation; one model with all four arms and 2 repeats took between 3 and 16 GPU-hours (larger models are not always slower: throughput depends on how many agents a model can serve at once).

On bre the scripts work for any account in the course allocation: they need an ssh host alias `bre` and
take the cluster user name from that login (`cluster/remote.sh`; override with `REMOTE_HOST=...` or
`CLUSTER_USER=...`). On another cluster, also change the work and result folders (`BASE`, `KEEP`) and the
model folder (`/models/hub`) in `cluster/common.sh` and in `cluster/remote.sh`, and `--account` /
`--partition` in the `cluster/*.slurm` headers.

Then, per model:

1. Once: `cluster/deploy.sh` copies the job scripts to the cluster; `sbatch setup.slurm` there builds the
   environment (vLLM 0.32, mini-SWE-agent 2.2.8) and `sbatch prefetch.slurm data/selection/ids_main.txt`
   builds the SWE-bench evaluation images as Apptainer files. Copy the datasets (after level 2), with
   `$BASE` as set in `cluster/common.sh`:
   ```bash
   rsync data/swebench_verified_v2.parquet <host>:$BASE/data/
   rsync -a data/ext/core/ <host>:$BASE/data/core/
   rsync -a data/ext/pycg/micro-benchmark/snippets/ <host>:$BASE/data/pycg/snippets/
   ```
2. Add the model to `cluster/models.tsv`; `cluster/pipeline.sh download <model_id>` fetches the weights
   pinned to a revision if they are not on the cluster.
3. `cluster/pipeline.sh check <model_id>`: the gate lists what is missing; nothing is submitted.
4. `cluster/pipeline.sh canary <model_id>`, then `cluster/pipeline.sh run <model_id> [repeats]`: Part 1,
   Part 2 (all arms) and the evaluations. Every submission is written to `data/results/ledger.tsv`;
   `cluster/orchestrate.py` chains models, canaries and the oracle stage.
5. `cluster/pull_results.sh`, then level 1.

All settings (step budget, context length, sampling, worker count) are in `cluster/production.env` and
`cluster/models.tsv`; `docs/preflight_checklist.md` is the protocol followed before every large launch, and
`docs/decision_log.md` records why each setting has its value. Validation runs (smoke, pilot, set-aside runs
with a date suffix) are not versioned; their outcomes are in the decision log.
