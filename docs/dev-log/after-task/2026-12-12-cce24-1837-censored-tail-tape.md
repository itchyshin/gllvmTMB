# Make the poisson tail budget independent of the starting rate on PR #1837

## 1. Goal

Make the poisson tail budget independent of the starting rate.

## 2. Implemented

TMB fixed the upper-tail summation length using the rate at tape creation. Evaluating that tape at a higher rate could then truncate material probability. In the upper-tail branch the rate is below the censoring limit, so the limit bounds the intended term budget. Use that data value, apply the existing cap before integer conversion, and add count offsets after converting to the numeric type.

## 3. Files changed

`src/gllvmTMB.cpp`, `tests/testthat/test-1748-censored-poisson-tail.R`, this report, and the matching check-log entry.

## 3a. Decisions

The patch follows the existing behavior intended by the parent.

## 4. Checks run

The installed parent had 99 passes and two failures. At C = 1000 a tape built at mean 1 returned negative log likelihood 81.1186 at mean 880, versus 81.1157 from R, and its score also differed. The installed patch gave 101 passes and no failures, errors, skips or warnings. The pinned Julia likelihood and score checks at the same case differed from the R oracles by 0 and 6.86e-11 respectively. See the [check log](../check-log.d/2026-12-12-cce24-1837-censored-tail-tape.md).

## 5. Tests of the tests

The test evaluates one tape at a new rate and checks its value and score. It also constructs a tape at log mean 39, which exceeded the old term-count conversion range.

## 6. Consistency audit

The cap and stopping tolerance in the series are the original values. The lower-CDF tape size still grows linearly with the censoring limit. The Julia comparison covers one likelihood and score pair.

## 7. Roadmap tick

A correction in an open parent PR. The validation register retains its current status.

## 8. What did not go smoothly

The large-cutoff tape cost needs a separate numerical design.

## 9. Team learning

The mathematical bound on the upper-tail branch gives a term budget that can be fixed at tape creation without using the starting rate.

## 10. Issue ledger and residuals

The draft targets the head branch of #1837. Package-wide checks and cross-platform CI are pending.
