# The fleet demo: 10 units, their health, and what to repair first.
#
#   julia +dyad-3.6.0 --project=scripts scripts/fleet_demo.jl [workers]
#
# 1. Write two weeks of synthetic logs per unit: one when it was clean, one recent.
# 2. Fit the baseline of every unit and estimate its health (BaselineFit, HealthEstimate).
# 3. Rank the units by projected loss of power, and by raw exhaust temperature.
# 4. Foul the compressor of a healthy unit, estimate that unit again, and rank again.
#
# Once compiled, a unit takes about 20 s. Every worker process compiles for itself, so extra workers pay off for
# fleets larger than this one. Do not use threads instead: building a ModelingToolkit model is not thread-safe, and
# about 1 build in 100 came out with wrong equations.
using Distributed
if abspath(PROGRAM_FILE) == (@__FILE__) && !isempty(ARGS) && nprocs() == 1
    addprocs(parse(Int, ARGS[1]); exeflags = ["--project=$(Base.active_project())", "--threads=1"])
end
@everywhere using GasTurbineEngineComponents, CSV
using DataFrames, Printf
const GT = GasTurbineEngineComponents

# The healthy unit with the coolest recent week is fouled: weather hides the fault best there. The seed is the
# first one for which that unit really is among the three worst afterwards, by at least 1 MW. This uses only the
# injected faults, not the estimates.
const SEED = 10
const FOULING = (0.95, 0.98, 1.0, 1.0)

coldest_healthy(fleet) = argmin(i -> GT.ishealthy(fleet[i]) ? fleet[i].T_recent : Inf, eachindex(fleet))

"""
How the seed was chosen: the true rank of the fouled unit, and by how many MW it is ahead of the fourth worst unit.
Of the seeds 1 to 10 only 10 gives a rank of 3 or better: `[seed => true_rank_when_fouled(seed) for seed in 1:10]`.
"""
function true_rank_when_fouled(seed)
    fleet = GT.make_fleet(3, 7; seed)
    k = coldest_healthy(fleet)
    fleet[k] = GT.with_health(fleet[k], FOULING)
    loss = [GT.projected_loss(u.baseline, u.health).MW for u in fleet]
    return (; rank = count(>=(loss[k]), loss), ahead_MW = loss[k] - sort(loss; rev = true)[4])
end

assess_fleet(fleet, folder) = pmap(unit -> GT.assess(unit, folder), fleet)
write_fleet_logs(fleet, folder) = pmap(unit -> GT.write_logs(unit, folder), fleet)

function ranking_table(fleet, results)
    by_loss, by_exhaust = GT.rank_by_loss(results), GT.rank_by_exhaust(results)
    percent(x) = round(100 * (x - 1); digits = 2)
    rows = map(zip(fleet, results)) do (unit, r)
        truth = GT.projected_loss(unit.baseline, unit.health)
        (; rank = findfirst(==(r.name), by_loss), unit = r.name,
            loss_MW = round(r.MW; digits = 1), true_loss_MW = round(truth.MW; digits = 1),
            heat_rate_pct = round(r.heat_rate_pct; digits = 1), true_heat_rate_pct = round(truth.heat_rate_pct; digits = 1),
            NamedTuple{(:comp_flow, :comp_eff, :turb_flow, :turb_eff)}(percent.(r.health))...,
            NamedTuple{(:true_comp_flow, :true_comp_eff, :true_turb_flow, :true_turb_eff)}(percent.(unit.health))...,
            exhaust_degC = round(r.EGT; digits = 1), exhaust_rank = findfirst(==(r.name), by_exhaust),
            calibration_s = round(r.calibration_s; digits = 1))
    end
    return sort!(DataFrame(rows), :rank)
end

largest_error(fleet, results) = maximum(maximum(abs, 100 .* (r.health .- u.health)) for (u, r) in zip(fleet, results))

function fleet_demo(; folder = mktempdir(), outdir = joinpath(@__DIR__, "..", "results"))
    fleet = GT.make_fleet(3, 7; seed = SEED)
    @printf("%d units on %d workers\n", length(fleet), nworkers())
    flush(stdout)
    @printf("Logs written in %.0f s\n", @elapsed write_fleet_logs(fleet, folder))
    flush(stdout)
    @printf("Units assessed in %.0f s, including compilation\n", @elapsed results = assess_fleet(fleet, folder))
    before = ranking_table(fleet, results)

    k = coldest_healthy(fleet)
    fleet_after, results_after = copy(fleet), copy(results)
    fleet_after[k] = GT.with_health(fleet[k], FOULING)
    # Only this unit is estimated again, on one of the workers, with the baseline it already has.
    results_after[k] = remotecall_fetch(first(workers()), fleet_after[k], folder, results[k].baseline) do unit, folder, baseline
        GT.write_logs(unit, folder; weeks = (:recent,))
        GT.assess(unit, folder; baseline)
    end
    after = ranking_table(fleet_after, results_after)

    mkpath(outdir)
    CSV.write(joinpath(outdir, "fleet10_ranking.csv"), before)
    CSV.write(joinpath(outdir, "fleet10_ranking_fouled.csv"), after)
    return (; fleet, results, before, fleet_after, results_after, after, fouled = fleet[k].name)
end

if abspath(PROGRAM_FILE) == @__FILE__
    demo = fleet_demo()
    shown = [:rank, :unit, :loss_MW, :true_loss_MW, :heat_rate_pct, :exhaust_degC, :exhaust_rank]
    println("Before"); show(stdout, demo.before[:, shown]; allrows = true, allcols = true)
    println("\n\nAfter fouling the compressor of ", demo.fouled); show(stdout, demo.after[:, shown]; allrows = true, allcols = true)
    @printf("\n\nLargest error of a health factor: %.2f percentage points\n", largest_error(demo.fleet_after, demo.results_after))
end
