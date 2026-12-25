using DyadInterface: symbolic_container
using SciMLBase

# Expected values come from a hand cycle calculation at the ISO design point.
@testset "Compressor rig settles at the design point" begin
    r = GT.TestCompressorRigTransient()
    m = symbolic_container(r)
    last(v) = r.sol[v][end]
    @test SciMLBase.successful_retcode(r.sol)
    @test last(m.comp.W) ≈ 600.0 rtol = 1e-3
    @test last(m.comp.PR) ≈ 18.0 rtol = 1e-3
    @test last(m.comp.T_out) ≈ 695.54 atol = 0.5
    @test last(m.comp.P_shaft) ≈ 252.23e6 rtol = 1e-3
end

@testset "Hot-section rig settles at the design point" begin
    r = GT.TestHotSectionRigTransient()
    m = symbolic_container(r)
    last(v) = r.sol[v][end]
    @test SciMLBase.successful_retcode(r.sol)
    @test last(m.comb.T) ≈ 1623.15 atol = 0.5
    @test last(m.exhaust.T) ≈ 887.38 atol = 0.5
    @test last(m.turb.W) ≈ 559.250 rtol = 1e-3
    @test last(m.turb.P_shaft) ≈ 506.04e6 rtol = 1e-3
    @test last(m.nozzle_bleed.W) ≈ 54.0 rtol = 1e-3
    @test last(m.rotor_bleed.W) ≈ 54.0 rtol = 1e-3
end

@testset "Open-loop engine" begin
    r = GT.TestCoreOpenLoopTransient()
    m = symbolic_container(r)
    P(t) = r.sol(t, idxs = m.core.y_Pe)
    @test SciMLBase.successful_retcode(r.sol)
    @test P(29.0) ≈ 250.0e6 rtol = 2e-3
    @test r.sol(29.0, idxs = m.core.y_N) ≈ 314.159 rtol = 1e-5
    @test P(80.0) > 1.04 * P(29.0)          # 5 % more fuel, more power
end

