import collections,json,pathlib,subprocess
root=pathlib.Path('/home/nfs/smrasing/phalcon-arc-full-grammar-20261123')
submission=json.loads((root/'submission.json').read_text())
retries=[]
for population,job in submission['jobs'].items():
    receipt=root/('retry-pop-'+population+'.json')
    if receipt.exists():
        retries.append(json.loads(receipt.read_text()))
        continue
    rows=subprocess.check_output(['sacct','-X','-j',job,'-nP','--format=JobID,State,ExitCode'],universal_newlines=True).splitlines()
    failed=[]
    for row in rows:
        identifier,state,code=row.split('|')[:3]
        if state.startswith('FAILED'):
            index=int(identifier.split('_')[1])
            error=(root/'logs'/('pop-%s-%s_%s.err'%(population,job,index))).read_text()
            assert "mktemp: failed to create directory" in error and "No space left on device" in error,(identifier,error[-1500:])
            failed.append(index)
    if not failed: continue
    array=','.join(map(str,sorted(failed)))
    command=['sbatch','--parsable','--job-name=arc-full-retry-p'+population,
        '--account=ewi-st-algor','--partition=general','--qos=short','--nodes=1','--ntasks=1',
        '--cpus-per-task=1','--mem=64G','--time=03:50:00','--array='+array,
        '--chdir='+str(root),'--output='+str(root/'logs'/('retry-pop-'+population+'-%A_%a.out')),
        '--error='+str(root/'logs'/('retry-pop-'+population+'-%A_%a.err')),
        str(root/'worker.sh'),str(root),population]
    retry_job=subprocess.check_output(command,universal_newlines=True).strip()
    entry=dict(population=int(population),original_job=job,job=retry_job,batches=sorted(failed),reason='node /tmp full before Julia startup; use private /dev/shm depot and TMPDIR')
    receipt.write_text(json.dumps(entry,indent=2))
    retries.append(entry)
    print('RETRIED population='+population+' job='+retry_job+' batches='+str(len(failed)),flush=True)
submission['retries']=retries
(root/'submission.json').write_text(json.dumps(submission,indent=2))
print('Total retried batches',sum(len(r['batches']) for r in retries),flush=True)
