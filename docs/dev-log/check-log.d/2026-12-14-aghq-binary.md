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
The full suite, examples and article builds were outside this local
candidate check. The approved inference calibration ran on Totoro.
See the after-task report for the screened outcomes and coverage bounds.

## Integration checks

Workflow run 49322009620 on `c0d9482bb` flagged an unmapped
`AGHQ-BIN-02` entry on all three platforms. It also flagged a spatial
orientation assertion on macOS. The same spatial test failed on the
earlier percentage-cover candidate. PR #2138 carries the spatial test fix.

`Rscript --vanilla dev/gapclose/build-capability-status.R --check` found
zero unmapped entries after adding the AGHQ mapping. The
`test-gapclose-parity-ledger.R` file passed 32 assertions on the
standalone and combined ledgers. A private `R CMD INSTALL` of the
combined candidate passed. With that build, `testthat::test_file()`
passed 71 assertions in the AGHQ, spatial orientation and
percentage-cover test files. The two original simulations matched the
archived datasets and both full/reduced pairs converged at order four.

After merging `origin/main` at `35d0330da` into the PR branch,
the regenerated ledger passed the generator check and all 32 assertions
again. `pkgdown::check_pkgdown()` passed. The tracked package code
and tests matched the earlier private integration build.
