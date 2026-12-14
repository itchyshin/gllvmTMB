# 2026-12-14 | Rank-two Bernoulli quadrature

AGHQ-BIN-02. Local candidate based on be3e29176. The tests use generated
data. Private reproduction files and simulation outputs stay outside Git.

`R CMD INSTALL -l ../candidate .` passed. The local runner
`python3 suite.py` invoked `testthat::test_file` separately for each of
17 test-aghq-*.R files with NOT_CRAN=true and the installed package.
All files passed. The missing-response file emitted warnings for penalised
likelihoods. The separate test-select-lv-anova.R run passed with three
heavy tests skipped. `pkgdown::check_pkgdown()` passed with Pandoc warnings.
`roxygen2::roxygenise(roclets="rd",load_code=roxygen2::load_installed)`
regenerated the two affected help pages. Excluded unrelated help drift.

`R CMD build --no-build-vignettes --no-manual gllvmTMB` and
`R CMD check --no-manual --no-tests --no-examples --ignore-vignettes gllvmTMB_0.9.2.tar.gz`
passed the scoped check with one NOTE for unqualified tail in
.confint_named_kernel_psi_bootstrap. A missing suggested dependency
required installing psych in an isolated library. No global installation.

Source checks used `rg -n "Xcoef_fixed|fixed-effect" R/aghq-report.R`
and `rg -n "aghq_grad_tol|frozen.*gradient" R/gllvmTMB.R`.
The full suite, examples, article builds and three-platform CI remain
outside this local candidate check. The full inference study requires
separate approval.
