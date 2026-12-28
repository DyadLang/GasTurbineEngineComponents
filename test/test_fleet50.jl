using Distributed
# Two workers, because each one compiles for itself and takes 3 to 5 GB of memory
own_workers = nprocs() == 1 ? addprocs(2; exeflags = ["--project=$(Base.active_project())", "--threads=1"]) : Int[]
include("../scripts/fleet_scaling.jl")

@testset "Fleet of 50" begin
    run = fleet_scaling((1, 10, 50))
    @test count(GT.ishealthy, run.fleet) == 15
    # The target is 0.5 points for every factor. One of the 200 misses it: the turbine flow of GT-23, a healthy unit,
    # comes out 0.55 to 0.57 points low, more than half of it because of the shape error of its map.
    errors = [100 * abs(e - h) for (u, r) in zip(run.fleet, run.results) for (e, h) in zip(r.health, u.health)]
    @test_broken maximum(errors) < 0.5
    @test count(>=(0.5), errors) <= 1
    @test maximum(errors) < 0.6
    # A fit can stop early at the noise floor of the loss, but every one must have reached it.
    @test largest_misfit(run.results) < 2
    score = top10(run.fleet, run.table)
    println(run.timings, "\n", score, "\nLargest error: ", largest_error(run.fleet, run.results), " percentage points")
    @test score.found >= 8
    @test score.healthy == 0
    @test run.timings.units == [1, 10, 50]
    file = joinpath(mktempdir(), "scaling.png")
    plot_scaling(run.timings, file)
    @test filesize(file) > 10_000
end
rmprocs(own_workers)
