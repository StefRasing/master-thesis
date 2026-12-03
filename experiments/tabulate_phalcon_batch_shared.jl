# julia --project=. experiments/tabulate_phalcon_batch_shared.jl [output_dir]
# Medians for Batch 5 and default Phalcon on matched held-out solves.
include("plot_phalcon_batch.jl")
using Printf: @sprintf
using Statistics: median

function tabulate_shared_medians(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    subsets = Dict(domain => shared_solves(data, domain, 5) for (domain, _) in domains)
    @assert all(!isempty(rows) for rows in values(subsets))
    mkpath(output)
    open(joinpath(output, "batch5_shared_median_tables.tex"), "w") do io
        println(io, "% Generated from matched problem, fold, and repetition records.")
        println(io, "% Medians pool matched successful fold-runs over the available repetitions.")
        println(io, "% Delta is 100 * (Batch 5 - default) / default, using unrounded medians.")
        for (field, title, unit, label) in (
            (:seconds, "Median execution time", " (s)", "time"),
            (:programs, "Median program enumerations", "", "enumerations"),
        )
            defaults = [median([getproperty(pair.default, field) for pair in subsets[domain]]) for (domain, _) in domains]
            batches = [median([getproperty(pair.batch, field) for pair in subsets[domain]]) for (domain, _) in domains]
            deltas = 100 .* (batches .- defaults) ./ defaults
            format(value) = field === :seconds ? @sprintf("%.2f", value) : isinteger(value) ? string(Int(value)) : @sprintf("%.1f", value)
            println(io, raw"\begin{table}[t]")
            println(io, raw"  \centering")
            println(io, raw"  \begin{tabular}{lrrr}")
            println(io, raw"    \toprule")
            println(io, "    Domain & ", join(last.(domains), " & "), raw" \\ ")
            println(io, raw"    \midrule")
            for (method, values) in (("Default PHALCON", defaults), ("Batch 5", batches), (raw"$\Delta$ relative to default", deltas))
                println(io, "    ", method, " & ", join((values === deltas ? [@sprintf("%+.1f", value) * raw"\%" for value in values] : format.(values)), " & "), raw" \\ ")
            end
            println(io, raw"    \bottomrule")
            println(io, raw"  \end{tabular}")
            println(io, "  \\caption{", title, unit, " on shared held-out solves. Counts are 1,279 strings, 1,026 bit-vector, and 44 ARC fold-runs. Deltas are percentages of the default median; negative values favor Batch 5.}")
            println(io, "  \\label{tab:batch5-shared-median-", label, "}")
            println(io, raw"\end{table}")
            println(io)
            println(title, " default=", defaults, " batch=", batches, " delta=", deltas)
        end
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: tabulate_phalcon_batch_shared.jl [output_dir]")
    tabulate_shared_medians(ARGS...)
end
