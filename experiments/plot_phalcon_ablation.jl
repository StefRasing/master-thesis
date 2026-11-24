# julia --project=. experiments/plot_phalcon_ablation.jl [results_dir] [output_dir] [--bounds] [--common-folds]
# Defaults to the five-run DAIC dataset, with figures written to its plots/ directory.

ENV["GKSwstype"] = get(ENV, "GKSwstype", "100")

using JSON3
using Plots
using Plots.PlotMeasures: mm

const DOMAINS = (("strings", "Strings"), ("bitvectors", "Bitvectors"))
# The AAAI text block is 7 inches wide, with a 0.375-inch gutter.
# GR's PDF backend treats the canvas dimensions as PDF points.
const PAPER_WIDTH = 504
const COLUMN_WIDTH = 238
const COLORS = ("#111111", "#285B80", "#7A3D16", "#5F4175", "#21604A", "#575757")
const MARKERS = (:circle, :rect, :diamond, :utriangle, :dtriangle, :star5)
# Stable identity for the default algorithm across experiment comparisons.
const PHALCON_COLOR = "#7A3D16"
const PHALCON_MARKER = :diamond

function performance_styles(series; default_keys=("phalcon", :default, 100, "Restarts (uncapped)"))
    alternatives = [(color, marker) for (color, marker) in zip(COLORS, MARKERS)
        if color != PHALCON_COLOR]
    next_style = 0
    return map(series) do key
        if key in default_keys
            (PHALCON_COLOR, PHALCON_MARKER)
        else
            next_style += 1
            alternatives[mod1(next_style, length(alternatives))]
        end
    end
end

const LINE_STYLES = (:solid, :dash, :dot, :dashdot, :dashdotdot)
const BAR_SHADES = ("#151515", "#454545", "#707070", "#999999", "#C1C1C1", "#E7E7E7")
const DEFAULT_RESULTS = normpath(joinpath(@__DIR__, "..", "data", "phalcon_ablation",
    "daic-population-five-runs-20261111"))

function load_problem_runs(results_dir, domain, population)
    directory = joinpath(results_dir, domain, "pop-$(population).runs", "results")
    groups = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
    for path in readdir(directory; join=true)
        endswith(path, ".json") || continue
        record = JSON3.read(read(path, String))
        identity, result = record.identity, record.result
        config = identity.configuration
        @assert config.benchmark == domain && config.iterator_options.population_size == population path
        @assert result.solved_test_examples == (result.correct_test_examples == result.test_examples) path
        @assert length(result.heuristic) == length(result.property_invention_durations) path
        key = (parse(Int, config.run), String(identity.problem))
        folds = get!(groups, key, Dict{Int,NamedTuple}())
        @assert !haskey(folds, identity.fold) path
        folds[identity.fold] = (;
            solved=result.solved_test_examples,
            training_solved=result.solved_train_examples,
            seconds=Float64(result.execution_time),
            programs=Int(result.programs_enumerated),
            agreements=Int[prop == "failed" ? 0 : prop[2] for prop in result.heuristic],
            property_indices=Int[prop == "failed" ? 0 : prop[3] for prop in result.heuristic],
            search=Float64.(result.program_synthesis_durations),
            invention=Float64.(result.property_invention_durations),
            fold_count=Int(result.folds),
            test_indices=Tuple(identity.test_indices),
        )
    end
    isempty(groups) && error("No results in $(directory)")
    return groups
end

# At native size, GR maps these font sizes to at least 11 PDF points.
# Its raster scaling yields about 317 pixels per inch at the same placement size.
panel(title; options...) = plot(; title, fontfamily="Helvetica", titlefontsize=9,
    guidefontsize=8, tickfontsize=7, legendfontsize=7, legendtitlefontsize=7,
    framestyle=:box, foreground_color=:black, background_color=:white,
    grid=false, left_margin=2mm, right_margin=2mm, bottom_margin=2mm,
    dpi=440, options...)

# Marks at spaced budgets identify the method in grayscale without obscuring the steps.
# Construct short, evenly spaced dashes in plot coordinates for the GR backend.
function short_dashed_steps!(ax, x, y, color)
    xlo, xhi = log10.(Plots.xlims(ax))
    ylo, yhi = Plots.ylims(ax)
    points = [(log10(x[1]), Float64(y[1]))]
    for i in 2:length(x)
        push!(points, (log10(x[i]), Float64(y[i - 1])), (log10(x[i]), Float64(y[i])))
    end
    xs, ys = Float64[], Float64[]
    phase = 0.0
    for (a, b) in zip(points[1:end-1], points[2:end])
        distance = hypot((b[1] - a[1]) / (xhi - xlo), (b[2] - a[2]) / (yhi - ylo))
        position = 0.0
        while position < distance
            on = phase < 0.020
            boundary = on ? 0.020 : 0.040
            step = min(distance - position, boundary - phase)
            if on && step > 0
                for t in (position / distance, (position + step) / distance)
                    push!(xs, 10.0^(a[1] + t * (b[1] - a[1])))
                    push!(ys, a[2] + t * (b[2] - a[2]))
                end
                push!(xs, NaN)
                push!(ys, NaN)
            end
            position += step
            phase += step
            phase >= 0.040 - 1e-12 && (phase = 0.0)
            abs(phase - 0.020) < 1e-12 && (phase = 0.020)
        end
    end
    plot!(ax, xs, ys; color, linewidth=1.5, label=false)
end

function plot_steps!(ax, x, y, color, marker, series_index, linestyle; label=false)
    if linestyle === :dash
        short_dashed_steps!(ax, x, y, color)
    else
        plot!(ax, x, y; seriestype=:steppost, color, linestyle, linewidth=1.5, label=false)
    end
    lower, upper = log10(first(x)), log10(last(x))
    budgets = 10 .^ (lower .+ (upper - lower) .* ((1:6) .+ (series_index - 3.5) / 8) ./ 7)
    levels = y[searchsortedlast.(Ref(x), budgets)]
    scatter!(ax, budgets, levels; color, marker, markersize=2, markerstrokewidth=0.65,
        markerstrokecolor=color, label)
end

function save_figure(figure, output, name)
    gs = Sys.which("gs")
    isnothing(gs) && error("Ghostscript (gs) is required to embed the plot's PDF fonts.")
    mktempdir() do temp
        raw = joinpath(temp, "raw.pdf")
        embedded = joinpath(temp, "embedded.pdf")
        savefig(figure, raw)
        run(`$gs -q -dBATCH -dNOPAUSE -sDEVICE=pdfwrite -dEmbedAllFonts=true
            -dSubsetFonts=true -sOutputFile=$embedded -c '<</NeverEmbed []>> setdistillerparams' -f $raw`)
        cp(embedded, joinpath(output, "$name.pdf"); force=true)
    end
    for extension in ("png", "svg")
        savefig(figure, joinpath(output, "$(name).$(extension)"))
    end
end

function repetition_bounds(groups, field, criterion, limits)
    by_split = Dict{Tuple{String,Int},Vector{Float64}}()
    for ((_, problem), folds) in groups, (index, fold) in folds
        costs = get!(by_split, (problem, index), Float64[])
        push!(costs, getproperty(fold, criterion) ? getproperty(fold, field) : Inf)
    end
    # Infinity denotes a repetition that never solved the split within its budget.
    best = sort!([minimum(costs) for costs in values(by_split)])
    worst = sort!([maximum(costs) for costs in values(by_split)])
    budgets = sort!(unique([limits[1]; filter(isfinite, best); filter(isfinite, worst); limits[2]]))
    percentages(costs) = [100 * searchsortedlast(costs, budget) / length(costs) for budget in budgets]
    return budgets, percentages(worst), percentages(best)
end

function plot_bounds!(ax, budgets, worst, best; color, alpha)
    # Duplicate the coordinates at each jump so the filled region follows the stairs.
    x = [budgets[1]; repeat(budgets[2:end]; inner=2)]
    stair(values) = [repeat(values[1:end-1]; inner=2); values[end]]
    plot!(ax, x, stair(best); fillrange=stair(worst), fillcolor=color, fillalpha=alpha,
        linealpha=0, label=false)
end

function performance(data, series, field, x_label; show_bounds=false,
    series_label=string, legend_title="Population / split", domains=DOMAINS, training_overlays=(), arc_placeholder=false, horizontal=true, return_parts=false)
    compact_layout = arc_placeholder || horizontal
    styles = performance_styles(series)
    lower, upper = extrema(getproperty(fold, field)
        for groups in values(data) for folds in values(groups) for fold in values(folds)
        if !ismissing(getproperty(fold, field)) && getproperty(fold, field) > 0)
    # Reserve space for data plotted only in the strings panel.
    for overlay in training_overlays
        lower = min(lower, first(overlay.budgets))
        upper = max(upper, last(overlay.budgets))
    end
    limits = (lower / 1.3, field === :seconds ? max(10_000.0, upper * 1.12) : max(10_000_000.0, upper * 1.12))
    first_decade, last_decade = ceil(Int, log10(limits[1])), floor(Int, log10(limits[2]))
    decades = first_decade:(compact_layout ? 3 : last_decade - first_decade >= 6 ? 2 : 1):last_decade
    ticks = (10.0 .^ decades, ["1e$exponent" for exponent in decades])
    if field === :seconds
        ticks = ([0.001, 0.01, 0.1, 1.0, 10.0, 100.0, 1000.0],
            ["0.001s", "0.01s", "0.1s", "1s", "10s", "100s", "1000s"])
    elseif field === :programs
        ticks = (10.0 .^ (0:7), ["1", "10", "100", "1k", "10k", "100k", "1M", "10M"])
    end
    solve_formatter = y -> "$(round(Int, y))%"
    legend_position = length(domains) == 1 ? :outerbottom : :topleft
    legend_domain = compact_layout ? nothing : last(domains)[1]
    curve_end = compact_layout ? nextfloat(limits[2] * 1.01) : limits[2]
    solve_limits = compact_layout ? (-3, 103) : (0, 103)
    compact = compact_layout ? (; titlefontsize=7, tickfontsize=5, guidefontsize=6,
        left_margin=-1mm, right_margin=0mm, top_margin=-1mm, bottom_margin=-1mm) : (;)
    endpoints = Dict(domain => Tuple{Float64,String,Symbol,Symbol,String}[] for (domain, _) in domains)
    panels = map(domains) do (domain, title)
        heading = arc_placeholder && domain == "bitvectors" ? "Bit-vectors" : title
        ax = panel(heading; xscale=:log10, xlims=limits, xticks=ticks,
            ylims=solve_limits, yticks=0:25:100,
            xlabel=compact_layout ? "" : x_label,
            ylabel=!compact_layout && domain == first(domains)[1] ?
                (isempty(training_overlays) ? "Folds solved" : "Solved") : "",
            legend=domain == legend_domain ? legend_position : false,
            legend_column=length(domains) == 1 ? 2 : 1,
            legend_title, yformatter=solve_formatter,
            xrotation=field === :seconds ? 45 : 0, compact...)
        if field === :seconds
            vline!(ax, [1800.0]; color=:gray, linewidth=0.8, label=false)
            annotate!(ax, 5000.0, -12, Plots.text("30 min", 5, :black, :center; rotation=-45, family="Helvetica"))
        end
        if show_bounds
            for (key, (color, _)) in zip(series, styles)
                groups = data[domain, key]
                for (criterion, alpha) in ((:solved, 0.14), (:training_solved, 0.07))
                    budgets, worst, best = repetition_bounds(groups, field, criterion, limits)
                    plot_bounds!(ax, budgets, worst, best; color, alpha)
                end
            end
        end
        for (i, (key, (color, marker))) in enumerate(zip(series, styles))
            groups = data[domain, key]
            fold_counts = Dict{Int,Int}()
            for ((run, _), folds) in groups
                fold_counts[run] = get(fold_counts, run, 0) + length(folds)
            end
            for (criterion, linestyle) in ((:solved, :solid), (:training_solved, compact_layout ? :dash : :dot))
                events = sort!([(getproperty(fold, field), 100 / (length(fold_counts) * fold_counts[run]))
                    for ((run, _), folds) in groups for fold in values(folds) if getproperty(fold, criterion)])
                costs = first.(events)
                @assert all(>(0), costs) "Solved folds must have positive costs on the log axis."
                accuracy = cumsum(last.(events))
                final_accuracy = sum(last, events; init=0.0)
                if compact_layout
                    push!(endpoints[domain], (final_accuracy, color, marker, linestyle, series_label(key)))
                end
                plot_steps!(ax, [limits[1]; costs; curve_end],
                    [0; accuracy; final_accuracy], color, marker, i, linestyle;
                    label=criterion === :solved ? series_label(key) : false)
            end
        end
        if domain == "strings"
            for (i, overlay) in enumerate(training_overlays)
                index = length(series) + i
                color, marker = COLORS[index], MARKERS[index]
                if compact_layout
                    push!(endpoints[domain], (last(overlay.percentages), color, marker, :dash, overlay.label))
                end
                label = domain == legend_domain ? overlay.label : false
                if overlay.estimated
                    plot!(ax, overlay.budgets, overlay.percentages; color, marker, linestyle=:dash,
                        linewidth=1.8, markersize=2.3, markerstrokewidth=0.7,
                        markerstrokecolor=:white, label)
                else
                    plot_steps!(ax, [limits[1]; overlay.budgets; curve_end],
                        [0; overlay.percentages; last(overlay.percentages)],
                        color, marker, index, :dash; label)
                end
            end
        end
        if domain == legend_domain
            if domain != "strings"
                for (i, overlay) in enumerate(training_overlays)
                    index = length(series) + i
                    scatter!(ax, [NaN], [NaN]; color=COLORS[index], marker=MARKERS[index],
                        markersize=2, markerstrokewidth=0.65, label=overlay.label)
                end
            end
            plot!(ax, [NaN], [NaN]; color=:black, linewidth=2, label="Test")
            plot!(ax, [NaN], [NaN]; color=:black, linewidth=2, linestyle=:dot, label="Training")
            if show_bounds
                plot!(ax, [NaN], [NaN]; seriestype=:shape, color=:gray, fillalpha=0.3,
                    linealpha=0, label="Run range")
            end
        end
        ax
    end
    if compact_layout
        name_width = 0.026 * maximum(length(last(row)) for rows in values(endpoints) for row in rows)
        test_right = 0.20 + name_width + 0.22
        separator = test_right + 0.045
        training_left = separator + 0.055
        function endpoint_labels(domain)
            methods = unique(last.(endpoints[domain]))
            entries = map(methods) do method
                rows = filter(row -> last(row) == method, endpoints[domain])
                test = findfirst(row -> row[4] === :solid, rows)
                train = findfirst(row -> row[4] !== :solid, rows)
                test_accuracy = isnothing(test) ? nothing : rows[test][1]
                training_accuracy = isnothing(train) ? nothing : rows[train][1]
                (; method, color=rows[1][2], marker=rows[1][3], test_accuracy, training_accuracy)
            end
            sort!(entries; by=entry -> (something(entry.test_accuracy, 0.0),
                something(entry.training_accuracy, 0.0)), rev=true)
            gutter = plot(; framestyle=:none, legend=false, grid=false,
                xlims=(0, 1), ylims=(0, 6), ticks=nothing, showaxis=false,
                margins=0mm)
            for (i, entry) in enumerate(entries)
                y = 6 - i
                plot!(gutter, [0.03, 0.13], [y, y]; color=entry.color, linewidth=1)
                scatter!(gutter, [0.08], [y]; color=entry.color, marker=entry.marker,
                    markersize=1.8, markerstrokewidth=0.4)
                percentage(value) = isnothing(value) ? "N/A" : string(round(value; digits=1), "%")
                annotate!(gutter, 0.20, y, Plots.text(entry.method, 5, entry.color, :left))
                annotate!(gutter, test_right, y,
                    Plots.text(percentage(entry.test_accuracy), 5, entry.color, :right))
                annotate!(gutter, separator, y, Plots.text("/", 5, entry.color, :center))
                annotate!(gutter, training_left, y,
                    Plots.text(percentage(entry.training_accuracy), 5, entry.color, :left))
            end
            return gutter
        end
        if return_parts
            return (; panels, accuracies=[endpoint_labels(domain) for (domain, _) in domains])
        end
        heading = field === :seconds ? "Test and training accuracy vs execution time" :
            "Test and training accuracy vs program enumerations"
        subtitle = plot(; framestyle=:none, legend=false, ticks=nothing, showaxis=false,
            xlims=(0, 1), ylims=(0, 1), margins=0mm)
        annotate!(subtitle, 0.5, 0.92, Plots.text("Final accuracies below graph: test / training",
            6, :black, :center; family="Helvetica"))
        layout = grid(3, 1; heights=[0.06, 0.70, 0.24])
        layout[2, 1] = grid(1, length(panels))
        layout[3, 1] = grid(1, length(panels))
        return plot(subtitle, panels..., [endpoint_labels(domain) for (domain, _) in domains]...;
            layout, size=(PAPER_WIDTH, 280), dpi=440,
            plot_title=heading, plot_titlevspan=0.035,
            plot_titlefontsize=7, plot_titlefontfamily="Helvetica")

    end
    return plot(panels...; layout=(1, length(panels)), link=:y,
        size=(PAPER_WIDTH, length(panels) == 1 ? 300 : 240))
end

"""
Combine performance(...; return_parts=true) results into the paper figure.
Missing domains receive empty axes and an empty accuracy panel.
"""
function combined_performance(time, enums; experiment_title, domains=DOMAINS,
    display_domains=(("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1")),
    figure_size=(600, 485))
    header = plot(; framestyle=:none, legend=false, ticks=nothing, showaxis=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    annotate!(header, 0.5, 0.72, Plots.text(
        "Test and training accuracies vs execution time and program enumerations",
        7, :black, :center; family="Helvetica"))
    annotate!(header, 0.5, 0.28, Plots.text(
        "Final accuracies below graph: test / training",
        6, :black, :center; family="Helvetica"))
    time_panels, enum_panels, accuracy_panels = Plots.Plot[], Plots.Plot[], Plots.Plot[]
    for (domain, title) in display_domains
        index = findfirst(item -> first(item) == domain, domains)
        if isnothing(index)
            for (parts, panels, field) in ((time, time_panels, :seconds), (enums, enum_panels, :programs))
                reference = first(parts.panels).subplots[1]
                placeholder = panel(field === :seconds ? title : ""; xscale=:log10,
                    xlims=Plots.xlims(first(parts.panels)), xticks=reference[:xaxis][:ticks],
                    ylims=(-3, 103), yticks=0:25:100, yformatter=y -> "$(round(Int, y))%",
                    xlabel=field === :seconds ? "Execution time (s)" : "Programs enumerated",
                    xrotation=field === :seconds ? 45 : 0,
                    titlefontsize=7, tickfontsize=5, guidefontsize=6, legend=false,
                    left_margin=-1mm, right_margin=0mm, top_margin=-1mm, bottom_margin=-1mm)
                push!(panels, placeholder)
            end
            push!(accuracy_panels, plot(; framestyle=:none, legend=false, ticks=nothing, margins=0mm))
        else
            plot!(time.panels[index]; title, xlabel="Execution time (s)")
            plot!(enums.panels[index]; title="", xlabel="Programs enumerated")
            push!(time_panels, time.panels[index])
            push!(enum_panels, enums.panels[index])
            push!(accuracy_panels, enums.accuracies[index])
        end
    end
    layout = grid(4, 1; heights=[0.10, 0.37, 0.37, 0.16])
    for row in 2:4
        layout[row, 1] = grid(1, length(display_domains))
    end
    return plot(header, time_panels..., enum_panels..., accuracy_panels...;
        layout, size=figure_size, dpi=440, plot_title=experiment_title,
        plot_titlevspan=0.035, plot_titlefontsize=9, plot_titlefontfamily="Helvetica")
end

function property_enumerations(data, populations; solved::Union{Bool,Nothing}=nothing, domains=DOMAINS)
    width = 0.72 / length(populations)
    labels = ["1-9", "10-99", "100-999", "1k-10k", "No hit"]
    panels = map(domains) do (domain, title)
        heading = isnothing(solved) ? title : "$title · Test $(solved ? "solved" : "unsolved")"
        ax = panel(heading; xlabel="Candidates to first 1-agreement",
            ylabel=domain == first(domains)[1] ? "Property invention attempts" : "",
            yformatter=y -> string(round(Int, y)), legend=domain == last(domains)[1] ? :topleft : false,
            legend_title="Population", bottom_margin=6mm, xticks=(1:5, labels), xrotation=25, xlims=(0.5, 5.5))
        for (i, (population, color)) in enumerate(zip(populations, BAR_SHADES))
            counts = zeros(Int, 5)
            for folds in values(data[domain, population]), fold in values(folds)
                isnothing(solved) || fold.solved == solved || continue
                for (agreement, index) in zip(fold.agreements, fold.property_indices)
                    if agreement == 1
                        @assert 1 <= index <= 10_000
                        counts[searchsortedfirst([9, 99, 999, 10_000], index)] += 1
                    else
                        counts[5] += 1
                    end
                end
            end
            bar!(ax, (1:5) .+ (i - (length(populations) + 1) / 2) * width, counts; bar_width=0.94width,
                color, linecolor=:black, linewidth=1, label=string(population))
        end
        vline!(ax, [4.5]; color=:black, linestyle=:dot, linewidth=1, label=false)
        ax
    end
    return plot(panels...; layout=(1, length(domains)), size=(PAPER_WIDTH, 247))
end

function mean_phase_times(groups, phase; max_iteration=50)
    durations = [getproperty(fold, phase) for folds in values(groups)
        for fold in values(folds) if fold.solved]
    total = zeros(min(max_iteration, maximum(length, durations; init=0)))
    counts = zeros(Int, length(total))
    for times in durations, (i, duration) in enumerate(Iterators.take(times, max_iteration))
        total[i] += duration
        counts[i] += 1
    end
    return total ./ counts
end

function iteration_timing(data, populations; domains=DOMAINS)
    panels = Plots.Plot[]
    iteration_axis = (; xlims=(1, 50), xticks=[1, 10, 20, 30, 40, 50])
    for population in populations, (domain, title) in domains
        groups = data[domain, population]
        ax = panel("$title · Pop. $population";
            xlabel=population == last(populations) ? "Iteration (test-solved folds)" : "",
            ylabel=domain == first(domains)[1] ? "Mean time (s)" : "",
            legend=(domain == last(domains)[1] && population == first(populations)) ? :topleft : false,
            ylims=(0, 25), yticks=0:10:20, iteration_axis...)
        plot!(ax, mean_phase_times(groups, :search); label="Program search", color=COLORS[1],
            linewidth=2, marker=:none)
        plot!(ax, mean_phase_times(groups, :invention); label="Property invention", color=COLORS[2],
            linewidth=2, linestyle=:dash)
        push!(panels, ax)
    end
    return plot(panels...; layout=(length(populations), length(domains)), link=:all, size=(PAPER_WIDTH, (length(domains) == 1 ? 170 : 105) * length(populations)))
end

function properties_used(data, populations; domains=DOMAINS)
    max_used = maximum((count(>(0), fold.agreements) for groups in values(data)
        for folds in values(groups) for fold in values(folds) if fold.solved); init=20)
    edges = -0.5:1:(max_used + 0.5)
    x = repeat(collect(edges); inner=2)[2:end-1]
    panels = map(domains) do (domain, title)
        ax = panel(title; xlabel="Properties used per fold",
            ylabel=domain == first(domains)[1] ? "Solved fold-runs" : "",
            legend=domain == last(domains)[1] ? :topright : false, legend_column=2, legend_title="Population",
            yscale=:log10, yformatter=y -> string(round(Int, y)), xlims=(first(edges), last(edges)))
        for (i, (population, (color, _), linestyle)) in enumerate(zip(populations, performance_styles(populations), Iterators.cycle(LINE_STYLES)))
            counts = zeros(Int, max_used + 1)
            for folds in values(data[domain, population]), fold in values(folds)
                fold.solved || continue
                counts[1 + count(>(0), fold.agreements)] += 1
            end
            heights = [count == 0 ? NaN : Float64(count) for count in counts]
            plot!(ax, x, repeat(heights; inner=2); color, linestyle,
                label=i == 6 ? false : string(population), linewidth=1.5)
            if i == 6
                scatter!(ax, 0:max_used, heights; color, marker=last(MARKERS), markersize=2,
                    markerstrokewidth=0.65, markerstrokecolor=color, label=string(population))
            end
        end
        ax
    end
    return plot(panels...; layout=(1, length(domains)), link=:y, size=(PAPER_WIDTH, 216))
end

function properties_accuracy(data, populations; domains=DOMAINS)
    max_used = maximum((count(>(0), fold.agreements) for groups in values(data)
        for folds in values(groups) for fold in values(folds) if fold.solved || fold.training_solved); init=20)
    tick_counts = filter(<=(max_used), [0, 1, 2, 5, 10, 20, 50, 100, 200, 500])
    panels = map(domains) do (domain, title)
        ax = panel(title; xlabel="Properties used per fold",
            ylabel=domain == first(domains)[1] ? "Folds solved" : "",
            legend=domain == last(domains)[1] ? :topleft : false, legend_title="Population / split",
            xscale=:log10, xlims=(1, max_used + 2), xticks=(tick_counts .+ 1, string.(tick_counts)),
            ylims=(0, 103), yticks=0:20:100, yformatter=y -> "$(round(Int, y))%")
        for (i, (population, (color, marker))) in enumerate(zip(populations, performance_styles(populations)))
            totals = Dict{Int,Int}()
            for ((run, _), folds) in data[domain, population]
                totals[run] = get(totals, run, 0) + length(folds)
            end
            for (criterion, linestyle) in ((:solved, :solid), (:training_solved, :dot))
                counts = zeros(max_used + 1)
                for ((run, _), folds) in data[domain, population], fold in values(folds)
                    getproperty(fold, criterion) || continue
                    used = count(>(0), fold.agreements)
                    counts[used + 1] += 100 / (length(totals) * totals[run])
                end
                accuracy = cumsum(counts)
                plot_steps!(ax, 1:(max_used + 2), [accuracy; last(accuracy)], color, marker, i, linestyle;
                    label=criterion === :solved ? string(population) : false)
            end
        end
        if domain == last(domains)[1]
            plot!(ax, [NaN], [NaN]; color=:black, linewidth=2, label="Test")
            plot!(ax, [NaN], [NaN]; color=:black, linewidth=2, linestyle=:dot, label="Training")
        end
        ax
    end
    return plot(panels...; layout=(1, length(domains)), link=:y, size=(PAPER_WIDTH, 216))
end

function property_agreements(data, populations; domains=DOMAINS)
    max_agreement = maximum((agreement for groups in values(data)
        for folds in values(groups) for fold in values(folds) for agreement in fold.agreements); init=1)
    cutoffs = [n for n in [1:10; 25; 50; 100; 250] if n < max_agreement]
    push!(cutoffs, max_agreement)
    starts = [1; cutoffs[1:end-1] .+ 1]
    labels = [lo == hi ? string(lo) : "$(lo)-$(hi)" for (lo, hi) in zip(starts, cutoffs)]
    bins = eachindex(cutoffs)
    width = 0.8 / length(populations)
    panels = map(domains) do (domain, title)
        ax = panel(title; xlabel="Agreement of selected property",
            ylabel=domain == first(domains)[1] ? "Properties selected" : "",
            legend=domain == last(domains)[1] ? :topright : false,
            legend_title="Population", bottom_margin=8mm, yformatter=y -> string(round(Int, y)),
            xticks=(bins, labels), xrotation=55, xlims=(0.5, length(bins) + 0.5))
        for (i, (population, color)) in enumerate(zip(populations, BAR_SHADES))
            counts = zeros(Int, length(bins))
            for folds in values(data[domain, population]), fold in values(folds), agreement in fold.agreements
                agreement > 0 || continue  # Zero encodes a failed attempt.
                counts[searchsortedfirst(cutoffs, agreement)] += 1
            end
            offset = (i - (length(populations) + 1) / 2) * width
            bar!(ax, bins .+ offset, counts; bar_width=0.94width,
                color, linecolor=:black, linewidth=1, label=string(population))
        end
        ax
    end
    return plot(panels...; layout=(1, length(domains)), size=(PAPER_WIDTH, 247))
end

function plot_ablation(results_dir=DEFAULT_RESULTS, output_dir=joinpath(results_dir, "plots");
        show_bounds=false, common_folds=false, domains=DOMAINS)
    populations = sort!([parse(Int, match(r"^pop-(\d+)\.runs$", name)[1])
        for name in readdir(joinpath(results_dir, first(domains)[1]))
        if occursin(r"^pop-\d+\.runs$", name)])
    @assert 1 <= length(populations) <= length(COLORS)
    data = Dict()
    for (domain, _) in domains
        cohorts = Set{Tuple{String,Int,Tuple}}[]
        for population in populations
            groups = load_problem_runs(results_dir, domain, population)
            data[domain, population] = groups
            runs = sort!(unique(first.(keys(groups))))
            for run in runs
                push!(cohorts, Set((problem, index, fold.test_indices)
                    for ((id, problem), folds) in groups if id == run for (index, fold) in folds))
            end
        end
        shared = intersect(cohorts...)
        @assert !isempty(shared)
        @assert common_folds || all(==(shared), cohorts) "Incomplete or inconsistent fold coverage. Use --common-folds for matched analysis."
        println("$(domain): $(length(shared)) shared folds per repetition")
        for population in populations
            groups = data[domain, population]
            for ((run, problem), folds) in groups
                filter!(pair -> (problem, first(pair), last(pair).test_indices) in shared, folds)
            end
            filter!(pair -> !isempty(last(pair)), groups)
            folds = Iterators.flatten(values(folds) for folds in values(groups))
            passed = count(fold -> fold.solved, folds)
            total = sum(length, values(groups))
            @assert total == length(unique(first.(keys(groups)))) * length(shared)
            println("$(domain) population $(population): $(passed)/$(total) folds solved")
        end
    end
    mkpath(output_dir)
    save_figure(performance(data, populations, :seconds, "Execution time per fold (s)"; show_bounds, domains),
        output_dir, "01_execution_time")
    save_figure(performance(data, populations, :programs, "Programs enumerated per fold"; show_bounds, domains),
        output_dir, "02_program_enumerations")
    save_figure(property_enumerations(data, populations; domains), output_dir, "03_property_enumerations")
    save_figure(property_enumerations(data, populations; solved=true, domains),
        output_dir, "03a_property_enumerations_solved")
    save_figure(property_enumerations(data, populations; solved=false, domains),
        output_dir, "03b_property_enumerations_unsolved")
    save_figure(iteration_timing(data, populations; domains), output_dir, "04_iteration_timing")
    save_figure(properties_used(data, populations; domains), output_dir, "05_properties_used")
    save_figure(properties_accuracy(data, populations; domains), output_dir, "06_accuracy_vs_properties_used")
    save_figure(property_agreements(data, populations; domains), output_dir, "07_property_agreements")
end

if abspath(PROGRAM_FILE) == @__FILE__
    paths = filter(arg -> arg ∉ ("--bounds", "--common-folds"), ARGS)
    length(paths) <= 2 || error("Usage: plot_phalcon_ablation.jl [results_dir] [output_dir] [--bounds] [--common-folds]")
    plot_ablation(paths...; show_bounds="--bounds" in ARGS, common_folds="--common-folds" in ARGS)
end
