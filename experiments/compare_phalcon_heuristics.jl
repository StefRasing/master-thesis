# julia --project=. experiments/compare_phalcon_heuristics.jl [old_root new_root output_dir]
include("plot_phalcon_ablation.jl")

const ABLATION = dirname(DEFAULT_RESULTS)
const OLD_ROOT = joinpath(ABLATION, "daic-uncapped-20261112-snapshot-20261113")
const NEW_ROOT = joinpath(ABLATION, "daic-all-agreement-uncapped-20261112")
const COMPARISON_OUTPUT = joinpath(NEW_ROOT, "comparison")
const OLD_POPULATION = 25
const NEW_POPULATION = 20

function comparison_metadata(root, population)
    directory = joinpath(root, "strings", "pop-$(population).runs")
    metadata = Dict()
    for path in readdir(joinpath(directory, "results"); join=true)
        endswith(path, ".json") || continue
        row = JSON3.read(read(path, String))
        id = row.identity
        result = row.result
        config = result.effective_configuration
        @assert config.phalcon.max_number_of_properties == typemax(Int) path
        @assert isfile(joinpath(directory, "provenance", row.provenance_sha256 * ".json")) path
        key = (parse(Int, id.configuration.run), String(id.problem), Int(id.fold))
        @assert !haskey(metadata, key) path
        iterator = Dict(k => v for (k, v) in pairs(config.iterator) if k != :population_size)
        metadata[key] = (id.seed, id.repetition, result.train_test_split, config.timeout,
            config.phalcon, iterator, id.configuration.timing_protocol)
    end
    return metadata
end

function comparison_plot(old, new, field, xlabel)
    # Both variants use historical populations, so neither is default Phalcon.
    styles = performance_styles((:old, :new); default_keys=())
    labels = ("Old heuristic (population $OLD_POPULATION)", "New heuristic (population $NEW_POPULATION)")
    zero_allowed = field == :properties
    coordinate(x) = zero_allowed ? x + 1 : x
    lower, upper = extrema(coordinate(getproperty(fold, field)) for fold in [old; new])
    limits = (zero_allowed ? 1.0 : lower / 1.3, upper * 1.12)
    ax = panel("Strings"; xlabel, ylabel="Accuracy (%)", legend=false,
        xscale=:log10, xlims=limits, ylims=(0, 103), yticks=0:20:100,
        xformatter=x -> "1e$(round(Int, log10(x)))")
    if zero_allowed
        ticks = filter(x -> x + 1 <= limits[2], [0, 2, 10, 50, 200, 1000])
        plot!(ax; xformatter=:auto, xticks=(ticks .+ 1, string.(ticks)))
    end
    entries = NamedTuple[]
    for (i, (rows, (color, marker), method)) in enumerate(zip((old, new), styles, labels))
        run_counts = Dict(run => count(row -> row.run == run, rows) for run in unique(row.run for row in rows))
        endpoints = Float64[]
        for (criterion, linestyle) in ((:solved, :solid), (:training_solved, :dash))
            events = sort!([(coordinate(getproperty(fold, field)),
                100 / (length(run_counts) * run_counts[fold.run]))
                for fold in rows if getproperty(fold, criterion)])
            accuracy = cumsum(last.(events))
            final_accuracy = sum(last, events; init=0.0)
            push!(endpoints, final_accuracy)
            plot_steps!(ax, [limits[1]; first.(events); limits[2]],
                [0; accuracy; final_accuracy], color, marker, i, linestyle)
        end
        push!(entries, (; method, color, marker, test=first(endpoints), training=last(endpoints)))
    end
    sort!(entries; by=entry -> (entry.test, entry.training), rev=true)
    rows = plot(; framestyle=:none, legend=false, grid=false, ticks=nothing,
        showaxis=false, xlims=(0, 1), ylims=(0, 3), margins=1mm)
    for (i, entry) in enumerate(entries)
        y = 3 - i
        plot!(rows, [0.03, 0.13], [y, y]; color=entry.color, linewidth=1.5)
        scatter!(rows, [0.08], [y]; color=entry.color, marker=entry.marker,
            markersize=2, markerstrokecolor=entry.color, markerstrokewidth=0.65)
        annotate!(rows, 0.27, y, text(string(round(entry.test; digits=1), "%"), 7, entry.color, :right))
        annotate!(rows, 0.30, y, text("/", 7, entry.color, :center))
        annotate!(rows, 0.43, y, text(string(round(entry.training; digits=1), "%"), 7, entry.color, :right))
        annotate!(rows, 0.47, y, text(entry.method, 7, entry.color, :left))
    end
    heading = "Accuracy (%) vs. " * lowercase(xlabel)
    subtitle = "Test / training (solid / dashed) · dash = unavailable"
    return plot(ax, rows; layout=grid(2, 1; heights=[0.76, 0.24]),
        size=(PAPER_WIDTH, 300), plot_title=heading * "\n" * subtitle,
        plot_titlefontsize=8, plot_titlefontfamily="Helvetica", plot_titlevspan=0.15)
end

function compare_heuristics(old_root=OLD_ROOT, new_root=NEW_ROOT, output=COMPARISON_OUTPUT)
    old_metadata = comparison_metadata(old_root, OLD_POPULATION)
    new_metadata = comparison_metadata(new_root, NEW_POPULATION)
    @assert old_metadata == new_metadata "The compared runs must have identical fold identities, seeds, and search settings apart from population."
    keys_sorted = sort!(collect(keys(old_metadata)))
    @assert [count(key -> key[1] == run, keys_sorted) for run in 1:5] == fill(449, 5)
    @assert length(keys_sorted) == 2245
    rows(root, pop) = begin
        groups = load_problem_runs(root, "strings", pop)
        [merge(fold, (; run, properties=count(>(0), fold.agreements)))
            for (run, problem, index) in keys_sorted for fold in (groups[run, problem][index],)]
    end
    old, new = rows(old_root, OLD_POPULATION), rows(new_root, NEW_POPULATION)
    mkpath(output)
    for (field, xlabel, filename) in (
        (:seconds, "Execution time per fold (s)", "01_execution_time"),
        (:programs, "Programs enumerated per fold", "02_program_enumerations"),
        (:properties, "Properties used per fold", "03_properties_used"),
    )
        save_figure(comparison_plot(old, new, field, xlabel), output, filename)
    end
    for (name, split) in (("Test", :solved), ("Training", :training_solved))
        pairs = [(getproperty(a, split), getproperty(b, split)) for (a, b) in zip(old, new)]
        println(name, ": old=", count(first, pairs), " new=", count(last, pairs),
            " old only=", count(==((true, false)), pairs), " new only=", count(==((false, true)), pairs),
            " both=", count(==((true, true)), pairs), " neither=", count(==((false, false)), pairs))
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) in (0, 3) || error("Usage: compare_phalcon_heuristics.jl [old_root new_root output_dir]")
    compare_heuristics(ARGS...)
end
