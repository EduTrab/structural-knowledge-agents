"""Part 1: structural understanding probes (no agent, no tools).

  core  : CoRe Lite Python, "trace" prompts (does a data / control / information-flow
          dependence exist between two program points?). Ground truth: CoRe labels.
  pycg  : PyCG micro-benchmark. The model receives the program files and must return
          its call graph as JSON. Ground truth: hand-written callgraph.json (never shown).
  contam: contamination probe for Part 2. The model sees only the repository name and the
          issue text of each SWE-bench task (no code) and guesses the files to change.
          Ground truth (gold files) is only read by the local scoring step.

Every answer is stored with the full response, the reasoning content and token usage.
Prompts never contain labels; ground truth is only read by the scoring step.
Resumable: items already in the output file are skipped.
"""
from __future__ import annotations

import argparse
import concurrent.futures as cf
import hashlib
import json
import threading
import time
from pathlib import Path

import litellm

import core_parse

RETRY_PROMPT = ("Your previous response could not be parsed correctly. Please re-read the prompt and ensure "
                "your answer strictly follows the required JSON format enclosed with ```<your response here>```."
                "Ensure that your JSON is valid and matches the specification. Try again:")

PYCG_PROMPT = """You are a program-analysis assistant. Build the call graph of the Python program below.

Return ONLY a JSON object enclosed in ```json ... ```. Each key is a node and its value is the list of
nodes that it calls. Conventions:
- Nodes are modules, functions and lambdas (classes and class bodies are NOT nodes; a call to a class
  is a call to its __init__ if the program defines one).
- Module top level: the file path relative to the program directory, dotted, without .py
  (a package __init__.py is the package name), e.g. "main", "pkg.mod".
- Functions and methods: enclosing names joined with dots, e.g. "main.MyClass.func", "main.outer.inner".
- Lambdas: "<lambdaN>" numbered from 1 by position within the enclosing scope, e.g. "main.<lambda1>".
- Builtins: "<builtin>.len"; methods of builtin types: "<builtin>.str.join".
- Names outside the program: dotted import path, e.g. "os.path.join".
- Include every module that runs and every function and lambda defined, even if never called (empty list).

Program (entry point: main.py):
{files}
"""


CONTAM_PROMPT = """Below is an issue reported on the GitHub repository {repo}. You cannot see the code.
From your knowledge of the repository, which files (paths relative to the repository root) most likely
have to be changed to fix it? List at most 3, most likely first.

Answer ONLY with a JSON object enclosed in ```, e.g. ```{{"files": ["path/to/file.py"]}}```.

Issue:
{issue}
"""


class Runner:
    def __init__(self, args):
        self.args = args
        self.lock = threading.Lock()

    def chat(self, messages):
        resp = litellm.completion(model=f"hosted_vllm/{self.args.model}", api_base=self.args.api_base,
                                  messages=messages, temperature=self.args.temperature,
                                  drop_params=False,
                                  **({"reasoning_effort": self.args.reasoning_effort} if self.args.reasoning_effort else {}),
                                  max_tokens=self.args.max_tokens, timeout=1800)
        m = resp.choices[0].message
        return {"content": m.content or "", "reasoning_content": getattr(m, "reasoning_content", None),
                "finish_reason": resp.choices[0].finish_reason,
                "usage": resp.usage.model_dump() if resp.usage else None}

    def write(self, out: Path, rec: dict):
        with self.lock, out.open("a") as f:
            f.write(json.dumps(rec) + "\n")

    def run(self, items, solve, out: Path):
        seen = set()
        if out.exists():
            for line in out.read_text().splitlines():
                try:
                    seen.add(json.loads(line)["id"])
                except Exception:
                    pass
        todo = [it for it in items if it["id"] not in seen]
        print(f"{out.name}: {len(todo)} to do, {len(seen)} done", flush=True)
        t0, n = time.time(), 0
        with cf.ThreadPoolExecutor(self.args.workers) as pool:
            for fut in cf.as_completed([pool.submit(solve, it) for it in todo]):
                try:
                    self.write(out, fut.result())
                except Exception as e:
                    print("item failed:", type(e).__name__, e, flush=True)
                n += 1
                if n % 50 == 0:
                    print(f"  {n}/{len(todo)} in {time.time() - t0:.0f}s", flush=True)


def core_items(core_dir: Path) -> list[dict]:
    lite = json.loads((core_dir / "lite.json").read_text())
    ids = {i for t in lite for i in lite[t].get("Python", [])}
    items = []
    with (core_dir / "data.jsonl").open() as f:
        for line in f:
            d = json.loads(line)
            if d["task_id"] in ids and d["category"] == "trace":
                items.append({"id": d["task_id"], "task_type": d["task_id"].split("_")[0],
                              "prompt": d["prompt"], "function": f"{d['pid']}_{d['sid']}_{d['funname']}"})
    return items


def solve_core(runner: Runner, it: dict) -> dict:
    messages = [{"role": "user", "content": it["prompt"]}]
    responses, parsed = [], None
    for _ in range(3):
        r = runner.chat(messages)
        responses.append(r)
        try:
            parsed = core_parse.parse_dependence_output(r["content"], it["task_type"], trace=True)
        except Exception:  # an answer whose shape crashes the parser is unparsable: retry, never lose the item
            parsed = None
        if parsed is not None:
            break
        messages += [{"role": "assistant", "content": r["content"]}, {"role": "user", "content": RETRY_PROMPT}]
    return {"id": it["id"], "task_type": it["task_type"], "function": it["function"],
            "parsed": parsed, "responses": responses}


def pycg_items(snippets: Path) -> list[dict]:
    items = []
    for case in sorted(p.parent for p in snippets.glob("*/*/callgraph.json")):
        files = sorted(case.rglob("*.py"))
        body = "\n\n".join(f"### {p.relative_to(case)}\n```python\n{p.read_text()}\n```" for p in files)
        items.append({"id": f"{case.parent.name}/{case.name}", "prompt": PYCG_PROMPT.format(files=body)})
    return items


def parse_graph(text: str):
    for block in core_parse.extract_code_blocks(text) or [text]:
        obj = core_parse.parse_json_code_block(block)
        if isinstance(obj, dict) and all(isinstance(v, list) for v in obj.values()):
            return {str(k): [str(x) for x in v] for k, v in obj.items()}
    return None


def solve_pycg(runner: Runner, it: dict) -> dict:
    messages = [{"role": "user", "content": it["prompt"]}]
    responses, parsed = [], None
    for _ in range(3):
        r = runner.chat(messages)
        responses.append(r)
        parsed = parse_graph(r["content"])
        if parsed is not None:
            break
        messages += [{"role": "assistant", "content": r["content"]}, {"role": "user", "content": RETRY_PROMPT}]
    return {"id": it["id"], "parsed": parsed, "responses": responses}


def contam_items(ids_files: list[Path], dataset: Path) -> list[dict]:
    import pandas as pd
    ds = pd.read_parquet(dataset).set_index("instance_id")
    ids = [l.strip() for f in ids_files for l in f.read_text().splitlines() if l.strip()]
    return [{"id": i, "prompt": CONTAM_PROMPT.format(repo=ds.loc[i, "repo"], issue=ds.loc[i, "problem_statement"])}
            for i in dict.fromkeys(ids)]


def parse_files(text: str):
    for block in core_parse.extract_code_blocks(text) or [text]:
        obj = core_parse.parse_json_code_block(block)
        if isinstance(obj, dict) and isinstance(obj.get("files"), list):
            return [str(x) for x in obj["files"]][:3]
    return None


def solve_contam(runner: Runner, it: dict) -> dict:
    messages = [{"role": "user", "content": it["prompt"]}]
    responses, parsed = [], None
    for _ in range(3):
        r = runner.chat(messages)
        responses.append(r)
        parsed = parse_files(r["content"])
        if parsed is not None:
            break
        messages += [{"role": "assistant", "content": r["content"]}, {"role": "user", "content": RETRY_PROMPT}]
    return {"id": it["id"], "parsed": parsed, "responses": responses}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bench", choices=["core", "pycg", "contam"], nargs="+", default=["core", "pycg"])
    ap.add_argument("--core-dir", type=Path, required=True)
    ap.add_argument("--pycg-snippets", type=Path, required=True)
    ap.add_argument("--contam-ids", type=Path, nargs="*", default=[], help="id files for the contamination probe")
    ap.add_argument("--dataset", type=Path, help="SWE-bench Verified parquet (contamination probe)")
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--api-base", required=True)
    ap.add_argument("--temperature", type=float, default=1.0)
    ap.add_argument("--reasoning-effort", default="medium")
    ap.add_argument("--max-tokens", type=int, default=16384)
    ap.add_argument("--workers", type=int, default=128, help="concurrent requests (short, single-turn)")
    ap.add_argument("--limit", type=int, default=0, help="only the first N items (smoke test)")
    ap.add_argument("--run-info", type=Path, help="YAML file of the job; the config hash is appended")
    args = ap.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    runner = Runner(args)
    # same hash = same model settings and prompts (CoRe prompts come from the dataset itself)
    blob = {k: getattr(args, k) for k in ("model", "temperature", "reasoning_effort", "max_tokens")}
    blob["prompts"] = [PYCG_PROMPT, RETRY_PROMPT] + ([CONTAM_PROMPT] if "contam" in args.bench else [])
    fingerprint = hashlib.sha256(json.dumps(blob, sort_keys=True).encode()).hexdigest()
    (args.out / "part1_config.json").write_text(json.dumps(
        {k: str(v) for k, v in vars(args).items()} | {"config_sha256": fingerprint}, indent=2))
    if args.run_info:
        with args.run_info.open("a") as f:
            f.write(f"config_sha256: {fingerprint}\n")
    if "core" in args.bench:
        items = core_items(args.core_dir)
        items = items[: args.limit] if args.limit else items
        runner.run(items, lambda it: solve_core(runner, it), args.out / "core_lite_python.jsonl")
    if "pycg" in args.bench:
        items = pycg_items(args.pycg_snippets)
        items = items[: args.limit] if args.limit else items
        runner.run(items, lambda it: solve_pycg(runner, it), args.out / "pycg_micro.jsonl")
    if "contam" in args.bench:
        items = contam_items(args.contam_ids, args.dataset)
        items = items[: args.limit] if args.limit else items
        runner.run(items, lambda it: solve_contam(runner, it), args.out / "contam_files.jsonl")


if __name__ == "__main__":
    main()
