# Recreate the fixed-parameter references in test-w72-aghq-ordination.R.
# julia --project=/path/to/environment gen-w72-aghq-ordination.jl
# GLLVModels.jl b4dcbe167154024fcdbffcac5637ded081cd1a3d, Julia 1.13.5
using GLLVModels, LinearAlgebra, ForwardDiff
const G = GLLVModels

# The gradient and Hessian of log E[exp(h'z) | y] at h=0 give the mean
# and covariance. Freeze the adaptation while differentiating in h.
function reference(y, trials, mask, base, loading, link)
    p, n = size(y)
    d = size(loading, 2)
    beta = base[:, 1]
    q = G.aghq_binomial_problem(y, d; k=25, link, mask, N=trials, offset=base .- beta)
    theta = vcat(beta, G.pack_lambda(loading))
    @assert G.unpack_lambda(theta[p+1:end], p, d) == loading
    caches = q.adapt(theta)
    data = q.data
    total = 0.0
    for s in 1:n
        c = caches[s]
        @assert !c.curvature_repaired
        function joint(z)
            value = -(sum(abs2, z) + d * log(2pi)) / 2
            for t in 1:p
                data.mask[t, s] || continue
                eta = beta[t] + data.offset[t, s] + dot(loading[t, :], z)
                value += q.row_logpdf(data.responses[t, s], data.trials[t, s], eta, link)
            end
            return value
        end
        f(h) = G.aghq_frozen_logintegral(z -> joint(z) + dot(h, z), c, q.grid)
        h = zeros(d)
        total += f(h)
        mu = ForwardDiff.gradient(f, h)
        V = ForwardDiff.hessian(f, h)
        println(join(vcat(c.mode, mu, vec(V)), ", "))
    end
    @assert isapprox(total, -q.objective(theta, caches); atol=1e-10, rtol=0)
end

if abspath(PROGRAM_FILE) == @__FILE__
    y = [0 2 0; 3 4 0; 2 1 0; 0 0 0]
    trials = [1 3 1; 4 4 1; 2 2 1; 1 6 1]
    mask = Bool[1 1 0; 1 1 0; 1 0 0; 0 1 0]
    base = [-0.6 0.2 0; 0.4 0.3 0; -0.2 -0.1 0; 0.1 -0.3 0]
    L = [0.85 0; -0.5 0.95; 0.3 0.6; 0.7 -0.4]
    for (d, link) in ((1, G.ProbitLink()), (2, G.LogitLink()), (2, G.ProbitLink()))
        println("rank ", d, ", ", link, ": mode, mean, covariance (column-major)")
        reference(y, trials, mask, base, L[:, 1:d], link)
    end
end
