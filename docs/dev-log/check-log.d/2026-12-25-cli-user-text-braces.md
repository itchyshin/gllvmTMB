# Check-log: names with braces in messages (no issue yet)

**Goal:** a trait, level or column name that contains `{` or `}` must be printed
in messages, not run as code.

**Commands** (Totoro, R 4.6.1, cli 3.6.6, one R process per file, at most four):

    test_file("test-cli-user-text-braces.R")   # before the change, then after
    # 451 test files that use a changed function or a message it prints
    # the 32 of them that skipped everything, again with GLLVMTMB_HEAVY_TESTS=1
    # a one-off script: Gaussian, binary and Poisson fits, each with plain names
    # and with braces in the trait, unit, group and predictor names, passed to
    # 85 exported functions and methods

**Results:**

- New test file before the change: all 11 tests fail (16 failures, 2 errors).
  After: 42 passed.
- 451 test files: 23639 passed, 0 failed, 0 errors, 349 skipped.
- The 32 heavy files: 1709 passed, 0 failed, 0 errors, 17 skipped.
- The one-off script: 57 functions ran and 28 stopped (most need another argument
  or another kind of fit), the same with braces as with plain names, and no
  message showed a cli error or doubled braces. `confint(parm = "Sigma_unit")`
  was left out because it was slow.
- Not run: `R CMD check`, `pkgdown`, the rest of the test suite. No help page or
  example changed.

**Claim boundary:** message text only. Estimates and returned values are
unchanged. No validation-debt row moves.
