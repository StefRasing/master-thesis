# julia --project=. experiments/plot_phalcon_batch_paired_folds.jl [output_dir]
# Matched problem/fold/repetition records solved by default Phalcon and Batch 5.
include("plot_phalcon_batch_shared_distributions.jl")

# Linear around zero, logarithmic in magnitude outside the central interval.
function signed_log(value, linear_threshold)
    magnitude = abs(value)
    magnitude <= linear_threshold && return value / linear_threshold
    return sign(value) * (1 + log10(magnitude / linear_threshold))
end

function paired_fold_figure(data)
    domains = (("strings", "Strings"), ("bitvectors", "Bit-vectors"), ("arc", "ARC-AGI-1"))
    methods = (:default, 5)
    cohorts = Dict(domain => shared_distribution_keys(data, domain, methods)
        for (domain, _) in domains)
    panels = Plots.Plot[]
    for field in (:seconds, :programs)
        linear_threshold = field === :seconds ? 0.001 : 10.0
        maximum_magnitude = field === :seconds ? 1000.0 : 10_000_000.0
        # Label every second decade on either side of zero.
        magnitudes = field === :seconds ? 10.0 .^ (-3:2:3) : 10.0 .^ (1:2:7)
        tick_values = [-reverse(magnitudes); 0; magnitudes]
        labels = if field === :seconds
            [value == 0 ? "0" : @sprintf("%+gs", value) for value in tick_values]
        else
            [value == 0 ? "0" : string(value < 0 ? "−" : "+",
                abs(value) < 1000 ? @sprintf("%g", abs(value)) :
                abs(value) < 1_000_000 ? @sprintf("%gk", abs(value) / 1000) :
                @sprintf("%gM", abs(value) / 1_000_000)) for value in tick_values]
        end
        transform(value) = signed_log(value, linear_threshold)
        limit = transform(maximum_magnitude)
        for (domain, title) in domains
            ordered = sort(cohorts[domain]; by=key ->
                (getproperty(data[domain, :default][key[1], key[2]][key[3]], field), key))
            differences = [getproperty(data[domain, :default][run, problem][fold], field) -
                getproperty(data[domain, 5][run, problem][fold], field)
                for (run, problem, fold) in ordered]
            @assert all(value -> isfinite(value) && abs(value) <= maximum_magnitude, differences)
            ax = panel(field === :seconds ? "$title (n=$(length(ordered)))" : "";
                ylabel=domain == "strings" ?
                    (field === :seconds ? "Time improvement (s)" : "Enumeration improvement") : "",
                xlabel=field === :programs ? "Problem-fold (sorted by default)" : "",
                xlims=(0.5, length(ordered) + 0.5), xticks=false,
                ylims=(-limit, limit), yticks=(transform.(tick_values), labels),
                legend=false, tickfontsize=7, guidefontsize=8, titlefontsize=8,
                top_margin=2mm, bottom_margin=4mm, left_margin=4mm, right_margin=1mm)
            hline!(ax, [0]; color="#888888", linewidth=0.7, label=false)
            scatter!(ax, eachindex(ordered), transform.(differences);
                color=COLORS[1], marker=:circle, markersize=1.7,
                markeralpha=0.45, markerstrokewidth=0, label=false)
            push!(panels, ax)
        end
    end
    key = plot(; framestyle=:none, ticks=nothing, showaxis=false, legend=false,
        xlims=(0, 1), ylims=(0, 1), margins=0mm)
    annotate!(key, 0.5, 0.65, Plots.text(
        "Default Phalcon − Batch 5 · positive values favor Batch 5",
        7, :black, :center; family="Helvetica"))
    annotate!(key, 0.5, 0.15, Plots.text(
        "Symmetric log scale · linear near zero",
        6, :black, :center; family="Helvetica"))
    layout = grid(3, 1; heights=[0.45, 0.45, 0.10])
    layout[1, 1] = grid(1, 3)
    layout[2, 1] = grid(1, 3)
    return plot(panels..., key; layout, size=(760, 420), dpi=440)
end

function plot_paired_folds(output=joinpath(BATCH_ROOT, "plots"))
    data = add_default!(load_batch(BATCH_ROOT), BATCH_BASELINE)
    add_batch_arc!(data)
    mkpath(output)
    save_figure(paired_fold_figure(data), output, "combined_shared_solves_batch5_improvement")
end

if abspath(PROGRAM_FILE) == @__FILE__
    length(ARGS) <= 1 || error("Usage: plot_phalcon_batch_paired_folds.jl [output_dir]")
    plot_paired_folds(ARGS...)
end
