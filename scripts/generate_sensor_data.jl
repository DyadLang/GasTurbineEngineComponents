# Runs the one-hour FieldRun of GasTurbinePlant and writes a noisy 1 Hz sensor log.
# The log contains only what a plant historian would record: no health/fault information.
#
#   julia +dyad-3.6.0 --project=scripts scripts/generate_sensor_data.jl
using GasTurbineEngineComponents
using DyadInterface, ModelingToolkit
using CSV, DataFrames, Random

function generate_sensor_data(; outfile = joinpath(@__DIR__, "..", "data", "gt_field_sensor_data.csv"), seed = 20240611)
    res = GasTurbineEngineComponents.FieldRun()
    sol = res.sol
    m = symbolic_container(res)
    t = 0.0:1.0:3600.0
    clean(v) = [sol(ti, idxs = v) for ti in t]

    rng = Xoshiro(seed)
    n = length(t)
    # Sensor noise (1-sigma): speed 0.5 rpm, CDP 3 kPa, CDT 1 K, EGT 2 K, MW 0.5 MW, fuel 0.5 %
    N_rpm = clean(m.y_N) .* (60 / 2pi) .+ 0.5 .* randn(rng, n)
    P3_bar = (clean(m.y_P3) .+ 3000.0 .* randn(rng, n)) ./ 1e5
    T3_K = clean(m.y_T3) .+ 1.0 .* randn(rng, n)
    EGT_K = clean(m.y_EGT) .+ 2.0 .* randn(rng, n)
    Pe_MW = (clean(m.y_Pe) .+ 5.0e5 .* randn(rng, n)) ./ 1e6
    Wf = clean(m.y_Wf)
    Wf_kgs = Wf .* (1 .+ 0.005 .* randn(rng, n))
    Pset_MW = clean(m.y_Pset) ./ 1e6
    IGV_deg = clean(m.y_IGV)          # vane position, known from the actuator

    df = DataFrame(; t_s = collect(t), N_rpm, P3_bar, T3_K, EGT_K, Pe_MW, Wf_kgs, Pset_MW, IGV_deg)
    mkpath(dirname(outfile))
    CSV.write(outfile, df)
    return df, res
end

if abspath(PROGRAM_FILE) == @__FILE__
    generate_sensor_data()
end
