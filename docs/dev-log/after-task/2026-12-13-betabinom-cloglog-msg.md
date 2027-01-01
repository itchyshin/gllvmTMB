# After Task: betabinomial cloglog message

**Branch**: `cursor/1213w8-2052-betabinom-cloglog-msg`
**Date**: `2026-12-13`
**Roles (engaged)**: Ada, Boole, Gauss, Pat

## 1. Goal

`betabinomial(link = "cloglog")` returned a family, then `gllvmTMB()` stopped with "only the logit link" and told the user to try cloglog. Issue #2052.

## 2. Implemented

`betabinomial()` now accepts only the logit link. `gllvmTMB()` still refuses any other link on a beta-binomial family, and that message names only `betabinomial(link = "logit")`.

The compiled density for family id 8 sets the mean with `gll_log_inv_logit` and does not read `link_id_vec`. A cloglog likelihood was not added. The public signature stays `betabinomial(link = "logit")`.

## 3. Files Changed

- `R/families.R` — constructor refusal
- `R/fit-multi.R` — fitter hint
- `tests/testthat/test-family-constructor-contract.R` — constructor regression
- `tests/testthat/test-betabinomial-cloglog-link.R` — fitter regression
- `NEWS.md` — one bullet under 0.9.2
- `docs/dev-log/check-log.d/2026-12-13-2052-betabinom-cloglog-msg.md`
- this report

No roxygen, Rd, article, README, or design-register edit. `vignettes/articles/response-families.Rmd` already lists betabinomial as logit. `man/families.Rd` example is already `betabinomial(link = "logit")`.

## 3a. Decisions and Rejected Alternatives

Decision: refuse cloglog at the constructor and drop it from the fitter hint (issue option A).

Rationale: `src/gllvmTMB.cpp` family id 8 hardcodes the logit mean. `family_to_id()` leaves `link_id` at 0 for this family, so a cloglog family would have been fitted as logit.

Rejected: implement the cloglog density (option B). That is a likelihood change and needs a recovery test and a maintainer gate. Rejected: change only the hint (option C). The constructor would still hand back a family the fitter cannot fit.

## 4. Checks Run

`R_LIBS_USER=$HOME/R/library`, R 4.6.2, `pkgload::load_all(".", compile = FALSE)` then `testthat::test_file(..., load_package = "none")`:

- `test-family-constructor-contract.R`: FAIL 0 / WARN 0 / SKIP 0 / PASS 122
- `test-betabinomial-cloglog-link.R`: FAIL 0 / WARN 0 / SKIP 0 / PASS 5
- `test-betabinomial-recovery.R`: FAIL 0 / WARN 0 / SKIP 3 / PASS 0 (`GLLVMTMB_HEAVY_TESTS` unset)

Stale-wording scan:

    rg -n 'supports only logit and cloglog|betabinomial\(link = \\"cloglog\\"\)' R tests NEWS.md

The remaining hits are binomial cloglog, which this slice does not change. Not run: full `devtools::test()`, `devtools::check()`, pkgdown, three-OS CI.

## 5. Tests of the Tests

The new constructor expectation fails on the previous message, which recommended `link = "cloglog"`. The fitter expectation fails on that same recommendation when the family link is overwritten to `"cloglog"` after a legal `betabinomial()` call. The existing probit assertion was narrowed to `"supports only the logit link"`.

## 6. Consistency Audit

User-facing help already said logit-only (`R/gllvmTMB.R` family argument, response-families article). `docs/design/02-family-registry.md` still says the beta-binomial links are "logit, log". That row was not part of this slice.

## 7. Roadmap Tick

N/A. No roadmap row changed.

## 7a. GitHub Issue Ledger

Inspected #2052 (open) and the nearby closed #676. No comment posted. The issue stays open for the maintainer.

## 8. What Did Not Go Smoothly

`graft` is not on this machine, so the likelihood span was read from `src/gllvmTMB.cpp` directly. The first R on the image was 4.3.3 from Ubuntu; it was replaced with CRAN R 4.6.2 so the package would build. The issue script was reproduced on that R before the edit.

## 9. Team Learning

Boole: the constructor's allowed set and the fitter's hint have to name the same links. Gauss: family id 8 does not consult the link id, so accepting cloglog would fit a logit model. Pat: the next step in the error is `link = "logit"`, which matches the response-families article.

## 10. Known Limitations And Next Actions

Cloglog is still not a beta-binomial link. Binomial cloglog is unchanged. The design-registry cell that lists "logit, log" for beta-binomial is stale and was left as-is.
