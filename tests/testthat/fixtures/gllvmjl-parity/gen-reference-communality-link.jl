# Writes reference-communality-link.csv and reference-communality-link-meta.csv:
# GLLVModels.jl per-trait communality, link-implicit residual, total Sigma and
# correlation on non-Gaussian latent fits, for
# test-gllvmjl-parity-communality-link.R. NOT run by the test suite; provenance
# only. Needs GLLVModels.jl checked out at the commit pinned in GLLVMJL_COMMIT,
# developed into a Julia project that also has CSV and DataFrames:
#   julia --project=<env> gen-reference-communality-link.jl <path/to/GLLVModels.jl>
# Run from tests/testthat/fixtures/gllvmjl-parity/. Reads the existing
# data-poisson.csv and data-binomial.csv (written by gen-data.R) and
# data-cl-*.csv (written by gen-data-communality-link.R).
#
# Cases: Poisson K = 1 and K = 2, Binomial (logit) K = 1, each
# `fit_gllvm(Y; family, K)` = gllvmTMB `latent(0 + trait | site, d = K,
# unique = FALSE)`. Recorded: loglik; `communality(fit, Y)` per trait, the
# Julia share of latent variance in latent + link-implicit residual variance;
# `link_residual(fit, Y)` per trait (the link-implicit residual variance);
# `sigma_y_site(fit, Y)` = Lambda Lambda^T + diag(link residual) and
# `correlation(fit, Y)`, its correlation matrix (both p x p).
# Gamma (log) K = 1 and Beta (logit) K = 1 are
# `fit_gllvm(Y; family = Gamma(), K = 1, disp_group = :species)` and
# `fit_gllvm(Y; family = GLLVModels.Beta(), K = 1)` = gllvmTMB `latent(0 + trait
# | site, d = 1, unique = FALSE)` with its default per-trait phi. These return
# GammaGroupedFit / BetaGroupedFit, which at this commit have no
# `communality(fit, Y)` / `link_residual(fit, Y)` / `sigma_y_site` methods, so
# their rows are assembled from public pieces: per-trait fitted mean
# mu_t = mean_s predict(fit, Y; type = :response)[t, s], the scalar
# `link_residual(family, link, mu_t, dispersion_t)` with the per-trait shape
# (fit.α) or precision (fit.φ), and Lambda Lambda^T + diag(link residual).
# Dispersion is recorded too.
# Ordinal probit / logit K = 1 are `fit_ordinal_gllvm_pertrait(Y; K = 1, link)`
# (OrdinalPerTraitFit, native methods) = gllvmTMB ordinal_probit() /
# ordinal_logit(). Student-t K = 1 is `fit_gllvm(Y; family = StudentTFamily(4.0),
# K = 1, disp_group = :species)` = gllvmTMB student(df = 4) with per-trait scale;
# StudentTFit has `link_residual(fit, Y)` but no communality / sigma_y_site /
# correlation method at this commit, so those rows are assembled from
# `link_residual(fit, Y)` and the fitted Lambda; its per-trait scale is the
# `dispersion` row.
# Binomial K = 2 is left out: at this commit `fit_gllvm` stops there unconverged
# at a Heywood solution (runaway loading on trait 2), a different optimum from
# gllvmTMB's.
using GLLVModels, CSV, DataFrames, LinearAlgebra, Statistics
using GLLVModels: link_residual, sigma_y_site, correlation
using GLLVModels.Distributions: Poisson, Binomial, Gamma

const GLLVMJL_COMMIT = "dc132ec95c90a1172dda90e2f7ba25c885698898"
src = ARGS[1]
head = strip(read(`git -C $src rev-parse HEAD`, String))
head == GLLVMJL_COMMIT || error("GLLVModels.jl checkout is at $head, not $GLLVMJL_COMMIT")
loaded = Base.pkgdir(GLLVModels)
realpath(loaded) == realpath(src) ||
    error("Julia loaded GLLVModels from $loaded, not the checked-out $src")
dirty = strip(read(`git -C $src status --porcelain --untracked-files=no`, String))
isempty(dirty) || error("GLLVModels.jl checkout has local edits")

wide(d) = begin
    traits = sort(unique(d.trait)); sites = sort(unique(d.site))
    nrow(d) == length(traits) * length(sites) ||
        error("data are not one row per site and trait")
    Y = fill(NaN, length(traits), length(sites))
    for r in eachrow(d)
        i = findfirst(==(r.trait), traits); j = findfirst(==(r.site), sites)
        isnan(Y[i, j]) || error("duplicate row for trait $(r.trait), site $(r.site)")
        Y[i, j] = r.y
    end
    Y
end

function push_matrices!(rows, case, S, R)
    for i in axes(S, 1), j in axes(S, 2)
        push!(rows, (case, "Sigma_total", i, j, S[i, j]))
    end
    for i in axes(R, 1), j in axes(R, 2)
        push!(rows, (case, "correlation", i, j, R[i, j]))
    end
end

rows = DataFrame(case = String[], quantity = String[], i = Int[], j = Int[], value = Float64[])
meta = DataFrame(case = String[], family = String[], K = Int[], route = String[],
                 converged = Bool[], loglik = Float64[])
native_cases = (
    ("poisson", "data-poisson.csv", 1, Y -> fit_gllvm(Y; family = Poisson(), K = 1)),
    ("poisson", "data-poisson.csv", 2, Y -> fit_gllvm(Y; family = Poisson(), K = 2)),
    ("binomial", "data-binomial.csv", 1, Y -> fit_gllvm(Y; family = Binomial(), K = 1)),
    ("ordinal_probit", "data-cl-ordinal_probit.csv", 1,
     Y -> fit_ordinal_gllvm_pertrait(Y; K = 1, link = ProbitLink())),
    ("ordinal_logit", "data-cl-ordinal_logit.csv", 1,
     Y -> fit_ordinal_gllvm_pertrait(Y; K = 1, link = LogitLink())))
for (fam, file, K, fitfn) in native_cases
    Y = wide(CSV.read(file, DataFrame))
    # Counts and categories as Int: communality() (via getLV) refuses
    # non-integer-typed responses.
    # Int.() errors on a non-integral value instead of rounding it.
    fam in ("poisson", "ordinal_probit", "ordinal_logit") && (Y = Int.(Y))
    fit = fitfn(Y)
    case = "$(fam)_K$(K)"
    c = communality(fit, Y)
    push!(rows, (case, "loglik", 0, 0, fit.loglik))
    for t in eachindex(c)
        push!(rows, (case, "communality", t, 0, c[t]))
    end
    v = link_residual(fit, Y)
    for t in eachindex(v)
        push!(rows, (case, "link_residual", t, 0, v[t]))
    end
    S = Matrix{Float64}(sigma_y_site(fit, Y)); R = Matrix{Float64}(correlation(fit, Y))
    push_matrices!(rows, case, S, R)
    push!(meta, (case, fam, K, string(nameof(typeof(fit))), fit.converged, fit.loglik))
    println(case, "  ", nameof(typeof(fit)), "  converged=", fit.converged, "  loglik=", fit.loglik, "  c2=", c)
end
for (fam, D, file, fitfn, dispfn) in (
        ("gamma", Gamma(), "data-cl-gamma.csv",
         Y -> fit_gllvm(Y; family = Gamma(), K = 1, disp_group = :species), f -> f.α),
        ("beta", GLLVModels.Beta(), "data-cl-beta.csv",
         Y -> fit_gllvm(Y; family = GLLVModels.Beta(), K = 1), f -> f.φ),
        ("student", nothing, "data-cl-student.csv",
         Y -> fit_gllvm(Y; family = StudentTFamily(4.0), K = 1, disp_group = :species), f -> f.σ))
    Y = wide(CSV.read(file, DataFrame))
    fit = fitfn(Y)
    case = "$(fam)_K1"
    disp = dispfn(fit)
    v = if D === nothing
        Float64.(link_residual(fit, Y))
    else
        mu = vec(mean(predict(fit, Y; type = :response); dims = 2))
        [Float64(link_residual(D, fit.link, mu[t], disp[t])) for t in eachindex(mu)]
    end
    L = fit.Λ * fit.Λ'
    S = L + Diagonal(v)
    s = sqrt.(diag(S)); R = S ./ (s * s')
    c = diag(L) ./ diag(S)
    push!(rows, (case, "loglik", 0, 0, fit.loglik))
    for t in eachindex(c)
        push!(rows, (case, "communality", t, 0, c[t]))
    end
    for t in eachindex(v)
        push!(rows, (case, "link_residual", t, 0, v[t]))
    end
    for t in eachindex(disp)
        push!(rows, (case, "dispersion", t, 0, disp[t]))
    end
    push_matrices!(rows, case, S, R)
    push!(meta, (case, fam, 1, string(nameof(typeof(fit))) * "+assembled", fit.converged, fit.loglik))
    println(case, "  ", nameof(typeof(fit)), "  converged=", fit.converged, "  loglik=", fit.loglik, "  c2=", c)
end
CSV.write("reference-communality-link.csv", rows)
CSV.write("reference-communality-link-meta.csv", meta)
