# Missing trait cells: study plan

Written 22 December 2026, before any study data were made. Shinichi asked for work to go on
overnight and has not yet agreed these rules. If they are not acceptable, the study does not
count, whatever it shows. Nothing is merged on the strength of it.

## Data

Poisson, eight traits, two factors, 100 or 300 sites, 100 datasets of each size. Every dataset
has its own intercepts (U(-1, 0.8), trait 1 at 0.8), loadings (0.3 to 0.9, random signs) and
unique SDs (0.2 to 0.6). Each is fitted complete and with cells removed:

| Arm | Cells removed | Sizes |
|---|---|---|
| r10, r30 | 10% or 30%, at random | both |
| dep | traits 2 to 8: 10% where trait 1 is at or below its median, 80% above | both |
| block | half the sites lack traits 7 and 8, half lack 1 and 2 | 100, first 50 |
| unseen | 15% of zeros, 50% of counts above zero | 100, first 50 |

The last two are reported without a rule. "unseen" breaks the assumption on purpose.

## Rules, for each size and arm (r10, r30, dep)

- **M1 intercepts.** The mean change from the complete fit, averaged over traits within a
  dataset, has a 90% interval inside -0.10 to 0.10.
- **M2 mean counts.** The same for intercept plus half the variance, inside -0.05 to 0.05.
- **M3 covariances.** Median error (Frobenius norm) over the complete fit's median error: at
  most 1.25 for r10, 1.5 for r30 and 1.75 for dep.
- **M4 failures.** At most 2 of 100 with an error, a refusal, a timeout (one hour) or no
  convergence. A failed fit counts as an infinite covariance error.
- **M5 better optima.** 20 random starts per dataset (seed not used by the engine), for all
  300 incomplete datasets with 100 sites and the first 50 of r30 and dep with 300. At most 4
  of 400 fits with `starts_agree = TRUE` or unknown may lie more than 1e-4 above the best.

M1 and M2 need margins because "zero within its error" fails a correct engine almost always
with enough datasets: maximum likelihood itself is slightly biased in small samples. In a
surrogate study by an independent reviewer, a correct method shifted intercepts by 0 to
-0.043, and counting missing cells as zeros by -0.16 (10%) and -0.6 (30%). The ratios in M3
come from the same surrogate (1.03 to 1.10, 1.18 to 1.38, 1.23 to 1.46).

The starts in M5 use this engine's own code. The integral itself is checked elsewhere against
a grid that shares no code with it (`test-aghq-nested-missing.R`).

The package gives a caution when the factors rest on pairs with fewer than 10 shared sites.
That number is a choice. This study cannot test it, because random gaps leave about 28
shared sites or more.

## Cost

About 160 core-hours, so 2 to 2.5 hours on 100 cores of Totoro. Ten fits with 300 sites are
timed first. If the estimate then exceeds 3 hours, the study is not started.

Timed before the start (dataset numbers 901 to 906, not used in the study): about 120 s per fit
with 100 sites and 320 to 380 s with 300. That makes about 110 core-hours, so about 1.5 hours.
