# julia --project=. experiments/plot_phalcon_step_timing.jl [output_dir]
include("plot_phalcon_ablation.jl")
using Statistics: median, quantile
using Colors: RGB

const STEP_TIMING_ROOT = joinpath(dirname(DEFAULT_RESULTS), "daic-uncapped-20261112-pop100")
const STEP_TIMING_ARC = normpath(joinpath(@__DIR__, "..", "data",
    "phalcon_arc_full_grammar", "daic-20261123", "results"))

function light_phase_color(color)
    base = parse(RGB{Float64}, color)
    return RGB(0.22 * base.r + 0.78, 0.22 * base.g + 0.78, 0.22 * base.b + 0.78)
end

# Search starts with iteration zero. Invention starts with iteration one.
function step_durations(fold, phase)
    durations = getproperty(fold, phase)
    first_index = phase === :search ? 2 : 1
    last_index = min(length(durations), first_index + 19)
    return @view durations[first_index:last_index]
end

function plot_step_timing(output=joinpath(dirname(dirname(DEFAULT_RESULTS)),
    "heuristic_pop100", "daic-20261114", "comparison"))
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    phases = ((:invention, "Property invention", COLORS[2], :circle),
        (:search, "Program search", PHALCON_COLOR, :rect))
    data = Dict(domain => load_problem_runs(domain == "arc" ? STEP_TIMING_ARC : STEP_TIMING_ROOT,
        domain, 100) for (domain, _) in domains)
    durations = [duration for groups in values(data) for folds in values(groups)
        for fold in values(folds) if fold.solved for (phase, _, _, _) in phases
        for duration in step_durations(fold, phase)]
    @assert all(duration -> isfinite(duration) && duration > 0, durations) "Log scale requires positive finite durations."
    limits = (0.001, 100.0)
    panels = map(domains) do (domain, title)
        ax = panel(""; xlabel="Iteration",
            ylabel=domain == "strings" ? "Step duration (s)" : "",
            xlims=(0, 20), xticks=0:5:20, yscale=:log10,
            ylims=limits, yticks=(10.0 .^ (-3:2),
                domain == "strings" ? ["0.001s", "0.01s", "0.1s", "1s", "10s", "100s"] :
                    fill("", 6)), legend=false,
            tickfontsize=8, guidefontsize=8,
            top_margin=1mm, bottom_margin=4mm, left_margin=4mm, right_margin=1mm)
        summaries = NamedTuple[]
        for (phase, label, color, marker) in phases
            iterations, seconds = Int[], Float64[]
            for folds in values(data[domain]), fold in values(folds)
                fold.solved || continue
                for (iteration, duration) in enumerate(step_durations(fold, phase))
                    push!(iterations, iteration)
                    push!(seconds, duration)
                end
            end
            individual_color = light_phase_color(color)
            scatter!(ax, iterations, seconds; color=individual_color, marker, markersize=1.6,
                markerstrokewidth=0, markeralpha=0.18, label=false)
            observed = sort!(unique(iterations))
            samples = [seconds[iterations .== iteration] for iteration in observed]
            medians = median.(samples)
            quartiles = [quantile(values, [0.25, 0.75]) for values in samples]
            # Quartile bars describe the central half of step durations in seconds.
            bar_x, bar_y = Float64[], Float64[]
            for (iteration, quartile) in zip(observed, quartiles)
                lower = max(limits[1], quartile[1])
                upper = min(limits[2], quartile[2])
                push!(bar_x, iteration, iteration, NaN,
                    iteration - 0.18, iteration + 0.18, NaN,
                    iteration - 0.18, iteration + 0.18, NaN)
                push!(bar_y, lower, upper, NaN, lower, lower, NaN, upper, upper, NaN)
            end
            push!(summaries, (; observed, medians, bar_x, bar_y, color, marker))
            println("$domain / $label: $(length(seconds)) logged steps in iterations 1–20")
        end
        for summary in summaries
            plot!(ax, summary.bar_x, summary.bar_y; color=summary.color,
                linewidth=0.8, linealpha=0.8, label=false)
        end
        for summary in summaries
            scatter!(ax, summary.observed, summary.medians; color=summary.color,
                marker=summary.marker, markersize=3, markerstrokewidth=0.6,
                markerstrokecolor=:white, label=false)
        end
        ax
    end
    legend = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(-0.35, 1.05), margins=0mm, right_margin=4mm)
    for ((phase, label, color, marker), y) in zip(reverse(phases), (0.88, 0.18))
        light_color = light_phase_color(color)
        scatter!(legend, [0.05], [y]; color=light_color, marker, markersize=2.5,
            markerstrokewidth=0)
        annotate!(legend, 0.13, y,
            Plots.text(phase === :invention ? "Individual property\ninvention step" : "Individual program\nsearch step", 8, :black, :left; family="Helvetica"))
        median_y = y - 0.30
        plot!(legend, [0.05, 0.05, NaN, 0.025, 0.075, NaN, 0.025, 0.075],
            [median_y - 0.065, median_y + 0.065, NaN,
             median_y - 0.065, median_y - 0.065, NaN,
             median_y + 0.065, median_y + 0.065];
            color, linewidth=0.8, label=false)
        scatter!(legend, [0.05], [median_y]; color, marker, markersize=3,
            markerstrokewidth=0)
        annotate!(legend, 0.13, median_y,
            Plots.text("Median $(lowercase(label))\nstep (25th to 75th\npercentile)",
                8, :black, :left; family="Helvetica"))
    end
    layout = grid(1, 4; widths=[0.272, 0.258, 0.258, 0.212])
    figure = plot(panels..., legend; layout, size=(966, 210), dpi=440)
    mkpath(output)
    save_figure(figure, output, "05_step_execution_time")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_step_timing.jl [output_dir]")
    plot_step_timing(ARGS...)
end
