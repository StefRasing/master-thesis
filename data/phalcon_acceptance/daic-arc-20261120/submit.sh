#!/usr/bin/env bash
set -euo pipefail
root=/home/nfs/smrasing/phalcon-arc-acceptance-rep1-20261120
cd "$root"
for threshold in 5 10 25 50 99 100; do
    receipt="$root/threshold-$threshold.job"
    if [[ -s "$receipt" ]]; then
        echo "Existing threshold=$threshold job=$(cat "$receipt")"
        continue
    fi
    job=$(sbatch --parsable --account=ewi-st-algor --partition=general --qos=short \
        --job-name="arc-at-$threshold-rep1" --nodes=1 --ntasks=3 --cpus-per-task=1 \
        --mem=96G --time=04:00:00 --array=1-32%4 \
        --chdir="$root" --output="$root/logs/%A_%a.out" --error="$root/logs/%A_%a.err" \
        "$root/worker.sh" "$root" "$threshold")
    printf '%s\n' "$job" > "$receipt"
    echo "Submitted threshold=$threshold job=$job"
done
