# SWE-ABS re-grading: do the effects survive stricter tests?

Data: `data/results/warehouse/abs.csv` (one row per originally resolved episode, 990 episodes,
7 models, arms A/L/B/C and O/OC × 2 repeats; OB × 2 repeats for the 4 models that have it),
`abs_effects.csv` (per model and arm: resolve rate under the original tests and under SWE-ABS,
arm − A, per-task paired sign-flip p, unadjusted). Scripts: `nca.abs_batch`, `nca.abs_effects`.
ABS-resolved = originally resolved AND every test of the SWE-ABS test patch passes
(SWE-ABS definition, arXiv 2603.00520).

## Validation
Gold patch passes ABS on 30/30 main tasks, the empty patch fails 30/30; no task excluded. Ignoring
tests that also fail under gold changes nothing (abs_pass_vs_gold = abs_pass everywhere).

## 1. Most resolved patches are real fixes
92% of resolved patches also pass the stronger tests (A .93, L .93, B .93, O .93, OB .91, C .89, OC .90).
Failures are concentrated: sympy-13877 fails under ABS for every arm and model (20 of 63 failures);
pytest-5787 likewise.

## 2. The headline effects, original → ABS (arm − A, per-task paired sign-flip p)
| model, arm | original | SWE-ABS |
|---|---|---|
| Qwen3.5-9B B | +0.167 (p .008) | **+0.133 (p .033)** |
| Qwen3.5-9B OC | +0.117 (p .062) | +0.117 (p .061) |
| Gemma-4-12B OC | +0.133 (p .035) | +0.133 (p .035) |
| Gemma-4-12B B | +0.117 (p .090) | +0.083 (p .275) |
| Gemma-4-31B L | +0.117 (p .017) | +0.067 (p .218) |
| Gemma-4-31B B | +0.100 (p .030) | +0.083 (p .063) |
| Qwen3.8-27B C | +0.017 | −0.033 |
| Gemma-4-12B OB | +0.167 (p .002) | +0.150 (p .003) |
| gpt-oss-120b OB | +0.150 (p .078) | +0.133 (p .095) |
| Gemma-4-31B O | +0.133 (p .017) | +0.117 (p .031) |
| Gemma-4-31B OB | +0.050 | +0.017 |
| Qwen3.5-9B OB | +0.067 | +0.050 |

The 9B structure gain (B) survives the stricter tests: it is not a weak-test artefact. Gemma-31B's
own-localization gain shrinks by about half, so part of it came from patches that pass only the
original tests. The OB effects also survive (Gemma-12B OB +.150, p .003); with gold locations the
ABS pass rate stays at .91–.95, so oracle-arm gains are not weak-test artefacts either.

## 3. Deterministic-structure arms produce slightly more test-passing-but-wrong patches
ABS pass rate among resolved patches: C .887 and OC .903 vs A .932, B .929, L .925, O .930, OB .914.
(Numbers in the bullets below are from the first 803 episodes, before Gemma-31B O/OC r2 and OB were added; the direction is unchanged.)
- Pooled C − A −0.044 (task bootstrap 95% CI [−0.10, +0.003]); OC − A −0.041 [−0.086, −0.003].
- Not one task: without sympy-13877, C .90 vs A .95.
- Within tasks solved by both arms: C −0.044, OC −0.037, B +0.002, L +0.012.
- Spread over 6–7 tasks (sphinx-7910, sympy-12419, sympy-22714, sklearn-26323, astropy-13579,
  django-15741), mostly Qwen3.8 (12) and Devstral (8).

Example: devstral C r1 on sympy-12419 fixes `Identity._entry` (KroneckerDelta for symbolic indices)
but also deletes the adjacent `_eval_determinant`. The original tests do not notice; the ABS test
on the diagonal sum does.

Reading (exploratory, small counts, no multiplicity correction): the tool structure (callers/calls)
sometimes widens the edit beyond the needed change, and part of the extra code is wrong in ways
weak tests miss. This fits the earlier observation that C raises precision less than B for weak
models. Worth a check in the blind patch review: are C/OC patches larger or do they touch more
functions on the tasks where they fail ABS?

## To add
Reserve runs (9B A/B, Qwen3.8 A/L/B/C): graded in job 44986; gold/empty check on the reserve tasks in
jobs 44987/44988. Results in `findings_final.md` §6.
