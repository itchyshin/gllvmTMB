# Fit two crossed Gaussian kernel sources in R

## 1. Goal

Use the public R formula to fit two fixed covariance kernels, each on its own
crossed grouping column, and verify the fitted likelihood against the G38
Gaussian reference.

## 2. Implemented

The two-source model admits an intercept-only `kernel_indep()` for rank zero
or `kernel_latent(d = 1, unique = TRUE)` per named source. Each source converts
its factor or character labels to zero-based indices after removing unused
levels. The fitter aligns each supplied kernel to those levels, records both
source groupings, and sends distinct group counts and indices to the TMB
objective. The legacy common-group layout continues to supply its shared
group vector. One named source continues through the existing kernel path.

For observations `(i,a)` and `(j,b)`, source `s` contributes
`(K_s + 1e-8 I)[g_s(i), g_s(j)] * Sigma_s[a,b]`. Here `g_s` is the source's
own row-to-group map and `Sigma_s = Lambda_s Lambda_s' + diag(tau_s^2)`.
A rank-zero source retains `tau_s` and has zero loading columns. The fixed
positive observation variance contributes on the observation diagonal. The
individual response mask determines which covariance rows and columns enter
the likelihood.

## 3a. Decisions and Rejected Alternatives

The crossed admission gate requires identity-link Gaussian ML with native TMB
and Laplace, a fixed positive observation SD, unit weights and intercept-only
means. Within the fitted records, some group in each source must occur with
more than one level of the other. The existing same-trait kernel-pattern
screen now uses each source's projection under the observed mask. The fitted
object retains the unpadded named kernels, using shared observation group pairs
when it compares overlap between different source axes.

## 4. Files Touched

- `R/gllvmTMB.R` allows two native source columns when no common cluster is supplied.
- `R/fit-multi.R` screens and packs the crossed layout and stores its metadata.
- `dev/two-kernel-gaussian/check-crossed-fitting.R` contains the fixed and fitted probes.
- `docs/dev-log/after-task/2026-12-15-crossed-kernel-r-fitter.md` records the results.

The base was `9829b19a8e3e692a5b8436bf80da57f99c60aadf`. The separate G38c
cherry-pick `7a49ca894` supplies the previously reviewed native pilot.

## 5. Checks Run

The `receipts/replay.sh` adjacent to this worktree records the Git revision,
hashes the fitter, fixture and DLL, and runs all probes with one local R thread.
The source tree and DLL match the verified G38c native source and build
byte for byte.

- The public formula assembled all 48 fixed likelihoods on the crossed
  5-by-4 fixture at ranks (0,0), (0,1), (1,0) and (1,1), with complete and
  masked responses and five held-left training subsets. The largest
  absolute difference from the Python dense likelihood was 1.99e-13.
  An additional masked rank-(1,0) long-format formula matched its wide fit
  input at the same fixed coordinate.
- The complete rank-(0,0) and masked rank-(0,1) fits both returned optimizer
  code zero. Their maximized log likelihoods were -234.455516897536 and
  -207.518416030083. The largest gap versus a dense calculation from the
  fitted means and named trait covariance matrices was 1.42e-13.
- The archived 40-point common-group Gaussian probe agreed with its dense
  reference to 2.42e-13. Its aliased-column refusal assertion uses the new
  specific message. Three existing exact paired tests passed 19
  expectations. Named and unnamed one-kernel calls yielded identical
  captured TMB payloads.

## 6. Tests of the Tests

The right kernel enters in reverse name order, and the right group comes in as
character labels. The probe compares both projected row maps, the active
precision blocks, their determinants, the stacked response mask, parameter
counts and rank-specific offsets. Zero or free observation SD, REML and
non-Gaussian responses are rejected. Missing labels, aliased grouping columns
and rank two also fail with a scoped input error. The parser rejects
transformed grouping expressions on this route.

## 7a. Issue Ledger

This is the local R fitting slice of coevolution G38d. The rank-preview
selector and its common-group admission tests are separate. Nearby open
changes #1854, #1838 and #2062 concern separate fitter blocks. No roadmap or
release status changed.

## 8. Consistency Audit

`rg -n 'kernel_levels_by_tier|kernel_group_id|crossed_kernels' R/fit-multi.R`
traces the stored indices to the existing native layout.
`rg -n 'kernel_group_id|kernel_matrices|kernel_levels' R` identifies the
common-group rank scoring and exact-fit interval paths. Their current gates
keep crossed fits outside those calculations. The returned crossed fits
exercised `logLik()`, by-name `extract_Sigma()` and fitted-row predictions.
The original multi-kernel method guards still apply to conditional new-data
prediction and unconditional simulation. Public drafts and the package's
generated documentation remain outside this worktree slice.

## 9. What Did Not Go Smoothly

The first capture expected a bare grouping symbol after parsing. The actual
parser rewrites each term's internal left-hand side to `0 + group`. The
fitter now reads the grouping column from that parsed expression. Array
indices are formed from each factor's integer codes before concatenation,
preserving the independent level numbering for the two sources.

## 10. Known Residuals

The fitted checks establish a fixed-design likelihood agreement and two small
optimizer smokes. Recovery, precision of fitted parameters, general interval
calibration and independent review remain open. The package-wide report
validator also sees unrelated ijSDM and temporal AR1 acceptance ledgers.
The present slice verifies its own report structure.

## 11. Team Learning

Compare kernels on group labels before matching on group index numbers.
Indices can overlap between source matrices and have different meanings.
The archived right kernel was deliberately reversed to exercise this check.

Memory receipt: used the source-bound G38c evidence and the repository's
ownership and fixed-input gates.

Golden Set: used the crossed reference likelihood CSV, independently rebuilt
fitted covariance, and the common-group and exact-route legacy probes.

## 12. Cross-Product Coverage

Covers the native R Gaussian identity fitter with crossed, named whole
intercept kernels, rank zero or one per source, fixed positive observation
SD and complete or masked outcomes. The regression checks cover legacy
common-group Gaussian likelihoods and the single named-kernel data layout.

Does NOT cover the public rank selector, blocked prediction, a crossed-group
BIC rule, higher ranks, non-Gaussian families, zero-error crossed likelihoods,
unqualified method combinations, or scientific recovery.
