using CSV, DataFrames
import ModelingToolkit

# The example unit has a map mismatch (baseline and shape), sensor noise, and all four health factors changed.
# Its logs come from the dynamic model; the analyses fit steady operating points.
@testset "Health of the example unit within 0.5 points" begin
    unit = GT.EXAMPLE_UNIT
    logs = joinpath(@__DIR__, "..", "assets", "logs")
    points(estimate, truth) = 100 .* abs.(estimate .- truth)

    # The committed logs are what the code writes, column by column. 1e-5 is about 0.004 standard deviations of the
    # best sensor and leaves room for other processors.
    mktempdir() do dir
        for unit in (GT.EXAMPLE_UNIT, GT.EXAMPLE_SEAL_UNIT), week in ("clean", "recent")
            GT.write_logs(unit, dir; weeks = (Symbol(week),))
            fresh, stored = (CSV.read(joinpath(d, "$(unit.name)_$week.csv"), DataFrame) for d in (dir, logs))
            @test nrow(stored) == 168 && names(stored) == names(fresh)
            for column in names(stored)
                scale = max(1.0, maximum(abs, stored[!, column]))          # closed vanes read 0 degrees
                @test maximum(abs, fresh[!, column] .- stored[!, column]) < 1e-5 * scale
            end
        end
    end
    # The raw ranking and the filter turn logged signals back into physical units with the scales of the sensor model.
    defaults = Dict(string(parameter) => ModelingToolkit.value(value) for (parameter, value) in ModelingToolkit.initial_conditions(GT.GasTurbineUnit(; name = :unit)))
    for (sensor, scale) in pairs(GT.SENSOR_SCALE)
        name = replace(string(sensor), "z_" => "s_")
        @test scale == only(value for (parameter, value) in defaults if endswith(parameter, name))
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
    # Can four sensors tell four factors apart? The standard error says so without a fit: 0.25 points gives a 95 %
    # interval of 0.5. A mix of factors that leaves every sensor unchanged would make it many times larger.
    uncertainty = GT.health_uncertainty(recent, baseline, GT.HEALTHY)
    println("Standard error in points:             ", round.(uncertainty; digits = 3))
    @test all(<(0.25), uncertainty)

    @test all(<(0.5), points(health, unit.health))
    @test maximum(points(without_baseline, unit.health)) > 0.5
end
