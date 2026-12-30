# GLLVModels.jl references for gllvmTMB parity row jonly_em_fa_ppca.
# Reference run: GLLVModels.jl main dc132ec95, Totoro, 2026-12-04 ~21:45 MT (Julia 1.12.6).
# Run from tests/testthat/fixtures/gllvmjl-parity:
#   julia --project=<GLLVModels.jl checkout> gen-em-fa-ppca.jl
# em_fa and ppca_init fit a zero-mean model, so trait means are removed first;
# the ML intercepts in gllvmTMB are the same trait means, so the logLik is comparable.
using GLLVModels, DelimitedFiles, LinearAlgebra, Statistics
clean(x) = replace(string(x), "\"" => "")
raw = readdlm("data-gaussian.csv", ',', Any; header = true)[1]
sites = sort(unique(parse.(Int, clean.(raw[:, 1])))); traits = sort(unique(clean.(raw[:, 2])))
Y = zeros(length(traits), length(sites))
for r in eachrow(raw)
  Y[findfirst(==(clean(r[2])), traits), findfirst(==(parse(Int, clean(r[1]))), sites)] = parse(Float64, clean(r[3]))
end
Yc = Y .- mean(Y; dims = 2)
p, n = size(Yc)
mvn_ll(S) = (C = cholesky(Symmetric(S)); -0.5 * (n * p * log(2π) + n * logdet(C) + sum(abs2, C.L \ Yc)))
pr(name, v) = println(name, "\t", join(repr.(vec(v)), ","))
println("p=", p, " n=", n, " traits=", traits)
for K in (1, 2)
  Λ, ψ, ll, it, conv = em_fa(Yc, K; tol = 1e-10, max_iter = 20000)
  println("em_fa K=", K, "\tloglik\t", repr(ll), "\trecomputed\t", repr(mvn_ll(Λ * Λ' + Diagonal(ψ))), "\titer\t", it, "\tconverged\t", conv)
  pr("  LLt", Λ * Λ'); pr("  psi", ψ)
  Λp, σ = ppca_init(Yc, K)
  println("ppca K=", K, "\tloglik\t", repr(mvn_ll(Λp * Λp' + σ^2 * I)), "\tsigma_eps\t", repr(σ))
  pr("  LLt", Λp * Λp')
end
