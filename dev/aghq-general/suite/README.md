# Test suite, 22 December 2026

`branch.csv`: all 862 test files on this branch's package code, one file per
process on Totoro (`fullsuite.R`). 858 files passed. Four failed because the
Totoro copy had no git history, which those tests read
(`interval-calibration-ci09`, `bfgs-smoke-contract`, `gapclose-parity-ledger`,
`g2d-six-species-harness`). The same four passed in the real worktree on the
Mac: 174, 80, 32 and 30 checks, none failed (`worktree-four.txt`).

932 checks in 193 of the 862 files were skipped by the tests' own conditions, on
Totoro. None of those are in the AGHQ files.

`with-api-patch.csv`: the 206 files that mention AGHQ, diagnosis, standard
errors or fit checks, with `api/api-alignment.patch` applied. The two of those four files that are in
this set failed for the same reason. `gapclose-next-steps` failed because one
new refusal had no next step; that was fixed in the patch and the file then
passed. That second run was read in the session and not saved.

`applied-patch.csv`: 116 files that mention AGHQ, diagnosis, standard errors or
fit checks, run on 22 December with the patch applied to the branch. 114 passed
(8,817 checks passed in all, 51 skipped). `bfgs-smoke-contract` and
`gapclose-parity-ledger` failed for want of git history and passed in the real
worktree (80 and 32 checks). `R CMD check --no-tests --ignore-vignettes
--no-manual` on that code: 0 errors, 0 warnings, 1 note already on main.

Not run: other operating systems, and the full 862 files with the patch applied.
