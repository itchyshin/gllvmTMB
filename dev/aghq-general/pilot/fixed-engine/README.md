# Restart check (gate G7), 22 December 2026

450 datasets from the pilot settings 2, 3 and 4 (150 each, replicates 101 to
250), final engine. After each fit, three random restarts were run from
starting points the fit had not seen.

- **No restart found a better answer** in any of the 450 fits (1,350 restarts,
  none failed).
- **Gate G7 is not met as written.** In 96 fits at least one restart stopped
  more than 1e-4 below the fit, and the fit's `multimodal` field flagged none
  of them. The first version of this gate only looked for better answers and
  would have passed; it was tightened before this run.
- **Why they stopped short** (`../restart-lift.R`, written after the result and
  not part of the gate): in those 96 datasets, 140 of 288 new random restarts
  ended worse. In 139 of them a unique standard deviation had reached zero. When each
  of the 140 was moved off zero once and continued, as the engine does for its
  own starts, all reached the fit's answer. No separate optimum was found.

`multimodal = FALSE` meant only that the engine's own four starts agree. The
field was replaced on 22 December by `starts_agree` (TRUE, FALSE, or NA when not
known). The column in these files keeps the old name.

## Gate G7E: all 450 datasets, restarts treated as the engine treats its own starts

G7E was added after G7 failed and after the check above had shown why, so it is
not independent of that result. Its rule was set before this run. It does not
replace G7, which stays unmet.

**Not met, by one restart.** Of 1,350 random restarts, 140 ended worse at first.
After one lift off zero, 139 of those reached the fit's answer and one did not: it
was 0.0047 worse in log-likelihood, and the fit's label said the starts agreed. No
restart was better (`restart-all.csv`).

That restart (`../restart-one.R`, report only) was not a second optimum. A unique
SD had stopped at 0.000102, just above the 0.0001 below which the engine lifts an
SD off zero. All 10 small nudges reached the fit's answer. The lift rule therefore
has a small gap. The engine was not changed.

In one dataset the engine's own starts disagreed, and `starts_agree` was FALSE.

