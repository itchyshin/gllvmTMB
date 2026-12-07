# Writes reference-communality-link.csv and reference-communality-link-meta.csv:
# GLLVModels.jl per-trait communality, link-implicit residual, total Sigma and
# correlation on non-Gaussian latent fits, for
# test-gllvmjl-parity-communality-link.R. NOT run by the test suite; provenance
# only. Needs GLLVModels.jl checked out at the commit pinned in GLLVMJL_COMMIT,
# developed into a Julia project that also has CSV and DataFrames:
#   julia --project=<env> gen-reference-communality-link.jl <path/to/GLLVModels.jl>
# Run from tests/testthat/fixtures/gllvmjl-parity/. Reads the existing
# data-poisson.csv and data-binomial.csv (written by gen-data.R).
#
# Cases: Poisson K = 1 and K = 2, Binomial (logit) K = 1, each
# `fit_gllvm(Y; family, K)` = gllvmTMB `latent(0 + trait | site, d = K,
# unique = FALSE)`. Recorded: loglik; `communality(fit, Y)` per trait, the
# Julia share of latent variance in latent + link-implicit residual variance;
# `link_residual(fit, Y)` per trait (the link-implicit residual variance);
# `sigma_y_site(fit, Y)` = Lambda Lambda^T + diag(link residual) and
# `correlation(fit, Y)`, its correlation matrix (both p x p).
# Binomial K = 2 is left out: at this commit `fit_gllvm` stops there unconverged
# at a Heywood solution (runaway loading on trait 2), a different optimum from
# gllvmTMB's.
using GLLVModels, CSV, DataFrames, LinearAlgebra
using GLLVModels: link_residual, sigma_y_site, correlation
using GLLVModels.Distributions: Poisson, Binomial

const GLLVMJL_COMMIT = "dc132ec95c90a1172dda90e2f7ba25c885698898"
src = ARGS[1]
head = strip(read(`git -C $src rev-parse HEAD`, String))
head == GLLVMJL_COMMIT || error("GLLVModels.jl checkout is at $head, not $GLLVMJL_COMMIT")
dirty = strip(read(`git -C $src status --porcelain --untracked-files=no`, String))
isempty(dirty) || error("GLLVModels.jl checkout has local edits")

wide(d) = begin
    traits = sort(unique(d.trait)); sites = sort(unique(d.site))
    Y = Matrix{Float64}(undef, length(traits), length(sites))
    for r in eachrow(d)
        Y[findfirst(==(r.trait), traits), findfirst(==(r.site), sites)] = r.y
    end
    Y
end

rows = DataFrame(case = String[], quantity = String[], i = Int[], j = Int[], value = Float64[])
meta = DataFrame(case = String[], family = String[], K = Int[], route = String[],
                 converged = Bool[], loglik = Float64[])
for (fam, D, K) in (("poisson", Poisson(), 1), ("poisson", Poisson(), 2), ("binomial", Binomial(), 1))
    Y = wide(CSV.read("data-$fam.csv", DataFrame))
    # Counts as Int: communality() (via getLV) refuses non-integer-typed counts.
    fam == "poisson" && (Y = round.(Int, Y))
    fit = fit_gllvm(Y; family = D, K = K)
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
    for i in axes(S, 1), j in axes(S, 2)
        push!(rows, (case, "Sigma_total", i, j, S[i, j]))
    end
    for i in axes(R, 1), j in axes(R, 2)
        push!(rows, (case, "correlation", i, j, R[i, j]))
    end
    push!(meta, (case, fam, K, string(nameof(typeof(fit))), fit.converged, fit.loglik))
    println(case, "  ", nameof(typeof(fit)), "  converged=", fit.converged, "  loglik=", fit.loglik, "  c2=", c)
end
CSV.write("reference-communality-link.csv", rows)
CSV.write("reference-communality-link-meta.csv", meta)
