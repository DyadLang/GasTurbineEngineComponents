using DyadInterface: symbolic_container
using SciMLBase
include("../scripts/generate_sensor_data.jl")

@testset "Field run follows dispatch and reproduces the committed log" begin
    mktempdir() do dir
        df, r = generate_sensor_data(outfile = joinpath(dir, "log.csv"))
        m = symbolic_container(r)
        @test SciMLBase.successful_retcode(r.sol)
        for t in (250.0, 850.0, 1400.0, 2250.0, 2950.0, 3600.0)   # settled load, fault not developing
            @test r.sol(t, idxs = m.y_Pe) ≈ r.sol(t, idxs = m.y_Pset) atol = 2e4
        end
        log = CSV.read(joinpath(@__DIR__, "..", "data", "gt_field_sensor_data.csv"), DataFrame)
        @test names(log) == names(df)
        for c in names(df)
            @test maximum(abs, log[!, c] - df[!, c]) < 1e-3
        end
    end
end

