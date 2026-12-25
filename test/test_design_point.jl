using DyadInterface: symbolic_container
using SciMLBase

# The engine on exhaust-temperature control at ISO conditions, then on a day that is 20 K hotter.
# Design targets: 250 MW, pressure ratio 18, 600 kg/s of air, 1350 °C at the turbine inlet, exhaust between
# 600 and 620 °C, 15 to 20 % cooling air. The fuel flow comes from a cycle calculation.
@testset "Design point and base load on a hot day" begin
    r = GT.HotDayAtBaseLoad()
    m = symbolic_container(r)
    iso(v) = r.sol(95.0, idxs = v)
    hot(v) = r.sol(600.0, idxs = v)
    @test SciMLBase.successful_retcode(r.sol)
    @test iso(m.y_Pe) ≈ 250.0e6 rtol = 0.02
    @test iso(m.y_EGT) - 273.15 ≈ 614.2 rtol = 0.02
    @test iso(m.y_Wf) ≈ 13.25 rtol = 0.02
    @test iso(m.core.comp.PR) ≈ 18.0 rtol = 0.02
    @test iso(m.core.comp.W) ≈ 600.0 rtol = 0.02
    @test iso(m.core.comb.T) - 273.15 ≈ 1350.0 rtol = 0.02
    @test 600.0 < iso(m.y_EGT) - 273.15 < 620.0
    @test 0.15 < (iso(m.core.nozzle_bleed.W) + iso(m.core.rotor_bleed.W)) / iso(m.core.comp.W) < 0.20
    # Energy balance of the whole engine, from its inlet to the exhaust duct. The target for the fuel flow is a
    # calculated value; this ties it to the power and the exhaust temperature.
    c = m.core
    heat_in = iso(c.comp.port_a.H_flow) + iso(c.comb.Q_rel)
    @test heat_in ≈ iso(c.gen.tau_e * c.gen.w) + iso(c.exhaust.port_a.H_flow) rtol = 1e-4
    # Hot day: exhaust temperature stays on its limit and power falls
    @test hot(m.y_EGT) ≈ hot(m.ctrl.EGT_lim) atol = 0.5
    @test hot(m.y_Pe) < 0.95 * iso(m.y_Pe)
    @info "Design point" P_MW = iso(m.y_Pe) / 1e6 EGT_C = iso(m.y_EGT) - 273.15 Wf = iso(m.y_Wf) PR = iso(m.core.comp.PR) P_hot_MW = hot(m.y_Pe) / 1e6
end
