root, mode, setting_arg = ARGS
include(joinpath(root, "master-thesis/experiments/src/Experiments.jl"))
using .Experiments
adapter = benchmark_adapter(:arc)
grammar = adapter.benchmark.grammar_hodel
property_grammar = adapter.property_options.grammar_to_property_grammar(grammar)
@assert property_grammar.rules[1:length(grammar.rules)] == grammar.rules
@assert length(property_grammar.rules) == length(grammar.rules) + 1
@assert adapter.rule_cost === Experiments.expression_rule_cost
@assert all(adapter.rule_cost(rule) == (rule isa Expr) for rule in property_grammar.rules)
suite = Experiments.benchmark_tasks(ExperimentConfig(; benchmark=:arc), adapter)
@assert length(suite) == 400
println("GRAMMAR VERIFIED full Hodel rules=$(length(grammar.rules)) property_rules=$(length(property_grammar.rules)) expression costs")
flush(stdout)
if mode == "rank"
    ranking_config = ExperimentConfig(; algorithm=:phalcon_domain, benchmark=:arc,
        ranking_path=joinpath(root, "rankings"), timeout=14_400)
    Experiments.run_domain_ranking(ranking_config; fold=1)
    println("DONE ranking")
else
    setting = parse(Int, setting_arg)
    algorithm = Dict("acceptance"=>:phalcon, "batch"=>:phalcon_batch, "domain"=>:phalcon_domain)[mode]
    @assert setting in (mode == "acceptance" ? (5,10,25,50,99) : (5,10,20,40))
    options = mode == "acceptance" ? (agreement_threshold=setting,
        max_number_of_properties=typemax(Int), max_property_evaluations=10_000) :
        mode == "batch" ? (max_number_of_properties=setting, max_property_evaluations=10_000) :
        (max_number_of_properties=setting,)
    population = mode == "domain" ? 20 : 100
    batch = parse(Int, ENV["SLURM_ARRAY_TASK_ID"])
    @assert batch in 1:67
    for index in (6*(batch-1)+1):min(6*batch,400)
        output = joinpath(root,"results",mode,"setting-$(setting).runs")
        config = ExperimentConfig(; algorithm, benchmark=:arc, run="1", seed=1,
            repetitions=1, timeout=1800, problem_indices=index:index, output,
            ranking_path=mode == "domain" ? joinpath(root,"rankings") : nothing,
            iterator_options=(population_size=population,), phalcon_options=options)
        @assert only(Experiments.benchmark_tasks(config, adapter)).grammar === grammar
        println("START mode=$mode setting=$setting problem_index=$index")
        flush(stdout)
        records = run_experiment(config)
        for record in records
            @assert Experiments.completed_run(output, record["identity"])
            result = record["result"]
            for key in ("problem_name", "solution", "execution_time", "programs_enumerated",
                "properties_enumerated", "fold", "folds", "train_test_split", "test_examples",
                "correct_test_examples", "effective_configuration")
                @assert haskey(result,key) "Missing result field $key"
            end
            @assert result["effective_configuration"]["iterator"]["population_size"] == population
            @assert result["folds"] == 1
            println("SAVED mode=$mode setting=$setting problem=$(result["problem_name"]) seconds=$(result["execution_time"]) test=$(result["solved_test_examples"])")
        end
        println("DONE mode=$mode setting=$setting problem_index=$index new_records=$(length(records))")
        flush(stdout)
    end
end
