using CSV, DataFrames

# The example unit has a map mismatch (baseline and shape), sensor noise, and all four health factors changed.
# Its logs come from the dynamic model; the analyses fit steady operating points.
@testset "Health of the example unit within 0.5 points" begin
    unit = GT.EXAMPLE_UNIT
    logs = joinpath(@__DIR__, "..", "assets", "logs")
    points(estimate, truth) = 100 .* abs.(estimate .- truth)

    mktempdir() do dir
        GT.write_logs(unit, dir; weeks = (:clean,))
        fresh, stored = (Matrix(CSV.read(joinpath(d, "example_clean.csv"), DataFrame)) for d in (dir, logs))
        @test size(stored, 1) == 168
        @test fresh ≈ stored rtol = 1e-5
    end

    result = BaselineFit()
    @test Symbol(result.r.retcode) === :Success
    baseline = Tuple(collect(result.r))
    # Residual in units of sensor noise, to catch a gross misfit. Noise alone gives 1.18 here, because fuel flow is
    # an input with noise of its own; the map shape error, which the model cannot follow, brings it to 1.32.
    @test result.r.original.objective / sqrt(4 * 168) < 2

    recent = joinpath(logs, "example_recent.csv")
    health = GT.estimate_health(recent, baseline)
    without_baseline = GT.estimate_health(recent, GT.HEALTHY)
    println("Error in points with the baseline:    ", round.(100 .* (health .- unit.health); digits = 2))
    println("Error in points without the baseline: ", round.(100 .* (without_baseline .- unit.health); digits = 2))
    @test all(<(0.5), points(health, unit.health))
    @test maximum(points(without_baseline, unit.health)) > 0.5
end
