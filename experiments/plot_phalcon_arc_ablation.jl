# julia --project=. experiments/plot_phalcon_arc_ablation.jl [results_dir] [output_dir]
include("plot_phalcon_ablation.jl")

function arc_accuracy(data, populations, field, xlabel)
    styles = performance_styles(populations; default_keys=(100,))
    costs = [getproperty(fold, field) for groups in values(data)
        for folds in values(groups) for fold in values(folds)]
    limits = (minimum(costs) / 1.3, maximum(costs) * 1.12)
    decades = ceil(Int, log10(limits[1])):floor(Int, log10(limits[2]))
    ax = panel("ARC-AGI-1"; xscale=:log10, xlims=limits,
        xticks=(10.0 .^ decades, ["1e$e" for e in decades]),
        ylims=(0, 103), yticks=0:20:100, yformatter=y -> "$(round(Int, y))%",
        xlabel, ylabel="Folds solved", legend=false)
    entries = []
    for (i, population) in enumerate(populations)
        color, marker = styles[i]
        groups = data["arc", population]
        runs = unique(first.(keys(groups)))
        totals = Dict(run => sum(length(folds) for ((id, _), folds) in groups if id == run) for run in runs)
        final = Float64[]
        for (criterion, linestyle) in ((:solved, :solid), (:training_solved, :dash))
            events = sort!([(getproperty(fold, field), 100 / (length(runs) * totals[run]))
                for ((run, _), folds) in groups for fold in values(folds) if getproperty(fold, criterion)])
            accuracy = cumsum(last.(events))
            endpoint = sum(last, events; init=0.0)
            push!(final, endpoint)
            plot_steps!(ax, [limits[1]; first.(events); limits[2]],
                [0; accuracy; endpoint], color, marker, i, linestyle)
        end
        push!(entries, (; population, color, marker, test=final[1], train=final[2]))
    end
    sort!(entries; by=e -> (e.test, e.train), rev=true)
    rows = plot(; framestyle=:none, legend=false, grid=false, xlims=(0, 1),
        ylims=(0, length(entries)+1), ticks=nothing, showaxis=false, margins=0mm)
    for (i, entry) in enumerate(entries)
        y = length(entries)+1-i
        plot!(rows, [0.16, 0.25], [y, y]; color=entry.color, linewidth=1.5)
        scatter!(rows, [0.205], [y]; color=entry.color, marker=entry.marker, markersize=3)
        annotate!(rows, 0.40, y, Plots.text("$(round(entry.test; digits=1))%", 8, entry.color, :right))
        annotate!(rows, 0.43, y, Plots.text("/", 8, entry.color, :center))
        annotate!(rows, 0.57, y, Plots.text("$(round(entry.train; digits=1))%", 8, entry.color, :right))
        annotate!(rows, 0.61, y, Plots.text("Population $(entry.population)", 8, entry.color, :left))
    end
    title = "Accuracy (%) vs. $xlabel"
    subtitle = "Solid test / dashed training · Entries test / training · — = unavailable"
    return plot(ax, rows; layout=grid(2, 1; heights=[0.72, 0.28]),
        size=(PAPER_WIDTH, 390), plot_title="$title\n$subtitle",
        plot_titlefontsize=9, plot_titlevspan=0.12, plot_titlefontfamily="Helvetica")
end

if abspath(PROGRAM_FILE) == @__FILE__
    root = normpath(joinpath(@__DIR__, "..", "data", "phalcon_ablation", "daic-arc-rep1-20261118"))
    results = length(ARGS) >= 1 ? ARGS[1] : joinpath(root, "results")
    output = length(ARGS) >= 2 ? ARGS[2] : joinpath(root, "plots")
    length(ARGS) <= 2 || error("Usage: plot_phalcon_arc_ablation.jl [results_dir] [output_dir]")
    populations = sort!([parse(Int, match(r"pop-(\d+)\.runs", name)[1])
        for name in readdir(joinpath(results, "arc")) if occursin(r"^pop-\d+\.runs$", name)])
    data = Dict(("arc", population) => load_problem_runs(results, "arc", population)
        for population in populations)
    cohorts = [Set((problem, index, fold.test_indices) for ((_, problem), folds) in groups
        for (index, fold) in folds) for groups in values(data)]
    @assert all(==(first(cohorts)), cohorts)
    mkpath(output)
    save_figure(arc_accuracy(data, populations, :seconds, "Execution time per fold (s)"),
        output, "01_execution_time")
    save_figure(arc_accuracy(data, populations, :programs, "Programs enumerated per fold"),
        output, "02_program_enumerations")
    domains = (("arc", "ARC-AGI-1"),)
    save_figure(property_enumerations(data, populations; domains), output, "03_property_enumerations")
    for (solved, name) in ((true, "03a_property_enumerations_solved"),
            (false, "03b_property_enumerations_unsolved"))
        save_figure(property_enumerations(data, populations; solved, domains), output, name)
    end
    save_figure(iteration_timing(data, populations; domains), output, "04_iteration_timing")
    save_figure(properties_used(data, populations; domains), output, "05_properties_used")
    save_figure(properties_accuracy(data, populations; domains), output, "06_accuracy_vs_properties_used")
    save_figure(property_agreements(data, populations; domains), output, "07_property_agreements")

end
