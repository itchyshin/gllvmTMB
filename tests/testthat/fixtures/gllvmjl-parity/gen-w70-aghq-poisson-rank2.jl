# Reference for test-w70-aghq-poisson-rank2.R. Run with Julia 1.13.5,
# julia --project=<GLLVModels.jl at b4dcbe167154024fcdbffcac5637ded081cd1a3d> <this file>
using GLLVModels, LinearAlgebra

y = [2, 0, 99, 4, 99]
mask = [true, true, false, true, false]
offset = [0.1, -0.25, 0.35, 0.15, -0.4]
beta = [0.3, -0.4, 0.55, 0.1, -0.2]
L = [0.8 0; -0.4 0.65; 0.9 -0.55; 0.25 0.45; -0.7 0.6]
theta = [beta; GLLVModels.pack_lambda(L)]

# Completing the square in the N(0,I) prior gives the unnormalised
# moment generating function. Re-adapt for every shift instead of
# accumulating rate moments at the original posterior nodes.
function logmgf(a)
    p = GLLVModels.aghq_poisson_problem(hcat(y), 2; k=41, mask=hcat(mask),
                                       offset=hcat(offset + L*a))
    return dot(a, a)/2 - p.objective(theta, p.adapt(theta))
end

# Derivatives at zero give the two score moments. Derivatives at L[j,:]
# give the posterior score means under each rate tilt.
function moments()
    e = Matrix{Float64}(I, 2, 2)
    h = 0.002
    D(f, a, v) = (f(a-2h*v) - 8f(a-h*v) + 8f(a+h*v) - f(a+2h*v))/(12h)
    score(a) = [D(logmgf, a, u) for u in eachcol(e)]
    z = zeros(2)
    ll = logmgf(z)
    m = score(z)
    V = hcat([D(score, z, u) for u in eachcol(e)]...)
    # The adapter discards masked offsets. Use the original offsets for prediction.
    A = L[.!mask, :]
    b = (beta + offset)[.!mask]
    mu = [exp(b[i] + logmgf(a) - ll) for (i, a) in enumerate(eachrow(A))]
    C = [exp(b[i] + b[j] + logmgf(A[i,:]+A[j,:]) - ll) - mu[i]*mu[j]
         for i in eachindex(mu), j in eachindex(mu)]
    cross = hcat([mu[i]*(score(A[i,:]) - m) for i in eachindex(mu)]...)
    @show ll m V mu C cross
end
moments()

# Link variance uses the fitted rates only where counts were observed.
rates = [2.0 1e6 4; 1e5 2 1e7; 1 2 3]
seen = Bool[1 0 1; 0 1 0; 0 0 0]
means = GLLVModels._masked_trait_mean(rates, seen)
@show [GLLVModels._link_residual_one(GLLVModels.Poisson(), GLLVModels.LogLink(), r, nothing) for r in means]
