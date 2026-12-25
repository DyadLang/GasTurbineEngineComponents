using CSV

@testset "Seal wear as a fifth health factor" begin
    unit = GT.EXAMPLE_SEAL_UNIT
    logs = joinpath(@__DIR__, "..", "assets", "logs")
    clean, recent = joinpath.(logs, ("example_seals_clean.csv", "example_seals_recent.csv"))
    clean_engine = ntuple(_ -> 1.0, 5)

    # Can the readings tell the factors apart? A standard error of 0.25 points gives a 95 % interval of 0.5.
    uncertainty(; kwargs...) = GT.health_uncertainty(recent, clean_engine, clean_engine; kwargs...)
    four = uncertainty(; sensors = GT.LOG_SENSORS, n_factors = 4)
    five_without_meter = uncertainty(; sensors = GT.LOG_SENSORS, n_factors = 5)
    five = uncertainty()
    println("Standard errors in points, four factors from four sensors: ", round.(four; digits = 3))
    println("Standard errors in points, five factors from four sensors: ", round.(five_without_meter; digits = 3))
    println("Standard errors in points, five factors with the cooling flow reading: ", round.(five; digits = 3))
    @test all(<(0.25), four)
    @test five_without_meter[5] > 5                      # no estimate of seal wear without the flow meter
    @test all(<(0.25), five)

    baseline = GT.fit_baseline(clean)
    health = GT.estimate_health(recent, baseline)
    error = 100 .* (health .- unit.health)
    println("Error in points: ", round.(error; digits = 2))
    @test length(health) == 5
    @test maximum(abs, error) < 0.5

    # Without the meter the four-factor estimate still fits, and calls the seal wear turbine wear.
    mktempdir() do dir
        clean4, recent4 = (GT.edit_log(joinpath(dir, basename(log)), log, "z_Wc", nothing) for log in (clean, recent))
        health4 = GT.estimate_health(recent4, GT.fit_baseline(clean4))
        error4 = 100 .* (health4 .- unit.health[1:4])
        println("Error in points of four factors without the flow meter: ", round.(error4; digits = 2))
        @test maximum(abs, error4[1:2]) < 0.5
        @test error4[3] > 0.5
    end
end
