## 2026-12-02 — trim #1823 to phylo_* bar markers (refs #1766)

Branch: `cursor/fix-1766-phylo-omitted-cluster-2990` (parent `5de216117`).

Change: `.gllvmTMB_keyword_bare_groups()` reads a bar first argument of a
non-bar keyword only when `bar_fallback = TRUE`; only
`.gllvmTMB_phylo_bare_groups()` sets it. Kernel and animal bars keep their
own grouping, as on `main`. `NEWS.md` conflict markers removed (file equals
merge base `1e3662653`).

Environment: cloud VM, R 4.x from r2u, package installed with
`R CMD INSTALL --no-docs` (`-O2`) into `/tmp/rlib`; `OPENBLAS_NUM_THREADS=1`,
`OMP_NUM_THREADS=1`, `TMB::openmp(1)`, `NOT_CRAN=true`.

Commands (per file, `testthat::test_file(..., load_package = "installed")`):

- `test-fix-1766-phylo-bar-cluster-omit.R`: 48 pass, 0 fail, 1.1 s.
  Against `origin/main` code the same file gives 6 pass, 2 fail, 5 error
  (every phylo bar case fails; the kernel-bar check passes).
- Related cluster files (`test-cluster-rename`, `test-cluster2-rename`,
  `test-fix-1752-kernel-indep-unit`, `test-fix-1765-animal-cluster-abort`,
  `test-fix-1765-animal-cluster-omit`, `test-fix-1765-animal-omitted-cluster`,
  `test-fix-1766-phylo-cluster-omit`, `test-fix-1766-phylo-omitted-cluster`,
  `test-fix-1805-kernel-named-unit`, `test-kernel-slope-guard`,
  `test-uncorrelated-bar-support`) plus the new file, with
  `GLLVMTMB_HEAVY_TESTS=1`: 202 pass, 0 fail, 0 skip, 4 warn (the
  `test-fix-1805` unused-`cluster` warnings, identical on `main`), 37.5 s.
- `GLLVMTMB_HEAVY_TESTS=1` `test-matrix-slope-phylo-{dep,indep,latent}.R`:
  134 pass, 0 fail, 7 skip (the `phylo-dep` file's own convergence/recovery
  skips), 5 min 10 s.

Not run: full `devtools::test()`, `devtools::check()`, `pkgdown`.
