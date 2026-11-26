# julia --project=. experiments/plot_phalcon_ablation_three_domains.jl [output_dir]
include("plot_phalcon_ablation.jl")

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
    enums = performance(data, populations, :programs, "Programs enumerated";
        domains, series_label=p -> "Pop. $p", return_parts=true, show_bounds=false)
    for parts in (time, enums), accuracy_panel in parts.accuracies
        plot!(accuracy_panel; ylims=(-1, 6))
    end
    figure = combined_performance(time, enums;
        experiment_title="Population ablation: Phalcon search population size", domains)
    save_figure(figure, output, "combined_accuracy_comparison")

end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_ablation_three_domains.jl [output_dir]")
    plot_three_domain_ablation(ARGS...)
end
