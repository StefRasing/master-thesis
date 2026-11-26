import collections
import datetime
import hashlib
import json
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parent
jobs = json.loads((root / 'submission.json').read_text())
summary = {'checked_at': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'jobs': jobs}
queue = subprocess.check_output(['squeue', '-u', 'smrasing', '-h', '-r', '-o', '%F|%T|%R'], universal_newlines=True)
summary['queue'] = dict(collections.Counter(queue.splitlines()))
ids = ','.join(value['job_id'] for value in jobs.values())
accounting = subprocess.check_output(['sacct', '-j', ids, '-X', '-nP', '--format=JobID,State,ExitCode'], universal_newlines=True)
summary['accounting'] = dict(collections.Counter('|'.join(line.split('|')[1:3]) for line in accounting.splitlines() if line.strip()))
summary['rankings'] = {}
for path in sorted((root / 'rankings').glob('*.json')):
    report = json.loads(path.read_text())
    assert report['settings']['zero_agreement_score'] == 100
    assert report['properties_enumerated'] == 10000
    summary['rankings'][path.name] = {'properties': len(report['ranking']), 'seconds': report['ranking_seconds'], 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()}
summary['results'] = {}
for domain in ('strings', 'bitvectors', 'arc'):
    for cap in (5, 10, 20, 40):
        directory = root / 'results' / domain / ('properties-' + str(cap) + '.runs') / 'results'
        files = list(directory.glob('*.json'))
        problems = set()
        for path in files:
            record = json.loads(path.read_text())
            result = record['result']
            for key in ('problem_name', 'solution', 'execution_time', 'programs_enumerated', 'properties_enumerated', 'fold', 'folds', 'train_test_split', 'test_examples', 'correct_test_examples', 'effective_configuration'):
                assert key in result, (path.name, key)
            ranking = root / 'rankings' / (domain + '_fold_' + str(record['identity']['fold']) + '.json')
            assert record['identity']['ranking_sha256'] == hashlib.sha256(ranking.read_bytes()).hexdigest()
            problems.add(result['problem_name'])
        summary['results'][domain + '-' + str(cap)] = {'records': len(files), 'problems': len(problems)}
errors = {}
for path in (root / 'logs').glob('*.err'):
    contents = path.read_text(errors='replace')
    if any(marker in contents for marker in ('ERROR:', 'Traceback', 'OUT_OF_MEMORY', 'oom_kill', 'TIME LIMIT', 'CANCELLED')):
        errors[path.name] = contents[-3000:]
summary['errors'] = errors
(root / 'initial-monitoring.json').write_text(json.dumps(summary, indent=2))
print(json.dumps({key: value for key, value in summary.items() if key != 'jobs'}, indent=2))
