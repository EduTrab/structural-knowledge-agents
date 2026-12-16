"""Check the first episodes of a running arms.py repeat (the canary of a new model).

Reads the trajectories saved after every step, while the job runs, and answers:
  PASS  the model works with our agent setup: release the other jobs of this model;
  FAIL  stop the job and fix the cause (wrong parser, broken localization, failures);
  WAIT  too few finished units to judge yet.
A verdict needs at least 300 model steps and 5 finished localizations; finished fix episodes are
checked once 5 exist (a parser problem shows up in the steps long before an episode ends).
Checks: infrastructure failures (any outcome other than an agent outcome), tool-call format
errors per model step (a wrong tool parser shows up here first), localization answers that parse
into files, structure delivered to B/C, finished fix episodes that submit a non-empty patch.
Also prints throughput hints from the vLLM log. Only the standard library is used, so it runs on
the login node: python3 canary_check.py --out <run dir> [--repeat 1]
Exit code: 0 PASS, 1 FAIL, 3 WAIT.
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

FINAL = {"Submitted", "LimitsExceeded", "ContextWindowExceededError"}
MIN_LOC, MIN_FIX = 5, 5               # evidence needed before a verdict
MAX_FORMAT_RATE, WARN_FORMAT_RATE = 0.70, 0.03  # a wrong parser gives ~100%; weak models make their own
MIN_LOC_FILES, MIN_STRUCTURE, MIN_PATCH = 0.7, 0.5, 0.5


def load(p: Path) -> dict | None:
    try:
        return json.loads(p.read_text())
    except (OSError, json.JSONDecodeError):
        return None  # missing, or being written right now


def valid_json(text: str) -> bool:
    """Same rule as arms.parse_json_obj: some balanced {...} in the answer is a JSON object."""
    for i, ch in enumerate(text):
        if ch != "{":
            continue
        depth = 0
        for j in range(i, len(text)):
            depth += text[j] == "{"
            depth -= text[j] == "}"
            if depth == 0:
                try:
                    if isinstance(json.loads(text[i: j + 1]), dict):
                        return True
                except json.JSONDecodeError:
                    pass
                break
    return False


def part1_check(d: Path) -> list[str]:
    """Parsed answers and empty replies in the Part 1 outputs written so far."""
    problems = []
    for f in sorted(d.glob("*.jsonl")):
        rows = [json.loads(l) for l in f.read_text().splitlines() if l.strip()]
        if not rows:
            continue
        parsed = sum(r.get("parsed") is not None for r in rows)
        empty = sum(not str((r.get("responses") or [{}])[-1].get("content") or "").strip() for r in rows)
        retried = sum(len(r.get("responses") or []) > 1 for r in rows)
        print(f"  part1 {f.name}: {len(rows)} items, parsed {parsed}, retried {retried}, empty last reply {empty}")
        if len(rows) >= 20 and parsed < 0.8 * len(rows):
            problems.append(f"Part 1 {f.name}: only {parsed}/{len(rows)} answers parsed")
    return problems


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", type=Path, required=True, help="arms.py output directory of the run")
    ap.add_argument("--repeat", type=int, default=1)
    ap.add_argument("--reasoning", action="store_true", help="the model has a reasoning parser: expect reasoning")
    ap.add_argument("--part1", type=Path, help="Part 1 output directory to check as well")
    args = ap.parse_args()
    r = f"r{args.repeat}"

    steps = fmt_errors = empty_steps = reasoning_steps = 0
    nested = 0
    fix_sub = 0
    fix_done, fix_patch, fix_diff, infra, running, examples = 0, 0, 0, [], 0, []
    by_arm: dict[str, dict[str, int]] = {}
    for arm_dir in sorted(p for p in args.out.iterdir() if p.is_dir() and (p / r).is_dir()):
        arm = arm_dir.name
        pattern = "*/loc.traj.json" if arm == "loc" else "*/*.traj.json"
        for t in (arm_dir / r).glob(pattern):
            traj = load(t)
            if traj is None:
                continue
            msgs = traj.get("messages", [])
            for m in msgs:
                if m.get("role") != "assistant":
                    continue
                steps += 1
                acts = (m.get("extra") or {}).get("actions") or []
                cmds = [a.get("command") for a in acts]
                nested += sum(not isinstance(c, str) and c is not None for c in cmds)  # e.g. {"command": {...}}
                empty_steps += not any(str(c or "").strip() for c in cmds)
                reasoning_steps += bool(str(m.get("reasoning_content") or "").strip())
            fmt_errors += sum("Tool call error" in str(m.get("content", "")) for m in msgs if m.get("role") != "assistant")
            status = (traj.get("info") or {}).get("exit_status")
            c = by_arm.setdefault(arm, {})
            c[str(status)] = c.get(str(status), 0) + 1
            if status in (None, ""):  # saved after a step, episode still running
                running += 1
            elif status not in FINAL:
                infra.append(f"{arm} {t.parent.name}: {status}")
            elif arm != "loc":
                fix_done += 1
                fix_sub += status == "Submitted"
                patch = ((traj.get("info") or {}).get("submission") or "").strip()
                fix_patch += bool(patch)
                if patch:
                    # git apply / patch -p1 accept a unified diff with or without the "diff --git" line
                    fix_diff += "\n@@" in patch and ("diff --git" in patch or ("--- " in patch and "+++ " in patch))
                    if len(examples) < 2:
                        examples.append(f"{arm} {t.parent.name}: {len(patch)} chars, " + patch.splitlines()[0][:80])

    loc_done = loc_files = struct = loc_sub = loc_empty = loc_bad_json = 0
    for ctx in (args.out / "loc" / r).glob("*/contexts.json"):
        st = load(ctx)
        loc = load(ctx.parent / "loc.json")
        if st is None or loc is None:
            continue
        loc_done += 1
        if loc.get("exit_status") == "Submitted":  # out of steps is a model outcome, not a format problem
            traj = load(ctx.parent / "loc.traj.json") or {}
            if not ((traj.get("info") or {}).get("submission") or "").strip():
                loc_empty += 1  # submitted without writing the answer: a model mistake, nothing to parse
                continue
            if not valid_json(((traj.get("info") or {}).get("submission") or "").strip()):
                loc_bad_json += 1  # malformed answer written by the model: nothing a parser should accept
                continue
            loc_sub += 1
            loc_files += bool(loc.get("files"))
        struct += bool(st.get("structure_given"))

    rate = fmt_errors / steps if steps else 0.0
    print(f"run {args.out.name} {r}: model steps {steps}, unfinished episodes {running}")
    print(f"  exit status per arm: {json.dumps(by_arm, sort_keys=True)}")
    print(f"  tool-call format errors: {fmt_errors} ({rate:.1%} of steps); steps without a command: {empty_steps}; "
          f"steps with reasoning: {reasoning_steps}; malformed commands: {nested}")
    print(f"  localizations finished: {loc_done}; valid answers: {loc_sub} (empty: {loc_empty}, malformed JSON: {loc_bad_json}), "
          f"of which name files: {loc_files}; "
          f"structure delivered: {struct}")
    print(f"  fix episodes finished: {fix_done}; submitted: {fix_sub}; non-empty patch: {fix_patch}; valid diff: {fix_diff}")
    for e in examples:
        print(f"    patch {e}")
    print(f"  infrastructure failures: {len(infra)}" + "".join(f"\n    {x}" for x in infra[:10]))

    infos = sorted(args.out.glob("run_info-*.yaml"), key=lambda p: p.stat().st_mtime)
    if infos:
        keep = [l for l in infos[-1].read_text().splitlines() if l.split(":")[0] in ("temperature", "vllm_extra_args")]
        print("  settings: " + "; ".join(keep))
    logs = sorted(args.out.glob("vllm-*.log"), key=lambda p: p.stat().st_mtime)
    if logs:
        text = logs[-1].read_text(errors="replace")
        m = re.search(r"reasoning_parser='([^']*)'", text)
        if m:  # what vLLM really runs with, to compare with models.tsv
            print(f"  vLLM reasoning parser: {m.group(1) or '(none)'}")
        lines = [l for l in text.splitlines() if "throughput" in l]
        if lines:
            m = re.search(r"(Avg generation throughput.*)", lines[-1])
            print(f"  vLLM: {m.group(1) if m else lines[-1][-200:]}")

    fails, waits, warns = [], [], []
    if infra:
        fails.append(f"{len(infra)} infrastructure failures")
    if steps >= 50 and rate > MAX_FORMAT_RATE:
        fails.append(f"format errors {rate:.0%} of steps (tool parser?)")
    elif rate > WARN_FORMAT_RATE:
        warns.append(f"format errors {rate:.1%} of steps")
    has_loc = (args.out / "loc" / r).is_dir()  # oracle runs (O/OC) have no localization phase
    if not has_loc:
        n_oracle = len(list((args.out / "oracle" / r).glob("*/contexts.json")))
        print(f"  oracle contexts prepared: {n_oracle}")
        if n_oracle < MIN_LOC:
            waits.append(f"{n_oracle}/{MIN_LOC} oracle contexts")
    elif loc_done < MIN_LOC:
        waits.append(f"{loc_done}/{MIN_LOC} localizations")
    else:
        # format checks only: a weak model that runs out of localization steps is a result
        if loc_sub == 0 and loc_done >= 2 * MIN_LOC:  # a model that never answers in time: an outcome, not a wait
            warns.append(f"no localization answer in {loc_done} finished localizations (model outcome; format unchecked)")
        elif loc_sub == 0:
            waits.append("no localization answer yet (answer format unchecked)")
        elif loc_files < MIN_LOC_FILES * loc_sub:
            fails.append(f"only {loc_files}/{loc_sub} localization answers parse into files (parser?)")
        if loc_bad_json:
            warns.append(f"{loc_bad_json} localization answers are malformed JSON (model outcome)")
        if loc_empty:
            warns.append(f"{loc_empty} localizations submitted without an answer (model outcome)")
        if loc_files and struct < MIN_STRUCTURE * loc_files:
            fails.append(f"structure delivered for only {struct}/{loc_files} localizations that name files")
        if loc_sub + loc_empty + loc_bad_json < 0.5 * loc_done:
            warns.append(f"only {loc_sub + loc_empty + loc_bad_json}/{loc_done} localizations submitted within the step limit (model outcome)")
    if steps < 300:
        waits.append(f"{steps}/300 model steps")
    if steps >= 50 and nested > MAX_FORMAT_RATE * steps:
        fails.append(f"{nested}/{steps} malformed commands (tool parser?)")
    elif nested:
        warns.append(f"{nested} malformed commands (model outcome)")
    if steps >= 50 and empty_steps > MAX_FORMAT_RATE * steps:
        fails.append(f"{empty_steps}/{steps} steps without a command")
    if args.reasoning and steps >= 50 and reasoning_steps < 0.5 * steps:
        fails.append(f"reasoning in only {reasoning_steps}/{steps} steps (reasoning parser?)")
    # a broken submission path gives close to 0% valid diffs; weak models submit code or prose now and then
    if fix_patch >= 5 and fix_diff < 0.5 * fix_patch:
        fails.append(f"only {fix_diff}/{fix_patch} patches are valid diffs")
    elif fix_patch and fix_diff < 0.8 * fix_patch:
        warns.append(f"{fix_patch - fix_diff}/{fix_patch} submitted patches are not diffs (model outcome)")
    if args.part1:
        fails += part1_check(args.part1)
    # format check on submitted episodes only; running out of steps is a model outcome
    if fix_sub >= MIN_FIX and fix_patch < MIN_PATCH * fix_sub:
        fails.append(f"only {fix_patch}/{fix_sub} submitted fix episodes carry a patch")
    if fix_done >= MIN_FIX and fix_sub < 0.5 * fix_done:
        warns.append(f"only {fix_sub}/{fix_done} finished fix episodes submitted (model outcome)")
    for w in warns:
        print(f"  warning: {w}")
    if fails:
        print("FAIL: " + "; ".join(fails))
        raise SystemExit(1)
    if waits:
        print("WAIT: " + "; ".join(waits))
        raise SystemExit(3)
    print("PASS")


if __name__ == "__main__":
    main()
