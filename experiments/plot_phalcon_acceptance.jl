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
            train=result.solved_train_examples, test=result.solved_test_examples)
    end
    return records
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
    endpoints = deepcopy(time.endpoints)
    for rows in values(time.endpoints)
        empty!(rows)
    end
    combined_performance(time, deepcopy(time); experiment_title="", domains)
    for (ax, (domain, _)) in zip(time.panels, domains)
        _, xhi = xlims(ax)
        for is_test in (true, false)
            rows = filter(row -> (row[4] === :solid) == is_test, endpoints[domain])
            level = sum(row[1] for row in rows) / length(rows)
            weight = is_test ? "Helvetica Bold" : "Helvetica"
            color = is_test ? parse(RGB, "#333333") : training_color("#333333")
            annotate!(ax, xhi * 1.40, level,
                Plots.text("AT " * join(THRESHOLDS[1:3], ", ") * ",\n" *
                    join(THRESHOLDS[4:end], ", "); pointsize=7, color,
                    halign=:left, family=weight))
        end
        # Match the baseline spacing for its larger labels.
        plot!(ax; right_margin=18mm)
    end
    # Point each callout to the recorded AT 99 test accuracy at its budget.
    for (index, target_time, label_time, label_accuracy) in (
        (1, 3.0, 14.0, 40.0), (2, 10.0, 45.0, 25.0))
        records, keys = datasets[index]
        at99 = records[findfirst(==(99), THRESHOLDS)]
        run_counts = Dict(run => count(key -> key[1] == run, keys)
            for run in unique(first.(keys)))
        target_accuracy = sum(100 / (length(run_counts) * run_counts[key[1]])
            for key in keys if at99[key].test && at99[key].seconds <= target_time; init=0.0)
        ax = time.panels[index]
        plot!(ax, [label_time / 1.17, target_time], [label_accuracy + 2, target_accuracy];
            color=:black, linewidth=0.8, label=false)
        annotate!(ax, label_time, label_accuracy,
            Plots.text("AT 99"; pointsize=7, color=:black, halign=:left, family="Helvetica"))
    end
    figure = plot(time.panels...; layout=(1, length(domains)), size=(1000, 210), dpi=440)
    save_figure(figure, output, "01_execution_time")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 2 || error("Usage: plot_phalcon_acceptance.jl [snapshot_dir] [baseline_dir]")
    plot_acceptance(ARGS...)
end
