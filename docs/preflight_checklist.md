# Pre-flight checklist (before any new large launch)

Lesson from 22 Nov: problems appeared only at full scale (network, Python environment, parallel image downloads), because the smoke test was too small and too "warm". Every new launch (new model, new arm, new infrastructure) goes through these steps, in order. A step is ticked only with evidence (job id, file, number).

## A. Design (written in decision_log.md before running)
- [ ] What varies, what is fixed and why, for this launch.
- [ ] Outcomes and how each is computed: resolution (original + SWE-ABS), exact function F1, extra functions, churn, localization F1/hit@k, steps, tokens (including the localization phase), reasoning length.
- [ ] Comparisons and statistical tests (paired permutation, Holm across the primary comparisons).
- [ ] Number of repeats (new models: 1 repeat first, then 2, then 3 if time allows).

## B. Tools
- [ ] Static tool for condition C validated on PyCG (precision, recall, F1) and on the manual sample.
- [ ] Manual labels done by the author (independent reference).

## C. Infrastructure (each change re-validated)
- [ ] All task images prefetched as SIF (count = number of tasks).
- [ ] Evaluator on the current environment: gold patches 5/5 resolved, empty patches 0/5.
- [ ] Agent environment: no network (attempt fails), testbed Python, no future git history; check inside one real trajectory.
- [ ] Storage: nothing large in /tmp or $HOME; temporary files removed at job end.

## D. Model (for each new model)
- [ ] vLLM loads (tensor parallel size, context length, memory) in a short test job.
- [ ] Tool-call parser works: 0 format errors in the smoke test.
- [ ] Reasoning trace available or not (record which).

## E. Staged ramp-up
- [ ] Smoke: 5 pilot tasks × all arms × 1 repeat, 1 job. Read at least one trajectory per arm.
- [ ] Ramp: 1 job on 5 NEW tasks (images not used before), production settings (workers, context).
- [ ] Full launch only after A–E are ticked; then chained evaluation.

## F. After each run
- [ ] Every episode has an agent outcome (Submitted / LimitsExceeded / ContextWindowExceeded); infrastructure failures = 0.
- [ ] Audit of suspicious commands (network, git history) read by hand.
- [ ] Results pulled locally and committed; numbers logged with job ids.
