# Standalone experiment process. The shared Experiments entry point never loads this file.
include("Experiments.jl")
using .Experiments

function main_arc_full_grammar(args=ARGS)
    length(args) == 3 || throw(ArgumentError(
        "usage: arc_full_grammar_ablation.jl OUTPUT_ROOT POPULATION BATCH"))
    output_root = abspath(args[1])
    population = parse(Int, args[2])
    population in (10, 25, 50, 100, 250, 500) || error("Unexpected population")
    indices = Experiments.batch_indices(:arc, args[3], "5")
    adapter = benchmark_adapter(:arc)
    grammar = adapter.benchmark.grammar_hodel
    property_grammar = adapter.property_options.grammar_to_property_grammar(grammar)
    @assert property_grammar.rules[1:length(grammar.rules)] == grammar.rules
    @assert length(property_grammar.rules) == length(grammar.rules) + 1
    @assert all(adapter.rule_cost(r) == (r isa Expr) for r in property_grammar.rules)
    println("VARIANT full ARC grammar; expression-rule cost; population=$population; problems=$indices")
    flush(stdout)
    for index in indices
        config = ExperimentConfig(; algorithm=:phalcon, benchmark=:arc,
            run="1", seed=1, repetitions=1, timeout=1800,
            problem_indices=index:index,
            output=joinpath(output_root, "results", "arc", "pop-$population.runs"),
            iterator_options=(population_size=population,),
            phalcon_options=(max_number_of_properties=typemax(Int),
                max_property_evaluations=10_000))
        println("START population=$population problem_index=$index run=1")
        flush(stdout)
        records = run_experiment(config)
        for record in records
            @assert Experiments.completed_run(config.output, record["identity"])
            result = record["result"]
            for key in ("problem_name", "solution", "execution_time", "programs_enumerated",
                "properties_enumerated", "fold", "folds", "train_test_split",
                "test_examples", "correct_test_examples", "effective_configuration")
                @assert haskey(result, key) "Missing result field $key"
            end
            println("SAVED population=$population problem=$(result["problem_name"]) seconds=$(result["execution_time"]) train=$(result["solved_train_examples"]) test=$(result["solved_test_examples"])")
            flush(stdout)
        end
        println("DONE population=$population problem_index=$index new_records=$(length(records))")
        flush(stdout)
    end
end

if abspath(PROGRAM_FILE) == (@__FILE__)
    main_arc_full_grammar()
end
