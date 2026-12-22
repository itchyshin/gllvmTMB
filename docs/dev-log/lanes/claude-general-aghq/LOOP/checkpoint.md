# Checkpoint, 21 Dec 2026, about 19:15

**D1: kill rule K2 fired on the first gate run. The package build is stopped
pending Shinichi's decision.**

First run, 20 rank-two Poisson panels (40 sites, 5 traits, 9 nodes):

| Rule | Limit | Result |
|---|---|---|
| K1 central-difference gradient above 1e-3 | 2 of 20 | 0 of 20 |
| K2 log-likelihood gap above 1e-3 | 2 of 20 | **8 of 20, fired** |
| K5 median fit time, 200 sites by 5 traits | 5 min | about 75 s |
| K7 a unique SD on the boundary (report only) | none | 19 of 20 |

Diagnosis (`dev/aghq-general/gate-diagnosis.csv`): at the fitted optima the
nested rule at 25 nodes and the reference on a 241 by 401 grid agree to 2e-7
on all 20 panels. The reference grid used in the gate (71 by 101) was wrong
by up to 0.66. The nested rule at 9 nodes was off by at most 3.5e-4. The
pilot had checked the reference grid only at a start value with all unique
SDs at 0.4, which is why the coarse grid was not caught.

A repeat of K2 with a 201 by 301 reference grid and unchanged thresholds is
running (`gate-rerun.R`). It informs the decision; it does not lift the stop.

Limit breached: `gate-diagnosis.R` ran without `OMP_NUM_THREADS=1` and used
about 250 Totoro cores for 3.5 minutes. The approved limit was 30 and the
host cap is 150. Later scripts refuse to start unless both are set.

Built but not committed: `R/aghq-nested.R` and its tests, drafted while the
gate ran. Not wired into any fitting path. Nothing from S5 on has started.

## 20:05: corrected gate passed, build resumed

K1 0 of 20, K2 0 of 20 (largest gap 3.4e-4, reference grid 201 by 301,
thresholds unchanged). Shinichi, 21 Dec: "resume if it passes and keep going
till 6 am". 19 of 20 panels still have a unique SD at zero.

Found while preparing admission: the automatic refit passes a numeric node
count of 9 without marking it explicit, so admission must require
`control$aghq_explicit`.

## 20:20: engine committed, pilot and review running

- Engine and admission: commit 5bc73ffb6. New test file: 55 assertions pass.
- Pilot: Totoro, PID 3161825, 28 cores, 100 replicates by 5 cells, report only.
  Output `~/aghq-general-smoke/pkg/dev/aghq-general/pilot/`. It runs the code of
  commit 5bc73ffb6; if the review changes the engine, say so beside the results.
- Review: workflow wf_1a52f346-0b3, four lenses, then refutation.
- Full AGHQ suite: gate G8, running locally.

## 20:50: load reduced after a request from another session

- Totoro account measured at 164 cores (cap 150), 28 of them this pilot.
  `throttle.sh` on Totoro now pauses up to 10 of this pilot's own workers.
  Fits paused this way have inflated `seconds`: take timings only from
  datasets finished before 20:47.
- Local AGHQ suite (G8) stopped without a verdict. Run it after the review
  fixes, once the Mac is quieter. No new Totoro batch until the pilot ends.
- DRAC is not in the approved limits. Ask Shinichi before using it.

## 21:15: pilot complete, one engine weakness found

- Pilot: 500 of 500 datasets, no errors. Summary: `dev/aghq-general/pilot/summary.txt`.
  It ran the engine of commit 5bc73ffb6. All mean variance biases are under 3%
  with either method, and correlation error differs by at most 0.0033.
- G7 is RED: 1 of 400 fits missed a better optimum by 1.5e-4 (cell 4,
  replicate 26). The fit was reported as not converged. Cause: the optimum has
  a unique SD of 0.042, and the restart from 0.1 fell back to zero. A patch
  that restarts from the best trial point fixes that dataset. It is in the
  session scratchpad until the reviewers finish, then goes into R/aghq-nested.R.
- G7 then needs a fresh run, with new seeds, on the patched engine.
- Confirmed by the statistics review: 9 nodes can be too few at very large
  variances and nothing says so. Planned: re-evaluate with more nodes, warn.
- Sparse-data comparison: designed (5acd96649), waiting for the engine fixes
  and an outside read of its design. Totoro only, at most 28 cores.

## 21:45: fixes committed, tests and API check running

- Confirmed review findings fixed in commit 6501205d2. The sparse-data design
  was corrected before any run (76edb52e7). Standard-error prototype: f1dacbdae,
  not yet run.
- Totoro queue `~/aghq-general-smoke/queue.sh`: install, AGHQ and profile test
  files, sparse timing run, restart check with new seeds (replicates 101 to 250,
  cells 2 to 4). After it: set sparse replicates from the timing, at most 200,
  at most 28 cores, under 3 hours.
- Fix check: workflow wf_568b43fb-a0d (two reviewers).
- Shinichi, 21:40: "Make sure this AGHQ stuff, new stuff is aligned with Laplace
  and other things", and to discuss the API with the agent team, naming Curie.
  Workflow wf_a42134fb-573: Boole with Wickham (request), Emmy (fitted object),
  Pat (first use). Curie follows with tests that AGHQ and Laplace agree where
  they should, once a slot is free (at most five agents live).
- Changes outside the approved files (help pages, NEWS, diagnose, methods) are
  proposals for Shinichi, not edits.

## 23:15: long runs queued on Totoro, at most 28 cores at a time, in this order

1. `sparse.R 150 28 main` (2,400 datasets, about 2.5 h from 22:24).
2. `queue3.sh`: `summarise.R`, `se-prototype.R` on all cells, then the restart
   check `pilot.R 150 28 101 fixed-engine 2,3,4`.
3. `queue4.sh`: the whole test suite on the branch (`suite5.csv`), then the
   relevant files with the API patch (`suite4.csv`).

Fix check finished: every claim held. The slow site search it found was
already fixed in 4d8343ebf. API patch stored, not applied:
`dev/aghq-general/api/`. Curie's agreement tests committed (39feabadd).
Then: ledger evidence, after-task report, handover.

## 22 December, final

Draft pull request itchyshin/gllvmTMB#2161 is open. The API patch is applied
with approval. Standard-error prototype checked by an outside reviewer. All
planned slices are done; G7 (restart label) is unmet and reported. Merge,
standard errors and the restart label wait for Shinichi.
