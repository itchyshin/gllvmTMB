# GLLVModels.jl reference for test-parity-jonly-aghq.R. Run on Totoro 2026-12-04 with
# GLLVModels.jl main at dc132ec95: julia --project=<GLLVModels.jl checkout> gen-aghq-poisson.jl
# from this directory (reads data-poisson.csv). Printed loglik and Lambda are stored in the test.

using GLLVModels, DelimitedFiles
raw = readdlm("data-poisson.csv", ',', Any; header = true)[1]
clean(x) = replace(string(x), "\"" => "")
sites = sort(unique(parse.(Int, clean.(raw[:,1])))); traits = sort(unique(clean.(raw[:,2])))
Y = zeros(length(traits), length(sites))
for r in eachrow(raw); Y[findfirst(==(clean(r[2])), traits), findfirst(==(parse(Int, clean(r[1]))), sites)] = parse(Float64, clean(r[3])); end
println("p=", size(Y,1), " n=", size(Y,2))
for k in (1, 5, 9)
  f = fit_poisson_gllvm(Y; K = 1, aghq = k)
  integ = try f.integration.actual catch; :na end
  println("k=", k, "\tloglik\t", repr(f.loglik), "\tconverged\t", f.converged, "\tintegration\t", integ)
  println("  Lambda\t", join(repr.(vec(f.Λ)), ","))
  println("  beta\t", join(repr.(f.β), ","))
end
