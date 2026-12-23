# Writes reference-extractors.csv: GLLVModels.jl values for the extractor parity
# test (test-gllvmjl-parity-extractors.R). NOT run by the test suite; provenance
# only. Needs GLLVModels.jl checked out at the commit pinned in GLLVMJL_COMMIT,
# developed into a Julia project that also has CSV and DataFrames:
#   julia --project=<env> gen-reference-extractors.jl <path/to/GLLVModels.jl>
# Run from this directory. Reads data-twolevel-gaussian.csv (written by
# gen-data-extractors.R).
#
# One case, `twolevel`: `fit_twolevel_gaussian(Y, unit; K_B = 1, K_W = 1)`, then
# extract_ICC_site, extract_repeatability, extract_residual_split (sigma2_d,
# sigma2_e, sigma2_total), and extract_residual_cor / getResidualCor at
# level = :unit and :unit_obs, plus communality_B / communality_W,
# correlation_B / correlation_W and repeatability_wald_ci (95 percent logit-Wald),
# and extract_Sigma(part = :total / :shared / :unique) at both levels. (A single-level K = 1 `fit_gllvm` fit gives a
# rank-1 residual correlation of +-1 everywhere, which pins nothing, so the
# extractors are checked on the two-level fit.)
using GLLVModels, CSV, DataFrames, LinearAlgebra

const GLLVMJL_COMMIT = "dc132ec95c90a1172dda90e2f7ba25c885698898"
src = ARGS[1]
head = strip(read(`git -C $src rev-parse HEAD`, String))
head == GLLVMJL_COMMIT || error("GLLVModels.jl checkout is at $head, not $GLLVMJL_COMMIT")
dirty = strip(read(`git -C $src status --porcelain --untracked-files=no`, String))
isempty(dirty) || error("GLLVModels.jl checkout has local edits")

function wide(d, colid)
    traits = sort(unique(d.trait)); ids = sort(unique(d[!, colid]))
    M = Matrix{Float64}(undef, length(traits), length(ids))
    for r in eachrow(d)
        M[findfirst(==(r.trait), traits), findfirst(==(r[colid]), ids)] = r.y
    end
    M
end

rows = DataFrame(case = String[], quantity = String[], i = Int[], j = Int[], value = Float64[])
push_mat!(case, q, M) = for i in axes(M, 1), j in axes(M, 2)
    push!(rows, (case, q, i, j, M[i, j]))
end
push_vec!(case, q, v) = for i in eachindex(v)
    push!(rows, (case, q, i, 0, v[i]))
end

# --- two level -----------------------------------------------------------------
d2 = CSV.read("data-twolevel-gaussian.csv", DataFrame)
Y2 = wide(d2, :obs)
unit_of_obs = [first(d2.unit[d2.obs .== o]) for o in sort(unique(d2.obs))]
f2 = fit_twolevel_gaussian(Y2, Int.(unit_of_obs); K_B = 1, K_W = 1)
push!(rows, ("twolevel", "loglik", 0, 0, f2.loglik))
push_vec!("twolevel", "icc_site", Vector{Float64}(extract_ICC_site(f2)))
push_vec!("twolevel", "repeatability", Vector{Float64}(extract_repeatability(f2)))
s = extract_residual_split(f2)
push_vec!("twolevel", "sigma2_d", Vector{Float64}(s.sigma2_d))
push_vec!("twolevel", "sigma2_e", Vector{Float64}(s.sigma2_e))
push_vec!("twolevel", "sigma2_total", Vector{Float64}(s.sigma2_total))
for lev in (:unit, :unit_obs)
    push_mat!("twolevel", "residual_cor_$lev", Matrix(extract_residual_cor(f2; level = lev)))
    push_mat!("twolevel", "get_residual_cor_$lev", Matrix(getResidualCor(f2; level = lev)))
end
println("twolevel converged=", f2.converged, " loglik=", f2.loglik)

# --- communality, correlations, repeatability Wald CI (same fit) -------------------
push_vec!("twolevel", "communality_B", Vector{Float64}(communality_B(f2)))
push_vec!("twolevel", "communality_W", Vector{Float64}(communality_W(f2)))
push_mat!("twolevel", "correlation_B", Matrix(correlation_B(f2)))
push_mat!("twolevel", "correlation_W", Matrix(correlation_W(f2)))
ci = repeatability_wald_ci(f2, Y2, Int.(unit_of_obs); level = 0.95)
push_vec!("twolevel", "rep_wald_estimate", Float64[c.estimate for c in ci])
push_vec!("twolevel", "rep_wald_lower", Float64[c.lower for c in ci])
push_vec!("twolevel", "rep_wald_upper", Float64[c.upper for c in ci])
push_vec!("twolevel", "rep_wald_se_logit", Float64[c.se_transformed for c in ci])
for lev in (:unit, :unit_obs)
    push_mat!("twolevel", "sigma_total_$lev", Matrix(extract_Sigma(f2; level = lev, part = :total).Sigma))
    push_mat!("twolevel", "sigma_shared_$lev", Matrix(extract_Sigma(f2; level = lev, part = :shared).Sigma))
    push_vec!("twolevel", "sigma_unique_$lev", Vector{Float64}(extract_Sigma(f2; level = lev, part = :unique).s))
end
println("wald pd_hessian = ", [c.pd_hessian for c in ci])

CSV.write("reference-extractors.csv", rows)
CSV.write("reference-extractors-meta.csv",
          DataFrame(case = ["twolevel"], route = ["fit_twolevel_gaussian"],
                    converged = [f2.converged], loglik = [f2.loglik]))
