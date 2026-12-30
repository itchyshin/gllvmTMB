# Package citation page

## 1. Goal

Show the versioned gllvmTMB citation on the Authors and Citation page.

## 2. Implemented

Pkgdown displays the entries in `inst/CITATION`. That file now lists the gllvmTMB software. The README and spatial guide point readers to `citation("TMB")` for the engine. The MSPL article and main help topic retain the Sterzinger and Kosmidis reference.

## 3. Files changed

`inst/CITATION`, `README.md`, `vignettes/articles/spatial-models.Rmd`, and the development records.

## 3a. Decision

Use one package citation source for the website and R.

## 4. Checks run

Read `inst/CITATION` with the version from DESCRIPTION and checked the entry count, key, and version. Ran `pkgdown::check_pkgdown()`, rendered the authors page, and ran `git diff --check`.

## 5. Tests of the tests

The live page had two article entries. The local render check requires the package entry and zero article entries.

## 6. Consistency audit

Searched for `citation("gllvmTMB")` in README, R, man, vignettes, and tests. The changed text makes no new capability or API claims.

## 7. Roadmap tick

Citation cleanup only.

## 8. Build notes

The standalone authors renderer required pkgdown site initialisation. Pandoc reported a deprecated option during the local check.

## 9. Follow-up

Publish with the regular pkgdown workflow.

## 10. Review scope

Reviewed the citation and the companion references. This change does not affect examples or model code. No model fits, simulations, or full package checks ran locally.
