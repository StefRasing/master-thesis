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
    @assert length(keys) == expected
    return (; hits=sort!(hits), searches, trials=length(keys), expected)
end

function plot_cap_populations(study=CAP_STUDY, output=joinpath(study, "plots"))
    styles = performance_styles(CAP_POPULATIONS)
    stats = Dict((domain, population) => cap_population_stats(study, domain, population)
        for (domain, _) in PROPERTY_DOMAINS for population in CAP_POPULATIONS)
    panels = map(PROPERTY_DOMAINS) do (domain, title)
        ax = panel(""; xlabel="", ylabel="",
            xlims=(0, PROPERTY_BUDGET), ylims=(0, 100),
            xticks=(0:10_000:50_000, ["0", "10k", "20k", "30k", "40k", "50k"]),
            yticks=0:25:100, yformatter=y -> "$(round(Int, y))%",
            tickfontsize=7, guidefontsize=8, ytick_direction=:in,
            top_margin=4mm, left_margin=domain == "strings" ? 7mm : 0mm,
            right_margin=domain == "arc" ? 23mm : 18mm, bottom_margin=7mm,
            legend=false)
        domain == "strings" || plot!(ax; yticks=(collect(0:25:100), fill("", 5)))
        annotate!(ax, 25_000, 105, Plots.text("Property enumerations",
            8, :black; family="Helvetica"))
        if domain == "strings"
            annotate!(ax, -13_000, 50, Plots.text("Searches reaching\n1-agreement (%)",
                8, :black; family="Helvetica", rotation=90))
        end
        plot!(ax, [PROPERTY_CAP, PROPERTY_CAP], [0, 100]; color="#999999", linestyle=:dot, linewidth=0.7, label=false)
        annotate!(ax, PROPERTY_CAP + 1_500, 35, Plots.text(
            "Property cap", 7, :black; family="Helvetica", rotation=90))
        final_percentages = Float64[]
        for (population, (color, _)) in zip(CAP_POPULATIONS, styles)
            s = stats[domain, population]
            budgets = sort!(unique([0; s.hits; PROPERTY_BUDGET]))
            percentages = 100 .* searchsortedlast.(Ref(s.hits), budgets) ./ s.searches
            @assert issorted(percentages) && last(percentages) <= 100
            push!(final_percentages, last(percentages))
            plot!(ax, budgets, percentages; seriestype=:steppost,
                color, linewidth=1.2, label=false)
        end
        annotate!(ax, 52_500, sum(final_percentages) / length(final_percentages),
            Plots.text("Pop. 10, 25, 50,\n100, 250, 500", 7, :black, :left; family="Helvetica"))
        ax
    end
    layout = (1, 3)
    figure = plot(panels...; layout, size=(1000, 210), dpi=440)
    mkpath(output)
    save_figure(figure, output, "property_enumeration_cumulative")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 2 || error("Usage: plot_property_cap_populations.jl [study_dir] [output_dir]")
    plot_cap_populations(ARGS...)
end
