# Review of 19 gllvmTMB drafts (cloud lane), final

Base: main 309322dd. Nothing was changed on GitHub.
Each NNNN.patch applies to the head of draft NNNN (`git apply NNNN.patch`); all 14 were checked.
NEWS text is separate, in NNNN.news.md.

Draft heads patched: 2208 6849fcc8c, 2210 d6cdaceb7, 2212 dfb7b5340, 2213 62e3f566c, 2214 65119d141,
2215 ece54589a, 2217 d943b1a71, 2218 d722754b9, 2221 8548c7768, 2223 55dd24463, 2224 649220bb1,
2241 50be847c3, 2242 fe24e2f93, 2243 edcf4042e.

| PR | Verdict | Problem, and what the patch does | Results change / still refused after the patch |
|---|---|---|---|
| 2266 | Join as is | | No change seen on valid fits |
| 2267 | Join as is | | Internal only: refuses non-integer counts, maxit = 0 |
| 2268 | Join as is | | Internal prototype only: refuses NA trials or SD even where unused |
| 2269 | Join as is | | No change seen; internal helpers stricter |
| 2245 | Join as is | | Only odd hand-built inputs, e.g. digits = 1.5 |
| 2215 | Join, add NEWS | Patch updates man/diag_re.Rd | Refuses aghq= with a kernel Psi prior (main used Laplace silently) |
| 2243 | Fix first: apply patch | gllvmTMB(control = list(...)) errored; also jitter n < 1, extractor message, summary() on non-finite Sigma, shaped arguments | print() of a reportable table refuses digits = 1.5 or "3"; seeds of length > 1; plain-list n_init = 2.5 |
| 2218 | Fix first: apply patch | extract_cutpoints() errored when every ordinal trait is binary; bootstrap bound check order; one NA repeatability estimate or partly non-finite covariance aborted | Shaped or text level/nsim still refused |
| 2242 | Fix first: apply patch | profile_cross_rho_ci refused abs(rho) > 1; one bad simulated value aborted the LV bootstrap | bootstrap_ci_lv_effects refuses seed = 1.5 and similar; make_cross_kernel level names change when only column names are given |
| 2217 | Fix first: apply patch | Direct spde() call refused; 1e-10 asymmetry refused | Materially asymmetric precision (1e-3) now refused |
| 2241 | Fix first: apply patch | NaN hurdle cells refused | Nothing found |
| 2221 | Fix first: apply patch (test only) | Existing test expected the old error text | No change on public fits |
| 2212 | Fix first: apply patch | Existing test fixture made "A" its own sire; 1-d array pedigree columns refused | Tree check is now relative: branches 1e-3 and 1e-3+1e-9 refused |
| 2214 | Fix first: apply patch | Empty Xcoef_fixed, zero-row prior table, 1-d arrays, 1x1 additional_variance refused | Matrix/1-d intercept_scale, slope_scale, intercepts and some other shaped inputs still refused |
| 2208 | Fix first: apply patch | One-column matrix and units coordinates, seed = NULL refused | CHANGES RESULTS: integer cutoff (10L) was ignored on main and is now applied (118 -> 59 mesh vertices in a check). sf objects now work |
| 2210 | Fix first: apply patch | compare_temporal refused identical data with different row names | Renamed series or trait labels, duplicate candidate names still refused |
| 2213 | Fix first: apply patch | NA or "" group refused; numeric anchors refused; all-NA list matrix crashed | Numeric anchors now match species NAMES (differs from main if names and positions disagree). Anchor on a loads_on zero, TRUE/factor axis numbers refused. With anchors = NULL, an axis whose only mapped group has no species now warns and gets no anchor, where main stopped (deliberate: the draft's own test expects it) |
| 2224 | Fix first: apply patch | Wald proportions aborted on a non-positive-definite fit; stale man page | CHANGES RESULTS: a proportion of exactly 0 or 1 gets NA bounds (main: zero width); communality bounds NA when cov.fixed has a negative diagonal. Shaped or fractional trait_idx/nsim/seed refused |
| 2223 | Fix first: apply patch | data.frame coords/beta/Cphy, tapply vectors, recycled psi, wide Lambda refused; exact-pair router aborted on a non-finite optimizer probe; two stale man pages | data.frame Lambda_B, matrix variances, extra coords columns still refused; 0-column Lambda accepted in simulate_unit_trait only |

## Decisions for Shinichi
1. 2208: keep the integer-cutoff fix? Old meshes built with 10L change on refit.
2. 2224: NA rather than zero-width bounds for proportions of 0 or 1?
3. 2213: numeric anchors by name; and the missing-anchor case above.
4. 2215: refusing aghq= that used to run.
5. The remaining refusals in the last column: keep (with NEWS) or loosen.

## Checks
- Merged, unpatched: full suite (1131 files), 9 existing files broken by the drafts.
- Patched: full suite, 58,629 pass, 44 fail, 8 errors, 946 skips. The 14 failing files have the same counts on main.
- 2223 was extended after that run; the 166 files touching its functions were rerun (only the 3 plot-snapshot failures, same as main).
- All 19 new test files fail or do not finish on main (checked before patching).
- Added later, on all 19 drafts plus the 14 patches: the 175 test files with heavy-gated tests, run with GLLVMTMB_HEAVY_TESTS=1: 10,138 pass, 0 fail, 0 error, 58 skip. R CMD check (--no-manual --ignore-vignettes --no-tests, vignettes not built) on main and on the patched branch: each has one WARNING, the same locale message from this container, and no other WARNING, ERROR or NOTE.
- Not run: R CMD check with vignettes and manual, macOS/Windows, a full roxygen rebuild with the repository's version (8.0.0; 8.1.2 was used).
