# Synthetic fleet, health estimation of its units, and the maintenance ranking.
#
# Every unit has three sets of four factors, always in this order: compressor flow capacity, compressor
# efficiency, turbine flow capacity, turbine efficiency. A unit with a flow meter in its rotor cooling line has a
# fifth baseline and health factor, the rotor cooling flow. It grows when the seals wear.
#   baseline  how this unit differs from the reference maps when it is clean
#   health    what has changed since (1 = clean)
#   tilt      a small change of map shape that the estimator knows nothing about
using Random: Xoshiro, shuffle!
using DyadData: DyadTimeseries
using DyadInterface: rebuild_sol, symbolic_container

const FACTORS = (:cf, :ce, :tf, :te, :sl)
const FACTOR_LABELS = ["compressor flow capacity", "compressor efficiency", "turbine flow capacity", "turbine efficiency", "rotor cooling flow (seals)"]
const LOG_SENSORS = ["z_P3", "z_T3", "z_EGT", "z_Pe"]
const COOLING_FLOW_SENSOR = "z_Wc"
# What the logged signals are divided by, `s_*` in GasTurbineUnit [Pa, K, K, W, kg/s]
const SENSOR_SCALE = (z_P3 = 4559.6, z_T3 = 1.7388, z_EGT = 2.2185, z_Pe = 1.25e6, z_Wc = 0.54)
const HEALTHY = (1.0, 1.0, 1.0, 1.0)

# Relative standard deviation of each logged quantity. Ambient conditions and vane position are logged as they are.
const SENSOR_NOISE = (Wf = 0.005, z_P3 = 0.0025, z_T3 = 0.0025, z_EGT = 0.0025, z_Pe = 0.005, z_Wc = 0.01)

factors(prefix, values) = NamedTuple{Symbol.(prefix, "_", FACTORS[1:length(values)])}(Tuple(values))
uniform(rng, lo, hi) = lo + (hi - lo) * rand(rng)

"One unit of the synthetic fleet. `T_clean` and `T_recent` are the mean temperatures [degC] of its two weeks."
struct FleetUnit
    name::String
    seed::Int
    baseline::Tuple{Vararg{Float64}}
    tilt::NTuple{4, Float64}
    health::Tuple{Vararg{Float64}}
    T_clean::Float64
    T_recent::Float64
end

with_health(u::FleetUnit, health) =
    FleetUnit(u.name, u.seed, u.baseline, u.tilt, Tuple(health), u.T_clean, u.T_recent)
ishealthy(u::FleetUnit) = all(==(1), u.health)
has_flow_meter(u::FleetUnit) = length(u.baseline) == 5

"""
    random_fault(rng)

Fouling, erosion or both, with equal chance. Fouling takes 1 to 5 % of the compressor flow and 0.5 to 2 % of its
efficiency. Erosion adds 1 to 3 % to the turbine flow and takes 1 to 3 % of its efficiency.
"""
function random_fault(rng)
    kind = rand(rng, (:fouling, :erosion, :both))
    fouling = (1 - uniform(rng, 0.01, 0.05), 1 - uniform(rng, 0.005, 0.02))
    erosion = (1 + uniform(rng, 0.01, 0.03), 1 - uniform(rng, 0.01, 0.03))
    kind === :fouling && return (fouling..., 1.0, 1.0)
    kind === :erosion && return (1.0, 1.0, erosion...)
    return (fouling..., erosion...)
end

"""
    make_fleet(n_healthy, n_degraded; seed)

Fleet with a random order of healthy and degraded units. Each baseline factor is off by 1 to 2 % either way, and
the shape of the maps by up to 10 % of flow per unit of speed and 2 % of efficiency per unit of pressure coordinate.
"""
function make_fleet(n_healthy, n_degraded; seed)
    n = n_healthy + n_degraded
    degraded = shuffle!(Xoshiro(seed), [falses(n_healthy); trues(n_degraded)])
    return map(1:n) do i
        unit_seed = 1000 * seed + i
        rng = Xoshiro(unit_seed)
        baseline = ntuple(_ -> 1 + rand(rng, (-1, 1)) * uniform(rng, 0.01, 0.02), 4)
        tilt = ntuple(k -> uniform(rng, -1, 1) * (isodd(k) ? 0.1 : 0.02), 4)
        fault = random_fault(rng)
        T_clean, T_recent = uniform(rng, 0, 28), uniform(rng, 0, 28)
        FleetUnit("GT-" * lpad(i, 2, '0'), unit_seed, baseline, tilt, degraded[i] ? fault : HEALTHY, T_clean, T_recent)
    end
end

# The unit behind assets/logs/example_*.csv: fouled and eroded, with a warmer recent week.
const EXAMPLE_UNIT = FleetUnit("example", 7, (1.015, 0.988, 0.985, 1.012), (0.08, -0.015, -0.06, 0.01), (0.96, 0.988, 1.02, 0.98), 8.0, 22.0)

# The unit behind assets/logs/example_seals_*.csv: the same wear, and seals that pass 20 % more rotor cooling air.
const EXAMPLE_SEAL_UNIT = FleetUnit("example_seals", 8, (EXAMPLE_UNIT.baseline..., 1.04), EXAMPLE_UNIT.tilt, (EXAMPLE_UNIT.health..., 1.2), 8.0, 22.0)

"Hourly weather and load setpoint of one week: slow weather, a daily temperature cycle, and day and night load."
function make_schedule(rng; T_mean)
    day, night = 230.0e6 + 15.0e6 * randn(rng), 175.0e6 + 8.0e6 * randn(rng)
    swing = uniform(rng, 3, 7)
    drift_T = drift_p = 0.0
    return map(0:168) do hour
        drift_T = 0.97 * drift_T + 0.5 * randn(rng)
        drift_p = 0.98 * drift_p + 60 * randn(rng)
        h = mod(hour, 24)
        working = clamp(min((h - 6) / 2, (22 - h) / 2), 0, 1)
        (timestamp = 3600.0 * hour,
            p_amb = 101325 + drift_p,
            T_amb = 273.15 + T_mean + drift_T + swing * cos(2pi * (h - 15) / 24),
            P_set = night + (day - night) * working + 4.0e6 * randn(rng))
    end
end

file_uri(path) = "file://" * abspath(path)

function write_table(path, rows)
    mkpath(dirname(path))
    open(path, "w") do io
        println(io, join(keys(first(rows)), ","))
        foreach(row -> println(io, join(values(row), ",")), rows)
    end
    return path
end

"""
    write_log(path, unit; week)

Simulate one week of a unit (`week` is `:clean` or `:recent`) and write its noisy hourly log to `path`. The data
comes from the dynamic model under its own control, the estimator uses steady operating points.
"""
function write_log(path, unit::FleetUnit; week)
    rng = Xoshiro(10 * unit.seed + (week === :clean ? 1 : 2))
    schedule = make_schedule(rng; T_mean = week === :clean ? unit.T_clean : unit.T_recent)
    schedule_file = write_table(path * ".schedule", schedule)
    health = week === :clean ? HEALTHY : unit.health
    model = ScheduledUnit(; name = :ScheduledUnit, schedule_file = file_uri(schedule_file),
        factors("b", unit.baseline)..., factors("h", health)..., factors("tilt", unit.tilt)...)
    result = UnitWeek(; model)
    rm(schedule_file)
    sol = rebuild_sol(result)
    m = symbolic_container(result).plant.unit
    signals = (IGV = sol[m.igv], Wf = sol[m.Wf], z_P3 = sol[m.z_P3], z_T3 = sol[m.z_T3], z_EGT = sol[m.z_EGT], z_Pe = sol[m.z_Pe])
    # The first record is left out: the simulation starts there and has not settled.
    rows = map(2:length(schedule)) do k
        readings = map(keys(signals), values(signals)) do name, values
            values[k] * (1 + get(SENSOR_NOISE, name, 0.0) * randn(rng))
        end
        flow = has_flow_meter(unit) ? (z_Wc = sol[m.z_Wc][k] * (1 + SENSOR_NOISE.z_Wc * randn(rng)),) : (;)
        merge(schedule[k], NamedTuple{keys(signals)}(readings), flow)
    end
    return write_table(path, rows)
end

"The sensors in a log that the model is fitted to"
fitted_sensors(log) = COOLING_FLOW_SENSOR in split(readline(log), ",") ? [LOG_SENSORS; COOLING_FLOW_SENSOR] : LOG_SENSORS
sensor_data(log) = DyadTimeseries(file_uri(log); independent_var = "timestamp", dependent_vars = fitted_sensors(log))
logged_unit(log) = LoggedUnit(; name = :LoggedUnit, log_file = file_uri(log))

"""
The factors of a calibration, its return code, and the misfit that is left in units of sensor noise. A fit that stops at
the noise floor of the loss does not return `Success`, although it is as good as any. The misfit tells: about 1 to 1.5 is
a good fit.
"""
function fitted(result, what, log)
    readings = length(fitted_sensors(log)) * (countlines(log) - 1)
    misfit = result.r.original.objective / sqrt(readings)
    retcode = string(Symbol(result.r.retcode))
    retcode == "Success" || @warn "$what of $log stopped early" retcode misfit = round(misfit; digits = 2)
    return (; factors = Tuple(Float64.(collect(result.r))), retcode, misfit)
end

"Calibration of the baseline on the log of a week when the unit was clean: five factors with a cooling flow reading, else four"
function calibrate_baseline(log)
    analysis = length(fitted_sensors(log)) == 5 ? BaselineFitWithSeals : BaselineFit
    return fitted(analysis(; model = logged_unit(log), data = sensor_data(log)), "BaselineFit", log)
end

"Calibration of the health on a recent log, given the baseline: five factors with a cooling flow reading, else four"
function calibrate_health(log, baseline)
    analysis = length(fitted_sensors(log)) == 5 ? HealthEstimateWithSeals : HealthEstimate
    return fitted(analysis(; model = logged_unit(log), data = sensor_data(log), factors("b", baseline)...), "HealthEstimate", log)
end

"The baseline factors alone"
fit_baseline(log) = calibrate_baseline(log).factors
"The health factors alone"
estimate_health(log, baseline) = calibrate_health(log, baseline).factors

"Output [W] and heat rate [kJ/kWh] of a unit at base load on an ISO day"
function capability(baseline, health)
    result = BaseLoadCapability(; model = BaseLoadUnit(; name = :BaseLoadUnit, factors("b", baseline)..., factors("h", health)...))
    m = symbolic_container(result).plant.unit
    sol = result.sol
    power, heat = sol[m.y_Pe][end], sol[m.Wf][end] * sol.ps[m.core.comb.LHV]
    return (; power, heat_rate = 3600 * heat / power)
end

"Projected loss of a unit against its own clean state: power [MW] and heat rate [%]"
function projected_loss(baseline, health)
    clean, now = capability(baseline, HEALTHY), capability(baseline, health)
    return (; MW = (clean.power - now.power) / 1e6, heat_rate_pct = 100 * (now.heat_rate / clean.heat_rate - 1))
end

"Mean measured exhaust temperature [degC] of a log, which is what a ranking without a model has to go by"
function mean_exhaust_temperature(log)
    lines = readlines(log)
    column = findfirst(==("z_EGT"), split(first(lines), ","))
    readings = [parse(Float64, split(line, ",")[column]) for line in lines[2:end]]
    return sum(readings) / length(readings) * SENSOR_SCALE.z_EGT - 273.15
end

"""
    assess(unit, folder)

Fit the baseline of a unit, estimate its health and project its losses, all from the two logs
`<name>_clean.csv` and `<name>_recent.csv` in `folder`. Pass the `baseline_fit` of an earlier result to reuse it.
"""
function assess(unit::FleetUnit, folder; baseline_fit = nothing)
    clean, recent = joinpath.(folder, unit.name .* ("_clean.csv", "_recent.csv"))
    calibration_s = @elapsed begin
        baseline_fit = baseline_fit === nothing ? calibrate_baseline(clean) : baseline_fit
        health_fit = calibrate_health(recent, baseline_fit.factors)
    end
    baseline, health = baseline_fit.factors, health_fit.factors
    loss = projected_loss(baseline, health)
    return (; unit.name, baseline, health, baseline_fit, health_fit, loss.MW, loss.heat_rate_pct, EGT = mean_exhaust_temperature(recent), calibration_s)
end

"Write the logs of both weeks of a unit into `folder`"
function write_logs(unit::FleetUnit, folder; weeks = (:clean, :recent))
    foreach(week -> write_log(joinpath(folder, "$(unit.name)_$week.csv"), unit; week), weeks)
end

"Unit names ordered by projected power loss, largest first"
rank_by_loss(results) = [r.name for r in sort(results; by = r -> r.MW, rev = true)]
"Unit names ordered by mean measured exhaust temperature, hottest first"
rank_by_exhaust(results) = [r.name for r in sort(results; by = r -> r.EGT, rev = true)]

"A copy of a log with one column multiplied by `factor`, or left out when `factor` is `nothing`"
function edit_log(path, log, column, factor)
    rows = split.(readlines(log), ",")
    k = findfirst(==(column), rows[1])
    if factor === nothing
        foreach(row -> deleteat!(row, k), rows)
    else
        foreach(row -> row[k] = string(parse(Float64, row[k]) * factor), rows[2:end])
    end
    write(path, join(join.(rows, ","), "\n") * "\n")
    return path
end

"Every sensor of the fit at every record of a log, simulated with the given factors, in units of sensor noise"
function simulate_log(log, baseline, health, sensors)
    model = LoggedUnit(; name = :LoggedUnit, log_file = file_uri(log), factors("b", baseline)..., factors("h", health)...)
    result = LoggedWeek(; model)
    sol = rebuild_sol(result)
    length(sol.t) == countlines(log) || error("The simulation of $log stopped early: $(sol.retcode)")
    m = symbolic_container(result).unit
    # The simulation starts one hour before the first record.
    return reduce(hcat, [sol[getproperty(m, Symbol(name))][2:end] for name in sensors])
end

"""
    health_uncertainty(log, baseline, health; sensors, n_factors)

Standard error, in percentage points, of the first `n_factors` health factors when they are fitted to one week of
`sensors`. It says whether the readings can tell the factors apart, without a fit: a large value means that some
mix of the factors leaves every sensor almost unchanged.

The effect of each factor comes from two simulations of the week. The error covers the noise of the sensors and of
the measured fuel flow, which disturbs all sensors at once.
"""
function health_uncertainty(log, baseline, health; sensors = fitted_sensors(log), n_factors = length(sensors))
    health = collect(Float64, health)
    simulate(h, file = log) = simulate_log(file, baseline, h, sensors)
    effects = map(1:n_factors) do k
        step = 0.005
        up, down = copy(health), copy(health)
        up[k] += step
        down[k] -= step
        (simulate(up) .- simulate(down)) ./ 2step
    end
    reference = simulate(health)
    fuel = mktempdir() do dir
        more = edit_log(joinpath(dir, "more_fuel.csv"), log, "Wf", 1.002)
        (simulate(health, more) .- reference) ./ 0.002 .* SENSOR_NOISE.Wf
    end
    # z_* is in units of the noise at the design reading, the noise is relative to the reading.
    noise = [SENSOR_NOISE[Symbol(name)] for name in sensors]
    information, scatter = zeros(n_factors, n_factors), zeros(n_factors, n_factors)
    for k in axes(reference, 1)
        J = reduce(hcat, [effect[k, :] for effect in effects])
        covariance = [fuel[k, i] * fuel[k, j] + (i == j) * (noise[i] * reference[k, i])^2 for i in eachindex(noise), j in eachindex(noise)]
        information += J' * J
        scatter += J' * covariance * J
    end
    gain = inv(information)
    covariance = gain * scatter * gain
    return [100 * sqrt(covariance[i, i]) for i in 1:n_factors]
end
