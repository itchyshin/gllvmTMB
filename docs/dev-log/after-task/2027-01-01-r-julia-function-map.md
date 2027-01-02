# R and Julia function map article

**Scope.** Documentation only: a new pkgdown article with search and a TSV download, two `_pkgdown.yml` navigation entries, and the missing reference index entry for `calibrated_confset` (the scheduled pkgdown build of 2026-12-31 failed on it). No R code, likelihood or API change.

**Boundary.** The article compares gllvmTMB `217a2e6b3408` with a development version of GLLVModels.jl that is not yet in its main branch. Rows needing calls absent from that main branch are marked. It does not claim the packages are identical.

**Checks.** `pkgdown::build_article()` and `pkgdown::check_pkgdown()` pass; the register-code and interval-claim tests pass. Search, coverage filter, row expansion and the download link checked at 1360, 390 and 320 px.

**Not checked.** Full site build; `R CMD check`; the comparison results themselves.
