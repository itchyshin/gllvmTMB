# Use the required R namespaces in COM-Poisson rank fitting

## 1. Goal

Make the private COM-Poisson rank workflow run with only base R
attached and address the three new lookups in the Linux code check.

## 2. Implemented

The fitting call uses `stats::nlminb`, the partition check uses
`utils::tail`, and the refit labels use `stats::ave`. The two
namespaces are existing package dependencies.

Mathematical contract. Only these three function lookups change.

## 3a. Decisions and Rejected Alternatives

Qualify each call at its use site. This keeps the change confined to the
three COM-Poisson implementations and makes the dependencies explicit.

## 4. Files Touched

- `R/compoisson-rank-fit.R`
- `R/compoisson-rank-native.R`
- `R/compoisson-rank-structured.R`
- `docs/dev-log/check-log.d/2026-12-16-compoisson-rank-base-lookups.md`
- `docs/dev-log/after-task/2026-12-16-compoisson-rank-base-lookups.md`

## 5. Checks Run

The base-only `(0,1)` fit scored all four folds and returned a named
full-data refit on 1,144 counts. The focused tests passed 47 assertions.

The [check log](../check-log.d/2026-12-16-compoisson-rank-base-lookups.md)
records the base-only controls, the source comparison, and the fit and
refit on the frozen fixture.

## 6. Tests of the Tests

The original hash-matched installation failed all three lookups with
only base R attached. The corrected singleton check requires a finite
score in every fold and a non-null full refit with the expected variance
names. This exercises the optimizer, partition check, and refit path.

## 7a. Issue Ledger

All four private G83 Linux shards at `7c4157e0` exited zero and each
reported the R-code NOTE. The complete code NOTE has three new
COM-Poisson lookups and the earlier named-kernel bootstrap `tail`
finding. Tracker activity was read-only.

## 8. Consistency Audit

The source comparison allows exactly the three namespace qualifiers.
The optimizer controls, captured conditions, and model construction
are all byte-identical after normalizing those qualifiers. The native
library was copied from the verified archive. Roadmap and documentation
generation are inapplicable for the lookup correction.

## 9. What Did Not Go Smoothly

The initial repair closed base-only namespace loading with a mock fit.
That bypassed the optimizer, partition check, and the code that assigns
the refit parameter names. The real singleton exercises all three.
The first local preflight also flagged the pre-existing mutable closure
variable `memo` as potentially unused. The lookup scan disables the
unused-local check to match the namespace scope of the Linux finding.

## 10. Known Residuals

The coordinator owns the full exact-revision Linux rerun. The earlier
named-kernel bootstrap `tail` finding remains in the baseline note.

## 11. Team Learning

Memory receipt: Compared the complete R-code NOTE with the public-preview
baseline before editing. Golden Set: The original clade fixture supplies
the held scores and the measured-count totals for the base-only replay.

## 12. Cross-Product Coverage

Covers: private R COM-Poisson optimization, held scoring and final
refit for rank pair `(0,1)` with only base R attached.

Does NOT cover: a rerun of the full four-candidate grid, all package
checks, or public integration.
