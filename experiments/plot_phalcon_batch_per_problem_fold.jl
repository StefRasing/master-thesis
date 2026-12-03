# julia --project=. experiments/plot_phalcon_batch_per_problem_fold.jl [output_dir]
# Aggregate repetitions separately for each problem-fold.
# Use the intersection of folds both methods solve with properties in every repetition.
# Other folds of the same original problem do not affect inclusion.
include("plot_phalcon_batch_shared_distributions.jl")
using Statistics: mean
using Random: Xoshiro, rand

function fully_solved_property_folds(data, domain, method; require_properties=true)
    groups = data[domain, method]
    runs = sort!(unique(first.(keys(groups))))
    candidates = Set((problem, index) for ((_, problem), folds) in groups for index in keys(folds))
    filter!(candidates) do (problem, index)
        all(runs) do run
            key = (run, problem)
            haskey(groups, key) && haskey(groups[key], index) &&
                groups[key][index].solved && (!require_properties || any(>(0), groups[key][index].agreements))
        end
    end
    @assert !isempty(candidates)
    return sort!(collect(candidates)), runs
end

function default_difficulty(data, domain, key)
    problem, fold = key
    counts = [count(>(0), folds[fold].agreements)
        for ((_, name), folds) in data[domain, :default]
        if name == problem && haskey(folds, fold) && folds[fold].solved]
    return isempty(counts) ? nothing : mean(counts)
end

function fold_samples(data, domain, method, key, runs, field)
    problem, fold = key
    return [getproperty(data[domain, method][run, problem][fold], field) for run in runs]
end

function per_problem_fold_figure(data)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    methods = (:default, 5)
    styles = performance_styles(methods)
    cohorts = Dict((domain, method) => fully_solved_property_folds(data, domain, method)
        for (domain, _) in domains for method in methods)
    for (domain, _) in domains
        shared = sort!(collect(intersect((Set(cohorts[domain, method][1]) for method in methods)...)))
        @assert !isempty(shared)
        for method in methods
            cohorts[domain, method] = (shared, cohorts[domain, method][2])
        end
    end
    panels = Plots.Plot[]
    for field in (:seconds, :programs), (domain, title) in domains
        union_keys = union((Set(cohorts[domain, method][1]) for method in methods)...)
        difficulty = Dict(key => default_difficulty(data, domain, key) for key in union_keys)
        known = [value for value in values(difficulty) if !isnothing(value)]
        maximum_difficulty = maximum(known)
        has_unknown = any(isnothing, values(difficulty))
        unknown_x = ceil(maximum_difficulty) + 2
        upper = has_unknown ? unknown_x + 0.6 : maximum_difficulty + 0.25
        first_tick = min(1, floor(Int, minimum(known)))
        tick_step = max(1, ceil(Int, (maximum_difficulty - first_tick) / 10))
        ticks = Float64.(collect(first_tick:tick_step:ceil(Int, maximum_difficulty)))
        labels = string.(Int.(ticks))
        if has_unknown
            push!(ticks, unknown_x)
            push!(labels, "N/A")
        end
        ns = [length(cohorts[domain, method][1]) for method in methods]
        ax = panel(field === :seconds ? "$title (n=$(ns[1]) shared folds)" : "";
            ylabel=domain == "strings" ? (field === :seconds ? "Execution time (s)" : "Programs enumerated") : "",
            xlabel=field === :programs ? "Problem difficulty" : "",
            xticks=(ticks, labels), xlims=(first_tick - 0.25, upper),
            yscale=:identity, yformatter=field === :seconds ?
                value -> @sprintf("%gs", value) :
                value -> abs(value) >= 1_000_000 ? @sprintf("%gM", value / 1_000_000) :
                    abs(value) >= 1000 ? @sprintf("%gk", value / 1000) : @sprintf("%g", value),
            legend=false, tickfontsize=7, guidefontsize=8, titlefontsize=8,
            left_margin=4mm, right_margin=1mm, top_margin=2mm, bottom_margin=4mm)
        if has_unknown
            vline!(ax, [unknown_x - 0.8]; color=:gray, linestyle=:dot, linewidth=0.6, label=false)
        end
        for (method, (color, marker)) in zip(methods, styles)
            folds, runs = cohorts[domain, method]
            ordered = sort(folds; by=key -> (something(difficulty[key], Inf), key))
            point_x, point_y = Float64[], Float64[]
            trend_difficulties, centers = Float64[], Float64[]
            rng = Xoshiro(method === :default ? 20261201 : 20261202)
            for key in ordered
                samples = fold_samples(data, domain, method, key, runs, field)
                x = something(difficulty[key], unknown_x)
                append!(point_x, x .+ 0.12 .* (rand(rng, length(samples)) .- 0.5))
                append!(point_y, samples)
                if !isnothing(difficulty[key])
                    push!(trend_difficulties, x)
                    push!(centers, mean(samples))
                end
            end
            scatter!(ax, point_x, point_y; color, marker, markersize=1.8,
                markeralpha=0.40, markerstrokewidth=0, label=false)
            mean_x, mean_y = mean(trend_difficulties), mean(centers)
            spread = sum(abs2, trend_difficulties .- mean_x)
            @assert spread > 0
            slope = sum((trend_difficulties .- mean_x) .* (centers .- mean_y)) / spread
            intercept = mean_y - slope * mean_x
            trend_x = collect(extrema(trend_difficulties))
            plot!(ax, trend_x, intercept .+ slope .* trend_x;
                color, linestyle=:dash, linewidth=1.1, label=false)
            println("$domain $method $field: $(length(folds)) own-solved folds; $(length(folds)-length(centers)) lack default difficulty")
        end
        push!(panels, ax)
    end
    key = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    for (method, (color, marker), x) in zip(methods, styles, (0.25, 0.55))
        scatter!(key, [x], [0.75]; color, marker, markersize=3, markerstrokewidth=0)
        plot!(key, [x - 0.025, x + 0.01], [0.75, 0.75];
            color, linestyle=:dash, linewidth=1.1, label=false)
        annotate!(key, x + 0.02, 0.75, Plots.text(batch_label(method), 7, color, :left; family="Helvetica"))
    end
    annotate!(key, 0.5, 0.20, Plots.text(
        "Shared solved folds · difficulty: mean default properties · dashed lines: linear trend · ARC has one run",
        7, :black, :center; family="Helvetica"))
    layout = grid(3, 1; heights=[0.44, 0.44, 0.12])
    for row in 1:2
        layout[row, 1] = grid(1, 3)
    end
    return plot(panels..., key; layout, size=(850, 440), dpi=440)
end

function plot_per_problem_fold(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    mkpath(output)
    save_figure(per_problem_fold_figure(data), output, "batch5_fully_solved_per_problem_fold")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_batch_per_problem_fold.jl [output_dir]")
    plot_per_problem_fold(ARGS...)
end
