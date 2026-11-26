root, mode, domain = ARGS
include(joinpath(root, "master-thesis/experiments/src/Experiments.jl"))
using .Experiments
using JSON3
benchmark = Symbol(domain)
ordinal = parse(Int, ENV["SLURM_ARRAY_TASK_ID"])
rankings = joinpath(root, "rankings")
if mode == "rank"
    config = ExperimentConfig(; algorithm=:phalcon_domain, benchmark, seed=1,
        ranking_path=rankings, timeout=benchmark == :arc ? 14_400 : 1800,
        phalcon_options=(zero_agreement_score=100,))
    paths = run_domain_ranking(config; fold=ordinal)
    for path in paths
        report = JSON3.read(read(path, String))
        @assert report.settings.zero_agreement_score == 100
        @assert report.properties_enumerated == 10_000
        println("RANKING VERIFIED $path properties=$(length(report.ranking))")
    end
else
    caps = (5, 10, 20, 40)
    index, setting = divrem(ordinal - 1, length(caps))
    index += 1
    indices = benchmark == :arc ? ((8 * (index - 1) + 1):min(8 * index, 400)) : (index:index)
    cap = caps[setting + 1]
    for index in indices
        output = joinpath(root, "results", domain, "properties-$(cap).runs")
        config = ExperimentConfig(; algorithm=:phalcon_domain, benchmark, run="1", seed=1,
            repetitions=1, timeout=1800, ranking_path=rankings, output,
            problem_indices=index:index, iterator_options=(population_size=20,),
            phalcon_options=(max_number_of_properties=cap,))
        adapter = benchmark_adapter(benchmark)
        task = only(Experiments.benchmark_tasks(config, adapter))
        if benchmark == :arc
            @assert task.grammar === adapter.benchmark.grammar_hodel
        end
        println("START $domain problem=$(task.problem.name) properties=$cap")
        flush(stdout)
        records = run_experiment(config)
        for record in records
            @assert Experiments.completed_run(output, record["identity"])
            fold = record["identity"]["fold"]
            path = Experiments.domain_ranking_file(rankings, benchmark, fold)
            @assert record["identity"]["ranking_sha256"] == bytes2hex(Experiments.sha256(read(path)))
            result = record["result"]
            for key in ("problem_name", "solution", "execution_time", "programs_enumerated",
                    "properties_enumerated", "fold", "folds", "train_test_split", "test_examples",
                    "correct_test_examples", "effective_configuration")
                @assert haskey(result, key) "Missing $key"
            end
            @assert result["effective_configuration"]["iterator"]["population_size"] == 20
            println("SAVED $domain problem=$(task.problem.name) properties=$cap fold=$fold seconds=$(result["execution_time"])")
        end
        println("DONE $domain problem=$(task.problem.name) properties=$cap records=$(length(records))")
    end
end
flush(stdout)
