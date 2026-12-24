module GasTurbineEngineComponents

using ModelingToolkit: @register_symbolic

include("gas_properties.jl")
include("../generated/module.jl")

end # module GasTurbineEngineComponents
