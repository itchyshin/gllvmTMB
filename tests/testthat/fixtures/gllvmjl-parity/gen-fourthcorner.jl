# GLLVModels.jl reference for test-parity-jonly-fourthcorner.R. Run on Totoro
# 2026-12-04 21:15 MT with Julia 1.12.6 and GLLVModels.jl main at dc132ec95:
#   julia --project=<GLLVModels.jl checkout> gen-fourthcorner.jl
# from this directory (reads data-xcov-poisson.csv). Printed loglik, C and Lambda are stored in the test.

using GLLVModels, DelimitedFiles, Distributions
clean(x) = replace(string(x), "\"" => "")
function readlong(f)
  raw, hdr = readdlm(f, ',', Any; header = true)
  h = clean.(vec(hdr))
  sites = sort(unique(parse.(Int, clean.(raw[:, 1]))))
  traits = sort(unique(clean.(raw[:, 2])))
  Y = zeros(Int, length(traits), length(sites))
  X = zeros(length(sites), max(length(h) - 3, 0))
  for r in eachrow(raw)
    t = findfirst(==(clean(r[2])), traits)
    s = findfirst(==(parse(Int, clean(r[1]))), sites)
    Y[t, s] = round(Int, parse(Float64, clean(r[3])))
    for j in 4:length(h)
      X[s, j - 3] = parse(Float64, clean(r[j]))
    end
  end
  Y, X, traits, h
end
pr(name, v) = println(name, "\t", join(repr.(vec(v)), ","))
Y, Xall, traits, h = readlong("data-xcov-poisson.csv")
# Select covariates by name so the R reference order (x1, x2) cannot silently swap.
covariates = ["x1", "x2"]
Xenv = Xall[:, [only(findall(==(name), h[4:end])) for name in covariates]]
TR = reshape([-1.0, -0.5, 0.0, 0.5, 1.0], 5, 1)
println("== jonly_fourthcorner data-xcov-poisson.csv covariates=", covariates, " traits=", traits, " TR=", vec(TR))
g = fit_fourthcorner_gllvm(Y; family = Poisson(), Xenv = Xenv, TR = TR, K = 1)
println("fc K=1 loglik\t", repr(g.loglik), "\tconverged\t", g.converged, "\titer\t", g.iterations)
pr("  beta", g.β); pr("  C", g.C); pr("  Lambda", g.Λ)
