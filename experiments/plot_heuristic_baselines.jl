# julia --project=. experiments/plot_heuristic_baselines.jl [--first-attempt] [baseline_root phalcon_root output_dir]
include("plot_phalcon_ablation.jl")

const BASELINE_ROOT = joinpath(dirname(dirname(DEFAULT_RESULTS)), "heuristic_pop100", "daic-20261114")
const PHALCON_ROOT = joinpath(dirname(DEFAULT_RESULTS), "daic-uncapped-20261112-pop100")
const METHODS = (("heuristic", "Informed"), ("heuristic_naive", "Naive"),
    ("phalcon", "Phalcon"))
const CROSSBEAM_STRINGS = joinpath(BASELINE_ROOT, "crossbeam_strings.json")
const BUSTLE_ENUMERATIONS = [1, 700, 4100, 11_000, 31_000, 250_000, 9_000_000]
const BUSTLE_SOLVED = [0, 10, 20, 30, 40, 70, 80]
# Match the normalization in the earlier thesis figure (Fig. 6.1).
const BUSTLE_TASKS = 90

function string_training_overlays(crossbeam, field)
    costs = [getproperty(row, field) for row in crossbeam]
    @assert !isempty(costs) && all(cost -> isfinite(cost) && cost > 0, costs)
    hits = sort!(costs[map(row -> row.solved, crossbeam)])
    budgets = sort!(unique([hits; maximum(costs)]))
    curves = [(; label="CrossBeam", budgets, estimated=false,
        percentages=100 .* searchsortedlast.(Ref(hits), budgets) ./ length(costs))]
    if field === :programs
        push!(curves, (; label="BUSTLE (est.)", budgets=BUSTLE_ENUMERATIONS, estimated=true,
            percentages=100 .* BUSTLE_SOLVED ./ BUSTLE_TASKS))
    end
    return curves
end

const FOLDS_PER_RUN = Dict("strings" => 449, "bitvectors" => 755, "arc" => 400)

function load_baseline_comparison(root, domain, algorithm; first_attempt=false)
    directories = algorithm == "phalcon" ? [joinpath(root, domain, "pop-100.runs")] :
        [joinpath(root, algorithm, domain, "run-$(run).runs") for run in 1:5]
    if domain == "arc"
        data_root = dirname(dirname(DEFAULT_RESULTS))
        directories = algorithm == "phalcon" ?
            [joinpath(data_root, "phalcon_arc_full_grammar", "daic-20261123", "results", "arc", "pop-100.runs")] :
            [joinpath(data_root, "heuristic_arc", "daic-20261120", "results", "$(algorithm)_arc_1.runs")]
    end
    rows = Dict{Tuple{Int,String,Int},NamedTuple}()
    for directory in directories, path in readdir(joinpath(directory, "results"); join=true)
        endswith(path, ".json") || continue
        record = JSON3.read(read(path, String))
        id, result = record.identity, record.result
        config = id.configuration
        @assert (config.algorithm, config.benchmark, config.iterator_options.population_size) ==
            (algorithm, domain, 100) path
        @assert (config.timeout, config.timing_protocol, id.repetition) == (1800, "warmed_v1", 1) path
        @assert result.solved_test_examples ==
            (result.correct_test_examples == result.test_examples) path
        key = (parse(Int, config.run), String(id.problem), Int(id.fold))
        @assert !haskey(rows, key) path
        effective = result.effective_configuration
        if !isnothing(effective)
            @assert effective.timeout == 1800 && effective.iterator.population_size == 100 path
        end
        split = (Tuple(result.train_test_split[1]), Tuple(id.test_indices))
        # A later attempt's cumulative costs cannot locate a first-attempt event.
        usable = !first_attempt || result.attempts == 1
        rows[key] = (; split, seed=id.seed, supported=!isnothing(effective),
            solved=usable && result.solved_test_examples,
            training_solved=usable && result.solved_train_examples,
            seconds=usable ? Float64(result.execution_time) : missing,
            programs=usable ? Int(result.programs_enumerated) : missing)
    end
    @assert Set(first.(keys(rows))) == (domain == "arc" ? Set([1]) : Set(1:5)) (domain, algorithm)
    @assert domain == "arc" ? length(rows) == 400 :
        all(run -> count(key -> first(key) == run, keys(rows)) == FOLDS_PER_RUN[domain], 1:5)
    return rows
end

function plot_baselines(baseline_root=BASELINE_ROOT, phalcon_root=PHALCON_ROOT,
    output=nothing; first_attempt=false)
    output = something(output, joinpath(baseline_root,
        first_attempt ? "comparison_first_attempt" : "comparison"))
    domains = first_attempt ? (last(DOMAINS),) : (DOMAINS..., ("arc", "ARC-AGI-1"))
    methods = first_attempt ? (METHODS[1], ("heuristic_naive", "Naive (1st)"), METHODS[3]) : METHODS
    data = Dict()
    for (domain, _) in domains
        reference = nothing
        arc_rows = domain == "arc" ? Dict(algorithm => load_baseline_comparison(
            baseline_root, domain, algorithm) for (algorithm, _) in methods) : nothing
        common = domain == "arc" ? intersect([Set(keys(rows)) for rows in values(arc_rows)]...) : nothing
        domain == "arc" && println("ARC comparison uses $(length(common))/400 tasks shared by all methods.")
        for (algorithm, label) in methods
            root = algorithm == "phalcon" ? phalcon_root : baseline_root
            rows = load_baseline_comparison(root, domain, algorithm;
                first_attempt=first_attempt && algorithm == "heuristic_naive")
            if domain == "arc"
                filter!(pair -> first(pair) in common, rows)
            end
            splits = Dict(key => (row.split, row.seed) for (key, row) in rows)
            if isnothing(reference)
                reference = splits
            end
            @assert reference == splits "Mismatched folds or seeds for $(domain) / $(algorithm)"
            groups = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
            for ((run, problem, fold), row) in rows
                get!(groups, (run, problem), Dict{Int,NamedTuple}())[fold] = row
            end
            data[domain, algorithm] = groups
            println("$(domain) / $(label): $(count(row -> row.solved, values(rows)))/$(length(rows)) solved, ",
                "$(count(row -> !row.supported, values(rows))) unsupported")
        end
    end
    crossbeam = first_attempt ? [] : [
        (; seconds=Float64(row.execution_time), programs=Int(row.programs_enumerated), solved=Bool(row.solved))
        for row in JSON3.read(read(CROSSBEAM_STRINGS, String))
    ]
    mkpath(output)
    labels = Dict(methods)
    series = first.(methods)
    comparison_parts = Dict()
    for (field, xlabel, filename) in (
        (:seconds, "Execution time per fold (s)", "01_execution_time"),
        (:programs, "Programs enumerated per fold", "02_program_enumerations"),
    )
        training_overlays = first_attempt ? () : string_training_overlays(crossbeam, field)
        label = first_attempt ? xlabel : replace(xlabel, " per fold" => "")
        figure = performance(data, series, field, label; show_bounds=false, domains, training_overlays,
            series_label=method -> labels[method], legend_title="Method / split",
            arc_placeholder=!first_attempt)
        save_figure(figure, output, filename)
        if !first_attempt
            comparison_parts[field] = performance(data, series, field, label; show_bounds=false,
                domains, training_overlays, series_label=method -> labels[method],
                arc_placeholder=true, return_parts=true)
        end
    end
    if !first_attempt
        combined = combined_performance(comparison_parts[:seconds], comparison_parts[:programs];
            experiment_title="Experiment 1: Comparing Phalcon to baselines", domains)
        save_figure(combined, output, "03_baseline_comparison")
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    first_attempt = "--first-attempt" in ARGS
    paths = filter(!=("--first-attempt"), ARGS)
    length(paths) in (0, 3) ||
        error("Usage: plot_heuristic_baselines.jl [--first-attempt] [baseline_root phalcon_root output_dir]")
    plot_baselines(paths...; first_attempt)
end
