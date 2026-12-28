# Turns the public compressor and turbine maps in data/maps into the lookup tables in assets/maps.
#
# The source maps give flow, efficiency and pressure ratio along R-lines. The model needs flow and
# efficiency as functions of corrected speed and pressure ratio, so each speed line is resampled on
# the coordinate
#     compressor  x = (PR - 1) / ((PR_design - 1) * n^3)
#     turbine     x = (PR - 1) / (PR_design - 1)
# with n the corrected speed relative to design. All values are divided by the value at the map's own
# design point, so every table is 1 at n = 1, x = 1. The model multiplies by its design values.
#
# Run it only when the source maps or the grid change:
#     julia +dyad-3.6.0 --project=scripts scripts/build_maps.jl
using Printf

const SOURCE = joinpath(@__DIR__, "..", "data", "maps")
const TARGET = joinpath(@__DIR__, "..", "assets", "maps")

numbers(s) = [parse(Float64, m.match) for m in eachmatch(r"-?\d+\.\d+", s)]

"Text of one `Table` block, without comments."
function table_block(text, name)
    i = first(findfirst("Table $name", text))
    j = findnext("Table ", text, i + 10)
    return replace(text[i:(j === nothing ? end : prevind(text, first(j)))], r"//[^\n]*" => "")
end

"Read a table as (speeds, matrix with one row per speed). `alpha` selects a vane-angle block."
function read_table(text, name, speed, value; alpha = nothing)
    b = table_block(text, name)
    if alpha !== nothing
        starts = [m.offset for m in eachmatch(r"alphaMap=", b)]
        k = findfirst(i -> startswith(b[i:end], Regex("alphaMap=\\s*$alpha")), starts)
        b = b[starts[k]:(k < length(starts) ? starts[k + 1] - 1 : end)]
    end
    n = [parse(Float64, m[1]) for m in eachmatch(Regex("$speed=\\s*([\\d.]+)"), b)]
    rows = [numbers(m[1]) for m in eachmatch(Regex("$value\\s*=\\s*\\{([^}]*)\\}"), b)]
    @assert length(n) == length(rows)
    return n, permutedims(reduce(hcat, rows))
end

"Monotone cubic interpolation (Fritsch and Carlson), constant outside the data."
function pchip(x, y, xq)
    h = diff(x); s = diff(y) ./ h; n = length(x); d = zeros(n)
    for i in 2:(n - 1)
        if s[i - 1] * s[i] > 0
            w1 = 2h[i] + h[i - 1]; w2 = h[i] + 2h[i - 1]
            d[i] = (w1 + w2) / (w1 / s[i - 1] + w2 / s[i])
        end
    end
    d[1] = s[1]; d[n] = s[n - 1]
    xq <= x[1] && return y[1]
    xq >= x[n] && return y[n]
    i = searchsortedlast(x, xq); t = (xq - x[i]) / h[i]
    return y[i] * (1 + 2t) * (1 - t)^2 + h[i] * d[i] * t * (1 - t)^2 + y[i + 1] * t^2 * (3 - 2t) + h[i] * d[i + 1] * t^2 * (t - 1)
end

"Resample first along x on every speed line, then across speed."
function resample(n, xs, values, ngrid, xgrid)
    lines = [pchip(xs[i], values[i], x) for i in eachindex(n), x in xgrid]
    return [pchip(n, lines[:, j], m) for m in ngrid, j in eachindex(xgrid)]
end

function write_table(target, file, ngrid, xgrid, table)
    open(joinpath(target, file), "w") do io
        println(io, "speed,", join((@sprintf("%.4g", x) for x in xgrid), ","))
        for (i, n) in enumerate(ngrid)
            println(io, @sprintf("%.4g", n), ",", join((@sprintf("%.6f", v) for v in table[i, :]), ","))
        end
    end
end

"Compressor map, design at n = 1 and R-line 2, vanes open (alpha 90)."
function compressor_tables(ngrid, xgrid)
    text = read(joinpath(SOURCE, "HPC.map"), String)
    n, W = read_table(text, "TB_Wc", "NcorrMap", "WcorrMap"; alpha = 90)
    _, eta = read_table(text, "TB_eff", "NcorrMap", "effAdiabMap"; alpha = 90)
    _, PR = read_table(text, "TB_PR", "NcorrMap", "PratioMap"; alpha = 90)
    d, r = findfirst(==(1.0), n), 6                  # R-lines run from 1.0 to 3.0 in steps of 0.2
    x = [reverse((PR[i, :] .- 1) ./ ((PR[d, r] - 1) * n[i]^3)) for i in eachindex(n)]
    line(A) = [reverse(A[i, :]) ./ A[d, r] for i in eachindex(n)]
    return resample(n, x, line(W), ngrid, xgrid), resample(n, x, line(eta), ngrid, xgrid)
end

"Turbine map, design at n = 1 (map speed 100) and pressure ratio 5."
function turbine_tables(ngrid, xgrid)
    text = read(joinpath(SOURCE, "HPT.map"), String)
    PR = numbers(match(r"PRdes =\s*\{([^}]*)\}", text)[1])
    n, eta = read_table(text, "TB_eff", "NcDes", "effMap")
    _, W = read_table(text, "TB_Wp", "NcDes", "WcMap")
    d, r = findfirst(==(100.0), n), findfirst(==(5.0), PR)
    x = [(PR .- 1) ./ 4 for _ in n]
    line(A) = [A[i, :] ./ A[d, r] for i in eachindex(n)]
    return resample(n ./ 100, x, line(W), ngrid, xgrid), resample(n ./ 100, x, line(eta), ngrid, xgrid)
end

function build_maps(; target = TARGET)
    mkpath(target)
    n, x = 0.80:0.005:1.05, 0.40:0.01:1.25
    W, eta = compressor_tables(n, x)
    write_table(target, "compressor_flow.csv", n, x, W)
    write_table(target, "compressor_efficiency.csv", n, x, eta)
    n, x = 0.80:0.01:1.10, 0.50:0.01:1.75
    W, eta = turbine_tables(n, x)
    write_table(target, "turbine_flow.csv", n, x, W)
    write_table(target, "turbine_efficiency.csv", n, x, eta)
end

if abspath(PROGRAM_FILE) == @__FILE__
    build_maps()
end
