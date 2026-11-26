# julia --project=. experiments/plot_property_cap_populations.jl [study_dir] [output_dir]
include(joinpath(@__DIR__, "plot_property_enumeration.jl"))

const CAP_STUDY = joinpath(PROPERTY_RESULTS, "daic-20261126")
const CAP_POPULATIONS = (10, 25, 50, 100, 250, 500)

function cap_population_stats(root, domain, population)
    directory = joinpath(root, "results", "pop-$population", "$domain.runs", "results")
    hits = Int[]
    searches = 0
    keys = Set()
    problems = Set{String}()
    for path in readdir(directory; join=true)
        endswith(path, ".json") || continue
        row = JSON3.read(read(path, String))
        identity, config, result = row.identity, row.identity.configuration, row.result
        @assert config.iterator_options.population_size == population
        @assert config.phalcon_options.max_property_evaluations == PROPERTY_BUDGET
        @assert config.benchmark == domain
        key = (String(identity.problem), Int(identity.fold), Int(identity.repetition))
        @assert key ∉ keys
        push!(keys, key)
        push!(problems, String(identity.problem))
        searches += length(result.heuristic)
        for property in result.heuristic
            property == "failed" && continue
            property[2] == 1 || continue
            @assert 1 <= property[3] <= PROPERTY_BUDGET
            push!(hits, property[3])
        end
    end
    @assert length(problems) == 3 && searches > 0
    expected = domain == "strings" ? 39 : domain == "bitvectors" ? 45 : 9
    @assert length(keys) <= expected
    return (; hits=sort!(hits), searches, trials=length(keys), expected)
end

function plot_cap_populations(study=CAP_STUDY, output=joinpath(study, "plots"))
    styles = performance_styles(CAP_POPULATIONS)
    stats = Dict((domain, population) => cap_population_stats(study, domain, population)
        for (domain, _) in PROPERTY_DOMAINS for population in CAP_POPULATIONS)
    partial = any(s.trials < s.expected for s in values(stats))
    panels = map(PROPERTY_DOMAINS) do (domain, title)
        ax = panel(title; xlabel="Property enumerations",
            ylabel=domain == "strings" ? "Property searches (%)" : "",
            xlims=(0, PROPERTY_BUDGET), ylims=(0, 100),
            xticks=(0:10_000:50_000, ["0", "10k", "20k", "30k", "40k", "50k"]),
            yticks=0:25:100, yformatter=y -> "$(round(Int, y))%",
            tickfontsize=5, titlefontsize=8, guidefontsize=7, legend=:bottomright,
            legendfontsize=5, legend_title="Population", legendtitlefontsize=5,
            left_margin=2mm, right_margin=2mm, bottom_margin=4mm)
        vline!(ax, [PROPERTY_CAP]; color="#999999", linestyle=:dot, linewidth=0.7, label=false)
        for (population, (color, marker)) in zip(CAP_POPULATIONS, styles)
            s = stats[domain, population]
            budgets = sort!(unique([0; s.hits; PROPERTY_BUDGET]))
            percentages = 100 .* searchsortedlast.(Ref(s.hits), budgets) ./ s.searches
            @assert issorted(percentages) && last(percentages) <= 100
            label = s.trials == s.expected ? "$population" : "$population ($(s.trials)/$(s.expected) trials)"
            plot!(ax, budgets, percentages; seriestype=:steppost, color, linewidth=1.2, label=false)
            markers = collect(5_000:8_000:45_000)
            scatter!(ax, markers, 100 .* searchsortedlast.(Ref(s.hits), markers) ./ s.searches;
                color, marker, markersize=1.8, markerstrokewidth=0.3, label)
            println("$domain population $population: $(s.trials)/$(s.expected) trials; " *
                "$(count(<=(PROPERTY_CAP), s.hits))/$(s.searches) discoveries by 10k; " *
                "$(length(s.hits))/$(s.searches) by 50k")
        end
        ax
    end
    header = plot(; framestyle=:none, legend=false, ticks=nothing, showaxis=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    annotate!(header, 0.5, 0.8, Plots.text(
        "Property enumerations required to find a 1-agreement property", 9, :black; family="Helvetica"))
    annotate!(header, 0.5, 0.40, Plots.text(
        "Cumulative discoveries for three problems in each domain with a maximum of 50k property enumerations",
        6, :black; family="Helvetica"))
    if partial
        annotate!(header, 0.5, 0.08, Plots.text(
            "ARC populations 100, 250 and 500 have incomplete trial coverage",
            5, :black; family="Helvetica"))
    end
    layout = @layout [header{0.22h}; grid(1, 3)]
    figure = plot(header, panels...; layout, size=(PAPER_WIDTH, 245), dpi=440)
    mkpath(output)
    save_figure(figure, output, "property_enumeration_cumulative")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 2 || error("Usage: plot_property_cap_populations.jl [study_dir] [output_dir]")
    plot_cap_populations(ARGS...)
end
