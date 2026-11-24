#!/usr/bin/env bash
set -euo pipefail
root=/home/nfs/smrasing/heuristic-arc-pop100-20261120
cd "$root"
for name in master-thesis HerbBenchmarks.jl HerbInterpret.jl; do
    git clone --no-checkout "$name.bundle" "$name"
    (cd "$name" && git read-tree HEAD)
done
tar -xzf sources.tar.gz
python3 - <<'PY'
import json, hashlib, pathlib
root = pathlib.Path.cwd()
manifest = json.loads((root/'transfer-manifest.json').read_text())
for name, repo in manifest.items():
    for path, digest in repo['files'].items():
        assert hashlib.sha256((root/name/path).read_bytes()).hexdigest() == digest, (name,path)
print('Verified all uploaded source hashes')
PY
mkdir -p logs results
test -x "$HOME/phalcon-ablation-uncapped-20261112/bin/julia"
"$HOME/phalcon-ablation-uncapped-20261112/bin/julia" --version
for algorithm in heuristic heuristic_naive; do
    job=$(sbatch --parsable --account=ewi-st-algor --partition=general --qos=short \
        --nodes=1 --ntasks=1 --cpus-per-task=1 --mem=16G --time=02:00:00 \
        --array=1-400%64 --job-name="arc-$algorithm-p100" --chdir="$root" \
        --output="$root/logs/$algorithm-%A_%a.out" \
        --error="$root/logs/$algorithm-%A_%a.err" \
        "$root/worker.sh" "$root" "$algorithm")
    printf '%s\t%s\n' "$algorithm" "$job" | tee -a submitted-jobs.tsv
done
