# GLLVModels.jl references for gllvmTMB parity row jonly_rrr_constrained.
# Run from tests/testthat/fixtures/gllvmjl-parity:
#   julia --project=<GLLVModels.jl checkout> gen-rrr-constrained.jl
# Reference run: Totoro, 2026-12-04, Julia 1.12.6, GLLVModels.jl main dc132ec95; printed values are stored in test-parity-jonly-rrr-constrained.R.
using GLLVModels, DelimitedFiles, Distributions
clean(x) = replace(string(x), "\"" => "")
function readlong(f)
  raw, hdr = readdlm(f, ',', Any; header = true)
  h = clean.(vec(hdr))
  sites = sort(unique(parse.(Int, clean.(raw[:, 1])))); traits = sort(unique(clean.(raw[:, 2])))
  Y = zeros(Int, length(traits), length(sites))
  X = zeros(length(sites), max(length(h) - 3, 0))
  for r in eachrow(raw)
    t = findfirst(==(clean(r[2])), traits); s = findfirst(==(parse(Int, clean(r[1]))), sites)
    Y[t, s] = round(Int, parse(Float64, clean(r[3])))
    for j in 4:length(h); X[s, j - 3] = parse(Float64, clean(r[j])); end
  end
  Y, X, traits, h
end
pr(name, v) = println(name, "\t", join(repr.(vec(v)), ","))
Y, Xall, traits, h = readlong("data-xcov-poisson.csv")
# gllvmTMB lv = ~ x takes one numeric predictor, so use x1 only (q = 1).
x1 = only(findall(==("x1"), h[4:end]))
X = Xall[:, x1:x1]
println("== data-xcov-poisson.csv p=", size(Y, 1), " n=", size(Y, 2), " covariate=x1")
c = fit_constrained_gllvm(Y; family = Poisson(), X = X, K = 1)
println("constrained K=1 loglik\t", repr(c.loglik), "\tconverged\t", c.converged)
pr("  beta", c.β); pr("  Lambda", c.Λ); pr("  B", c.B); pr("  LambdaBt (p x q, column-major)", c.Λ * c.B')
# K = q = 1: full rank, so the rank constraint is inactive (species-specific GLM).
r = fit_rrr_gllvm(Y; family = Poisson(), X = X, K = 1)
println("rrr K=1 loglik\t", repr(r.loglik), "\tconverged\t", r.converged)
pr("  beta", r.β); pr("  LambdaBt (p x q, column-major)", r.Λ * r.B')
