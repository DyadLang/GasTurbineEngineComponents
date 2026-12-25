# Gas-path health estimator for the GasTurbinePlant sensor log.
#
# Unscented Kalman filter on an augmented state
#     z = [engine states (8) ; fuel flow ; hcf ; hce ; htf ; hte]
# Process model: the compiled Dyad `EstimatorModel` (GasTurbineCore) integrated with fixed-step RK4.
# Health factors and fuel flow are random walks. Measurements: speed, CDP, CDT, EGT, MW, fuel flow.
# The guide vane position is a known input.
# Diagnosis: health deviations are matched against a fault-signature library, then a ramp is
# fitted to the matched signature to estimate onset time and magnitude.
#
# scripts/track_unit.jl reuses the engine model and the filter for a unit that wears over months.
#
#   julia +dyad-3.6.0 --project=scripts scripts/gt_fault_estimator.jl
using GasTurbineEngineComponents
using ModelingToolkit, DyadInterface, SymbolicIndexingInterface
using LinearAlgebra, Statistics, CSV, DataFrames, Printf
import Plots

const HEALTH_NAMES = ["hcf (compressor flow capacity)", "hce (compressor efficiency)",
                      "htf (turbine flow capacity)", "hte (turbine efficiency)"]

# ----------------------------------------------------------------------------------------------
# Process model built from the Dyad component
# ----------------------------------------------------------------------------------------------
struct EngineModel{F, G, S, P}
    f!::F                 # in-place RHS f!(du, u, p, t)
    obs::G                # observed sensor outputs
    pset!::S              # parameter setter [Wf, igv, p_amb, T_amb, hcf, hce, htf, hte, hsl]
    p::P                  # parameter object (mutated per call)
    u_nom::Vector{Float64}
    keep::Vector{Int}     # state indices used by the filter (absolute shaft angle excluded)
    iphi::Int
    dt::Float64
    igv::Base.RefValue{Float64}   # guide vane closure of the current step [deg]
    weather::Base.RefValue{NTuple{2, Float64}}   # ambient pressure [Pa] and temperature [K]
    buf::NTuple{6, Vector{Float64}}
end

function EngineModel(; dt = 0.01)
    @named est = GasTurbineEngineComponents.EstimatorModel()
    sys = simplify_model(est)
    prob = ODEProblem(sys, [], (0.0, 1.0))
    xs = unknowns(sys)
    iphi = findfirst(x -> occursin("spline₊phi", string(x)), xs)
    keep = setdiff(1:length(xs), iphi)
    obs = getsym(sys, [sys.core.y_N, sys.core.y_P3, sys.core.y_T3, sys.core.y_EGT, sys.core.y_Pe, sys.core.y_Wc])
    pset! = setp(sys, [sys.Wf_in, sys.igv_in, sys.p_in, sys.T_in, sys.hcf, sys.hce, sys.htf, sys.hte, sys.hsl])
    nx = length(xs)
    buf = ntuple(_ -> zeros(nx), 6)
    # Use the parameters of this problem as they are. A deepcopy would copy the map lookups in them
    # but leave their internal pointers on the originals, which can be freed.
    EngineModel(prob.f, obs, pset!, prob.p, copy(prob.u0), keep, iphi, dt, Ref(0.0), Ref((101325.0, 288.15)), buf)
end

# The rotor cooling flow factor is an optional last entry of θ.
set_inputs!(m::EngineModel, θ) = m.pset!(m.p, [θ[1], m.igv[], m.weather[]..., θ[2], θ[3], θ[4], θ[5], length(θ) == 6 ? θ[6] : 1.0])

"Integrate the engine model over T seconds from reduced state x with inputs θ = [Wf, hcf, hce, htf, hte] or [Wf, hcf, hce, htf, hte, hsl]."
function propagate!(m::EngineModel, x::AbstractVector, θ::AbstractVector, T)
    u, k1, k2, k3, k4, tmp = m.buf
    u[m.keep] .= x
    u[m.iphi] = 0.0
    set_inputs!(m, θ)
    dt = m.dt
    for _ in 1:round(Int, T / dt)
        m.f!(k1, u, m.p, 0.0)
        @. tmp = u + 0.5dt * k1; m.f!(k2, tmp, m.p, 0.0)
        @. tmp = u + 0.5dt * k2; m.f!(k3, tmp, m.p, 0.0)
        @. tmp = u + dt * k3;    m.f!(k4, tmp, m.p, 0.0)
        @. u += dt / 6 * (k1 + 2k2 + 2k3 + k4)
    end
    return u[m.keep]
end

"""
Steady operating point for inputs θ, by Newton's method from a nearby reduced state x. The Jacobian comes from finite
differences. This gives the state that `propagate!` settles to, in under a millisecond.
"""
function settle(m::EngineModel, x::AbstractVector, θ::AbstractVector; tol = 1e-9, maxiters = 30)
    u, du, du2 = m.buf[1], m.buf[2], m.buf[3]
    u[m.iphi] = 0.0
    set_inputs!(m, θ)
    x, s, n = copy(x), abs.(m.u_nom[m.keep]), length(x)
    J = zeros(n, n)
    for _ in 1:maxiters
        u[m.keep] .= x
        m.f!(du, u, m.p, 0.0)
        for (j, k) in enumerate(m.keep)
            step = 1e-7 * s[j]
            u[k] = x[j] + step
            m.f!(du2, u, m.p, 0.0)
            u[k] = x[j]
            J[:, j] .= (du2[m.keep] .- du[m.keep]) ./ 1e-7        # with respect to x / s
        end
        change = -(J \ du[m.keep])
        x .+= s .* change .* min(1, 0.1 / maximum(abs, change))   # at most 10 % per iteration
        maximum(abs, change) < tol && return x
    end
    error("no steady operating point found for fuel flow and health $θ")
end

"Outputs of the engine in SI units: shaft speed, P3, T3, EGT, power, rotor cooling flow."
function outputs(m::EngineModel, x::AbstractVector, θ::AbstractVector)
    u = m.buf[1]
    u[m.keep] .= x
    u[m.iphi] = 0.0
    set_inputs!(m, θ)
    return m.obs(ProblemState(; u = u, p = m.p, t = 0.0))
end

"Sensor vector in log units: [N rpm, P3 bar, T3 K, EGT K, Pe MW, Wf kg/s]."
function sensors(m::EngineModel, x::AbstractVector, θ::AbstractVector)
    y = outputs(m, x, θ)
    return [y[1] * 60 / 2pi, y[2] / 1e5, y[3], y[4], y[5] / 1e6, θ[1]]
end

# ----------------------------------------------------------------------------------------------
# Unscented Kalman filter (additive noise, scaled coordinates)
# ----------------------------------------------------------------------------------------------
function sigma_points(μ, P, γ)
    L = cholesky(Symmetric(P)).L
    n = length(μ)
    χ = Matrix{Float64}(undef, n, 2n + 1)
    χ[:, 1] = μ
    for i in 1:n
        χ[:, 1 + i] = μ + γ * L[:, i]
        χ[:, 1 + n + i] = μ - γ * L[:, i]
    end
    χ
end

"""
Measurement update of the state estimate (μ, P) with reading y, for the measurement function hmeas and noise
covariance R. Returns the new mean and covariance, the innovation and its normalized square.
"""
function ukf_update(μ, P, y, hmeas, R)
    n = length(μ)
    γ = sqrt(n)                                    # α = 1, κ = 0  (λ = 0)
    Wm = [0.0; fill(1 / (2n), 2n)]
    Wc = [2.0; fill(1 / (2n), 2n)]
    χ = sigma_points(μ, P, γ)
    Υ = reduce(hcat, (hmeas(χ[:, i]) for i in axes(χ, 2)))
    ŷ = Υ * Wm
    Dx = χ .- μ; Dy = Υ .- ŷ
    S = Dy * Diagonal(Wc) * Dy' + R
    C = Dx * Diagonal(Wc) * Dy'
    K = C / S
    r = y - ŷ
    P = P - K * S * K'
    return μ + K * r, (P + P') / 2, r, r' * (S \ r)
end

function run_ukf(m::EngineModel, df::DataFrame;
                 σ_h = 2.0e-4,         # health random walk per step (1 s)
                 σ_wf = 0.03,          # fuel-flow random walk per step [kg/s]
                 σ_x_rel = 2.0e-4,     # engine-state process noise (relative)
                 σ_h0 = 0.01,          # prior health uncertainty
                 R_diag = [0.5, 0.03, 1.0, 2.0, 0.5, 0.066] .^ 2)
    nxr = length(m.keep)
    n = nxr + 5
    ny = 6
    Δt = df.t_s[2] - df.t_s[1]

    # Initial engine state: settle the nominal model at the initially measured fuel flow
    Wf0 = mean(df.Wf_kgs[1:10])
    m.igv[] = df.IGV_deg[1]
    x0 = m.u_nom[m.keep]
    x0 = propagate!(m, x0, [Wf0, 1.0, 1.0, 1.0, 1.0], 60.0)
    z0 = [x0; Wf0; 1.0; 1.0; 1.0; 1.0]
    s = abs.(z0)                                   # scaling
    μ = z0 ./ s
    P = Diagonal([fill(1e-3, nxr); 0.1 / s[nxr + 1]; fill(σ_h0, 4)] .^ 2) |> Matrix
    Q = Diagonal([fill(σ_x_rel, nxr); σ_wf / s[nxr + 1]; fill(σ_h, 4)] .^ 2) |> Matrix
    R = Diagonal(R_diag) |> Matrix

    γ = sqrt(n)                                    # α = 1, κ = 0  (λ = 0)
    Wm = [0.0; fill(1 / (2n), 2n)]
    Wc = [2.0; fill(1 / (2n), 2n)]

    unscale(ξ) = ξ .* s
    fstep(ξ) = (z = unscale(ξ); [propagate!(m, z[1:nxr], z[nxr+1:end], Δt); z[nxr+1:end]] ./ s)
    hmeas(ξ) = (z = unscale(ξ); sensors(m, z[1:nxr], z[nxr+1:end]))

    N = nrow(df)
    Ymeas = Matrix(df[:, [:N_rpm, :P3_bar, :T3_K, :EGT_K, :Pe_MW, :Wf_kgs]])
    zhat = zeros(N, n); zstd = zeros(N, n); innov = zeros(N, ny); nis = zeros(N)

    for k in 1:N
        m.igv[] = df.IGV_deg[k]
        if k > 1                                   # ---- predict
            χ = sigma_points(μ, P, γ)
            χp = similar(χ)
            for i in axes(χ, 2)
                χp[:, i] = fstep(χ[:, i])
            end
            μ = χp * Wm
            D = χp .- μ
            P = D * Diagonal(Wc) * D' + Q
        end
        # ---- update
        μ, P, innov[k, :], nis[k] = ukf_update(μ, P, Ymeas[k, :], hmeas, R)
        μ[nxr+2:end] .= clamp.(μ[nxr+2:end], 0.8, 1.2)
        zhat[k, :] = unscale(μ)
        zstd[k, :] = sqrt.(max.(diag(P), 0.0)) .* s
    end
    return (; t = df.t_s, zhat, zstd, innov, nis, nxr)
end

# ----------------------------------------------------------------------------------------------
# Fault detection, isolation and onset estimation
# ----------------------------------------------------------------------------------------------
# Signature directions in health space [hcf, hce, htf, hte] (typical gas-path fault patterns)
const FAULT_LIBRARY = [
    "Compressor fouling"                        => [-1.0, -0.5, 0.0, 0.0],
    "Compressor erosion / blade damage"         => [-0.3, -1.0, 0.0, 0.0],
    "Turbine erosion / blade-tip damage"        => [0.0, 0.0, 0.8, -1.0],
    "Turbine fouling (deposits)"                => [0.0, 0.0, -1.0, -0.6],
    "Turbine nozzle damage (burn-through)"      => [0.0, 0.0, 1.0, -0.2],
    "Compressor + turbine (combined deterioration)" => [-0.6, -0.4, 0.4, -0.6],
]

"Ramp fit y ≈ a * clamp((t - t_on)/t_dev, 0, 1) by grid search over (t_on, t_dev)."
function fit_ramp(t, y)
    best = (Inf, 0.0, 0.0, 0.0)
    for t_on in t[1]:10.0:t[end]-60, t_dev in 10.0:10.0:900.0
        r = clamp.((t .- t_on) ./ t_dev, 0.0, 1.0)
        rr = dot(r, r); rr < 1e-9 && continue
        a = dot(r, y) / rr
        sse = sum(abs2, y .- a .* r)
        sse < best[1] && (best = (sse, a, t_on, t_dev))
    end
    return (a = best[2], t_on = best[3], t_dev = best[4])
end

function diagnose(est; baseline = (60.0, 300.0), final_window = 300.0, z_thresh = 3.0)
    t = est.t
    H = est.zhat[:, est.nxr+2:end]
    Hs = est.zstd[:, est.nxr+2:end]
    ib = findall(x -> baseline[1] <= x <= baseline[2], t)
    h_base = vec(mean(H[ib, :], dims = 1))
    dH = H .- h_base'
    iff = findall(x -> x >= t[end] - final_window, t)
    Δ = vec(mean(dH[iff, :], dims = 1))
    σΔ = vec(mean(Hs[iff, :], dims = 1))
    zscore = Δ ./ σΔ
    detected = any(abs.(zscore) .> z_thresh)

    scores = [(name, dot(normalize(v), normalize(Δ))) for (name, v) in FAULT_LIBRARY]
    sort!(scores, by = x -> -x[2])
    best = first(FAULT_LIBRARY[findfirst(p -> p.first == scores[1][1], FAULT_LIBRARY)])
    dir = normalize(Δ)
    proj = dH * dir                                   # deviation along the identified direction
    rf = fit_ramp(t, proj)
    # time at which the projected deviation first exceeds 3σ persistently (30 s)
    σproj = [sqrt(dot(dir .^ 2, Hs[k, :] .^ 2)) for k in eachindex(t)]
    flag = proj .> z_thresh .* σproj
    t_detect = NaN
    for k in 1:length(t)-30
        if all(flag[k:k+30])
            t_detect = t[k]; break
        end
    end
    return (; detected, Δ, σΔ, zscore, scores, best, proj, rf, t_detect, h_base)
end

function report(dg)
    println("\n================  GAS-PATH HEALTH ASSESSMENT  ================")
    for i in 1:4
        @printf("  %-32s  Δ = %+6.2f %%   (±%.2f %% 1σ, z = %+5.1f)\n",
                HEALTH_NAMES[i], 100dg.Δ[i], 100dg.σΔ[i], dg.zscore[i])
    end
    println("  Fault detected: ", dg.detected ? "YES" : "no")
    if dg.detected
        println("  Signature match (cosine similarity):")
        for (name, sc) in dg.scores
            @printf("     %-46s %+.3f\n", name, sc)
        end
        println("  ==> Isolated fault: ", dg.scores[1][1])
        @printf("  ==> Onset ≈ %.0f s, developed over ≈ %.0f s, first confirmed (3σ) at %.0f s\n",
                dg.rf.t_on, dg.rf.t_dev, dg.t_detect)
    end
    println("==============================================================\n")
end

# What `scripts/generate_sensor_data.jl` put into the default log: the turbine wears from 1430 s to 1790 s. Only the
# figure uses it.
injected_change(t) = clamp((t - 1430) / 360, 0, 1) .* (0.0, 0.0, 2.0, -2.5)

"Figure of the estimate; `truth(t)` gives the injected change of the four factors in percent, or is `nothing`"
function plot_results(est, df; file, truth = nothing)
    blue, ink, muted = "#257de0", "#191919", "#666666"
    t, n = est.t ./ 60, est.nxr + 1
    # The Dyad distribution of Plots draws with Plotly: one legend for the whole figure, and PNG files of 700 by 500.
    style = (; grid = :y, gridcolor = muted, gridalpha = 0.15, foreground_color_axis = muted, foreground_color_text = muted,
        titlefontcolor = ink, titlefontsize = 9, titlelocation = :left, tickfontsize = 7, guidefontsize = 7, guidefontcolor = muted,
        legend = (0.2, 0.81), legendfontsize = 7, foreground_color_legend = nothing, background_color_legend = nothing)
    titles = ("Compressor flow capacity [%]", "Compressor efficiency [%]", "Turbine flow capacity [%]", "Turbine efficiency [%]")
    health = map(enumerate(titles)) do (i, title)
        named(label) = i == 1 ? label : ""
        p = Plots.plot(t, 100 .* (est.zhat[:, n + i] .- 1); ribbon = 200 .* est.zstd[:, n + i], color = blue, lw = 2,
            fillalpha = 0.2, label = named("Estimate, ±2 standard deviations"), title, ylims = (-3.5, 3.5), style...)
        truth === nothing || Plots.plot!(p, t, [truth(x)[i] for x in est.t]; color = ink, lw = 1.5, ls = :dash, label = named("Injected"))
        p
    end
    measured(y, title) = Plots.plot(t, y; color = blue, lw = 0.8, label = "", title, xlabel = "Time [min]", style...)
    pl = Plots.plot(health..., measured(df.Pe_MW, "Measured power [MW]"), measured(df.EGT_K .- 273.15, "Measured exhaust temperature [°C]");
        layout = (3, 2), size = (700, 500), top_margin = 4Plots.mm)
    Plots.savefig(pl, file)
    return pl
end

const DEFAULT_LOG = joinpath(@__DIR__, "..", "data", "gt_field_sensor_data.csv")

function main(; datafile = DEFAULT_LOG, truth = datafile == DEFAULT_LOG ? injected_change : nothing,
                outdir = joinpath(@__DIR__, "..", "results"), plot = true, kwargs...)
    mkpath(outdir)
    df = CSV.read(datafile, DataFrame)
    m = EngineModel()
    est = run_ukf(m, df; kwargs...)
    dg = diagnose(est)
    report(dg)
    out = DataFrame(t_s = est.t,
        hcf = est.zhat[:, est.nxr+2], hce = est.zhat[:, est.nxr+3],
        htf = est.zhat[:, est.nxr+4], hte = est.zhat[:, est.nxr+5],
        hcf_std = est.zstd[:, est.nxr+2], hce_std = est.zstd[:, est.nxr+3],
        htf_std = est.zstd[:, est.nxr+4], hte_std = est.zstd[:, est.nxr+5],
        Wf_est = est.zhat[:, est.nxr+1], NIS = est.nis)
    CSV.write(joinpath(outdir, "gt_health_estimates.csv"), out)
    plot && plot_results(est, df; truth, file = joinpath(outdir, "gt_health_estimates.png"))
    return (; est, dg, df, m)
end

if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
