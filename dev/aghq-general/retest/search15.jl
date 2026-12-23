# Twenty reference starts per dataset, fitted and compared at 15 nodes. See PLAN.md, V5.
# Usage: julia --project=<GLLVModels> -p <workers> search15.jl <folder> <replicates>
using Distributed
@everywhere using GLLVModels, LinearAlgebra, Random
@everywhere BLAS.set_num_threads(1)
@everywhere function one(dir, id)
    out = joinpath(dir, "$id.s15.csv"); isfile(out) && return
    t0 = time(); G = GLLVModels; p, d = 8, 2; m = G.rr_theta_len(p, d); family = id[2] > '3' ? :binomial : :poisson
    y = split.(readlines(joinpath(dir, id * ".y.csv")), ',')
    Y = [parse(Int, y[s][t]) for t in 1:p, s in eachindex(y)]; N = family === :binomial ? fill(2, size(Y)) : nothing
    P = G.aghq_nested_problem(Y, d; family, k = 15, N)
    par = parse.(Float64, readlines(joinpath(dir, "$id.new.par.txt")))
    rng = Xoshiro(20261225 + parse(Int, id[2:2]) * 10_000 + parse(Int, id[5:end]))
    go(s) = (e = G._nested_from_start(P, s); e === nothing ? Inf : e.value)
    engine = go(par)
    v = [go(vcat(par[1:p], 0.6 .* randn(rng, m), 0.1 .+ 0.7 .* rand(rng, p))) for _ in 1:20]
    write(out, join((id, P.evaluate(par).value, engine, minimum(v), count(isinf, v), count(<=(minimum(v) + 1e-4), v), round(time() - t0; digits = 1)), ',') * "\n")
    return
end
ids = ["s$s-r$(lpad(r, 3, '0'))" for r in 1:parse(Int, ARGS[2]) for s in 1:6]
let dir = ARGS[1]; pmap(i -> one(dir, i), ids; on_error = e -> println("FAILED ", e)); end
open(joinpath(ARGS[1], "search15.csv"), "w") do io
    println(io, "id,estimate15,engine15,best15,failed_starts,n_best,seconds")
    for i in ids; f = joinpath(ARGS[1], "$i.s15.csv"); isfile(f) && print(io, read(f, String)); end
end
println("SEARCH15 DONE")
