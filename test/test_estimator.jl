include("../scripts/gt_fault_estimator.jl")

# The fault is +2 % turbine flow capacity and -2.5 % turbine efficiency, complete by 1790 s.
# 400 s of the log after that is enough for the filter to find it from a healthy start.
@testset "Estimator recovers the injected fault within 0.5 points" begin
    log = CSV.read(joinpath(@__DIR__, "..", "data", "gt_field_sensor_data.csv"), DataFrame)
    est = run_ukf(EngineModel(), log[1801:2200, :])
    h = vec(mean(est.zhat[(end - 99):end, (est.nxr + 2):end], dims = 1))
    @test h ≈ [1.0, 1.0, 1.02, 0.975] atol = 0.005 norm = x -> maximum(abs, x)
end
