from pathlib import Path
from collections import Counter
import json
import subprocess
import time

root = Path(__file__).resolve().parent
jobs = json.loads((root / 'submission.json').read_text())
ids = ','.join(job['job_id'] for job in jobs.values())
queue = subprocess.check_output(['squeue', '-h', '-r', '-j', ids, '-o', '%A_%a|%j|%T|%R'], universal_newlines=True)
accounting = subprocess.check_output(['sacct', '-n', '-P', '-X', '-j', ids,
    '--format=JobID,State,ExitCode,Elapsed,MaxRSS'], universal_newlines=True)
counts = {}
examples = []
searches = {}
seeds = {}
for domain in ('strings', 'bitvectors', 'arc'):
    for population in (10, 25, 50, 100, 250, 500):
        directory = root / 'results' / ('pop-' + str(population)) / (domain + '.runs')
        paths = list((directory / 'results').glob('*.json'))
        key = domain + '/pop-' + str(population)
        counts[key] = len(paths)
        found = 0
        total_searches = 0
        unique = set()
        for path in paths:
            record = json.loads(path.read_text())
            identity = record['identity']
            result = record['result']
            trial = (identity['problem'], identity['fold'], identity['repetition'])
            assert trial not in unique, 'Duplicate trial ' + str(path)
            unique.add(trial)
            seed_key = (domain,) + trial
            if seed_key in seeds:
                assert seeds[seed_key] == identity['seed'], 'Unpaired seeds'
            seeds[seed_key] = identity['seed']
            required = ('problem_name', 'solution', 'execution_time', 'programs_enumerated',
                        'properties_enumerated', 'heuristic', 'fold', 'folds', 'train_test_split',
                        'test_examples', 'correct_test_examples', 'effective_configuration')
            assert all(field in result for field in required), str(path)
            effective = result['effective_configuration']
            assert effective['iterator']['population_size'] == population
            assert effective['phalcon']['max_property_evaluations'] == 50000
            assert effective['phalcon']['agreement_threshold'] == 1
            assert effective['phalcon']['max_number_of_properties'] == 20
            assert effective['timeout'] == 1800
            provenance = directory / 'provenance' / (record['provenance_sha256'] + '.json')
            prov = json.loads(provenance.read_text())
            assert prov['code']['revision']
            assert prov['environment']['interpreter']['revision']
            assert prov['environment']['threads'] == 1
            total_searches += len(result['heuristic'])
            for prop in result['heuristic']:
                if prop == 'failed':
                    continue
                assert 1 <= prop[2] <= 50000
                found += prop[1] == 1
            examples.append({'domain': domain, 'population': population,
                'problem': result['problem_name'], 'fold': result['fold'],
                'repetition': identity['repetition'], 'seconds': result['execution_time'],
                'property_searches': len(result['heuristic'])})
        searches[key] = {'searches': total_searches, 'agreement_1': found}
errors = []
for path in (root / 'logs').glob('*.err'):
    lines = [line for line in path.read_text(errors='replace').splitlines()
             if 'setlocale' not in line]
    if lines:
        errors.append({'log': path.name, 'tail': lines[-12:]})
report = {'checked_at_unix': time.time(), 'counts': counts, 'searches': searches,
          'queue': queue, 'accounting': accounting, 'errors': errors,
          'verified_examples': examples}
(root / 'initial-monitoring.json').write_text(json.dumps(report, indent=2))
print('QUEUE', dict(Counter(line.split('|')[2] for line in queue.splitlines())))
print('RECORDS', sum(counts.values()), '/558', counts)
print('PROBLEMS', dict(Counter(example['domain'] + '/' + example['problem'] for example in examples)))
print('PROPERTY SEARCHES', sum(x['searches'] for x in searches.values()))
print('ERRORS', errors[:3])
print('ACCOUNTING', dict(Counter(line.split('|')[1] for line in accounting.splitlines() if '|' in line)))
