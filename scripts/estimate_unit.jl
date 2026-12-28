# Health of one unit from two weeks of hourly logs.
#
#   julia +dyad-3.6.0 --project=scripts scripts/estimate_unit.jl [clean.csv recent.csv]
#
# Without arguments it uses the example unit in assets/logs, whose true health is known.
using GasTurbineEngineComponents, CSV, Printf
const GT = GasTurbineEngineComponents

function estimate_unit(clean, recent)
    baseline = GT.fit_baseline(clean)
    return (; baseline, health = GT.estimate_health(recent, baseline), without_baseline = GT.estimate_health(recent, GT.HEALTHY))
end

if abspath(PROGRAM_FILE) == @__FILE__
    logs = joinpath(@__DIR__, "..", "assets", "logs")
    example = isempty(ARGS)
    r = estimate_unit((example ? joinpath.(logs, ("example_clean.csv", "example_recent.csv")) : ARGS)...)
    println("Baseline factors: ", round.(r.baseline; digits = 5))
    println("\nChange since the clean week [%]    with baseline   without", example ? "   injected" : "")
    labels = ("compressor flow capacity", "compressor efficiency", "turbine flow capacity", "turbine efficiency")
    for (k, name) in enumerate(labels)
        @printf("%-32s %15.2f %9.2f", name, 100 * (r.health[k] - 1), 100 * (r.without_baseline[k] - 1))
        example ? @printf("%11.2f\n", 100 * (GT.EXAMPLE_UNIT.health[k] - 1)) : println()
    end
    loss = GT.projected_loss(r.baseline, r.health)
    @printf("\nProjected loss at base load on a 15 degC day: %.1f MW, heat rate %+.1f %%\n", loss.MW, loss.heat_rate_pct)
end
