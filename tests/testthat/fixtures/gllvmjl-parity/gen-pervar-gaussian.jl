# GLLVModels.jl reference for test-parity-jonly-pervar-gaussian.R. Run on Totoro 2026-12-04 with
# GLLVModels.jl main at dc132ec95: julia --project=<GLLVModels.jl checkout> gen-pervar-gaussian.jl
# from this directory (reads data-gaussian.csv). Printed loglik, psi2 and LL are stored in the test.
using GLLVModels, DelimitedFiles
raw = readdlm("data-gaussian.csv", ',', Any; header = true)[1]
clean(x) = replace(string(x), "\"" => "")
sites = sort(unique(parse.(Int, clean.(raw[:,1])))); traits = sort(unique(clean.(raw[:,2])))
Y = zeros(length(traits), length(sites))
for r in eachrow(raw); Y[findfirst(==(clean(r[2])), traits), findfirst(==(parse(Int, clean(r[1]))), sites)] = parse(Float64, clean(r[3])); end
println("p=", size(Y,1), " n=", size(Y,2))
X = ones(size(Y,2), 1)
for K in (1, 2)
  f = fit_gaussian_pervar_gllvm(Y; K = K)
  println("K=", K, "\tloglik\t", repr(f.loglik), "\tconverged\t", f.converged)
  println("  psi2\t", join(repr.(f.ψ²), ","))
  println("  LL\t", join(repr.(vec(f.Λ * f.Λ')), ","))
  println("  fields\t", fieldnames(typeof(f)))
end
