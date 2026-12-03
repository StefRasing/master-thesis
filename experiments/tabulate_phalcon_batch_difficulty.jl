# julia --project=. experiments/tabulate_phalcon_batch_difficulty.jl [output_dir]
# Shared folds solved in every repetition, including zero-property solves.
include("plot_phalcon_batch_per_problem_fold.jl")
using Statistics: std

function tabulate_batch_difficulty(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    summaries = NamedTuple[]
    for (domain, title) in domains
        default_keys, runs = fully_solved_property_folds(data, domain, :default; require_properties=false)
        batch_keys, batch_runs = fully_solved_property_folds(data, domain, 5; require_properties=false)
        @assert runs == batch_runs
        shared = sort!(collect(intersect(Set(default_keys), Set(batch_keys))))
        @assert !isempty(shared)
        bins = Dict{Int,Vector{Tuple{String,Int}}}()
        for key in shared
            difficulty = default_difficulty(data, domain, key)
            @assert !isnothing(difficulty) && difficulty >= 0
            push!(get!(bins, floor(Int, difficulty), Tuple{String,Int}[]), key)
        end
        @assert sum(length, values(bins)) == length(shared)
        for lower in sort!(collect(keys(bins))), field in (:seconds, :programs)
            folds = bins[lower]
            default = mean(mean(fold_samples(data, domain, :default, key, runs, field)) for key in folds)
            batch = mean(mean(fold_samples(data, domain, 5, key, runs, field)) for key in folds)
            @assert default > 0
            delta = 100 * (batch - default) / default
            fold_changes = [100 * (mean(fold_samples(data, domain, 5, key, runs, field)) -
                mean(fold_samples(data, domain, :default, key, runs, field))) /
                mean(fold_samples(data, domain, :default, key, runs, field)) for key in folds]
            @assert all(isfinite, fold_changes)
            mean_delta_percent = mean(fold_changes)
            # Sample standard deviation is undefined for a single fold; omit its error bar.
            std_delta_percent = length(folds) > 1 ? std(fold_changes) : nothing
            row = (; domain, title, metric=string(field), lower, upper=lower + 1,
                folds=length(folds), repetitions=length(runs), default, batch, delta_percent=delta, mean_delta_percent, std_delta_percent, fold_changes)
            push!(summaries, row)
            println(JSON3.write(row))
        end
    end
    mkpath(output)
    open(joinpath(output, "batch5_shared_difficulty_tables.json"), "w") do io
        JSON3.pretty(io, Dict(
            "difficulty" => "Mean properties used by default Phalcon across repetitions",
            "bins" => "Left closed, right open: [0,1), [1,2), [2,3), etc.; empty bins omitted",
            "cohort" => "Both methods solve in every repetition, including zero-property solves",
            "aggregation" => "Mean across repetitions within a fold, then equal-weight mean across folds in each bin",
            "delta" => "100 * (Batch 5 - default) / default",
            "mean_delta_percent" => "Equal-weight mean of per-fold percentage changes, after averaging repetitions within each method and fold",
            "std_delta_percent" => "Sample standard deviation across per-fold percentage changes; null for a single fold",
            "rows" => summaries))
    end
    open(joinpath(output, "batch5_shared_difficulty_tables.tex"), "w") do io
        println(io, "% Bins include the lower bound and exclude the upper bound. Empty bins omitted.")
        for (field, title, units) in (("seconds", "Execution time", " (s)"),
                ("programs", "Program enumerations", ""))
            println(io, raw"\begin{table*}[t]")
            println(io, raw"  \centering")
            println(io, raw"  \begin{tabular}{lrrr}")
            println(io, raw"    \toprule")
            println(io, raw"    Problem difficulty & Default PHALCON & Batch 5 & $\Delta$ (\%) \\ ")
            for (domain, heading) in domains
                println(io, raw"    \midrule")
                println(io, "    \\multicolumn{4}{l}{", heading, raw"} \\ ")
                for row in summaries
                    row.domain == domain && row.metric == field || continue
                    format(value) = field == "seconds" ? @sprintf("%.2f", value) : @sprintf("%.1f", value)
                    println(io, "    ", row.lower, "--", row.upper, " & ", format(row.default), " & ",
                        format(row.batch), " & ", @sprintf("%+.1f", row.delta_percent), raw" \\ ")
                end
            end
            println(io, raw"    \bottomrule")
            println(io, raw"  \end{tabular}")
            println(io, "  \\caption{", title, units,
                " by problem difficulty on shared solved folds. Values average repetitions within each fold and then folds within each bin. Bins include their lower bound and exclude their upper bound. Percentage change is relative to default PHALCON; negative values favor Batch 5.}")
            println(io, "  \\label{tab:batch5-difficulty-", field, "}")
            println(io, raw"\end{table*}")
            println(io)
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: tabulate_phalcon_batch_difficulty.jl [output_dir]")
    tabulate_batch_difficulty(ARGS...)
end
