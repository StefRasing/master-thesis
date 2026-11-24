# julia --project=. experiments/plot_original_population_comparison.jl [--bounds]
# Original five-run population ablation, with the shared paper figure style.
include(joinpath(@__DIR__, "plot_phalcon_ablation.jl"))

function original_population_comparison(; show_bounds=false)
    populations = [10, 20, 40, 80]
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"))
    data = Dict((domain, population) => load_problem_runs(DEFAULT_RESULTS, domain, population)
        for (domain, _) in domains for population in populations)
    for (domain, expected_folds) in (("strings", 449), ("bitvectors", 755))
        reference = nothing
        for population in populations
            groups = data[domain, population]
            @assert Set(first.(keys(groups))) == Set(1:5)
            for run in 1:5
                splits = Dict((problem, index) => fold.test_indices
                    for ((id, problem), folds) in groups if id == run for (index, fold) in folds)
                @assert length(splits) == expected_folds
                isnothing(reference) && (reference = splits)
                @assert splits == reference
            end
        end
    end
    output = joinpath(DEFAULT_RESULTS, "plots")
    series_label = population -> "Pop. $(population)"
    time = performance(data, populations, :seconds, "Execution time (s)";
        domains, series_label, show_bounds, return_parts=true)
    enums = performance(data, populations, :programs, "Programs enumerated";
        domains, series_label, show_bounds, return_parts=true)
    figure = combined_performance(time, enums;
        experiment_title="Phalcon population ablation (10, 20, 40, 80)", domains)
    save_figure(figure, output, "combined_accuracy_comparison")
    save_figure(performance(data, populations, :seconds, "Execution time (s)";
        domains, series_label, show_bounds), output, "01_execution_time")
    save_figure(performance(data, populations, :programs, "Programs enumerated";
        domains, series_label, show_bounds), output, "02_program_enumerations")
end

if abspath(PROGRAM_FILE) == @__FILE__
    all(==("--bounds"), ARGS) || error("Usage: plot_original_population_comparison.jl [--bounds]")
    original_population_comparison(; show_bounds="--bounds" in ARGS)
end
