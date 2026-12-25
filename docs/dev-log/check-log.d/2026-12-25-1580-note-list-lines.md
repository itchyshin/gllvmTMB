# Check-log: link-residual list, one trait per line (#1580)

**Goal:** `extract_Sigma()` prints its per-trait link-residual list one trait
per line; check `extract_Omega()` for the same problem.

**Commands** (Totoro, R 4.6.1, two processes, one R process per file):

    test_file("test-issue-1580-note-list-lines.R")   # main 77fe55fa5, then this branch
    # every file from:
    grep -rlE "extract_Sigma\(|extract_Omega\(" tests/testthat/*.R
    # files that skipped everything, again with GLLVMTMB_HEAVY_TESTS=1
    grep -rnE 'collapse = "\\n|\\\\n *[-*] ' R

**Results:**

- New test on main: 6 failures, all on the printed `extract_Sigma()` list.
  On this branch: 10 passed.
- 145 test files: 8748 passed, 0 failed, 0 errors, 237 skipped.
- 28 of those files skipped everything by default. With the heavy tests on:
  1577 passed, 0 failed, 0 errors, 6 skipped.
- The `R/` search found no other list that is joined with newlines and then
  handed to cli.
- Not run: `R CMD check`, `pkgdown`, the rest of the test suite. No help page
  or example changed.

**Claim boundary:** message layout only. Estimates, returned matrices and the
returned `note` text are unchanged. No validation-debt row moves.
