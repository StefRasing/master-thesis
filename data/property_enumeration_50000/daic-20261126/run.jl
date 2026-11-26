root, domain_arg = ARGS
include(joinpath(root, "master-thesis/experiments/src/Experiments.jl"))
using .Experiments
using JSON3
populations = (10, 25, 50, 100, 250, 500)
task_names = Dict(
    :strings => ["11440431", "11604909", "12948338"],
    :bitvectors => ["PRE_100_10", "PRE_101_10", "PRE_102_10"],
    :arc => ["007bbfb7", "00d62c1b", "017c7c7b"])
domain = Symbol(domain_arg)
index = parse(Int, ENV["SLURM_ARRAY_TASK_ID"])
@assert index in 1:18
population = populations[div(index - 1, 3) + 1]
name = task_names[domain][mod(index - 1, 3) + 1]
adapter = benchmark_adapter(domain)
indices = domain == :arc ? findall(t -> t.problem.name == "problem_" * name,
    Experiments.benchmark_tasks(ExperimentConfig(; benchmark=domain), adapter)) : Colon()
@assert domain != :arc || length(indices) == 1
output = joinpath(root, "results", "pop-$population", "$domain.runs")
config = ExperimentConfig(; algorithm=:phalcon, benchmark=domain,
    run="property-enumeration-50000", seed=1, repetitions=3, timeout=1800,
    task_names=domain == :arc ? nothing : [name], problem_indices=indices, output,
    iterator_options=(population_size=population,),
    phalcon_options=(max_property_evaluations=50_000, agreement_threshold=1,
        max_number_of_properties=20))
task = only(Experiments.benchmark_tasks(config, adapter))
@assert task.problem.name == "problem_" * name
folds = Experiments.evaluation_folds(config, task.problem)
expected_folds = domain == :arc ? 1 : domain == :strings && name == "12948338" ? 3 : 5
@assert length(folds) == expected_folds
if domain == :arc
    grammar = task.grammar
    property_grammar = adapter.property_options.grammar_to_property_grammar(grammar)
    @assert property_grammar.rules[1:length(grammar.rules)] == grammar.rules
    @assert length(property_grammar.rules) == length(grammar.rules) + 1
    println("FULL ARC GRAMMAR VERIFIED rules=$(length(grammar.rules)) property_rules=$(length(property_grammar.rules))")
end
println("START domain=$domain population=$population problem=$name folds=$(length(folds)) repetitions=3 expected=$(3length(folds))")
flush(stdout)
records = run_experiment(config)
for record in records
    @assert Experiments.completed_run(output, record["identity"])
    result = record["result"]
    for key in ("problem_name", "solution", "execution_time", "programs_enumerated",
        "properties_enumerated", "heuristic", "program_synthesis_durations",
        "property_invention_durations", "fold", "folds", "train_test_split",
        "test_examples", "correct_test_examples", "effective_configuration")
        @assert haskey(result, key) "Missing result field $key"
    end
    effective = result["effective_configuration"]
    @assert effective["iterator"]["population_size"] == population
    @assert effective["phalcon"]["max_property_evaluations"] == 50_000
    @assert result["folds"] == expected_folds
    for property in result["heuristic"]
        property == "failed" && continue
        @assert 1 <= property[3] <= 50_000
    end
    println("SAVED domain=$domain population=$population problem=$name fold=$(result["fold"]) repetition=$(record["identity"]["repetition"]) seconds=$(result["execution_time"])")
end
println("DONE domain=$domain population=$population problem=$name new_records=$(length(records))")
flush(stdout)
