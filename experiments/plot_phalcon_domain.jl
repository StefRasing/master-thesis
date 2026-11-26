# julia --project=. experiments/plot_phalcon_domain.jl [snapshot_dir] [baseline_dir] [output_dir] [--bounds]
include("plot_phalcon_ablation.jl")

const DOMAIN_ROOT = normpath(joinpath(@__DIR__, "..", "data", "phalcon_domain", "daic-20261118"))
const DOMAIN_BASELINE = joinpath(dirname(DEFAULT_RESULTS), "daic-uncapped-20261112-pop100")
const DOMAIN_ARC_ROOT = normpath(joinpath(@__DIR__, "..", "data", "arc_sequence", "daic-20261124", "results", "domain"))
const DOMAIN_ARC_BASELINE = normpath(joinpath(@__DIR__, "..", "data", "phalcon_arc_full_grammar", "daic-20261123", "results"))
const DOMAIN_AVAILABLE = (DOMAINS..., ("arc", "ARC-AGI-1"))
const DOMAIN_CAPS = (5, 10, 20, 40)
const DOMAIN_SERIES = (:default, DOMAIN_CAPS...)
domain_label(key) = key === :default ? "Phalcon (pop. 100)" : "Domain $key (pop. 20)"

function load_domain_comparison(snapshot, baseline; arc_root=DOMAIN_ARC_ROOT, arc_baseline=DOMAIN_ARC_BASELINE)
    data = Dict()
    report = ["Comparison uses matching problem-folds. Domain has one repetition; strings/bitvectors baseline averages five, ARC baseline has one.",
        "Execution time excludes offline domain ranking. Domain population is 20; baseline population is 100."]
    for (domain, _) in DOMAIN_AVAILABLE
        reference = nothing
        for cap in DOMAIN_CAPS
            groups = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
            directory = domain == "arc" ? joinpath(arc_root, "setting-$cap.runs", "results") :
                joinpath(snapshot, "results", domain, "properties-$cap.runs", "results")
            ranking_times = Dict{Int,Float64}()
            for path in readdir(directory; join=true)
                endswith(path, ".json") || continue
                row = JSON3.read(read(path, String))
                id, r = row.identity, row.result
                cfg = id.configuration
                @assert cfg.algorithm == "phalcon_domain" && cfg.benchmark == domain
                domain == "arc" && @assert length(r.effective_configuration.iterator.rule_costs) == 320
                @assert cfg.timeout == 1800 && r.effective_configuration.iterator.population_size == 20
                @assert r.effective_configuration.phalcon.max_number_of_properties == cap
                @assert r.solved_test_examples == (r.correct_test_examples == r.test_examples)
                key = (parse(Int, cfg.run), String(id.problem))
                folds = get!(groups, key, Dict{Int,NamedTuple}())
                @assert !haskey(folds, id.fold)
                folds[id.fold] = (; solved=Bool(r.solved_test_examples),
                    training_solved=Bool(r.solved_train_examples), seconds=Float64(r.execution_time),
                    programs=Int(r.programs_enumerated), test_indices=Tuple(id.test_indices),
                    properties=length(r.heuristic))
                duration = Float64(r.domain_ranking_duration)
                @assert get(ranking_times, id.fold, duration) == duration
                ranking_times[id.fold] = duration
            end
            splits = Dict((problem, fold) => r.test_indices
                for ((_, problem), folds) in groups for (fold, r) in folds)
            @assert !isempty(splits)
            domain == "arc" && @assert length(splits) == 400
            if isnothing(reference)
                reference = splits
                push!(report, "$domain: $(length(splits)) matching folds; offline ranking seconds by fold $(sort!(collect(ranking_times)))")
            end
            @assert reference == splits
            @assert Set(first.(keys(groups))) == Set([1])
            data[domain, cap] = groups
        end
        baseline_groups = load_problem_runs(domain == "arc" ? arc_baseline : baseline, domain, 100)
        baseline_runs = domain == "arc" ? (1:1) : (1:5)
        filtered = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
        for (key, folds) in baseline_groups
            run, problem = key
            selected = Dict{Int,NamedTuple}()
            for (fold, r) in folds
                haskey(reference, (problem, fold)) || continue
                @assert reference[problem, fold] == r.test_indices
                selected[fold] = merge(r, (; properties=count(>(0), r.agreements)))
            end
            isempty(selected) || (filtered[key] = selected)
        end
        @assert Set(first.(keys(filtered))) == Set(baseline_runs)
        for run in baseline_runs
            splits = Dict((problem, fold) => r.test_indices
                for ((rep, problem), folds) in filtered if rep == run for (fold, r) in folds)
            @assert splits == reference
        end
        data[domain, :default] = filtered
        for method in DOMAIN_SERIES
            groups = data[domain, method]
            rows = [r for folds in values(groups) for r in values(folds)]
            train = 100 * count(r -> r.training_solved, rows) / length(rows)
            test = 100 * count(r -> r.solved, rows) / length(rows)
            push!(report, "$domain / $(domain_label(method)): $(length(rows)) fold-runs, training $(round(train; digits=2))%, test $(round(test; digits=2))%")
        end
    end
    return data, report
end

# Use the fixed time range required by the comparison figure format.
function domain_time_limits!(figure)
    for subplot in figure.subplots
        subplot[:xaxis][:scale] === :log10 || continue
        plot!(subplot; xlims=(0.001, 10_000.0))
        @assert Plots.xlims(subplot) == (0.001, 10_000.0)
    end
    return figure
end

function plot_domain(snapshot=DOMAIN_ROOT, baseline=DOMAIN_BASELINE,
    output=joinpath(snapshot, "plots"); show_bounds=false)
    data, report = load_domain_comparison(snapshot, baseline)
    mkpath(output)
    parts = Dict()
    label_method(key) = key === :default ? "Phalcon" : "Domain $key"
    for (field, label, name) in (
        (:seconds, "Execution time (s)", "01_execution_time"),
        (:programs, "Programs enumerated", "02_program_enumerations"))
        figure = performance(data, DOMAIN_SERIES, field, label; show_bounds,
            domains=DOMAIN_AVAILABLE, series_label=label_method)
        parts[field] = performance(data, DOMAIN_SERIES, field, label; show_bounds,
            domains=DOMAIN_AVAILABLE, series_label=label_method, return_parts=true)
        if field === :seconds
            domain_time_limits!(figure)
            foreach(domain_time_limits!, parts[field].panels)
        end
        save_figure(figure, output, name)
    end
    combined = combined_performance(parts[:seconds], parts[:programs];
        experiment_title="Phalcon-domain: ranked properties vs. default Phalcon", domains=DOMAIN_AVAILABLE)
    save_figure(combined, output, "combined_accuracy_comparison")
    write(joinpath(output, "comparison_summary.txt"), join(report, "\n") * "\n")
    println(join(report, "\n"))
end

if abspath(PROGRAM_FILE) == @__FILE__
    paths = filter(!=("--bounds"), ARGS)
    length(paths) <= 3 || error("Usage: plot_phalcon_domain.jl [snapshot_dir] [baseline_dir] [output_dir] [--bounds]")
    plot_domain(paths...; show_bounds="--bounds" in ARGS)
end
