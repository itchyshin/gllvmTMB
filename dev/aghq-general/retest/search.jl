# Twenty random starts per dataset with the Julia fitter, against the old and the new engine.
# Usage: julia --project=<GLLVModels> -p <workers> search.jl <folder> <replicates> [wide]
# `wide`: ten starts, loadings with SD 1.5, unique SDs from 0 to 2.
using Distributed
@everywhere using GLLVModels, LinearAlgebra, Random
@everywhere BLAS.set_num_threads(1)
@everywhere function one(dir, id, wide)
    count_, load, low, span = wide ? (10, 1.5, 0.0, 2.0) : (20, 0.6, 0.1, 0.7)
    G = GLLVModels; p, d = 8, 2; m = G.rr_theta_len(p, d); family = id[2] > '3' ? :binomial : :poisson
    y = split.(readlines(joinpath(dir, id * ".y.csv")), ',')
    Y = [parse(Int, y[s][t]) for t in 1:p, s in eachindex(y)]
    N = family === :binomial ? fill(2, size(Y)) : nothing
    P = G.aghq_nested_problem(Y, d; family, k = 9, N); Q = G.aghq_nested_problem(Y, d; family, k = 15, N)
    # A missing fit gives NaN, which the summary counts as a failure.
    par(e) = (f = joinpath(dir, "$id.$e.par.txt"); isfile(f) ? parse.(Float64, readlines(f)) : nothing)
    old, new = par("old"), par("new"); at(R, t) = t === nothing ? NaN : R.evaluate(t).value
    from = new === nothing ? old : new
    from === nothing && return (; id, old9 = NaN, new9 = NaN, best9 = NaN, old15 = NaN, new15 = NaN, best15 = NaN, n_best = 0, sigma_gap = NaN)
    rng = Xoshiro(20261223 + 1_000_000 * wide + parse(Int, id[2:2]) * 10_000 + parse(Int, id[5:end]))
    ends = [G._nested_from_start(P, vcat(from[1:p], load .* randn(rng, m), low .+ span .* rand(rng, p))) for _ in 1:count_]
    v = [e === nothing ? Inf : e.value for e in ends]; best = ends[argmin(v)]
    sig(t) = (L = G.unpack_lambda(t[p .+ (1:m)], p, d); L * L' + Diagonal(t[(p + m + 1):end] .^ 2))
    (; id, old9 = at(P, old), new9 = at(P, new), best9 = minimum(v), old15 = at(Q, old), new15 = at(Q, new), best15 = at(Q, best.theta),
        n_best = count(<=(minimum(v) + 1e-4), v), sigma_gap = maximum(abs, sig(best.theta) - sig(from)))
end
ids = ["s$s-r$(lpad(r, 3, '0'))" for s in 1:6 for r in 1:parse(Int, ARGS[2])]
wide = length(ARGS) > 2
out = let dir = ARGS[1], wide = wide; pmap(i -> one(dir, i, wide), ids; retry_delays = [1.0]); end
open(joinpath(ARGS[1], wide ? "search-wide.csv" : "search.csv"), "w") do io
    println(io, join(keys(out[1]), ',')); foreach(r -> println(io, join(values(r), ',')), out)
end
println("SEARCH DONE ", length(out))
