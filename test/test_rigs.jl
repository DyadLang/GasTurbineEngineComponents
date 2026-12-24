using DyadInterface: symbolic_container
using SciMLBase

# Expected values come from a hand cycle calculation at the ISO design point.
@testset "Compressor rig settles at the design point" begin
    r = GT.TestCompressorRigTransient()
    m = symbolic_container(r)
    last(v) = r.sol[v][end]
    @test SciMLBase.successful_retcode(r.sol)
    @test last(m.comp.W) ≈ 130.0 rtol = 1e-3
    @test last(m.comp.PR) ≈ 15.0 rtol = 1e-3
    @test last(m.comp.T_out) ≈ 679.54 atol = 0.5
    @test last(m.comp.P_shaft) ≈ 51.11e6 rtol = 1e-3
end

@testset "Hot-section rig settles at the design point" begin
    r = GT.TestHotSectionRigTransient()
    m = symbolic_container(r)
    last(v) = r.sol[v][end]
    @test SciMLBase.successful_retcode(r.sol)
    @test last(m.comb.T) ≈ 1450.0 atol = 0.5
    @test last(m.exhaust.T) ≈ 828.31 atol = 0.5
    @test last(m.turb.W) ≈ 132.677 rtol = 1e-3
    @test last(m.turb.P_shaft) ≈ 94.86e6 rtol = 1e-3
end

@testset "Open-loop engine" begin
    r = GT.TestCoreOpenLoopTransient()
    m = symbolic_container(r)
    P(t) = r.sol(t, idxs = m.core.y_Pe)
    @test SciMLBase.successful_retcode(r.sol)
    @test P(29.0) ≈ 43.09e6 rtol = 2e-3
    @test r.sol(29.0, idxs = m.core.y_N) ≈ 314.159 rtol = 1e-5
    @test P(80.0) > 1.04 * P(29.0)          # 5 % more fuel, more power
end

