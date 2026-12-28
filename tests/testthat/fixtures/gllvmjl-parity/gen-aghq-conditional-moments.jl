# References for test-w48-aghq-conditional-moments.R, GLLVModels.jl 75a7a9e1.
# julia --project=/path/to/GLLVModels.jl gen-aghq-conditional-moments.jl
using GLLVModels, ForwardDiff, DelimitedFiles, Distributions, LinearAlgebra
const G = GLLVModels

# Differentiate the log integral with a linear tilt in the scores and the
# missing cell's conditional mean. Its derivatives at zero are the posterior
# means and covariance. Keep the fitted quadrature nodes fixed throughout.
function reference(problem, cache, joint, response)
    tilt(t) = G.aghq_frozen_logintegral(
        z -> joint(z) + dot(t, [z; response(z)]), cache, problem.grid)
    t = zeros(length(cache.mode) + 1)
    @show cache.mode cache.inverse_root tilt(t)
    @show ForwardDiff.gradient(tilt, t) ForwardDiff.hessian(tilt, t)
end

function binary()
    y = [1, 0, 1, 0]
    b = [-0.3, 0.4, -1.2, 0.8]
    L = [1.2 0; 0.9 0.8; -0.5 1.1; -0.8 0.7]
    q = G.aghq_binomial_problem(reshape(y, :, 1), 2; k=7, mask=reshape(1:4 .!= 4, :, 1))
    theta = [b; G.pack_lambda(L)]
    cache = only(q.adapt(theta))
    eta(z) = b + L * z
    joint(z) = sum(logpdf.(Normal(), z)) +
        sum(q.row_logpdf(y[i], 1, eta(z)[i], G.LogitLink()) for i in 1:3)
    reference(q, cache, joint, z -> inv(1 + exp(-eta(z)[4])))
end

function poisson()
    raw = readdlm(joinpath(@__DIR__, "data-poisson.csv"), ',', Any; header=true)[1]
    Y = reshape(Int.(raw[:, 3]), 5, :)
    mask = trues(size(Y))
    mask[[1, 12]] .= false
    fit = G.fit_poisson_gllvm(Y; K=1, aghq=9, mask=mask)
    @assert fit.converged && fit.integration.actual == :aghq
    @show fit.loglik
    q = G.aghq_poisson_problem(Y, 1; k=9, mask=mask)
    for (i, s) in ((1, 1), (2, 3))
        eta(z) = fit.β + fit.Λ * z
        joint(z) = logpdf(Normal(), z[1]) +
            sum(logpdf(Poisson(exp(eta(z)[j])), Y[j,s]) for j in 1:5 if mask[j,s])
        reference(q, fit.integration.caches[s], joint, z -> exp(eta(z)[i]))
    end
end

binary()
poisson()
