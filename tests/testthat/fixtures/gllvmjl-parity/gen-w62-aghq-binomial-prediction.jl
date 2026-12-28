# Run with julia --project=/path/to/GLLVModels.jl at 75a7a9e132395b1a364545b2f24b740650a7e099.
# Reproduce the references in test-w62-aghq-binomial-prediction.R.
using GLLVModels, ForwardDiff, LinearAlgebra
const GM = GLLVModels

function panel()
    y = [NaN NaN 0 2 NaN; NaN NaN NaN NaN NaN; 2 0 1 1 NaN]
    for c in 0:2, b in 0:2, a in 0:2
        m = (a-1)^2 + (b-1)^2 + (c-1)^2
        freq = 1 + round(Int, 12 * exp(-0.88m + 0.30*(a-b+c-1)^2))
        y = hcat(y, repeat([a,b,c], 1, freq))
    end
    y
end

function reference(link, k)
    y = panel()
    problem(y, n) = GM.aghq_binomial_problem(y, 1; k, link, N=n, mask=isfinite.(y))
    q = problem(y, fill(2, size(y)))
    # Refresh the proposal after each Newton step. At high orders the gradient
    # and Hessian on the last grid approximate the integrated derivatives.
    theta = [0., 0., 0., 0.8, -0.8, 0.8]
    for step in 1:12
        caches = q.adapt(theta)
        obj = x -> q.objective(x, caches)
        score = ForwardDiff.gradient(obj, theta)
        norm(score, Inf) < 1e-10 && break
        theta -= ForwardDiff.hessian(obj, theta) \ score
    end
    caches = q.adapt(theta)
    obj = x -> q.objective(x, caches)
    @assert norm(ForwardDiff.gradient(obj, theta), Inf) < 1e-9
    H = ForwardDiff.hessian(obj, theta)
    @assert maximum(abs, H - H') < 1e-10
    info = Symmetric((H + H') / 2)
    @assert isposdef(info)

    # Independent probability ratios. Append one or two successes at the
    # target site, then divide its marginal likelihood by the observed one.
    function loglik(site, successes...)
        col = copy(y[:,site:site])
        n = fill(2, 3, 1)
        for t in unique(successes)
            col[t] = n[t] = count(==(t), successes)
        end
        a = problem(col, n)
        cache = a.adapt(theta)
        x -> -a.objective(x, cache)
    end
    cells = findall(isnan, y)
    function ratio(site, traits...)
        joint, observed = loglik(site, traits...), loglik(site)
        x -> exp(joint(x) - observed(x))
    end
    f = [ratio(s,t) for (t,s) in Tuple.(cells)]
    mu = x -> [g(x) for g in f]
    J = ForwardDiff.jacobian(mu, theta)
    V = J * (info \ J')
    p = mu(theta)
    latent = [ratio(1,i,j)(theta) - p[i]*p[j] for i in 1:2, j in 1:2]
    (; theta, nll=obj(theta), p, latent, se=sqrt.(diag(V)), cross=V[1,3],
       within=V[1,2], derivative=J[1,:], info)
end

for link in (GM.LogitLink(), GM.ProbitLink())
    a, b = reference(link, 31), reference(link, 41)
    println(link)
    for key in keys(b)
        diff = maximum(abs, a[key] .- b[key])
        println(key, " = ", b[key], " (order change ", diff, ")")
        @assert diff < 1e-6
    end
end
