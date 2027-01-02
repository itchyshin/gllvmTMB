# Frozen-node references for test-w56-aghq-binomial-information.R (#1739).
# julia --project=<GLLVModels.jl at 75a7a9e132395b1a364545b2f24b740650a7e099> gen-w56-aghq-binomial-information.jl
using GLLVModels, ForwardDiff, LinearAlgebra

# All 16 binary patterns, with 5 cells held out across 4 sites.
patterns = [Int((i >> j) & 1) for j in 0:3, i in 0:15]
counts = [13, 4, 6, 5, 5, 3, 3, 6, 4, 3, 3, 5, 6, 5, 5, 14]
Y = patterns[:, reduce(vcat, [fill(i, counts[i]) for i in eachindex(counts)])]
mask = trues(size(Y))
mask[[3,4,12,44,93]] .= false

function reference(link)
    fit = fit_binomial_gllvm(Y; K=1, link, mask, aghq=11, aghq_control=(n_adapt=60,))
    @assert fit.converged && fit.integration.actual === :aghq
    ad = GLLVModels._family_ci(fit, Y; objective=:fit)
    @assert isapprox(ad.nll(ad.θ), -fit.loglik; atol=1e-10)
    covariance = inv(cholesky(Symmetric(ForwardDiff.hessian(ad.nll, ad.θ))))
    grid = GLLVModels.aghq_grid(1, 11)

    # E[p_t(z) | observed responses] as a ratio of two integrals.
    # ForwardDiff differentiates both the integrand and its normalizer.
    function probability(θ, cell)
        t, s = Tuple(cell)
        cache = fit.integration.caches[s]
        η(i, z) = θ[i] + θ[4 + i] * z[1]
        joint(z) = -z[1]^2 / 2 - log(2π) / 2 + sum(
            GLLVModels._aghq_binomial_logpdf(Y[i,s], 1, η(i,z), link)
            for i in axes(Y, 1) if mask[i,s])
        logint(f) = GLLVModels.aghq_frozen_logintegral(f, cache, grid)
        exp(logint(z -> joint(z) + log(GLLVModels.linkinv(link, η(t,z)))) - logint(joint))
    end
    predict_missing(θ) = [probability(θ, cell) for cell in findall(.!mask)]
    J = ForwardDiff.jacobian(predict_missing, ad.θ)
    println(link)
    println("loglik = ", fit.loglik)
    println("parameter_se = ", sqrt.(diag(covariance)))
    println("probability = ", predict_missing(ad.θ))
    println("probability_se = ", sqrt.(diag(J * covariance * J')))
end

reference(LogitLink())
reference(ProbitLink())

# Independent directional check of the moving-node derivative on the grouped
# site in w56_site(). Recompute Julia's conditional mode and scale at every
# perturbation. The frozen objective and re-adapted one agree at t = 0.
function moving_reference(link)
    q = GLLVModels.aghq_binomial_problem(
        reshape([0, 2, 0, 0], 4, 1), 1; k=3, link,
        N=reshape([2, 3, 4, 2], 4, 1), mask=reshape([true, true, false, false], 4, 1),
        offset=reshape([.2, .1, -.15, .4], 4, 1), mode_tol=1e-12)
    function parameters(t)
        b = [-.3, .6, 1.25, -.75] + t * [.5, -.4, .8, -.7]
        vcat(b[1] .+ b[2] .* [-1, .1, .7, .5], b[[3, 4, 4, 3]])
    end
    fixed = q.adapt(parameters(0))
    for moving in (false, true)
        function objective(t)
            θ = parameters(t)
            q.objective(θ, moving ? q.adapt(θ) : fixed)
        end
        h = 0.001
        f = objective.(h .* (-2:2))
        gradient = (f[1] - 8*f[2] + 8*f[4] - f[5]) / (12*h)
        curvature = (-f[1] + 16*f[2] - 30*f[3] + 16*f[4] - f[5]) / (12*h^2)
        println((; link, moving, nll=f[3], gradient, curvature))
    end
end

moving_reference(LogitLink())
moving_reference(ProbitLink())
