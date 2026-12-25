using DyadInterface: symbolic_container
using SciMLBase

# The reason for this repository: at the same load, a hot day and a fouled compressor look alike in
# the exhaust temperature. Each change is ramped in during the run, so before and after come from
# the same simulation. The limit of 6 K is three standard deviations of the exhaust-temperature sensor.
@testset "$name raises exhaust temperature at equal load" for (name, analysis) in (
    "Hot day" => GT.HotDayAtEqualLoad,
    "Fouled compressor" => GT.FouledCompressorAtEqualLoad,
)
    r = analysis()
    m = symbolic_container(r)
    before(v) = r.sol(95.0, idxs = v)
    after(v) = r.sol(600.0, idxs = v)
    @test SciMLBase.successful_retcode(r.sol)
    @test before(m.y_Pe) ≈ 175.0e6 rtol = 1e-3
    @test after(m.y_Pe) ≈ before(m.y_Pe) rtol = 1e-3
    @test after(m.y_EGT) - before(m.y_EGT) > 6.0
    @info "$name at equal load" ΔEGT_K = after(m.y_EGT) - before(m.y_EGT) ΔWf_pct = 100 * (after(m.y_Wf) / before(m.y_Wf) - 1)
end
