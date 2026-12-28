using GasTurbineEngineComponents
using Test

const GT = GasTurbineEngineComponents

# Runs everything by default. The groups are independent, so they can also be run
# separately, for example `Pkg.test(test_args = ["estimator"])`.
const GROUPS = isempty(ARGS) ? ["gas_properties", "maps", "rigs", "design_point", "weather", "field_run", "estimator", "estimation", "fleet", "fleet50", "seal_wear", "tracking"] : ARGS

include("../generated/tests.jl")
for group in GROUPS
    include("test_$group.jl")
end
