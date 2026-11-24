# julia --project=. experiments/extract_arc_full_grammar_results.jl [experiment_dir] [output_dir]
# Extract the unrestricted ARC property grammar ablation and regenerate its figures.
include("plot_phalcon_arc_ablation.jl")

const FULL_GRAMMAR_RESULTS = normpath(joinpath(@__DIR__, "..", "data",
    "phalcon_arc_full_grammar", "daic-20261123"))

# Average each phase over all tasks that reached that iteration.
# The full grammar experiment can exceed the shared plot's 50-iteration window.
function full_grammar_timing(data, populations)
    panels = Plots.Plot[]
    for population in populations
        groups = data["arc", population]
        ax = panel("ARC-AGI-1 · Population $population";
            xlabel="Iteration", ylabel="Mean phase duration (s)",
            legend=population == first(populations) ? :topright : false)
        for (field, label, color, linestyle) in (
            (:search, "Program search", COLORS[1], :solid),
            (:invention, "Property invention", COLORS[2], :dash))
            durations = [getproperty(fold, field) for folds in values(groups) for fold in values(folds)]
            means = [sum(times[i] for times in durations if length(times) >= i) /
                count(times -> length(times) >= i, durations)
                for i in 1:maximum(length, durations)]
            plot!(ax, 1:length(means), means; label, color, linestyle, linewidth=1.5)
        end
        push!(panels, ax)
    end
    return plot(panels...; layout=(length(populations), 1),
        size=(PAPER_WIDTH, 170 * length(populations)))
end

function extract_arc_full_grammar(root=FULL_GRAMMAR_RESULTS, output=joinpath(root, "analysis"))
    submission = JSON3.read(read(joinpath(root, "submission.json"), String))
    populations = sort!(Int.(submission.populations))
    results = joinpath(root, "results")
    mkpath(output)
    records = []
    summaries = []
    reference = nothing
    for population in populations
        folder = joinpath(results, "arc", "pop-$population.runs")
        paths = filter(endswith(".json"), readdir(joinpath(folder, "results"); join=true))
        @assert length(paths) == submission.problem_count
        identities = Set()
        cohort = Set()
        selected = []
        for path in paths
            row = JSON3.read(read(path, String))
            identity, result = row.identity, row.result
            config = identity.configuration
            @assert config.benchmark == "arc"
            @assert config.iterator_options.population_size == population
            @assert config.timeout == submission.timeout_seconds
            @assert config.phalcon_options.max_number_of_properties == submission.max_number_of_properties
            @assert config.phalcon_options.max_property_evaluations == submission.max_property_evaluations
            @assert config.run == "1" && identity.repetition == 1 && identity.fold == 1 && result.folds == 1
            key = (String(identity.problem), identity.fold, identity.repetition)
            @assert key ∉ identities
            push!(identities, key)
            push!(cohort, (String(identity.problem), Tuple(identity.test_indices)))
            @assert result.solved_test_examples == (result.correct_test_examples == result.test_examples)
            @assert !result.solved_test_examples || result.solved_train_examples
            @assert row.provenance_sha256 == identity.provenance_sha256
            @assert isfile(joinpath(folder, "provenance", String(row.provenance_sha256) * ".json"))
            push!(selected, result)
            push!(records, (;
                population, problem=String(identity.problem), run=String(config.run),
                fold=Int(identity.fold), repetition=Int(identity.repetition),
                solved_test=Bool(result.solved_test_examples),
                solved_training=Bool(result.solved_train_examples),
                execution_time_seconds=Float64(result.execution_time),
                programs_enumerated=Int(result.programs_enumerated),
                properties_enumerated=Int(result.properties_enumerated),
                invention_rounds=length(result.heuristic),
                properties_used=count(!=("failed"), result.heuristic),
                reached_timeout=result.execution_time >= config.timeout,
            ))
        end
        if isnothing(reference)
            reference = cohort
        end
        @assert reference == cohort
        n = length(selected)
        test = count(r -> r.solved_test_examples, selected)
        training = count(r -> r.solved_train_examples, selected)
        timed_out = count(r -> r.execution_time >= submission.timeout_seconds, selected)
        push!(summaries, (;
            population, fold_runs=n, test_solved=test, test_accuracy_percent=100 * test / n,
            training_solved=training, training_accuracy_percent=100 * training / n,
            training_unsolved=n-training, reached_timeout=timed_out,
            max_invention_rounds=maximum(r -> length(r.heuristic), selected),
            max_execution_time_seconds=maximum(r -> r.execution_time, selected),
        ))
        println("Population $population: test $test/$n, training $training/$n, timeout $timed_out/$n")
    end
    sort!(records; by=r -> (r.population, r.problem, r.run, r.fold, r.repetition))
    for (name, rows) in (("summary", summaries), ("fold_results", records))
        open(joinpath(output, "$name.csv"), "w") do io
            println(io, join(string.(keys(first(rows))), ","))
            for row in rows
                println(io, join(values(row), ","))
            end
        end
    end
    open(joinpath(output, "summary.json"), "w") do io
        JSON3.pretty(io, (; source=abspath(root), property_grammar=submission.property_grammar,
            rule_cost=submission.rule_cost, repetitions=1, timeout_seconds=submission.timeout_seconds,
            max_property_evaluations=submission.max_property_evaluations,
            max_number_of_properties=submission.max_number_of_properties, populations=summaries))
    end
    data = Dict(("arc", pop) => load_problem_runs(results, "arc", pop) for pop in populations)
    save_figure(arc_accuracy(data, populations, :seconds, "Execution time per fold (s)"),
        output, "01_execution_time")
    save_figure(arc_accuracy(data, populations, :programs, "Programs enumerated per fold"),
        output, "02_program_enumerations")
    domains = (("arc", "ARC-AGI-1"),)
    save_figure(property_enumerations(data, populations; domains), output, "03_property_enumerations")
    save_figure(full_grammar_timing(data, populations), output, "04_iteration_timing")
    save_figure(properties_used(data, populations; domains), output, "05_properties_used")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 2 || error("Usage: extract_arc_full_grammar_results.jl [experiment_dir] [output_dir]")
    extract_arc_full_grammar(ARGS...)
end
