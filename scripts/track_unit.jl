# Health of one unit over half a year, from its hourly readings.
#
#   julia +dyad-3.6.0 --project=scripts scripts/track_unit.jl
#
# The unit starts clean. Its compressor fouls and its turbine erodes a little more every week, and from week 10 its
# seals wear. The filter of gt_fault_estimator.jl follows the five health factors reading by reading. At one reading an
# hour the engine is always settled, so the engine states are solved for instead of estimated, and the filter
# state is [measured fuel flow error; hcf; hce; htf; hte; hsl].
include("gt_fault_estimator.jl")
const GT = GasTurbineEngineComponents

const WEEKS = 26
const HEALTH_COLUMNS = ["comp_flow", "comp_eff", "turb_flow", "turb_eff", "seal_flow"]

"Health of the tracked unit in week k. Week 0 is the clean week for the baseline."
function worn_health(k)
    wear, seals = clamp((k - 1) / (WEEKS - 1), 0, 1), clamp((k - 9) / (WEEKS - 9), 0, 1)
    return (1 - 0.04wear, 1 - 0.015wear, 1 + 0.02wear, 1 - 0.02wear, 1 + 0.2seals)
end

"The tracked unit in week k: same baseline and map shape error throughout, weather from winter to summer"
unit_in_week(k) = GT.FleetUnit("week_" * lpad(k, 2, '0'), 9000 + k, (0.985, 1.012, 1.014, 0.989, 0.97),
    (-0.07, 0.012, 0.08, -0.015), worn_health(k), 14 - 10cos(2pi * k / 52), 14 - 10cos(2pi * k / 52))

"Write one log per week into `folder` and return their paths, the clean week first"
function write_history(folder)
    map(0:WEEKS) do k
        unit = unit_in_week(k)
        GT.write_log(joinpath(folder, unit.name * ".csv"), unit; week = k == 0 ? :clean : :recent)
    end
end

"""
    track_health(m, log, baseline; σ_h, σ_h0)

Follow the five health factors through the hourly readings of `log`. `σ_h` is how much a factor is expected to change from
one hour to the next, as a random walk. It sets the memory of the filter: a smaller value gives a smoother estimate that
lags more behind the wear.
"""
function track_health(m::EngineModel, log::DataFrame, baseline;
                      σ_h = [1e-4, 1e-4, 1e-4, 1e-4, 4e-4],
                      σ_h0 = [0.01, 0.01, 0.01, 0.01, 0.05])
    noise = GT.SENSOR_NOISE
    y = Matrix(log[:, [:z_P3, :z_T3, :z_EGT, :z_Pe, :z_Wc]])
    scale = collect(GT.SENSOR_SCALE)
    b = collect(baseline)
    μ, P = [0.0; ones(5)], Matrix(Diagonal([noise.Wf; σ_h0] .^ 2))
    x = m.u_nom[m.keep]
    estimate, std, nis = zeros(nrow(log), 5), zeros(nrow(log), 5), zeros(nrow(log))
    for k in 1:nrow(log)
        # Predict: the factors drift, and the error of the fuel flow reading is new every hour.
        P += Diagonal([0.0; σ_h .^ 2])
        μ[1] = 0.0
        P[1, :] .= 0.0
        P[:, 1] .= 0.0
        P[1, 1] = noise.Wf^2
        # Update with the five sensors
        m.igv[] = log.IGV[k]
        m.weather[] = (log.p_amb[k], log.T_amb[k])
        inputs(ξ) = [log.Wf[k] * (1 - ξ[1]); b .* ξ[2:6]]
        x = settle(m, x, inputs(μ))
        reading(ξ) = (θ = inputs(ξ); outputs(m, settle(m, x, θ), θ)[2:6] ./ scale)
        R = Matrix(Diagonal(([noise.z_P3, noise.z_T3, noise.z_EGT, noise.z_Pe, noise.z_Wc] .* y[k, :]) .^ 2))
        μ, P, _, nis[k] = ukf_update(μ, P, y[k, :], reading, R)
        estimate[k, :], std[k, :] = μ[2:6], sqrt.(diag(P)[2:6])
    end
    return (; estimate, std, nis)
end

"Mean of each week of hourly values"
weekly(values) = reduce(vcat, [mean(values[(168(k - 1) + 1):(168k), :]; dims = 1) for k in 1:(size(values, 1) ÷ 168)])

function track_unit(; folder = mktempdir())
    logs = write_history(folder)
    baseline = GT.fit_baseline(first(logs))
    history = reduce(vcat, [CSV.read(log, DataFrame) for log in logs[2:end]])
    seconds = @elapsed track = track_health(EngineModel(), history, baseline)
    truth = reduce(vcat, [collect(worn_health(k))' for k in 1:WEEKS])
    return (; baseline, track, truth, error = 100 .* (weekly(track.estimate) .- truth), seconds)
end

function plot_track(run, file)
    ink, muted = "#191919", "#666666"
    # The Dyad distribution of Plots draws with Plotly: one legend for the whole figure, and PNG files of 700 by 500.
    style = (; grid = :y, gridcolor = muted, gridalpha = 0.15, foreground_color_axis = muted, foreground_color_text = muted,
        titlefontcolor = ink, titlefontsize = 9, titlelocation = :left, tickfontsize = 7, guidefontsize = 7, guidefontcolor = muted,
        legend = (0.6, 0.2), legendfontsize = 8, foreground_color_legend = nothing, background_color_legend = nothing)
    weeks = (1:size(run.track.estimate, 1)) ./ 168
    panels = map(1:5) do i
        named(label) = i == 1 ? label : ""
        p = Plots.plot(weeks, 100 .* (run.track.estimate[:, i] .- 1); ribbon = 200 .* run.track.std[:, i], color = "#257de0", fillalpha = 0.2,
            lw = 2, label = named("Estimate, ±2 standard deviations"), title = uppercasefirst(GT.FACTOR_LABELS[i]) * " [%]", xlabel = i > 3 ? "Week" : "", style...)
        Plots.plot!(p, vec([0:(WEEKS - 1) 1:WEEKS]'), repeat(100 .* (run.truth[:, i] .- 1); inner = 2); color = ink, lw = 1.5, ls = :dash,
            label = named("Injected"))
    end
    figure = Plots.plot(panels..., Plots.plot(; framestyle = :none, style...); layout = (3, 2), size = (700, 500), top_margin = 4Plots.mm)
    mkpath(dirname(file))
    Plots.savefig(figure, file)
    return file
end

"Share of the hours in which the injected factor lies within two standard deviations of the estimate"
coverage(run) = vec(mean(abs.(run.track.estimate .- repeat(run.truth; inner = (168, 1))) .<= 2 .* run.track.std; dims = 1))

"Track the unit, print the result and write the table and the plot into `outdir`"
function report_track(; outdir = joinpath(@__DIR__, "..", "results"))
    run = track_unit()
    plot_track(run, joinpath(outdir, "health_track.png"))
    estimate = weekly(run.track.estimate)
    table = DataFrame(week = 1:WEEKS)
    for i in 1:5
        table[!, HEALTH_COLUMNS[i]] = round.(100 .* (estimate[:, i] .- 1); digits = 2)
        table[!, "true_" * HEALTH_COLUMNS[i]] = round.(100 .* (run.truth[:, i] .- 1); digits = 2)
    end
    final = GT.projected_loss(run.baseline, Tuple(estimate[end, :]))
    unit = unit_in_week(WEEKS)
    true_final = GT.projected_loss(unit.baseline, unit.health)
    CSV.write(joinpath(outdir, "health_track.csv"), table)
    show(stdout, table[[1:4:WEEKS; WEEKS], :]; allcols = true)
    @printf("\n\nLargest error of a weekly mean [points]: %s\n", join(round.(vec(maximum(abs, run.error; dims = 1)); digits = 2), "  "))
    @printf("Hours with the injected value inside the ±2 standard deviation band [%%]: %s\n", join(round.(Int, 100 .* coverage(run)), "  "))
    @printf("Projected loss in week %d: %.1f MW, heat rate %+.1f %%\n", WEEKS, final.MW, final.heat_rate_pct)
    @printf("With the injected factors: %.1f MW, heat rate %+.1f %%\n", true_final.MW, true_final.heat_rate_pct)
    @printf("Mean normalized innovation squared: %.1f for 5 sensors. %d readings took %.0f s\n", mean(run.track.nis), length(run.track.nis), run.seconds)
    return (; run..., final, true_final)
end

if abspath(PROGRAM_FILE) == @__FILE__
    report_track()
end
