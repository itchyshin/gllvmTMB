# COM-Poisson objective for named rank selection

## Goal

Verify the two-source COM-Poisson objective through the package DLL at
the same coordinates as the standalone compiled comparison.

## Implemented

Work in progress on the private branch from `9468069a`.

## Mathematical Contract

| Term | Native inputs | Simulated or fixture value | Check |
|---|---|---|---|
| Trait intercept `b[t]` | `intercept` | Fixed values for each trait | Log-rate predictor and score |
| Left contribution `L1 z1` | Group root, diagonal SD and loadings | Correlated group root with fixed trait coefficients | Covariance and normalized Gaussian term |
| Right contribution `L2 z2` | Separate group root, diagonal SD and loadings | Independent groups with fixed trait coefficients | Covariance and normalized Gaussian term |
| Shared exponent `nu` | `exp(log_exponent)` | Exponents 1 and 1.25 | Poisson control and direct COM-Poisson sum |
| Measured counts and log partition | Replicate counts, sums and log factorial sums | Seeded masked counts and the frozen clade fixture | Conditional log likelihood and native derivatives |

The group roots act on standard Gaussian latent coefficients. Rank
zero keeps the corresponding trait-diagonal variance. At a zero SD,
the natural variance slope requires a separate check. Positive rates
are `exp(eta)`. The likelihood includes the log factorial term and the
normalized count partition.

## Files Changed

Record the isolated objective and focused checks as they are added.

## Checks Run

The source baseline `9468069a` passed the previously recorded exact
package suite. New compiled checks are pending.

## Tests Of The Tests

Pending.

## Consistency Audit

The intercept-only #2078 and AGHQ #2127 have distinct implementation
scopes. The exact package draft is the private branch baseline.

## What Did Not Go Smoothly

Pending.

## Team Learning

Pending.

## Known Limitations

This branch starts with an internal objective. User-facing family
admission and selected-model methods require separate fitting checks.

## Next Actions

Compile the source package and verify the fixed likelihood, boundary
scores and unchanged ordinary objective dispatch.
