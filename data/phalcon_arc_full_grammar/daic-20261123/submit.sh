#!/usr/bin/env bash
set -euo pipefail
root=/home/nfs/smrasing/phalcon-arc-full-grammar-20261123
mkdir -p "$root"
if ! test -f "$root/master-thesis/experiments/src/arc_full_grammar_ablation.jl"; then
    tar -xzf /home/nfs/smrasing/arc-full-grammar-20261123.tar.gz -C "$root"
fi
mkdir -p "$root/logs"
python3 - "$root" <<'VERIFY'
import hashlib,json,pathlib,sys
root=pathlib.Path(sys.argv[1])
manifest=json.loads((root/'transfer-manifest.json').read_text())
for path,digest in manifest.items():
    assert hashlib.sha256((root/path).read_bytes()).hexdigest()==digest,path
print('Verified',len(manifest),'source files',flush=True)
VERIFY
# Record each accepted array immediately so an interrupted submit can be resumed.
for population in 10 25 50 100 250 500; do
    receipt="$root/job-pop-$population.txt"
    if test -s "$receipt"; then cat "$receipt"; continue; fi
    job=$(sbatch --parsable --job-name="arc-full-p$population" \
        --account=ewi-st-algor --partition=general --qos=short \
        --nodes=1 --ntasks=1 --cpus-per-task=1 --mem=64G --time=03:50:00 \
        --array=1-80 --chdir="$root" \
        --output="$root/logs/pop-$population-%A_%a.out" \
        --error="$root/logs/pop-$population-%A_%a.err" \
        "$root/worker.sh" "$root" "$population")
    printf '%s\n' "$job" > "$receipt"
    echo "SUBMITTED population=$population job=$job"
done
python3 - "$root" <<'RECORD'
import json,pathlib,sys
root=pathlib.Path(sys.argv[1])
populations=[10,25,50,100,250,500]
record=dict(remote_root=str(root),ssh_target='smrasing@login.daic.tudelft.nl',
    jobs={str(p):(root/('job-pop-%s.txt'%p)).read_text().strip() for p in populations},
    benchmark='ARC_AGI1 training',problem_count=400,populations=populations,run='1',seed=1,
    repetitions=1,trials=2400,batch_size=5,array_tasks_per_population=80,
    timeout_seconds=1800,max_number_of_properties=9223372036854775807,
    max_property_evaluations=10000,property_grammar='full grammar_hodel plus standard _arg_out conversion',
    rule_cost='r -> r isa Expr (program and property enumeration)',
    account='ewi-st-algor',partition='general',qos='short',cpus_per_task=1,
    memory='64G',walltime='03:50:00',result_root='results/arc',local_trial_skipped=True)
(root/'submission.json').write_text(json.dumps(record,indent=2))
print(json.dumps(record,indent=2))
RECORD
