# Mixed-trait example in the percentage-cover tutorial

## Goal and scope

Show how a Gaussian and a Poisson companion can help explain cover zeros
when measurements share a site effect. The example uses the existing
`zi_tab()` family and one native Laplace site factor. The fit estimates
extra zeros, and unconditional simulation estimates the total recorded
zero probability at the fitted rows.

## Files and evidence

`vignettes/articles/percentage-cover.Rmd` now contains the simulated data,
long and wide calls, fitted and observed zero estimates, and four recovery
scenarios with 25% extra zeros. The existing moisture example, residual
check, and article navigation still render. This after-task report and
the [check log](../check-log.d/2026-12-16-mixed-zitab-cover-tutorial.md)
record the provenance and targeted article checks.

The article describes 120 sites per dataset and 1,000 datasets per
scenario. Mixed ZITAB recovered extra zeros within five percentage points
on 18.3% of attempts with weak companions and 52.2% with informative
companions when the cover loading was strong. Total-zero accuracy for
those same scenarios was 56.6% and 72.1%. Optimizer failures stay in each
denominator. The evidence supports the existing limited scope of
`FAM-COVER-ZITAB`. No register status or roadmap row changed.

The overlap of two zero mechanisms is the main interpretation risk. The
example shows both estimates together and uses the recovery study to
explain why accurate endpoint prediction alone gives limited information
about the split. This publication carries the evidence from the completed
120-site study. There is no separate issue assigned to the tutorial update.
