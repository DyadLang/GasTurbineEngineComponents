include("../scripts/build_maps.jl")
using BlockComponents, CSV, DataFrames, DyadData
const INTERP = BlockComponents.InterpolationDimension.LinearInterpolationDimension()

"The lookup the model uses, from a committed table"
function lookup(file)
    t = DyadData.DyadInterpolationTable2D("dyad://GasTurbineEngineComponents/maps/$file"; axis1_name = "speed", axis2_name = "x", data_name = "value")
    return BlockComponents.dataset_interpolation(INTERP, t["speed"], INTERP, t["x"], t["value"])
end

@testset "Committed tables come from the source maps" begin
    mktempdir() do dir
        build_maps(target = dir)
        for f in readdir(dir)
            @test read(joinpath(dir, f), String) == read(joinpath(TARGET, f), String)
        end
    end
end

@testset "Tables are 1 at the design point" begin
    for f in ("compressor_flow", "compressor_efficiency", "turbine_flow", "turbine_efficiency")
        @test lookup("$f.csv")(1.0, 1.0) ≈ 1.0 atol = 1e-6
    end
end

# At the points printed in the source files, scaled by hand, the lookup returns the source value.
@testset "Tables reproduce points of the source maps" begin
    flow, eff = lookup("compressor_flow.csv"), lookup("compressor_efficiency.csv")
    text = read(joinpath(SOURCE, "HPC.map"), String)
    n, W = read_table(text, "TB_Wc", "NcorrMap", "WcorrMap"; alpha = 90)
    _, eta = read_table(text, "TB_eff", "NcorrMap", "effAdiabMap"; alpha = 90)
    _, PR = read_table(text, "TB_PR", "NcorrMap", "PratioMap"; alpha = 90)
    for i in findall(n -> 0.9 <= n <= 1.05, n), j in 3:9
        x = (PR[i, j] - 1) / (22 * n[i]^3)
        @test flow(n[i], x) ≈ W[i, j] / 206.0 rtol = 2e-3
        @test eff(n[i], x) ≈ eta[i, j] / 0.852 rtol = 2e-3
    end
    flow, eff = lookup("turbine_flow.csv"), lookup("turbine_efficiency.csv")
    @test flow(0.9, 0.5) ≈ 30.014 / 30.145 rtol = 1e-4       # speed 90, pressure ratio 3
    @test eff(1.1, 1.5) ≈ 0.9259 / 0.9328 rtol = 1e-3        # speed 110, pressure ratio 7
end
