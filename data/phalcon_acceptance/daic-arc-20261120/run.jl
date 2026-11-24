root = abspath(ARGS[1])
threshold = parse(Int, ARGS[2])
batch = parse(Int, ENV["SLURM_ARRAY_TASK_ID"])
include(joinpath(root, "master-thesis/experiments/src/Experiments.jl"))
using .Experiments
threshold in (5, 10, 25, 50, 99, 100) || error("Unexpected threshold")
batch in 1:32 || error("Unexpected batch")
rank = parse(Int, ENV["SLURM_PROCID"])
for index in (13 * (batch - 1) + rank + 1):3:min(13 * batch, 400)
    config = ExperimentConfig(; algorithm=:phalcon, benchmark=:arc, run="1",
        repetitions=1, seed=1, timeout=1800, problem_indices=index:index,
        output=joinpath(root, "results", "arc", "threshold-$threshold.runs"),
        iterator_options=(population_size=100,),
        phalcon_options=(agreement_threshold=threshold,
            max_number_of_properties=typemax(Int), max_property_evaluations=10_000))
    println("START threshold=$threshold problem_index=$index run=1")
    flush(stdout)
    records = run_experiment(config)
    for record in records
        @assert Experiments.completed_run(config.output, record["identity"])
        result = record["result"]
        effective = result["effective_configuration"]
        @assert effective["iterator"]["population_size"] == 100
        @assert effective["phalcon"]["agreement_threshold"] == threshold
        println("SAVED threshold=$threshold problem=$(result["problem_name"]) seconds=$(result["execution_time"]) train=$(result["solved_train_examples"]) test=$(result["solved_test_examples"])")
    end
    println("DONE threshold=$threshold problem_index=$index new_records=$(length(records))")
    flush(stdout)
end
