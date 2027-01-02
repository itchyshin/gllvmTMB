# Rebuild the references in test-w54-constrained-ordination.R with
# julia --project=/path/to/GLLVModels.jl gen-w54-constrained.jl
# GLLVModels.jl 75a7a9e132395b1a364545b2f24b740650a7e099, Julia 1.12.6.
using GLLVModels, DelimitedFiles, Distributions, LinearAlgebra
BLAS.set_num_threads(1)

function panel(file)
    data = readdlm(joinpath(@__DIR__, "data-$file.csv"), ',', Any; skipstart=1)
    reshape(Float64.(data[1:500, 3]), 5, 100)
end

# Same two gradients for every family. Continuous responses use the first
# 100 sites of the existing complete panels, paired by site index.
raw = readdlm(joinpath(@__DIR__, "data-xcov-poisson.csv"), ',', Any; skipstart=1)
X = Float64.(raw[1:5:end, 4:5])
trials = [4 + mod(i + s, 4) for i in 1:5, s in 1:100]

function reference(label, Y, family; K=1, N=nothing)
    fit = fit_concurrent_gllvm(Y; family, X, K, N, g_tol=1e-6)
    ci = GLLVModels.confint_constrained(fit, Y, X; N)
    eta = GLLVModels.predict(fit, Y, X; type=:link, N)
    scores = GLLVModels.getLV(fit, Y, X; N)
    # Rotation-invariant slopes and shared covariance, plus conditional
    # predictions and two standard errors on the original covariate scale.
    println(label, "  converged=", fit.converged, "  pd=", ci.pd_hessian)
    for v in (fit.loglik, fit.dispersion, fit.β, fit.Λ * fit.B',
              fit.Λ * fit.Λ'[:, 1:K], eta[:, 1], scores[1,:],
              ci.se[[1, findfirst(==("B[1,1]"), ci.term)]])
        println(join(repr.((v isa Number ? [v] : vec(v))), ", "))
    end
    flush(stdout)
end

reference("poisson", panel("xcov-poisson"), Poisson())
reference("rank2", panel("xcov-poisson"), Poisson(); K=2)
reference("binomial", panel("xcov-binomial"), Binomial())
reference("grouped", min.(panel("xcov-poisson"), trials), Binomial(); N=trials)
reference("nbinom2", panel("xcov-nbinom2"), NegativeBinomial())
reference("gamma", panel("cl-gamma"), Gamma())
reference("beta", panel("cl-beta"), Beta())
