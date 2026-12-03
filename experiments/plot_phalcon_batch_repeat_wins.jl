# julia --project=. experiments/plot_phalcon_batch_repeat_wins.jl [output_dir]
# Per-problem-fold win counts, requiring both methods to solve every repetition.
# A win means strictly lower cost. Exact cost ties are counted separately.
include("plot_phalcon_batch_shared_distributions.jl")
using Statistics: mean

function fully_solved_folds(data, domain)
    default, batch = data[domain, :default], data[domain, 5]
    runs = sort!(unique(first.(keys(default))))
    @assert Set(runs) == Set(first.(keys(batch)))
    candidates = Set((problem, index) for ((_, problem), folds) in default for index in keys(folds))
    filter!(candidates) do (problem, index)
        all(runs) do run
            key = (run, problem)
            haskey(default, key) && haskey(batch, key) &&
                haskey(default[key], index) && haskey(batch[key], index) &&
                default[key][index].solved && batch[key][index].solved
        end
    end
    for (problem, index) in candidates, run in runs
        @assert default[run, problem][index].test_indices == batch[run, problem][index].test_indices
    end
    @assert !isempty(candidates)
    return sort!(collect(candidates)), runs
end

function repetition_win_figure(data)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    styles = performance_styles((:default, 5))
    panels = Plots.Plot[]
    for field in (:seconds, :programs), (domain, title) in domains
        cohort, runs = fully_solved_folds(data, domain)
        ordered = sort(cohort; by=key -> (
            median([getproperty(data[domain, :default][run, key[1]][key[2]], field) for run in runs]), key))
        default_wins, batch_wins, ties = Int[], Int[], Int[]
        for (problem, index) in ordered
            wins = [0, 0, 0]
            for run in runs
                default = getproperty(data[domain, :default][run, problem][index], field)
                batch = getproperty(data[domain, 5][run, problem][index], field)
                category = default < batch ? 1 : batch < default ? 2 : 3
                wins[category] += 1
            end
            @assert sum(wins) == length(runs)
            push!(default_wins, wins[1])
            push!(batch_wins, wins[2])
            push!(ties, wins[3])
        end
        ax = panel(field === :seconds ? "$title (n=$(length(cohort)))" : "";
            ylabel=domain == "strings" ? (field === :seconds ? "Time wins (repetitions)" : "Enumeration wins (repetitions)") : "",
            xlabel=field === :programs ? "Problem-fold (sorted by default median)" : "",
            xticks=false, xlims=(0.5, length(cohort) + 0.5),
            yticks=0:length(runs), ylims=(-0.3, length(runs) + 0.3),
            legend=false, tickfontsize=7, guidefontsize=8, titlefontsize=8,
            left_margin=4mm, right_margin=1mm, bottom_margin=4mm, top_margin=2mm)
        for (counts, (color, marker), offset) in zip((default_wins, batch_wins), styles, (-0.12, 0.12))
            scatter!(ax, eachindex(ordered), counts .+ offset;
                color, marker, markersize=2.0, markeralpha=0.65, markerstrokewidth=0, label=false)
        end
        for (counts, (color, _)) in zip((default_wins, batch_wins), styles)
            hline!(ax, [mean(counts)]; color, linestyle=:dash, linewidth=1.1, label=false)
        end
        println("$domain $field: $(length(cohort)) fully solved folds, $(length(runs)) repetitions; default wins=$(sum(default_wins)), batch wins=$(sum(batch_wins)), ties=$(sum(ties))")
        push!(panels, ax)
    end
    key = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    for (method, (color, marker), x) in zip((:default, 5), styles, (0.22, 0.53))
        scatter!(key, [x], [0.75]; color, marker, markersize=3, markerstrokewidth=0)
        plot!(key, [x - 0.025, x + 0.01], [0.75, 0.75];
            color, linestyle=:dash, linewidth=1.1, label=false)
        annotate!(key, x + 0.02, 0.75, Plots.text(batch_label(method), 7, color, :left; family="Helvetica"))
    end
    annotate!(key, 0.5, 0.20, Plots.text("Dashed lines = mean wins · win = strictly lower cost · dot offsets ±0.12",
        7, :black, :center; family="Helvetica"))
    layout = grid(3, 1; heights=[0.44, 0.44, 0.12])
    layout[1, 1] = grid(1, 3)
    layout[2, 1] = grid(1, 3)
    return plot(panels..., key; layout, size=(850, 440), dpi=440)
end

function plot_repeat_wins(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    mkpath(output)
    save_figure(repetition_win_figure(data), output, "batch5_fully_solved_repeat_wins")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_batch_repeat_wins.jl [output_dir]")
    plot_repeat_wins(ARGS...)
end
