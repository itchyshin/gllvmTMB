# Fedora GCC 16 array-dimension build warning

The Fedora 44 x86-64 build reproduced CRAN's `emmintrin.h:701:11` diagnostic on the published gllvmTMB 0.7.1 source and on main at `c6a2bced7`. Both builds used GCC `16.2.1-3.fc44`, R 4.6.2 headers, TMB 1.9.25, RcppEigen 0.5.0.1-1 and BH 1.90.0-1. The compile used the flags from CRAN's install log with `-mtune=broadwell` in place of `-mtune=native`. The host was Totoro and used Fedora R 4.6.2 rather than CRAN’s R-devel. The compiler reported one `-Warray-bounds` warning in each original build and zero in each patched build.

The patch routes six three-dimensional array constructions through the same TMB dimension-vector constructor. GCC 16 on x86-64 cannot specialize that constructor across the wrapper boundary. Bounds diagnostics stay enabled. The patched builds still emit other compiler warnings.

Both main variants installed and loaded on Fedora. Each passed 101 focused assertions across kernel grouping, phylogenetic slope prediction and adaptive quadrature, with zero failures, errors or skips. Both runs produced the same four optional-grouping warnings. Direct before-and-after comparisons returned identical log-likelihoods, optimizer parameters and linear predictors for one kernel fit and one Gaussian AGHQ fit.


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
