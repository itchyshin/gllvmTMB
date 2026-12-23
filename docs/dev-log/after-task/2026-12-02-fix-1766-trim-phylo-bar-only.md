# After-task: trim #1823 to phylo bar-marker omitted-cluster (#1766)

## Scope

Owner decision: PR #1823 must contain only the `phylo_*` bar-marker omitted-`cluster`
change. Revert consolidated kernel/animal resolution, namespaced keyword parsing,
and branch-only animal tests.

## Outcome

- Restored `R/gllvmTMB.R` kernel (#1752) and animal (#1765) blocks and messages to
  match `origin/main`; kept phylo (#1766) block with main's messages.
- Restored `R/brms-sugar.R` (removed `.gllvmTMB_resolve_omitted_cluster_grouping`).
- Restored `R/animal-keyword.R` from main; phylo bar grouping lives in
  `R/kernel-keywords.R` via `bar_fallback = TRUE` on `.gllvmTMB_phylo_bare_groups()` only.
- Removed `tests/testthat/test-fix-1765-animal-omitted-cluster.R` and
  `tests/testthat/test-fix-1766-phylo-omitted-cluster.R` (branch-only; animal/kernel
  consolidation coverage). Kept `test-fix-1766-phylo-bar-cluster-omit.R` and NEWS bullet.
- Trimmed `?gllvmTMB` roxygen / `man/gllvmTMB.Rd` to phylo bar behaviour only.

## Checks

Local `pkgload::load_all()` + `testthat::test_file()` on:
`test-fix-1766-phylo-bar-cluster-omit`, `test-fix-1766-phylo-cluster-omit`,
`test-fix-1765-animal-cluster-omit`, `test-fix-1765-animal-cluster-abort`,
`test-fix-1752-kernel-indep-unit`, `test-fix-1805-kernel-named-unit`,
`test-kernel-helpers`, `test-column-coef-kernel-parser`, `test-phylo-mode-dispatch`,
`test-phylo-slope-rhs-routing`, `test-phase56-3-phylo-unique-parser` — all DONE, no failures
(`OPENBLAS_NUM_THREADS=1`, `OMP_NUM_THREADS=1`, `TMB::openmp(1)`, `NOT_CRAN=true`).

## Follow-up

None on this branch; kernel/animal cross-family disagreement messaging stays on main's
sequential blocks until a separate decision.