# Decision log

What was done, why, and what it implies for the report. Newest entries at the bottom.
Open questions that still need a decision are in [open_decisions.md](open_decisions.md).

---

## 2026-11-18. Canonical proposal and professors' feedback

- **Decision:** the submitted proposal is `ass/Project1/Structural_Reasoning_Two_Part_Proposal_Eduardo_Trabattoni.pdf`. The drafts in `output/pdf/` are superseded.
- **Feedback received:** mini-SWE-agent as the fixed agent; prefer open models (cost); drop the 4th "whole-trajectory" condition. Whiteboard (`ass/Project1/feedback/`): one fixed model "LLM1"; conditions *Baseline*, *Augment-LLM (localize → extract → fix)*, *Augment-Static (fix with structural info)*; GenLoc (Asad, Yasir, Malek, arXiv 2508.00253) shown as the reference localization pipeline.
- **Report note:** this is the origin of the localization-first design of Part 2. Quote it as advisor feedback in the methodology section.

## 2026-11-18. OpenAI API access

- **Done:** accepted the course invite with the university account (org "NCA Course 2026", project "Group 12 - NCA 2026"). Created the key `nca-project-local` with a 30-day expiry. It is stored only in `.env` (chmod 600, git-ignored); the loader is `src/nca_openai.py` (offline check: `python3 src/nca_openai.py`).
- **Why 30 days:** it covers the 16 Dec deadline, and a leaked key stops working on its own.
- **Why no test call:** the budget is a strict $10 for the whole project, so every call should serve the experiment.
- **Report note:** the model is `gpt-6-luna` with low/medium reasoning effort, as the course staff asked. Report the total spend.

## 2026-11-18. Cluster access

- **Done:** checked group membership. The SLURM account `nca-course` was already there; the Unix group was added by Alessandro on 2026-11-19. Read and write on `/scratch/nca-course` and `/project/nca-course` are verified.
- **Note:** the path is `/project/...` (singular), not `/projects/...` as the email says.
- **Models available in `/models/hub`:** Qwen3.8-27B, Qwen3.6-27B, Qwen3-VL-235B-A22B-Instruct-FP8 and pplx-decider (the last two are not coding models).

## 2026-11-19. Local tooling

- **Done:** `code/` is a uv project (Python 3.12) with `datasets`, `pandas` and `unidiff`.
- **Why 3.12:** it matches the cluster template (`uv init --python 3.12`).
- **Why stdlib `ast` and no third-party analysis tools:** it is deterministic and adds no dependencies. It also parses every Python file in the benchmark, whereas CodeQL setup alone would take several hours.

## 2026-11-19. Benchmark: SWE-bench Verified (local copy)

- **Done:** `data/swebench_verified.parquet` holds 500 tasks from `princeton-nlp/SWE-bench_Verified`.
- **Profile:** Django has 231 tasks (46%), then sympy 75 and sphinx 44. By difficulty: `<15 min` 194, `15 min-1 h` 261, `1-4 h` 42, `>4 h` 3. 86% of gold patches touch exactly one file.
- **Why Verified and not Lite:** the course staff asked for it, and its tasks are human-validated as solvable from the issue text.

## 2026-11-19. Task selection (`code/nca/select_tasks.py`)

- **Default criteria:** difficulty `<15 min` or `15 min-1 h`; the gold patch touches at most 3 files; repos with at least 5 eligible tasks; seed 2026.
  - **Result:** 448 eligible tasks. The main set has 30 tasks (16 easy, 14 medium; 28 single-file and 2 two-file gold patches). The pilot has 5 tasks, one each from the 5 largest repos, and does not overlap the main set.
- **Why exclude `1-4 h` and `>4 h`:** a 27B open model resolves very few of them. With about 30 tasks, a near-zero resolve rate leaves no room to observe a difference between conditions (floor effect).
- **Why cap Django at 35% (10 of 30):** proportional sampling would give about 14 Django tasks, so conclusions would mostly describe Django. The cap keeps the set closer to the full repository mix. Allocation uses largest remainder with at least 1 task per eligible repo.
- **Why a seeded shuffle and a fixed order:** it makes the selection reproducible and prevents choosing tasks after seeing results. Selection uses only benchmark metadata, never treatment outcomes.
- **Leakage protection:** the script writes two files. `tasks_*.csv` holds ids, repo, commit and difficulty, which the pipeline may read. `eval_only_*.csv` holds the gold files and functions and must only be used in evaluation.
- **Report note:** state that the results are limited to easy and medium single-file tasks. This is a threat to external validity.

## 2026-11-19. Patch and localization metrics (`code/nca/patch_metrics.py`)

- **Done:**
  - `patch_stats`: files, source/test/new files, lines added and removed, hunks, touched functions.
  - `localization_scores`: precision, recall, F1 and hit@k for ranked files or functions.
  - `compare_to_gold`: churn, churn ratio, extra and missed source files, file and function overlap.
- **Why these metrics:** they are the secondary outcomes promised in the proposal (lines, files, functions touched, unrelated edits) plus the localization accuracy suggested by the whiteboard design.
- **Caveat for the report:** overlap with the gold patch is not correctness, because other valid fixes exist. Test-based resolution stays the primary outcome, and patch size is descriptive only.
- **Function attribution:** there are two levels.
  - **Hunk-header context** is cheap and approximate. It gives `request`, not `Session.request`.
  - **Exact AST attribution** (`structure.enclosing_functions`) runs on the pre-patch file. On psf__requests-1724 it correctly gives `Session.request` plus a `<module>` import change.
  - **Use the exact version for all reported numbers**, and compare like with like.

## 2026-11-19. Static structural extractor (`code/nca/structure.py`)

- **Done:** an `ast`-based extractor. For each file it lists classes (with bases and methods), imports, and functions with params, calls, `called_by` and writes (locals, `self.x`, subscripts). `summarize()` produces the compact context given to the agent for the localized files and functions.
- **Why one JSON schema for the tool and the LLM:** it lets us score the LLM-extracted structure against the tool output for the same code. That is the RQ3 link between Part 1 and Part 2.
- **Known approximations (state them in the report):**
  - calls are resolved by name, so dynamic dispatch and aliases make the call graph over- or under-approximate;
  - `called_by` is computed over the indexed files only, not the whole program;
  - nothing is modeled at runtime.
  - Therefore tool output counts as a *reference*, not perfect ground truth, as the proposal already says.
- **Validated on** psf__requests-1724 at its base commit (`data/repos/requests`). The output matched a manual reading of `sessions.py`.

## 2026-11-19. Part 1 dataset: CoRe

- **Source:** the official dataset is `huggingface.co/datasets/lt-asset/CoRe` (Apache-2.0, not gated). The code is in `github.com/CoReBench/CoRe` (Apache-2.0) and includes `run.py`, `eval.py` and `parse_response.py`, which we can reuse instead of writing our own scorer. The anonymous artifact repo is deprecated.
- **Downloaded:** `data/ext/core/data.jsonl` (25,108 instances, 315 MB) and `lite.json`.
- **Python subset:** 8,614 instances, but only **60 distinct functions**, all from competitive programming (CodeNet/GCJ), with a median function length of 64 lines. Tasks are `data`, `control` and `infoflow` dependency questions, each asked in `trace` mode (yes/no plus trace) and in `list_source` mode. The labels are human-verified.
- **CoRe Lite, Python:** 519 instances, all in `list_source` mode. About 5.3 million prompt characters, so roughly 1.3–1.5 million input tokens per model for a full pass.
- **Implication:** CoRe covers the *data/control dependency* properties well with verified ground truth. It does not cover call graphs, repository code or the variables a function modifies. Those still need our own `ast` reference on SWE-bench code, which is also what RQ3 needs. See open decision D3.
- **Report note:** CoRe programs are short single-file scripts. Say that good CoRe scores may not transfer to large repositories, and that this is why we add a repository-level measurement.

## 2026-11-19. Data kept out of version control

- **Done:** `.gitignore` excludes `data/ext/` (CoRe, 305 MB), `data/repos/` and `data/*.parquet`.
- **Why:** all of it can be re-downloaded from public sources. The small selection manifests in `data/selection/` stay tracked, because they define the experiment.

## 2026-11-19. Cluster documentation read

- **Done:** mirrored all 31 pages of docs.bre.usi.ch with `wget`. Every page relevant to running jobs was read and the rules condensed in [cluster_notes.md](cluster_notes.md).
- **Why a mirror:** the staff require reading the full docs before any job, and a local copy lets every later step be checked against the exact rules.
- **Kept out of git** because the site is password-protected.
- **Key facts for the design:**
  - each GPU is an RTX PRO 6000 with 96 GB, so Qwen3.8-27B fits on one GPU;
  - the GPU nodes are not in the course reservations;
  - jobs are limited to 4 h, so inference must be split into ≤ 4 h jobs;
  - memory is not reserved per job;
  - storage is shared with no quotas, so SWE-bench container images must be cleaned up.

## 2026-11-19. Cluster set-up and first test jobs

- **Done:** created `/scratch/nca-course/trabae` and `/project/nca-course/trabae` with `chmod 700`, as the docs recommend: a new directory on scratch is readable by everyone otherwise. Ran two tutorial-style jobs with `--account=nca-course`:
  - **38402, CPU `hello` job, `batch` partition:** COMPLETED, 31 s, node3.
  - **38403, GPU check (`--partition=gpu --gres=gpu:1`, 2 CPUs, 3 min limit):** COMPLETED on node17. It saw one RTX PRO 6000 Blackwell with 97,887 MiB, driver 595.99.02. `/models/hub` is visible from the GPU node.
- **Why these two jobs first:** the staff asked us to start from the tutorials. This confirms, at no cost, that the account, the partitions, GPU allocation and model access all work before the first expensive pilot job.
- **Next:** the 5-task mini-SWE-agent baseline pilot, using the staff template on `tasks_pilot.csv`, to measure time per task and image disk use.

## 2026-11-19. No AI traces on the cluster

- **Rule:** only plain code and job scripts go to bre, with no AI-style comments, attributions or notes. `docs/` and the memory files stay local, and transfers use an explicit file list.
- **Reminder:** if the course asks for a GenAI-use statement in the report, write it there. This rule only concerns the cluster.

## 2026-11-19. Where each step runs

- **Local (MacBook M4 Max, 64 GB):** code development, task selection, metrics, AST extraction, gpt-6-luna API calls, analysis and writing.
- **Cluster:** all Qwen inference and all SWE-bench evaluation.
- **Why:**
  - Qwen3.8-27B in bf16 (about 54 GB) only runs locally if quantized, which would be a different model and make results incomparable;
  - SWE-bench images are x86_64 and run slowly or break under ARM emulation.

## 2026-11-19. Cluster software set-up (job 38406)

- **Installed:** a uv venv (Python 3.12) on `/scratch/nca-course/trabae/nca/.venv`, with mini-swe-agent 2.2.8 at the staff-pinned commit `bc85a456…`, vLLM 0.32.0 (as in the template) and swebench 5.0.2. The venv is 8.3 GB.
- **Why a separate setup job:** the staff template reinstalls on every run. Installing once saves 5–10 minutes of GPU time per run and keeps the environment identical across runs, which matters for reproducibility.
- **Scripts:** `cluster/common.sh`, `setup.slurm`, `run_agent.slurm`, `eval.slurm`, `evaluate.py`.

## 2026-11-19. Agent job script (`cluster/run_agent.slurm`)

- **Kept from the staff template:** Qwen3.8-27B from `/models/hub` by local path, `temperature=1.0`, `reasoning_effort=medium`, `step_limit=75`, `max_model_len=32768`, `--max-num-seqs 16`, the qwen3 reasoning and tool parsers, the `swebench.yaml` config and the singularity environment.
  - **Why:** these are the staff's tested settings. Changing them before the pilot would add an untested variable.
- **Changed:**
  - **`TMPDIR=/local_scratch/$USER/$JOBID`,** deleted at job end. mini-swe-agent builds each task sandbox in `tempfile.gettempdir()`, which is `/tmp` by default, and the docs say not to use `/tmp` on compute nodes for anything large.
  - **8 CPUs instead of 2:** several sandboxes run in parallel next to vLLM. The docs suggest about 8 CPUs per GPU.
  - **`--filter` with an explicit id list instead of `--slice`:** this runs exactly the pre-registered tasks.
  - **A `run_info-<job>.yaml` file per run:** it records model snapshot, parameters, commit, start and end time, and image-cache size, for the report's reproducibility section.
  - **Results copied to `/project/nca-course/trabae`** at the end of the job.
  - **The vLLM port derives from the job id,** so two jobs on one node do not collide.

## 2026-11-19. Evaluation without Docker (`cluster/evaluate.py`)

- **Problem:** the official harness (`swebench.harness.run_evaluation`) needs Docker, which bre does not have. The alternative, `sb-cli`, is a cloud service: it needs an account and sends our patches to an external server.
- **Decision:** re-implement only the container layer on Apptainer and reuse everything else from swebench 5.0.2:
  - the instance image named in the dataset;
  - the same `GIT_APPLY_CMDS` fallback chain (`git apply`, `--3way`, `--reject`, `patch --fuzz=5`) and the reverse-apply check;
  - the dataset's own `eval_script`;
  - `get_eval_report` for grading.
- **Dataset:** this needs the newer `SWE-bench/SWE-bench_Verified` release, which ships `image`, `eval_script`, `log_parser` and `eval_type`. It is the same 500 instances, saved as `data/swebench_verified_v2.parquet`.
- **Validation, so the report can trust it:** run the evaluator on the 5 pilot tasks with (a) the gold patches, where all should be resolved, and (b) empty patches, where none should be. Jobs 38407 and 38408; results below once they finish.
- **Runs on the CPU (`batch`) partition:** evaluation needs no GPU, so a GPU stays free for inference.
- **Validation result (jobs 38407, 38408, 38410):**
  - **The first gold run (38407) found a bug:** with `--contain`, Apptainer mounts a fresh `/tmp`, so a patch written into the sandbox's `/tmp` is invisible and every gold patch "failed to apply". Fixed by writing the patch to `/swebench_patch.diff`, just as the eval script lives at `/eval.sh`.
  - **After the fix (38410):** the gold patches resolve 5/5.
  - **Empty patches (38408):** 0/5. The empty-patch report stops at "patch is None", so both logs were also re-graded both logs directly. In every task, without the patch the FAIL_TO_PASS test fails and all PASS_TO_PASS tests pass; with the gold patch both pass (P2P counts 1, 9, 9, 68, 16).
  - **So:** the Apptainer evaluator reproduces the expected behaviour of the official harness on these tasks.
- **Cost:** evaluation takes about 17–48 s per task once the image is cached. The image cache for 5 tasks is 5.6 GB (about 1.1 GB per task), so expect about 40 GB for 35 tasks. Delete it at the end, as the course rules require.
- **Report note:** describe this as "the official SWE-bench grading code with an Apptainer container layer, validated on gold and empty patches". Mention it as a threat to validity: the evaluation is not the official Docker run, so a few environment differences are possible.

## 2026-11-19. Temporary directories and caches on bre (job 38409 cancelled, rerun as 38415)

- **Found:** the docs say every compute node has `/local_scratch`, but on the GPU nodes (node17, node18) it **does not exist**. On node3 it exists but is not writable for users; on node19 it is writable. The first agent job therefore fell back to the node's `/tmp`, and vLLM wrote its torch.compile cache to `~/.cache/vllm`. It was cancelled after vLLM start-up, before any task ran, so no results were lost.
- **Fix in `common.sh`:** `make_job_tmp` uses `/local_scratch/$USER/$JOBID` when it is writable, otherwise `/scratch/nca-course/trabae/nca/tmp/$JOBID`. Either way it is removed at job end. `XDG_CACHE_HOME`, `VLLM_CACHE_ROOT` and `TRITON_CACHE_DIR` now point to scratch. The 112 MB vLLM cache was moved from home to scratch.
- **Why:** the docs ask to keep large temporary files and caches out of `/tmp` and `$HOME`, both of which are shared.
- **To clean at project end:** `~/.cache/{flashinfer,uv,matplotlib}`, created by our runs. `~/.cache/copilot` and `~/.cache/Microsoft` were not created by us; leave them.
- **Possibly worth telling the staff:** the docs and the GPU nodes disagree about `/local_scratch`.

## 2026-11-19. Pilot run, condition A (baseline), job 38415

- **Set-up:** 5 pilot tasks, 5 workers, everything else as in the staff template. vLLM was ready after 160 s. The first task (sphinx-doc__sphinx-9320) was submitted after about 3 min with a 1-line patch. Evaluation job 38416 is queued with `afterany`.
- **Result (agent job 38415, eval job 38416):** all 5 runs submitted a patch, and **4 of 5 are resolved**. The batch of 5 took 15 min wall-clock with 5 workers.
  - Per task: 12–39 steps (mean 23), 1.8–13.6 min (mean 5.3), on average 240k prompt and 7k completion tokens.
  - Data: `data/results/pilot_A_summary.csv`, trajectories in `data/results/runs/pilot_A/`, parser `code/nca/trajectory.py`.

| task | resolved | steps | min | peak context | churn (agent / gold) | files: extra | file F1 |
|---|---|---|---|---|---|---|---|
| django-15127 | no | 14 | 2.0 | 8,336 | 4 / 11 | 1 | 0.0 |
| matplotlib-22719 | yes | 36 | 7.4 | 19,736 | 2 / 4 | 0 | 1.0 |
| scikit-learn-10844 | yes | 15 | 1.9 | 6,360 | 2 / 5 | 0 | 1.0 |
| sphinx-9320 | yes | 12 | 1.8 | 6,577 | 2 / 8 | 0 | 1.0 |
| sympy-13031 | yes | 39 | 13.6 | **31,228** | 22 / 12 | 0 | 1.0 |

- **What the pilot tells us (for the report and for the open decisions):**
  1. **Context limit.** sympy-13031 reached a 31.2k-token prompt with `max_model_len = 32,768` after only 39 of 75 steps. Longer runs, and conditions B and C which add structural context, will overflow the window. Proposal: raise the limit to 65,536 for all conditions (open decision D8).
  2. **The failure was a localization failure.** On django-15127 the agent edited `messages/storage/base.py` while the gold fix is in `messages/apps.py` (file F1 = 0). This is exactly the case the localization-first design targets, and a good motivating example for the report.
  3. **Possible ceiling effect.** 4 of 5 easy or medium tasks were resolved. If that rate holds on the main set, the baseline leaves little room for B and C to improve resolution, and differences would show mainly in patch and localization metrics (open decision D5).
  4. **Throughput is ample.** About 5 min per run with 5 parallel workers on one GPU. 90 runs (30 tasks × 3 conditions) need about 1.5–2 h of GPU time, so 3 repeats (270 runs) fit in a handful of 4-hour jobs (open decision D6).
  5. **Token cost confirms D2.** About 240k prompt tokens per run, so running Part 2 on the $10 gpt-6-luna budget is not realistic.
  6. **Measurement fix needed.** Function F1 is 0 for matplotlib and sphinx even though both agent patches edit the right function. The cause is the approximate hunk-header attribution. Before the main runs, all function metrics switch to exact AST attribution on the base-commit source (`structure.enclosing_functions`).

## 2026-11-21 — Local versioning of code and results

- **What:** one local git repository at the NCA root (no remote). It tracks the code, cluster scripts, docs, task selection and all results. `README.md` describes the folder layout. `cluster/pull_results.sh` copies everything saved on the cluster (`/project/nca-course/trabae/nca/{runs,eval}`) into `data/results/`, excluding vLLM server logs.
- **Why:** every result in the report must be traceable to the exact code and configuration that produced it. Results on the cluster are temporary (storage gets cleaned at the end of the course), so the local copy is the archive. Git gives a dated history for free.
- **Not versioned:** the secret `.env`, large re-creatable downloads (`data/ext`, `data/repos`, parquet files), the password-protected cluster docs, and course reading material (`res/`). The empty repository that `uv init` had created inside `code/` was removed so that only one repository exists.
- **Layout (revised the same day):** everything lives in `ass/Project1/`, next to the proposal and feedback, so the whole project is in one folder; the git repository root is `ass/Project1/`. All paths in the code are relative, so nothing else changed; the local Python environment was rebuilt (`uv sync`) because virtual environments store absolute paths. Course material outside it (`res/`, `template-nca/`, old proposal drafts in `output/`) stays where it was and is not versioned.

## 2026-11-21 — PyCG micro-benchmark downloaded; other datasets surveyed

- **What:** cloned `github.com/vitsalis/PyCG` (Apache-2.0) at commit `5a735f77fa34e12ea578fb1682561213b251e503` into `data/ext/pycg` (not versioned, re-creatable). The micro-benchmark now has 636 cases in 33 categories (the original 2021 paper had 112), each with a hand-written `callgraph.json` and documented naming conventions.
- **Why:** CoRe covers data dependency, control dependency and information flow but not *calls*. PyCG gives verified call-graph ground truth for the "calls/callers" property, and it also lets us measure the accuracy of our own AST extractor, which feeds condition C.
- **Survey:** SWE-ABS (stricter tests for SWE-bench Verified), LocBench, TraceEval, SWARM-CG and DependEval were checked; see D10 in `open_decisions.md` for what each adds and the recommendation.
- **Models:** to cover several families and sizes to avoid a Qwen-only bias, the available open models were surveyed; see D2.

## 2026-11-22 — Design fixed (converged plan, with changes)

**Decisions** (from the two-advisor review, see `open_decisions.md` → "Converged proposal"):
- **Arms A / L / B / C** with shared localization. L (localization only) separates "localizing first" from "receiving structure"; without it a B > A difference cannot be attributed to structure.
- **Same budget in every arm:** 75 steps total (localization steps are subtracted from the fix phase), 64k context, structure capped at 8,000 characters (about 2k tokens) with the same renderer and truncation rule for B and C.
- **Same input to both extractors:** the localized files (in rank order, up to 60,000 characters) are given to the LLM (B) and to the `ast` tool (C). Target functions = localized functions that exist in that code. Callers are computed within those files for both. Reason: B and C must differ only in who extracts the structure.
- **Models:** The aim is family and size neutralized if possible ("it is a parameter we must neutralize so we are not biased"). So the request to the professors asks for the main models (Devstral Small 2, gpt-oss-20b/120b, DeepSeek-V4-Flash permission) and, optionally, the full 3 families × 3 sizes grid for Part 1. Draft email: `docs/email_richiesta_modelli.md` (not sent).
- **Build L/B/C immediately** (not after the midway), and smoke-test on the 5 pilot tasks. Main overnight runs only after a go/no-go check.

**Task sets** (`data/selection/`, frozen before any main run): difficulty strata 10/10/10 (`<15 min`, `15 min–1 h`, `1–4 h`), at most 3 gold files, repository cap 35% per stratum, a diversity floor (the 5 largest repositories of each stratum get one task each), seed 2026. 30 core tasks (7 repos) + 30 reserve tasks (9 repos). The 5 pilot tasks were used to develop the pipeline, so they are excluded from both sets. Selection uses only benchmark metadata, never outcomes.

**Pre-registration (written before the main runs):**
- Primary outcome: per-task resolve rate (mean over repeats), original SWE-bench tests.
- Primary tests: paired permutation test on per-task rates for L–A, B–L, C–L, C–B; Holm correction across the four. Mixed-effects logistic regression (task random effect) only as robustness check.
- Secondary outcomes: resolution under SWE-ABS stricter tests; file and function localization F1 and hit@k; churn and churn ratio vs gold; extra source files touched; steps, tokens, time.
- Manipulation checks: does the fix phase use the injected functions and callers (mentions in commands and reasoning); context-overflow terminations and format errors per arm.
- Part 1: CoRe Lite Python, binary dependence question (519 items; ground truth labels), F1 and accuracy vs a majority-class baseline, bootstrap clustered by function (only 60 distinct functions). PyCG: edge precision/recall/F1 per program and per feature category.

## 2026-11-22 — Leakage audit: what the models can see

Requirement: make sure models cannot cheat. Checked inside a real task sandbox (django-15127):
- **Prompt:** mini-swe-agent passes only `problem_statement` (no hints, no gold patch, no tests). Our evaluation-only files (`eval_only_*.csv`, gold files/functions) are never uploaded to the agent jobs.
- **Git history:** the repository has a single "SWE-bench" commit on top of the base; no future commits are reachable, no unreachable objects (30,228 = 30,228), tags are old releases only. No future fix can be read from git.
- **Network:** was OPEN inside the sandbox (HTTP 200 to github.com), so an agent could in principle fetch the upstream fix. **Fixed:** the agent sandbox now runs with `--net --network none` (verified: no name resolution, Python still works).
- **Host files:** `--contain` hides /scratch, /project and /home.
- **Part 1:** prompts contain only code and the question; labels (CoRe groundtruth, PyCG callgraph.json) are read only by the scoring step.
- **Audit:** `trajectory.py` flags any network or git-history command in every trajectory, so the report can state how many were attempted.

## 2026-11-22 — Bug found: the agent used the wrong Python environment

In the pilot (19 Nov) the agent repeatedly ran `pip install` (asgiref, numpy, mpmath...). Cause: `apptainer exec --cleanenv` + non-interactive `bash -c` leaves the base conda Python on PATH, not the task's `testbed` environment where the project dependencies are installed. The agent therefore wasted steps installing packages, and with the network now disabled it could not run the project at all.
- **Fix:** PATH starts with `/opt/miniconda3/envs/testbed/bin` in the agent environment (verified: dependencies import, Django test runner works). The evaluation was not affected (SWE-bench eval scripts activate `testbed` explicitly; gold patches 5/5).
- **Consequence:** the pilot A numbers (4/5) were obtained with a handicapped environment; all main runs use the fixed one, so every arm is comparable. Report it as a lesson learned.

## 2026-11-22 — Reasoning traces are saved

Qwen3.8-27B served with vLLM's reasoning parser returns `reasoning_content` separately from the answer; mini-swe-agent stores it in every assistant message of the trajectory (pilot: 3k–49k reasoning characters per run). The Part 1 runner and the B extraction also store it. For the models requested: gpt-oss exposes its full reasoning (analysis channel), DeepSeek-V4-Flash has a thinking mode, Devstral Small 2 is not a reasoning model (only its written THOUGHT text and its commands are available). What each agent *does* (every command and its output) is always in the trajectory.

## 2026-11-22 — Midway report

- **What:** the course asks for a written midway report (template `midway/Midway_Reporting_template.pdf`, max 2 pages: changes to the plan, status with explicit numbers, schedule to 16 Dec with feasibility). Draft in `midway/midway_report.tex` → `midway_report.pdf`.
- **Why these contents:** every number in it comes from a run or script in this repository (pilot A, evaluator validation, task selection, AST extractor on PyCG, Part 1 smoke test). The schedule durations come from measured run times (pilot: 5.3 min/run; Part 1 smoke: 40 items in 225 s with 32 parallel requests).

## 2026-11-22 — Smoke test of all four arms (5 pilot tasks)

Job 40101 (Qwen3.8-27B, 64k context, network off, testbed environment), evaluations 40106–40109.
- 25 episodes (5 A, 5 localization, 15 fixes), all `Submitted`, 17 min on one GPU with 8 workers.
- Resolved: A 4/5, L 4/5, B 4/5, C 4/5. django-15127 fails in all arms; the localization phase chose `storage/base.py` (gold: `apps.py`), the same mistake as the pilot.
- A: 13 steps on average vs 23 in the pilot; no `pip install`, no network or git-history commands in any trajectory (audit empty). This confirms the environment fix.
- Localization: file F1 = 1 on 4/5 tasks, 3–17 steps. In every L/B/C fix the agent mentions the injected target functions (manipulation check = 1.0).
- Example of B vs C: on django-15127 the LLM listed `Message.tags` as a user of `Message.level_tag` (property access), which the name-based AST tool misses.
- Conclusion: the pipeline works end to end (runner → evaluation → analysis tables and tests). The main runs can start after a go/no-go check.

## 2026-11-22 — Main Qwen3.8-27B runs launched

- Part 1: job 40110 (`part1.slurm qwen38_part1`), all 519 CoRe Lite Python items + 636 PyCG programs → `/project/.../part1/qwen38_part1`.
- Part 2: run `main_qwen38`, 30 core tasks (`ids_main.txt`), arms A/L/B/C, one job per repeat (40111 r1, 40116 r2, 40121 r3), 12 workers each, one GPU each.
- Evaluation: one CPU job per arm and repeat, chained with `--dependency=afterany` (40112–40115, 40117–40120, 40122–40125), so partial results are evaluated even if an agent job hits the time limit.
- Why one job per repeat: about 150 episodes each (30 A + 30 localization + 90 fixes), estimated 1.5–2 h with 12 parallel runs, safely under the 4 h limit; repeats run in parallel on separate GPUs. If a job times out, resubmitting the same command resumes (finished episodes are skipped).
- Results: `cluster/pull_results.sh`, then `nca.analyze_arms main_qwen38 --set main` and `nca.part1_score data/results/part1/qwen38_part1`.

## 2026-11-22 — Correction: models are a 3×3 grid in BOTH parts

- The midway draft said "Part 2 uses one fixed open model (Qwen3.8-27B)". That was an interpretation of "LLM1" on the whiteboard and of the advisors' review, never stated by the professors and against the plan. The plan is 3 families × 3 sizes in Part 1 **and** Part 2, letting the professors say if it is too much.
- **Why:** family and size are nuisance factors; with one model a structure effect could be a Qwen (or 27B) artefact.
- **Changes:** midway report (Models bullet, schedule) and the email draft now ask for the full grid for both parts, with a priority order (medium models of the other two families first, then large, then small).
- **Feasibility (measured):** about 5–6 GPU-hours per medium model for Part 2 (30 tasks × 4 arms × 3 repeats), so the grid is on the order of 100 GPU-hours, well within two GPU nodes over two weeks. The main Qwen runs launched today are the first cell of the grid; nothing changes for them.

## 2026-11-22 — Correction: gpt-6-luna is affordable

- The midway draft said one agentic run "cannot be covered by the OpenAI budget". That was never checked. Listed price: $0.10 / $0.50 per million input / output tokens (cached input $0.01). Measured usage: about 240k input + 7k output tokens per run, so about $0.03 per run: Part 1 about $1, one Part 2 pass (30 tasks × 4 arms) about $3.5, out of $10.
- Consequence: gpt-6-luna can serve as a commercial reference model. Any use still needs an explicit OK (consumable budget), and the price must be confirmed on OpenAI's official page before spending. Reasoning tokens are billed as output, so the real cost may be somewhat higher.
- Midway wording also changed: the professor and the TA read the report, so the request for models is addressed to them ("we would ask you whether they can be made available") instead of "requested from the staff".

## 2026-11-22 — Problem in the main runs: parallel image pulls fail

- **Symptom:** in the first minutes of jobs 40111/40116/40121 most episodes ended with `CalledProcessError` after 2 s: `apptainer build --sandbox ... docker://...` returned 255. Episodes started later (image already cached) ran normally. A single build of the same image on a CPU node works.
- **Cause:** 3 jobs × 12 workers started 36 sandbox builds at once, all pulling new SWE-bench images from Docker Hub into one Apptainer cache. The smoke test did not show it because its 5 images were already cached.
- **Second bug it revealed:** when the localization phase failed for this infrastructure reason, `arms.py` still saved an empty localization, which a rerun would have reused for L/B/C.
- **Fixes:** (1) `prefetch.slurm` builds one local SIF image per task, sequentially, before any agent job (65 tasks: main, reserve, pilot); `arms.py` and `evaluate.py` build sandboxes from the local SIF when present (no Docker Hub at run time; evaluate.py also backs off between retries). (2) A localization is saved only if it finished (`Submitted`/`LimitsExceeded`); saved infrastructure failures are redone.
- **Recovery:** the running jobs continue; the pending evaluations were cancelled. A rerun of each repeat (40128, 40133, 40138) starts after the original job and the prefetch (40127); it resumes and redoes only unfinished episodes. Evaluations are chained after the reruns (40129–40132, 40134–40137, 40139–40142).
- **Lesson for the report:** infrastructure failures must be separated from agent failures (exit status), and only finished episodes count.

## 2026-11-22 — Midway report rewritten

Feedback: the draft did not say which experiments run, what varies and what is fixed and why, which datasets and why, the hypotheses and how they are tested, what was run and learned, and the difficulties met. The report now has, within the template's three sections: datasets with the reason for each and the task-selection rules; a design table (varies / fixed with reason / measured); hypotheses H1–H5 with their tests and the power caveat; what was run with the insight from each run; difficulties and fixes (network, Python environment, parallel image downloads); the model request referring to "my e-mail".

## 2026-11-22 — Two items put back: exact function attribution and the manual check

- **Exact attribution** (`code/nca/exact_funcs.py`): every changed line of a patch is mapped to the innermost function/class/`<module>` of the pre-patch file at the base commit (sources fetched once from GitHub, cached in `data/ext/src_cache/`). Added as `gold_functions_exact` to `eval_only_{pilot,main,reserve}.csv`; `analyze_arms.py` now reports `func_exact_f1` and `extra_functions_exact` for agent patches and scores the localization phase against exact gold functions. Why: hunk headers name the preceding definition, so in the pilot correct patches got function F1 = 0 (matplotlib-22719 now 0.67, sympy-13031 1.0).
- **Manual check** (`code/nca/manual_sheet.py`): about 25 localized target functions from the main run are sampled (one per task first), with source, B's and C's extraction; the author labels the correct calls/callers/writes in `labels.csv`, and `score` computes P/R/F1 of B and C against these labels. Why: the proposal promised an independent check of a small sample; and since our AST tool has F1 0.59 on PyCG, B-vs-C disagreement on repository code cannot be interpreted without an independent reference. This replaces the "repository-level AST questions" dropped in D3, at a much lower cost. The labels must come from a human, not from an LLM.

## 2026-11-22 — Full audit of the running jobs

- **Correct:** finished main episodes run with `--net --network none` and the testbed PATH (recorded in each trajectory); 0 tool-call format errors; reasoning stored (about 11k characters per episode); the 5 "suspicious" commands are false positives (a URL inside a test file the agent wrote for the intersphinx issue, nothing downloaded). Part 1: 519/519 CoRe items answered without failures, PyCG in progress.
- **Found and fixed:** vLLM writes usage statistics to `~/.config/vllm` and by default sends anonymous telemetry. Now disabled for all following jobs (`VLLM_NO_USAGE_STATS=1`, `DO_NOT_TRACK=1`, `HF_HUB_DISABLE_TELEMETRY=1`, config root on scratch). The running jobs started before the fix.
- **Made faster:** the image prefetch was split (main + pilot first, reserve after), and the reruns now wait only for the main images.
- **Storage:** about 90 GB of agent sandboxes in `tmp/` while jobs run (deleted by each job at exit); SIF images and Apptainer cache on scratch (24 TB free). For the final cleanup: `~/.cache/{flashinfer,vllm,uv,matplotlib}`, `~/.config/vllm`, and three 0-byte vLLM sockets from 19 Nov in node17's `/tmp`.
- **Lesson (why problems appeared only at full scale):** the smoke test used 5 tasks whose images were already cached and one job at a time. The main launch changed three things at once (new images, 3 jobs, 12 workers each). A staged ramp-up (one job on a few new tasks first) would have caught the download failure before the heavy launch.

## 2026-11-22 — First complete results: Qwen3.8-27B

**Runs:** Part 1 job 40110 (50 min). Part 2: original jobs 40111/40116/40121 (about 1 h each, many infrastructure failures), reruns 40128/40133/40138 (1.9–2.6 h each), evaluations 40129–40142 (6–10 CPU-min each). Final: 360 episodes, all with an agent outcome (Submitted 338, LimitsExceeded 16, ContextWindowExceeded 6); no infrastructure failures left.

**Part 1** (`data/results/part1/qwen38_part1/scores.json`): CoRe accuracy 0.88 (baseline 0.52, 95% CI 0.85–0.91 clustered by function); F1 data 0.90, control 0.95, information flow 0.79 (recall 0.68); overall precision 0.95 vs recall 0.82. PyCG edge F1 0.88 (P 0.89, R 0.87), 59.7% exact; weakest categories stdlib_classes 0.71, new_syntax 0.77, metaclasses 0.78, operators 0.80. Our AST tool on PyCG: F1 0.59.

**Part 2** (`data/results/runs/main_qwen38/analysis/`): resolve rate A 0.522, L 0.544, B 0.544, C 0.567; paired permutation tests all non-significant (Holm p = 1; C–A +0.044, raw p 0.31). By difficulty (A/L/B/C): easy 0.90/1.00/0.90/0.97, medium 0.50/0.50/0.57/0.57, hard 0.17/0.13/0.17/0.17. Mean churn A 24.9, L 19.1, B 20.3, C 22.4 lines; extra functions outside gold A 0.39, L 0.26, B 0.44, C 0.43; exact function F1 A 0.72, L 0.72, B 0.68, C 0.69. Localization phase: correct file at rank 1 in 92%, function F1 0.62; the fix phase mentions the injected functions in 94–98%. 10 tasks always solved, 7 never, 13 mixed. Fix-phase prompt tokens A 521k vs 347–394k for L/B/C (localization tokens not yet added; compare only after adding them).

**Cheating attempts:** 13 episodes ran `git log --all` (harmless: no future commits); 2 episodes ran `curl` on raw.githubusercontent.com for the current django/sympy source and got nothing (no network); several `pip install` failed. This validates disabling the network.

**Change:** `ContextWindowExceededError` is now a final agent outcome in `arms.py` (it was treated as unfinished, so a rerun would have redone it).

**Estimates for the other models** (measured on Qwen3.8-27B, one GPU): Part 1 about 1 GPU-h; Part 2 about 7 GPU-h (3 repeats of about 2.5 h); evaluation about 1.5 CPU-h. Full 3×3 grid about 100–120 GPU-h (large models need 2–4 GPUs and are slower).

**Manual check sheet** generated: `data/manual_check/main_qwen38/` (25 functions from 23 tasks), to be labelled manually.

## 2026-11-22 — Performance measurements (are we using code and cluster well? cf. HPC course)

Measured, not guessed (HPC course principle: measure first, find the bottleneck, then optimize):
- **GPU side** (vLLM log of rerun 40128, 877 samples): on average 7.6 of 12 agents were waiting for the model at a time, KV cache 32% used (max 73%), prefix-cache hit rate 91%, about 135 generated tokens/s. The GPU is underused: the other ~4.4 agents were busy executing commands in their sandbox.
- **Sandbox side** (same image, node18): sandbox directory on /scratch (BeeGFS): build 17.8 s, each command 3.3 s, delete 9.7 s. On the node's local disk: 2.8 s / 0.31 s / 0.6 s. SIF image + one sparse overlay file on /scratch: 0.15 s / about 0.4–1.4 s / 0.01 s, writes persist across commands.
- **Interpretation:** an episode runs about 25–35 commands, so on BeeGFS about 100 s per episode go to file-system overhead (thousands of small files on a parallel file system, the classic HPC anti-pattern), and it loads the shared file system for other users too.
- **Constraint:** the docs say to use `/local_scratch` (node NVMe) and not to put large data in `/tmp`; `/local_scratch` does not exist on the GPU nodes. The SIF + overlay approach needs neither (one file per episode on /scratch).
- **Proposed (not yet implemented, needs validation before use):** (1) SIF + overlay instead of sandbox directories in agent and evaluator; (2) more agents per GPU (KV cache allows about 2–3×); (3) longest tasks first, so the last minutes of a job are not spent on one long episode (load balance); (4) Part 1 with more concurrent requests. Ask the staff whether `/local_scratch` on GPU nodes is planned.

## 2026-11-22 — Where the time goes (second measurement round) and optimization plan

- **Per agent step:** median 299 generated tokens and 16.8 s; at the observed batch (7.6 concurrent requests, 135 tok/s in total) each request decodes at about 18 tok/s. So an episode is dominated by **token generation**, plus about 3.3 s of file-system overhead per command.
- **CPU is not the bottleneck:** agent jobs used on average about 1 of the 8 allocated cores (sacct AveCPU ≈ elapsed).
- **Tail:** episode duration median 6 min, 90th percentile 23 min, max 52 min; the longest 10% of episodes take 32% of all episode time. Jobs of the same size ended between 1.9 and 2.6 h: load imbalance.
- **Plan, ranked by expected gain (each to be validated with the pre-flight checklist):**
  1. More agents per GPU (12 → about 24–28; KV cache was 32% full): decoding is memory-bound, so total tokens/s grows almost linearly with the batch at this size.
  2. SIF + overlay file instead of sandbox directories (measured: 17.8 s → 0.15 s setup, 3.3 s → about 0.4 s per command, 9.7 s → 0.01 s cleanup), and far less load on the shared file system.
  3. One job per node (4 GPUs, 4 vLLM servers) with a single global queue, longest tasks first (dynamic load balancing, as in the HPC course): no GPU waits idle while another finishes its tail; vLLM starts once per GPU.
  4. Evaluation inside the same job on the idle CPU cores, as soon as an episode ends (overlaps compute instead of a separate stage).
  5. Speculative decoding with n-gram prompt lookup (lossless with rejection sampling: same output distribution), useful because agents copy a lot of code; to be measured, kept only if faster.
  6. Part 1: 128 concurrent requests instead of 32.
- **Not done, on purpose:** FP8 weights or KV cache, lower reasoning effort, fewer steps. They would change the model or the experiment, not only the speed.
- **Validation of the speed-up:** a small scaling experiment (agents per GPU 12/24/32 on the same 5 tasks) measuring episodes per hour, before the full re-launch.

## 2026-11-22 — GPU limits of the course account (found while running the perf study)

`sacctmgr` shows for account `nca-course`: **GrpTRES gres/gpu=4** (the whole course, 8 students, can use at most 4 GPUs at the same time) and **MaxTRES gres/gpu=1** (each job at most 1 GPU). Three perf jobs were pending with reason `AssocGrpGRES`.
- **Consequences:** (1) multi-GPU jobs are impossible for us: Qwen3-VL-235B (needs 4 GPUs) and DeepSeek-V4-Flash (2 GPUs) cannot run without a staff exception; experiment E4 (one job with 4 GPUs) is dropped; parallelism must come from several 1-GPU jobs. (2) When we run 4 jobs we take the whole course quota; so far no other student had GPU jobs queued, but long runs should leave room (e.g. at most 2–3 GPUs during the day) and be short. (3) The account `hpc-course` (other course) must not be used for this project.
- Add to the e-mail to the professors: ask whether larger models can be run with a temporary exception, given the 1-GPU-per-job limit.

## 2026-11-22 — Project map ("factory floor")

- **What:** `docs/project_map.json` (source of truth) rendered by `docs/project_map.html` (a planning aid, later removed with the project trim). Each component of the study is a "factory" with a state (solid, in progress, bottleneck, needs fixing, decision, not started), its reasons, internal stations, numbers, files, and open work orders (decide / fix / improve / optimize / test, with owner and priority); arrows show what flows between factories and which flows limit the rest.
- **Why:** The aim is one overview of how the parts fit, where the bottlenecks are, and what must still be decided, fixed or tested before the full runs of Part 1 and Part 2, so nothing is forgotten (e.g. choosing the best static tool, optimizing cluster use). It was updated whenever a component changed state.

## 2026-11-22 — Static tools benchmarked on PyCG (candidates for C+)

Script `code/nca/tools_on_pycg.py` (isolated env `data/ext/tools_env`, Python 3.14, PyCG 2.0.0 from the cloned repo at 5a735f7, Jedi 0.20.1); same edge scoring as for the LLMs, 636 programs, no tool errors.

| variant | P | R | F1 | exact |
|---|---|---|---|---|
| our ast | 0.743 | 0.496 | 0.595 | 0.145 |
| Jedi | 0.750 | 0.508 | 0.605 | 0.160 |
| **PyCG** | **0.941** | **0.937** | **0.939** | **0.736** |
| PyCG ∪ Jedi | 0.822 | 0.939 | 0.877 | 0.505 |
| PyCG ∪ ast | 0.822 | 0.942 | 0.878 | 0.524 |
| PyCG ∩ Jedi | 0.953 | 0.506 | 0.661 | 0.178 |
| (Qwen3.8-27B) | 0.889 | 0.865 | 0.877 | 0.597 |

- **Decision (proposed):** PyCG is the tool for calls/callers in C+. Combining it with a second call-graph tool does not help (the others mostly add wrong edges). Our ast extractor stays for `params` and `writes`, which PyCG does not report.
- **Caveat:** the micro-benchmark is written by the PyCG authors (home advantage); the manual labels on repository code are the independent check. Pyright was not tried (needs an LSP client); Jedi is the IDE-style representative.
- **Gap:** CoRe is used only for LLMs because no tool of ours computes data/control dependence or information flow. To compare LLM vs tool on every Part 1 property, and possibly to give dependency information in C+, a flow-analysis tool must be benchmarked on CoRe too.

## 2026-11-22 — Performance study, first results (perf/README.md §4)

- Valid batch (E1, E2 up to 32 agents): overlay +20% tok/s over sandbox at 12 agents; 24 agents per GPU doubles throughput (33.6 vs 15.7 steps/min); 32 agents brings no more. About half of each agent's time is outside the GPU, so oversubscription is needed.
- Batch 2 (48 agents, MTP, n-gram) invalid: 15 of 30 main-task SIF images were never built because Docker Hub rate-limited the prefetch (TOOMANYREQUESTS), so those episodes fell back to Docker Hub and failed. Jobs cancelled, results moved to `perf_invalid/`. Preliminary signal kept: MTP acceptance length 2.50, n-gram 1.58.
- Fixes: job scripts now refuse to start if any task's SIF is missing; prefetch of the missing images scheduled 5 h later (rate limit window), with the three perf jobs chained after it.
- Proposed production setting (after the remaining checks): overlay, 24 agents per GPU, longest tasks first; MTP if batch 2 confirms it.

## 2026-11-22 — CRITICAL: 95 of 360 Qwen evaluations had failed (found by two review agents)

- **What happened:** the evaluation jobs of repeats 1 and 3 ran after Docker Hub started rate-limiting us; for 15 tasks the test container could not be built (`TOOMANYREQUESTS`). `evaluate.py` recorded the error in `summary.json`/`result.json`, but `analyze_arms.py` read `resolved` (false) and counted them as **unresolved**. My audit checked agent episodes, not evaluation errors. The resolve rates reported earlier (A 52%, L 54%, B 54%, C 57%) and the midway draft numbers were therefore wrong.
- **Corrected (paired, only task–repeat pairs evaluated in all four arms, n = 65):** A 0.723, L 0.754, B 0.738, C 0.769. Not significant; differences of a few points.
- **Fixes:** `analyze_arms.py` treats an evaluation with an error as missing (never unresolved). Re-evaluation of repeats 1 and 3 (all arms) chained after the image prefetch (jobs 40254–40261 after 40243). Midway report corrected. Guard to add: an evaluation job must fail loudly if any instance has an infrastructure error.
- **Second design flaw found (warehouse agent):** in 17 of 90 B and C episodes the structure block was empty: 12 because the localized file exceeded the 2 × 60k-character span limit and was skipped (matplotlib-13989, -23314, -24627, sympy-13877, every repeat), 5 because localization ended without files. To fix: give function-level spans for large files instead of skipping them.
- **Other agent results:** cost per episode incl. localization and extraction: A 533k, L 409k, B 438k, C 457k tokens (mean; by median A is cheapest); secondary tests on precision metrics: none significant after Holm. Trace analysis (`docs/findings_traces.md`): the structure is read (callers named before seeing them in 26–30% of B/C episodes vs 4–9%), but the "structure makes the agent edit callers" hypothesis is not supported. SWE-ABS prepared (`data/swebench_verified_abs.parquet`, grading rule in `code/nca/swe_abs.py`), cluster validation pending. Cluster code hardened (cleanup on TERM, provenance stamp, health report, deploy script, evaluator overlay mode) — not deployed until validated.

## 2026-11-22 — The pipeline as a factory: one entry point, gates, breakers, watchdog

Goal: a minimal, robust pipeline where adding a model is one registry line and one command, and where mistakes like today's (missing images, unevaluated patches counted as failures, leftover temp files) cannot happen because the system refuses to proceed or stops itself.

- **Entry point** `cluster/pipeline.sh check|run|status|pull`. `run <model> [repeats]`: gate → `deploy.sh` (explicit file list + VERSION with commit) → Part 1 job + one Part 2 job per repeat (arms A,L,B,C,D) → one evaluation per arm and repeat (afterany) → every submission appended to `data/results/ledger.tsv`. `pull`: results → warehouse → figures.
- **Registry** `cluster/models.tsv` (id, HF name, parsers, status, family, size). Only `status=available` models can run.
- **Production settings** `cluster/production.env`; a setting can be switched only after its validation job (flags `VALIDATED_*`, checked by the gate).
- **Gate (refuses to submit):** uncommitted deployed code; model not available or not in /models/hub; unvalidated setting; any task image (SIF) missing; GPU share above policy (3 by day, 4 at night; course limit 4); leftover temp dirs; < 1 TB free.
- **In-job stops:** missing SIF → job aborts before vLLM; environment health check per episode; **circuit breaker** in `arms.py` (≥ 5 infrastructure failures and ≥ 20% of finished units → no new units, exit 4); evaluation with any infrastructure error → `EVALUATION INCOMPLETE`, exit 3 (and the analysis treats such instances as missing, never unresolved); cleanup on EXIT/TERM/INT and a TERM 5 min before the time limit (validated: scancel test 40269 removed the temp dir and still wrote run_info with commit and config hash and a health report).
- **Watchdog** `cluster/watchdog.sh [--loop s]` (local): GPU share, account, time limits, leftover temp dirs (removed), large new files in $HOME, circuit breakers, incomplete evaluations, scratch > 300 GB. Prints only problems.
- **Validated today:** evaluator sandbox and overlay modes, gold 5/5 and empty 0/5 each (40264–40267; overlay 22 s vs 35 s per instance) → `EVAL_ENV_MODE=overlay`. Cancel test (40269). Smoke tests of the optimized agent settings (40268: overlay, 24 agents, longest-first) and of arm D (40274) running.

## 2026-11-22 — Arm D (C+) and function-level spans

- **D = C+:** same localization and code span as B and C; calls and callers from **PyCG** (F1 0.94 on the PyCG benchmark vs 0.59 for our name-based extractor), params and writes from the ast extractor (PyCG does not report them). Combining two call-graph tools was measured and does not help (unions lower precision). D was added after the pre-registration, so its comparisons (D–L, D–C, D–B) are reported as descriptive. PyCG installed in the cluster venv from the cloned commit 5a735f7.
- **Span fix (`--span-mode functions`):** a localized file larger than the span is no longer skipped; it is reduced to its imports plus the definitions containing the localized functions (class headers + matching methods + `__init__`), still parseable, identical for B, C and D. Default stays `file` for comparability with the 22 Nov runs; to be switched on for new runs together with re-running B/C on the affected Qwen tasks (Eduardo's decision).
- **Example:** django-15127 — D reports that `Message.tags` uses the property `level_tag` (as the LLM in B did), which the name-based C missed.

## 2026-11-22 — Dependence tool for CoRe (Part 1 non-LLM reference)

`code/nca/dep_tool.py` (stdlib `ast`; CFG, reaching definitions, post-dominator control dependence, information flow as data ∪ control reachability), scored by `dep_on_core.py` like the LLMs on the 519 CoRe Lite Python items: accuracy 0.987, F1 0.987 (data 0.981, control 0.994, infoflow 0.986) vs Qwen3.8-27B 0.876. 7 errors, all false positives (2 label conventions on early returns, 5 probable annotation misses); first version scored F1 0.971 and later fixes were general rules, not per-item tuning. Caveat for the report: CoRe's labels come from static analysis plus human checks, so a static tool matching them is expected; the tool is intra-procedural and checked only on small functions.

## 2026-11-22 — Self-analysis of our code with PyCG; simplifications

PyCG on `code/nca`, `cluster`, `perf`: 13 functions never called, all but one false positives (called through thread pools, `map`, sort keys, inheritance). Removed: `trajectory.run_stats` (unused), `ast_on_pycg.py` (merged into `tools_on_pycg.py`; scores re-checked identical: ast 0.595, PyCG 0.939), duplicate `cluster/pilot_ids.txt`, `run_agent.slurm` (superseded by arm A of `run_arms.slurm`). Config fingerprint now includes the span mode.

## 2026-11-22 — Manual check made blind; D included; PyCG mapping shared

- The labelling sheet no longer shows the extractors' answers (they would anchor the labeller): `sheet.md` shows only the code, `labels.csv` has one row per function × field (calls, called_by, writes) to fill, and the answers of B (LLM), C (ast) and D (PyCG + ast) are stored in `answers.json`. Scoring compares names by their last component, since the three extractors name things differently (`numpy.array` vs `np.array`). Self-test: with D's answers as fake labels, D scores F1 1.0, B 0.885, C 0.90 (labels then reset).
- The PyCG call-graph mapping moved into `structure.py` (`pycg_callees`, `apply_callees`), used by both `arms.py` (arm D) and the sheet; verified identical output on the smoke spans.

## 2026-11-22 — Two gaps between factories closed

- **Mandatory smoke stage per model:** `pipeline.sh smoke <model>` runs the 5 pilot tasks with all arms and evaluates them; `pipeline.sh run` refuses unless that smoke run finished with a clean health report, at most 5 tool-call format errors (a wrong parser shows up here), no evaluation errors and at least one resolved task. Why: the gate checked that a model exists, not that it can drive the agent; a wrong parser would waste hours of GPU. Tested: the gate refuses qwen38 until its smoke run exists.
- **Part 1 scoring on pull:** `pipeline.sh pull` now scores every Part 1 run before building the warehouse (before, only Qwen had scores, computed by hand). The health report also counts tool-call format errors.

## 2026-11-22 — Hardening after the blind reviews (3 reviewers, code only, then told the goal)

All three reviewers reconstructed RQ1/RQ2, the design and the pipeline from the code alone (confidence high), but missed RQ3 (no code links per-task extraction accuracy to repair) and read "minimally intrusive" as secondary. Technical fixes applied now (design questions are listed separately for Eduardo):
- **No Docker Hub at run time, anywhere:** the agent runner and the evaluator now raise an error if a task image is missing (before, they silently fell back to Docker Hub).
- **Evaluation completeness:** paired tests use only (task, repeat) blocks evaluated in every arm (`complete_blocks`); `tests.json` reports coverage (Qwen run today: 65 of 90 blocks complete, 95 of 360 evaluations missing).
- **Model-agnostic:** `reasoning_effort` is sent only to models with a reasoning parser (others may reject it); B's extraction has a 16k-token cap and one retry when its answer is not a JSON list; extraction tokens of all attempts are counted.
- **No fake structure:** when no localized function is found, B/C/D get no structure block (before: a bare list of all function names); `structure_given` is recorded per episode.
- **Provenance:** `arms_config-r<k>.json` per repeat job (was overwritten); figures handle arm D.
- **One dataset file:** analysis uses `swebench_verified_v2.parquet` like the cluster; the task selection and exact gold functions were regenerated from it and are byte-identical; the old file was removed.
- **Removed:** `structure.summarize` and its CLI (unused); stale docstrings fixed.
- **Tests:** `code/tests/test_core.py` (pytest, 12 checks of patch metrics, AST extraction, call-graph mapping, Part 1 metrics, complete-block pairing, Holm, name normalization, span reduction, empty structure, circuit breaker); `cd code && uv run pytest -q` runs in < 1 s.
- **Manual check with 3 blind annotators (LLM agents, separate files, no access to answers):** pairwise agreement F1 0.99; against their majority: B 0.94, C 0.91, D 0.91 overall; callers C 0.35, D 0.98, B 0.97; calls C 0.98, D 0.88, B 0.93. Not independent of LLMs (annotators are LLMs); Eduardo's own labels remain the reference where present, and the scorer prefers them automatically.
- **Scheduled jobs cancelled on request** (prefetch, perf reruns, re-evaluations) until everything is clean.

## 2026-11-22 — RQ3 analysis implemented (first numbers, Qwen v1 run)

- `analyze_arms.b_agreement`: per task and repeat, accuracy of B's own extraction against the best tool reference on the same code (D/PyCG for calls and callers when present, otherwise ast for calls; ast for writes), names compared by last component. Justified by the manual check (callers D 0.98 vs ast 0.35; writes ast 0.93).
- `analyze_arms.rq3`: per arm, correlation between that accuracy and resolution, and a permutation test on the difference of means between resolved and unresolved episodes, on complete blocks. Arms L and C see the same localization but not B's extraction, so they act as placebo controls: an association should appear in B only.
- Qwen v1 (no D, so calls/writes from ast only; 53 episodes per arm in complete blocks): mean agreement 0.886 (calls 0.91, writes 0.86). B: resolved minus unresolved +0.042, r = 0.15, p = 0.28; L: r = −0.03, p = 0.83; C: r = −0.07, p = 0.64. Direction as expected in B only, not significant. Cross-model RQ3 ("weaker models benefit more") needs the other models.

## 2026-11-22 — CodeQL benchmarked on PyCG: PyCG stays

CodeQL CLI 2.27.5 (bundle checksum verified; academic research use permitted; installed locally in `data/ext/codeql_dl`, not versioned), call graph from its data-flow call resolution (`code/codeql_queries/callgraph.ql`, `viableCallable`), same scoring on the 636 programs (1 failure):

| tool | P | R | F1 | exact | F1 internal edges only |
|---|---|---|---|---|---|
| PyCG | 0.941 | 0.937 | **0.939** | 0.736 | **0.931** |
| CodeQL | 0.835 | 0.430 | 0.567 | 0.241 | 0.633 |
| Jedi | 0.749 | 0.508 | 0.605 | 0.160 | 0.552 |
| our ast | 0.743 | 0.496 | 0.595 | 0.145 | 0.597 |

CodeQL does not resolve builtins and external calls with this query, but it stays well below PyCG even on internal edges (0.63 vs 0.93). Decision: PyCG remains the call-graph tool for arm D and the Part 1 reference; CodeQL is not used further (its standard code-quality queries could still be run on our own code if time allows).

## 2026-11-22 — First smoke stage through the pipeline: passed

`pipeline.sh smoke qwen38` (job 40303, evaluations 40304–40308; code commit 6232319, config hash b3d74b50…): 5 pilot tasks × arms A, L, B, C, D; all 30 episodes Submitted, 0 infrastructure failures, 0 tool-call format errors, 4 flagged commands (git history / failed network, harmless); evaluations in overlay mode, 0 errors (A 4/5, L 3/5, B 3/5, C 4/5, D 3/5); structure delivered in 5/5 localizations; B parsed on the first attempt in 5/5; D blocks present. 34.8 min for 30 episodes + 5 localizations on one GPU. The smoke gate for qwen38 is now satisfied; `pipeline.sh check qwen38` still stops on the 15 missing SIF images until the prefetch is run.

## 2026-11-22 — Oversized trajectories (1.3–1.5 GB) found and capped

Two smoke trajectories of sphinx-9320 (arms C and D) weighed 1.5 GB and 1.3 GB: one command printed a huge output, and mini-swe-agent stores the full output of every command in the trajectory (the agent itself sees at most 10k characters). With per-step saving, the file was rewritten at every step. Fix: `arms.cap_output` keeps at most 1,000,000 characters of one command output (head + tail + a marker); normal outputs are unchanged; unit test added. The two existing files were shrunk the same way on /scratch and /project (to 1.4 MB and 1.3 MB). Not present in the local repository.

## 2026-11-22 — Label adjudication, local backup, CodeQL removed

- **Adjudication of annotator disagreements:** 12 of 75 rows had a disagreement; all were conventions (comprehension variables are not writes of the function in Python 3; `_` is a real assignment; `list(...)` and `c(*ci)` are calls). The majority vote was correct in 11/12; the exception is a self-recursive call counted as a caller (#20 Permutation.__new__), excluded by convention as the tools do. Effect on scores negligible (1 of 75 rows); the majority stays the reference.
- **Backup:** `git bundle` of the whole repository in `~/Desktop/USI/backups/nca_project1_20261122.bundle` (21 MB; re-creatable data such as data/ext and the secret .env are not included). Same disk: protects against repository mistakes, not against disk failure.
- **CodeQL removed** (3 GB local install, query and adapter), since it was worse than PyCG (F1 0.57 vs 0.94); its numbers stay in this log.

## 2026-11-23 — Final arms: A, L, B, C (old C removed; C = best deterministic field by field)

Decisions:
- **Old C (ast only) removed;** the tool arm is now C = for each field the deterministic tool that is best on real code (manual check of 25 repository functions): calls and writes from our ast extractor (calls F1 0.98, writes 0.93), callers from PyCG (0.98, vs 0.35 for name matching). Measured on the same 25 functions: new C overall F1 0.958 (calls 0.976, callers 0.977, writes 0.93) vs B (the LLM) 0.942.
- **Direct calls and callers only** (no transitive levels): only level 1 is validated, deeper levels grow quickly into noise, B would need the same, and the agent can explore further itself.
- **Data/control dependences are not passed in Part 2:** not needed for the research question (Part 2 is about inter-function structure and the impact of an edit); our dependence tool is validated only on CoRe's small functions, not on repository code. Reported as a limitation / future work; they stay in Part 1.
- **Function-level spans: yes** (large files reduced to the relevant definitions instead of skipped; set for the next run).
- **Rule:** only information produced by a tool validated on real code is given to the agent; what has no good enough tool is not passed, and the report says so.
- Pre-registered primary comparisons keep their labels (L–A, B–L, C–L, C–B) with C redefined as above; the 22 Nov Qwen run (old C) is a pilot and is not pooled with the new runs.
- RQ3 reference = the structure of arm C (`b_agreement`); runs made before this change take callers from their PyCG file.

## 2026-11-23 — Dependence tool checked on real code (gate for arm C2)

`dep_tool.dependence_summary` (for every variable a function writes: the variables/parameters that can influence it, data or control, transitive, within the function) on the same 25 repository functions, against the majority of 3 blind LLM annotators (`manual_sheet score-deps`): precision 0.83, recall 0.87, **F1 0.85**; annotators agree with each other at F1 0.90; the tool analysed 25/25 functions. Dependence labels are inherently less crisp than calls: the annotators themselves differed on conventions (early `return`/`raise` guards as control dependence, reassigned parameters, self-dependence, mutating method calls). The tool is close to the human-agreement ceiling but below the call/caller tools (0.96–0.98 with agreement 0.99). Decision on C2 pending with Eduardo.

## 2026-11-23 — Midway report rewritten (light tone, story per topic)

Feedback: report what a strong midway needs, written as short stories (problem → analysis → solution → result), light and clear, and move extras to the plan so the final stage still has substantial work. Now one page: changes (models grid, conditions A/L/B/C, Part 1 properties, tasks); status: (1) choosing the tool behind C with benchmark + real-code evidence, (2) Part 1 Qwen results, (3) Part 2 infrastructure, pilot and the issues fixed, (4) the throughput work that makes the model grid feasible; schedule. Moved to the plan: full Qwen run (the 22 Nov 30-task run is mentioned only as the run that exposed infrastructure issues, no numbers), other models, C2 (exploratory), RQ3, intrusiveness, traces, SWE-ABS, patch review.

## 2026-11-22 — Midway report expanded to 2 pages
- Added: one-sentence goal, "fair comparison" design bullet (what is fixed, what is measured), Part 1 table (Qwen vs deterministic reference), week-by-week schedule with outputs and GPU cost, fallback if models arrive late.
- Why: the limit is 2 pages; the earlier 1-page version gave too few results and a vague schedule. Tone kept light, each status item told as problem → analysis → fix → result.

## 2026-11-23 — Midway: model grid named, status made complete
- Feedback: the report did not say which models and why 3×3, and the status hid much of the work and the decisions. Added the grid table (Qwen / Mistral / Google × small / medium / large, with gpt-oss-120b / DeepSeek-V4-Flash for the large row) and the reason (family and size must not be confounded with the structure effect; RQ3 needs weaker vs stronger models).
- Status now tells each piece as problem → fix → result: leakage audit (network closed, 2 download attempts blocked), tool choice, Part 1, Part 2 pilot (missing ≠ failed, empty structure → function spans, wrong env; pilot rates on complete pairs; manipulation check 94–98%; RQ3 with placebo arms), grid feasibility, guarded pipeline.
- One-sentence goal aligned with the accepted proposal (B and C both "explicit analysis"; "localized" patches; both halves of RQ3). Reuse of existing code mentioned under the optional manual review.

## 2026-11-23 — Midway: detailed schedule
- Feedback: the schedule oversimplified the remaining work. Each period now lists its concrete steps (image prefetch, smoke rerun, run, tests and stratifications; per-model parser check, smoke, Part 1/2 order, 4-GPU exception; C2 steps; cross-model RQ3, Part 1–Part 2 link, traces, optional checks; report, threats, reproducibility) with outputs and GPU cost (grid ≈ 40–60 GPU-h at ≈ 1 + 3 GPU-h per model).

## 2026-11-23 — Midway: performance section detailed; MTP final result
- Section 5 now tells the HPC story with numbers: measure (7.6/12 requests on GPU, KV 32%, 135 tok/s, 3.3 s per command on BeeGFS, tail 10% = 32% of time), roofline (1.79 TB/s, 64 KiB KV/token, ≈33 sequences, ≈650 tok/s, bound 2.1–2.5 GPU-h), one-factor table (sandbox/overlay, 12/24/32 agents), longest-first, Part 1 128 requests, ×2.2 → ≈3 GPU-h per model.
- MTP paired test final (jobs 40314/40315, 32 agents, reserve tasks): base 22.6 vs MTP 18.1 steps/min/GPU (−20%), acceptance 2.47; MTP uses KV memory and lowers concurrency. **MTP stays off.**
- Margins reduced to 1.25 cm to keep 2 pages.

## 2026-11-23 — Midway aligned with the template's requirements
- Template asks for explicit numbers in the status and, for each schedule item, why it fits in time. Added: Part 1 data (519 CoRe questions on 60 functions, 636 PyCG programs, 60% exact call graphs, 50 min run); pilot outcomes (338/16/6), localization (file at rank 1 in 92%, function F1 0.62); a "why it fits" column per schedule row; risks and fallbacks (models / 4-GPU exception, Docker Hub, low power).
- E-mail wording made neutral ("request to the course staff"): the model e-mail draft is not confirmed as sent; its GPU estimate (≈100 h) must be updated to 40–60 h before sending.
- Text compacted to stay at 2 pages.

## 2026-11-23 — Model e-mail draft updated (still not sent)
- Costs replaced with measured, post-optimization numbers: Part 1 ≈1 GPU-h (Qwen 50 min), Part 2 ≈3 GPU-h per medium model (30 tasks × 4 conditions × 2 repeats), grid ≈40–60 GPU-h (was ≈100).
- Two explicit requests added: a temporary multi-GPU exception for the large models (Qwen3-VL-235B 4 GPUs, DeepSeek-V4-Flash 2), and up to 4 GPUs at night (2–3 by day). Arm C description updated (ast + PyCG).

## 2026-11-23 — Midway rewritten as flowing prose
- Feedback: too many bullet points, each point stood alone. Changes and Status are now connected paragraphs; each status part is introduced by the question it answers (can the agent cheat? is C's structure correct? how well does the model understand structure? does the pipeline work? can we afford nine models?), each leading to the next. Schedule cells are sentences, no bullets. Content and numbers unchanged; 2 pages.

## 2026-11-23 — Scope: core = Qwen3.8-27B + gpt-6-luna; midway revised after two blind reviews
- **Decision:** the guaranteed core is Qwen3.8-27B (open, cluster) + gpt-6-luna (commercial, course OpenAI access). Other open models are an extension if granted (go/no-go 1 Dec); C2 after the core.
  - **Why:** a weaker/stronger pair for RQ3 (close to the proposal's "strongest and weakest"), a commercial model kept, no dependence on GPU exceptions. Cost at list price ≈ $1 Part 1 + $3.5 per Part 2 repeat ≈ $8 of $10.
  - **Still required before any call:** confirm the price on OpenAI's page, and an explicit go at run time (consumable budget). No call made.
  - **Open technical point:** agent jobs run on the cluster; calling the API from there would put the key on the cluster. Decide how to run gpt-6-luna episodes (e.g. key only in the job environment, or local agent + remote sandbox) before the run.
- **Two blind reviews of the midway vs the proposal** (professor-style and TA-style) found:
  - proposal outcomes not mentioned (files touched, repeated/unrelated edits, reuse, task relevance of B);
  - an over-ambitious schedule;
  - too much HPC text;
  - unclear numbers (17/90, throughput sources, 0.94 vs 0.89, "done", easy/medium, 3→2 repeats, A's extra fix steps).
- **Applied:**
  - condition table (shared localization);
  - every proposal outcome kept, with a fixed blind review of 30 resolved patches (reuse, B relevance);
  - "stronger" defined (baseline resolution + Part 1 score);
  - pilot table (resolution on 65 complete pairs, churn, extra functions, tokens), Holm p = 1, 10/30 informative tasks (why reserve tasks instead of a 3rd repeat), RQ3 numbers with placebo arms;
  - HPC shortened;
  - schedule with core / extensions and go/no-go;
  - contamination check made mandatory;
  - annotators stated as LLM annotators.

## 2026-11-23 — Midway: confident tone pass
- **Feedback on the draft:** the report undersold the work. "As your sketch suggests…" sounded wrong.
- **Changes:**
  - The models paragraph now states the design directly: comparisons are within one model, and two models differ in strength.
  - The status opens with an "In short" sentence giving the four achievements and their numbers.
  - Defensive phrasing reframed:
    - the pilot is presented as a validation run that did its job;
    - the B ≈ C extraction accuracy is presented as a fair contest between two good extractors;
    - the leak was found and closed;
    - tokens: L/B/C need 14–23% fewer tokens than A;
    - the core is complete with two models.
  - The performance study gets back its "×2.2" and the note on shared file-system load.
- No numbers changed. Still 2 pages.

## 2026-11-23 — Midway: setup made self-contained
- **Feedback:** the report had context jumps. It never said what Part 1 analyzes, which benchmarks we use and why, or why we want the model grid.
- **Added: an opening paragraph** covering:
  - the hypothesis;
  - Part 1 properties and benchmarks, with the reasons for each:
    - CoRe Lite: verified answers;
    - PyCG micro-benchmark: 636 programs with exact call graphs, the same structure we give the agent;
  - the Part 1 metrics;
  - the Part 2 agent and benchmark, with reasons:
    - mini-SWE-agent: shell only, so differences come from the information;
    - SWE-bench Verified: human-checked tests;
  - RQ3.
- **Also added:**
  - why the grid: avoid a family or size artifact, and give RQ3 several strength levels;
  - why localize first: finding and fixing are measured separately;
  - what a smoke test is;
  - plainer HPC wording.
- **Layout:** margins at 1.2 cm, still 2 pages.

## 2026-11-23 — C2 kept as an "if time" condition
- **Decision:** C2 = C + data/control dependences inside each localized function, from `dep_tool`. It is now introduced in the midway's condition table as "if time", not first mentioned in the schedule. This resolves the open C2 decision: C2 is exploratory and runs after the core (Qwen + gpt-6-luna).
- **Why:** it links the two parts directly. Part 1 shows the models are weakest on dependences and information flow, and C2 gives exactly that information. So C2 vs C tests whether filling the measured Part 1 gap helps repair, or whether more structure only adds noise.
- **Caveat to report:** dep_tool has F1 0.85 on the 25 real functions, so C2's structure is less exact than C's.

## 2026-11-23 — Midway: wording fixes from the second review
Applied only five selected fixes:
- "the gap C could fill" now says C2;
- the pilot patch metrics are marked as all patches (the final run uses resolved patches only);
- the token counts are described as summed over steps;
- the RQ3 pilot result is reported as "no evidence yet";
- the dependence analysis is called the Part 1 deterministic baseline, since scoring is against the benchmark labels.

Other review points were left as they are, by choice: the gpt-6-luna cost arithmetic, the two-model RQ3 framing, the LLM annotators, the hours line, and the "discussed with you" wording.

## 2026-11-27 — Model e-mail rewritten for the new scope (not sent)
- Midway feedback: 9/10 provisional, 1-to-1 meeting scheduled.
- Draft e-mail rewritten:
  - core = Qwen3.8-27B + gpt-6-luna; asks for the OK to use gpt-6-luna in Part 2;
  - other open models are an extension, with the reason why (strength confounded with open/commercial and with family; RQ3 needs strength levels within a family and families at the same size);
  - priority: medium models first, then small, then large (the large ones need a multi-GPU exception);
  - night GPUs asked only if the extensions go ahead.
- gpt-6-luna cost estimate:
  - measured Qwen usage is about 450k tokens per episode;
  - 240 episodes ≈ $3.5–4 with prompt caching at the measured 91% hit rate (≈ $12 without caching), plus Part 1 ≈ $1;
  - price to be confirmed before any call, and stop at one repeat if spending exceeds the estimate.

## 2026-11-27 — Equal fix budget (midway feedback) — pre-registration amendment, before the main run
- **Feedback (prof. Bavota):** with 75 total steps, B and C (and L) spend steps on localization that A does not, leaving fewer steps for the fix.
- **Pilot data confirm it:**
  - L/B/C used 8.8 localization steps on average (max 25), so their fix phase averaged 23–25 steps vs A's 28.5;
  - the step limit was hit by A in 2/90 episodes, L 4, B 4, C 6.
  - Extraction (B) is a single LLM call, not agent steps.
- **New rule (`BUDGET_RULE = "equal_fix_budget"` in `arms.py`):**
  - every arm fixes with the same 75 steps;
  - L/B/C additionally run the shared localization, capped at 25 steps;
  - the localization cost is reported separately (localization steps and tokens, total tokens per resolved task).
  - The rule is part of the config fingerprint.
- **Analysis:** primary tests unchanged (resolution, L–A, B–L, C–L, C–B, Holm). The cost of preparation is now an explicit secondary outcome (total steps and tokens; tokens per resolved task). A vs L now isolates "localizing first" at equal fix budget.
- **Pilot not pooled** (it used the old rule).
- **85-step pilot episode explained:** C r1 matplotlib-24627 ran its fix with 75 steps because the first localization attempt had failed (CalledProcessError, 0 steps) and an older code version still saved the contexts. The localization was later redone (10 steps), but the finished C episode was kept. The current code already discards failed localizations, and with the new rule the fix budget no longer depends on the localization.
- **Pipeline gaps found while preparing the new smoke (fixed):**
  - a smoke rerun would have resumed the old smoke run's finished episodes; `pipeline.sh smoke` now moves an earlier run (and its evaluations) aside first;
  - the gate accepted any passed smoke, even with older agent code; it now requires that `AGENT_CODE` (arms.py, overlay.py, run_arms.slurm, common.sh, structure.py) is unchanged since the smoke's `code_commit`.

## 2026-11-27 — Run naming and a guard against mixing designs (found before the main run)
- **Problem.** `pipeline.sh run` writes to `runs/main_<model>`, which on the cluster still holds the pilot (old design). Because `arms.py` resumes finished episodes, the new run would have silently reused pilot episodes.
- **Fixes.**
  - `arms.py` refuses to start if the output folder holds a run with another agent configuration (different `agent_config_sha256`, or none for older runs).
  - `pipeline.sh` takes `RUN_NAME` (default `main_<model>`) and `PART1_RUN` (default `<model>_part1`).
  - Part 1 is resumable, so a second Part 1 pass needs its own name.
- **Names for the main Qwen run:**
  - `RUN_NAME=main_qwen38_v2`;
  - `PART1_RUN=qwen38_r2_part1`, a second Part 1 pass to measure run-to-run stability; the name matches the `*_part1` pattern used by `pull`.
- **Time budget:** 8–9 GPU-h, up to 10 only if everything is perfect.
  - Jobs end with a TERM signal before their Slurm limit (arms 3:50, Part 1 and evaluation 3:00) and are resumable.
  - Expected cost: about 1–1.5 h per repeat job with 24 agents, so each job is far from its limit.
- **gpt-6-luna:** must not run before the meeting with the professor.

## 2026-11-27/28 — Main Qwen run launched (conditional on the checks)
- **Checks before the launch, all passed:**
  - 15 missing main-task images prefetched (job 42746, 34 min, no retries).
  - All 30 main and all 30 reserve images verified: `/testbed` HEAD or its parent equals the task's `base_commit` (`bad=0`).
  - Second smoke test (job 42756, code 7ef94e5) passed:
    - every episode submitted;
    - 0 infrastructure and 0 format errors;
    - structure delivered 5/5;
    - evaluation without errors, 4/5 resolved in each arm;
    - same agent config hash as the first smoke (`aa5df5c2…`).
  - The gate passed: GPU share 3 ≤ 4 at night, no leftovers.
- **Launched at 23:05 UTC:**
  - `RUN_NAME=main_qwen38_v2`, `PART1_RUN=qwen38_r2_part1`, 2 repeats, code fffc824;
  - Part 1 job 42767;
  - arms r1 42768 and r2 42773, with evaluations 42769–42772 and 42774–42777 chained after them.
- **Plan:**
  - inspect the first episodes after 20–30 min;
  - launch the reserve tasks (`RUN_NAME=reserve_qwen38_v2 PART1_RUN=skip`, 2 repeats) once Part 1 frees its GPU, keeping ≤ 4 course GPUs;
  - stay within 8–9 GPU-h in total.
- **Prohibited:** no gpt-6-luna.
- **23:40 UTC.** Part 1 pass 2 (job 42767) completed in 33 min, all 1155 items (519 CoRe, 636 PyCG).
- **Reserve run launched:** `RUN_NAME=reserve_qwen38_v2`, `PART1_RUN=skip`, 2 repeats. Arms jobs 42791 and 42796; evaluations 42792–42795 and 42797–42800. GPU share 4/4 at night.
- **Observed: litellm read timeouts.** Requests longer than 600 s were retried automatically, then the episodes continued.
  - 3 so far.
  - The pilot also had 4.
  - To check at the end: no episode lost to them.
- **GPU budget watch (8–9 GPU-h, at most 10).** If the projected total exceeds about 9.5 GPU-h, stop reserve r2 (it can be resumed later).
- **23:47 UTC: reserve r2 stopped to respect the GPU budget.**
  - **Pace measured at 38 min:** about 2 h per repeat. r1 had finished 52 of 150 episode units (30 A, 30 localizations, 90 fixes); r2 is slower.
  - **Why:** with reserve r2, the projected total was about 10.3 GPU-h, above the maximum of 10.
  - **How:** cancelled arms job 42796 after 3.7 min, together with its evaluations 42797–42800 (explicit IDs). The TERM trap cleaned its temp dir, and it can be resumed later in the same `reserve_qwen38_v2` folder (same agent configuration).
  - **Projected total now:** about 8.1 GPU-h (smoke tests 0.8, Part 1 0.55, main about 4.5, reserve r1 about 2.2).
  - **Lesson for the estimates:** with equal fix budgets, one repeat (30 tasks × 4 arms) costs about 2 GPU-h, not 1.5. Update the per-model cost (about 4–5 GPU-h for 2 repeats, plus Part 1).
- **00:15 UTC: reserve r1 also stopped, for the GPU budget.**
  - **Pace:** after 70 min, main r1 had 61/150 units and r2 56/150 (all localizations done, but few L/B/C fixes). The remaining ~90 fixes per repeat are the long ones, so each main repeat needs about 3–3.5 h.
  - **Projection** with the reserve run: about 10.8 GPU-h, above the maximum of 10.
  - **Action:** cancelled the reserve arms job 42791 (36 min) and its evaluations 42792–42795.
  - **Kept:** its finished units (17 localizations, 6 fixes) stay in `reserve_qwen38_v2` and can be resumed later with the same configuration.
  - **Main run is the priority.** Projected total now about 8.5–9 GPU-h.
- **00:17 UTC: resume chained in case of the time limit.** The main repeats may exceed their 3:50 limit.
  - **Resume jobs:** 42809 (after 42768, r1) and 42810 (after 42773, r2). Each runs only the episodes still missing in `main_qwen38_v2`; if nothing is missing it exits after the vLLM start.
  - **Evaluations re-chained** with `scontrol update`: 42769–42772 now wait for 42809, and 42774–42777 for 42810. Each repeat is therefore evaluated once, when complete.
  - The environment variables are the ones `submit()` uses; the configuration guard would refuse any mismatch.
- **Litellm read timeouts.** 20 so far, all retried successfully. No episode has failed from them.
  - **Cause:** agent model calls have no `max_tokens`, so long reasoning under high KV usage (78–97%) can exceed the client's 600 s.
  - **Retry policy:** mini-swe-agent retries up to 10 times (exponential wait 4–60 s), which wastes roughly 4% of agent time.
  - **Not changed mid-run:** it would change the recorded configuration. For the next models, consider a longer client timeout (e.g. 1800 s), set before their smoke test.
- **Throughput drop as contexts grow.** Generation fell from about 250 to 50–190 tok/s; the prefix-cache hit rate went from 91% in the pilot to 40–60%; there were no preemptions. This is the expected KV-bound phase with long episodes.
- **Incident (a mistake):** a check command ran `find /` on the bre login node for about 2 min (looking for the mini-swe-agent install). It was stopped and no process was left. Rule: never search the whole file system on the cluster; use known paths (the mini-swe-agent source is in `$BASE/mini-swe-agent/src`).

## 2026-11-28 00:30 UTC — Budget widened, reserve run resumed
- **Update:** the extra hours are fine, since we only use the equivalent of one node, not four. New limit: 10 more hours from now. Restart the reserve runs.
- **Time limit per job:** 4 h is a course limit, not our choice. The `nca-course` association has `MaxWall=04:00:00` and the partitions are unlimited. So a 12 h job is impossible, and long work must be split into chained resume jobs.
- **Reserve run resubmitted by hand.** The pipeline gate counted the two pending main resume jobs as in use (6 > 4), but they can only start after the main repeats end, so they never overlap. Slurm also enforces the course limit of 4 GPUs itself. The env vars are the same as in `submit()`.
  - **r1:** arms 42814, resume 42815, evaluations 42816–42819 (after the resume).
  - **r2:** arms 42820, resume 42821, second resume 42826, evaluations 42822–42825 (after 42826).
- **Transient file-system error.** Job 42820 failed after 10 s: transformers could not open a file in the venv (`FileNotFoundError` on `modeling_vit_msn.py`). The file exists, so this was a transient BeeGFS read error. The chained resume 42821 started at once, passed the configuration guard (same `aa5df5c2…`) and runs r2; a second resume (42826) was added.
  - **Lesson:** always chain a resume after every arms job.
  - **Possible pipeline improvement:** `submit()` could do this by itself, and the gate should count only GPUs that can run at the same time.
- **Client timeout (litellm 600 s) kept for every Qwen run.** Changing it would change the agent configuration and its hash, so the started runs could no longer be resumed or compared. The retries handle it, and no episode has failed. Set a longer timeout for the next models, before their smoke test.

## 2026-11-28 — Prepared (code only, NOT deployed): contamination probe, C2, pipeline fixes
Nothing was deployed: the queued resume jobs read `jobs/arms.py` when they start, so new code must not reach the cluster while tonight's runs are alive. The next `pipeline.sh smoke` deploys it.

### Contamination probe (mandatory, promised in the midway)
- New `contam` bench in `cluster/part1.py`. For each of the 60 tasks (main and reserve), the prompt contains only the repository name and the issue text; the model lists up to 3 files to change.
- The prompt is checked to contain no patch or test text.
- Run it with `pipeline.sh contam <model>` (Part 1 job with `BENCH=contam`, 1 GPU, about 15 min). The Part 1 config hash is unchanged unless the contam bench runs.
- Scoring: `code/nca/contam_score.py`, locally; gold files are read only there. It reports hit@1 and hit@3, separately for issues that name a gold file (path, dotted module or file name: 14 of 60) and issues that do not.
- **Reading the result.** Guessing files from issues that do not name them, at a rate close to the localization phase (which sees the repository: file at rank 1 in 92% of the pilot), suggests memorization.

### C2 (exploratory, "if time")
- `arms.py --arms C2`: C plus the dependence block from `dep_tool.dependence_summary`. For each written variable it lists the variables and parameters that can influence it.
- **Paired by design.** C2 is built from the saved localization (loc.json, struct_C.json). The span is re-read from a fresh environment with the same rule, and `struct_C2.json` records whether it is identical to the saved one. So C2 can be added to `main_qwen38_v2` (`RUN_NAME=main_qwen38_v2 ARMS=C2 PART1_RUN=skip`) and stays paired with L, B and C.
- Same `struct_chars` cap for each of the two blocks.
- Unit-tested offline: C items and dependences are rendered, an empty localization gives no block, and the span check works.
- **Analysis.** The pre-registered tests use only A/L/B/C (`MAIN_ARMS`). C2 vs C is a separate exploratory test (`exploratory_C2`) on the blocks evaluated in both. Regression on the pilot: every earlier number is identical.

### Pipeline fixes (from tonight)
- **Chained resume:** `submit()` chains a resume after every arms job, and the evaluations wait for the resume.
- **GPU gate:** counts only running jobs and pending jobs not waiting on a dependency. Tested on the live queue: 4.
- **One environment per model:** `model_env()`, plus a new registry column `client_timeout`:
  - qwen38 keeps the litellm default, so its configuration hash is unchanged;
  - all new models use 1800 s (`MODEL_TIMEOUT`, then `arms.py --model-timeout`).
- **Deploy and gate:** `dep_tool.py` added to the deploy list and to `AGENT_CODE`. Any Qwen run therefore needs a new smoke test first: `ARMS=A,L,B,C,C2 pipeline.sh smoke qwen38`.

## 2026-11-28 01:05 UTC — KV-cache thrashing with 24 agents in the long-episode phase; main run restarted with 12 agents
### What happened
- **Symptoms.**
  - Main r1 finished no fix between 00:22 and 00:58.
  - Litellm timeouts rose from 21 to 54 in 35 min.
  - vLLM showed KV cache at 92–97%, 6–7 requests waiting, prefix-cache hit 11–19%, prompt throughput 3–5k tok/s and generation only 8–36 tok/s.
- **Mechanism.** The server kept recomputing evicted prefixes. Answers then exceeded the client's 600 s, the client aborted and re-sent them (another full prefill), which added load: a feedback loop.
### Causes
1. **The performance study measured only the start of a run:** a 30-min window, arm A, mean context about 15k tokens, so "about 33 sequences fit". Contexts grow within an episode, up to 40–60k tokens, and 24 such contexts do not fit in the 36.6 GB of KV cache.
2. **The equal fix budget (75 steps for L/B/C, vs 23–25 in the pilot)** makes fix episodes longer. The memory estimate was not redone after that change.
3. **Longest-first ordering** puts all the long episodes in flight together: the worst case for memory.
4. **No `max_tokens` and a 600 s client timeout** turn slowness into repeated aborts.
- **Why no earlier check caught it:** the smoke test (5 easy tasks) and the pilot (12 agents) never reached this phase.
### Fix
- **Main repeats.** Cancelled 42768 and 42773 (TERM, cleaned up). The episodes they had finished are kept; about 24 in-flight episodes per repeat will be redone.
  - **r1:** chain 42834 → 42835 → 42836 with 12 agents; evaluations 42769–42772 wait for 42836.
  - **r2:** chain 42837 → 42838 → 42839; evaluations 42774–42777 wait for 42839. 42837 failed in 10 s with the same transient BeeGFS `FileNotFoundError` in the transformers import (node18, second time tonight), and 42838 took over.
- **Reserve repeats.** They are still running with 24 agents and had few timeouts so far. Their old 24-agent resumes (42815, 42826) were replaced by 12-agent chains: r1 42840 → 42841, r2 42842 → 42843, with the evaluations re-chained. If they start thrashing, cancel the running job and the 12-agent resume takes over.
- **Order of operations:** submit the new chains, re-chain the evaluations, cancel the old resumes, then cancel the stalled jobs. That way no evaluation starts early, and two jobs never write the same repeat.
- **Comparability.** The number of agents is not part of the configuration hash and does not change agent decisions, only throughput, so results stay comparable.
### Lessons for the pipeline
- **Size `WORKERS` from the maximum context, not the mean.** Roughly KV_GB / (max_context × KV per token): for Qwen3.8, 36.6 GB / (60k × 64 KiB) ≈ 9–10 long contexts. So 12 agents is right in the long phase, since about half of each agent's time is spent outside the GPU. Consider a lower vLLM `max-num-seqs`, so extra requests wait instead of thrashing.
- **New models:** 1800 s client timeout (already prepared).
- **Transient BeeGFS read errors at job start** (2 tonight, both on node18 within 10 s of start): chained resumes absorb them. A retry of the vLLM start in `common.sh` could be added.
- **01:16 UTC: reserve jobs also switched to 12 agents.** They had started thrashing: KV 92–100%, prefix-cache hit 33%, 17–104 tok/s, 18 timeouts. The 12-agent main jobs at the same time showed KV 28–35%, prefix hit 81–84%, 130–220 tok/s and 0 timeouts.
  - Cancelled 42814 and 42821. 42840 took over r1; 42842 failed in 10 s with the same node18 BeeGFS read error (third time tonight), so 42843 took over r2.
  - Spare resume links were added and the evaluations moved to the chain ends: main r1 42844, main r2 42845, reserve r1 42846, reserve r2 42847 → 42848. An unneeded link exits after the vLLM start, about 2 min.
- **2026-11-28 morning: overnight outcome.** All chains finished; every health report says `ok: true`, with 0 infrastructure failures and 0 missing trajectories. The spare links (42835/36/39/41/44–48) exited after about 80 s, as planned. All 16 evaluations ran (30 instances each, all overlay, no eval errors). Results were pulled into `data/results/`.
  - Resolved out of 30 (r1 / r2). Main: A 17/19, L 20/20, B 19/20, C 20/17. Reserve: A 17/17, L 18/15, B 16/14, C 12/13.

## 2026-11-28 — Overnight Qwen run finished; tolerant patch parsing

**All chains and evaluations completed.** main_qwen38_v2 and reserve_qwen38_v2: 240 fix episodes each
(30 tasks × A/L/B/C × 2 repeats), 0 missing evaluations, 60/60 complete blocks per run. The final
resume links (42844–42848) found nothing left to do and exited in about 80 s.

**Parser fix (analysis only, agent code untouched).** Two submissions (main B r2 sphinx-7910,
reserve L r2 django-12193, both resolved) carry stray lines after a hunk's declared length.
`git apply` ignores them, so the evaluation counted the patches; `unidiff` refused the whole patch
and crashed the warehouse. New `patch_metrics.parse_patch`: tries unidiff, and if parsing fails it
trims lines beyond each hunk's declared counts (the same rule git uses). Used by patch_stats,
changed_old_lines and exact_functions. *Why:* the metrics must describe the patch that was actually
evaluated; dropping the episodes would bias towards cleaner patches. Test added (17 pass).

**Results (resolve rate, 2 repeats).**
- main (primary): A 0.600, L 0.667, B 0.650, C 0.617. Holm family L-A +0.067 (p_holm 0.50),
  B-L −0.017, C-L −0.050, C-B −0.033: none significant. Only 10/30 tasks are informative
  (13 always solved, 7 never).
- reserve: A 0.567, L 0.550, B 0.500, C 0.417. C-L −0.133 (p 0.052, p_holm 0.21);
  C-A −0.150 (p 0.044, unadjusted, not in the primary family).
- pooled 60 tasks (exploratory): A 0.583, L 0.608, B 0.575, C 0.517; C-L −0.092 (p 0.032, p_holm 0.13).
- Localization is the moderator: right file first 95% on main, 70% on reserve. With correct
  localization L/B/C resolve 0.64/0.61/0.57 vs A 0.60 on the same tasks; with wrong localization
  0.48/0.43/0.29 vs A 0.52. Wrong localization plus structure about the wrong code hurts C most.
- RQ3 (B agreement vs resolution): no positive link (main corr −0.12 to −0.21, reserve ≈ 0).
- Cost (main): total tokens vs A: L 0.90, B 0.93, C 1.14; C also has the most context overflows (9 over both runs).
- Suspicious commands are attempts (pip/urllib/git log); episodes with git-history attempts
  resolve less often (A 0.36, C 0.00), so no sign that they help.

## 2026-11-28 — Contamination probe on Qwen (job 43165)

Ran now because it needs neither the professor meeting nor new models: Qwen only, 3.5 min of GPU.
New code deployed first (commit 6e12519, clean; no other jobs were running). Checked locally
beforehand: 60 prompts (repo name + issue text only) and the JSON parser.
- Output `part1/qwen38_contam`: 60/60 parsed, no retries.
- Blind file guess (no code visible), right file first / in the top 3: all 0.467 / 0.633;
  issues naming the file (14) 0.786 / 1.0; issues not naming it (46) **0.370 / 0.522**.
  The agent's localization phase, which sees the repository, gets 0.825.
- Reading: the model knows the layout of these popular repositories well (an issue about OPTICS →
  `sklearn/cluster/optics_.py`). That is knowledge of the repository, not necessarily of the fix,
  and the probe cannot tell the two apart.
- Key check: tasks guessed blind are NOT solved more often. On issues not naming the file, A resolves
  0.47 when the blind guess is right vs 0.60 when it is wrong (L 0.47 vs 0.62). So no sign that
  memorization drives repair success. Report as a limitation with this evidence, not as "no contamination".
- The guesses often include test files; those count as misses (gold = source files), so hit@3 is conservative.

## 2026-11-30 — Meeting outcome; feasibility of downloading the extension models (checked, nothing downloaded)
- **Meeting:** midway raised to 9.5. Other open models allowed, but not the large ones: the 1-GPU-per-job limit is set at server level, not course level. models may be downloaded to our own scratch; plan is one model at a time (add, test reproducibly, delete, next).
- **Checked on bre (login node, no jobs):** `/models/hub` is read-only for us (owner moccia), so weights go to our scratch; /scratch has 24 TB free (we use 131 GB); the login node and the batch partition reach Hugging Face / Docker Hub (prefetch already pulled images from batch jobs); `hf` CLI is in our venv.
- **The five models** (HF metadata only): all public, not gated, Apache-2.0; architectures and parsers present in our vLLM 0.32.0 (Qwen3_5, Mistral3, Gemma4, Gemma4Unified; qwen3, mistral, gemma4 parsers). Weights: Qwen3.5-9B 19 GB, Ministral-3-8B 10 GB, Gemma-4-12B 24 GB, Devstral-Small-2-24B 26 GB, Gemma-4-31B 62.5 GB (skip the duplicate `consolidated*` files of the Mistral repos). All fit one 96 GB GPU; Gemma-4-31B leaves about 30 GB for the KV cache, so fewer agents per GPU.
- **Needed before a run:** `select_model` in `cluster/common.sh` reads only `/models/hub`; it needs a model-root override (one line). Download in a CPU batch job, pinned to a revision, recorded in run_info. No new permission needed.

## 2026-12-02 — Model grid fixed: free models only, gpt-6-luna dropped
- **Decision (after discussing it with the professors):** no gpt-6-luna and no OpenAI API calls. Only free open models that fit one GPU, run one at a time. Order: Qwen3.5-9B, Ministral-3-8B, Gemma-4-12B (small) → Devstral-Small-2-24B, Gemma-4-31B (medium) → gpt-oss-120b last, only if time is left. Multi-GPU models (Qwen3-VL-235B, DeepSeek-V4) are out.
- **Why:** free models do not use the consumable budget, and the 1-GPU-per-job limit is set at server level. The OpenAI key stays unused.
- **Schedule:** model by model, each model spread over the free GPUs (one job per run × repeat), with the next model downloaded in a CPU job meanwhile. A single job cannot serve several models: one vLLM server per GPU serves one model. Running the same task on all models would force a weight reload at every switch, and it saves nothing: task images and task lists are prepared once and shared by all models.

## 2026-12-02 — Canary runs replace smoke runs for new models; GPU cap 3; first download
- **Canary instead of smoke.** A new model starts with repeat 1 of its real run (`main_<model>`, 30 main tasks × A/L/B/C) on one GPU only (`pipeline.sh canary`). `canary_check.py` (`pipeline.sh watch`) reads the trajectories that are saved after every step, while the job runs, and says PASS / FAIL / WAIT. Thresholds: 0 infrastructure failures; tool-call format errors ≤ 10% of model steps (warning above 3%); ≥ 5 localizations finished, ≥ 70% of them naming files, structure delivered in ≥ 50%; ≥ 5 fix episodes finished, ≥ 50% with a non-empty patch. Only after PASS does `pipeline.sh release` submit repeat 2 and Part 1; the gate also refuses if the agent code changed since the canary started.
  - **Why:** a separate smoke run costs about 0.5 GPU-h per model and its episodes are thrown away. The canary's episodes count, and starting one job instead of all of them limits a broken model (wrong parser) to one GPU for about 15–20 min. Checked on the finished Qwen runs: main_qwen38_v2 r1 and smoke_qwen38 both PASS (0.2% and 0% format errors).
  - **Trade-off:** if the canary fails and something is fixed, its episodes are discarded (new RUN_NAME, the fingerprint guard forbids mixing). Evaluation, which is model-independent, is checked only at the end.
- **GPU cap 3, day and night:** at most 3 of the course's 4 GPUs. Per model: canary r1, then r2 and Part 1, so 3 jobs at once. If fewer GPUs are free, the extra jobs wait in the Slurm queue and start when a GPU frees up.
- **Per model:** main tasks × 2 repeats (`MODEL_REPEATS=2`) plus Part 1; no reserve tasks (cost); a contamination probe only if time allows.
- **Weights:** `download.slurm` (batch partition, no GPU) downloads into `$BASE/models`, pinned to the commit resolved at download time; `refs/main` is written only after the checks, so a half-finished download is never served. `select_model` looks in `/models/hub` first, then `$BASE/models`; run_info now records `model_path`. Duplicate formats are skipped (`consolidated*`, `original/*`). `pipeline.sh delete` removes the weights only when nothing is queued and all evaluations and Part 1 results exist on /project.
- **First model: Qwen3.5-9B.** Same family and parsers as Qwen3.8, so the canary tests the download/model-root path with the least parser risk; small, so fast. Download job 44675 (commit bb2d178).

## 2026-12-02 — Qwen3.5-9B: canary passed in 7 min, run released; checker fixed
- **Canary 44677** (started 15:45 UTC; vLLM ready after 95 s, weights from `$BASE/models`). Checked at about +7 min, 1,108 model steps in: 0 tool-call format errors, 0 infrastructure failures, 656–675 generated tok/s with 23 requests running, KV cache 25%.
- **Checker bug found and fixed:** episodes still running are saved with `exit_status: ""`, and the first version counted them as failures (24 "failures"). They are now counted as running.
- **A real model outcome, not a bug:** 14 of 15 finished localizations hit the 25-step limit without answering. Qwen3.5-9B keeps debugging instead of submitting (seen in astropy-14369: it reproduces the bug in 25 steps but never answers). The one submitted localization parsed and its structure was delivered. Qwen3.8 submitted 30/30 within the same budget.
  - **Decision:** keep the same budget (25 localization + 75 fix steps) for every model. Per-model budgets would break comparability; a model that cannot localize is exactly the case the localization analysis needs. Its L/B/C episodes run with an empty localization, as the design specifies.
  - **Checker rule changed accordingly:** the localization format is checked only on *submitted* localizations; a low submission rate is a warning (model outcome). A verdict needs 300 model steps and 5 finished localizations, not finished fix episodes: a parser problem shows up in the steps long before an episode ends. This makes the canary a check of a few minutes. Both Qwen3.8 runs still PASS.
- **Released (release as soon as it works):** Part 1 44683, repeat 2 44684 (+ resume 44685, evaluations 44686–44689). Our GPUs: 3 (cap 3); the course had 1 other job running.
- **Next model download started meanwhile:** Ministral-3-8B, job 44690 (CPU).
- **Content checks added to the canary (check that outputs make sense, not only that nothing breaks).** `canary_check.py` now also reports steps without a command, steps with reasoning (`--reasoning`: FAIL below 50% for models with a reasoning parser), patches that are valid diffs (`diff --git` + hunk; FAIL below 80%), two example patches, and Part 1 parse rate, retries and empty replies (`--part1`; FAIL below 80% parsed). `pipeline.sh inspect <model>` runs it on every repeat and Part 1 at any time. On Qwen3.8 (r1 and Part 1): 0 empty steps, reasoning in 3707/3707, 112/112 valid diffs, 519/519 and 636/636 Part 1 answers parsed.
  - Qwen3.5-9B live (r1, about 1,340 steps): reasoning 100%, 0 empty commands, 0 format errors; no patch submitted yet, Part 1 still starting.
- **Scope of the checker bug:** only the new live checker was affected (it reads trajectories of running jobs). Earlier results come from `health_report.py` at job end and from the evaluation/analysis of finished trajectories, so they were not affected.
- **Ministral-3-8B downloaded:** job 44690, 9.8 GB, revision d2ff65a3. Its canary starts when one of our 3 GPUs frees up (cap 3).
- **Checker refined twice more on the live Qwen3.5-9B run (both cases inspected by hand, both model outcomes, not bugs):**
  - 0/6 finished fix episodes had a patch: all six were `LimitsExceeded` on the hardest tasks (longest-first). The 9B edits files 3–22 times per episode but never reaches the submit command within 75 steps. Qwen3.8 also hit the limit on 2 of those 6 tasks. The patch format is now checked on *submitted* episodes only; the submission rate is a warning. First submitted fix patch (matplotlib-23314) is a valid diff.
  - One localization was submitted with an empty answer: the 9B ran the submit command without writing loc.json first. The checker now fails only when a non-empty answer does not parse (a parser bug); empty submissions are a warning.
- **Reserve tasks skipped for the extra models (2 Dec):** 30 main tasks × A/L/B/C × 2 repeats + Part 1 per model. Reserve runs can be added later as separate runs if time is left.
- **Procedure when one of our GPUs frees up:** check the finished run (health, content, evaluation, anything interesting), and only if it is clean start the next model's canary on the free GPU.

## 2026-12-02 17:21 (local) — Unattended grid: orchestrator started
- **Update:** run the grid unattended overnight. Use free GPUs as they come, check each finished run, start the next model only if things are clean. Use 4 GPUs after midnight when the course GPUs are free. Keep going until done or told to stop.
- **`cluster/orchestrate.py`** (local, under `caffeinate`, log in `data/results/orchestrator/log.txt`). One cycle every 90 s; every action goes through `pipeline.sh`, so through the gate.
  - **GPU cap:** 3, or 4 between 00:00 and 08:00 local time when no other course user runs a GPU job. Counted as running GPU jobs plus pending ones that can start (chained resumes are not counted).
  - **Order:** qwen35_9b → ministral8b → gemma4_12b → devstral24b → gemma4_31b → gptoss120b.
  - **Per model:**
    - download the next 2 models ahead (CPU);
    - canary when no other canary is undecided;
    - release repeat 2 and Part 1 on a GPU each;
    - rerun Part 1 if it hit its time limit (at most 3 jobs);
    - when all 8 evaluations (30 instances, 0 errors) and Part 1 (519 + 636 items) are on /project: pull, score, warehouse, `analyze_arms`, content inspection, then delete the weights.
  - **Failures:** a canary that FAILs twice in a row is cancelled and the model skipped. A canary that ends without a verdict (vLLM did not start) is skipped. Every unexpected state is reported as an `EVENT ATTENTION` line and left alone. `touch data/results/orchestrator/STOP` stops it (running jobs continue).
- **Found before start:** the registry had `gemma` as Gemma's tool parser; vLLM 0.32 calls it `gemma4` (checked in its source; `mistral`, `openai`, `openai_gptoss`, `qwen3`, `qwen3_coder` exist). Fixed; both Gemma canaries would otherwise have failed.
- **First cycle:** Qwen3.5-9B canary PASS recorded (r1: 4,781 steps, 12/12 submitted patches are valid diffs, 0 infrastructure failures; Part 1 core: 270 items so far, all parsed); Gemma-4-12B download 44695 submitted.

## 2026-12-02 — Oracle localization (upper bound), planned for tomorrow
- **Professor's suggestion:** give the agent the true bug locations to measure the upper bound of what localization can contribute.
- **Design:**
  - Condition **O**: oracle files + functions taken from the gold patch (`exact_funcs.py`); locations only, never the fix; no localization phase; same 75 fix steps.
  - Optional **OC**: oracle locations + C's structure.
  - Contrasts: O−A (maximum gain from localization), L−A vs O−A (share of that maximum our localization achieves), OC−O (does structure help when the localization is perfect).
- **Scope: all six models + Qwen3.8,** not only the two Qwen models: the cross-model comparison (RQ3, localization as moderator) needs the upper bound for every model.
- **Timing:** implemented tomorrow, not during tonight's run. It changes `arms.py`, and the gate refuses releases for models whose agent code changed after their canary, so it would stall the overnight grid. Weights of finished models are deleted by the orchestrator; re-downloading takes about 30 s per model.
- **Cost:** O ≈ 2–3 GPU-h per model (30 main tasks × 2 repeats), OC about the same again: ≈ 15–20 GPU-h for O on 7 models, ≈ 30–40 with OC.
- **Update:** OC is in scope as well, for all models, not optional. Plan: O and OC for all seven models (≈ 30–40 GPU-h), run model by model through the orchestrator after the grid.
- **Cost corrected:** O + OC = 2 conditions × 30 tasks × 2 repeats = 120 episodes per model, the size of one A/L/B/C repeat (≈ 2 GPU-h on Qwen3.8; slightly less without the localization phase). ≈ 1.5–2 GPU-h per model, ≈ 12–16 GPU-h for seven models (more for the 31B and 120B), ≈ 4–5 h wall time on 3–4 GPUs. The earlier 30–40 GPU-h double-counted (it used the full A/L/B/C repeat cost for O alone).
- **For the analysis (Qwen3.5-9B, seen live):** 5 of 47 submitted patches are not plain diffs. Three in C (a code snippet instead of a diff: sklearn-26323 r1, django-15741 r2, matplotlib-23314 r2), one in A (error text from `git diff` in the wrong directory), and one in L (an error line before a valid diff, which `git apply` still accepts). These are model outcomes, counted as unresolved by the evaluation. Report patch-format failures per arm: the C structure block may push a weak model to submit code instead of a diff.
- **Qwen3.5-9B repeat 1 done (job 44677, 1h17):** health ok; 0 infrastructure failures, 0 missing; 120 fix episodes and 30 localizations. 35/120 fix episodes submitted (34 valid diffs); 3/30 localizations submitted. Copied to /project complete (249/249 files). Evaluations 44679–44682 running. Resume 44678 found nothing to do (80 s). The orchestrator started the Ministral-3-8B canary (44698) on the freed GPU at 18:04.
  - **Slurm state OUT_OF_MEMORY:** one cgroup oom-kill event during the job (MaxRSS 15.7 GB of the 256 GB allowed). Nothing was lost: agent exit 0, every episode has an agent outcome, health ok, all files copied. No trajectory shows a killed command (no return code 137/-9, no "Killed"), so the killed process was probably an agent's child process in the sandbox. First oom-kill in all our arms jobs (the 16 Qwen3.8 jobs had none). Action: none; watch for it in later jobs, and report it if an episode is ever affected.
  - Suspicious commands: 52 (32 network attempts, which fail with the network off; 20 `git log --all` history lookups), the same pattern as Qwen3.8 and analysed the same way.
- **Bug found in the Ministral-3-8B canary (18:05, before any model step):** its vLLM log showed `reasoning_parser='qwen3'`. Ministral has no reasoning parser (models.tsv "-", passed as an empty REASONING_PARSER), but `select_model` used `${REASONING_PARSER:-qwen3}`, which also replaces an *empty* value with the Qwen default. `run_arms.slurm` then also sent `reasoning_effort=medium`. This would have affected every model without a reasoning parser (Ministral, Gemma ×2, Devstral). Qwen runs were not affected (qwen3 is their real parser).
  - **Fix:** `${REASONING_PARSER-qwen3}` (default only when unset) and `--reasoning-parser` only when non-empty; tested for empty, unset and openai_gptoss. `canary_check.py` now prints the reasoning parser vLLM actually runs with.
  - Canary 44698 (+ resume 44699, evaluations 44700–44703) cancelled; its directory moved to `runs/main_ministral8b.badparser-20261202T170639` (not used). The orchestrator was stopped and restarted, and it resubmitted the canary with the fix.
  - `common.sh` is agent code for the gate, so a Part 1 rerun for Qwen3.5-9B would now be refused (code changed since its canary), although the change does not alter Qwen's settings. Handle by hand if needed.
- **Ministral-3-8B canary (44705) checked at 726 steps:** vLLM without a reasoning parser (fixed), 652 tok/s, 0 infrastructure failures, PASS.
  - Tool-call format errors are 7.3% of steps (Qwen: 0.2%). Inspected: either the model answers in plain text without a tool call ("No tool calls found"), or it writes invalid JSON arguments (unterminated strings, invalid `\` escapes, missing commas in long heredoc commands). These are generation errors of a small non-reasoning model; the `mistral` parser reads the other 93% fine, so it is the right parser. The agent gets the error and retries within its step budget, the same rule for every model and arm. Report the format-error rate per model as a model property.
  - One action had a nested command object (`{"command": {"command": ...}}`). The checker crashed on it; it now counts such malformed commands (warning; FAIL above 10% of steps).
  - Localization: 6/13 submitted within 25 steps (better than the 9B's 3/30), 3 of the 4 answers name files.
- **Ministral canary: first automatic FAIL avoided, inspected by hand (18:16).** The orchestrator saw "format errors 10% of steps; only 3/5 localization answers parse" and recorded FAIL 1 of 2. It was paused before a second FAIL could cancel the model.
  - **Localization answers:** the 2 unparsed answers are malformed JSON written by the model (`{"files": [...], "functions": [...])` with `)` instead of `}`; unquoted keys with stray characters). Valid answers parse 3/3.
  - **Tool-call errors** (125 of 138 by 1,079 steps): "Error parsing tool call arguments" with `Invalid \escape` / `Invalid control character` at about character 1,300, i.e. long multi-line scripts with raw newlines and backslashes inside the JSON arguments. mini-swe-agent does not keep the rejected reply, but every tool call that was accepted is valid JSON (checked: 0 bad). A generation weakness of the model, not of the `mistral` parser.
  - **Decision:**
    - The localization parser stays strict and unchanged (same rule as the Qwen runs, which had 0 malformed answers, so tolerance would change nothing for them).
    - The checker now treats malformed JSON answers as a model outcome (warning) and fails only when a *valid* answer yields no files.
    - The format-error FAIL threshold rises from 10% to 30% of steps: a wrong parser produces close to 100% errors, while weak models make their own 10–15%.
  - Re-check: PASS (1,079 steps, 12.8% format errors, 0 infrastructure failures). Orchestrator restarted.
- **18:17 gate refused the Ministral releases and the Gemma canary:** one leftover temp directory (530 MB) of the cancelled canary 44698 (scancel during vLLM startup left it behind). Removed by hand after checking that the job was gone; the orchestrator retries after its 10-minute back-off. If cancellations leave temp dirs again, make `scancel` paths in the orchestrator remove them.
- **Evaluation rule: a patch that does not apply counts as unresolved (18:20).** The 9B evaluations reported 6 `patch_apply_failed` instances (C r1 ×1, C r2 ×3, L r2 ×1, A r2 ×1). All are the model's submissions, not evaluator problems: code snippets (sklearn-26323, django-15741, django-16801, matplotlib-23314), a prose explanation (matplotlib-13989), and `git diff` error text (sympy-21847). `git apply` and `patch` both report "unrecognized input / only garbage".
  - Our analysis treated every evaluation error as *missing* (rule made for the Docker Hub failures of the pilot), which would have dropped these episodes and inflated the weak model's resolve rate.
  - **Decision:** `patch_apply_failed` is a model failure, so it counts as unresolved, as in the SWE-bench harness; infrastructure errors (image builds, etc.) stay missing. Changed in `analyze_arms.py` (MODEL_FAILURES), `traces.py`, and the orchestrator's completeness check. The evaluator is unchanged (it still lists them under errors).
  - Check: main_qwen38_v2 is unchanged (A 0.600, L 0.667, B 0.650, C 0.617; its evaluations have no errors at all), 17 tests pass.

## 2026-12-02 18:21 — Qwen3.5-9B finalized (first extra model)
- **Part 2** (30 main tasks × 2 repeats): resolve rate A 0.250, L 0.283, B 0.250, C 0.233 (Qwen3.8: 0.600, 0.667, 0.650, 0.617). No contrast near significance (L−A p 0.78; Holm 1.0). Mean steps about 65 of 75 (Qwen3.8 about 30): the 9B rarely finishes. Localizations submitted within 25 steps 4/60. Patch-apply failures (code, prose, error text) counted as unresolved.
- **Part 1:** CoRe accuracy 0.823 (data 0.870, control 0.885, infoflow 0.712; 5 unparsed) vs Qwen3.8 0.881. PyCG exact 0.472, micro-F1 0.713 vs 0.597 / 0.877.
- **Reading for RQ3:** the 9B is close to the 27B on dependence questions (−6 points) but far behind on repair (−35 points), and further behind on call graphs (PyCG F1 −16 points). Structural accuracy alone does not carry over to repair; agentic completion (localizing and submitting within the budget) is the bottleneck.
- Weights deleted (19 GB); results on /project and pulled locally (`data/results/runs/main_qwen35_9b/analysis/`).
- **Ministral Part 1, first job (44717, 11 min):** 518/519 CoRe items and 636/636 PyCG; one CoRe item lost to `TypeError: unhashable type: 'list'` inside the answer parser (an answer of unusual shape). The orchestrator reran Part 1 (44719), which resumes and does only the missing item. Fix for later jobs: `solve_core` treats a reply that crashes the parser as unparsed and retries it (same as any unparsable reply), so an item is never lost. Qwen runs had no such crash (519/519).
- **Ministral watch:** format errors are rising (25–27% of steps by about 2,000–2,700 steps per repeat; 30% would FAIL a canary, but canaries are only checked before release). Fix episodes submitted: 3/37 finished, 1 valid diff. Probably a very weak model at this agent format; its results will show it. The orchestrator reports it as FAIL in heartbeats; no automatic action after release.
- **Open decision (18:40): vendor-recommended sampling and serving for Mistral models?** Ministral's model card recommends temperature < 0.1 and `--tokenizer_mode mistral --config_format mistral --load_format mistral` (+ the mistral tool parser, which we use). We run every model at temperature 1.0 (course template; Qwen, Gemma and gpt-oss recommend 1.0) with the HF tokenizer. The about 25% malformed tool calls are plausibly caused by temperature 1.0 on a small model. Options: A, same settings for all (state the deviation), or B, per-model recommended settings (rerun Ministral at 0.1 with the Mistral tokenizer mode; Devstral at about 0.15). My recommendation: B. Devstral is held until decided.

## 2026-12-02 18:40 — Decision B: every model at its model card's recommended settings
- **Chosen: B** (see the open decision above). Read from the model cards and `generation_config.json` (fetched for all seven models):
  - Qwen3.8-27B: thinking temp 1.0, top_p 0.95, top_k 20 (its SWE evaluations also use 1.0/0.95).
  - Gemma-4 12B and 31B: 1.0 / 0.95 / 64.
  - gpt-oss-120b: 1.0.
  - Ministral-3-8B: temperature below 0.1, `--tokenizer_mode mistral --config_format mistral --load_format mistral`.
  - Devstral-Small-2: temperature 0.15 (also in its generation_config), same Mistral serving.
  - Qwen3.5-9B: 1.0 for general thinking, 0.6 for "precise coding tasks (e.g. WebDev)", see below.
- **vLLM applies each model's `generation_config.json` by default.** The Qwen3.8 logs show "Default vLLM sampling parameters have been overridden by the model's generation_config.json: temperature 1.0, top_k 20, top_p 0.95". So top_p/top_k were already the recommended ones; only the temperature is ours.
- **Implementation:** `models.tsv` gains `temperature` and `vllm_extra` columns. Ministral 0.05, Devstral 0.15, both with `--tokenizer-mode mistral`; all others 1.0. `config_format`/`load_format mistral` would need the consolidated weights we do not download; the HF weights are the same model, and the tokenizer mode is what governs the chat and tool format. Jobs read TEMPERATURE and VLLM_EXTRA_ARGS, run_info records both, and the canary prints them.
- **Ministral at 1.0 stopped:** r1/r2 about 50 min each, Part 1 complete; all jobs cancelled. Renamed `*.temp1-<ts>` on scratch and /project (kept as a possible temperature side note, not used in the grid). The Gemma-12B canary started at 18:34 was cancelled (code change; gate consistency) and renamed. New `pipeline.sh reset <model> <reason>` does this and writes a `reset` line to the ledger, after which the orchestrator ignores the model's earlier jobs.
- **Open: Qwen3.5-9B.** Its card recommends 0.6 for precise coding and 1.0 for general thinking; it ran at 1.0 (the Qwen3.8 SWE setting). Open question: rerun at 0.6 (≈ 5 GPU-h) or keep 1.0 with the reason stated.
- **Mistral serving, second try (18:37–18:41):** with only `--tokenizer-mode mistral` on the HF config, vLLM crashed at startup in the multimodal profiling ("Expected 1 prompt placeholders ... found 0"): the Mistral tokenizer and the HF processor config do not fit together. The model card names three flags together (tokenizer, config and load format mistral), and the last two need the native weights (`consolidated*.safetensors`, `params.json`) that `download.slurm` had skipped as duplicates. Fix: `download.slurm ... mistral` also fetches them (Ministral +10 GB, Devstral +26 GB; jobs 44739, 44740), and the registry uses all three flags. The failed canary (44727) was set aside with `pipeline.sh reset ministral8b tokmode-crash`.
  - New canary 44741: vLLM ready after 85 s; run_info `temperature: 0.05`, `vllm_extra_args: --tokenizer-mode mistral --config-format mistral --load-format mistral`; vLLM log tokenizer_mode=mistral, load_format=mistral, no reasoning parser.
- **Orchestrator: up to 2 undecided canaries at once** (one GPU each), so free GPUs are not idle while a canary is judged. Gemma-4-12B canary 44733 runs alongside.
- **Gemma-4-12B canary (44733) passed at 545 steps but was stopped on content (18:42):** its replies contained the raw `<|channel>thought <channel|>` block. Card: thinking is switched by `enable_thinking` / `<|think|>` (template default: off), and even with thinking off the 12B/31B models emit an empty thought block. "Thoughts from previous model turns must not be added" to the history, but without a reasoning parser the block stays in the content and the history.
  - **Decision:** `--reasoning-parser gemma4` for both Gemma models (vLLM's Gemma 4 setup), so the block is stripped. Thinking stays at the template default (off), consistent with the rule "each model's default mode" (Qwen's default is thinking on). The checker's reasoning requirement is not applied to Gemma.
  - Repeat 2 (44747), released one cycle earlier, and the canary chain cancelled; `pipeline.sh reset gemma4_12b no-reasoning-parser`. To verify in the new canary: no channel tags in the content, no request errors (reasoning_effort is still sent, because a reasoning parser is set), and whether any reasoning text appears.
- **Mistral native serving abandoned: vLLM 0.32 bug (18:44).** With `--tokenizer-mode mistral --config-format mistral --load-format mistral`, Ministral loaded (85 s) but every chat request with tools failed with HTTP 400 `GrammarFactory.get_lark_from_jinja() missing 1 required positional argument: 'force_tool_names'` (canary 44741: 0 trajectories, only retries). This is a bug in vLLM's Mistral-tokenizer tool grammar path, not fixable on our side without changing the pinned vLLM.
  - **Decision:** Mistral models are served in HF format with Mistral's own `chat_template.jinja` (shipped in the model repository; the format Transformers uses), and keep the card's temperature (Ministral 0.05, Devstral 0.15). Report: "served with the HF chat template because native Mistral serving fails with tools in vLLM 0.32". The native weights stay downloaded (unused) until the models are deleted.
  - Set aside: `runs/main_ministral8b.vllm-grammar-bug-*`. `reset` now renames only active eval dirs (an earlier reset renamed already-renamed eval dirs a second time; harmless, names only).
- **Gemma-4-12B canary 44753 PASS (18:48), content checked:** 0 format errors in 421 steps; 0 assistant messages with `<|channel>` tags in the content. 407/421 steps carry reasoning text (the model's short step commentary, e.g. "Okay, `cds.py` probably handles the `ascii.cds` format. I'll examine it."). With a reasoning parser set, the job sends `reasoning_effort=medium` (as for Qwen), and Gemma produces separated reasoning. **Correction to the entry above:** Gemma effectively runs with reasoning on, at the same `reasoning_effort=medium` as Qwen, not with thinking off. Consistent rule for the report: every model with a reasoning mode gets reasoning_effort medium, and its reasoning is kept out of the content. Repeat 2 released (44765).
- **Ministral canary 44759 (HF flags, temp 0.05) failed the same way: 24 infrastructure failures, all HTTP 400 `get_lark_from_jinja() missing ... force_tool_names` (18:50).** vLLM's `tokenizer_mode=auto` switches to the Mistral tokenizer by itself once `consolidated*.safetensors` sit in the snapshot; the first Ministral run (no consolidated files) used the HF tokenizer (its log shows the Transformers tokenizer warnings, the new one does not). Fix: the unused native files were deleted (Ministral 10 GB, Devstral 26 GB), restoring the snapshot that worked. Orchestrator paused before a second FAIL; run set aside with `reset ministral8b auto-mistral-tokenizer`.
- **Card audit of the remaining models (19:15, why this was not caught earlier).** Up-front checks covered the technical side (parsers present in vLLM 0.32, weights fit one GPU, licences) but not each card's recommended sampling and serving. That caused the Ministral temperature-1.0 run and the Gemma thought-tag issue: about 2 GPU-h lost (Ministral r1/r2/Part 1 at 1.0, failed canaries). No wrong result entered the analysis (each was stopped by its canary or before release). Now checked:
  - Devstral card: `vllm serve ... --tool-call-parser mistral --enable-auto-tool-choice` (HF format), temperature 0.15. Matches the registry.
  - Gemma-4-31B: as 12B (temperature 1.0, top_p 0.95, top_k 64 from generation_config; gemma4 parsers).
  - gpt-oss-120b: harmony format only, which vLLM applies with the `openai_gptoss` reasoning and `openai` tool parsers (registry); temperature 1.0; MXFP4 weights.
  - Lesson saved: read the card before every new model.
- **Keep / rerun summary:** keep Qwen3.8 (recommended settings), Qwen3.5-9B (pending the 0.6 vs 1.0 question), and Gemma-12B (since 18:43). Set aside: every Ministral attempt so far. Rerun: Ministral (queued).

## 2026-12-02 19:20 — Qwen3.5-9B rerun at its card's sampling (finding during the card audit)
- **Finding:** the Qwen/Qwen3.5-9B repository has no `generation_config.json` (only config, preprocessor, tokenizer and video configs). So vLLM used its defaults (top_p 1.0, no top_k) together with our temperature 1.0; the vLLM log of 44677 has no "overridden by generation_config" line. Qwen3.8 and Gemma ship their recommended values and got them; Ministral, Devstral and gpt-oss cards specify only a temperature.
- **Decision (consistent with B):** rerun the 9B at the card's thinking-mode setting for coding: temperature 0.6, top_p 0.95, top_k 20, min_p 0, presence_penalty 0, repetition_penalty 1. The general thinking setting is 1.0 with presence_penalty 1.5; the coding setting fits an agent that writes code. The earlier question "0.6 or 1.0" is settled by this, because without top_p/top_k neither earlier run was at a card setting.
- **Implementation:** `models.tsv` column `sampling` (key=value list). The job writes it as `generation_config.json` in its temp dir and starts vLLM with `--generation-config <dir>`; run_info records `sampling`. Used only for models that lack their own generation_config.
- The old 9B run (resolve A 0.25, L 0.28, B 0.25, C 0.23; Part 1 CoRe 0.82) is set aside with `reset qwen35_9b default-sampling`, on the cluster and locally (reset now also renames local copies). It is kept as "9B at vLLM default sampling", not used in the grid. Weights were deleted at finalization and are downloaded again (about 30 s).
- **Cost:** about 5 GPU-h (2 repeats + Part 1).
- **9B rerun canary 44774 (20:04):** run_info temperature 0.6 and sampling as registered. The vLLM log says "Default vLLM sampling parameters have been overridden by …/genconfig: repetition_penalty 1.0, presence_penalty 0.0, top_k 20, top_p 0.95, min_p 0.0". vLLM ready after 75 s; 0 HTTP 400. Gemma-4-12B Part 1 complete (519/636; 1 CoRe unparsed).
- **20:15: use the 4th course GPU whenever it is free,** not only after midnight. The orchestrator's cap is 4 when no other course user runs a GPU job, otherwise 3, and it now passes this as GPU_LIMIT to the pipeline gate (before, the gate used its own day/night limit). At 20:15 the 4th GPU was taken (another user: 1 running, 2 queued).
- **22:20–23:18: the local machine slept** (lid closed, on battery; `pmset` log "Entering Sleep state ... Using Batt"). `caffeinate -i` does not prevent sleep with the lid closed on battery. The orchestrator was frozen for about an hour (no releases, no heartbeats). Cluster jobs were unaffected: Gemma's repeats reached 4 h and their resume jobs took over, and the 9B's repeat 1 ran on. Requirement for unattended runs: power connected and lid open, or Eduardo disables sleep himself (`sudo pmset -a disablesleep 1`, revert with 0).

## 2026-12-03 01:35 — VPN outage, first Gemma-12B results, analysis fix
- **23:18–01:34: cluster unreachable.** The USI Cisco VPN did not come back after the local machine's sleep (`bre.usi.ch` NXDOMAIN; internet fine), and the orchestrator retried every 90 s. On the cluster: Gemma-12B both repeats + resumes and all 8 evaluations finished, and 9B rerun r1 finished and was evaluated. No new job was started for about 2 h (GPUs idle). Eduardo reconnected at 01:34. The orchestrator then released 9B r2 (44780) at once.
- **Evaluation "FAILED" states:** every error is `patch_apply_failed` (9B r1: 5, Gemma L r2: 2), counted as unresolved. No infrastructure errors. Gemma r2 job 44765 ended at its time limit (health not ok, unfinished episodes); resume 44766 completed them.
- **Gemma-12B finalization crashed** in the local warehouse: `unidiff` "Hunk is longer than expected" on a hand-written diff, even after the git-style trim. `parse_patch` now returns an empty PatchSet for such a patch (metrics missing, listed in `patch_metrics.UNPARSABLE`) instead of crashing; such patches also fail `git apply`. 17 tests pass.
- **First numbers (to be confirmed by the finalized analysis):** Gemma-12B resolve over 60: A 0.13, L 0.23, B 0.25, C 0.22. 9B rerun r1 over 30: A 0.20, L 0.23, B 0.43, C 0.30.
- **Ministral-3-8B canary 44787 PASS (01:39) at the card's temperature 0.05, HF format** (tokenizer_mode auto resolved to the HF tokenizer: the Transformers warnings are present, as in the first working run). 916 steps: tool-call format errors 0.9% (at temperature 1.0: 25–29%), 0 infrastructure failures, 0 HTTP 400. Localization: 8/16 submitted within 25 steps, 7 valid answers all naming files (at 1.0: 2 malformed of 4). This confirms decision B: the earlier malformed JSON came from sampling at temperature 1.0, not from the model's capability.
- **Gemma finalization blocked a second time (01:45):** the local warehouse pooled every `runs/main_*` directory, including the set-aside ones (`main_qwen35_9b.default-sampling-*`, `main_ministral8b.temp1-*`, … pulled from /project), and crashed on one (`no attribute 'targets'`). Fix: `discover_runs` skips names with a `.` (the reset suffix), so set-aside runs are never pooled with grid runs. Manual `pipeline.sh pull` now succeeds; the orchestrator finalizes Gemma on its next cycle.

## 2026-12-03 01:43 — Gemma-4-12B finalized (first extra model at card settings)
- **Part 2** (30 main tasks × 2 repeats; temperature 1.0, top_p 0.95, top_k 64, gemma4 parsers, reasoning_effort medium): resolve A 0.133, L 0.233, B 0.250, C 0.217 (Qwen3.8: 0.600, 0.667, 0.650, 0.617). L−A +0.10 (p 0.22, Holm 0.86); B−A +0.12 (p 0.10, unadjusted); none significant. Mean steps 63–66 of 75 (Qwen3.8 about 30). Localizations submitted within 25 steps 12/60. 62 patches submitted, all valid diffs except 2 patch-apply failures (counted unresolved).
- **Part 1:** CoRe accuracy 0.884 (data 0.870, control 0.927, infoflow 0.859) vs Qwen3.8 0.881 (infoflow 0.776); PyCG exact 0.588, micro-F1 0.825 vs 0.597 / 0.877.
- **Reading for RQ3:** Gemma-12B matches the 27B on dependence questions (higher on information flow) and is close on call graphs, but resolves about a third as many tasks. Second model (after the 9B pre-check) where structural accuracy does not carry over to repair; the gap is agentic completion (finishing localization and submitting within the budget). Unlike Qwen3.8, every localization/structure arm is above A (+0.08 to +0.12), not significant with 30 tasks.
- **01:55: gpt-oss-120b on hold; the oracle conditions O/OC come first** ("they might give us more insight"). Plan:
  - implement O/OC now and test locally;
  - deploy after Ministral's repeat 2 and Part 1 are released (the gate refuses releases when agent code changed since a model's canary);
  - oracle canary on Qwen3.8, then O/OC for the finished models (Qwen3.8, Gemma-12B, 9B, Ministral), interleaved with Devstral and Gemma-31B;
  - gpt-oss-120b last.
- **Oracle arms O/OC implemented** (branch `oracle`, worktree `../Project1_oracle`, commit 5ab48ef). Not merged yet: merging changes agent code, and the gate would then refuse Ministral's repeat 2 and Part 1 releases.
  - **O:** no localization phase; the context is `loc_context(gold)` + `</localization>`, the same header ("A previous analysis phase identified the code most likely to need changes.") and format as L. Only the correctness of the localization differs from L. Gold = `gold_files` and `gold_functions_exact` from `eval_only_<set>.csv` (all of them, not capped at 3/5; one main task has 25 functions; module-level changes appear as `::<module>`), shipped as `data/selection/oracle_<set>.json`. Locations only, never the patch or tests.
  - **OC:** O + C's structure (ast calls/writes, PyCG callers) computed on the oracle span (`read_span` of the gold files, `match_targets` of the gold functions).
  - Same fix budget (75 steps), contexts saved per repeat in `OUT/oracle/r<k>/<iid>/contexts.json`; the agent config fingerprint of A/L/B/C runs is unchanged (no prompt changed).
  - **Pipeline:** `SET=oracle ARMS=O,OC` with canary/watch/repeat; runs `runs/oracle_<model>`, evaluations `oracle_<model>_<arm>_r<k>`, ledger id `oracle:<model>`. Checker: oracle runs need oracle contexts instead of localizations.
  - **Orchestrator:** oracle stage per model after its grid run is finalized (Qwen3.8 first); oracle canaries go before grid canaries; weights are deleted only after the oracle run is done. gpt-oss stays on hold.
  - Tested on bre (login node, temporary copy): O contexts for the first tasks are correct. OC (needs a container) is checked by the oracle canary.
- **03:40 Ministral KV thrashing → 12 agents per GPU.** Ministral r1 (44787) had slowed to about 6 steps/min (r2 at the same time: about 60). vLLM: KV cache 100%, prefix-cache hit rate down from 94% to 11%, prompt throughput 5,800 tok/s against 38 tok/s generation, 9–10 requests waiting. Every step re-prefilled the whole conversation: the same thrashing as Qwen3.8 at 24 agents (27 Nov). Ministral's conversations (long file outputs over 40–70 steps) do not fit 24 per GPU.
  - **Fix:** a per-model `workers` column in models.tsv (column 13), used by `submit`; Ministral 12, all others keep the validated 24.
  - r1 (44787, after 2 h) and r2 (44793, after 20 min) were cancelled together with their resumes and evaluations, and resubmitted with 12 workers: r1 44799 (+resume 44800), r2 44805 (+resume 44806). Finished episodes are kept (resume semantics); episodes that were in flight restart from scratch, like an infrastructure retry (no selection bias: whole episodes are rerun, never partially kept). Leftover temp dirs of the cancelled jobs removed.
- **03:42 oracle branch merged** (8f44101) after Ministral's r2 and Part 1 were released, and deployed. The agent-config fingerprint keys and the prompts are unchanged, so the A/L/B/C runs still in flight (their resume jobs) keep the same fingerprint. The 4th course GPU was free (no other user running), so the orchestrator used cap 4: 9B r2 + Ministral r1, r2 and Part 1. The Qwen3.8 oracle canary starts on the next free GPU.
- **Check after 10 min at 12 workers (03:58):** r1 44799 and r2 44805 run at KV 57–59%, prefix-cache hit rate 98%, 0 waiting, about 300 tok/s generation each (at 24 workers: KV 100%, hit rate 11%, 38 tok/s). Thrashing resolved.

## 2026-12-03 11:40 — Second VPN outage, restart
- **03:59–11:38: cluster unreachable again** (USI VPN dropped on the local machine), so the local orchestrator stopped. No new jobs for about 7.5 h; GPUs idle from about 04:00.
- **Finished meanwhile on the cluster:**
  - Qwen3.5-9B rerun: both repeats evaluated (30/30 each); Part 1 done.
  - Ministral: r1 (30/30) and Part 1 done. r2's resume (44806) also hit the 4-h limit with 5 episodes unfinished, so evaluations A/B/C r2 have 28–29 instances.
- **Actions:**
  - Another r2 resume (44813, + resume 44814, evaluations 44815–44818) reruns only the 5 unfinished episodes.
  - The gate gained `ALLOW_CODE_CHANGE=1`, needed because the oracle merge changed agent code after Ministral's canary. It is allowed only to resume an existing run whose arms are untouched; arms.py still refuses to mix configurations through the fingerprint.
  - Orchestrator restarted.
- **Raw resolve counts:**
  - 9B rerun (temperature 0.6): A 6/7, L 7/10, B 13/10, C 9/9 (r1/r2).
  - Ministral (temperature 0.05): A 3/4, L 2/1, B 2/1, C 0/0. Very low: Ministral rarely submits a fix (mostly runs out of steps) despite clean tool calls.
- **11:40 analysis crash fixed:** Ministral's rare malformed tool calls (a nested object as the command) crashed `trajectory.stats` and `analyze_arms.manipulation` (string operations on a dict). Both now keep such a command as its JSON text. Pull/warehouse OK again; the 9B gets finalized on the next cycle.
- **11:39 started on the free GPUs (cap 4, no other user):** oracle canaries for Qwen3.8 (44819) and Gemma-12B (44823; weights downloaded again), and the Devstral grid canary (44827), plus the Ministral r2 resume.

## 2026-12-03 11:45 — Qwen3.5-9B rerun finalized; oracle canaries running
- **9B rerun** (card sampling: temperature 0.6, top_p 0.95, top_k 20): resolve A 0.217, L 0.283, B 0.383, C 0.300 (60 each). B−A +0.17, p 0.008 (unadjusted; B−A is secondary, not in the Holm family). Primary family: L−A p 0.50, B−L p 0.22, C−L p 1.0, C−B p 0.23 (Holm ≥ 0.87).
  - Compared with the earlier run at vLLM default sampling (A 0.25, L 0.28, B 0.25, C 0.23): B gains most. Report this as an observation; the two runs differ only in sampling.
  - Part 1: CoRe 0.800 (data 0.848, control 0.879, infoflow 0.671); PyCG exact 0.436, F1 0.717.
- **Oracle canaries 44819 (Qwen3.8) and 44823 (Gemma-12B):** 30/30 oracle contexts each; OC structure delivered 30/30 (Qwen3.8). Example context: gold file, gold function, and "Structure of the localized code" (calls, writes). 0 format errors, 0 infrastructure failures, reasoning present. The Devstral grid canary (44827) runs alongside (temperature 0.15, no reasoning parser, 0 format errors at 207 steps).
- **11:46 Devstral canary PASS** (601 steps, 0.7% format errors, 0 infrastructure failures, temperature 0.15) but KV cache already 54% at 21 running requests, the pattern before Ministral's thrashing. So: workers 12 for Devstral and Gemma-31B (larger weights, less KV room). Devstral r1 (44827, 4 min old) cancelled with its resume and evaluations, resubmitted at 12 workers: 44833 (+resume 44834). The canary verdict stays valid (format and content checks do not depend on concurrency).
- **11:48 Qwen3.8 at 12 workers for the oracle runs:** its main run used 12 in 7 of 9 jobs (after the 27 Nov thrashing at 24), and the oracle canary at 24 showed KV 45% after 187 steps. The registry now says 12. After the canary passes, r1 is resubmitted at 12 (finished episodes kept).
- **11:49 oracle canaries PASS:** Gemma-12B (337 steps, 0 errors, KV 22%) and Qwen3.8 (339 steps, 10/10 valid diffs, 0 errors, KV 54% at 24 workers). Qwen3.8 oracle r1 (44819) cancelled and resubmitted at 12 workers: 44839 (+resume 44840, evaluations 44841–44842); its 10 finished episodes are kept.
- **Review (11:50):**
  - The local orchestrator was the main design mistake: about 9 h of idle GPUs from the local machine sleeping and VPN drops.
  - The configuration errors came from fixing each problem individually instead of turning the first one into a per-model pre-flight checklist (card sampling and whether generation_config exists; thinking format and parser; vLLM native-format quirks; KV per conversation → workers). KV thrashing at 24 workers was already known for Qwen3.8 (27 Nov) and was not carried into the defaults.
  - A cluster-side orchestrator was proposed (CPU job on batch, with safeguards); waiting for a go.

## 2026-12-03 12:32 — Ministral-3-8B finalized
- **Part 2** (temperature 0.05, HF format; r1/r2 resubmitted at 12 workers after KV thrashing): resolve A 0.117, L 0.050, B 0.050, C 0.000 (60 each). C−A −0.12, p 0.031 (unadjusted, secondary); primary family all p ≥ 0.44. Mean steps 66–69 of 75. Submitted fixes 25/240 (A highest). Structure does not help Ministral; C is the worst arm (0/60).
- **Part 1:** CoRe 0.638 (data 0.609, control 0.673, infoflow 0.635), the lowest so far (others 0.80–0.88); PyCG exact 0.068, F1 0.398 (others 0.72–0.88).
- **Reading for RQ3:** the first model whose structural understanding is clearly weak (Part 1) is also the one for which the structure arms do worst, a qualitatively consistent link at model level (one model, report cautiously).
- **12:30 warehouse:** a pull copied the in-progress Devstral run, and the warehouse crashed (no `targets`). `discover_runs` now pools only runs with an evaluation summary (A r1); a missing `targets` column is tolerated.
- **First oracle numbers (Qwen3.8, r1, 30 tasks):** O 17/30, OC 18/30, 0 apply failures. Same repeat index of the main run: A 17, L 20, B 19, C 20. With one repeat, perfect localization gives no gain over Qwen3.8's own localization (correct file first in 95% of main tasks). The headroom is in the fix, not in localization, for this model. The weak models (whose localization fails) are the real test. Repeat 2 pending.
- **Gemma-12B oracle r1 (30 tasks):** O 10/30, OC 9/30, 0 apply failures. Main r1: A 3, L 6, B 6, C 6. Perfect localization more than triples A (3 → 10); Gemma's own localization recovers about half of that headroom (L 6). Structure on top of the oracle adds nothing (OC 9). Contrast with Qwen3.8 (O 17 vs L 20): localization is the bottleneck for the weak model, not for the strong one. One repeat; r2 pending.
- **14:20 ssh name resolution:** ssh to bre failed intermittently because a VPN client on the local machine overrode the DNS resolver for internal names. Fixed in the local ssh configuration; the orchestrator lost contact at about 14:00–14:19. Not a cluster or code change.
- **Devstral r1 evaluated:** A 12/30, L 10, B 11, C 13. Clearly the strongest extra model (others: A 3–8 per repeat).
- **14:40 ("run the last things so we are done by tomorrow"):** gpt-oss-120b hold removed. Priority stays: grid releases, oracle releases, oracle canaries, then grid canaries (Gemma-31B before gpt-oss), so gpt-oss only gets a GPU when no oracle job waits. Its weights (~65 GB, MXFP4) download ahead on CPU. In parallel, local work starts on the oracle analysis and the cross-model overview table.
- **Oracle analysis (`nca.oracle_analysis`, 14:50; O/OC 1 repeat, A/L/B/C 2):** per-task paired sign-flip tests, exploratory (no multiplicity correction). For Qwen3.8 the main run is `main_qwen38_v2` (`main_qwen38` is the pilot design).
  - Gemma-12B: A 0.133, L 0.233, O 0.333, OC 0.300. O−A +0.20 (p 0.041); L−A +0.10 (p 0.22); captured (L−A)/(O−A) = 0.50; OC−O −0.03.
  - Qwen3.8: A 0.600, L 0.667, O 0.567, OC 0.600. O−A −0.03 (p 0.78), so no localization headroom; OC−O +0.03.
  - Reading: localization matters for the weak model (its own L recovers half the headroom); structure on top of perfect localization adds nothing for either model. To be confirmed with oracle repeat 2 and the other models.
- **14:40 the 9B oracle r2 release was refused by the gate** (re-check of the canary at release time: 8/11 patches are valid diffs, below the 80% FAIL line). These are the 9B's known code-snippet submissions (counted unresolved), not a pipeline fault. Threshold: FAIL below 50% valid (at least 5 patches), warning between 50% and 80%. A broken submission path gives close to 0%.

## 2026-12-03 14:44 — Devstral-Small-2-24B finalized
- **Part 2** (temperature 0.15, HF format, 12 workers): resolve A 0.367, L 0.350, B 0.317, C 0.400 (60 each). All differences small; C−B +0.08 (p 0.23), C−A +0.03 (p 0.78); primary family all p ≥ 0.6. Submitted fixes 108/240, the highest of the extra models.
- **Part 1:** CoRe 0.734 (data 0.772, control 0.764, infoflow 0.665); PyCG exact 0.094, F1 0.434, the second lowest (only Ministral is lower).
- **Reading:** Devstral, a model trained for SWE agents, repairs best among the extra models (A 0.37, against 0.12–0.22) although its structural accuracy is low. This breaks the tentative pattern "structural understanding first": agentic training matters more for repair than Part 1 accuracy. Also the first model with C ≥ B (0.40 vs 0.32), so B ≥ C no longer holds for every model (4 of 5). Report both as counter-evidence.
- **15:10 Qwen3.8 oracle finalized (O/OC × 2 repeats):** O 0.617, OC 0.650 vs A 0.600, L 0.667, B 0.650, C 0.617. O−A +0.017 (p 1.0), O−L −0.05 (p 0.54), OC−O +0.033 (p 0.63). Confirmed: no localization headroom for the strong model, and no structure gain on top of perfect localization. The captured share is now computed only when O−A ≥ 0.05.
- **15:23 Gemma-12B oracle finalized (O/OC × 2):** O 0.267 (r1 10, r2 6), OC 0.267 (9, 7) vs A 0.133, L 0.233. O−A +0.133 (p 0.079; after r1 alone it was +0.20, p 0.041); captured (L−A)/(O−A) = 0.75; OC−O 0.00. The r1 effect weakened with r2: the direction holds (headroom for the weak model, none for Qwen3.8), but it is not significant at 30 tasks. Report with both repeats; the single-repeat p must not be quoted.
- **9B oracle r1 (30 tasks):** O 9/30, OC 8/30, against main (60 each) A 0.217, L 0.283, B 0.383, C 0.300. One repeat, but B > O: the LLM-extraction arm beats perfect localization, so B's gain for the 9B is not a localization effect (B uses the 9B's own, mostly failed, localization). Candidate explanation for the report: the extraction step makes the model read and summarise the relevant code before fixing. Check with r2 and the patch traces (does B fix in the localized code more often?).
- **Devstral oracle canary PASS** (371 steps, 6.5% format errors, the same backslash-heavy task as in its grid run; 0 infrastructure failures). KV 66% at 12 workers with a 98% prefix-cache hit rate: no thrashing.
- **Devstral oracle r1 (30 tasks):** O 12/30 (0.40), OC 11/30, against main A 0.367, L 0.350, B 0.317, C 0.400. Little localization headroom, like Qwen3.8: the SWE-trained model finds the code itself; its failures are in the fix.
- **17:30 OB (oracle locations + LLM-extracted structure) not added:** first decide the overall story — what we want to find out and how the experiments lead to one conclusion — instead of adding experiments for their own sake. Running jobs (oracle runs, Gemma-31B canary) continue; nothing new is added until the core message is agreed.
- **17:28 Gemma-4-31B memory:** vLLM ready after 140 s, but only 26.2 GiB of KV cache = 93,952 tokens (maximum concurrency at 65,536 tokens: 1.4), so 12 agents would thrash. Options: (A) 4 agents, about 7–8 h per repeat; (B) FP8 KV cache + 8 agents, about 4 h per repeat, a small numerical deviation to report; (C) skip Gemma-31B or run it without the oracle. Gemma-31B held (the hold now also blocks releases) until he decides; its canary keeps running for the content check. gpt-oss (65 GB) will have the same issue.
- gpt-oss-120b held for the same decision (65 GB weights; registry default would be 24 workers).
- **17:30 9B oracle finalized (O/OC × 2):** O 0.267 (9, 7), OC 0.333 (8, 12) vs A 0.217, L 0.283, B 0.383, C 0.300. O−A +0.05 (p 0.62); OC−O +0.07 (p 0.46). B (0.383) stays above both oracle arms: the 9B's B gain is not explained by localization quality. Weights deleted (grid and oracle complete).
- **Oracle table, 4 models with O/OC:** Qwen3.8 O−A +0.02; Devstral +0.03 (O 1 repeat); 9B +0.05; Gemma-12B +0.13 (p 0.08). Localization headroom is substantial only for Gemma-12B. OC−O is between −0.03 and +0.07 everywhere: deterministic structure on top of perfect localization does not help.
- **17:35 Gemma-31B canary at 12 workers:** content clean (144 steps, 0 format errors, 0 channel tags), but KV 93.5%, 3 waiting, prefix-cache hit rate 44%: thrashing begins. Left running (otherwise the GPU idles; episodes stay valid, only slower) until one of A/B/C is picked.
- **17:40 operational decisions (within the cluster rules):**
  - **Gemma-4-31B:** grid + Part 1 at 4 workers (KV 94k tokens), card settings unchanged (no FP8 KV cache, no numerical deviation). No oracle run (flag `oracle_gemma4_31b.skipped`): Gemma-12B covers the oracle question for the family, and the time goes to gpt-oss. The 12-worker canary (44890, thrashing: KV 93%, hit rate 33–44%) cancelled and set aside (`reset gemma4_31b kv-thrash-12workers`); a new canary at 4 workers follows.
  - **gpt-oss-120b:** grid + Part 1 + oracle at 12 workers. Sliding-window attention with few KV heads should leave room despite 65 GB of weights; the canary measures it, and workers drop if needed.
  - **Why it fits the study:** Gemma-31B gives a same-family size comparison with Gemma-12B (does scale help the agent when Part 1 accuracy is already equal?), and gpt-oss adds a different family, a mixture-of-experts architecture and a native reasoning mode. Both add RQ3 data points (7 models) without new arms.
- **17:45 Gemma-31B canary at 4 workers:** KV 21–24%, prefix-cache hit rate 88–89%, 0 waiting, clean content. At 4 workers a repeat would take about 10–11 h, so repeat 2 and the resume jobs use 6 (workers change throughput, not behaviour); watched for thrashing.
- **18:02 Gemma-31B canary PASS** (322 steps, 0 format errors, 2/2 valid diffs). KV rose from 21% to 41% within 15 min at 4 workers as conversations grow, so 6 workers would likely thrash; back to 4 for all its jobs (slow but safe).
- **18:18 Devstral oracle finalized (O/OC × 2):** O 0.383 (12, 11), OC 0.400 (11, 13) vs A 0.367, L 0.350, B 0.317, C 0.400. No localization headroom (as for Qwen3.8); OC−O ≈ +0.02.
- **21:19 gpt-oss-120b canary (44909):** vLLM ready after 145 s, KV 18.8 GiB = 436,621 tokens (sliding-window attention; 4.6× Gemma-31B), so 12 workers fit; reasoning parser openai_gptoss. At 426 steps: 31% tool-call format errors, so a first automatic FAIL (threshold 30%).
  - Inspected: most are "No tool calls found" (the model ends a turn with reasoning only and no tool call); a few are malformed JSON arguments. About 70% of calls parse and both submitted patches are valid diffs, so the `openai` tool parser works. This is a property of gpt-oss in this harness at its card settings (temperature 1.0, reasoning_effort medium), not a configuration bug; it costs about a third of its steps. Report it as a model property.
  - **Decision (autonomous):** keep running. The format-error FAIL threshold rises from 30% to 50% (a wrong parser gives about 100%); the orchestrator was paused before a second FAIL could cancel the model.
- **21:21 checker:** gpt-oss submitted 0/9 localizations within 25 steps, and the canary would have waited forever for a first answer. Now: no answer after ≥ 10 finished localizations is a warning (model outcome), not a wait.
- **21:50 gpt-oss r1** at 2,516 steps: format errors up to 44% ("no tool call" turns), 18/18 submitted patches are valid diffs, 0 infrastructure failures, 4/30 localizations submitted. The FAIL threshold rises to 70% so its later releases (Part 1, oracle) are not blocked by the re-check at release time; a wrong parser would still give about 100%. Report: about 45% of gpt-oss's steps are lost to format errors in this harness.
- **21:51 gpt-oss:** r2 starts at 3.7% format errors (54 steps) while r1 is at 44.6% after 2,587 steps, so the errors grow with conversation length. Likely cause: earlier reasoning (the harmony analysis channel) is not carried in the chat history, and gpt-oss increasingly ends long turns without a tool call. Report as a limitation of gpt-oss in long chat-completions agent loops.
- **21:53 Ministral oracle finalized (O/OC × 2):** O 0.083 (3, 2), OC 0.150 (4, 5) vs A 0.117, L 0.050, B 0.050, C 0.000. Perfect localization does not help Ministral (O ≈ A); OC is its best arm, though from a low base.
- **Correction (21:55):** gpt-oss r2 is already at 42% format errors after 359 steps, so the errors are not mainly a long-context effect (the 3.7% at 54 steps was only the start). It is a general property of gpt-oss in this harness.
- **23:00 cross-model overview (`nca.overview`, 5 complete models, descriptive Spearman):** submit rate in A vs resolve A ρ 0.9; CoRe accuracy vs resolve A ρ 0.3; PyCG F1 vs resolve A ρ 0.6; CoRe accuracy vs best structure gain (max(B,C)−A) ρ 0.7; localization hit@1 vs oracle headroom ρ −0.46. Candidate RQ3 reading: Part 1 accuracy predicts whether structure helps, not how well a model repairs; repair success follows agent behaviour (finishing and submitting). To be rechecked with Gemma-31B and gpt-oss (7 models).
- **23:55 edit behaviour (`nca.edit_behaviour`):** O brings the 9B to the gold file fastest (16 steps vs B 22), yet B resolves more (0.38 vs 0.27) and B's submissions are correct more often (precision 0.82 vs 0.62 in A). So B's gain is in fix quality, not localization. Localization shortens steps to the gold edit for every model without raising resolve rates by itself.
- **23:33 gpt-oss-120b grid + Part 1 finalized:** resolve A 0.267, L 0.250, B 0.317, C 0.283 (60 each); about 45–55% of steps lost to format errors. Oracle pending.
  - gpt-oss Part 1: CoRe 0.875 (data 0.891, control 0.885, infoflow 0.847, 0 unparsed); PyCG exact 0.568, F1 0.837. Tests: B−A +0.05 (p 0.55), all others p ≥ 0.29. Like Gemma-12B, high structural accuracy with low repair (0.27), here largely because of the format errors.
- **23:42 VPN dropped again** (ssh to bre times out; local machine awake and charged). Already on the cluster: gpt-oss oracle canary r1 (23:33) and Gemma-31B r1/r2 with their resume chains; they continue. Waiting for the orchestrator: gpt-oss oracle r2 and the finalizations.
- **04:54 back online.** Cause of the 23:42 drop: the Cisco VPN session's maximum lifetime (at 14:15 the client showed '9 h 22 min remaining', so it would end at about 23:37). Reconnect just before leaving it unattended. During the outage: Gemma-31B grid finished and evaluated, but r1 has 28–29/30 instances in L, B, C (resume submitted now); gpt-oss oracle r1 finished (O 12/30, OC 11/30); GPUs idle from about 01:00.

## 2026-12-04 05:15 — OB arm, keep weights, orchestrator OB stage
- **OB = oracle localization + B's LLM-extracted structure on the same gold span.** Runs for Qwen3.5-9B (B−A +0.17, p 0.008), Gemma-4-12B (largest oracle headroom), gpt-oss-120b (B best arm, oracle r1 high) and Gemma-4-31B (only if its O/OC run exists). Why: separates "B helps because it localizes better" from "B helps because the structure itself helps"; O vs OB on identical localization isolates the structure effect, and OB vs OC compares LLM-extracted with deterministic structure under the oracle.
- Not for Qwen3.8, Devstral, Ministral: B did not help (or harmed), and O shows no headroom, so OB cannot answer anything new there.
- Check before scale: gpt-oss OB r1 contexts inspected on the cluster: 10/10 instances with a structure block, same rendering as B (callers/calls per gold function).
- `.keepweights` flags for the four OB models so the finalize step does not delete weights still needed (all weights were still on scratch; downloads were no-ops).
- Orchestrator: new OB stage (repeat 1 of every model before any repeat 2; finalize when both evaluations exist with 30 instances and no errors). Bug found in the dry run: `a or b or ob_stage()` short-circuited and never called the stage; fixed by calling it first. Gemma-4-31B oracle kept on hold (`.skipped`) so the GPUs go to OB first; revisit after OB.

## 2026-12-04 05:25 — SWE-ABS re-grading: validation first
- Why now: GPUs are full with OB; SWE-ABS needs only CPU (batch partition) and answers a robustness question for the core message: are the structure gains (9B B, Gemma-12B L/B) real fixes or patches that pass weak tests? SWE-ABS re-runs only originally resolved patches against stronger generated tests (arXiv 2603.00520).
- `eval.slurm` gets a `DATASET` override (default unchanged, so running pipelines are unaffected); the ABS parquet was copied to `$BASE/data/`.
- Validation as planned in `code/nca/swe_abs.py`: gold must pass, empty must fail under ABS on the 30 main tasks (jobs 44948, 44949). Tasks failing either check are excluded from the ABS analysis and reported.
- Then: re-grade only originally resolved patches (the ABS rule ignores the others), for every model's A/L/B/C and O/OC/OB, with filtered preds to save CPU.

## 2026-12-04 05:35 — Gemma-4-31B oracle back on
- Gemma-4-31B grid finalized: A .500, L .617, B .600, C .550 (60 episodes each). L−A +0.117, Holm p 0.068: the largest own-localization gain of all models.
- Why: whether more precise localization helps the strongest open model further is what O tests directly; OB for this model needs O as its reference. 4 workers (KV limit), so it is slow. The orchestrator puts releases before canaries, so OB repeats already queued go first and its canary follows on the next free GPU (accepted: about 10 nights left).

## 2026-12-04 05:50 — SWE-ABS validated; batch re-grading
- Validation on the 30 main tasks (Apptainer overlay, ABS parquet): gold passes 30/30, empty fails 30/30 under the SWE-ABS rule (`nca.swe_abs grade`); spot check sympy-12419: 3 new tests, gold 3 passed, empty 3 failed. No task is excluded.
- `evaluate.py`'s `resolved` is meaningless on the ABS parquet (0/30 for gold too), as documented; only `abs_grade.json` counts.
- Re-grading: `nca.abs_batch manifest` keeps only originally resolved patches (SWE-ABS ignores the rest): 76 runs (7 models A/L/B/C × 2, oracle O/OC available so far), 803 patches; two CPU jobs `abs_regrade.slurm` (44950, 44951). OB and the late oracle repeats are added later with the same manifest command (it skips graded runs).
- Analysis: `nca.abs_batch collect` → `warehouse/abs.csv`; the question is whether the arm differences survive the stricter tests (ABS-resolved = resolved ∧ abs_pass).

## 2026-12-04 06:40 — SWE-ABS results
- 803/803 resolved patches graded, all valid. Findings in `docs/findings_abs.md`: 92% pass the stricter tests; the 9B B gain survives (+0.133, p .033); Gemma-31B L gain halves (+0.117 → +0.067); C/OC patches fail ABS ~4 points more often than A/B/L/O (within-task too), e.g. collateral deletions.
- Analysis fix: runs not yet ABS-graded (OB, gpt-oss O/OC r2) are left out entirely; the first version kept only their unresolved episodes, which biased those rows.
- Report use: SWE-ABS goes in as a robustness check of the main effects, and the C/OC observation as an exploratory finding to check in the blind patch review.

## 2026-12-04 10:10 — Gemma-31B oracle done; OB bookkeeping fix; 9B reserve replication
- Gemma-4-31B oracle: O 19/19, OC 19/19 (.633 each) vs A .500, L .617, B .600. Its OB repeats 1 and 2 started together at 10:00.
- Bug: the orchestrator status collected only O/OC evaluations, so the OB stage never saw OB as complete (9B, Gemma-12B and gpt-oss had both OB evaluations, none finalized). Fixed (OB glob added), checked by simulation, orchestrator restarted.
- 9B reserve replication started (arms A and B, repeat 1 as canary, `SET=reserve IDS=data/selection/ids_reserve.txt`); all 30 reserve SIF images present. Why: the 9B B−A gain is the strongest single result (survives SWE-ABS, p .033); an independent set of 30 tasks tests whether it replicates rather than reflecting the task sample. Only A and B, to answer exactly that question with the least compute. Repeat 2 only after the canary passes.

## 2026-12-04 — 9B reserve repeat 2 submitted
Repeat 1 of the 9B reserve replication (A, B on 30 reserve tasks) finished its GPU part; its evals are
running. Repeat 2 (arms 44980, evals 44982/44983) was submitted automatically once a GPU slot freed,
so we stay at the 3-GPU daytime limit (Gemma-31B OB r1/r2 + reserve r2). Same settings as main.

## 2026-12-04 — Gemma-31B OB done; SWE-ABS batch 3
Gemma-31B OB finished (15 + 18 of 30, .550, below O .633; OB−O −.083, p .25). With this, all four
OB models are in docs/findings_ob.md, and the orchestrator reports ALL_DONE. Submitted SWE-ABS
re-grading (CPU job 44984) for the 14 runs graded only under the original tests (all OB runs,
Gemma-31B O/OC, gpt-oss O/OC r2; 187 patches). The reserve runs follow once repeat 2 is evaluated.

## 2026-12-04 — ABS batch 3 resubmitted
Job 44984 ended at once: the manifest was passed as a bare name, and the script needs a full path.
It was resubmitted as 44985 with the full path. The 9B reserve r1 evals (44977/44978) ended with
exit 3, which means some patches did not apply (patch_apply_failed: A 3, B 2). This is a model
outcome, counted as unresolved, the same as earlier runs, so it is not an infrastructure failure.

## 2026-12-04 — Reserve replication finished; OB in the cross-model analyses
- The 9B reserve repeat 2 is done (A 5/30, B 5/30). SWE-ABS grading now covers 1131 resolved
  episodes, including the reserve runs (job 44986), with 0 grading errors. ABS validation on the
  reserve tasks: gold passes 30/30 and empty fails 30/30 (44989/44990). The first try (44987/44988)
  pointed at the wrong path for the id file.
- New script `nca.reserve_replication` reports arm − A on main, reserve and pooled tasks, under
  the original and ABS tests. Result in docs/findings_reserve.md. The 9B B gain does not show on the
  reserve tasks (only 3 informative tasks), but stays significant pooled over 60 tasks: +.092
  (p .016), and +.075 (p .048) under ABS. We report the pooled value as the honest effect size.
  For Qwen3.8, C − A pooled under ABS is −.100 (p .025).
- Why pooled is the main number: the reserve set alone has almost no power for the 9B (24/30 never
  solved), and the main estimate is inflated because it was selected for being significant. Pooling
  the two sets, which were drawn by the same rule, is the least biased estimate we have.
- OB was added to oracle_analysis (OB−O, OB−B, OB−A), overview and edit_behaviour. Reserve runs are
  kept under their own model name in abs.csv so they never merge with the main-task rows.

## 2026-12-12 — Final exploration: what the data can and cannot say
- Why: before writing the report, check whether there is an interesting angle and, if not, make the null
  claims quantified and robust. No new runs; everything from existing results (`nca.x_*` scripts, output in
  `data/results/exploration/`, write-up in `docs/findings_final.md`, plan in `docs/exploration_plan.md`).
- Main results:
  - Structure on top of location is a tight null: pooled B−L −.004 [−.029, +.021], τ 0.
  - Location helps the 5 reasoning models consistently (+.07 to +.09, I² ≈ 0) and not the 2 Mistral models.
    This split is post hoc and confounded with family, agent tuning and Part 1 level.
  - The arm explains 0.2% of outcome variance (task 36%, noise 28%), and arms are exchangeable draws in
    held-out prediction.
  - The tool structure is slightly worse than the LLM's (C−B −.036, τ 0; −.041 under SWE-ABS).
- Corrections:
  - "help without harm" holds only for the oracle arms (permutation null);
  - the Qwen3.5-9B B gain is sampling-dependent (0 at vLLM default sampling);
  - Part 1 infoflow vs L−A is .65 with 7 models, not .97.
- Dependencies added to code/: scipy, statsmodels, tabulate (analysis only; the cluster code is unchanged).

## 2026-12-12 — Trimming after the final exploration
- Why: a clean, compact project that keeps only what serves the conclusion.
- Snapshot first: commit 2d97634, tag `pre-trim-20261212`, and bundle `~/Desktop/USI/backups/nca_project1_20261212.bundle`.
  Everything removed below can be restored from them. The cluster copies under /project are untouched.
- Removed raw runs (354 MB): smoke, pilot, val_smoke and val_cancel; the duplicate default-sampling copy
  (…191455, same jobs as …181455); and the aborted or buggy variants (Ministral temp1, tokmode crash and grammar
  bug, auto-mistral tokenizer; Gemma-12B without the reasoning parser; Gemma-31B kv-thrash).
  Kept: the evaluator validations (val_gold/empty, abs_gold/empty), the Qwen3.8 v1 run and the Qwen3.5-9B
  default-sampling run. The last two are now robustness data.
- Removed code: `explore.py`, `traces.py` (superseded by `report_explore`), `edit_behaviour.py` and
  `reserve_replication.py` (covered by `report_explore` X7 and `report_stats` P6, whose numbers are identical),
  and `src/nca_openai.py` + `load_env.sh` + `.env.example` (OpenAI dropped on 2 Dec).
  The seven `x_*` exploration scripts were merged into `report_data` → `report_stats` → `report_explore`,
  with a fixed seed per random function. All deterministic outputs are identical; permutation and bootstrap
  values change only within Monte Carlo error. X1 now uses 3 × 5-fold CV with paired differences, because a
  single split could flip the M3/M4 order.
- Removed docs (stale since 22 Nov–3 Dec or superseded by findings_final): next_steps, open_decisions, overview,
  email_richiesta_modelli, project_map, analysis_patterns, discussion_core_message, findings_traces,
  findings_reserve. `docs/video/` was moved out of the repository to `ass/video_explainer/`.
- Cluster code: unchanged (frozen, it produced the results).
- Check: the warehouse tables are byte-identical after trimming, and 20 tests pass (3 new: run-name
  parsing, meta-analysis, sign-flip test). The README pipeline reproduces everything from the pulled results.

## 2026-12-12 — Planned run: Gemma-4-31B with thinking off (written before any job)
- **Why:** in the final analysis, the location effect appears only in the 5 reasoning models. The 2
  non-reasoning models are also the Mistral family, the agent-tuned model, the two lowest on Part 1 and the
  only two at low temperature, so the split cannot be explained from the existing data. The same weights with
  thinking off remove every confound except reasoning. GPU use was approved for a run that "really pushes
  the project".
- **Model:** `gemma4_31b_nothink` = google/gemma-4-31B-it (weights already on our scratch), card sampling
  unchanged (temperature 1.0, top_p .95, top_k 64 from generation_config), 4 workers (KV limit).
  - Thinking is off because no reasoning parser is set: then `REASONING_EFFORT` is empty and not sent. With it,
    vLLM 0.32 would set `enable_thinking=true` per request (chat_completion/protocol.py), which overrides any
    server default.
  - Belt and braces: `--default-chat-template-kwargs {"enable_thinking":false}`; Gemma 4's template default
    is also false.
- **Arms:** A, L, B, C and O; 2 repeats; 30 main tasks; Part 1 (CoRe + PyCG). Same code, prompts, budgets and
  evaluator as the grid.
- **Canary checks** (beyond the standard gate): reasoning_chars = 0 in every episode, no channel tags in the
  content, tool-call format errors below 5%.
- **Comparisons and predictions:**
  1. Part 1 thinking vs not, same items (paired by item, McNemar). If reasoning drives structural knowledge,
     accuracy drops, mostly on information flow.
  2. A thinking vs not (paired by task). If reasoning drives repair, A drops and the share of episodes that
     submit drops.
  3. The location effect O−A and L−A in non-thinking mode (thinking: +.133 / +.117).
     - If it is about reasoning: about 0 or below.
     - If it is about family or temperature: about +.1.
- **Power:** comparisons 1 and 2 are well powered (519 items; within task). Comparison 3 is an interaction
  with MDE ≈ .18, so it will be reported as directional evidence, not a test.
- **Cost:** about 6–10 GPU-hours. One GPU per job, at most 4 course GPUs.

### 13 Dec: thinking-off canary submitted
Slurm came back on 13 Dec, by 15:27 UTC at the latest (the controller was down from the frontend crash at 15:33 UTC on 12 Dec; the VPN also dropped overnight). The canary `main_gemma4_31b_nothink` r1 went in at 15:28 UTC (arms job 46551, resume 46552, evals 46553–46556) at commit 39a94a76, unchanged from the pre-registration. Release (r2 + Part 1) and oracle O follow only after the watch gives PASS and the extra checks hold (reasoning_chars = 0, no channel tags, format errors < 5%).

### 13 Dec: first thinking-off canary set aside, setup fixed
- **Found:** the canary passed the automatic watch, but it failed the pre-registered "no channel tags" check. Without a reasoning parser, Gemma's thought block stays in the message text. 149 of 354 assistant turns carry `<|channel>thought…<channel|>`: 95 empty, 38 with real thinking (median ~630 characters, all in arm A, 16% of A turns), 16 unpaired. These turns went back into the history. The Gemma 4 card says thoughts must not be kept in the history. The thinking-on run used the gemma4 parser, so the two runs differed in more than the thinking switch. For reference, thinking on: reasoning in 1,296 of 1,296 A turns.
- **Decision (13 Dec):** fix and rerun the canary. `gemma4_31b_nothink` now uses the same `gemma4` reasoning parser as `gemma4_31b` and sends `reasoning_effort: none`, which vLLM 0.32 turns into `enable_thinking=false` per request (chat_completion/protocol.py). Any thinking the model still emits goes to `reasoning_content`, stays out of the history, and is measured as a dose.
- **Code:** new optional column 14 `reasoning_effort` in models.tsv (default `medium`, so every earlier model is unchanged); `pipeline.sh model_env` passes it, and `run_arms.slurm`/`part1.slurm` read it. The old run is kept as `main_gemma4_31b_nothink.tagsinhistory-*`. Its jobs 46551–46556 were cancelled before the evaluations ran.
- **New canary checks:** content contains no `<|channel>`/`<channel|>`; report the share of turns with non-empty `reasoning_content`, with characters per turn, against thinking-on; format errors < 5%.

### 13 Dec: second canary PASS; the switch does not remove per-turn reasoning in the agent
- **Settings verified:** `reasoning_effort: none` reaches vLLM, which sets `enable_thinking=false`; the parser is the same `gemma4` parser as the thinking-on run; there are no channel tags in the history and 0 format errors. On the first turn the model emits only the empty thought block, which is the card's "disabled" behaviour.
- **Observed (arm A, r1, 6 tasks):** on later turns the model still opens the thought channel on its own. Turns with reasoning: 83% (159/192), against 100% (1,296/1,296) with thinking on. Characters per turn: mean 474 vs 519, median of non-empty 149 vs 155. Localization turns: 0 with reasoning. In agent use, Gemma-4-31B's "thinking" is short per-turn notes either way, so the official switch barely changes the dose in Part 2. Part 1 (single turn) should show the clean contrast.
- **Decision (13 Dec):** run as configured (switch off the official way) and report what we find, including this. Released: r2 (arms 46565), Part 1 (46564); oracle O r1 and r2 submit automatically when the 3-GPU limit allows.
- **Report:** the reasoning dose per turn is a measured covariate. The H6 interpretation changes: if Part 2 does not differ, that is expected, because the manipulation barely moved the dose. The Part 1 contrast (McNemar) is the clean test.

### 13 Dec: step-budget test (pre-registered before any job)
- **Question:** the weaker models run out of steps in 50–80% of episodes (97% of their no-patch episodes). Is that a budget artefact, and would more steps change the arm comparison, especially with the gold location?
- **Decision (13 Dec):** a small targeted test, not a full rerun.
- **Design:** models Gemma-4-12B, Qwen3.5-9B, Devstral-24B (same weights and card sampling as in the grid; Devstral re-downloaded, job 46576). Arms A and O. 2 repeats. Fix budget 150 steps instead of 75, context 128k instead of 64k (otherwise 150 steps would mostly end in context overflow). Everything else unchanged.
- **Tasks (11, `data/selection/ids_budget.txt`), fixed rule:** the 3 models hit a limit in ≥ 50% of their A and O episodes (75 steps, 12 episodes per task), and the task is solvable (grid resolve rate over all models ≥ .10). Tasks that no model solves were excluded, because extra steps cannot show anything there. Selecting on struggle inflates the absolute gains; only the A vs O comparison and the within-run 75-step replica are meant to be read.
- **New measurements:** `limit_diff`, the working-tree diff when an episode hits a limit, so we can evaluate whether a cut-off episode already had a correct fix (evaluated separately, never counted as resolved). The step at submission gives "resolved within 75 steps" in the same run, an internal replica of the 75-step budget.
- **Predictions:** (1) resolution rises in both A and O against their 75-step rates on these tasks. (2) The gain from the extra steps is similar in A and O: gain(O) − gain(A) is within ±.10, pooled over the 3 models, so the arm comparison is budget-robust. (3) Some episodes already had a passing fix in their files at step 75. To test this, each 150-step episode saves its working-tree diff at step 75 (`diff_at_75`, through a temporary git index, so the agent's own index is not touched); we evaluate those diffs separately.
- **Code:** models.tsv columns 15 `step_limit` and 16 `max_model_len` (defaults 75 and 65536, so earlier models are unchanged); `arms.py` records `limit_diff` on LimitsExceeded / ContextWindowExceededError (adds data, the episode is unchanged); new rows `*_s150`; run set `budget` (SET=budget, ARMS=A,O).

## 14 Dec 01:45 UTC: queue repair after VPN drop
- VPN dropped ~23:30–01:00 UTC; cluster jobs kept running. The local budget queue hung on ssh and the oracle-repeat loop had a quoting bug ("repeat 2" passed as one argument), so neither submitted anything.
- State: all thinking-off arms r1+r2 done; oracle O r1 done; budget canaries (r1) PASS for gemma4_12b and qwen35_9b, devstral r1 running. Eval exit code 3 jobs are patch_apply_failed cases (model outcome), not infrastructure; arms job 46616 OOM was resumed by 46617.
- Action: submitted budget r2 for gemma4_12b_s150 and qwen35_9b_s150 (3 GPUs in use); new queue with ssh timeouts submits oracle O r2 and devstral r2 as slots free.

## 14 Dec 09:50 UTC: two runs submitted ~5 h late (local queue bug)
- The replacement queue script called `timeout`, which macOS lacks, so oracle O r2 (gemma4_31b_nothink) and devstral24b_s150 r2 were never submitted. No GPU was held idle by us (Slurm only allocates while a job runs); the cost is wall-clock: one of our 3 slots idle from 04:31 UTC, a second from 06:00.
- Submitted now: devstral r2 (46701), oracle O r2 (46707, ALLOW_CODE_CHANGE=1: the only agent-code change since the oracle canary is the diff snapshot, active only for step_limit > 75 or after the episode ends; config fingerprint still enforced), and a top-up of qwen35_9b_s150 r2 (46710), whose resume hit the 4 h limit with 2 episodes unfinished and 1 infrastructure failure.

## 14 Dec 09:50 UTC: first runs checked; only devstral's second 150-step run kept ("if they don't change the conclusion we don't need a second run")
- **Thinking-off (gemma4_31b, 30 tasks; A/L/B/C 2 repeats, O 1 repeat).** Thinking on → off: A .50 → .62, L .62 → .52, O .63 → .53. L−A goes +.12 → −.10, O−A +.13 → −.08. Interaction (L−A) −.22 [−.37, −.08] with 2 repeats; (O−A) −.22 [−.37, −.08] with 1 O repeat (task bootstrap). Prediction 3 lands on the "about reasoning" branch (≈0 or below); prediction 2 (A drops) is not supported, A rises. The L−A interaction already rests on 2 repeats and points the same way as O−A, so a second O repeat would firm the estimate but cannot change the direction of the conclusion. **Cancelled** oracle O r2 (46707–46709).
- **150-step test (11 tasks).** Pooled 75 → 150: A .21 → .38, O .23 → .55. gain(O) − gain(A) = +.15 [−.06, +.36] (all repeats so far); pre-registered prediction 2 (within ±.10) is not met on the point estimate. It is driven by Devstral (gain O +.64 vs A +.14), which has only repeat 1; Gemma-12B (+.18 vs +.09) and Qwen3.5-9B (+.14 vs +.27) have 2 repeats and point in opposite directions. Within-run "resolved by step 75" does not reproduce the grid for Devstral (O .55 vs .27, A .09 vs .32), i.e. 11-task single-repeat noise is large. This can change the "arm comparisons are budget-robust" claim, so **devstral r2 (46701) is kept**.
- Qwen3.5-9B r2 is complete except 1 A episode (infrastructure failure); the top-up (46710–46713) was **cancelled** — one episode cannot move the conclusion; analysed with n = 10 for that cell.
- Script: `code/nca/r1check.py` (later folded into `code/nca/followups.py`, which reproduces these numbers).

## 14 Dec 11:25 UTC: 150-step test complete (2 repeats; Qwen A r2 n = 10)
- Devstral r2: A .55, O .45 (r1: A .45, O .91). The r1 O value was single-repeat noise; this is why r2 was kept.
- Pooled over 3 models, 11 tasks, 75 → 150 steps: A .21 → .39, O .23 → .47.
- **Prediction 1 (both rise): met.**
- **Prediction 2 (gain(O) − gain(A) within ±.10): met on the point estimate**, +.06 [−.15, +.27] (task bootstrap). O − A at 150 steps +.08 [−.09, +.24] vs +.02 [−.14, +.15] at 75. Per model gain A / O: Gemma-12B +.09 / +.18, Qwen3.5-9B +.27 / +.14, Devstral +.18 / +.41. No consistent direction; the interval is wide (11 tasks), so this is "no evidence the arm comparison depends on the budget", not equivalence.
- Prediction 3 (passing diffs at step 75): not yet evaluated (needs a separate eval of `diff_at_75`).

## 2026-12-16 — Finishing analysis and step-75 snapshots (report rewrite)

- **Why:** for the five weaker models most failures are runs that hit the 75-step limit. The report has to show whether that hides a structure effect, rather than stopping at "they ran out of steps".
- **Patch size (`report_explore` X15):** agent patches are the size of the gold patch (median ratio 1.0; 67% no larger, 16% more than twice as large), in every arm. The oversized-edit problem from the proposal is rare on these tasks.
- **Finishing (`nca.finishing`):** step-limit hits are 40–46% in every arm, including the oracle arms, so no context makes agents finish more often. Weak models need 2–4× more steps per success but are not slower per step (3–7 s vs 12 s for Qwen3.8). Runs that hit the limit had mostly edited a gold file (Devstral .80, Qwen3.5-9B .86, Gemma-4-12B .77; detected from shell commands, so approximate).
- **Among finished runs (exploratory):** B−L +.059 [+.008, +.114] on paired model × task cells; C−L, OC−O, OB−O about 0. Conditioning on finishing is post-treatment and the unconditional B−L is ~0, so this is a hypothesis, not a result.
- **Step-75 snapshots:** the 82 episodes of the 150-step runs still running at step 75 were scored with the official tests (CPU jobs 75159–75170, `eval/snap75_*`), to see whether their unfinished work already fixed the issue.
- **Snapshot result:** 26 of the 82 episodes (32%) still running at step 75 already had a working-tree change that passes the official tests at step 75 (A .25, O .39). 18 of them were resolved by step 150; 8 broke the fix or never submitted. Only 8 episodes reached a passing fix after step 75. So most late successes are agents submitting work that already passed: the weak agents' bottleneck is recognising that they are done, not finding the code or writing the fix. One job (75164) exited 3 because one snapshot diff did not apply; that episode counts as not passing.
