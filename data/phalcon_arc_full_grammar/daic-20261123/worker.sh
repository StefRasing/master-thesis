#!/usr/bin/env bash
set -euo pipefail
root=${1:?experiment root required}
population=${2:?population required}
export JULIA_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
export JULIA_PKG_PRECOMPILE_AUTO=0 JULIA_NUM_PRECOMPILE_TASKS=1
depot=$(mktemp -d "/dev/shm/arc-full-grammar-${SLURM_JOB_ID:?}.XXXXXX")
trap 'rm -rf -- "$depot"' EXIT
export JULIA_DEPOT_PATH="$depot:$HOME/.julia:"
mkdir -p "$depot/tmp"
export TMPDIR="$depot/tmp"
echo "ARC full grammar population=$population batch=${SLURM_ARRAY_TASK_ID:?} node=$(hostname)"
srun "$HOME/phalcon-ablation-uncapped-20261112/bin/julia" \
    --project="$root/master-thesis" --threads=1 --startup-file=no \
    "$root/master-thesis/experiments/src/arc_full_grammar_ablation.jl" \
    "$root" "$population" "$SLURM_ARRAY_TASK_ID"
