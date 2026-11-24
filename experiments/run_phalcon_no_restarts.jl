include("src/Experiments.jl")
using .Experiments

function main_no_restarts(args=ARGS)
    (length(args) == 2 || (length(args) == 5 && args[3] == "--batch")) ||
        throw(ArgumentError("usage: run_phalcon_no_restarts.jl DOMAIN RUN [--batch INDEX SIZE]"))
    benchmark = Symbol(args[1])
    benchmark in (:strings, :bitvectors) || throw(ArgumentError("DOMAIN must be strings or bitvectors"))
    run = args[2]
    indices = length(args) == 5 ? Experiments.batch_indices(benchmark, args[4], args[5]) : Colon()
    output = joinpath(@__DIR__, "..", "data", "phalcon_no_restarts_pop100", "$(benchmark).runs")
    run_experiment(ExperimentConfig(; algorithm=:phalcon, benchmark, run, repetitions=1,
        problem_indices=indices, output,
        iterator_options=(population_size=100, restart_on_property=false),
        phalcon_options=(restart_on_property=false,)))
end

if abspath(PROGRAM_FILE) == (@__FILE__)
    main_no_restarts()
end
