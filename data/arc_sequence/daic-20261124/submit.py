import json, subprocess
from pathlib import Path
root=Path(__file__).resolve().parent
receipt=root/'submission.json'
jobs=json.loads(receipt.read_text()) if receipt.exists() else {}
def submit(key,mode,setting,dependencies=(),ranking=False):
    if key in jobs:
        print('Existing',key,jobs[key]['job_id'],flush=True)
        return jobs[key]['job_id']
    cmd=['sbatch','--parsable','--account=ewi-st-algor','--partition=general',
         '--qos='+('medium' if ranking else 'short'),'--nodes=1','--ntasks=1',
         '--cpus-per-task=1','--mem='+('128G' if ranking else '64G'),
         '--time='+('06:00:00' if ranking else '04:00:00'),
         '--job-name=arc-'+key,'--chdir='+str(root),
         '--output='+str(root/'logs/%A_%a.out'),'--error='+str(root/'logs/%A_%a.err')]
    if not ranking: cmd+=['--array=1-67%8']
    if dependencies: cmd+=['--dependency=afterok:'+':'.join(dependencies)]
    cmd += [str(root/'worker.sh'),str(root),mode,str(setting)]
    job=subprocess.check_output(cmd,universal_newlines=True).strip().split(';')[0]
    jobs[key]={'job_id':job,'mode':mode,'setting':setting,'dependencies':list(dependencies),'command':cmd}
    temp=receipt.with_suffix('.tmp')
    temp.write_text(json.dumps(jobs,indent=2))
    temp.replace(receipt)
    print('Submitted',key,job,flush=True)
    return job
acceptance=[submit('at-'+str(t),'acceptance',t) for t in (5,10,25,50,99)]
batch=[submit('batch-'+str(n),'batch',n,acceptance) for n in (5,10,20,40)]
rank=submit('domain-rank','rank',0,batch,ranking=True)
for n in (5,10,20,40): submit('domain-'+str(n),'domain',n,[rank])
