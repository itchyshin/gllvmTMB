# COM-Poisson objective for named rank selection

## Goal

Verify the two-source COM-Poisson objective through the package DLL at
the same coordinates as the standalone compiled comparison.

## Implemented

The private package branch adds a grouped COM-Poisson objective to
TMBad and an internal R fitter and held-block scorer. The objective
requires an explicit internal data flag. The regular package dispatch
continues through the same code when the flag is absent.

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

`src/gllvmTMB.cpp` contains the dispatcher. The normalized count
objective is in `src/gllvmTMB_compoisson_rank.h`. R uses
`R/compoisson-rank-native.R` and `R/compoisson-rank-fit.R`.
Two focused test files exercise the compiled objective and scoring.

## Checks Run

The package installed from `16b8a840a` under Apple clang 21.0.0 and
TMBad in 96.72 seconds. The final installed R source at `24c9a5995`
uses the byte-identical DLL. Twenty focused assertions passed across
five tests, including ordinary Poisson dispatch. The three frozen
boundary points agree with the independent observed-data reference
in likelihood, held score and mapped gradients within `6.78e-10`.

Two fresh training starts took 10.42 seconds through the installed
R package. Both raw PORT attempts returned code 1. Refinement
qualifies two distinct local solutions, with right-source trait 2
and trait 1 variances at zero. Start 2 gains 0.03444 in training log
likelihood and is selected. Its held score is `-438.11871512006`
on 286 counts after training on 858. It agrees with the earlier
independent R fit within `1.84e-8`.

## Tests Of The Tests

The malformed-count, missing-trait and singular-kernel tests refuse
their inputs. The partition check flags a deliberately short support.
The Poisson-limit test compares the normalized likelihood directly
with `dpois()`. A nonpositive exponent and an empty held set are refused.

## Consistency Audit

The intercept-only #2078 and AGHQ #2127 have distinct implementation
scopes. The exact package draft is the private branch baseline.
Gauss and Noether independently checked the data masks, likelihood
constants, source match, native gradients, constrained fits and
training-only comparison of the competing starts.

## What Did Not Go Smoothly

The initial Poisson-limit test compared the scalar likelihood and its
TMB `logarithm` attribute together. The corrected test compares the
scalar values. Both original optimizer codes remain in the receipts.

## Team Learning

A zero derivative in standard-deviation coordinates is expected at
a zero variance. The optimizer checks the natural-coordinate score
using two inward extrapolations and verifies the free information.
Training likelihood distinguishes the two qualified local solutions.

## Known Limitations

The objective and one training fold are verified through the internal
installed package path. The private named selector also scores one
candidate over all four folds and refits it on the complete data.
The finite partition check is at reported modes. An exported family
constructor, multi-candidate testing and package-wide checks remain
open.

## Next Actions

Compare all four named rank pairs across the clade folds under
the same R and Julia package entry points.


## Named blocked selector

At package source `4f0549cfe`, the private family marker routes the
named `(0,1)` candidate through `select_lv()` and `gllvmTMB()`.
Both runs keep the 858/286 measured split in every fold and produce
the same full refit. The corrected route has 33 passing focused
assertions, including an omitted fixed-rank refusal and retention
of fold diagnostics when the shortcut cannot return a fit.

The paired Julia selector at `6c9b2ef63` reproduces the four held
scores within `2.93e-8`. After aligning loading signs, the 13
full-refit coordinates agree within `1.18e-9`. R's shortcut
is verified on this successful candidate. The paired Julia
shortcut check covers failure handling.
