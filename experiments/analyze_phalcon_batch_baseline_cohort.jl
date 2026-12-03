# julia --project=. experiments/analyze_phalcon_batch_baseline_cohort.jl [output_dir]
# Hold out default repetition 1 for cohort selection; evaluate repetitions 2–5.
include("plot_phalcon_batch_shared_distributions.jl")
using Random: Xoshiro, rand
using Statistics: mean, median, quantile

function budget_result(record, budget)
    success = record.solved && record.seconds <= budget
    return (; success, time=success ? record.seconds : budget, programs=record.programs)
end

function baseline_cohort(data, domain; budget=1800.0, selection_run=1)
    default, batch = data[domain, :default], data[domain, 5]
    available = sort!(unique(first.(keys(default))))
    evaluation_runs = filter(!=(selection_run), available)
    independent = !isempty(evaluation_runs)
    # ARC has a single run. Keep its descriptive analysis explicitly separate.
    independent || (evaluation_runs = [selection_run])
    cohort = sort!([(problem, index) for ((run, problem), folds) in default
        if run == selection_run for (index, fold) in folds
        if budget_result(fold, budget).success])
    @assert !isempty(cohort)
    observations = NamedTuple[]
    trials = NamedTuple[]
    for (problem, index) in cohort
        selection = default[selection_run, problem][index]
        paired = map(evaluation_runs) do run
            old = default[run, problem][index]
            new = batch[run, problem][index]
            @assert old.test_indices == new.test_indices == selection.test_indices
            old_budget, new_budget = budget_result(old, budget), budget_result(new, budget)
            row = (; problem, fold=index, run,
                old_success=old_budget.success, new_success=new_budget.success,
                old_time=old_budget.time, new_time=new_budget.time,
                saved=old_budget.time - new_budget.time,
                old_programs=old_budget.programs, new_programs=new_budget.programs)
            push!(trials, row)
            row
        end
        old_time = mean(row.old_time for row in paired)
        new_time = mean(row.new_time for row in paired)
        failures = count(row -> !row.new_success, paired)
        push!(observations, (; problem, fold=index, old_time, new_time,
            saved=old_time - new_time,
            old_failures=count(row -> !row.old_success, paired), new_failures=failures,
            outcome=failures > 0 ? "new_failed_at_least_once" :
                new_time < old_time ? "new_faster" : new_time > old_time ? "new_slower" : "tie"))
    end
    return (; independent, selection_run, evaluation_runs, observations, trials)
end

function clustered_mean_ci(rows; samples=10_000, seed=20261130)
    # Each fold has equal weight. Resample parent problems to preserve fold dependence.
    problems = sort!(unique(row.problem for row in rows))
    sums = [sum(row.saved for row in rows if row.problem == problem) for problem in problems]
    counts = [count(row -> row.problem == problem, rows) for problem in problems]
    rng = Xoshiro(seed)
    draws = Vector{Float64}(undef, samples)
    for sample in eachindex(draws)
        total, sample_count = 0.0, 0
        for _ in problems
            index = rand(rng, eachindex(problems))
            total += sums[index]
            sample_count += counts[index]
        end
        draws[sample] = total / sample_count
    end
    return quantile(draws, [0.025, 0.975])
end

function cohort_summary(analysis, domain; budget=1800.0)
    rows, trials = analysis.observations, analysis.trials
    shared = filter(row -> row.old_success && row.new_success, trials)
    per_fold_speedups = Float64[]
    per_fold_program_ratios = Float64[]
    for row in rows
        pairs = filter(pair -> pair.problem == row.problem && pair.fold == row.fold, shared)
        isempty(pairs) && continue
        push!(per_fold_speedups, mean(pair.old_time for pair in pairs) / mean(pair.new_time for pair in pairs))
        push!(per_fold_program_ratios, mean(pair.old_programs for pair in pairs) / mean(pair.new_programs for pair in pairs))
    end
    return Dict(
        "domain" => domain, "budget_seconds" => budget,
        "correctness" => "all held-out examples pass",
        "independent_selection_and_measurement" => analysis.independent,
        "selection_run" => analysis.selection_run, "evaluation_runs" => analysis.evaluation_runs,
        "cohort_problem_folds" => length(rows),
        "parent_problems" => length(unique(row.problem for row in rows)),
        "mean_seconds_saved" => mean(row.saved for row in rows),
        "mean_seconds_saved_95pct_cluster_bootstrap_ci" =>
            analysis.independent ? clustered_mean_ci(rows) : nothing,
        "old_mean_budgeted_seconds" => mean(row.old_time for row in rows),
        "new_mean_budgeted_seconds" => mean(row.new_time for row in rows),
        "folds_new_faster_with_no_new_failures" => count(row -> row.outcome == "new_faster", rows),
        "folds_new_slower_with_no_new_failures" => count(row -> row.outcome == "new_slower", rows),
        "folds_tied_with_no_new_failures" => count(row -> row.outcome == "tie", rows),
        "folds_new_failed_at_least_once" => count(row -> row.new_failures > 0, rows),
        "evaluation_pairs" => length(trials),
        "new_failed_pairs" => count(row -> !row.new_success, trials),
        "old_failed_pairs" => count(row -> !row.old_success, trials),
        "new_faster_successful_pairs" => count(row -> row.new_success && row.new_time < row.old_time, trials),
        "new_slower_successful_pairs" => count(row -> row.new_success && row.new_time > row.old_time, trials),
        "new_tied_successful_pairs" => count(row -> row.new_success && row.new_time == row.old_time, trials),
        "shared_success_pairs" => length(shared),
        "shared_success_problem_folds" => length(per_fold_speedups),
        "median_per_fold_shared_success_speedup" => isempty(per_fold_speedups) ? nothing : median(per_fold_speedups),
        "median_per_fold_shared_success_program_ratio" => isempty(per_fold_program_ratios) ? nothing : median(per_fold_program_ratios),
    )
end

function cohort_figure(analyses, summaries; budget=1800.0)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    styles = performance_styles((:default, 5))
    panels = Plots.Plot[]
    for (domain, title) in domains
        rows = analyses[domain].observations
        ordered = sort(rows; by=row -> (row.old_time, row.problem, row.fold))
        heading = analyses[domain].independent ? title : "$title · same-run selection"
        ax = panel(heading; xticks=false, xlims=(0.5, length(rows) + 0.5),
            xlabel="Baseline-solvable problem-fold", ylabel=domain == "strings" ? "Mean time saved (s)" : "",
            ylims=(-budget, budget), yticks=-1800:600:1800, legend=false,
            tickfontsize=7, titlefontsize=8, guidefontsize=8,
            left_margin=4mm, right_margin=1mm, bottom_margin=4mm)
        hline!(ax, [0]; color=:gray, linewidth=0.6, label=false)
        scatter!(ax, eachindex(ordered), [row.saved for row in ordered];
            color=COLORS[1], markersize=2, markeralpha=0.45, markerstrokewidth=0, label=false)
        summary = summaries[domain]
        hline!(ax, [summary["mean_seconds_saved"]]; color=PHALCON_COLOR, linewidth=1.1, label=false)
        ci = summary["mean_seconds_saved_95pct_cluster_bootstrap_ci"]
        if !isnothing(ci)
            hspan!(ax, ci; color=PHALCON_COLOR, fillalpha=0.12, linealpha=0, label=false)
        end
        push!(panels, ax)
    end
    for (domain, title) in domains
        analysis = analyses[domain]
        rows = analysis.observations
        counts = [count(row -> row.outcome == category, rows)
            for category in ("new_faster", "new_slower", "new_failed_at_least_once", "tie")]
        ax = panel(""); plot!(ax; xticks=(1:4, ["Faster", "Slower", "Failed", "Tied"]),
            xrotation=25, ylabel=domain == "strings" ? "Problem-folds (%)" : "",
            ylims=(0, 100), yticks=0:25:100, legend=false,
            tickfontsize=7, guidefontsize=8, left_margin=4mm, right_margin=1mm, bottom_margin=5mm)
        bar!(ax, 1:4, 100 .* counts ./ length(rows); color=COLORS[1], linealpha=0, label=false)
        push!(panels, ax)
    end
    footer = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    annotate!(footer, 0.5, 0.75, Plots.text(
        "Default − Batch 5 · failures charged 1800s · line = mean · shading = 95% problem-cluster bootstrap CI",
        6, :black, :center; family="Helvetica"))
    annotate!(footer, 0.5, 0.25, Plots.text(
        "Faster/slower require Batch 5 success in every measured repetition; failed = at least one failure",
        6, :black, :center; family="Helvetica"))
    layout = grid(3, 1; heights=[0.48, 0.37, 0.15])
    layout[1, 1] = grid(1, 3)
    layout[2, 1] = grid(1, 3)
    return plot(panels..., footer; layout, size=(850, 440), dpi=440)
end

function analyze_baseline_cohort(output=joinpath(BATCH_ROOT, "baseline_cohort_analysis"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    domains = ("strings", "bitvectors", "arc")
    analyses = Dict(domain => baseline_cohort(data, domain) for domain in domains)
    summaries = Dict(domain => cohort_summary(analyses[domain], domain) for domain in domains)
    metadata = Dict(
        "protocol" => "Run 1 selects baseline held-out solves by 1800s; runs 2–5 measure both methods. ARC is descriptive same-run selection.",
        "failure_rule" => "Any failure to pass all held-out examples within the deadline is charged 1800s, including early unsuccessful termination.",
        "aggregation" => "Average paired saved seconds over repetitions within each problem-fold, then average equally over selected folds.",
        "bootstrap" => "10000 resamples of original benchmark problems with all selected folds retained; percentile 95% CI; fixed seed 20261130.",
        "shared_success_ratio" => "Per fold, ratio of mean old/new costs among paired successful repetitions, then median across eligible folds.",
        "program_evaluations" => "Shared-success ratios only. Failures have no common enumeration budget, so no artificial enumeration penalty is assigned.",
        "limitations" => ["ARC lacks independent evaluation repetitions.",
            "Recorded wall times are used; identical hardware and resource contention were not verified.",
            "Pairing uses problem, fold and run ID. Cross-method RNG seeds need not match.",
            "Correctness is checked on held-out examples for the returned program; no search continues after held-out failure."],
        "summaries" => summaries,
        "per_fold" => Dict(domain => analyses[domain].observations for domain in domains),
        "per_run" => Dict(domain => analyses[domain].trials for domain in domains),
    )
    mkpath(output)
    open(joinpath(output, "paired_baseline_cohort.json"), "w") do io
        JSON3.pretty(io, metadata)
    end
    save_figure(cohort_figure(analyses, summaries), output, "paired_baseline_cohort")
    open(joinpath(output, "summary.txt"), "w") do io
        println(io, metadata["protocol"])
        println(io, metadata["aggregation"])
        for domain in domains
            s = summaries[domain]
            println(io, "\n", domain, ": ", s["cohort_problem_folds"], " folds / ", s["parent_problems"], " original problems")
            println(io, "Mean seconds saved = ", s["mean_seconds_saved"], "; 95% CI = ", s["mean_seconds_saved_95pct_cluster_bootstrap_ci"])
            println(io, "New failed pairs = ", s["new_failed_pairs"], "/", s["evaluation_pairs"],
                "; baseline failed pairs = ", s["old_failed_pairs"])
            println(io, "Median per-fold shared-success speedup = ", s["median_per_fold_shared_success_speedup"],
                " on ", s["shared_success_problem_folds"], " folds / ", s["shared_success_pairs"], " paired successes")
            println(io, "Median per-fold shared-success program ratio = ", s["median_per_fold_shared_success_program_ratio"])
        end
    end
    println(read(joinpath(output, "summary.txt"), String))
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: analyze_phalcon_batch_baseline_cohort.jl [output_dir]")
    analyze_baseline_cohort(ARGS...)
end
