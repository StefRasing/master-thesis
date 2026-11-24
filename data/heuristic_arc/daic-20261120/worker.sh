#!/usr/bin/env bash
set -euo pipefail
root=${1:?}
algorithm=${2:?}
export JULIA_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
export JULIA_PKG_PRECOMPILE_AUTO=0 JULIA_NUM_PRECOMPILE_TASKS=1
depot=$(mktemp -d "${SLURM_TMPDIR:-/tmp}/arc-heuristics.XXXXXX")
trap 'rm -rf -- "$depot"' EXIT
export JULIA_DEPOT_PATH="$depot:$HOME/.julia:"
echo "Node $(hostname) algorithm=$algorithm task=$SLURM_ARRAY_TASK_ID"
srun "$HOME/phalcon-ablation-uncapped-20261112/bin/julia" \
    --project="$root/master-thesis" --threads=1 --startup-file=no \
    "$root/run.jl" "$root" "$algorithm"
