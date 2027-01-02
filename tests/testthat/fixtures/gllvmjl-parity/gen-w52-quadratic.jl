# Regenerate the references in test-w52-quadratic-response.R with
# julia --project=<GLLVModels.jl at 75a7a9e1> gen-w52-quadratic.jl
using GLLVModels, Distributions
const G = GLLVModels
showvec(label, x) = println(label, " = c(", join(repr.(vec(x)), ", "), ")")

# Responses in rows, sites in columns. D is unrestricted even above the
# diagonal of the lower-triangular linear loadings.
Y = [0 3 2 1; 4 1 2 3; 2 0 5 1]
N = [5 4 6 3; 7 2 4 5; 3 6 8 4]
L = [0.5 0; -0.8 0.4; 0.2 -0.45]
D = [-0.12 0.04; 0.09 -0.15; -0.04 -0.12]
b = [0.5, -0.25, 0.1]
for (f, y, link, disp) in (
        (Poisson(), Y, G.LogLink(), NaN),
        (Binomial(), Y, G.LogitLink(), NaN),
        (NegativeBinomial(), Y, G.LogLink(), 2.5),
        (Gamma(), (Y .+ 1) ./ 3, G.LogLink(), 3.2),
        (Beta(), (Y .+ 1) ./ (N .+ 2), G.LogitLink(), 7.5))
    n = f isa Binomial ? N : ones(Int, size(Y))
    fam = G._cov_family(f, disp)
    ll(d; kw...) = G.quadratic_marginal_loglik_laplace(fam, y, n, L, d, b, link; kw...)
    lin = G.marginal_loglik_laplace(fam, y, n, L, b, link)
    println(nameof(typeof(f)), "   observed, Fisher, D = 0, linear")
    showvec("loglik", [ll(D), ll(D; hessian=:fisher), ll(zero(D)), lin])
    fit = G.QuadraticFit(f, b, L, D, disp, link, ll(D), true, 0, f isa Binomial ? N : nothing)
    showvec("scores", G.getLV(fit, y; rotate=false))
    showvec("rotated", G.getLV(fit, y))
    showvec("response", G.predict(fit, y))
    f isa Binomial && showvec("override", G.predict(fit, y; N=N .+ 2))
end

counts = [1 3 4 2 5 3 8 3 1 6 3 9 2 2 4 7;
          7 5 1 4 3 6 1 3 6 2 5 3 3 8 4 1;
          1 4 5 6 6 4 2 6 2 3 3 1 4 1 4 3]
trials = [10 + mod(i + 3j, 5) for i in 1:3, j in 1:16]
for (f, n) in ((Poisson(), nothing), (Binomial(), trials))
    fit = G.fit_quadratic_gllvm(counts; family=f, N=n, K=1)
    println(nameof(typeof(f)), "  ", fit.converged, "   ", repr(fit.loglik))
    showvec("beta", fit.β)
    showvec("shared", fit.Λ * fit.Λ')
    showvec("D", fit.D)
    showvec("response", G.predict(fit, counts)[:, 1:2])
end

for (f, y) in ((Gamma(), counts), (Beta(), counts ./ 10))
    fit = G.fit_quadratic_gllvm(y; family=f, K=1)
    println(nameof(typeof(f)), "  ", fit.converged)
    showvec("loglik, dispersion", [fit.loglik, fit.dispersion])
end

nb = G.fit_quadratic_gllvm(counts .^ 2; family=NegativeBinomial(), K=1)
showvec("NB2 loglik, size", [nb.loglik, nb.dispersion])
# At this second fit the optimizer stops with a large finite difference.
# Re-evaluate the reported point rather than comparing optimizer flags.
sparse_y = 3 .* counts
sparse_y[1, [3, 7, 13]] .= 0
sparse_y[2, [6, 11]] .= 0
sparse_y[3, [4, 7, 12, 14]] .= 0
s = G.fit_quadratic_gllvm(sparse_y; family=NegativeBinomial(), K=1)
@show s.converged s.β s.Λ s.D s.dispersion
at(h) = G.quadratic_marginal_loglik_laplace(
    G._cov_family(s.family, s.dispersion), sparse_y, ones(Int, size(counts)),
    s.Λ, s.D, s.β + [h, 0, 0], G.LogLink())
showvec("NB2 loglik, intercept slope", [at(0), (at(1e-5) - at(-1e-5)) / 2e-5])
