# Handover: general AGHQ engine

Meta: 2026-12-22, Claude to the next session on this lane.

## Start here

1. Read `docs/dev-log/after-task/2026-12-22-general-aghq-engine.md`. Its first
   page has the results and the six decisions waiting for Shinichi.
2. Work in `~/local-scratch/lanes/gllvmTMB-general-aghq`, branch
   `claude/general-aghq-design-1221`. It is pushed as a draft pull request,
   itchyshin/gllvmTMB#2161, approved by Shinichi on 22 December.
3. Do nothing that needs one of those decisions until he answers.

## State

| Item | State | Where |
|---|---|---|
| Engine, admission, tests | In draft pull request itchyshin/gllvmTMB#2161, not approved to merge | `R/aghq-nested.R`, one branch in `R/fit-multi.R` |
| API patch, 16 files | CARRIED-OVER: not applied, needs approval | `dev/aghq-general/api/` |
| Gate G7 (restarts) | OPEN, red | `dev/aghq-general/pilot/fixed-engine/README.md` |
| Standard errors | Prototype only, not in the package | `dev/aghq-general/sparse/SE-RESULTS.md` (arithmetic checked by an outside reviewer) |
| NB2 and Gamma | Not admitted | `dev/aghq-general/dispersion/DISPERSION.md` |
| Register row | Draft text only | after-task report, section 10 |

## If he approves

- API patch: `git apply dev/aghq-general/api/api-alignment.patch`, then
  `devtools::document()` and the AGHQ tests. It edits `R/aghq-psi-profile.R`, so
  tell the owner of the rank-one interval study first.
- Standard errors: start from `dev/aghq-general/sparse/se-prototype.R`. Refuse
  a correlation when both unique variances are at zero under one shared factor.
  Run the coverage study on Totoro or DRAC, not on the Mac.

## Traps

- Check any reference grid at the fitted optimum and with large counts. A coarse
  grid caused two false failures here.
- `multimodal = FALSE` means only that the engine's own four starts agree.
- Rank-one Poisson goes to the older solver, which has a ridge by default. For a
  fair comparison pass `aghq_ridge = Inf`.
- Set `OMP_NUM_THREADS=1` and `OPENBLAS_NUM_THREADS=1` before any run.
- `.unlazy/aghq-general/GATES.md` is ignored by git. The same evidence is in
  `dev/aghq-general/gates.log`.

## Not mine to touch

The rank-one Poisson interval study, including `R/aghq-psi-profile.R`, and the
paired rank-selection lane (itchyshin/gllvmTMB#2158 and
itchyshin/GLLVModels.jl#2079).
