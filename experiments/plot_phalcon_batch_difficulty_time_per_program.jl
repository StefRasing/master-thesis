# julia --project=. experiments/plot_phalcon_batch_difficulty_time_per_program.jl [output_dir]
# Mean of per-run execution_time/programs, averaged within fold then across folds.
include("plot_phalcon_batch_per_problem_fold.jl")

function plot_difficulty_time_per_program(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    summaries = NamedTuple[]
    for (domain, title) in domains
        default_keys, runs = fully_solved_property_folds(data, domain, :default)
        batch_keys, batch_runs = fully_solved_property_folds(data, domain, 5)
        @assert runs == batch_runs
        shared = sort!(collect(intersect(Set(default_keys), Set(batch_keys))))
        bins = Dict{Int,Vector{Tuple{String,Int}}}()
        for key in shared
            difficulty = default_difficulty(data, domain, key)
            @assert !isnothing(difficulty) && difficulty >= 1
            push!(get!(bins, floor(Int, difficulty), Tuple{String,Int}[]), key)
        end
        for lower in sort!(collect(keys(bins)))
            values = map((:default, 5)) do method
                mean(bins[lower]) do (problem, fold)
                    mean(runs) do run
                        record = data[domain, method][run, problem][fold]
                        @assert record.programs > 0
                        record.seconds / record.programs
                    end
                end
            end
            default, batch = values
            delta = 100 * (batch - default) / default
            row = (; domain, title, lower, upper=lower + 1, folds=length(bins[lower]),
                default_seconds_per_program=default, batch_seconds_per_program=batch,
                delta_percent=delta)
            push!(summaries, row)
            println(JSON3.write(row))
        end
    end
    mkpath(output)
    open(joinpath(output, "batch5_shared_difficulty_time_per_program.json"), "w") do io
        JSON3.pretty(io, Dict(
            "metric" => "total execution time / programs enumerated, including property invention and setup overhead",
            "aggregation" => "Mean of per-run ratios within each problem-fold, then equal-fold mean within difficulty bin",
            "cohort" => "Both methods solve with properties in every repetition",
            "difficulty" => "Mean number of properties used by default Phalcon",
            "bins" => "Lower bound inclusive, upper bound exclusive",
            "delta" => "100 * (Batch 5 - default) / default",
            "rows" => summaries))
    end
    deltas = [row.delta_percent for row in summaries]
    upper = max(50, 50 * ceil(Int, 1.10maximum(deltas) / 50))
    lower = min(0, 50 * floor(Int, 1.10minimum(deltas) / 50))
    ax = panel("Average time per program enumeration";
        xlabel="", ylabel="Change relative to default (%)",
        xticks=(1:5, fill("", 5)), xlims=(0.5, 5.5),
        ylims=(lower, upper), yformatter=y -> "$(round(Int, y))%",
        legend=false, tickfontsize=7, guidefontsize=8, titlefontsize=9,
        left_margin=5mm, right_margin=3mm, bottom_margin=4mm)
    hline!(ax, [0]; color="#777777", linewidth=0.8, label=false)
    for (i, ((domain, _), color)) in enumerate(zip(domains, COLORS))
        selected = filter(row -> row.domain == domain, summaries)
        bar!(ax, [row.lower + (i - 2) * 0.22 for row in selected],
            [row.delta_percent for row in selected]; bar_width=0.20,
            color, linealpha=0, label=false)
    end
    peak = maximum(row.folds for row in summaries)
    count_panel = panel(""; xlabel="Problem difficulty (mean default properties)",
        ylabel="Problem-folds",
        xticks=(1:5, ["1–2", "2–3", "3–4", "4–5", "5–6"]), xlims=(0.5, 5.5),
        ylims=(0, 1.18peak), yticks=0:10:40, legend=false,
        tickfontsize=7, guidefontsize=8,
        left_margin=5mm, right_margin=3mm, bottom_margin=4mm, top_margin=0mm)
    for (i, ((domain, _), color)) in enumerate(zip(domains, COLORS))
        selected = sort(filter(row -> row.domain == domain, summaries); by=row -> row.lower)
        positions = [row.lower + (i - 2) * 0.22 for row in selected]
        counts = [row.folds for row in selected]
        bar!(count_panel, positions, counts; bar_width=0.20,
            color, linealpha=0, label=false)
        for (x, count) in zip(positions, counts)
            annotate!(count_panel, x, count + 0.035peak,
                Plots.text(string(count), 7, color, :center; family="Helvetica"))
        end
    end
    key = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    for ((_, title), color, x) in zip(domains, COLORS, (0.18, 0.42, 0.69))
        scatter!(key, [x], [0.75]; color, marker=:rect, markersize=4, markerstrokewidth=0, label=false)
        annotate!(key, x + 0.025, 0.75, Plots.text(title, 7, color, :left; family="Helvetica"))
    end
    annotate!(key, 0.5, 0.18, Plots.text(
        "Total time includes property invention · negative values favor Batch 5",
        7, :black, :center; family="Helvetica"))
    save_figure(plot(ax, count_panel, key; layout=grid(3, 1; heights=[0.54, 0.28, 0.18]),
        size=(680, 420), dpi=440), output, "batch5_shared_difficulty_time_per_program")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_batch_difficulty_time_per_program.jl [output_dir]")
    plot_difficulty_time_per_program(ARGS...)
end
