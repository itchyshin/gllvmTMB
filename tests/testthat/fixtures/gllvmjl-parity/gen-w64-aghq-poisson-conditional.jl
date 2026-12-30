# Regenerate test-w64-aghq-poisson-conditional.R with GLLVModels.jl
# b4dcbe167154024fcdbffcac5637ded081cd1a3d, Julia 1.12.6:
# julia --project=/path/to/GLLVModels.jl gen-w64-aghq-poisson-conditional.jl
#
# Factor the full predictor covariance. Julia integrates over three joint
# axes, whereas R integrates over one shared and three nested unique axes.
using GLLVModels, LinearAlgebra
const G = GLLVModels

function reference(y, offset, observed, k)
    beta = [0.2, -0.1, 0.45]
    loading = [0.65, -0.45, 0.55]
    S = loading * loading' + Diagonal([0.35, 0.5, 0.4].^2)
    L = Matrix(cholesky(S).L)
    theta = G.pack_lambda(L)
    @assert G.unpack_lambda(theta, 3, 3) ≈ L
    problem = G.aghq_poisson_problem(reshape(y, 3, 1), 3; k,
        offset=reshape(offset, 3, 1), mask=reshape(observed, 3, 1))
    function loglik(b)
        par = vcat(b, theta)
        -problem.objective(par, problem.adapt(par))
    end
    ll = loglik(beta)
    # Exponential tilting shifts the Gaussian prior mean by S*t. This
    # likelihood ratio also works when the target count is unobserved.
    moment(t) = exp(dot(t, beta + offset + S * t / 2) + loglik(beta + S * t) - ll)
    e = eachcol(Matrix{Float64}(I, 3, 3))
    m = moment.(e)
    V = [moment(i + j) for i in e, j in e] - m * m'
    # Gaussian integration by parts recovers the posterior link moments.
    D = Diagonal(Float64.(observed))
    score = D * (y - m)
    H = D * (V - Diagonal(m)) * D
    (; ll, m, V, link_mean=beta + offset + S * score, link_cov=S + S * H * S,
       score_mean=dot(loading, score), score_var=1 + dot(loading, H * loading))
end

for (y, off, obs) in (([0, 4, 1], [0.1, 0.0, -0.3], trues(3)),
                      ([3, 0, 2], [-0.2, 0.25, 0.2], [false, true, false]))
    for k in (17, 25)
        println("k=", k)
        for (name, x) in pairs(reference(y, off, obs, k))
            println(name, " = ", repr(x))
        end
    end
end
