include("../scripts/track_unit.jl")

@testset "Health of a wearing unit over half a year" begin
    # The filter solves for the settled engine; it must be the state that the dynamic model runs into.
    m = EngineModel()
    x0, inputs = m.u_nom[m.keep], [12.5, 0.97, 0.99, 1.01, 0.985, 1.1]
    settled = settle(m, x0, inputs)
    @test propagate!(m, x0, inputs, 60.0) ≈ settled rtol = 1e-6

    outdir = mktempdir()
    run = report_track(; outdir)
    largest = vec(maximum(abs, run.error; dims = 1))
    println("Largest error of a weekly mean, in points: ", round.(largest; digits = 2))
    println("Mean normalized innovation squared, 5 sensors: ", round(mean(run.track.nis); digits = 2))
    @test size(run.track.estimate) == (168 * WEEKS, 5)
    @test all(<(0.5), largest)
    @test 4 < mean(run.track.nis) < 7
    # The map shape error makes the estimate about 5 % low.
    @test run.final.MW ≈ run.true_final.MW rtol = 0.1
    @test filesize(joinpath(outdir, "health_track.png")) > 10_000
    @test countlines(joinpath(outdir, "health_track.csv")) == WEEKS + 1
end
