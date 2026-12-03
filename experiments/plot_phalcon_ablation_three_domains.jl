# julia --project=. experiments/plot_phalcon_ablation_three_domains.jl [output_dir]
include("plot_phalcon_ablation.jl")

function execution_time_performance(time, data, populations; domains)
    endpoints = deepcopy(time.endpoints)
    for rows in values(time.endpoints)
        empty!(rows)
    end
    # Use the baseline panel formatting without its individual endpoint labels.
    combined_performance(time, deepcopy(time); experiment_title="", domains)
    for (ax, (domain, _)) in zip(time.panels, domains)
        _, xhi = xlims(ax)
        for is_test in (true, false)
            rows = filter(row -> (row[4] === :solid) == is_test, endpoints[domain])
            level = sum(row[1] for row in rows) / length(rows)
            color = is_test ? parse(RGB, "#333333") : training_color("#333333")
            weight = is_test ? "Helvetica Bold" : "Helvetica"
            annotate!(ax, xhi * 1.40, level,
                Plots.text("Pop. 10, 25, 50,\n100, 250, 500"; pointsize=7,
                    color, halign=:left, family=weight))
        end
        plot!(ax; right_margin=24mm)
    end
    for (domain, population, budget, label_time, label_accuracy) in (
            ("strings", 250, 3.0, 0.18, 60.0),
            ("strings", 500, 5.0, 35.0, 60.0),
            ("bitvectors", 10, 300.0, 2.0, 77.0))
        groups = data[domain, population]
        runs = unique(first.(keys(groups)))
        totals = Dict(run => sum(length(folds) for ((id, _), folds) in groups if id == run) for run in runs)
        ax = time.panels[findfirst(item -> first(item) == domain, domains)]
        label_on_left = label_time < budget
        pointer_start = label_on_left ? label_time * 1.17 : label_time / 1.17
        for (split, offset) in ((:training_solved, 2.0), (:solved, -2.0))
            accuracy = sum(100 / (length(runs) * totals[run])
                for ((run, _), folds) in groups for fold in values(folds)
                if getproperty(fold, split) && fold.seconds <= budget; init=0.0)
            plot!(ax, [pointer_start, budget], [label_accuracy + offset, accuracy];
                color=:black, linewidth=0.8, label=false)
        end
        annotate!(ax, label_time, label_accuracy,
            Plots.text("Pop. $population"; pointsize=7, color=:black,
                halign=label_on_left ? :right : :left, family="Helvetica"))
    end
    return plot(time.panels...; layout=(1, length(domains)), size=(1120, 210), dpi=440)
end

function plot_three_domain_ablation(output=joinpath(@__DIR__, "..", "data", "phalcon_ablation", "three-domain-comparison"))
    root = joinpath(@__DIR__, "..", "data", "phalcon_ablation")
    sources = Dict(
        "strings" => joinpath(root, "daic-uncapped-20261112-snapshot-20261113"),
        "bitvectors" => joinpath(root, "daic-uncapped-20261112-snapshot-20261113"),
        "arc" => joinpath(@__DIR__, "..", "data", "phalcon_arc_full_grammar", "daic-20261123", "results"))
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    populations = [10, 25, 50, 100, 250, 500]
    data = Dict()
    for (domain, _) in domains
        cohorts = []
        for population in populations
            groups = load_problem_runs(sources[domain], domain, population)
            data[domain, population] = groups
            for run in unique(first.(keys(groups)))
                push!(cohorts, Set((problem, index, fold.test_indices)
                    for ((id, problem), folds) in groups if id == run for (index, fold) in folds))
            end
        end
        shared = intersect(cohorts...)
        @assert !isempty(shared)
        for population in populations
            groups = data[domain, population]
            for ((_, problem), folds) in groups
                filter!(pair -> (problem, first(pair), last(pair).test_indices) in shared, folds)
            end
            filter!(pair -> !isempty(last(pair)), groups)
        end
        println("$domain: $(length(shared)) matched tasks per repetition")
    end
    mkpath(output)
    time = performance(data, populations, :seconds, "Execution time (s)";
        domains, series_label=p -> "Pop. $p", return_parts=true, show_bounds=false)
    figure = execution_time_performance(time, data, populations; domains)
    save_figure(figure, output, "combined_accuracy_comparison")

end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_ablation_three_domains.jl [output_dir]")
    plot_three_domain_ablation(ARGS...)
end
