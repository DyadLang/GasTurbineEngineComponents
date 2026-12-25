include("../scripts/fleet_demo.jl")

@testset "Fleet of 10" begin
    demo = fleet_demo(; outdir = mktempdir())
    show(stdout, rounded(demo.before); allrows = true, allcols = true)
    println("\n\nAfter fouling the compressor of ", demo.fouled)
    show(stdout, rounded(demo.after); allrows = true, allcols = true)
    println("\n\nLargest error of a health factor: ", largest_error(demo.fleet_after, demo.results_after), " percentage points")

    # Every injected fault is recovered within 0.5 percentage points: fouling, erosion, both, and none.
    kinds = Set((u.health[1] < 1, u.health[3] > 1) for u in demo.fleet)
    @test length(kinds) == 4
    @test largest_error(demo.fleet, demo.results) < 0.5
    @test largest_error(demo.fleet_after, demo.results_after) < 0.5
    @test largest_misfit(demo.results_after) < 2

    # The healthy unit that was fouled climbs into the top 3 by the model, and exhaust temperature does not show it.
    row(table) = only(eachrow(table[table.unit .== demo.fouled, :]))
    @test row(demo.before).rank > 3
    @test row(demo.after).rank <= 3
    @test row(demo.after).exhaust_rank > 3
end
