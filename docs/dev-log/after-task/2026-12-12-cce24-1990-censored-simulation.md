# Censored Poisson simulation on PR #1990

## 1. Goal

Draw finite Poisson counts from the existing conditional tail when the lower CDF rounds to one.

## 2. Implemented

For censoring limit C, draw a uniform fraction of P(Y >= C) on the log scale and give that upper-tail probability to the Poisson quantile. This keeps the same conditional distribution.

## 3. Files changed

`R/methods-gllvmTMB.R`, `tests/testthat/test-simulate-families.R`, this report, and the matching check-log entry.

## 3a. Decisions

Use R's lower-tail and log-probability switches to carry the nonzero survival mass through both calls.

## 4. Checks run

Four complete test files gave 107 passes and two failures on the parent, then 109 passes on the candidate. The [check log](../check-log.d/2026-12-12-cce24-1990-censored-simulation.md) records commands and counts.

## 5. Tests of the tests

The rare-tail fixture fails the finite-support and nondegenerate-draw assertions on the parent. It passes both on the patched code.

## 6. Consistency audit

The likelihood, fitted parameters, and public help keep their existing definitions. The changed path is the Poisson draw in the simulator.

## 7. Roadmap tick

A simulation defect in an open parent PR. The validation register retains its current status.

## 8. What did not go smoothly

The initial native install took several minutes under shared machine load. The source probe gave the same failure while the install ran.

## 9. Team learning

A censoring-limit check alone passes for an infinite draw. The additional assertions verify finite and varying counts.

## 10. Issue ledger and residuals

The draft targets the head branch of #1990. Package-wide checks and cross-platform CI are pending. The work qualifies the tested R simulation route.
