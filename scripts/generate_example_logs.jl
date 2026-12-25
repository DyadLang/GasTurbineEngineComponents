# Rewrites assets/logs/example_clean.csv and example_recent.csv, the default data of BaselineFit and HealthEstimate.
#
#   julia +dyad-3.6.0 --project=scripts scripts/generate_example_logs.jl
using GasTurbineEngineComponents, CSV
const GTE = GasTurbineEngineComponents
GTE.write_logs(GTE.EXAMPLE_UNIT, joinpath(@__DIR__, "..", "assets", "logs"))
