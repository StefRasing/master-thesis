import collections,json,pathlib,sys
root=pathlib.Path(sys.argv[1])
counts=collections.Counter()
records=[]
for path in sorted((root/'results/arc').glob('pop-*.runs/results/*.json')):
    record=json.loads(path.read_text())
    result=record['result']
    required=['problem_name','solution','execution_time','programs_enumerated','properties_enumerated','fold','folds','train_test_split','test_examples','correct_test_examples','effective_configuration']
    assert all(k in result for k in required),str(path)
    assert result['folds']==1,str(path)
    population=path.parents[1].name
    counts[population]+=1
    records.append(dict(population=population,problem=result['problem_name'],seconds=result['execution_time'],train_solved=result['solved_train_examples'],test_solved=result['solved_test_examples'],properties_enumerated=result['properties_enumerated']))
summary=dict(validated_records=len(records),counts=dict(counts),records=records[:12])
(root/'initial-monitoring.json').write_text(json.dumps(summary,indent=2))
print(json.dumps(summary,indent=2))
