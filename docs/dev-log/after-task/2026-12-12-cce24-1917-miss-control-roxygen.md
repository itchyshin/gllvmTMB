# Missing-data control documentation on PR #1917

## 1. Goal

Attach the complete existing help block to `miss_control()`.

## 2. Implemented

Relocate the private validator above the Roxygen block.

## 3. Files changed

`R/gllvmTMB.R`, this report, and the matching check-log entry.

## 3a. Decisions

The checked `man/miss_control.Rd` already contains the restored sections. Retain that help file.

## 4. Checks run

The parent parse attaches the main help block to the helper. The patch attaches all expected tags to `miss_control()`. The installed test files give 241 passes. The [check log](../check-log.d/2026-12-12-cce24-1917-miss-control-roxygen.md) records commands and evidence.

## 5. Tests of the tests

Compare Roxygen block ownership and tag counts on the exact source versions. The parent loses title, description, parameter, details, return, and see-also tags from the public function.

## 6. Consistency audit

The public constructor's help, NAMESPACE, arguments, and examples agree with the restored block. `tools::checkRd()` and `pkgdown::check_pkgdown()` passed.

## 7. Roadmap tick

A documentation attachment correction. The validation register retains its existing scope.

## 8. What did not go smoothly

The documentation check reported Pandoc's `--mathml` deprecation.

## 9. Team learning

Keep the complete Roxygen block adjacent to the function it describes.

## 10. Issue ledger and residuals

The draft targets #1917's head. Cross-platform CI is pending.
