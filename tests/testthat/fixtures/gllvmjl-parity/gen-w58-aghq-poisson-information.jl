# From this directory, julia --project=<GLLVModels.jl 75a7a9e1> gen-w58-aghq-poisson-information.jl
# The public Wald covariance uses frozen nodes. For the moving-node reference
# differentiate Newton updates, independently of R's implicit derivatives.
using GLLVModels, ForwardDiff, LinearAlgebra, DelimitedFiles

raw = readdlm(joinpath(@__DIR__, "data-poisson.csv"), ',', Any; header=true)[1]
Y = reshape(parse.(Float64, string.(raw[:, 3])), 5, :)
offset = reshape(0.18 .* sin.(0.7 .* eachindex(Y)), size(Y))
mask = trues(size(Y))
mask[[1, 3, 9, 40, 67, 233, 355, 388, 397]] .= false
k = 9
fit = fit_poisson_gllvm(Y; K=1, aghq=k, mask, offset,
    aghq_control=(n_adapt=30, multistart=false))
@assert fit.integration.actual == :aghq && fit.converged
problem = GLLVModels.aghq_poisson_problem(Y, 1; k, mask, offset)
theta = fit.theta_packed
frozen(t) = problem.objective(t, fit.integration.caches)
V = vcov(fit, Y; mask, offset)
@assert V ≈ inv(ForwardDiff.hessian(frozen, theta))

function site(t, s)
    b, l = t[1:5], t[6:10]
    idx = findall(mask[:, s])
    eta(z) = b .+ offset[:, s] .+ l .* z
    mu(z) = exp.(eta(z)[idx])
    h(z) = 1 + dot(l[idx].^2, mu(z))
    m = fit.integration.caches[s].mode[1] + zero(t[1])
    for _ in 1:4
        m += (dot(l[idx], Y[idx, s] - mu(m)) - m) / h(m)
    end
    z = m .+ vec(problem.grid.nodes) ./ sqrt(h(m))
    logp = problem.grid.logw .- (z.^2 .+ log(2pi) .+ log(h(m))) ./ 2
    for j in idx
        a = b[j] .+ offset[j, s] .+ l[j] .* z
        logp .+= Y[j, s] .* a .- exp.(a) .- sum(log, 1:Int(Y[j, s]); init=0.0)
    end
    ll = GLLVModels._aghq_logsumexp(logp)
    weights = exp.(logp .- ll)
    rate = exp.(b[1] .+ offset[1, s] .+ l[1] .* z)
    (; ll, mean=dot(weights, rate))
end
moving(t) = -sum(site(t, s).ll for s in axes(Y, 2))
@assert isapprox(moving(theta), -fit.loglik; atol=1e-8)
H = ForwardDiff.hessian(moving, theta)
g = ForwardDiff.gradient(t -> site(t, 1).mean, theta)
println("loglik = ", fit.loglik, ", theta = ", theta)
println("frozen se = ", sqrt.(diag(V)))
println("moving score = ", -ForwardDiff.gradient(moving, theta))
println("moving se = ", sqrt.(diag(inv(H))))
println("moving cross block = ", diag(H[1:5, 6:10]))
println("held-out rate = ", site(theta, 1).mean, ", gradient = ", g)
println("parameter se = ", sqrt(dot(g, H \ g)))
