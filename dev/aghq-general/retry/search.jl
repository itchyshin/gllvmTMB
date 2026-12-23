# How often does another optimum beat the R fit? Report only, written after the main run.
# Julia fitter (local branch claude/nested-aghq-step1-1222) and 20 random starts per dataset.
# Usage: julia --project=<GLLVModels> -p <workers> search.jl <folder with index.csv>
using Distributed
@everywhere using GLLVModels, LinearAlgebra, Random
@everywhere BLAS.set_num_threads(1)
@everywhere function one(dir, r)
    G = GLLVModels; id, family = r[1], Symbol(r[2]); p, d = 8, 2; m = G.rr_theta_len(p, d)
    y = split.(readlines(joinpath(dir, id * ".y.csv")), ',')
    Y = [parse(Int, y[s][t]) for t in 1:p, s in eachindex(y)]
    N = family === :binomial ? fill(2, size(Y)) : nothing
    par = parse.(Float64, readlines(joinpath(dir, id * ".par.txt"))); r_value = parse(Float64, r[3])
    P = G.aghq_nested_problem(Y, d; family, k = 9, N)
    fit = G.fit_aghq_nested(Y, d; family, N)
    rng = Xoshiro(20261222 + parse(Int, id[2:2]) * 1000 + parse(Int, id[5:7]))
    ends = [G._nested_from_start(P, vcat(par[1:p], 0.6 .* randn(rng, m), 0.1 .+ 0.7 .* rand(rng, p))) for _ in 1:20]
    v = [e === nothing ? Inf : e.value for e in ends]; best = ends[argmin(v)]
    sig(t) = (L = G.unpack_lambda(t[p .+ (1:m)], p, d); L * L' + Diagonal(t[(p + m + 1):end] .^ 2))
    finer = G.aghq_nested_problem(Y, d; family, k = 15, N)
    (; id, r_agree = r[4], same = abs(P.evaluate(par).value - r_value), julia_gain = r_value + fit.loglik, julia_agree = fit.starts_agree,
        best_gain = r_value - minimum(v), best_gain15 = finer.evaluate(par).value - finer.evaluate(best.theta).value,
        n_better = count(<(r_value - 1e-4), v), n_same = count(x -> abs(x - r_value) <= 1e-4, v), n_worse = count(>(r_value + 1e-4), v),
        sigma_gap = maximum(abs, sig(best.theta) - sig(par)))
end
rows = split.(readlines(joinpath(ARGS[1], "index.csv")), ',')[2:end]
out = let dir = ARGS[1]; pmap(r -> one(dir, r), rows); end   # ARGS is empty on the workers
open(joinpath(ARGS[1], "search.csv"), "w") do io
    println(io, join(keys(out[1]), ',')); foreach(r -> println(io, join(values(r), ',')), out)
end
println("datasets ", length(out), " value mismatch ", maximum(r.same for r in out), "\nbetter optimum than R's fit: ", count(r -> r.best_gain > 1e-4, out), ", better than Julia's: ", count(r -> r.best_gain - r.julia_gain > 1e-4, out))
foreach(r -> (r.best_gain > 1e-4 || abs(r.julia_gain) > 1e-4 || r.r_agree != "TRUE" || r.julia_agree !== true) && println(r), out)
println("SEARCH DONE")
