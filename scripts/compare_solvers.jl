# Error and time of `UnitWeek` with each solver, with and without a stop at every hourly bend of its schedule. This
# gives the numbers for `UnitWeek` in docs/upgrade-3.6-validation.md.
#
#   julia +dyad-3.6.0 --project=scripts scripts/compare_solvers.jl
using GasTurbineEngineComponents, Printf
using DyadInterface: ODEAlg, rebuild_sol

function compare_solvers()
    # Every state of the model at the 168 records
    states(; options...) = reduce(hcat, rebuild_sol(UnitWeek(; options...))(3600.0 .* (1:168)).u)
    reference = states(; alg = ODEAlg.Rodas5P(), abstol = 1e-10, reltol = 1e-10)
    scale = maximum(abs, reference; dims = 2)
    for (stops, options) in (("with stops", (;)), ("without stops", (; tstops = Float64[]))),
            (name, alg) in (("Auto", ODEAlg.Auto()), ("AutoImplicit", ODEAlg.AutoImplicit()))
        found = states(; alg, options...)
        seconds = minimum(@elapsed(states(; alg, options...)) for _ in 1:3)
        @printf("%-13s %-14s largest relative error of a state %.1e, %.1f s with building the model\n",
            name, stops, maximum(abs.(found .- reference) ./ scale), seconds)
    end
end
compare_solvers()
