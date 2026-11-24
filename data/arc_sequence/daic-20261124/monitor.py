from pathlib import Path
from collections import Counter
import json,subprocess,time
root=Path(__file__).resolve().parent
jobs=json.loads((root/'submission.json').read_text())
ids=','.join(x['job_id'] for x in jobs.values())
queue=subprocess.check_output(['squeue','-h','-j',ids,'-o','%j|%T|%R'],universal_newlines=True)
print('QUEUE',dict(Counter('|'.join(line.split('|')[:2]) for line in queue.splitlines())))
logs=list((root/'logs').glob('*.out'))
verified=sum('GRAMMAR VERIFIED' in p.read_text(errors='replace') for p in logs)
print('Grammar-verified workers',verified)
errors=[]
for p in (root/'logs').glob('*.err'):
    lines=[line for line in p.read_text(errors='replace').splitlines() if 'setlocale' not in line and 'soft scope is ambiguous' not in line and '@ ~/phalcon-arc-sequence-20261124/run.jl:33' not in line]
    if lines: errors.append((p.name,'\n'.join(lines[-8:])))
print('ERRORS',errors[:5])
counts={}
examples=[]
for mode in ('acceptance','batch','domain'):
    for directory in sorted((root/'results'/mode).glob('*.runs')):
        records=list((directory/'results').glob('*.json'))
        counts[mode+'/'+directory.name]=len(records)
        for p in records:
            record=json.loads(p.read_text())
            result=record['result']
            required=('problem_name','solution','execution_time','programs_enumerated','properties_enumerated','fold','folds','train_test_split','test_examples','correct_test_examples','effective_configuration')
            assert all(k in result for k in required),str(p)
            provenance=directory/'provenance'/(record['provenance_sha256']+'.json')
            assert provenance.is_file()
            prov=json.loads(provenance.read_text())
            assert prov['code']['revision'] and prov['environment']['interpreter']['revision']
            assert 'experiments/src/arc_property_grammar.jl' not in prov['code']['source_files_sha256']
            examples.append({'mode':mode,'setting':directory.name,'problem':result['problem_name'],'seconds':result['execution_time'],'test':result['solved_test_examples']})
print('RESULTS',counts)
print('VERIFIED EXAMPLES',examples[:10])
report={'checked_at_unix':time.time(),'queue':queue,'grammar_verified_workers':verified,'errors':errors,'counts':counts,'verified_examples':examples}
(root/'initial-monitoring.json').write_text(json.dumps(report,indent=2))
