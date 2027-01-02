# Run with GLLVModels.jl 44c8331c25e8f7243552c472100527356cbe7692
# and ForwardDiff in the active project. No random draws or fitted estimates.
# julia --project=... gen-w76-aghq-ordinal.jl > w76-aghq-ordinal.csv
using GLLVModels, ForwardDiff, LinearAlgebra
const G = GLLVModels

function reference(link, d, k)
    y = [2, 4, 1, 0, 0]
    cuts = [[0., .9], [0., .6, 1.4], [0.], [0., .75], [0., .5, 1.6]]
    β = [.2, -.15, .1, -.4, .7]
    Λ = [.7 0; -.45 .8; .35 .5; .9 -.3; -.6 .7][:, 1:d]
    problem = G.aghq_ordinal_problem(reshape(y, :, 1), d; k, link,
        C=length.(cuts) .+ 1, mask=reshape(y .> 0, :, 1))
    θ = [β; G.pack_lambda(Λ); log.([.9, .6, .8, .75, .5, 1.1])]
    caches = problem.adapt(θ)
    cache = only(caches)
    @assert !cache.curvature_repaired
    ll = -problem.objective(θ, caches)

    # Derivatives of the log moment generating function at zero. Tilting
    # the category probabilities gives their latent covariance. Tilting
    # the indicators themselves also integrates over future outcomes.
    function cumulant(t, predictive)
        function joint(z)
            η = β + Λ * z
            prob(i, c) = G._ord_prob(c, η[i], cuts[i], link)
            v = -dot(z, z)/2 - d*log(2π)/2 + dot(t[1:d], z)
            for i in 1:3
                v += log(max(prob(i, y[i]), 1e-12))
            end
            for (i, r) in ((4, d+1:d+3), (5, d+4:d+7))
                p = [prob(i, c) for c in 1:length(r)]
                v += predictive ? log(dot(p, exp.(t[r]))) : dot(p, t[r])
            end
            v
        end
        G.aghq_frozen_logintegral(joint, cache, problem.grid)
    end
    t = zeros(d+7)
    @assert abs(cumulant(t, true) - ll) < 1e-12
    μ = ForwardDiff.gradient(x -> cumulant(x, true), t)
    V = ForwardDiff.hessian(x -> cumulant(x, true), t)
    U = ForwardDiff.hessian(x -> cumulant(x, false), t)
    # Pad unused rank-one slots so both ranks have the same columns.
    pad(v, n) = [v; fill("NA", n-length(v))]
    row = [link isa G.LogitLink ? "logit" : "probit", d, k, ll,
           pad(cache.mode, 2)..., pad(vec(cache.inverse_root), 4)...]
    for i in eachindex(μ)
        println(join([row; i; μ[i]; pad(V[i, :], 9); pad(U[i, :], 9)], ','))
    end
end

println(join(["link","d","k","ll","z1","z2","a11","a21","a12","a22",
              "index","mean",("pred$i" for i in 1:9)...,("latent$i" for i in 1:9)...], ','))
for link in (G.LogitLink(), G.ProbitLink()), d in 1:2, k in (5, 15)
    reference(link, d, k)
end
