# Fedora GCC 16 array-dimension warning

## 1. Goal

Reproduce the CRAN installation warning and verify a scoped fix in an isolated gllvmTMB worktree.

## 2. Implemented

Construct the six local three-dimensional TMB arrays through a shared helper. The helper passes the same dimensions to TMB and prevents interprocedural specialization of the constructor on x86-64 GCC 16.

## 3a. Decisions and Rejected Alternatives

Keep compiler diagnostics enabled. Use Fedora 44 in a user namespace on Totoro and Fedora's R 4.6.2 headers. The warning reproduces with these headers and `-mtune=broadwell`, so a build of R-devel was unnecessary for the compiler comparison.

## 4. Files Touched

`src/gllvmTMB.cpp`, `tests/testthat/test-lv-factor-runtime.R`, this report, and `docs/dev-log/check-log.d/2026-12-04-fedora-gcc-array-dimensions.md`.

## 5. Checks Run

The original and patched full native source compiled for 0.7.1 and current main on Fedora GCC 16.2.1. The target warning count went from one to zero in each comparison.

Both main variants installed and loaded on Fedora. Each passed 101 focused assertions across kernel grouping, phylogenetic slope prediction and adaptive quadrature, with zero failures, errors or skips. Both runs produced the same four optional-grouping warnings. Direct before-and-after comparisons returned identical log-likelihoods, optimizer parameters and linear predictors for one kernel fit and one Gaussian AGHQ fit.

## 6. Tests of the Tests

Both original builds emitted the same bounds warning as CRAN before either patched source was used for the comparison.

## 7a. Issue Ledger

CRAN installation warning for gllvmTMB 0.7.1. No GitHub issue was opened.

## 8. Consistency Audit

Checked open PRs, path leases and local worktree diffs before editing. The paired-Gaussian worktree changes the same file. Its edits are distinct from the array constructor calls. Checked all six direct three-dimensional constructors and preserved their dimension order and initialization.

## 9. What Did Not Go Smoothly

The reduced Eigen and TMB reproductions compiled without the warning. The full translation unit was needed. The Fedora R dependency pass needed additional spatial libraries and build tools. The after-task structure passed validation. The repository-wide validator still reports three existing acceptance ledgers from the iJSDM and temporal AR1 lanes.

## 10. Known Residuals

The patched compiler logs still contain other warnings. CRAN has not tested a package containing this patch.

## 11. Team Learning

The CRAN check detail page links to a full install trace that identifies the TMB constructor and Eigen assignment. The gllvmTMB LOAD-FIRST ownership guard guided the path-level worktree check. The Golden Set was outside the scope of the compiler warning.

## 12. Cross-Product Coverage

The four-build comparison covers the Fedora GCC diagnostic for the CRAN release and the development source. It does NOT cover a full CRAN check, other operating systems or compilers, or package-wide numerical validation.


## Fedora R-devel full check

Built the patched 0.9.0 source using R-devel r91025 and GCC 16.2.1-3.fc44 on x86-64 Fedora 44. Ran `R CMD build ../source` followed by `R CMD check --as-cran --run-donttest gllvmTMB_0.9.0.tar.gz`, with all declared package dependencies available. This tarball contains 1,331 entries and 5,441,234 bytes. Its SHA-256 is `19d7b70cb1beda03fc466ef8a9d8f3a43c1df61efc3f1936b213beaf7e3da082`.

Installation and vignette checks passed. The patched install emitted zero bounds warnings. Unpatched main emitted one bounds warning when installed with the same R-devel and compiler. The full check exited 1 with two errors, one warning, and four notes. The tests reported 24,439 passes and one failure. The latent-factor runtime test at line 140 reported a gradient of 0.00317 against its 0.003 limit, and the focused rerun gave the same result on both unpatched and patched builds. The other error and the warning came from missing TeX fonts. Installing the fonts and rerunning `R CMD Rd2pdf` on the installed package produced a 268-page manual. The full check remained red.

The notes cover the existing reference to an unexported TMB function, example timings, missing V8 for HTML math checks, and the file left by the failed PDF build. The conditional PR was withheld. No branch was pushed.


## Full check after the latent-factor fixture fix

The balanced fixture's BFGS objective stopping rule changed from `reltol = 1e-12` to `1e-13`. The test still requires a maximum absolute gradient below `0.003`. The balanced gradient fell from `0.003169513` to `9.030404e-08`, and the rare-level gradient was `0.0004292705`. Both fits kept convergence code 0. All 45 focused assertions passed with the original seeds and recovery thresholds.

Fedora 44 with GCC 16.2.1 and R-devel r91025 built the revised 0.9.0 tarball and ran `R CMD check --as-cran --run-donttest gllvmTMB_0.9.0.tar.gz`. The command exited 0 with zero errors, zero warnings, and two notes. The notes report the existing `TMB:::EvalADFunObject` call and slow examples. Installation, vignette rebuilds, and both manuals passed. The test suite reported 24,440 passes, zero failures, 2,167 skips and 134 testthat warnings. The installation log showed zero `-Warray-bounds` warnings.

The tested tarball has SHA-256 `5f163cc43960b53d3bf9f2d70795588c6683770d5a5ff4b3b4ac5b149896aca3`, 5,441,292 bytes and 1,331 entries. The pre-push scan found no open PR changing the four task files. The C++ patch passed a read-only application check against the paired-Gaussian worktree. This check supports PR review. CRAN submission and platform-wide validation are separate steps.


## Coverage build follow-up

On the first PR head, all four standard GitHub check shards passed. Ubuntu's instrumented coverage shard 3 reported `0.0043` against the fixture's existing `0.003` gradient limit. On Fedora's instrumented build, decreasing the BFGS objective tolerance beyond `1e-13` made no further difference. Restarting BFGS once from the first solution reduced the balanced gradient from `0.0004054722` to `0.000003790448`. The rare-level fit's gradient was `0.00005818992`. Both fits converged. The Fedora instrumented and R-devel runs each passed the same 45 assertions with the second pass, including the original gradient and recovery bounds.
