# Final findings (12 Dec 2026)

Design, hypotheses and the list of analyses: [analysis_design.md](analysis_design.md). Every number below
comes from `data/results/final/`, produced by `nca.report_data` → `nca.report_stats` → `nca.report_explore`
→ `nca.report_figures` (CPU only, about 3 minutes). Full tables are in `report_stats.md` and
`report_explore.md`; figures are in `final/figures/`.

**Claim labels.** **[PR]** pre-registered primary test (per model, Holm). **[P]** planned analysis written
down before looking (analysis_design §3). **[X]** exploratory, found while looking; it is a hypothesis, not a result.

Unit = task (30 SWE-bench Verified tasks; repeats averaged within task). Contrasts are paired within task.
"Pooled" is a DerSimonian–Laird random-effects meta-analysis over models. p-values are per-task sign-flip
permutation (per model) or normal (pooled).

## 1. The answer

1. **Giving a coding agent the structure of the code it must change (callers, calls, written fields) does not
   help, beyond telling it where to look.** This holds whether the structure comes from the LLM or from a
   static tool, holds when the structure was actually delivered, and holds under stricter tests. The
   pooled effect is −0.4 points (95% CI −2.9 to +2.1). [P]
2. **Telling a reasoning model where to look helps a little (+7 to +9 points, consistent across models).
   It does not help the two non-reasoning models.** [P for the location effect, X for the reasoning split]
3. **Agents rarely fail because they look in the wrong place (≤2% of episodes). They fail because they do
   not finish.** Knowing structure in isolation (Part 1) does not predict repair. [X]

Pre-registered: none of the 28 primary per-model tests (L−A, B−L, C−L, C−B × 7 models) is significant
after Holm (closest: Gemma-4-31B L−A +.117, raw p .017, Holm .068). [PR] Everything else is about pooling
models and ruling out explanations.

![effects](../data/results/final/figures/fig1_effects.png)

## 2. Design in one table

| | Part 1 (knowledge) | Part 2 (repair) |
|---|---|---|
| varied | model (7), property (data / control / infoflow; PyCG features) | arm (A, L, B, C; oracle O, OC, OB), model (7) |
| blocked | item (clustered CIs) | task, paired across arms |
| replicated | 1 pass (re-run checks below) | 2 repeats per cell |
| fixed | items, prompt, scorer, card sampling | agent + prompt except the context block; 75-step fix budget for every arm (localization +25 steps, counted as cost); 64k context; structure ≤ 8,000 chars, one renderer; no network; one evaluator |
| not controlled | pretraining contamination | model family ↔ reasoning ↔ temperature (see §5), harness fit (gpt-oss format errors) |

Arms: A plain; L own localization; B = L + structure extracted by the LLM; C = L + structure from static
tools; O gold location; OC = O + tool structure; OB = O + LLM structure. **Important design fact found in
this analysis:** B and C only differ from L when the model's own localization found code. Otherwise L, B
and C receive byte-identical prompts (an empty localization note). That was the case in 82–95% of cells for
Devstral, Gemma-12B, gpt-oss and Qwen3.5-9B, 37% for Gemma-31B, 45% for Ministral and 3% for Qwen3.8 (§4).

## 3. Structure on top of location: a quantified null

| evidence | result | label |
|---|---|---|
| pooled B−L / C−L, all cells | −.004 [−.029, +.021] τ 0 / −.029 [−.066, +.009] τ 0 | P |
| **pooled B−L / C−L, only cells where structure was delivered** | **−.019 [−.049, +.010] / −.048 [−.101, +.006]**, I² 0 | P |
| pooled OC−O / OB−O (structure on top of the gold location, always delivered) | +.023 [−.013, +.060] / −.005 [−.068, +.058] | P |
| same under SWE-ABS | B−L +.012 [−.026, +.049]; OC−O +.023 [−.013, +.060] | P |
| binary-outcome check, Mantel–Haenszel OR (strata model × task) | B vs L 1.26 [0.76, 2.10]; OC vs O 1.22 [0.79, 1.88]; OB vs O 1.04 [0.61, 1.76] | P |
| minimum detectable effect (80% power) | pooled B−L .036; per model .13 | P |
| leave one model out | B−L between −.009 and +.014 | P |
| **manipulation check: was the block used?** Block items the agent names before any tool output showed them, vs A/L on the same task (never shown the block) | items named per episode: B .49, C .67 vs L .20–.25, A .30–.38; episodes naming ≥ 1 item: C +8.5 points (±6), B +4.5 (±7) | X |
| does using the block go with success? (within model × task) | r .015; resolve .52 with use vs .52 without | X |
| block length (delivered cells; median ~500 characters) | B−L ρ .02 [−.16, .20], C−L ρ .10 [−.08, .29] | X |
| task-feature moderators (callers, calls, writes, #targets, issue features) | none positive; B−L slightly lower on structurally richer tasks (ρ −.12 to −.18; 4 of 84 tests, chance level) | X |
| extraction accuracy (B, within model × task) | slope +.02, ρ .08, n 134 | X |
| patch footprint (churn, extra functions/files, function F1) | all arm differences within ±2 lines / ±.03 functions | X |

Reading: the agents read the block (they name its callers and fields more often than agents that never saw
it), but using it does not change whether they succeed. The null is not "the block was never delivered"
(the delivered-only estimate is the same) and not "the block was ignored" (manipulation check).

## 4. What noise looks like: a placebo built into the design [X]

Where L, B and C received identical prompts, their differences are pure sampling noise. Across 18 such
per-model comparisons, none reaches p < .05 (the test is calibrated), but differences reach **21 points**
(mean |diff| .052). With structure delivered, differences are similar in size (mean |diff| .094, also
0/18 significant).

![placebo](../data/results/final/figures/fig3_placebo.png)

Consequence: no single per-model arm difference below about .2 should be interpreted. **The Qwen3.5-9B
"B gain" from the main grid (+.167, p .008) is this case.** Structure was delivered in 3 of its 60 B
episodes. Its L, B and C prompts were otherwise identical, and their gaps over A range from +.07 to +.17.
At vLLM default sampling the same model gives A = B = .25. It is noise plus a low A draw, not a structure
effect.

Variance decomposition of 1,680 grid episodes [P]: task 36%, sampling noise 28%, task × model 17%,
model 15%; arm × task 1.8%, arm × model 0.6%, arm 0.2%.

![variance](../data/results/final/figures/fig2_variance.png)

Exchangeability [X]: one episode of a *different* arm predicts a repeat almost as well as one episode of the
same arm (log loss .488 vs .467; accuracy .81 vs .82). In nested logistic models (3 × 5-fold CV), adding
task × model improves held-out loss by .0157 (SE .0009). Adding the arm, or arm × task, changes it by ≤ .002.

## 5. Where something does help: location, for reasoning models

| contrast | all 7 models | reasoning (5) | non-reasoning (2) | label |
|---|---|---|---|---|
| O−A gold location | +.055 [+.001, +.110] | **+.090 [+.04, +.14]**, I² 0 | −.019 | P / X |
| L−A, cells where localization found code | +.066 [+.015, +.117], I² 0 | **+.078 [+.023, +.133]**, I² 0 (4 models) | −.008 | P / X |
| OC−A / OB−A | +.073 / +.112 (4 models) | +.091 | +.033 | P |
| Mantel–Haenszel OR, L vs A / O vs A | 1.53 / 1.85 | **2.14 / 2.37** (p .007 / .001) | | P |
| same under SWE-ABS | | O−A +.111, L−A +.052, I² 0 | ≤ .01 | P |

- The location effect holds where a location was actually delivered (L on found-code cells, and O). In
  cells where the localization was empty, L/B/C vs A is +.02 overall but +.07 for reasoning models. That is
  either the empty note changing behaviour or a low A draw (A is the shared reference of three contrasts);
  the data cannot separate the two. [X]
- **The reasoning split is confounded.** The two non-reasoning models are the two Mistral-family models,
  the only agent-tuned model, the two lowest on Part 1, and the only two run at low temperature (0.05,
  0.15, per their cards; all others ≈ 1.0). Any of these could be the reason. [X]
- Global null [P]: permuting arm labels within model × task, 5 of 21 grid cells have |t| > 2.05 (0.9
  expected, p .006). The signal in the table is real, and it sits in the location arms of the reasoning models.
- Rescued vs lost tasks [X]: against a permutation null, "help without harm" holds for the oracle arms
  (O p .03, OC p .005, OB p .011), not for L (p .37) or C (p .28).
- Gains sit on tasks that other models solve 50–80% of the time (O−A +.10, B−A +.13). Tasks no model solves
  stay at about 2% in every arm. [X]

## 6. Why agents fail [X]

![outcomes](../data/results/final/figures/fig4_outcomes.png)

- "Wrong file" is ≤ 2% of episodes for every model. Strong models fail mostly by a wrong fix in the right
  function (24–25%). Weak ones fail by not producing a patch (56–92%), and 97% of those episodes hit the step
  or context limit (87% before a fix on 13 Dec: the context-limit status was matched by the wrong name).
- Not finishing is not being lost [X]: of the 757 step-limit episodes, 91% had edited code (median 16 edits,
  first edit at step 11) and 76% had run a test or script after editing. Their edits were discarded,
  because mini-SWE-agent only writes a patch on submit. For the five weaker models the chance of resolving
  in the next 10 steps, given still running, stays at 5–7% from step 30 to step 75 and does not fall. A
  larger budget would probably raise their resolve rates; we cannot say by how much. The budget was the
  same for every arm, so the arm comparisons are unaffected. Strong models rarely hit the limit (Qwen3.8
  5%, Gemma-31B 12%; median 20–30 steps to a resolved patch).
- The limit is not a localization problem [X]: for the weaker models the share hitting a limit is the same
  with the gold location (O .65, OC .62, OB .56) as without (A .66, L/B/C .66), and so is the late
  conversion (resolved, given still running after step 40: A .16, L/B/C .17, O/OC .19, OB .24). More
  steps would lift every arm by a similar amount.
- Context helps reasoning models mainly by turning unfinished episodes into finished ones (no patch .46 in A
  vs .39–.45 with context). This matches the strongest cross-model predictor of repair: the share of
  episodes that submit (ρ .93 with A).
- Behaviour: context moves the first edit 1.5 steps earlier (L/B/C) or 4 steps (oracle) and reduces searching
  by 2–6 points. Behaviour clusters follow the model, not the arm. Within a task, episodes that run tests
  resolve more and episodes with many commands resolve less.

## 7. Part 1 and RQ3

- RQ1 [P]: CoRe accuracy .64–.89 (baseline .52); information flow is the hardest property; PyCG F1 .40–.88.
- Items matter more than models [X]: 41% of the variance in item correctness is the item, 5% the model. 43%
  of items are solved by all 7 models and 1% by none. Models agree on which items are hard (κ .36).
- Error profiles [X]: reasoning models are conservative. They miss information-flow dependences (16–43%)
  but rarely invent them (≤ 11%). Ministral says "dependent" almost indiscriminately (52–59% false positives
  on data and infoflow).
- Thinking length signals uncertainty [X]: on the same function, wrong answers come with 1.25–2× longer
  reasoning.
- Reliability [P]: a second Part 1 run agrees on 95% of items (Qwen3.8), and 91% across sampling settings
  (Qwen3.5-9B); accuracy changes by ≤ .02.
- RQ3 [P, 7 models, exact permutation p over 5,040 orderings, Holm over 41 pairs]: CoRe vs A ρ .46 (p .30);
  PyCG vs A .75 (p .07); submit rate in A vs A .93 (p .007). CoRe vs L−A .94 (p .005) and infoflow vs O−A
  .93 (p .007) are the only hints that structural knowledge matters, and both are tied to *location*. None
  survives Holm (.20, .27), and the same two low-CoRe models drive them (§5 confound). Gains are unrelated to
  the baseline (A vs mean help ρ .07), so they are not a floor or ceiling effect.

## 8. Tool vs LLM structure [P]

C−B pooled −.036 [−.069, −.004], τ 0; under SWE-ABS −.041 [−.071, −.012]. Mantel–Haenszel C vs B OR .68
[.41, 1.12]. On delivered cells only, −.020 [−.12, +.08]. The tool facts are more accurate (caller F1 .98 vs
.35 in the manual check) but do not help more. Where they cost anything, it is in patches that pass the
original tests and fail stricter ones (findings_abs §3).

## 9. Robustness of the headline effects [P]

| effect | main grid | SWE-ABS | reserve | pooled 60 | other sampling | verdict |
|---|---|---|---|---|---|---|
| Qwen3.5-9B B−A | +.167 (.008) | +.133 (.033) | +.017 | +.092 (.017) | +.000 | noise: L, B, C identical prompts (§4) |
| Gemma-4-31B L−A | +.117 (.017) | +.067 (.22) | – | – | – | half is weak-test passes |
| Qwen3.8 C−A | +.017 | −.033 | −.150 (.047) | ABS −.100 (.028) | v1 +.039 | tool structure may hurt a strong model |
| Gemma-4-12B OB−A | +.167 (.002) | +.150 (.003) | – | – | – | robust (gold location) |

The reserve set has almost no power for the 9B (24 of 30 tasks never solved, 3 always solved, 3 informative).

## 10. Cost, contamination [X]

- Structure arms cost 5–26% more tokens than A. For 4 of 7 models, A sampled twice (pass@2, needs a
  verifier) is at least as good as the best context arm; for the other 3 the best arm leads by 1–2 points.
- About 20% of resolved patches reproduce the gold added lines almost verbatim (vs 2.4% of failures),
  concentrated in 5 short-fix tasks. The share does not depend on the arm. Without those 5 tasks, the pooled
  effects keep their sign (O−A .041, OB−A .098, B−L −.005).

## 11. Limitations

30 tasks (60 for two models), 2 repeats, 7 models; per-model effects below ~.13–.2 are not resolvable (§4).
The reasoning split is post hoc and confounded (§5). The structure block is short (median ~500 characters,
13–15 items), so a much richer structure (e.g. full data-flow slices) is untested. For 4 models the
localization phase mostly failed, so their B and C arms rarely received structure. One agent harness
(mini-SWE-agent); gpt-oss loses about half its steps to tool-call format errors in it. Contamination
cannot be excluded (§10). The blind human patch review promised in the proposal is still open.

## 12. Core message for the report

> A coding agent does not need to be told how the code it must change is connected. Across 7 open models,
> 30 SWE-bench Verified tasks and 2,760 episodes, adding the callers, calls and written fields of the target
> code, whether extracted by the model or by a static tool, adds nothing beyond the location itself (pooled
> −0.4 points, 95% CI ±2.5; also when the structure was delivered and when the agent demonstrably used it).
> The location helps models that reason (+7 to +9 points), not the others. Agents almost never fail by
> looking in the wrong place; they fail by not finishing. How well a model answers structural questions in
> isolation does not predict how well it repairs code.

Corrections to earlier notes (3 Dec; removed, in git at tag `pre-trim-20261212`): "help without harm" holds
only for the oracle arms; the Qwen3.5-9B B gain is noise (identical prompts); infoflow vs L−A is ρ .65 with
7 models, not .97.

## Added 14 Dec: thinking-off and step-budget tests
- **Thinking off removes the location effect [X, pre-registered].** Gemma-4-31B, thinking on → off: A .50 → .62, L .62 → .52, O .63 → .53 (O one repeat). L−A +.12 → −.10, change −.22 [−.37, −.08]; O−A +.13 → −.08, change −.22 [−.37, −.08]. Lands on the predicted "about reasoning" branch. Caveat: in the agent the switch reduces reasoning (median per episode 20k → 12.5k chars in A) rather than removing it; Part 1 has none.
- **Thinking off lowers structural knowledge but not repair [X].** CoRe .89 → .79 (McNemar 74 vs 23, p < .001; drop on control and data, not infoflow); PyCG F1 .86 → .74. A rises (.50 → .62). Within-model instance of RQ3. Predictions 1 (drop mostly on infoflow) and 2 (A drops) not supported.
- **Twice the step budget raises arms alike [X, pre-registered].** 3 weak models, 11 limit-heavy tasks, 2 repeats, 150 steps / 128k: A .21 → .39, O .23 → .47; gain(O) − gain(A) +.06 [−.15, +.27], within ±.10, no consistent direction across models. Levels are budget-dependent; no evidence the arm comparison is. diff_at_75 (prediction 3) not evaluated.
