# Run with julia --project=<GLLVModels.jl at b4dcbe167> gen-w68-aghq-binomial-rank2.jl
# For a masked trait, P(success | observed) = L(observed, one success) / L(observed).
# Two successes give the second moment. Freeze the SAME adapted rule in each
# ratio, then re-adapt it to the observed data at every parameter perturbation.
using GLLVModels, LinearAlgebra, Optim
const G = GLLVModels
const Y = [2 1 3; 0 0 1; 0 2 1; 0 0 0]
const N = [3 1 4; 2 5 2; 4 3 3; 1 2 1]
const offset = [-.2 .4 .1; .6 -.7 .25; .3 .9 -.35; -.8 -.1 .45]
const targets = [CartesianIndex(3, 1), CartesianIndex(4, 1), CartesianIndex(2, 2)]
const theta = [zeros(4); .9; .75; -.6; .8; -.5; .55; 1.1]

function problem(counts, trials, off, k, extra...)
    mask = trues(size(counts))
    mask[targets] .= false
    y, n = copy(counts), copy(trials)
    for i in unique(extra)
        t = targets[i]
        mask[t] = true
        y[t] = n[t] = count(==(i), extra)
    end
    G.aghq_binomial_problem(y, 2; k=k, N=n, mask=mask, offset=off, mode_tol=1e-12)
end

small(extra...) = problem(Y, N, offset, 7, extra...)
const q = small()
const first_moment = [small(i) for i in 1:3]
const second_moment = [small(i, j) for i in 1:3, j in 1:3]

function reference(x)
    caches = q.adapt(x)
    @assert !any(c.curvature_repaired for c in caches)
    nll = q.objective(x, caches)
    ratio(model) = exp(nll - model.objective(x, caches))
    p = ratio.(first_moment)
    C = ratio.(second_moment) - p * p'
    [nll; p; vec(C)]
end

println("nll, probability, covariance = ", reference(theta))
# A directional check mixes intercepts, diagonals and strict-lower loadings.
d = cos.(1:11)
for h in (1e-4, 1e-5)
    println("derivative, h = ", h, " ", (reference(theta+h*d) - reference(theta-h*d))/(2h))
end

# Fit the moving-node objective itself. This is a parity check of the
# likelihood and its derivatives, independent of the public fitting paths.
function panel(k)
    sites = 1:48
    off = [.2cos(s+3t) for t in 1:4, s in sites]
    trials = [6 + (s+t)%4 for t in 1:4, s in sites]
    z = [1.5sin.(1.2 .* sites) 1.5cos.(2.7 .* sites)]
    eta = off + G.unpack_lambda(theta[5:end], 4, 2) * z' +
        [.4sin(s*t) for t in 1:4, s in sites]
    y = round.(Int, trials ./ (1 .+ exp.(-eta)))
    build(extra...) = problem(y, trials, off, k, extra...)
    observed = build()
    future = [build(i) for i in 1:3]
    objective(x) = observed.objective(x, observed.adapt(x))
    function probabilities(x)
        a = observed.adapt(x)
        exp.([observed.objective(x, a) - r.objective(x, a) for r in future])
    end
    opt = Optim.optimize(objective, theta, Optim.BFGS(), Optim.Options(g_tol=1e-6))
    x = Optim.minimizer(opt)
    println("converged, nll, theta = ", (Optim.converged(opt), objective(x), x))
    @assert Optim.converged(opt)
    @assert !any(c.curvature_repaired for c in observed.adapt(x))
    println("probabilities = ", probabilities(x))
    # Re-adapt at each side of every difference, including mixed partials.
    for h in (2e-4, 1e-4)
        steps = eachcol(h * Matrix{Float64}(I, 11, 11))
        jac = hcat([(probabilities(x+d) - probabilities(x-d))/(2h) for d in steps]...)
        H = [(objective(x+d+e)-objective(x+d-e)-objective(x-d+e)+objective(x-d-e))/(4h^2)
             for d in steps, e in steps]
        @assert isposdef(Symmetric(H))
        println("probability SE, h = ", h, " ", sqrt.(diag(jac * (H \ jac'))))
    end
end
panel(5)
