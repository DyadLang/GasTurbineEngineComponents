# Working fluid: ideal gas with temperature-dependent heat capacity.
#
# One number selects the gas: `far`, the fuel-air ratio. `far = 0` is dry air; larger values are the
# products of burning methane in air with excess oxygen. The mixture of species is linear in `far`, so
#     cp(T, far) = (cp_air(T) + far * cp_fuel(T)) / (1 + far)
# holds exactly, with cp_fuel the change in heat capacity per kg of fuel burned.
#
# The two polynomials (in T/1000 K, giving J/(kg K)) are least-squares fits over 240-1900 K to the
# species data of McBride, Gordon and Reno, NASA TM-4513 (1993). Largest error: 0.3 %.
# Enthalpy is zero at 298.15 K, where the fuel's lower heating value is defined.
const CP_AIR = (1085.433, -679.333, 1794.942, -1622.554, 665.132, -103.754)
const CP_FUEL = (1591.604, 6285.015, -9474.824, 9466.137, -4460.611, 779.218)
const R_AIR = 287.048
const R_FUEL = 518.277
const T_REFERENCE = 298.15

# A solver may try a state outside the physical range. NaN makes it reject that step and shorten it,
# where an error would end the run.
positive_or_nan(x) = x > 0 ? x : oftype(x, NaN)

cp_coefficients(far) = map((a, f) -> (a + far * f) / (1 + far), CP_AIR, CP_FUEL)

"Gas constant of the mixture [J/(kg K)]"
gas_R(far) = (R_AIR + far * R_FUEL) / (1 + far)

"Specific heat capacity at constant pressure [J/(kg K)]"
gas_cp(T, far) = evalpoly(T / 1000, cp_coefficients(far))

function enthalpy_integral(T, c)
    t = T / 1000
    return 1000 * t * evalpoly(t, (c[1], c[2] / 2, c[3] / 3, c[4] / 4, c[5] / 5, c[6] / 6))
end

"Specific enthalpy relative to 298.15 K [J/kg]"
function gas_h(T, far)
    c = cp_coefficients(far)
    return enthalpy_integral(T, c) - enthalpy_integral(T_REFERENCE, c)
end

"Integral of cp/T, the temperature part of the specific entropy [J/(kg K)]"
function gas_s(T, far)
    c = cp_coefficients(far)
    t = positive_or_nan(T / 1000)
    return c[1] * log(t) + t * evalpoly(t, (c[2], c[3] / 2, c[4] / 3, c[5] / 4, c[6] / 5))
end

# Both inversions use Newton's method with a fixed number of steps. That is enough for full
# precision over the range of the engine, and it lets derivatives pass through.
const NEWTON_STEPS = 5

"Temperature after an isentropic change of pressure from `T1` by the ratio `p2/p1`"
function gas_T_isentropic(T1, p_ratio, far)
    pressure_ratio = positive_or_nan(p_ratio)
    s2 = gas_s(T1, far) + gas_R(far) * log(pressure_ratio)
    T = T1 * pressure_ratio^(0.97 * gas_R(far) / gas_cp(T1, far))
    for _ in 1:NEWTON_STEPS
        T -= (gas_s(T, far) - s2) * T / gas_cp(T, far)
    end
    return T
end

"Temperature at which the gas has specific enthalpy `h`"
function gas_T(h, far)
    T = T_REFERENCE + h / 1100
    for _ in 1:NEWTON_STEPS
        T -= (gas_h(T, far) - h) / gas_cp(T, far)
    end
    return T
end

@register_symbolic gas_R(far::Real)
@register_symbolic gas_cp(T::Real, far::Real)
@register_symbolic gas_h(T::Real, far::Real)
@register_symbolic gas_s(T::Real, far::Real)
@register_symbolic gas_T_isentropic(T1::Real, pressure_ratio::Real, far::Real)
@register_symbolic gas_T(h::Real, far::Real)
