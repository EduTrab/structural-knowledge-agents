#!/bin/bash
# Submit experiments E1-E3 (one GPU each, run concurrently). Run from the jobs directory on the cluster.
set -e
sub() { echo "$1: $(NAME=$1 NGPUS=1 WORKERS=$2 ENV_MODE=$3 SPEC="$4" MAX_NUM_SEQS=64 WINDOW=2100 REPEATS=2 \
        sbatch --parsable --gres=gpu:1 --cpus-per-task=16 perf.slurm)"; }
sub e1_sandbox_w12 12 sandbox ""
sub e1_overlay_w12 12 overlay ""
sub e2_overlay_w24 24 overlay ""
sub e2_overlay_w32 32 overlay ""
sub e2_overlay_w48 48 overlay ""
sub e3_mtp2_w32    32 overlay '{"method":"mtp","num_speculative_tokens":2}'
sub e3_ngram3_w32  32 overlay '{"method":"ngram","num_speculative_tokens":3,"prompt_lookup_max":4,"prompt_lookup_min":2}'
