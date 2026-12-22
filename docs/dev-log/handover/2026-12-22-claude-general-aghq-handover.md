# Handover: general AGHQ engine

Meta: 2026-12-22, Claude to the next session on this lane.

## Start here

1. Read `docs/dev-log/after-task/2026-12-22-general-aghq-engine.md`. Its first
   page has the results and the six decisions waiting for Shinichi.
2. Work in `~/local-scratch/lanes/gllvmTMB-general-aghq`, branch
   `claude/general-aghq-design-1221`. It is pushed as a draft pull request,
   itchyshin/gllvmTMB#2161, approved by Shinichi on 22 December.
3. Do nothing that needs one of those decisions until he answers.

## Resume here (22 December, 15:20 Totoro time)

One thing is still running, and it finishes without anyone: the reference search at 15
nodes on 600 datasets (Totoro, `~/aghq-general-smoke/retest`, process group of
`s15.sh`, started 14:51, expected to end about 16:10). It scores itself into
`main/summary15.txt`, whose last line is then `SCORED`.

1. Copy `main/summary15.txt` and `main/search15.csv` into `dev/aghq-general/retest/results/`.
2. Fill in V5 in `dev/aghq-general/retest/RESULTS.md`: misses with `starts_agree = TRUE`,
   misses with FALSE, failures, and running time. Report a failed rule as failed.
3. Tick or leave open the last item under "Before merging" in the pull request.
4. If the log says `ALL15 DONE` but datasets are missing, run `search15.jl main 100` again.
   It skips datasets that already have a result.

Everything else is done and pushed (`bd7f553c9`). Do not merge without Shinichi's yes.
Keep AGHQ-POIS-01 partial and leave `confint()` alone. Next after that: missing cells in
rank-two Poisson (`dev/aghq-general/missing/DESIGN.md`), once Shinichi agrees its study rules.

Julia: steps 1 and 2 are finished on the local branch `claude/nested-aghq-step1-1222`
(`~/local-scratch/lanes/GLLVModels-nested-aghq`). Not pushed. Step 3 is not approved.

## State

| Item | State | Where |
|---|---|---|
| Engine, admission, tests | In draft pull request itchyshin/gllvmTMB#2161, not approved to merge | `R/aghq-nested.R`, one branch in `R/fit-multi.R` |
| API patch, 16 files | Applied 22 December, approved by Shinichi | `dev/aghq-general/api/` |
| Gate G7 (restarts) | Not met with four starts, not rerun. New rules met with seven starts | `dev/aghq-general/retest/RESULTS.md` |
| Missing cells, rank-two Poisson | Design only. Study rules need Shinichi's agreement | `dev/aghq-general/missing/DESIGN.md` |
| Standard errors | Prototype only, not in the package | `dev/aghq-general/sparse/SE-RESULTS.md` (arithmetic checked by an outside reviewer) |
| NB2 and Gamma | Not admitted | `dev/aghq-general/dispersion/DISPERSION.md` |
| Register row | Draft text only | after-task report, section 10 |

## If he approves

- Standard errors: start from `dev/aghq-general/sparse/se-prototype.R`. Refuse
  a correlation when both unique variances are at zero under one shared factor.
  Run the coverage study on Totoro or DRAC, not on the Mac.

## Traps

- Check any reference grid at the fitted optimum and with large counts. A coarse
  grid caused two false failures here.
- `starts_agree = TRUE` means only that the engine's own starts agree (seven since
  the afternoon of 22 December). It does not rule out a better optimum.
- Rank-one Poisson goes to the older solver, which has a ridge by default. For a
  fair comparison pass `aghq_ridge = Inf`.
- Set `OMP_NUM_THREADS=1` and `OPENBLAS_NUM_THREADS=1` before any run.
- `.unlazy/aghq-general/GATES.md` is ignored by git. The same evidence is in
  `dev/aghq-general/gates.log`.

## Not mine to touch

The rank-one Poisson interval study, including `R/aghq-psi-profile.R`, and the
paired rank-selection lane (itchyshin/gllvmTMB#2158 and
itchyshin/GLLVModels.jl#2079).
