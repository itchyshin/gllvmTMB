# GLLVModels.jl reference for test-family-exponential.R. Run on Totoro 2026-12-04 with
# GLLVModels.jl main at dc132ec95 (julia --project=<GLLVModels.jl checkout> gen-exponential.jl).
# Writes long.csv (renamed to data-exponential.csv, column value -> y) and prints the reference fit.
# Output: loglik -508.6034084008466, converged true,
# beta 0.4422464794391408,-0.2718348778566417,0.8114538532653431,0.33565848182384417,-0.5070576675597885
# Lambda -1.0468198730791052,0.6116401377035469,-0.5879917576908233,2.2627109790350445e-5,0.7703775288948612
using GLLVModels, Random, LinearAlgebra
Random.seed!(20261204)
p, n, K = 5, 80, 1
β = [0.5, -0.2, 1.0, 0.3, -0.6]; Λ = reshape([0.8, -0.5, 0.6, 0.3, -0.7], p, 1)
z = randn(n, K)
Y = [ -exp(β[j] + dot(Λ[j, :], z[i, :])) * log(rand()) for j in 1:p, i in 1:n ]
open("long.csv", "w") do io
  println(io, "site,trait,value")
  for i in 1:n, j in 1:p; println(io, "s", lpad(i,3,"0"), ",t", j, ",", repr(Y[j,i])); end
end
f = fit_exponential_gllvm(Y; K = K)
println("loglik\t", repr(f.loglik)); println("converged\t", f.converged)
println("beta\t", join(repr.(f.β), ",")); println("Lambda\t", join(repr.(vec(f.Λ)), ","))
