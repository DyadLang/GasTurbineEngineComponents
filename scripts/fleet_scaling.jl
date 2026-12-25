# The fleet of 50, and how the time to estimate a fleet grows with its size.
#
#   julia +dyad-3.6.0 --project=scripts scripts/fleet_scaling.jl [workers] [sizes]
#   julia +dyad-3.6.0 --project=scripts scripts/fleet_scaling.jl 4 1,10,50
#
# 15 healthy and 35 degraded units with a fixed seed. Every worker is a process with one thread, takes 3 to 5 GB of
# memory, and compiles once before the clock starts. Fleets above 50 keep the same mix of healthy and degraded units.
using Distributed
if abspath(PROGRAM_FILE) == (@__FILE__) && nprocs() == 1
    addprocs(isempty(ARGS) ? 4 : parse(Int, ARGS[1]); exeflags = ["--project=$(Base.active_project())", "--threads=1"])
end
include("fleet_demo.jl")
import Plots

# The seed of the fleet of 10. The fleet of 50 has not been tried with any other.
large_fleet(n) = GT.make_fleet(3n ÷ 10, n - 3n ÷ 10; seed = SEED)

"Names of the n worst units by a column of a ranking table"
worst(table, column, n) = Set(sort(table, column; rev = true).unit[1:n])

"How many of the 10 truly worst units are in the estimated top 10, and how many healthy units are"
function top10(fleet, table)
    estimated = worst(table, :loss_MW, 10)
    healthy = Set(u.name for u in fleet if GT.ishealthy(u))
    return (; found = length(estimated ∩ worst(table, :true_loss_MW, 10)), healthy = length(estimated ∩ healthy),
        found_by_exhaust = length(worst(table, :exhaust_degC, 10) ∩ worst(table, :true_loss_MW, 10)),
        healthy_by_exhaust = length(worst(table, :exhaust_degC, 10) ∩ healthy))
end

"""
Simulate the logs of the fleet of 50, then time the estimation of its first 1, 10, ... units. Returns the timing rows,
and the fleet with its results and ranking.
"""
function fleet_scaling(sizes = (1, 10, 50); folder = mktempdir())
    fleet = large_fleet(50)
    say(args...) = (println(args...); flush(stdout))
    say("Logs of 50 units: ", round(Int, @elapsed write_fleet_logs(fleet, folder)), " s on ", nworkers(), " workers, including compilation")
    compile_s = @elapsed foreach(fetch, [remotecall(GT.assess, w, fleet[1], folder) for w in workers()])
    say("Every worker estimated one unit: ", round(Int, compile_s), " s, nearly all compilation")

    local results
    timings = map(sort(collect(sizes))) do n
        # A larger fleet has other units under the same names, so its logs go to a folder of their own.
        units, logs = n <= 50 ? (fleet[1:n], folder) : (large_fleet(n), mktempdir())
        n > 50 && say("Logs of $n units: ", round(Int, @elapsed write_fleet_logs(units, logs)), " s")
        wall_s = @elapsed found = assess_fleet(units, logs)
        n == 50 && (results = found)
        work_s = sum(r.calibration_s for r in found)
        n > 50 && say("Units with an error above 0.5 points: ", count(>(0.5), [largest_error([u], [r]) for (u, r) in zip(units, found)]))
        row = (; units = n, workers = nworkers(), wall_s = round(wall_s; digits = 1), s_per_unit = round(work_s / n; digits = 1),
            largest_error = round(largest_error(units, found); digits = 2))
        say(row)
        row
    end
    50 in sizes || (results = assess_fleet(fleet, folder))
    return (; timings = DataFrame(timings), fleet, results, table = ranking_table(fleet, results))
end

function plot_scaling(timings, file)
    ink, muted = "#191919", "#666666"
    n, wall = timings.units, timings.wall_s
    # Log axes by hand: the ticks and the labels then sit where they should with every Plots backend.
    seconds = [10, 30, 100, 300, 1000, 3000]
    p = Plots.plot(; size = (700, 500), grid = :y, gridcolor = muted, gridalpha = 0.15, legend = (0.12, 0.95), legendfontsize = 9,
        foreground_color_legend = nothing, background_color_legend = nothing, foreground_color_axis = muted, foreground_color_text = muted,
        title = "Time to estimate a fleet on $(first(timings.workers)) processes [s]", titlefontcolor = ink, titlefontsize = 11, titlelocation = :left,
        xlabel = "Units in the fleet", guidefontcolor = muted, guidefontsize = 9, tickfontsize = 9,
        xticks = (log10.(n), string.(n)), yticks = (log10.(seconds), string.(seconds)),
        xlims = (-0.15, log10(maximum(n)) + 0.3), ylims = (log10(minimum(wall)) - 0.3, log10(maximum(n) * wall[1]) + 0.3))
    Plots.plot!(p, log10.(n), log10.(n .* wall[1]); color = "#f47230", lw = 2, ls = :dash, label = "One after another, from the time of one unit")
    Plots.plot!(p, log10.(n), log10.(wall); color = "#257de0", lw = 2, marker = :circle, ms = 6, msw = 2, msc = :white, label = "Measured")
    for (x, y) in zip(n, wall)
        Plots.annotate!(p, log10(x) + 0.05, log10(y) - 0.12, Plots.text(@sprintf("%.0f s", y), 9, :left, ink))
    end
    return Plots.savefig(p, file)
end

function report(sizes; outdir = mkpath(joinpath(@__DIR__, "..", "results")))
    run = fleet_scaling(sizes)
    CSV.write(joinpath(outdir, "fleet50_ranking.csv"), rounded(run.table))
    CSV.write(joinpath(outdir, "fleet_scaling.csv"), run.timings)
    plot_scaling(run.timings, joinpath(outdir, "fleet_scaling.png"))
    show(stdout, rounded(run.table[:, [:rank, :unit, :loss_MW, :true_loss_MW, :heat_rate_pct, :exhaust_degC, :exhaust_rank]]); allrows = true, allcols = true)
    println("\n\n", run.timings, "\n\n", top10(run.fleet, run.table))
    @printf("Largest error of a health factor: %.2f percentage points\n", largest_error(run.fleet, run.results))
    stopped_early = sum((r.baseline_fit.retcode != "Success") + (r.health_fit.retcode != "Success") for r in run.results)
    @printf("%d of %d fits stopped early. Largest misfit of a fit: %.2f times the sensor noise\n", stopped_early, 2length(run.results), largest_misfit(run.results))
    return run
end

abspath(PROGRAM_FILE) == (@__FILE__) && report(length(ARGS) > 1 ? parse.(Int, split(ARGS[2], ",")) : (1, 10, 50))
