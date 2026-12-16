#!/bin/bash
#SBATCH --job-name=nca-setup
#SBATCH --account=nca-course
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=4
#SBATCH --time=00:45:00
#SBATCH --output=logs/setup-%j.out

set -euo pipefail
source ./common.sh
mkdir -p "$BASE" "$KEEP"
setup_job  # installer temporary files go to the job directory, removed at exit
cd "$BASE"

if [ ! -d mini-swe-agent ]; then
    git clone https://github.com/SWE-agent/mini-swe-agent.git
fi
git -C mini-swe-agent fetch --quiet origin
git -C mini-swe-agent checkout --quiet "$MSWEA_COMMIT"

if [ ! -d .venv ]; then
    uv venv --python 3.12 .venv
fi
source .venv/bin/activate
uv pip install -e ./mini-swe-agent
uv pip install "vllm==$VLLM_VERSION"

python -c "import minisweagent, vllm; print('mini-swe-agent', minisweagent.__version__, '| vllm', vllm.__version__)"
git -C mini-swe-agent log -1 --format='mini-swe-agent commit %H'
du -sh .venv "$UV_CACHE_DIR"
