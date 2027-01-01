# After task: caution on count rank selection in `?select_lv` (#2191)

## 1. Goal
Put a short, dated caution about rank-selection failure rates for counts on the
help page (maintainer decision on #2191).

## 2. Implemented
A details section in `?select_lv`, with the December 2026 rates, the version
(0.9.3, `95afecf75`) and the settings. Documentation only.

## 3. Files Changed
`R/select-lv.R` (roxygen), `man/select_lv.Rd`, this report.

## 3a. Decisions and Rejected Alternatives
Only the 150-site rows are quoted, as in the issue. No default changes.

## 4. Checks Run
`roxygen2` 8.0.0 (R 4.5, rd roclet, `load_source`) regenerated the Rd; unrelated
Rd changes from that load method were discarded and the print usage line was
restored by hand. `tools::checkRd()` and `tools::Rd2txt()` were run on the page.
Package tests and `R CMD check` were not run.

## 5. Tests of the Tests
No tests added.

## 6. Consistency Audit
Numbers were compared with the text of #2191. The raw simulation output was not
available in the repository, and no simulation was re-run.

## 7. Roadmap Tick
None.

## 8. What Did Not Go Smoothly
`roxygen2` was not in the provided R library.

## 9. Team Learning
None.

## 10. Known Limitations and Next Actions
The rates predate the mixed-method stop in `select_lv()`, as the help says.
