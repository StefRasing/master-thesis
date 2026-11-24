# julia --project=. experiments/plot_phalcon_restarts.jl [no_restart_dir] [baseline_dir] [output_dir] [--bounds]
include("plot_phalcon_ablation.jl")

const NO_RESTART_ROOT = normpath(joinpath(@__DIR__, "..", "data", "phalcon_no_restarts_pop100"))
const RESTART_BASELINE = joinpath(dirname(DEFAULT_RESULTS), "daic-uncapped-20261112-pop100")
const RESTART_SERIES = ("Restarts (uncapped)", "No restarts (20 rounds)")

function load_restart_comparison(no_restart, baseline)
    data = Dict()
    report = ["Both methods use population 100, five runs, 1,800 s per fold, and 10,000 property candidates per round.",
        "Restarts baseline has no round cap. No-restarts experiment has a 20-round cap.",
        "Curves average fold accuracy over runs. The comparison changes both restart behavior and round cap."]
    for (domain, _) in DOMAINS
        baseline_groups = load_problem_runs(baseline, domain, 100)
        # Adapt the direct domain directory to the existing population-results loader.
        groups = mktempdir() do temp
            mkpath(joinpath(temp, domain))
            symlink(abspath(joinpath(no_restart, "$domain.runs")), joinpath(temp, domain, "pop-100.runs"))
            load_problem_runs(temp, domain, 100)
        end
        expected = domain == "strings" ? 449 : 755
        for (label, rows, directory, restart, cap) in (
            (RESTART_SERIES[1], baseline_groups, joinpath(baseline, domain, "pop-100.runs"), true, typemax(Int)),
            (RESTART_SERIES[2], groups, joinpath(no_restart, "$domain.runs"), false, 20))
            @assert Set(first.(keys(rows))) == Set(1:5)
            for run in 1:5
                @assert sum(length(folds) for ((rep, _), folds) in rows if rep == run) == expected
            end
            for path in readdir(joinpath(directory, "results"); join=true)
                endswith(path, ".json") || continue
                record = JSON3.read(read(path, String))
                cfg, result = record.identity.configuration, record.result
                @assert cfg.timeout == 1800 && cfg.algorithm == "phalcon"
                @assert get(cfg.iterator_options, :restart_on_property, true) == restart
                @assert get(cfg.phalcon_options, :restart_on_property, true) == restart
                @assert result.effective_configuration.phalcon.max_number_of_properties == cap
                @assert result.effective_configuration.phalcon.max_property_evaluations == 10_000
            end
            data[domain, label] = rows
            folds = [r for fs in values(rows) for r in values(fs)]
            passed = count(r -> r.solved, folds)
            trained = count(r -> r.training_solved, folds)
            push!(report, "$domain / $label: $passed/$(length(folds)) test solved ($(round(100passed/length(folds); digits=2))%), $trained training solved ($(round(100trained/length(folds); digits=2))%).")
        end
        @assert Set(keys(groups)) == Set(keys(baseline_groups))
        for (key, folds) in groups
            @assert Set(keys(folds)) == Set(keys(baseline_groups[key]))
            for (fold, r) in folds
                @assert r.test_indices == baseline_groups[key][fold].test_indices
            end
        end
    end
    return data, report
end

function plot_restarts(no_restart=NO_RESTART_ROOT, baseline=RESTART_BASELINE,
    output=joinpath(no_restart, "plots"); show_bounds=false)
    data, report = load_restart_comparison(no_restart, baseline)
    mkpath(output)
    for (field, label, name) in (
        (:seconds, "Execution time per fold (s)", "01_execution_time"),
        (:programs, "Programs enumerated per fold", "02_program_enumerations"))
        figure = performance(data, RESTART_SERIES, field, label; show_bounds,
            series_label=identity, legend_title="Method / split")
        plot!(figure[2]; legend=:outerbottom, legendfontsize=5, legendtitlefontsize=5)
        plot!(figure; size=(PAPER_WIDTH, 310))
        save_figure(figure, output, name)
    end
    figure = property_enumerations(data, RESTART_SERIES)
    for (i, (domain, _)) in enumerate(DOMAINS)
        maximum_bin = 0
        for method in RESTART_SERIES
            counts = zeros(Int, 5)
            for folds in values(data[domain, method]), fold in values(folds)
                for (agreement, index) in zip(fold.agreements, fold.property_indices)
                    bin = agreement == 1 ? searchsortedfirst([9, 99, 999, 10_000], index) : 5
                    counts[bin] += 1
                end
            end
            maximum_bin = max(maximum_bin, maximum(counts))
        end
        plot!(figure[i]; ylims=(0, 1.08maximum_bin))
    end
    plot!(figure[2]; legend_title="Method", legend=:outerbottom, legendfontsize=5)
    plot!(figure; size=(PAPER_WIDTH, 310))
    save_figure(figure, output, "03_property_enumerations")
    figure = iteration_timing(data, RESTART_SERIES)
    for (i, method) in enumerate(RESTART_SERIES), (j, (_, title)) in enumerate(DOMAINS)
        plot!(figure[2(i-1)+j]; title="$title · $method", titlefontsize=7, ylims=:auto, yticks=:auto)
    end
    save_figure(figure, output, "04_iteration_timing")
    figure = properties_used(data, RESTART_SERIES)
    plot!(figure[2]; legend_title="Method", legend=:outerbottom, legend_column=1, legendfontsize=5)
    plot!(figure; size=(PAPER_WIDTH, 290))
    save_figure(figure, output, "05_properties_used")
    push!(report, "Timing figure shows mean phase duration on test-solved folds, restricted to the first 50 iterations.")
    write(joinpath(output, "comparison_summary.txt"), join(report, "\n") * "\n")
    println(join(report, "\n"))
end

if abspath(PROGRAM_FILE) == @__FILE__
    paths = filter(!=("--bounds"), ARGS)
    length(paths) <= 3 || error("Usage: plot_phalcon_restarts.jl [no_restart_dir] [baseline_dir] [output_dir] [--bounds]")
    plot_restarts(paths...; show_bounds="--bounds" in ARGS)
end
