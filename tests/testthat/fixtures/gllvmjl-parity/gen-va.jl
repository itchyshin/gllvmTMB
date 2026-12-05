# GLLVModels.jl reference for test-parity-jonly-va.R. Run on Totoro 2026-12-04
# 21:15 MT with Julia 1.12.6 and GLLVModels.jl main at dc132ec95:
#   julia --project=<GLLVModels.jl checkout> gen-va.jl
# from this directory (reads data-poisson.csv). Printed ELBO and Lambda are stored in the test.

using GLLVModels, DelimitedFiles
raw = readdlm("data-poisson.csv", ',', Any; header = true)[1]
clean(x) = replace(string(x), "\"" => "")
sites = sort(unique(parse.(Int, clean.(raw[:, 1]))))
traits = sort(unique(clean.(raw[:, 2])))
Y = zeros(Int, length(traits), length(sites))
for r in eachrow(raw)
  t = findfirst(==(clean(r[2])), traits)
  s = findfirst(==(parse(Int, clean(r[1]))), sites)
  Y[t, s] = round(Int, parse(Float64, clean(r[3])))
end
pr(name, v) = println(name, "\t", join(repr.(vec(v)), ","))
println("== jonly_va data-poisson.csv p=", size(Y, 1), " n=", size(Y, 2))
f = fit_poisson_gllvm_va(Y; K = 1)
println("va K=1 loglik(ELBO)\t", repr(f.loglik), "\tconverged\t", f.converged)
pr("  beta", f.β); pr("  Lambda", f.Λ)
fl = fit_poisson_gllvm(Y; K = 1)
println("laplace K=1 loglik\t", repr(fl.loglik), "\tconverged\t", fl.converged)
