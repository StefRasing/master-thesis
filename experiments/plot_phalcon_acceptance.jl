# julia --project=. experiments/plot_phalcon_acceptance.jl [snapshot_dir] [baseline_dir]
include("plot_phalcon_ablation.jl")

const ACCEPTANCE_ROOT = normpath(joinpath(@__DIR__, "..", "data", "phalcon_acceptance", "daic-20261116"))
const ACCEPTANCE_BASELINE = joinpath(dirname(DEFAULT_RESULTS), "daic-uncapped-20261112-pop100")
const ACCEPTANCE_TITLES = ("Strings", "Bitvectors", "ARC (one repetition)")
const THRESHOLDS = (1, 5, 10, 25, 50, 99)
const ACCEPTANCE_STYLES = performance_styles(THRESHOLDS; default_keys=(1,))
const ACCEPTANCE_COLORS = first.(ACCEPTANCE_STYLES)
const ACCEPTANCE_MARKERS = last.(ACCEPTANCE_STYLES)

function acceptance_records(directory, threshold; domain="strings")
    records = Dict{Tuple{Int,String,Int},NamedTuple}()
    for path in readdir(directory; join=true)
        endswith(path, ".json") || continue
        row = JSON3.read(read(path, String))
        id, result = row.identity, row.result
        cfg = id.configuration
        options = result.effective_configuration.phalcon
        @assert cfg.benchmark == domain && cfg.algorithm == "phalcon" path
        @assert cfg.iterator_options.population_size == 100 && cfg.timeout == 1800 path
        @assert get(options, :agreement_threshold, 1) == threshold path
        @assert options.max_number_of_properties == typemax(Int) path
        @assert options.max_property_evaluations == 10_000 path
        @assert result.solved_test_examples == (result.test_examples == result.correct_test_examples) path
        key = (parse(Int, cfg.run), String(id.problem), Int(id.fold))
        @assert !haskey(records, key) path
        records[key] = (; seed=String(id.seed), split=Tuple(id.test_indices),
            seconds=result.execution_time, programs=result.programs_enumerated,
            train=result.solved_train_examples, test=result.solved_test_examples,
            properties=count(!=("failed"), result.heuristic),
            agreements=Int[prop[2] for prop in result.heuristic if prop != "failed"],
            search=Float64.(result.program_synthesis_durations),
            invention=Float64.(result.property_invention_durations))
    end
    return records
end

function repetition_weights(common)
    run_counts = Dict{Int,Int}()
    for (run, _, _) in common
        run_counts[run] = get(run_counts, run, 0) + 1
    end
    return Dict(run => 100 / (length(run_counts) * count) for (run, count) in run_counts)
end

function acceptance_accuracy_rows(records, common)
    weights = repetition_weights(common)
    entries = map(collect(enumerate(THRESHOLDS))) do (i, threshold)
        rows = records[i]
        test = sum(weights[key[1]] for key in common if rows[key].test; init=0.0)
        train = sum(weights[key[1]] for key in common if rows[key].train; init=0.0)
        (; threshold, test, train, color=ACCEPTANCE_COLORS[i], marker=ACCEPTANCE_MARKERS[i])
    end
    sort!(entries; by=entry -> (entry.test, entry.train), rev=true)
    ax = plot(; framestyle=:none, legend=false, grid=false,
        xlims=(0, 1), ylims=(-0.5, length(entries) - 0.5),
        ticks=nothing, showaxis=false, margins=0mm)
    for (i, entry) in enumerate(entries)
        y = length(entries) - i
        plot!(ax, [0.02, 0.14], [y, y]; color=entry.color, linewidth=1)
        scatter!(ax, [0.08], [y]; color=entry.color, marker=entry.marker,
            markersize=1.8, markerstrokewidth=0.4)
        annotate!(ax, 0.38, y, text(string(round(entry.test; digits=1), "%"), 5, entry.color, :right))
        annotate!(ax, 0.42, y, text("/", 5, entry.color, :center))
        annotate!(ax, 0.65, y, text(string(round(entry.train; digits=1), "%"), 5, entry.color, :right))
        annotate!(ax, 0.70, y, text("AT $(entry.threshold)", 5, entry.color, :left))
    end
    return ax
end

function acceptance_performance(datasets, field, xlabel)
    all_costs = [getproperty(rows[key], field) for (records, common) in datasets
        for rows in records for key in common]
    offset = field === :properties ? 1 : 0
    lower = offset == 1 ? 1.0 : minimum(all_costs) / 1.15
    upper = (maximum(all_costs) + offset) * 1.08
    @assert lower > 0
    first_decade, last_decade = ceil(Int, log10(lower)), floor(Int, log10(upper))
    decades = first_decade:3:last_decade
    ticks = (10.0 .^ decades, ["1e$exponent" for exponent in decades])
    panels = map(collect(enumerate(datasets))) do (domain_index, (records, common))
        weights = repetition_weights(common)
        title = domain_index == 3 ? "ARC (1 run)" : ACCEPTANCE_TITLES[domain_index]
        ax = panel(title; ylabel=domain_index == 1 ? "Solved (%)" : "",
            xscale=:log10, xlims=(lower, upper), xticks=ticks, ylims=(-3, 103), yticks=[0, 50, 100],
            legend=false, titlefontsize=7, tickfontsize=5, guidefontsize=6,
            left_margin=-1mm, right_margin=0mm, top_margin=-1mm, bottom_margin=1mm)
        if offset == 1
            property_ticks = filter(<=(maximum(all_costs)), [0, 10, 100, 1000])
            plot!(ax; xticks=(property_ticks .+ 1, string.(property_ticks)))
        end
        for (i, threshold) in enumerate(THRESHOLDS)
            rows = records[i]
            for (split, style) in ((:test, :solid), (:train, :dash))
                events = sort!([(getproperty(rows[key], field) + offset, weights[key[1]])
                    for key in common if getproperty(rows[key], split)])
                final_accuracy = sum(last, events; init=0.0)
                x = [lower; first.(events); nextfloat(upper * 1.01)]
                y = [0; cumsum(last.(events)); final_accuracy]
                plot_steps!(ax, x, y, ACCEPTANCE_COLORS[i], ACCEPTANCE_MARKERS[i], i, style)
            end
        end
        ax
    end
    rows = [acceptance_accuracy_rows(records, common) for (records, common) in datasets]
    heading = field === :seconds ? "Solved (%) vs. execution time (s)" :
        field === :programs ? "Solved (%) vs. programs enumerated" : "Solved (%) vs. properties used"
    subtitle = "Test (solid) / training (dashed) · — = unavailable"
    return plot(panels..., rows...; layout=grid(2, length(datasets); heights=[0.70, 0.30]),
        size=(PAPER_WIDTH, 285), plot_title=string(heading, "\n", subtitle),
        plot_titlevspan=0.14, plot_titlefontsize=7, plot_titlefontfamily="Helvetica")
end

# Adapt the acceptance records to the shared figure representation.
# :default gives threshold 1 the canonical Phalcon identity.
function acceptance_performance_data(datasets, domains)
    data = Dict()
    series = [threshold == 1 ? :default : threshold for threshold in THRESHOLDS]
    for ((domain, _), (records, common)) in zip(domains, datasets)
        for (series_key, rows) in zip(series, records)
            groups = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
            for (run, problem, fold) in common
                row = rows[run, problem, fold]
                folds = get!(groups, (run, problem), Dict{Int,NamedTuple}())
                folds[fold] = (; seconds=row.seconds, programs=row.programs,
                    solved=row.test, training_solved=row.train)
            end
            data[domain, series_key] = groups
        end
    end
    return data, series
end

function property_count_plots(records, common; title="Strings")
    weights = repetition_weights(common)
    max_properties = maximum(rows[key].properties for rows in records for key in common if rows[key].train)
    last_exact_bin = 20
    histogram = panel(title;
        xlabel="Properties used per fold", ylabel="Solved fold-runs",
        xticks=([0, 5, 10, 15, 20, 21], ["0", "5", "10", "15", "20", "21+"]),
        xlims=(-0.6, 22), legend=:topright, legend_title="Threshold",
        size=(PAPER_WIDTH, 235), left_margin=5mm, bottom_margin=4mm)
    means = Tuple{Float64,String}[]
    for (i, threshold) in enumerate(THRESHOLDS)
        rows = records[i]
        counts = [rows[key].properties for key in common if rows[key].test]
        average = isempty(counts) ? nothing : sum(counts) / length(counts)
        label = isnothing(average) ? string(threshold) : "$threshold (mean $(round(average; digits=2)))"
        isnothing(average) || push!(means, (average, ACCEPTANCE_COLORS[i]))
        stephist!(histogram, min.(counts, last_exact_bin + 1); bins=-0.5:1:(last_exact_bin + 1.5),
            color=ACCEPTANCE_COLORS[i], linestyle=LINE_STYLES[mod1(i, length(LINE_STYLES))],
            linewidth=1.5, label)
    end
    for (average, color) in means
        vline!(histogram, [min(average, last_exact_bin + 1)]; color, linestyle=:dash,
            linewidth=1.2, label=false)
    end

    ticks = [0, 1, 3, 10, 30, 100, 300]
    ticks = filter(<=(max_properties), ticks)
    panels = map(((:test, "Held-out examples"), (:train, "Training examples"))) do (split, title)
        ax = panel(title; xlabel="Properties used per fold", ylabel=split === :test ? "Folds solved" : "",
            xscale=:log10, xlims=(1, max_properties + 2), xticks=(ticks .+ 1, string.(ticks)),
            ylims=(0, 103), yticks=0:20:100, yformatter=y -> "$(round(Int, y))%",
            legend=split === :train ? :bottomright : false, legend_title="Threshold",
            left_margin=5mm, bottom_margin=4mm)
        for (i, threshold) in enumerate(THRESHOLDS)
            rows = records[i]
            exact_accuracy = zeros(max_properties + 1)
            for key in common
                row = rows[key]
                getproperty(row, split) || continue
                exact_accuracy[row.properties + 1] += weights[key[1]]
            end
            cumulative = cumsum(exact_accuracy)
            @assert isapprox(last(cumulative), sum(weights[key[1]] for key in common
                if getproperty(rows[key], split); init=0.0))
            # Offset the log-scale coordinates by one to include zero properties.
            plot_steps!(ax, 1:(max_properties + 2), [cumulative; last(cumulative)],
                ACCEPTANCE_COLORS[i], ACCEPTANCE_MARKERS[i], i, :solid; label=string(threshold))
        end
        ax
    end
    return histogram, plot(panels...; layout=(1, 2), size=(PAPER_WIDTH, 235))
end

function acceptance_iteration_timing(datasets)
    phases = ((:search, "Program search"), (:invention, "Property invention"))
    ranges = (1:1, 2:2, 3:5, 6:10, 11:20, 21:30, 31:40, 41:50)
    labels = ["1", "2", "3–5", "6–10", "11–20", "21–30", "31–40", "41–50"]
    panels = Plots.Plot[]
    for (domain_index, (records, common)) in enumerate(datasets), (phase, phase_title) in phases
        title = "$(ACCEPTANCE_TITLES[domain_index]) · $phase_title"
        ax = panel(title; xlabel="Phalcon iteration range", ylabel="Mean time (s)",
            xticks=(eachindex(ranges), labels), xrotation=35,
            legend=phase === :search ? :topleft : false, legend_title="Threshold",
            left_margin=5mm, bottom_margin=5mm)
        for (i, threshold) in enumerate(THRESHOLDS)
            durations = [getproperty(records[i][key], phase) for key in common]
            means = map(ranges) do iterations
                total = 0.0
                count = 0
                for times in durations, iteration in intersect(iterations, eachindex(times))
                    total += times[iteration]
                    count += 1
                end
                count == 0 ? NaN : total / count
            end
            plot!(ax, eachindex(ranges), collect(means); color=ACCEPTANCE_COLORS[i], marker=ACCEPTANCE_MARKERS[i],
                markersize=2, linewidth=1.2, label=string(threshold))
        end
        push!(panels, ax)
    end
    return plot(panels...; layout=(length(datasets), 2), link=:x, size=(PAPER_WIDTH, 235 * length(datasets)))
end

function property_agreement_counts(datasets)
    maxima = Int[]
    panels = Plots.Plot[]
    for (i, threshold) in enumerate(THRESHOLDS), (domain_index, (records, common)) in enumerate(datasets)
        counts = zeros(Int, 101)
        above_range = 0
        for key in common, agreement in records[i][key].agreements
            @assert agreement >= 0
            if agreement <= 100
                counts[agreement + 1] += 1
            else
                above_range += 1
            end
        end
        @assert sum(counts) + above_range == sum(records[i][key].properties for key in common)
        println("Threshold $threshold: $(sum(counts)) properties plotted, $above_range above agreement 100")
        observed = findall(>(0), counts)
        push!(maxima, maximum(counts))
        count_ticks = [1, 10, 100, 1000, 10000]
        ax = panel("$(ACCEPTANCE_TITLES[domain_index]) · $threshold"; xlims=(-2, 102), xticks=0:20:100,
            yscale=:log10,
            yticks=(count_ticks, ["1", "10", "100", "1k", "10k"]),
            xlabel=i == length(THRESHOLDS) ? "Agreement" : "", ylabel=domain_index == 1 ? "Property count" : "",
            legend=false, left_margin=5mm, bottom_margin=4mm)
        scatter!(ax, observed .- 1, counts[observed]; color=ACCEPTANCE_COLORS[i],
            markersize=1.5, markerstrokewidth=0)
        push!(panels, ax)
    end
    return plot(panels...; layout=(length(THRESHOLDS), length(datasets)), ylims=(0.8, max(12_000, 1.25 * maximum(maxima))),
        size=(756, 1050))
end

function load_acceptance_domain(results_root, baseline, domain, folds_per_run; runs=1:5)
    records = map(THRESHOLDS) do threshold
        directory = if threshold == 1
            joinpath(baseline, domain, "pop-100.runs", "results")
        elseif domain == "arc"
            joinpath(results_root, "setting-$threshold.runs", "results")
        else
            joinpath(results_root, domain, "threshold-$threshold.runs", "results")
        end
        acceptance_records(directory, threshold; domain)
    end
    base = first(records)
    common = sort!(collect(intersect((Set(keys(rows)) for rows in records)...)))
    isempty(common) && error("No matched fold-runs across thresholds")
    @assert length(base) == length(runs) * folds_per_run "Unexpected fold-run count"
    @assert all(Set(keys(rows)) == Set(keys(base)) for rows in records) "Incomplete threshold results"
    @assert all(count(key -> key[1] == run, common) == folds_per_run for run in runs)

    for rows in records, (key, row) in rows
        @assert (base[key].seed, base[key].split) == (row.seed, row.split) key
    end
    return records, common
end

function plot_acceptance(root=ACCEPTANCE_ROOT, baseline=ACCEPTANCE_BASELINE)
    results_root = isdir(joinpath(root, "results", "strings")) ? joinpath(root, "results") : root
    arc_root = joinpath(dirname(dirname(root)), "arc_sequence", "daic-20261124", "results", "acceptance")
    arc_baseline = joinpath(dirname(dirname(root)), "phalcon_arc_full_grammar", "daic-20261123", "results")
    arc_dataset = load_acceptance_domain(arc_root, arc_baseline, "arc", 400; runs=1:1)
    datasets = (
        load_acceptance_domain(results_root, baseline, "strings", 449),
        load_acceptance_domain(results_root, baseline, "bitvectors", 755),
        arc_dataset,
    )
    records, common = first(datasets)
    base = first(records)
    output = joinpath(root, "plots")
    mkpath(output)
    open(joinpath(output, "coverage.tsv"), "w") do io
        println(io, "domain\tthreshold\tsaved\texpected\tmatched\tmatched_test_solved\tmatched_train_solved")
        for (domain, (domain_records, domain_common)) in zip(ACCEPTANCE_TITLES, datasets)
            for (threshold, rows) in zip(THRESHOLDS, domain_records)
                values = (domain, threshold, length(rows), length(first(domain_records)), length(domain_common),
                    count(key -> rows[key].test, domain_common), count(key -> rows[key].train, domain_common))
                println(io, join(values, '\t'))
            end
        end
    end
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    data, series = acceptance_performance_data(datasets, domains)
    label(key) = key === :default ? "AT 1" : "AT $key"
    time = performance(data, series, :seconds, "Execution time (s)";
        domains, series_label=label, return_parts=true)
    enums = performance(data, series, :programs, "Programs enumerated";
        domains, series_label=label, return_parts=true)
    for accuracy_panel in enums.accuracies
        plot!(accuracy_panel; ylims=(-0.5, 6))
    end
    figure = combined_performance(time, enums;
        experiment_title="Experiment: Phalcon acceptance thresholds", domains)
    save_figure(figure, output, "combined_accuracy_comparison")
    time_figure = performance(data, series, :seconds, "Execution time (s)";
        domains, series_label=label)
    save_figure(time_figure, output, "01_execution_time")
    save_figure(performance(data, series, :programs, "Programs enumerated";
        domains, series_label=label), output, "02_program_enumerations")
    histograms = map(zip(datasets, ACCEPTANCE_TITLES)) do ((domain_records, domain_common), title)
        histogram, _ = property_count_plots(domain_records, domain_common; title)
        histogram
    end
    histogram_figure = plot(histograms...; layout=(3, 1), link=:x, size=(PAPER_WIDTH, 705))
    save_figure(histogram_figure, output, "03_properties_histogram")
    save_figure(acceptance_performance(datasets, :properties, "Properties used per fold"),
        output, "04_properties_vs_accuracy")
    save_figure(acceptance_iteration_timing(datasets), output, "05_iteration_timing")
    save_figure(property_agreement_counts(datasets), output, "06_property_agreement")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 2 || error("Usage: plot_phalcon_acceptance.jl [snapshot_dir] [baseline_dir]")
    plot_acceptance(ARGS...)
end
