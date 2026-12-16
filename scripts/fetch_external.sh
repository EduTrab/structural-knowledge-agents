#!/usr/bin/env bash
# Download the external datasets and tools into data/ext/, pinned to the revisions used in the study.
# Not needed to rebuild the report's numbers (everything the analysis reads is committed);
# needed to re-run Part 1, the structure-tool benchmarks or the SWE-ABS preparation.
# Requires: git, curl, uv. About 400 MB. Run from the repository root:  bash scripts/fetch_external.sh
set -euo pipefail
cd "$(dirname "$0")/.."
EXT=data/ext
mkdir -p "$EXT"

hf_file() {  # hf_file <dataset> <revision> <path in repo> <local file>
  mkdir -p "$(dirname "$4")"
  [ -s "$4" ] || curl -fsSL --retry 3 -o "$4" "https://huggingface.co/datasets/$1/resolve/$2/$3"
}

echo "== CoRe (Part 1: dependence questions; Apache-2.0)"
hf_file lt-asset/CoRe 6d2437ba789c6534ac1aac1233a87f8d9f056d37 data.jsonl "$EXT/core/data.jsonl"
[ -s "$EXT/core/lite.json" ] || curl -fsSL --retry 3 -o "$EXT/core/lite.json" \
  https://raw.githubusercontent.com/CoReBench/CoRe/e9f37587b5f97997f504c2986d49e4d888a60dfe/lite.json

echo "== PyCG (Part 1 call graphs, tool C; Apache-2.0)"
if [ ! -d "$EXT/pycg/.git" ]; then git clone -q https://github.com/vitsalis/PyCG "$EXT/pycg"; fi
git -C "$EXT/pycg" checkout -q 5a735f77fa34e12ea578fb1682561213b251e503

echo "== Structure-tool environment (PyCG 2.0.0 + Jedi 0.20.1, Python 3.14)"
if [ ! -x "$EXT/tools_env/.venv/bin/pycg" ]; then
  uv venv -q --python 3.14 "$EXT/tools_env/.venv"
  uv pip install -q --python "$EXT/tools_env/.venv/bin/python" -e "$EXT/pycg" jedi==0.20.1
fi

echo "== SWE-bench Verified with SWE-ABS tests (second outcome; Apache-2.0)"
hf_file OpenAgentLab/SWE-Bench_Verified_ABS 79fc07a8f4ce5e3720e069948073f5f910b7577b \
  data/test-00000-of-00001.parquet "$EXT/swe_abs/test-00000-of-00001.parquet"

echo "== Checksums"
python3 - <<'EOF'
import hashlib, sys
expected = {
    "data/ext/core/data.jsonl": "c1a80e918a354d91",
    "data/ext/core/lite.json": "f7709274b711cee1",
    "data/ext/swe_abs/test-00000-of-00001.parquet": "12df02a43cb624a8",
}
bad = 0
for path, prefix in expected.items():
    h = hashlib.sha256(open(path, "rb").read()).hexdigest()
    ok = h.startswith(prefix)
    bad += not ok
    print(("OK      " if ok else "MISMATCH"), path)
sys.exit(bad)
EOF
echo "Done. data/ext/ is ready."
