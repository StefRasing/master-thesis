import json
from collections import Counter
from pathlib import Path
import subprocess

root = Path('/home/nfs/smrasing/phalcon-arc-acceptance-rep1-20261120')
jobs = ','.join((root / ('threshold-%s.job' % t)).read_text().strip()
                for t in (5, 10, 25, 50, 99, 100))
queue = subprocess.check_output(['squeue', '-h', '-j', jobs, '-o', '%F %T %R']).decode()
print('QUEUE', dict(Counter(queue.splitlines())))
counts = {}
problems = set()
for threshold in (5, 10, 25, 50, 99, 100):
    directory = root / 'results' / 'arc' / ('threshold-%s.runs' % threshold)
    files = list((directory / 'results').glob('*.json'))
    counts[threshold] = len(files)
    for path in files:
        row = json.loads(path.read_text())
        identity, result = row['identity'], row['result']
        configuration = identity['configuration']
        assert configuration['benchmark'] == 'arc'
        assert configuration['run'] == '1' and configuration['repetitions'] == 1
        assert result['folds'] == result['fold'] == identity['repetition'] == 1
        assert result['effective_configuration']['iterator']['population_size'] == 100
        options = result['effective_configuration']['phalcon']
        assert options['agreement_threshold'] == threshold
        assert options['max_property_evaluations'] == 10000
        assert options['max_number_of_properties'] == 9223372036854775807
        assert options['timeout'] == configuration['timeout'] == 1800
        for field in ('solution', 'programs_enumerated', 'properties_enumerated',
                      'execution_time', 'train_test_split', 'test_examples',
                      'correct_test_examples', 'program_synthesis_durations',
                      'property_invention_durations'):
            assert field in result, (path, field)
        provenance = json.loads((directory / 'provenance' / (row['provenance_sha256'] + '.json')).read_text())
        assert provenance['code']['revision'] == '86ab9b7d098862dff1e1c52e96e7110be37bf522'
        assert provenance['environment']['interpreter']['revision']
        problems.add(identity['problem'])
print('VERIFIED_RESULTS', counts, 'distinct_problems', len(problems))
errors = []
for path in (root / 'logs').glob('*.err'):
    content = path.read_text(errors='replace')
    if 'ERROR:' in content or 'Out Of Memory' in content or 'oom_kill' in content or 'Traceback' in content:
        errors.append((path.name, content[-2000:]))
print('ERRORS', errors[:6])
outfiles = list((root / 'logs').glob('*.out'))
print('WORKER_LOGS', len(outfiles))
for path in outfiles[:2]:
    print(path.name, path.read_text(errors='replace')[-1200:])
