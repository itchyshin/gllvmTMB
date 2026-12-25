# Check-log: residual SD lower limit, unused top levels, profile warning, bridge gaps (#2050, #1397, #1924, #488)

**Goal.** Bring PRs #2190 and #2197 together on main `77fe55fa5`, correct the
help that #2197 makes false, and record the Julia bridge gaps of #488.

**Machine.** Totoro, R 4.6.1, `NOT_CRAN=true`, one thread per process, at most
six processes. The package was installed with `R CMD INSTALL --no-docs` and each
test file run with `testthat::test_file()`.

**Test files before the repair of non-converged tiny fits** (described below).

| Source | Files | Result |
|---|---|---|
| merge of both PRs plus the help corrections | 260 (every ordinal and multinomial file, every file that names a changed function) | 259 pass; `test-phylo-signal-profile-full-h2.R` stopped in the new 1e-6 case |
| final code | 22 (every file that names the fixed residual SD, the restart error or the bridge list) | all pass, one after a repair to the test itself; `test-sigma-eps-autosuppress-floor-2050.R` 51, `test-phylo-signal-profile-full-h2.R` 176, `test-julia-bridge.R` 691 with 21 skipped |
| final code, `GLLVMTMB_HEAVY_TESTS=1` | 26 profile, phylogenetic-signal, ordinal, lognormal and missing-data files | 25 pass; `test-phylo-q-decomposition.R` was stopped after 17 minutes with 5 passes and no failure, so it is not finished |

The stop at 1e-6 is described below; that case now uses a multiplier of 1e-4.

**Units.** Five models were fitted with the response multiplied by 1, 1e-2,
1e-3, 3e-4, 1e-4, 3e-5, 1e-5, 3e-6 and 1e-6, on main and on this branch.

| Model | main | this branch |
|---|---|---|
| Gaussian `latent(site, d = 2)`; `indep(site)`; `latent(site)` with a site-species `indep()` (one data set each) | trait SDs drift from 1e-5 (0.3%) and are wrong at 1e-6 (for example 0.11 for 1.01) | the same trait SDs at every multiplier; the next table shows that this does not hold for every data set |
| Gaussian `phylo_indep()` + `indep()` + observation-level `latent()` | H2 of trait 3 is 0.721 down to 1e-5, then 0.711 and 0.980 | 0.721 down to 3e-5; at 1e-5 and below every restart fails with an error |
| lognormal `latent(site, d = 1)` | the same at every multiplier | the same as main, because lognormal traits keep the lower limit; without it the fit did not converge from 3e-5 down and SDs were about ten times too large at 1e-6 |

**Units, more data sets.** An independent review found that some two-level fits
returned absurd estimates. Seven Gaussian models were then fitted to 12
simulated data sets each at six multipliers (504 fits), before the repair.
"Absurd" means that the largest trait SD was 34,000 to 19 million times too
large. All 46 such fits had optimiser code 1, and no fit with code 0 was absurd.

| Model | 1e-4 | 3e-5 | 1e-5 | 3e-6 | 1e-6 | 1e-7 |
|---|---|---|---|---|---|---|
| one level: `latent(site)` with `d = 1` or `2`, `indep(site)`; also `indep(site)` + `indep(obs)` | all right | all right | all right | all right | all right | all right |
| `latent(site)` + `latent(obs)` | all right | all right | 8 absurd | 4 absurd, 8 errors | 2 absurd, 10 errors | 2 absurd, 10 errors |
| `latent(site)` + `indep(obs)` | all right | all right | 3 absurd | 4 absurd | 9 absurd | 11 absurd |
| `phylo_indep()` + `latent(obs)` | all right | 1 absurd | 2 absurd, 9 errors | 12 errors | 12 errors | 12 errors |

"All right" means the unit-scale solution or, in five data sets with code 0, a
second local optimum with SDs up to 25% different. Main reaches that second
optimum too in the four phylogenetic data sets, though not always at the same
multiplier. In the fifth (`latent(site)` + `indep(obs)` at 1e-5, SDs up to 7%
different) main kept the first optimum at every multiplier tried. On main the
two-level models in the reviewer's 8 data sets were within 2% at 1e-5
and up to 22% too small at 3e-6.

The repair: when the residual SD is fixed, the response SD is below 1e-3 and the
optimiser did not converge, the fit stops with class
`gllvmTMB_tiny_response_not_converged` and says to divide the response by its SD.

The same grid of the three affected models after the repair: the 46 absurd fits
are now that error, and every other fit is as before.

**Impossible objectives.** A second review found a fit that passed this check:
`spatial_indep()` + observation-level `latent()`, response SD 2.7e-5, code 0,
objective -2.75e24 and a largest SD 9.8e7 times too large. One jittered restart
had run away and won because its objective was the lowest. A weighted version
(another data set) did the same. With the residual SD fixed at `s`, the
objective of an all-Gaussian maximum-likelihood fit cannot be below
`sum(weights) * (log(2 * pi) / 2 + log(s))`, counting observed rows only, so
restarts below that value are now rejected.

| Fits (multipliers 1e-4, 3e-5 and 1e-5 unless stated) | Before | After |
|---|---|---|
| spatial, 25 data sets, unweighted | the reviewer's one absurd fit | 75 right (within 3%) |
| spatial, 25 data sets, weighted | 1 absurd, 74 right (one within 8%) | that fit is right, the others are the same |
| spatial, 25 data sets, 30 responses missing | 75 right | the same |
| spatial, 12 data sets, `n_init = 1` | 36 right | the same |
| spatial, 25 data sets, `REML = TRUE` | 75 errors | not covered by the check |
| `spatial_latent()` + `indep()`, 12 data sets, `REML = TRUE` | 21 returned with code 0 (one 9% off), 15 errors | the same |
| the reviewer's ten model types, 5 data sets, 7 multipliers (350 fits) | 1 absurd | that fit is right, the other 349 are the same |
| the three affected models of the table above (216 fits) | 46 errors for absurd fits, and the other errors | the same |

On main the spatial REML fits do not converge either: 8 data sets gave SDs up to
27% off at 1e-3 and 2 to 83 times too large from 3e-4 to 1e-5, all returned.
On main `spatial_latent()` + `indep()` with REML was right to about 1% at 1e-5.

**Test files after the first repair** (`bfd198420`), at most four test processes at a time.

| Run | Files | Result |
|---|---|---|
| ordinary run | the same 260 files | 260 pass, but in 62 of them every test was skipped because the heavy tests were off |
| `GLLVMTMB_HEAVY_TESTS=1` | 83: the 62 above, the 26 files of the first heavy run, and the ordinal, multinomial and phylogenetic files with heavy tests (the lists overlap) | 83 pass; `test-phylo-q-decomposition.R` now finished (14 passes, about 18 minutes) |

With the code before the repair, three of the 12 tests in
`test-sigma-eps-autosuppress-floor-2050.R` fail, among them the two-level one.

**Test files after the second repair** (later changes touch only `NEWS.md` and
records), at most four test processes at a time.

| Run | Files | Result |
|---|---|---|
| ordinary run | 339: the 260 above and every file that names the restart history, the fixed residual SD or a spatial term | 339 pass; in 70 every test was skipped because the heavy tests were off |
| `GLLVMTMB_HEAVY_TESTS=1` | 98: those 70, the 83 above and the heavy spatial and restart files (the lists overlap) | 98 pass |

On the code before the second repair, three of the 15 tests in
`test-sigma-eps-autosuppress-floor-2050.R` do not pass: the spatial one returns
SDs up to 7.6e7, and the other two need the new function.

**Bridge.** `bridge_capabilities()` of GLLVModels.jl main `0d6357752` was
compared with `gllvm_julia_capabilities()`: 13 rows by default and 10 with
`julia_bridge = TRUE`, all recorded, none unrecorded. The live test "live
GLLVModels.jl bridge capabilities drift only through registered gates" passed
through JuliaCall with Julia 1.10. The other live bridge tests were not run.

**Help.** `roxygen2::roxygenise()` gives no difference for the topics changed
here. It ran with roxygen2 7.3.3, while the package names 8.0.0, so 11 other
topics differ in formatting. `confint.gllvmTMB_multi.Rd` differs in content: main
already lacks the #2092 sentence on bootstrap support. It was left as it is.

**Stale-wording scan.** `git grep -n -E 'residual_floor|absolute floor|max\(1e-3|1e-6 when'`
over `R man vignettes docs/design NEWS.md tests` finds only the test that the
note no longer says "absolute floor". Older dev-log pages and
`dev/tree-axis-latent/run-fit.R` still state the old rule as history.

**Not run.** The whole suite, `R CMD check`, pkgdown, other systems.

**Claim boundary.** No row of the validation register moves to `covered`.
