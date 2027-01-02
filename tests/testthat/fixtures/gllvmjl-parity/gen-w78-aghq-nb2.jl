# Run with Julia 1.13.5 and GLLVModels.jl 44c8331c25e8f7243552c472100527356cbe7692.
# julia --project=<environment> gen-w78-aghq-nb2.jl > w78-aghq-nb2.csv
using GLLVModels, LinearAlgebra
const G = GLLVModels

# For a Gaussian prior, tilting by exp(a'z) shifts all intercepts by Lambda*a.
# Differentiate the log integral at fixed, high-order nodes for score moments.
# Re-adapt at each shift for the first and second rate moments.
function reference(d, site, k)
    L = [0.8 0; -0.5 0.6; 0.3 -0.4; 0.65 0.45; -0.75 -0.25][:, 1:d]
    beta = [0.3, 1.1, -0.5, 0.7, -0.2]
    off = [0.2, -0.5, 0.1, -0.25, 0.4]
    size = [1.3, 4.0, 0.6, 2.5, 0.4]
    y = [0 8 0; 6 0 0; 2 0 0; 0 0 0; 0 0 0][:, site:site]
    mask = reshape([true, site != 2, true, false, false], :, 1)
    prob = G.aghq_nb2_problem(y, d; k, mask, offset=reshape(off, :, 1))
    par(a) = vcat(beta + L*a, G.pack_lambda(L), log.(size))
    function tilt(a)
        cache = prob.adapt(par(a))
        logint(t) = dot(t, t)/2 - prob.objective(par(t), cache)
        logint
    end
    zero = zeros(d)
    base = tilt(zero)
    z = G.ForwardDiff.gradient(base, zero)
    V = G.ForwardDiff.hessian(base, zero)
    idx = 4:5
    eta = beta[idx] + off[idx]
    a = [L[j, :] for j in idx]
    m = [exp(eta[i] + tilt(t)(t) - base(zero)) for (i, t) in enumerate(a)]
    cross = hcat([m[i] * (G.ForwardDiff.gradient(tilt(t), t) - z)
                  for (i, t) in enumerate(a)]...)
    raw = [exp(eta[i] + eta[j] + tilt(t+u)(t+u) - base(zero))
           for (i, t) in enumerate(a), (j, u) in enumerate(a)]
    rates = raw - m*m'
    counts = rates + Diagonal(m + diag(raw) ./ size[idx])
    (; score_mean=z, score_cov=V, rate_mean=m, score_rate_cov=cross,
       rate_cov=rates, count_cov=counts)
end

println("rank,site,quantity,index,value")
for d in 1:2, site in 1:3
    low, high = reference(d, site, 41), reference(d, site, 61)
    for (key, values) in pairs(high)
        @assert maximum(abs.(values - low[key])) < 1e-8
        for (i, value) in enumerate(values)
            println(join((d, site, key, i, value), ","))
        end
    end
end
