# julia --project=. experiments/plot_phalcon_batch.jl [snapshot_dir] [output_dir] [--bounds]
# Accuracy figures use the shared combined layout, including empty ARC placeholders.
# Experiment descriptions passed to the composer are caption metadata.
include("plot_phalcon_ablation.jl")

const BATCH_ROOT = normpath(joinpath(@__DIR__, "..", "data", "phalcon_batch", "daic-20261116"))
const BATCH_CAPS = (5, 10, 20, 40)
const BATCH_BASELINE = joinpath(dirname(DEFAULT_RESULTS), "daic-uncapped-20261112-pop100")
const BATCH_SERIES = (BATCH_CAPS..., :default)
batch_label(key) = key === :default ? "Default Phalcon" : key === :one ? "Batch 1" : "Batch $key"

function add_default!(data, baseline)
    for (domain, _) in DOMAINS
        groups = load_problem_runs(baseline, domain, 100)
        expected = data[domain, first(BATCH_CAPS)]
        @assert Set(keys(groups)) == Set(keys(expected))
        for (key, folds) in groups
            @assert Set(keys(folds)) == Set(keys(expected[key]))
            for (index, fold) in folds
                @assert fold.test_indices == expected[key][index].test_indices
            end
        end
        data[domain, :default] = groups
    end
    return data
end

function load_batch(snapshot)
    data = Dict()
    reference = Dict()
    for (domain, _) in DOMAINS, cap in BATCH_CAPS
        groups = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
        directory = joinpath(snapshot, "results", domain, "properties-$cap.runs", "results")
        for path in readdir(directory; join=true)
            endswith(path, ".json") || continue
            row = JSON3.read(read(path, String))
            id, r = row.identity, row.result
            cfg = id.configuration
            @assert cfg.algorithm == "phalcon_batch" && cfg.benchmark == domain path
            @assert cfg.iterator_options.population_size == 100 && cfg.timeout == 1800 path
            @assert r.effective_configuration.phalcon.max_number_of_properties == cap path
            @assert r.effective_configuration.phalcon.max_property_evaluations == 10_000 path
            @assert r.solved_test_examples == (r.test_examples == r.correct_test_examples) path
            key = (parse(Int, cfg.run), String(id.problem))
            folds = get!(groups, key, Dict{Int,NamedTuple}())
            @assert !haskey(folds, id.fold) path
            @assert length(r.program_synthesis_durations) <= 2 path
            @assert length(r.property_invention_durations) <= 1 path
            folds[id.fold] = (;
                solved=Bool(r.solved_test_examples), training_solved=Bool(r.solved_train_examples),
                seconds=Float64(r.execution_time), programs=Int(r.programs_enumerated),
                agreements=Int[prop[2] for prop in r.heuristic],
                property_indices=Int[prop[3] for prop in r.heuristic],
                search=Float64[x for x in r.program_synthesis_durations],
                invention=Float64[x for x in r.property_invention_durations],
                fold_count=Int(r.folds), test_indices=Tuple(id.test_indices),
            )
        end
        expected = domain == "strings" ? 449 : 755
        @assert Set(first.(keys(groups))) == Set(1:5)
        for run in 1:5
            @assert sum(length(folds) for ((rep, _), folds) in groups if rep == run) == expected
        end
        for folds in values(groups)
            @assert Set(keys(folds)) == Set(1:first(values(folds)).fold_count)
        end
        splits = Dict((run, problem, fold) => r.test_indices
            for ((run, problem), folds) in groups for (fold, r) in folds)
        if !haskey(reference, domain)
            reference[domain] = splits
        end
        @assert reference[domain] == splits
        for ((_, problem, fold), split) in splits
            @assert all(splits[run, problem, fold] == split for run in 1:5)
        end
        data[domain, cap] = groups
        passed = count(r.solved for folds in values(groups) for r in values(folds))
        println("$domain cap $cap: $passed/$(5expected) test-solved fold-runs")
    end
    return data
end

function batch_enumerations(data)
    labels = ["1–9", "10–99", "100–999", "1k–10k", "No hit"]
    panels = map(DOMAINS) do (domain, title)
        ax = panel(title; xlabel="Candidates to first 1-agreement hit",
            ylabel=domain == "strings" ? "Invention attempts" : "",
            legend=domain == "bitvectors" ? :topleft : false, legend_title="Method / batch cap",
            xticks=(1:5, labels), xrotation=25, bottom_margin=6mm)
        peak = 0
        for (i, cap) in enumerate(BATCH_SERIES)
            counts = zeros(Int, 5)
            for folds in values(data[domain, cap]), r in values(folds)
                isempty(r.invention) && continue
                if cap === :default
                    for (agreement, index) in zip(r.agreements, r.property_indices)
                        bin = agreement == 1 ? searchsortedfirst([9, 99, 999, 10_000], index) : 5
                        counts[bin] += 1
                    end
                    continue
                end
                hits = [index for (agreement, index) in zip(r.agreements, r.property_indices) if agreement == 1]
                bin = isempty(hits) ? 5 : searchsortedfirst([9, 99, 999, 10_000], minimum(hits))
                counts[bin] += 1
            end
            peak = max(peak, maximum(counts))
            bar!(ax, (1:5) .+ (i - 3) * 0.15, counts; bar_width=0.14,
                color=BAR_SHADES[i], linecolor=:black, linewidth=0.5, label=batch_label(cap))
        end
        plot!(ax; ylims=(0, 1.15peak))
        ax
    end
    plot(panels...; layout=(1, 2), size=(PAPER_WIDTH, 260))
end

function batch_timing(data)
    panels = map(DOMAINS) do (domain, title)
        ax = panel(title; ylabel=domain == "strings" ? "Mean time per fold (s)" : "",
            xticks=(1:3, ["Initial search", "Total invention", "Later search"]), xrotation=20,
            bottom_margin=6mm, legend=domain == "bitvectors" ? :topleft : false,
            legend_title="Method / batch cap")
        peak = 0.0
        for (i, cap) in enumerate(BATCH_SERIES)
            rows = [r for folds in values(data[domain, cap]) for r in values(folds)]
            # A skipped or unrecorded phase contributes zero to this all-fold mean.
            durations = [
                sum(isempty(r.search) ? 0.0 : r.search[1] for r in rows),
                sum(sum(r.invention; init=0.0) for r in rows),
                sum(sum(Iterators.drop(r.search, 1); init=0.0) for r in rows),
            ] ./ length(rows)
            peak = max(peak, maximum(durations))
            bar!(ax, (1:3) .+ (i - 3) * 0.15, durations; bar_width=0.14,
                color=BAR_SHADES[i], linecolor=:black, linewidth=0.5, label=batch_label(cap))
        end
        plot!(ax; ylims=(0, 1.15peak))
        ax
    end
    plot(panels...; layout=(1, 2), size=(PAPER_WIDTH, 260))
end

function batch_properties(data)
    panels = map(DOMAINS) do (domain, title)
        ax = panel(title; xlabel="Properties used per test-solved fold",
            ylabel=domain == "strings" ? "Solved fold-runs" : "",
            legend=domain == "bitvectors" ? :topright : false, legend_title="Method / batch cap",
            xticks=([0, 5, 10, 15, 20, 21], ["0", "5", "10", "15", "20", "21+"]))
        for (i, cap) in enumerate(BATCH_SERIES)
            counts = zeros(Int, 22)
            for folds in values(data[domain, cap]), r in values(folds)
                r.solved || continue
                counts[min(count(>(0), r.agreements), 21) + 1] += 1
            end
            edges = -0.5:1:21.5
            x = repeat(collect(edges); inner=2)[2:end-1]
            plot!(ax, x, repeat(counts; inner=2); color=COLORS[i],
                linestyle=LINE_STYLES[i], label=batch_label(cap), linewidth=1.5)
        end
        ax
    end
    plot(panels...; layout=(1, 2), size=(PAPER_WIDTH, 245))
end

function add_property_references!(figure, data; domains=DOMAINS)
    for (index, (domain, _)) in enumerate(domains)
        groups = data[domain, :default]
        runs = sort!(unique(first.(keys(groups))))
        for (limit, style, label) in ((1, :dashdot, "Default: at most 1 property"),)
            # Average fold accuracy within each repetition, then across repetitions.
            rates = map(runs) do run
                rows = [r for ((rep, _), folds) in groups if rep == run for r in values(folds)]
                100 * count(r -> r.solved && count(>(0), r.agreements) <= limit, rows) / length(rows)
            end
            level = sum(rates) / length(rates)
            hline!(figure[index], [level]; color="#777777", linestyle=style,
                linewidth=1, label=false)
            annotate!(figure[index], xlims(figure[index])[2] * 1.40, level + (domain == "arc" ? -1 : 1),
                Plots.text("<=1 property", 7, "#777777", :left))
            println("$domain $label: $level%")
        end
    end
    return figure
end

function shared_solves(data, domain, cap)
    batch, default = data[domain, cap], data[domain, :default]
    return [(; run=key[1], batch=r, default=default[key][fold])
        for (key, folds) in batch for (fold, r) in folds
        if r.solved && default[key][fold].solved]
end

function shared_method_labels!(figure)
    for subplot in figure.subplots
        annotations = subplot[:annotations]
        filter!(annotations) do annotation
            label = string(annotation[3].str)
            !(occursin("%", label) || label == "/")
        end
        for (i, annotation) in enumerate(annotations)
            if occursin("Final accuracies below graph", string(annotation[3].str))
                annotations[i] = (annotation[1], annotation[2],
                    Plots.text("Methods shown below each graph", 7, :black, :center; family="Helvetica"))
            end
        end
    end
    return figure
end

function shared_performance(data, cap, field, xlabel; return_parts=false, default_properties=nothing, domains=DOMAINS)
    matched = Dict()
    for (domain, _) in domains
        for method in (cap, :default)
            groups = Dict()
            for (key, folds) in data[domain, method]
                keep = Dict(index => r for (index, r) in folds
                    if data[domain, cap][key][index].solved &&
                        data[domain, :default][key][index].solved &&
                        (isnothing(default_properties) ||
                            count(>(0), data[domain, :default][key][index].agreements) == default_properties))
                isempty(keep) || (groups[key] = keep)
            end
            @assert !isempty(groups)
            expected_runs = Set(first.(keys(data[domain, method])))
            @assert !isnothing(default_properties) || Set(first.(keys(groups))) == expected_runs
            matched[domain, method] = groups
        end
    end
    figure = performance(matched, (cap, :default), field, xlabel;
        series_label=batch_label, domains, return_parts)
    return return_parts ? figure : shared_method_labels!(figure)
end

function save_five_property_comparison(data, output)
    time = shared_performance(data, 5, :seconds, "Execution time (s)";
        return_parts=true, default_properties=5)
    enums = shared_performance(data, 5, :programs, "Programs enumerated";
        return_parts=true, default_properties=5)
    figure = combined_performance(time, enums; domains=DOMAINS,
        experiment_title="Batch 5 versus default Phalcon using exactly five properties")
    shared_method_labels!(figure)
    # State the additional conditioning directly in this specialized comparison.
    header = figure.subplots[1]
    empty!(header[:annotations])
    annotate!(header, 0.5, 0.5, Plots.text(
        "Shared solves where default Phalcon uses exactly 5 properties",
        7, :black, :center; family="Helvetica"))
    save_figure(figure, output, "combined_shared_solves_batch5_default_exactly5_properties")
    for (domain, _) in DOMAINS
        pairs = filter(pair -> count(>(0), pair.default.agreements) == 5,
            shared_solves(data, domain, 5))
        counts = [count(pair -> pair.run == run, pairs) for run in 1:5]
        println("$domain: $(length(pairs)) matched fold-runs, per repetition $counts")
    end
end

function save_batch5_with_arc(data, output)
    root = normpath(joinpath(@__DIR__, "..", "data"))
    batch_dir = joinpath(root, "arc_sequence", "daic-20261124", "results",
        "batch", "setting-5.runs", "results")
    baseline_dir = joinpath(root, "phalcon_arc_full_grammar", "daic-20261123", "results")
    batch = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
    for path in readdir(batch_dir; join=true)
        endswith(path, ".json") || continue
        row = JSON3.read(read(path, String))
        id, r = row.identity, row.result
        cfg = id.configuration
        @assert cfg.algorithm == "phalcon_batch" && cfg.benchmark == "arc"
        @assert cfg.iterator_options.population_size == 100 && cfg.timeout == 1800
        @assert r.effective_configuration.phalcon.max_number_of_properties == 5
        @assert length(r.effective_configuration.phalcon.property_types) == 8
        key = (parse(Int, cfg.run), String(id.problem))
        folds = get!(batch, key, Dict{Int,NamedTuple}())
        @assert !haskey(folds, id.fold)
        folds[id.fold] = (; solved=Bool(r.solved_test_examples),
            training_solved=Bool(r.solved_train_examples),
            seconds=Float64(r.execution_time), programs=Int(r.programs_enumerated),
            test_indices=Tuple(id.test_indices))
    end
    baseline = load_problem_runs(baseline_dir, "arc", 100)
    @assert length(batch) == length(baseline) == 400
    @assert Set(keys(batch)) == Set(keys(baseline))
    for (key, folds) in batch
        @assert Set(keys(folds)) == Set(keys(baseline[key])) == Set([1])
        @assert folds[1].test_indices == baseline[key][1].test_indices
    end
    data["arc", 5], data["arc", :default] = batch, baseline
    domains = (DOMAINS..., ("arc", "ARC-AGI-1"))
    time = shared_performance(data, 5, :seconds, "Execution time (s)"; return_parts=true, domains)
    enums = shared_performance(data, 5, :programs, "Programs enumerated"; return_parts=true, domains)
    figure = combined_performance(time, enums; domains,
        experiment_title="Batch 5 versus default Phalcon on shared solves")
    shared_method_labels!(figure)
    save_figure(figure, output, "combined_shared_solves_batch5")
    println("ARC: $(length(shared_solves(data, "arc", 5))) shared solves, one repetition")
end

function save_shared_comparisons(data, output)
    for cap in BATCH_CAPS
        time = shared_performance(data, cap, :seconds, "Execution time (s)"; return_parts=true)
        enums = shared_performance(data, cap, :programs, "Programs enumerated"; return_parts=true)
        figure = combined_performance(time, enums;
            experiment_title="Phalcon batch $cap: performance on shared solves", domains=DOMAINS)
        shared_method_labels!(figure)
        save_figure(figure, output, "combined_shared_solves_batch$cap")
        save_figure(shared_performance(data, cap, :seconds, "Execution time per fold (s)"),
            output, "06_shared_solves_execution_time_batch$cap")
        save_figure(shared_performance(data, cap, :programs, "Programs enumerated per fold"),
            output, "07_shared_solves_program_enumerations_batch$cap")
    end
    open(joinpath(output, "shared_solves_summary.tsv"), "w") do io
        println(io, "domain\tbatch_cap\tshared_fold_runs\tbatch_faster_time\ttied_time\tbatch_fewer_programs\ttied_programs")
        for (domain, _) in DOMAINS, cap in BATCH_CAPS
            pairs = shared_solves(data, domain, cap)
            faster = count(p -> p.batch.seconds < p.default.seconds, pairs)
            time_ties = count(p -> p.batch.seconds == p.default.seconds, pairs)
            fewer = count(p -> p.batch.programs < p.default.programs, pairs)
            program_ties = count(p -> p.batch.programs == p.default.programs, pairs)
            println(io, join((domain, cap, length(pairs), faster, time_ties, fewer, program_ties), '\t'))
        end
    end
end

function add_batch_arc!(data)
    root = normpath(joinpath(@__DIR__, "..", "data"))
    baseline = load_problem_runs(joinpath(root, "phalcon_arc_full_grammar",
        "daic-20261123", "results"), "arc", 100)
    @assert length(baseline) == 400
    for cap in BATCH_CAPS
        groups = Dict{Tuple{Int,String},Dict{Int,NamedTuple}}()
        directory = joinpath(root, "arc_sequence", "daic-20261124", "results",
            "batch", "setting-$cap.runs", "results")
        for path in readdir(directory; join=true)
            endswith(path, ".json") || continue
            row = JSON3.read(read(path, String))
            id, r = row.identity, row.result
            cfg = id.configuration
            @assert cfg.algorithm == "phalcon_batch" && cfg.benchmark == "arc"
            @assert cfg.iterator_options.population_size == 100 && cfg.timeout == 1800
            @assert r.effective_configuration.phalcon.max_number_of_properties == cap
            @assert length(r.effective_configuration.phalcon.property_types) == 8
            @assert r.solved_test_examples == (r.test_examples == r.correct_test_examples)
            key = (parse(Int, cfg.run), String(id.problem))
            folds = get!(groups, key, Dict{Int,NamedTuple}())
            @assert !haskey(folds, id.fold)
            folds[id.fold] = (; solved=Bool(r.solved_test_examples),
                training_solved=Bool(r.solved_train_examples),
                seconds=Float64(r.execution_time), programs=Int(r.programs_enumerated),
                agreements=Int[prop == "failed" ? 0 : prop[2] for prop in r.heuristic],
                test_indices=Tuple(id.test_indices))
        end
        @assert Set(keys(groups)) == Set(keys(baseline))
        @assert Set(first.(keys(groups))) == Set([1])
        for (key, folds) in groups
            @assert Set(keys(folds)) == Set(keys(baseline[key])) == Set([1])
            @assert folds[1].test_indices == baseline[key][1].test_indices
        end
        data["arc", cap] = groups
        println("ARC batch $cap: ", count(f[1].solved for f in values(groups)), "/400 test solved")
    end
    data["arc", :default] = baseline
    return data
end

function extract_batch_one!(data, domains, output)
    records = NamedTuple[]
    for (domain, _) in domains
        groups = Dict()
        for (key, folds) in data[domain, :default]
            derived = Dict()
            for (index, row) in folds
                used = count(>(0), row.agreements)
                result = merge(row, (; solved=row.solved && used <= 1,
                    training_solved=row.training_solved && used <= 1))
                derived[index] = result
                push!(records, (; domain, run=key[1], problem=key[2], fold=index,
                    test_indices=row.test_indices, properties_used=used,
                    execution_time=row.seconds, programs_enumerated=row.programs,
                    solved_test_examples=result.solved,
                    solved_train_examples=result.training_solved))
            end
            groups[key] = derived
        end
        data[domain, :one] = groups
        println("$domain Batch 1: ", count(r.solved for f in values(groups) for r in values(f)),
            " test solves")
    end
    open(joinpath(output, "batch1_from_default.json"), "w") do io
        JSON3.write(io, (; source="Default Phalcon, population 100",
            criterion="Solved and properties_used <= 1", records))
    end
end

function save_batch_accuracy(data, output; show_bounds=false)
    add_batch_arc!(data)
    domains = (DOMAINS..., ("arc", "ARC-AGI-1"))
    extract_batch_one!(data, domains, output)
    time = performance(data, (BATCH_SERIES..., :one), :seconds, "Execution time (s)";
        series_label=batch_label, domains=domains, show_bounds, return_parts=true)
    # Keep the shared axes, but supply grouped method labels without accuracy values.
    endpoints = deepcopy(time.endpoints)
    for rows in values(time.endpoints)
        empty!(rows)
    end
    combined_performance(time, deepcopy(time);
        experiment_title="Phalcon batch: property batch size comparison", domains)
    for (ax, (domain, _)) in zip(time.panels, domains)
        xlo, xhi = xlims(ax)
        for is_test in (true, false)
            rows = filter(row -> (row[4] === :solid) == is_test, endpoints[domain])
            batches = filter(row -> row[5] in ("Batch 5", "Batch 10", "Batch 20", "Batch 40"), rows)
            default = only(filter(row -> row[5] == "Default Phalcon", rows))
            one = only(filter(row -> row[5] == "Batch 1", rows))
            weight = is_test ? "Helvetica Bold" : "Helvetica"
            batch_level = sum(row[1] for row in batches) / length(batches)
            default_test = only(filter(row -> row[4] === :solid &&
                row[5] == "Default Phalcon", endpoints[domain]))[1]
            if !is_test && abs(batch_level - default_test) < 5
                batch_level = default_test + 6
            end
            for (label, level, color) in (
                ("Batch 5-40", batch_level, "#333333"),
                ("Default Phalcon", default[1], default[2]),
            )
                label_color = is_test ? parse(RGB, color) : training_color(color)
                annotate!(ax, xhi * 1.40, level,
                    Plots.text(label; pointsize=7, color=label_color, halign=:left, family=weight))
            end
            if is_test
                annotate!(ax, xhi * 1.40, max(3.0, one[1] - 4),
                    Plots.text("Batch 1"; pointsize=7, color=parse(RGB, one[2]),
                        halign=:left, family="Helvetica Bold"))
            end
        end
    end
    plot!(last(time.panels); right_margin=23mm)
    figure = plot(time.panels...; layout=(1, 3), size=(1000, 210), dpi=440)
    save_figure(figure, output, "combined_accuracy_comparison")
end

function plot_batch(snapshot=BATCH_ROOT, output=joinpath(snapshot, "plots"); show_bounds=false, baseline=BATCH_BASELINE)
    data = add_default!(load_batch(snapshot), baseline)
    mkpath(output)
    save_batch_accuracy(data, output; show_bounds)
    for (field, label, name) in (
        (:seconds, "Execution time per fold (s)", "01_execution_time"),
        (:programs, "Programs enumerated per fold", "02_program_enumerations"),
    )
        figure = performance(data, BATCH_SERIES, field, label; show_bounds,
            series_label=batch_label, legend_title="Method / batch cap / split")
        add_property_references!(figure, data)
        save_figure(figure, output, name)
    end
    save_figure(batch_enumerations(data), output, "03_property_enumerations")
    save_figure(batch_timing(data), output, "04_phase_timing")
    save_figure(batch_properties(data), output, "05_properties_used")
    save_shared_comparisons(data, output)
    save_five_property_comparison(data, output)
    save_batch5_with_arc(data, output)
end

if abspath(PROGRAM_FILE) == @__FILE__
    paths = filter(!=("--bounds"), ARGS)
    length(paths) <= 2 || error("Usage: plot_phalcon_batch.jl [snapshot_dir] [output_dir] [--bounds]")
    plot_batch(paths...; show_bounds="--bounds" in ARGS)
end
