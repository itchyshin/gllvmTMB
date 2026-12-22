# Results: seven starts and the wider retry

22 December 2026, Totoro. The rules in `PLAN.md` were fixed before the engine was changed. Tables
are in `results/`. Dataset names here are not those of the first study.

600 new datasets, each with its own loadings: two factors, eight traits, 100 sites,
low-count Poisson and two-trial binomial, true unique SD 0, 0.1 and 0.5.

| Rule | Result |
|---|---|
| V1 no better optimum from 20 random starts, unless labelled | Met. None for the new engine, labelled or not. The old engine missed one |
| V2 no new fit worse than the old one | Met. Largest worsening 8e-9 |
| V3 no extra failures | Met. No error, timeout or unconverged fit in 1,200 |
| V4 median time ratio at most 2 | Met. 1.50 (middle 90%: 1.32 to 1.70), median 83 s and 124 s |

R's and Julia's objectives at the same estimates agreed within 3e-13.

**The one difference.** In `s6-r018` (two trials, unique SD 0.5) the old fit was 0.156
log-likelihood below the better optimum and said that its starts agreed. The new fit
reaches it and says that its starts disagree. The gap is the same with 15 nodes.

**Replay of the case that led to this change** (dataset `s6-r027` of the first study in
`../retry/`; the dataset with the same name here is a different one). The new engine gains
0.385 log-likelihood, reaches the better optimum and says that its starts disagree
(`results/replay.csv`). This is a check that the change works, not evidence of how often:
the change was made because of this case, and seed 1 was already known to work on it.

**Labels.** `starts_agree` was FALSE in 13 of 600 new fits and 7 of 600 old ones. In all
13 the fit was at the best optimum found, so FALSE means "another optimum exists", not
"this fit is wrong".

**A wider search**, added after a review and without a rule: ten starts per dataset with
loadings of SD 1.5 and unique SDs from 0 to 2. It found nothing better than the new fits.

**Reference search at 15 nodes (V5).** The replayed case passes: 20 reference starts fitted
at 15 nodes found nothing better, and 12 reached the same optimum
(`results/replay-search15.csv`). The 600 datasets are running on Totoro
(`search15.jl`, scored by `score15.R`); V5 is open until that is in.

**Other settings** (`other-settings.R`, by an independent checker, 15 random starts at nine
nodes). In 78 finished fits there was no miss, failure or unconverged fit: 40 sites by
5 traits (14), 60 by 12 (8), stronger loadings (12), 300 sites (6), five trials (12), one
factor (14) and larger counts (12). One planned fit with 300 sites was not finished when
these were counted. The groups are small, so rates of several percent cannot be excluded.

**Outside check of the integral.** For three datasets a grid that shares no code with the
engine gave the engine's 15-node values within 1.5e-4, and the 0.157 gap in `s6-r018`.

**Three factors**, two datasets (`rank3.R`): old and new engines reached the same
objective to ten decimals. The new one took 1.5 times as long for binomial (1,218 s)
and 1.4 times for Poisson (1,547 s).

## What this shows, and what it does not

- With no miss in 600, the rate for the new engine is below 0.5% in this design (95% bound).
- The old engine missed 1 of 600 here and 1 of 240 before. Two cases are too few to say how
  much the change lowers the rate.
- The label rule (V1) was not needed: no miss had to be excused.
- The 600 datasets have one size and two families. Other sizes, ranks and stronger
  loadings were only spot-checked.
- The search uses the same objective, so it cannot find errors in the integral. Those
  are checked separately against direct integration.
