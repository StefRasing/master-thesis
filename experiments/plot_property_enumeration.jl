# julia --project=. experiments/plot_property_enumeration.jl [results_dir] [output_dir]
include("plot_phalcon_ablation.jl")

const PROPERTY_RESULTS = joinpath(dirname(dirname(DEFAULT_RESULTS)), "property_enumeration_50000")
const PROPERTY_DOMAINS = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
const PROPERTY_POPULATIONS = (10, 20, 40, 80)
const PROPERTY_CAP = 10_000
const PROPERTY_BUDGET = 50_000
const PROPERTY_BIN_WIDTH = 1_000

function property_searches(root, domain)
    directory = joinpath(root, "$domain.runs", "results")
    hits = Int[]
    trials = searches = 0
    for path in readdir(directory; join=true)
        endswith(path, ".json") || continue
        trials += 1
        result = JSON3.read(read(path, String)).result
        searches += length(result.heuristic)
        for property in result.heuristic
            property == "failed" && continue
            property[2] == 1 || continue
            push!(hits, property[3])
        end
    end
    return (; trials, searches, hits=sort!(hits))
end

function property_histogram(title, stats, summary; ylabel="")
    @assert (stats.trials, stats.searches, length(stats.hits)) ==
        (summary.trials, summary.recorded_property_searches, summary.agreement_1_searches)
    @assert count(<=(PROPERTY_CAP), stats.hits) == summary.searches_with_agreement_1_by_10000
    # Numeric bins are (0, 1000], ..., (9000, 10000].
    # The final two bins contain later hits and all searches without a 1-agreement hit.
    counts = zeros(Int, PROPERTY_CAP ÷ PROPERTY_BIN_WIDTH + 2)
    for hit in stats.hits
        @assert 1 <= hit <= PROPERTY_BUDGET
        counts[min(cld(hit, PROPERTY_BIN_WIDTH), 11)] += 1
    end
    counts[12] = stats.searches - length(stats.hits)
    @assert sum(counts) == stats.searches
    positions = [collect(1:10); 13.0; 18.0]
    tick_positions = [2, 4, 6, 8, 10, 13.0, 18.0]
    labels = ["2k", "4k", "6k", "8k", "10k", ">10k", "Not found"]
    ax = panel("$title"; ylabel, xlabel="Property enumerations",
        xlims=(0.3, 21.3), xticks=(tick_positions, labels), xrotation=0,
        tickfontsize=4, titlefontsize=8, guidefontsize=7,
        legend=false, bottom_margin=5mm, left_margin=2mm, right_margin=1mm,
        ylims=(0, 1.25maximum(counts)),
        yticks=0:(maximum(counts) <= 20 ? 5 : maximum(counts) <= 60 ? 10 : 20):(1.25maximum(counts)))
    bar!(ax, positions, counts; bar_width=[fill(0.8, 10); 1.6; 2.2],
        color=[fill("#7A3D16", 10); "#A5A5A5"; "#E2E2E2"],
        linecolor=:black, linewidth=0.4, label=false)
    vline!(ax, [10.5]; color=:black, linestyle=:dash, linewidth=0.6, label=false)
    for (x, n) in zip(positions, counts)
        iszero(n) || annotate!(ax, x, n + 0.035maximum(counts),
            Plots.text(string(n), 4, :black; family="Helvetica"))
    end
    println("$title: bins=$(counts), searches=$(stats.searches), trials=$(stats.trials)")
    return ax
end

function combined_property_histograms(root, summary)
    panels = map(PROPERTY_DOMAINS) do (domain, title)
        property_histogram(title, property_searches(root, domain), summary.domains[Symbol(domain)];
            ylabel=domain == "strings" ? "Property searches" : "")
    end
    header = plot(; framestyle=:none, legend=false, ticks=nothing, showaxis=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    annotate!(header, 0.5, 0.75, Plots.text("Property enumerations required to find a 1-agreement property",
        9, :black; family="Helvetica"))
    annotate!(header, 0.5, 0.25, Plots.text(
        "With a maximum of 50k property enumerations",
        6, :black; family="Helvetica"))
    layout = @layout [header{0.19h}; grid(1, 3)]
    return plot(header, panels...; layout, size=(PAPER_WIDTH, 225), dpi=440)
end

function cumulative_property_searches(root, summary)
    panels = map(PROPERTY_DOMAINS) do (domain, title)
        stats = property_searches(root, domain)
        expected = summary.domains[Symbol(domain)]
        @assert stats.searches == expected.recorded_property_searches
        @assert length(stats.hits) == expected.agreement_1_searches
        @assert count(<=(PROPERTY_CAP), stats.hits) == expected.searches_with_agreement_1_by_10000
        budgets = sort!(unique(stats.hits))
        cumulative = [searchsortedlast(stats.hits, budget) for budget in budgets]
        @assert issorted(cumulative) && last(cumulative) == length(stats.hits)
        ax = panel(title; xlabel="Property enumerations",
            ylabel=domain == "strings" ? "Property searches (%)" : "",
            xlims=(0, PROPERTY_BUDGET), ylims=(0, 100),
            xticks=(0:10_000:50_000, ["0", "10k", "20k", "30k", "40k", "50k"]),
            yticks=0:25:100, yformatter=y -> "$(round(Int, y))%",
            tickfontsize=5, titlefontsize=8, guidefontsize=7, legend=false,
            left_margin=2mm, right_margin=2mm, bottom_margin=4mm)
        percentages = 100 .* [0; cumulative; length(stats.hits)] ./ stats.searches
        plot!(ax, [0; budgets; PROPERTY_BUDGET], percentages;
            seriestype=:steppost, color=PHALCON_COLOR, linewidth=1.6, label=false)
        vline!(ax, [PROPERTY_CAP]; color="#999999", linestyle=:dot,
            linewidth=0.7, label=false)
        ax
    end
    header = plot(; framestyle=:none, legend=false, ticks=nothing, showaxis=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    annotate!(header, 0.5, 0.75, Plots.text(
        "Property enumerations required to find a 1-agreement property",
        9, :black; family="Helvetica"))
    annotate!(header, 0.5, 0.25, Plots.text(
        "Cumulative discoveries for three problems in each domain with a maximum of 50k property enumerations",
        6, :black; family="Helvetica"))
    layout = @layout [header{0.19h}; grid(1, 3)]
    return plot(header, panels...; layout, size=(PAPER_WIDTH, 225), dpi=440)
end

function property_population_panel(root, base, domain, title; legend)
    ax = panel(title; xlabel="Candidate evaluations (1,000s)", ylabel=domain == "bitvectors" ? "" : "Reached agreement 1",
        ylims=(0, 105), yticks=0:20:100, yformatter=y -> "$(round(Int, y))%",
        xlims=(0, 50), xticks=0:10:50, legend, legend_title="Population")
    vline!(ax, [PROPERTY_CAP / 1000]; color=:black, linewidth=1, label=false)
    for (population, color, linestyle) in zip(PROPERTY_POPULATIONS, COLORS, LINE_STYLES)
        stats = population == 20 ? base : property_searches(joinpath(root, "pop-$population"), domain)
        accuracy = 100 .* (1:length(stats.hits)) ./ stats.searches
        plot!(ax, [0; stats.hits ./ 1000; PROPERTY_BUDGET / 1000], [0; accuracy; last(accuracy)];
            seriestype=:steppost, color, linestyle, linewidth=2, label=string(population))
    end
    return ax
end

function plot_property_enumeration(root=PROPERTY_RESULTS, output=root)
    summary = JSON3.read(read(joinpath(root, "summary.json"), String))
    mkpath(output)
    save_figure(combined_property_histograms(root, summary), output, "property_enumeration_histograms")
    save_figure(cumulative_property_searches(root, summary), output, "property_enumeration_cumulative")
    panels = map(PROPERTY_DOMAINS) do (domain, title)
        stats = property_searches(root, domain)
        property_population_panel(root, stats, domain, title; legend=domain == "bitvectors" ? false : :bottomright)
    end
    comparisons = plot(panels[1:2]...; layout=(1, 2), size=(PAPER_WIDTH, 216))
    arc = plot(last(panels); size=(COLUMN_WIDTH, 216))
    savefig(comparisons, joinpath(output, "population_acceptance_1.png"))
    savefig(arc, joinpath(output, "arc_population_acceptance_1.png"))
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 2 || error("Usage: plot_property_enumeration.jl [results_dir] [output_dir]")
    plot_property_enumeration(ARGS...)
end
