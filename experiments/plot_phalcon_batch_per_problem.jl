# julia --project=. experiments/plot_phalcon_batch_per_problem.jl [output_dir]
# Pool all folds and repetitions within each original benchmark problem.
# Require both methods to pass every held-out fold in every recorded repetition.
# Exclude a whole problem if either method uses no properties in any fold/run.
include("plot_phalcon_batch_shared_distributions.jl")

function fully_solved_problems(data, domain)
    baseline, batch = data[domain, :default], data[domain, 5]
    runs = sort!(unique(first.(keys(baseline))))
    @assert Set(runs) == Set(first.(keys(batch)))
    problems = sort!(unique(last.(keys(baseline))))
    filter!(problems) do problem
        all(runs) do run
            key = (run, problem)
            haskey(baseline, key) && haskey(batch, key) &&
                Set(keys(baseline[key])) == Set(keys(batch[key])) &&
                all(index -> baseline[key][index].solved && batch[key][index].solved &&
                    any(>(0), baseline[key][index].agreements) &&
                    any(>(0), batch[key][index].agreements),
                    keys(baseline[key]))
        end
    end
    @assert !isempty(problems)
    for problem in problems, run in runs, (index, record) in baseline[run, problem]
        @assert record.test_indices == batch[run, problem][index].test_indices
    end
    return problems, runs
end

function problem_samples(data, domain, method, problem, runs, field)
    return [getproperty(data[domain, method][run, problem][fold], field)
        for run in runs for fold in sort!(collect(keys(data[domain, method][run, problem])))]
end

function per_problem_figure(data)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    methods = (:default, 5)
    styles = performance_styles(methods)
    cohorts = Dict(domain => fully_solved_problems(data, domain) for (domain, _) in domains)
    panels = Plots.Plot[]
    for field in (:seconds, :programs)
        all_values = [value for (domain, _) in domains
            for problem in cohorts[domain][1] for method in methods
            for value in problem_samples(data, domain, method, problem, cohorts[domain][2], field)]
        @assert all(value -> isfinite(value) && value > 0, all_values)
        lower, upper = extrema(all_values)
        exponents = floor(Int, log10(lower)):ceil(Int, log10(upper))
        tick_labels = field === :seconds ? [@sprintf("%gs", 10.0^i) for i in exponents] :
            [i < 3 ? string(10^i) : i < 6 ? string(10^(i - 3), "k") :
                string(10^(i - 6), "M") for i in exponents]
        for (domain, title) in domains
            problems, runs = cohorts[domain]
            ordered = sort(problems; by=problem ->
                (median(problem_samples(data, domain, :default, problem, runs, field)), problem))
            ax = panel(field === :seconds ? "$title (n=$(length(problems)) problems)" : "";
                ylabel=domain == "strings" ? (field === :seconds ? "Execution time (s)" : "Programs enumerated") : "",
                xlabel=field === :programs ? "Problem (sorted by default median)" : "",
                xticks=false, xlims=(0.5, length(problems) + 0.5),
                yscale=:log10, ylims=(10.0^first(exponents), 10.0^last(exponents)),
                yticks=(10.0 .^ exponents, tick_labels), legend=false,
                tickfontsize=7, guidefontsize=8, titlefontsize=8,
                left_margin=4mm, right_margin=1mm, top_margin=2mm, bottom_margin=4mm)
            for (method, (color, marker), offset) in zip(methods, styles, (-0.18, 0.18))
                point_x, point_y = Float64[], Float64[]
                bar_x, bar_y = Float64[], Float64[]
                centers = Float64[]
                for (index, problem) in enumerate(ordered)
                    values = problem_samples(data, domain, method, problem, runs, field)
                    jitter = [0.14 * (mod(i * 0.6180339887498949, 1) - 0.5) for i in eachindex(values)]
                    append!(point_x, index .+ offset .+ jitter)
                    append!(point_y, values)
                    q1, q3 = quantile(values, [0.25, 0.75])
                    push!(centers, median(values))
                    x = index + offset
                    append!(bar_x, [x, x, NaN, x - 0.07, x + 0.07, NaN, x - 0.07, x + 0.07, NaN])
                    append!(bar_y, [q1, q3, NaN, q1, q1, NaN, q3, q3, NaN])
                end
                scatter!(ax, point_x, point_y; color=pale_distribution_color(color),
                    marker, markersize=1.5, markeralpha=0.25, markerstrokewidth=0, label=false)
                plot!(ax, bar_x, bar_y; color, linewidth=0.8, linealpha=0.8, label=false)
                scatter!(ax, (1:length(ordered)) .+ offset, centers; color, marker,
                    markersize=2.3, markerstrokewidth=0.4, markerstrokecolor=:white, label=false)
            end
            println("$domain $field: $(length(problems)) problems, $(length(runs)) repetitions; folds and runs pooled within problem")
            push!(panels, ax)
        end
    end
    key = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    for (method, (color, marker), x) in zip(methods, styles, (0.25, 0.55))
        scatter!(key, [x], [0.75]; color, marker, markersize=3, markerstrokewidth=0)
        annotate!(key, x + 0.02, 0.75, Plots.text(batch_label(method), 7, color, :left; family="Helvetica"))
    end
    annotate!(key, 0.5, 0.20, Plots.text(
        "All runs use properties · faint dots: folds × repetitions · median and 25th–75th percentile",
        7, :black, :center; family="Helvetica"))
    layout = grid(3, 1; heights=[0.44, 0.44, 0.12])
    layout[1, 1] = grid(1, 3)
    layout[2, 1] = grid(1, 3)
    return plot(panels..., key; layout, size=(850, 440), dpi=440)
end

function plot_per_problem(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    mkpath(output)
    save_figure(per_problem_figure(data), output, "batch5_fully_solved_per_problem")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_batch_per_problem.jl [output_dir]")
    plot_per_problem(ARGS...)
end
