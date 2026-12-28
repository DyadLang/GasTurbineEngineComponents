# Reference values: heat capacity of dry air and of the products of methane burned at fuel-air ratio
# 0.022, from the species data of NASA TM-4513 (McBride, Gordon and Reno, 1993), in J/(kg K).
const CP_REFERENCE = [
    # T [K], fuel-air ratio, cp
    (250.0, 0.0, 1002.94), (300.0, 0.0, 1004.83), (700.0, 0.0, 1074.10), (1000.0, 0.0, 1140.68), (1400.0, 0.0, 1197.33),
    (700.0, 0.022, 1129.64), (900.0, 0.022, 1183.77), (1300.0, 0.022, 1260.62), (1623.15, 0.022, 1305.36),
]

@testset "Heat capacity" begin
    for (T, far, cp) in CP_REFERENCE
        @test GT.gas_cp(T, far) ≈ cp rtol = 3e-3
    end
    @test GT.gas_R(0.0) ≈ 287.05 rtol = 1e-4
end

@testset "Enthalpy, entropy and their inverses, far = $far" for far in (0.0, 0.0243)
    for T in (250.0, 288.15, 700.0, 1100.0, 1623.15, 1850.0)
        d = 0.01
        @test (GT.gas_h(T + d, far) - GT.gas_h(T - d, far)) / 2d ≈ GT.gas_cp(T, far) rtol = 1e-6
        @test (GT.gas_s(T + d, far) - GT.gas_s(T - d, far)) / 2d ≈ GT.gas_cp(T, far) / T rtol = 1e-6
        @test GT.gas_T(GT.gas_h(T, far), far) ≈ T rtol = 1e-9
    end
    for (T1, ratio) in ((288.15, 18.0), (263.15, 21.0), (1623.15, 1 / 16.7), (1300.0, 1 / 11))
        T2 = GT.gas_T_isentropic(T1, ratio, far)
        @test GT.gas_s(T2, far) - GT.gas_s(T1, far) ≈ GT.gas_R(far) * log(ratio) rtol = 1e-9
    end
    @test isnan(GT.gas_T_isentropic(-300.0, 18.0, far))   # a rejected solver step, not an error
end
