# julia --project=. experiments/plot_phalcon_batch_shared_distributions.jl [output_dir]
# A paired cohort of fold-runs solved by both default Phalcon and Batch 5.
# Each dot is a held-out-solved problem/fold/repetition record.
include("plot_phalcon_batch.jl")
using Statistics: median, quantile
using Printf: @sprintf

function shared_distribution_keys(data, domain, methods)
    groups = data[domain, :default]
    cohort_keys = [(run, problem, fold) for ((run, problem), folds) in groups
        for fold in keys(folds)]
    filter!(cohort_keys) do (run, problem, fold)
        all(methods) do method
            group = get(data[domain, method], (run, problem), nothing)
            !isnothing(group) && haskey(group, fold) && group[fold].solved
        end
    end
    sort!(cohort_keys)
    @assert !isempty(cohort_keys)
    for (run, problem, fold) in cohort_keys, method in methods
        @assert data[domain, method][run, problem][fold].test_indices ==
            groups[run, problem][fold].test_indices
    end
    return cohort_keys
end

function pale_distribution_color(color)
    c = parse(RGB{Float64}, color)
    return RGB(0.22c.r + 0.78, 0.22c.g + 0.78, 0.22c.b + 0.78)
end

function shared_distribution_panels(data, cohorts, field)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    methods = (:default, 5)
    styles = performance_styles(methods)
    all_values = [getproperty(data[domain, method][run, problem][fold], field)
        for (domain, _) in domains for (run, problem, fold) in cohorts[domain] for method in methods]
    @assert all(v -> isfinite(v) && v > 0, all_values)
    lower, upper = extrema(all_values)
    limits = (10.0^floor(log10(lower)), 10.0^ceil(log10(upper)))
    ticks = floor(Int, log10(limits[1])):ceil(Int, log10(limits[2]))
    tick_labels = field === :seconds ?
        [@sprintf("%gs", 10.0^i) for i in ticks] :
        [i < 3 ? string(10^i) : i < 6 ? string(10^(i - 3), "k") : string(10^(i - 6), "M") for i in ticks]
    panels = map(domains) do (domain, title)
        cohort = cohorts[domain]
        ax = panel(field === :seconds ? "$title (n=$(length(cohort)))" : "";
            xlabel="", ylabel=domain == "strings" ?
                (field === :seconds ? "Execution time (s)" : "Programs enumerated") : "",
            xlims=(0.5, 2.5), xticks=(1:2, ["Default Phalcon", "Batch 5"]),
            xrotation=0, yscale=:log10, ylims=limits, yticks=(10.0 .^ ticks, tick_labels),
            legend=false, tickfontsize=7, guidefontsize=8, titlefontsize=8,
            top_margin=2mm, bottom_margin=5mm, left_margin=4mm, right_margin=1mm)
        for (index, (method, (color, marker))) in enumerate(zip(methods, styles))
            values = [getproperty(data[domain, method][run, problem][fold], field)
                for (run, problem, fold) in cohort]
            # Identical deterministic jitter pairs the dots across method categories.
            jitter = [0.28 * (mod(i * 0.6180339887498949, 1) - 0.5) for i in eachindex(cohort)]
            scatter!(ax, index .+ jitter, values; color=pale_distribution_color(color),
                marker, markersize=1.6, markerstrokewidth=0, markeralpha=0.18, label=false)
            q1, q3 = quantile(values, [0.25, 0.75])
            center = median(values)
            plot!(ax, [index, index, NaN, index - 0.13, index + 0.13,
                NaN, index - 0.13, index + 0.13],
                [q1, q3, NaN, q1, q1, NaN, q3, q3];
                color, linewidth=0.8, label=false)
            scatter!(ax, [index], [center]; color, marker, markersize=3,
                markerstrokewidth=0.6, markerstrokecolor=:white, label=false)
            println("$domain $method $field median=$center IQR=[$q1, $q3] n=$(length(values))")
        end
        ax
    end
    return panels
end

function shared_distribution_figure(data, cohorts)
    time = shared_distribution_panels(data, cohorts, :seconds)
    enums = shared_distribution_panels(data, cohorts, :programs)
    key = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    scatter!(key, [0.25], [0.5]; color=pale_distribution_color(PHALCON_COLOR),
        marker=PHALCON_MARKER, markersize=2.5, markerstrokewidth=0)
    annotate!(key, 0.27, 0.5, Plots.text("Individual fold-run", 7, :black, :left; family="Helvetica"))
    plot!(key, [0.57, 0.57], [0.2, 0.8]; color=PHALCON_COLOR, linewidth=0.8, label=false)
    scatter!(key, [0.57], [0.5]; color=PHALCON_COLOR, marker=PHALCON_MARKER,
        markersize=3, markerstrokewidth=0)
    annotate!(key, 0.59, 0.5, Plots.text("Median (25th–75th percentile)", 7, :black, :left; family="Helvetica"))
    layout = grid(3, 1; heights=[0.45, 0.45, 0.10])
    layout[1, 1] = grid(1, 3)
    layout[2, 1] = grid(1, 3)
    return plot(time..., enums..., key; layout, size=(760, 420), dpi=440)
end

function plot_shared_distributions(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    methods = (:default, 5)
    cohorts = Dict(domain => shared_distribution_keys(data, domain, methods)
        for (domain, _) in (DOMAINS..., ("arc", "ARC-AGI-1")))
    mkpath(output)
    save_figure(shared_distribution_figure(data, cohorts), output,
        "combined_shared_solves_batch5_distributions")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_batch_shared_distributions.jl [output_dir]")
    plot_shared_distributions(ARGS...)
end
