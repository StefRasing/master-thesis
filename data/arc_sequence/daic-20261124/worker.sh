#!/usr/bin/env bash
set -euo pipefail
root=${1:?}
mode=${2:?}
setting=${3:?}
export JULIA_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 OMP_NUM_THREADS=1
export JULIA_PKG_PRECOMPILE_AUTO=0 JULIA_NUM_PRECOMPILE_TASKS=1
depot=$(mktemp -d "/dev/shm/arc-sequence-${SLURM_JOB_ID:?}.XXXXXX")
trap 'rm -rf -- "$depot"' EXIT
export JULIA_DEPOT_PATH="$depot:$HOME/.julia:"
mkdir -p "$depot/tmp"
export TMPDIR="$depot/tmp"
echo "START node=$(hostname) mode=$mode setting=$setting array=${SLURM_ARRAY_TASK_ID:-none}"
srun "$HOME/phalcon-ablation-uncapped-20261112/bin/julia" \
    --project="$root/master-thesis" --threads=1 --startup-file=no \
    "$root/run.jl" "$root" "$mode" "$setting"
