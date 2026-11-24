root = abspath(ARGS[1])
algorithm = Symbol(ARGS[2])
index = parse(Int, ENV["SLURM_ARRAY_TASK_ID"])
include(joinpath(root, "master-thesis/experiments/src/Experiments.jl"))
using .Experiments
algorithm in (:heuristic, :heuristic_naive) || error("Unexpected algorithm")
config = ExperimentConfig(; algorithm, benchmark=:arc, run="1", repetitions=1,
    problem_indices=index:index,
    output=joinpath(root, "results", "$(algorithm)_arc_1.runs"),
    iterator_options=(population_size=100,))
println("START algorithm=$algorithm problem_index=$index population=100 repetition=1")
flush(stdout)
records = run_experiment(config)
for record in records
    @assert Experiments.completed_run(config.output, record["identity"])
    result = record["result"]
    @assert result["effective_configuration"]["iterator"]["population_size"] == 100
    @assert result["properties_enumerated"] == 0
    println("SAVED problem=$(result["problem_name"]) seconds=$(result["execution_time"]) train=$(result["solved_train_examples"]) test=$(result["solved_test_examples"])")
end
println("DONE algorithm=$algorithm problem_index=$index new_records=$(length(records))")
flush(stdout)
