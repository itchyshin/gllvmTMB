# Simulate responses at new data

## 1. Goal

Fix the ordinary latent Poisson simulation defect and preserve family assignment when new-data traits are recoded.

## 2. Implemented

PR #2031 draws from the fitted response family when the row metadata are available. The trait-label change from #2101 maps new labels to the fitted trait levels.

## 3. Files changed

`R/methods-gllvmTMB.R`, its simulation help topic, the Poisson and trait-label regressions, the refusal tests, and the development records.

## 4. Checks run

See the [check log](../check-log.d/2026-12-16-simulate-newdata-2031.md) for commands and results.

## 5. Tests of the tests

The Poisson regression failed on main. The trait-label regression failed with the original PR and passed after adding the label mapping.

## 6. Consistency audit

The roxygen and rendered help source describe the same fallback. The regression covers dropped levels and character trait labels.

## 7. Roadmap tick

Restores family-aware simulation for the verified ordinary latent fixture.

## 8. Review scope

The tests exercise Poisson, trait metadata, refusal behaviour, and multinomial training draws. They do not establish simulation coverage across all structured models.

## 9. Follow-up

PR #1985 shares the new-data simulation helper. Reconcile that PR against main before considering its spatial changes.

## 10. Integration

The combined patch needs all four required R CMD check shards before merge.
