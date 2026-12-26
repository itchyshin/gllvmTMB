# After Task: link-residual list, one trait per line (#1580)

**Branch**: `claude/gaps-r-20261225`
**Date**: `2026-12-25`
**Roles (engaged)**: `Pat / Rose`

## 1. Goal

Finish the last open part of #1580: the per-trait link-residual list in the
`extract_Sigma()` message was run together in one wrapped paragraph. Check
`extract_Omega()` for the same problem.

## 2. Implemented

- `extract_Sigma()` prints the list with one bullet per trait.
- `extract_Omega()` needed no code change. It returns its note and prints
  nothing, and the returned text already has one trait per line. A test now
  holds that.

## 3. Files Changed

- `R/extract-sigma.R`
- `tests/testthat/test-issue-1580-note-list-lines.R` (new)
- `NEWS.md`
- `docs/dev-log/check-log.d/2026-12-25-1580-note-list-lines.md` and this report

## 3a. Decisions and Rejected Alternatives

The returned `note` strings were left as they are, because users and tests read
them. `extract_Omega()` was not made to print a message it does not print today.

## 4. Checks Run

See `docs/dev-log/check-log.d/2026-12-25-1580-note-list-lines.md`.

## 5. Tests of the Tests

The printed-list checks fail on main (6 failures) and pass here. The
`extract_Omega()` and returned-note checks pass on both; they guard against a
later change.

## 6. Consistency Audit

`grep -rnE 'collapse = "\\n|\\\\n *[-*] ' R`: no other list is joined with
newlines and then handed to cli.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

#1580 inspected. Nothing was posted or closed.

## 8. What Did Not Go Smoothly

Nothing beyond waiting for free connections to Totoro.

## 9. Team Learning (per AGENTS.md Standing Review Roles)

No separate reviewer was engaged; the reader's view was checked by printing the
message for binomial, ordinal and mixed Gaussian plus multinomial fits.

## 10. Known Limitations And Next Actions

Printing `extract_Sigma(...)$note` or `extract_Omega(...)$note` at the console
still shows `\n` inside a quoted string, as R does for any such text;
`writeLines()` shows the lines.

Separate and not changed: trait names that contain `{` or `}` make cli fail.
`gllvmTMB()` stopped on a binary fit with a trait called `a{b}`, in the message
about skipped trait variances.
