# Named-kernel Wald intervals

This candidate ports the private Wald implementation onto main at 364bd4517.
It preserves the existing fixed-effect profile boundary handling. The Wald
route uses the fitted fixed-parameter covariance to propagate uncertainty for
total and shared kernel covariance, direct Psi variance and SD, and selected
cross-trait and cross-unit covariance entries.

Repeated TMB labels are accepted only when the fitted parameter and covariance
labels agree in order. Tests also cover uniquely labelled covariance
reordering, mismatched labels, negative Psi and withholding bounds at a
boundary. The test file compares derived estimates and standard errors with
explicit covariance calculations.

Local verification used R CMD INSTALL and testthat::test_file on
confint-kernel-derived, confint-routes-1588-items-2-4-6 and
profile-bounds-terminus. All three passed. The added help example ran in long
and wide form on the installed build. The two forms gave the same Psi
interval table. pkgdown::check_pkgdown() passed with Pandoc deprecation
warnings. The bare-abort count remains 770. The stale-wording scan used
`rg -n 'Sigma_kernel|Psi_kernel|Gamma_kernel|C_HP' R/z-confint-gllvmTMB.R man/confint.gllvmTMB_multi.Rd`.

The changed example appears in the confint roxygen block and its Rd topic.
No parser, likelihood, profile or bootstrap implementation changed. KER-03C
remains partial. This candidate establishes pointwise Wald calculations on the
admitted route. Interval calibration, full CI and independent review are
pending.
