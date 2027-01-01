# Does a wider retry fix the restart gate?

Written on 22 December 2026, before any fresh panel was fitted.

**Background.** After each start the engine lifts unique SDs below 0.0001 to 0.15 and
fits once more, keeping the better end. In gate G7E one of 1,350 restarts stopped at
an SD of 0.000102, just above that cut-off, and ended 0.005 log-likelihood worse.

**The retry tested.** The same step with the cut-off at 0.01. Nothing else changes, and
the package code is not edited: the scripts replace the function in memory.

**Panels.** New datasets, two factors, eight traits, 100 sites, 40 per setting.

| Setting | Data | True unique SDs |
|---|---|---|
| 1, 2, 3 | Poisson, mean near 0.3 | 0; 0.1; 0.5 |
| 4, 5, 6 | binomial, 2 trials | 0; 0.1; 0.5 |

**Per dataset.** One fit with each cut-off, in separate processes with a 30-minute
limit each. Both estimates are then valued at nine nodes and at 15. From the
current fit, three random restarts are run under each cut-off.

**Rules.** Every attempt counts.

- W1. No fit with the new cut-off is more than 1e-4 worse than the current one, at nine nodes.
- W2. With the new cut-off, no restart ends more than 1e-4 worse, or better, than the
  fit unless `starts_agree` is FALSE. A failed restart counts against it. This is gate G7E on new data.
- W3. The new cut-off has no more errors, timeouts or unconverged fits than the current one.
- W4. The median ratio of running times, new over current, is at most 1.5.

**Reported without a rule:** the gaps at 15 nodes, `starts_agree` by setting, zero
SDs, and whether any restart misses only under the current cut-off.

If W2 fails, the misses are listed with the SDs where they stopped. The cut-off is not
tuned on these panels.

## Added after a six-dataset timing run and before the main run

The timing run (replicate 1) took 4 to 5 minutes per dataset and showed no miss under
either cut-off. At the earlier rate, one in 1,350, the 720 random restarts may show
none. So each dataset also gets a direct test, reported without a rule: from the fit,
each of up to three unique SDs above 0.05 is set in turn to 0.0002, 0.001, 0.005 and
0.02, and the engine is started there under both cut-offs. The last value is above the
new cut-off, to show what the retry still cannot reach. Replicate 1 is rerun and counts.

## Changed after a review, while the main run was going and before its results were read

The review found that the direct test above cannot show the problem: with everything
else at the fit, the optimiser leaves a small SD easily. It is kept and reported.
W1 cannot fail except through the last correction steps, since a retry is kept only
when it is better. W2 has little power: at one miss in 1,350, 720 restarts show none
with probability 0.59 under either cut-off.

Definitions for W2: the reference is the current fit at nine nodes, the flag is that
fit's `starts_agree`, and only FALSE excuses a miss. A missing result file counts as a failure.

**Hard starts** (`hard.R`, same 240 datasets, 1,440 starts). Random loadings and SDs as in the restarts,
but one randomly chosen unique SD starts at 0.0002, 0.001 or 0.005, twice each. The end of each
start is lifted and refitted whatever its SDs are, so both cut-offs are read from the
same runs.

- H1. With the cut-off at 0.01, no hard start ends more than 1e-4 from the current fit.
- H2. The current cut-off misses at least five hard starts. Otherwise the test cannot
  tell the two apart, and that is the conclusion.

Expected: 30 to 60 minutes on 24 cores.
