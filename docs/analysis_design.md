# Final analysis: design, hypotheses, exploration plan (12 Dec 2026)

Purpose: decide whether there is an interesting, defensible angle in the data, and if not, be able to
say "structure knowledge does not predict repair and extra structure does not help (except where
shown)" with tests that rule out the usual objections. Everything here uses data already collected;
no new GPU runs. Source table: `data/results/final/episodes.parquet` (`nca.report_data`), one row
per evaluated episode across all runs (grid, oracle, reserve, set-aside variants).

## 1. What is fixed, what varies

| | Part 1 (knowledge) | Part 2 (repair) |
|---|---|---|
| **Varied (factors)** | model (7); property (data, control, infoflow; PyCG feature) | arm (A, L, B, C; oracle O, OC, OB); model (7) |
| **Blocking** | item / function (clustered CIs) | task (30 main + 30 reserve), paired across arms |
| **Replication** | single pass per item | 2 repeats per cell (3 for the Qwen3.8 v1 pilot design) |
| **Fixed** | items, prompt, answer format, scorer, per-model card sampling | agent (mini-SWE-agent 2.2.8) and prompt except the context block; equal 75-step *fix* budget for every arm (localization's 25 steps are extra and reported as cost, since 27 Nov); 64k context; structure ≤ 8,000 chars with one renderer for B, C, OC, OB; no network, no future git history; same evaluator (Apptainer overlay); per-model card sampling, temperature 1.0 except Ministral (0.05, card) |
| **Not controlled (threats)** | pretraining contamination | harness fit per model (gpt-oss format errors), repository familiarity, run-to-run sampling noise |

Natural variations already in the data (not pre-registered, used as robustness checks):
- Qwen3.5-9B at vLLM default sampling (top_p 1.0, no top_k), all 4 arms × 2 repeats.
- Qwen3.8-27B "v1" (pilot design, 3 repeats, sandbox evaluator; 95 episodes lost to an infra error).
- Reserve tasks: Qwen3.8 A/L/B/C and Qwen3.5-9B A/B, 2 repeats each.

## 2. Hypotheses

- **H1 (knowledge, RQ1):** models answer structural questions above the majority baseline; accuracy differs by property (infoflow hardest).
- **H2 (structure helps, RQ2):** P(resolved | B or C) > P(resolved | L) > P(resolved | A), within task.
  - H2a: localization first (L − A) > 0. H2b: structure on top (B − L, C − L) > 0. H2c: extractor matters (C − B ≠ 0).
- **H3 (link, RQ3):** models with better Part 1 scores (a) repair better, (b) gain more from structure. Within model: episodes with accurate B extraction resolve more.
- **H4 (moderators):** the structure gain is larger (a) when localization is the bottleneck (oracle headroom), (b) when the gold code is structurally entangled (many callers/writes), (c) for medium-difficulty tasks, (d) for agents in a middle capability band (not at floor or ceiling).
- **H0 framing:** for each H2 contrast we report the estimate, its CI, and an equivalence bound, so "no effect" is quantified, not just "not significant".

## 3. Planned analyses (P) and exploratory (X)

P1. Random-effects meta-analysis over models of each arm − A (paired per task), pooled effect, τ², I², Cochran Q (is the effect heterogeneous across models?).
P2. Equivalence (TOST, ±0.10 and ±0.05) per model and pooled.
P3. Global null: permutation of arm labels within task × model; observed number of p < .05 results vs the null distribution (does the whole table show more signal than chance?).
P4. Noise floor: repeat-vs-repeat differences of the same arm vs arm-vs-arm differences.
P5. Variance decomposition of resolved: task vs model vs arm vs repeat (mixed model / ANOVA on logits).
P6. Robustness of the significant effects across settings (sampling variant, v1, reserve, SWE-ABS).

X1. Item response theory (Rasch): task difficulty × configuration ability; is the arm a uniform ability shift or task-specific (differential item functioning)?
X2. Recommender-style low-rank factorization of the config × task matrix: does adding an arm-specific latent factor improve held-out prediction over model + task effects?
X3. Similarity of solved-task sets (Jaccard): repeat-repeat vs arm-arm vs model-model; clustering of configurations (by model or by arm?).
X4. Structural moderators of the gold code (callers, calls, writes, #targets): does structure help where the code is entangled?
X5. Cost-effectiveness: structure vs simply sampling A twice (pass@2) at equal tokens.
X6. Capability band: gain vs baseline A (inverted U?), ceiling/floor artefacts.
X7. Behaviour: action mix in trajectories (read/search/edit/test/submit) per arm; does structure change how the agent works?
X8. Stability: does structure make outcomes more consistent across repeats (variance reduction)?
X9. Per-episode RQ3 across all models (extraction accuracy vs resolved, task fixed effects).
X10. Memorization proxy: tasks solved in very few steps; does the arm matter there?

Added in the second round (12 Dec, after the first findings):
- D: contrasts stratified by structure delivery (B/C only differ from L when the model's own localization
  found code), and a placebo calibration on cells where L, B and C had identical prompts.
- Mantel–Haenszel odds ratios (strata model × task) as a binary-outcome check of P1.
- X11: block length vs effect. X12: manipulation check (block items named before seen). X13: Part 1 at item
  level (variance, error direction, reasoning length, re-test). X14: outcome classes.
- H6 (planned run, see decision_log 12 Dec): Gemma-4-31B with thinking off. It separates reasoning from family
  and temperature.

Code: `nca.report_stats` (P, S, D, RQ3) and `nca.report_explore` (X). Each result goes in `docs/findings_final.md`, marked P or X, with n and the comparison it is against.
