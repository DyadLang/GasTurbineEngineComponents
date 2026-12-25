# Rewrites assets/logs/example_*.csv, the default data of BaselineFit and HealthEstimate, and example_seals_*.csv,
# the default data of BaselineFitWithSeals and HealthEstimateWithSeals.
#
#   julia +dyad-3.6.0 --project=scripts scripts/generate_example_logs.jl
using GasTurbineEngineComponents, CSV
const GTE = GasTurbineEngineComponents
foreach((GTE.EXAMPLE_UNIT, GTE.EXAMPLE_SEAL_UNIT)) do unit
    GTE.write_logs(unit, joinpath(@__DIR__, "..", "assets", "logs"))
end
