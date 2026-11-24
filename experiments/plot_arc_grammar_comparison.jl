# julia --project=. experiments/plot_arc_grammar_comparison.jl [output_dir]
# Compare matched ARC tasks, with one execution-time panel per population.
include("plot_phalcon_ablation.jl")

function arc_grammar_comparison(output=joinpath(@__DIR__, "..", "data",
        "phalcon_arc_full_grammar", "daic-20261123", "analysis"))
    roots = (
        normpath(joinpath(@__DIR__, "..", "data", "phalcon_ablation",
            "daic-arc-rep1-20261118", "results")),
        normpath(joinpath(@__DIR__, "..", "data", "phalcon_arc_full_grammar",
            "daic-20261123", "results")),
    )
    populations = (10, 25, 50, 100, 250, 500)
    methods = (("Restricted", PHALCON_COLOR, PHALCON_MARKER),
        ("Unrestricted", "#285B80", :rect))
    data = Dict((population, variant) => load_problem_runs(roots[variant], "arc", population)
        for population in populations for variant in 1:2)
    reference = nothing
    for groups in values(data)
        @assert length(groups) == 400
        @assert Set(first.(keys(groups))) == Set([1])
        cohort = Set((problem, index, fold.test_indices)
            for ((_, problem), folds) in groups for (index, fold) in folds)
        if isnothing(reference)
            reference = cohort
        end
        @assert reference == cohort "The compared task splits differ"
    end
    times = [fold.seconds for groups in values(data) for folds in values(groups) for fold in values(folds)]
    limits = (minimum(times) / 1.3, maximum(times) * 1.12)
    panels = Plots.Plot[]
    for population in populations
        ax = panel("Population $population"; legend=false,
            xlabel="Execution time (s)", ylabel="Tasks solved (%)",
            xscale=:log10, xlims=limits, xticks=10.0 .^ (-1:3),
            ylims=(0, 60), yticks=0:20:60)
        entries = []
        for (variant, (method, color, marker)) in enumerate(methods)
            groups = data[population, variant]
            totals = Dict(run => sum(length(folds) for ((id, _), folds) in groups if id == run)
                for run in unique(first.(keys(groups))))
            endpoints = Float64[]
            for (criterion, linestyle) in ((:solved, :solid), (:training_solved, :dash))
                events = sort!([(fold.seconds, 100 / (length(totals) * totals[run]))
                    for ((run, _), folds) in groups for fold in values(folds) if getproperty(fold, criterion)])
                endpoint = sum(last, events; init=0.0)
                push!(endpoints, endpoint)
                plot_steps!(ax, [limits[1]; first.(events); limits[2]],
                    [0; cumsum(last.(events)); endpoint], color, marker, variant, linestyle)
            end
            push!(entries, (; method, color, marker, test=endpoints[1], train=endpoints[2]))
        end
        sort!(entries; by=e -> (e.test, e.train), rev=true)
        rows = plot(; framestyle=:none, legend=false, grid=false, xlims=(0, 1),
            ylims=(0, 3), ticks=nothing, showaxis=false, margins=0mm)
        for (i, entry) in enumerate(entries)
            y = 3 - i
            plot!(rows, [0.02, 0.16], [y, y]; color=entry.color, linewidth=1.3)
            scatter!(rows, [0.09], [y]; color=entry.color, marker=entry.marker,
                markersize=2, markerstrokewidth=0.4)
            annotate!(rows, 0.34, y, Plots.text("$(round(entry.test; digits=1))%", 6, entry.color, :right))
            annotate!(rows, 0.38, y, Plots.text("/", 6, entry.color, :center))
            annotate!(rows, 0.57, y, Plots.text("$(round(entry.train; digits=1))%", 6, entry.color, :right))
            annotate!(rows, 0.62, y, Plots.text(entry.method, 6, entry.color, :left))
        end
        push!(panels, plot(ax, rows; layout=grid(2, 1; heights=[0.80, 0.20])))
    end
    figure = plot(panels...; layout=(3, 2), size=(PAPER_WIDTH, 660),
        plot_title="ARC accuracy (%) vs. execution time (s)\nSolid test / dashed training · Entries test / training",
        plot_titlefontsize=8, plot_titlefontfamily="Helvetica", plot_titlevspan=0.07)
    mkpath(output)
    save_figure(figure, output, "08_restricted_vs_unrestricted_by_population")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_arc_grammar_comparison.jl [output_dir]")
    arc_grammar_comparison(ARGS...)
end
