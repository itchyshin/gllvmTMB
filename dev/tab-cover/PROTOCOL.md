# Recorded-cover recovery protocol

The comparison asks whether the model can recover the extra-zero probability
when the interior observations distinguish it from zeros due to rounding.
Each fit uses 300 independent observations with a 0.10 rounding cutoff.
There are three settings. The first has no extra zeros. The second has a
0.24 extra-zero probability and few rounded zeros. The third also has a
0.24 extra-zero probability, with rounded zeros common enough that the
total zero probability is about 0.60. The means and beta precisions are
in `recovery.R`.

The initial six fits per setting measured cost and the variation across
replicates. The confirmation uses 150 fresh replicates per setting,
starting after the pilot seeds. The largest pilot standard deviation for
a reported probability was 0.044. At 150 replicates this gives an
approximate 95% Monte Carlo half-width below 0.01 for its mean error.
With zero failures in 150 fits, the one-sided 95% upper bound on the
failure rate is about 0.02.

Count every attempt. A usable fit has optimizer code 0 and maximum
absolute gradient at most 0.001. In the no-extra and separable settings,
at least 95% of attempts must be usable. The 95% Monte Carlo interval
for the mean error of each probability and expected recorded cover must
fall within plus or minus 0.05. Five percentage points is half the
recording cutoff and the smallest average error this benchmark treats
as a material discrepancy. Report the weak-separation setting
descriptively, including bias for total zeros and extra zeros separately.

The study uses Totoro with one BLAS and one OpenMP thread. The pilot
took 1.4 seconds for 18 fits after package installation. The target for
the confirmation is under two minutes after the build.
