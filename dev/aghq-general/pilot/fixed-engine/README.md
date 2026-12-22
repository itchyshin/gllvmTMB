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

`multimodal = FALSE` means only that the engine's own four starts agree.
