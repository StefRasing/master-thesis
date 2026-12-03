# julia --project=. experiments/plot_phalcon_batch_difficulty_counts.jl [output_dir]
# Count problem-folds in the same difficulty bins as the shared-solve comparisons.
include("plot_phalcon_ablation.jl")

function plot_difficulty_counts(output=joinpath(dirname(DEFAULT_RESULTS), "..",
        "phalcon_batch", "daic-20261116", "plots"))
    rows = JSON3.read(read(joinpath(output, "batch5_shared_difficulty_tables.json"), String)).rows
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    # Time and enumeration rows describe the same cohort. Count it once.
    counts = filter(row -> row.metric == "seconds", rows)
    max_bin = maximum(row.lower for row in counts)
    peak = maximum(row.folds for row in counts)
    ax = panel("Problem-folds by difficulty";
        xlabel="Problem difficulty (mean default properties)", ylabel="Number of problem-folds",
        xticks=(1:max_bin, ["$(i)–$(i+1)" for i in 1:max_bin]),
        xlims=(0.5, max_bin + 0.5), ylims=(0, 1.15peak),
        yformatter=value -> string(round(Int, value)), legend=false,
        tickfontsize=7, guidefontsize=8, titlefontsize=9,
        left_margin=5mm, right_margin=3mm, bottom_margin=4mm)
    for (i, ((domain, _), color)) in enumerate(zip(domains, COLORS))
        selected = sort(filter(row -> row.domain == domain, counts); by=row -> row.lower)
        positions = [row.lower + (i - 2) * 0.22 for row in selected]
        heights = [row.folds for row in selected]
        bar!(ax, positions, heights; bar_width=0.20, color, linealpha=0, label=false)
        for (x, count) in zip(positions, heights)
            annotate!(ax, x, count + 0.025peak, Plots.text(string(count), 7, color, :center; family="Helvetica"))
        end
        println("$domain: ", [(row.lower, row.upper, row.folds) for row in selected],
            "; total=", sum(heights))
    end
    key = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    for ((_, title), color, x) in zip(domains, COLORS, (0.18, 0.42, 0.69))
        scatter!(key, [x], [0.75]; color, marker=:rect, markersize=4, markerstrokewidth=0, label=false)
        annotate!(key, x + 0.025, 0.75, Plots.text(title, 7, color, :left; family="Helvetica"))
    end
    annotate!(key, 0.5, 0.18, Plots.text(
        "Both methods solve with properties in every repetition · bins include lower bound and exclude upper bound",
        6, :black, :center; family="Helvetica"))
    save_figure(plot(ax, key; layout=grid(2, 1; heights=[0.78, 0.22]),
        size=(680, 300), dpi=440), output, "batch5_shared_difficulty_counts")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_batch_difficulty_counts.jl [output_dir]")
    plot_difficulty_counts(ARGS...)
end
