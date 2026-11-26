import json
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent
receipt = root / 'submission.json'
jobs = json.loads(receipt.read_text()) if receipt.exists() else {}
(root / 'logs').mkdir(exist_ok=True)

def submit(key, mode, domain, array, memory, walltime, qos, dependency=None):
    if key in jobs:
        print('Existing', key, jobs[key]['job_id'], flush=True)
        return jobs[key]['job_id']
    command = ['sbatch', '--parsable', '--account=ewi-st-algor', '--partition=general',
               '--qos=' + qos, '--nodes=1', '--ntasks=1', '--cpus-per-task=1',
               '--mem=' + memory, '--time=' + walltime, '--array=' + array,
               '--job-name=domain100-' + key, '--chdir=' + str(root),
               '--output=' + str(root / 'logs/%A_%a.out'),
               '--error=' + str(root / 'logs/%A_%a.err')]
    if dependency:
        command += ['--dependency=afterok:' + dependency]
    command += [str(root / 'worker.sh'), str(root), mode, domain]
    job_id = subprocess.check_output(command, universal_newlines=True).strip().split(';')[0]
    jobs[key] = {'job_id': job_id, 'command': command, 'dependency': dependency}
    temporary = receipt.with_suffix('.tmp')
    temporary.write_text(json.dumps(jobs, indent=2))
    temporary.replace(receipt)
    print('Submitted', key, job_id, flush=True)
    return job_id

for domain, count in [('strings', 67), ('bitvectors', 151), ('arc', 400)]:
    arc = domain == 'arc'
    rank = submit(domain + '-rank', 'rank', domain, '1' if arc else '1-5',
                  '128G' if arc else '16G', '06:00:00' if arc else '01:00:00',
                  'medium' if arc else 'short')
    if arc:
        submit(domain + '-search', 'search', domain, '1-200%8',
               '64G', '06:00:00', 'medium', rank)
    else:
        submit(domain + '-search', 'search', domain, '1-' + str(count * 4) + '%16',
               '16G', '04:00:00', 'short', rank)
