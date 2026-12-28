# Run with julia --project=/path/to/GLLVModels.jl gen-w60-aghq-rank2-information.jl
# Reference revision 75a7a9e132395b1a364545b2f24b740650a7e099, Julia 1.12.6.
using GLLVModels, LinearAlgebra
const G = GLLVModels
const AD = G.ForwardDiff

# Binary patterns in increasing order, trait 1 in the lowest bit.
counts = [
    9, 3, 4, 2, 2, 1, 2, 2, 18, 3, 14, 3, 3, 1, 6, 2,
    17, 10, 5, 3, 3, 4, 2, 3, 14, 4, 6, 2, 2, 2, 3, 2,
    6, 3, 6, 4, 3, 3, 6, 8, 14, 3, 23, 7, 5, 3, 22, 14,
    10, 9, 6, 6, 4, 8, 6, 13, 9, 4, 9, 5, 4, 4, 8, 10
]
p = 6
Y = [Int((j >> (i - 1)) & 1) for i in 1:p, j in 0:63]
Y = Y[:, reduce(vcat, [fill(j, n) for (j, n) in enumerate(counts)])]
fit = G.fit_binomial_gllvm(Y; K=2, aghq=4)
@assert fit.converged
L = fit.Λ * Diagonal(sign.(diag(fit.Λ)))
theta = vcat(fit.β, G.pack_lambda(L))
problem = G.aghq_binomial_problem(Y, 2; k=4)
cache = problem.adapt(theta)
frozen(x) = problem.objective(x, cache)
@assert abs(frozen(theta) + fit.loglik) < 1e-8

# Differentiate the fixed rule by AD. Recompute every site's mode and
# inverse Hessian root for each perturbation of the total derivative.
score(x) = last(G._aghq_logit2_value_gradient(problem, x, problem.adapt(x)))
h = 0.0005
Itheta = Matrix{Float64}(I, length(theta), length(theta))
function column(d)
    (score(theta - 2d) - 8score(theta - d) +
     8score(theta + d) - score(theta + 2d)) / (12h)
end
H = hcat(map(column, eachcol(h * Itheta))...)
@assert maximum(abs, H - H') < 1e-6
V = inv(Symmetric((H + H') / 2))
F0 = AD.hessian(frozen, theta)
@assert maximum(abs, F0 - F0') < 1e-10
F = Symmetric((F0 + F0') / 2)
@assert isposdef(V) && isposdef(F)
function shared(x)
    A = G.unpack_lambda(x[p+1:end], p, 2)
    vec(A * A')
end
J = AD.jacobian(shared, theta)
println("units = ", size(Y, 2), ", logLik = ", fit.loglik)
println("theta = ", theta)
println("max adaptive score = ", maximum(abs, score(theta)))
println("fixed gradient = ", AD.gradient(frozen, theta))
println("fixed SE = ", sqrt.(diag(inv(F))))
println("adaptive SE = ", sqrt.(diag(V)))
println("H * v = ", H * sin.(1:length(theta)))
println("shared SE = ", sqrt.(diag(J * V * J'))[tril(trues(p, p))[:]])
