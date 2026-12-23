# Retest: seven starts and the wider retry

Written on 22 December 2026, before the engine was changed. Shinichi approved both changes.

**Changes.** The engine keeps its four starts and adds three with random loadings
(normal, SD 0.6) and random unique SDs (uniform, 0.1 to 0.8), from seed 1. The retry
applies when a unique SD ends below 0.01 (was 0.0001). Seed 1 will not be
changed to make a dataset pass. (Corrected later: an earlier script, `retry/case.R`, had
already drawn the same starts from seed 1 on `s6-r027`, and two of the first three found
the better optimum. So that case says nothing about the seed. The 600 new datasets were
drawn later and are not affected.)

**Data.** 600 new datasets, 100 per setting: two factors, eight traits, 100 sites; low
counts and two-trial binomial; true unique SDs 0, 0.1 and 0.5. Unlike the first test,
each dataset draws its own loadings and intercepts.

**Fits.** The engine before and after the change, in separate processes with a
one-hour limit each. Then 20 random starts per dataset with the Julia fitter, from
seeds the engine does not use, to look for a better optimum.

**Rules.** Every dataset counts, and a missing fit is a failure. "Better" means by more
than 1e-4 in log-likelihood at nine nodes.

- V1. No dataset has a better optimum than the new fit, unless `starts_agree` is FALSE.
- V2. No new fit is worse than the old one by more than 1e-4.
- V3. The new engine has no more errors, timeouts or unconverged fits than the old one.
- V4. The median ratio of running times, new over old, is at most 2.

**Reported without a rule:** the same search against the old engine, better optima that
were labelled, `starts_agree` by setting, gaps at 15 nodes, and the known case `s6-r027`.

**What it can show.** The old engine missed 1 of 240. If it misses fewer than three
here, the comparison between old and new says little, and only the new engine's
own count is informative: none in 600 would put the rate below 0.5% (95% bound).

Expected: under 3 hours on 24 cores. A failed rule is reported and not changed.

## Added after a review, while the run was going and before its results were read

- V4 times the whole call, Laplace fit included, because that is what a user waits for.
  The engine's own part slows down by more.
- R's and Julia's values at the same parameters must agree within 1e-6, or V1 counts for nothing.
- The search draws its starts from the same distribution as the engine's random starts.
  A second search (ten starts, loadings with SD 1.5, unique SDs from 0 to 2) looks
  further away. It is reported without a rule.
- The share of fits labelled FALSE is reported beside V1, since labels excuse a miss.

## Reference search at 15 nodes, requested by Shinichi after the first results

The first search fitted its starts at nine nodes and only compared them at 15. This one
does both at 15 nodes (`search15.jl`), on the same 600 datasets, with new seeds: 20
starts drawn as before, and one start from the new engine's estimate.

- V5. No fit with `starts_agree = TRUE` misses a better optimum: the best of the 20 is not
  more than 1e-4 above where the engine's own estimate leads at 15 nodes.
- Reported: misses among fits labelled FALSE, how far the engine's estimate moves when
  refitted at 15 nodes, failures, timeouts and running time.

A missing or failed dataset counts as a miss.
