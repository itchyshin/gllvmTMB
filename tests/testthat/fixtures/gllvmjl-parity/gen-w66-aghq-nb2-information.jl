# Reproduce the R test references with GLLVModels.jl b4dcbe167 (Julia 1.12).
# julia --project=/path/to/GLLVModels.jl gen-w66-aghq-nb2-information.jl
using GLLVModels, ForwardDiff, LinearAlgebra

# Rows in the existing fixture are ordered by site, then trait.
rows = split.(readlines(joinpath(@__DIR__, "data-offset-nbinom2.csv"))[2:end], ',')
Y = reshape([parse(Int, row[3]) for row in rows], 5, :)
off = reshape([parse(Float64, row[4]) for row in rows], size(Y))
mask = trues(size(Y))
mask[[7, 83, 211, 410]] .= false

# Check group order as well as tying nonadjacent traits. The finite-difference
# reference differentiates the complete adaptive objective, including its scale.
group = [8, 3, 8, 3, 3]
theta = [0.4, 0.2, -0.3, 0.7, 0.1, 0.9, -0.6, 0.8, 0.5, -0.4, log(2.5), log(4.0)]
for k in (3, 25)
    q = GLLVModels.aghq_nb2_problem(Y, 1; k, group, mask, offset=off)
    cache = q.adapt(theta)
    fixed(t) = q.objective(t, cache)
    moving(t) = q.objective(t, q.adapt(t))
    h = 0.0002
    D = h * Matrix{Float64}(I, length(theta), length(theta))
    grad = [(moving(theta - 2d) - 8 * moving(theta - d) + 8 * moving(theta + d) -
             moving(theta + 2d)) / (12h) for d in eachcol(D)]
    println("k=", k, " NLL=", fixed(theta))
    println("frozen gradient ", ForwardDiff.gradient(fixed, theta))
    println("moving gradient ", grad)
    direction = collect(1:12) / 12
    path(t) = moving(theta + t * direction)
    step = 0.002
    println("moving directional curvature ",
        (-path(2step) + 16path(step) - 30path(0) + 16path(-step) - path(-2step)) / (12step^2))
end

# Use the two panels to check a restart away from the Poisson limit.
extra = split.(readlines(joinpath(@__DIR__, "data-nbinom2.csv"))[2:end], ',')
Y = hcat(Y, reshape([parse(Int, row[3]) for row in extra], 5, :))
off = hcat(off, zeros(size(off)))
mask = hcat(mask, trues(size(mask)))
fit = GLLVModels.fit_nb_gllvm_grouped_aghq(Y; K=1, aghq=25, mask, offset=off)
@assert fit.integration.actual == :aghq && fit.converged
println("native loglik ", fit.loglik, " size ", fit.r_group)
q = GLLVModels.aghq_nb2_problem(Y, 1; k=25, mask, offset=off)
start = copy(fit.theta_packed)
start[11:15] .= 0
run = GLLVModels.aghq_outer_optimize(start, q.adapt, q.objective;
    grad_tol=1e-5, grad_tol_rel=0, iter_cap=25)
@assert run.converged
theta_fit = run.parameters
println("restart loglik ", -run.objective, " beta ", theta_fit[1:5],
        " size ", exp.(theta_fit[11:15]))
println("first column of Sigma ", theta_fit[6:10] * theta_fit[6])
H = ForwardDiff.hessian(t -> q.objective(t, run.adaptation), theta_fit)
println("frozen SE ", sqrt.(diag(inv(cholesky(Symmetric(H))))))
