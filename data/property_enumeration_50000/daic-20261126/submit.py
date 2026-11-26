import json
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent
receipt = root / 'submission.json'
jobs = json.loads(receipt.read_text()) if receipt.exists() else {}
(root / 'logs').mkdir(exist_ok=True)
for domain in ('strings', 'bitvectors', 'arc'):
    if domain in jobs:
        print('Existing', domain, jobs[domain]['job_id'], flush=True)
        continue
    command = ['sbatch', '--parsable', '--account=ewi-st-algor', '--partition=general',
               '--qos=' + ('short' if domain == 'arc' else 'medium'),
               '--nodes=1', '--ntasks=1', '--cpus-per-task=1',
               '--mem=' + ('64G' if domain == 'arc' else '16G'),
               '--time=' + ('02:00:00' if domain == 'arc' else '09:00:00'),
               '--array=1-18%8', '--job-name=property-cap-' + domain,
               '--chdir=' + str(root),
               '--output=' + str(root / 'logs/%A_%a.out'),
               '--error=' + str(root / 'logs/%A_%a.err'),
               str(root / 'worker.sh'), str(root), domain]
    job_id = subprocess.check_output(command, universal_newlines=True).strip().split(';')[0]
    jobs[domain] = {'job_id': job_id, 'command': command, 'expected_records':
                    234 if domain == 'strings' else 270 if domain == 'bitvectors' else 54}
    temporary = receipt.with_suffix('.tmp')
    temporary.write_text(json.dumps(jobs, indent=2))
    temporary.replace(receipt)
    print('Submitted', domain, job_id, flush=True)
