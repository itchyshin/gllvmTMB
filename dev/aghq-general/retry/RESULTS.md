# Results: a wider retry does not fix the restart gate

**Later on 22 December:** Shinichi approved recommendations 1 and 2. They are in the engine, which
now has seven starts, and were tested in `../retest/RESULTS.md`. The text below
describes the engine with four starts.

22 December 2026, Totoro. Rules in `PLAN.md`, tables in `results/`. The package was not changed.

**The missed restart in G7E.** Replayed with the cut-off at 0.01, it reaches the fit's
answer (2e-8 apart instead of 0.0047; `../pilot/restart-one.R`).

**Fresh panels.** 240 datasets, two factors, eight traits, 100 sites.

| Rule | Result |
|---|---|
| W1 no fit made worse | Met. All 240 pairs of fits were identical, at nine and at 15 nodes |
| W2 no unlabelled miss in 720 restarts | **Not met.** Both cut-offs missed the same 8 restarts; 5 were not labelled |
| W3 no extra failures | Met. No error, timeout or unconverged fit in 720 steps |
| W4 running time | Met. Median ratio 1.00 (0.85 to 1.24) |
| H1 no miss from 1,440 hard starts | **Not met.** 10 misses |
| H2 the current cut-off misses at least five | Met as written, but both cut-offs missed the same 10, so the test did not separate them |

`starts_agree` was TRUE in 239 of 240 fits with either cut-off. Going from nine to 15
nodes moved the log-likelihood by at most 0.0096. Every hard start ended with at least
one unique SD at zero, so both cut-offs always retried. These panels
therefore cannot show a benefit of the wider one.

**Where the misses came from** (`case.R`):

- `s6-r027`, two trials, true unique SD 0.5. There are two optima. The fit is 0.385
  below the better one (also at 15 nodes), and one correlation differs by 0.81. The fit
  reported convergence and `starts_agree = TRUE`: all four starts led to the worse optimum.
- `s3-r005`, low counts. The other optimum is 0.107 worse, and `starts_agree` was FALSE.
- `s1-r019`, low counts, true unique SD 0. Gaps near 0.0001 with almost the same estimates.

**How common is it?** `search.jl` ran the Julia fitter and 20 random starts on all 240
datasets. A better optimum than the R fit exists in one, `s6-r027` (0.4%, 95% interval
0.01% to 2.3%). The Julia fitter's own starts miss it too. Of its 20 random starts, 13 found
the better optimum.

## Recommendation

1. Add three starts with random loadings (fixed seed, user's random stream untouched)
   to the engine's four. If each finds the better optimum as often as here, three miss it about 4% of the
   time. The cost is up to 75% more time in the starts.
2. Take the wider cut-off as well. It fixes the one case it was made for and cost nothing here.
3. Test both together on new datasets, with the rule fixed first: no better optimum from
   20 random starts unless `starts_agree` is FALSE.

Until then, `starts_agree = TRUE` means that four fixed starts agree, and no more.

## Not covered

One set of loadings per family, two factors, 100 sites. The search uses the same
objective as R but a different optimiser. More starts lower the risk of a missed
optimum and cannot remove it.
