# Handover: general AGHQ engine

Meta: 2026-12-22, Claude to the next session on this lane.

## Start here

1. The engine is on `main`: itchyshin/gllvmTMB#2161, merged 22 December as `3a85aa9fe`.
2. Missing cells for Poisson with two factors are on `claude/aghq-missing-cells-1222`, in
   `~/local-scratch/lanes/gllvmTMB-general-aghq`. Read
   `docs/dev-log/after-task/2026-12-22-aghq-missing-cells.md` first.
3. Shinichi decided on the evening of 22 December: the study rules are accepted; open a draft
   pull request if the study and the full suite pass, and do not merge; fix the two problems
   below as drafts; standard errors come next, design and study plan first.

Keep AGHQ-POIS-01 partial and leave `confint()` alone. Merging needs a separate yes, and a
place in the queue for `main` (another session keeps it).

## State

| Item | State | Where |
|---|---|---|
| Engine, complete panels | On `main` | `R/aghq-nested.R` |
| Missing cells, Poisson with two factors | Draft itchyshin/gllvmTMB#2172. Study rules all met, reviewed, not merged | `dev/aghq-general/missing/RESULTS.md` |
| Standard errors | Design only, reviewed. Four decisions wait for Shinichi. The study needs about 5 hours on 200 cores, so it also needs a timed pre-run and his yes | `dev/aghq-general/standard-errors/DESIGN.md` |
| `predictive_check()` counted missing cells as zeros | Draft itchyshin/gllvmTMB#2169 | `claude/fix-predictive-check-missing-1222` |
| `select_lv()` compared different methods silently | Draft itchyshin/gllvmTMB#2170 | `claude/fix-select-lv-mixed-engine-1222` |
| NB2 and Gamma | Not admitted | `dev/aghq-general/dispersion/DISPERSION.md` |
| Register row | Draft text only | engine after-task report, section 10 |
| Julia steps 1 and 2 | Finished, local, not pushed. Step 3 not approved | `~/local-scratch/lanes/GLLVModels-nested-aghq`, `claude/nested-aghq-step1-1222` |

## If he approves

- Standard errors: build the internal function in section 5 of the design with its tests,
  then time ten fits, then ask before the study. Run it on Totoro or DRAC.

## Traps

- Check any reference grid at the fitted optimum and with large counts. A coarse
  grid caused two false failures here.
- `starts_agree = TRUE` means only that the engine's own starts agree (seven since
  the afternoon of 22 December). It does not rule out a better optimum.
- Rank-one Poisson goes to the older solver, which has a ridge by default. For a
  fair comparison pass `aghq_ridge = Inf`.
- Sub-agents share the scratch folder. One overwrote a test runner, so a later run tested
  another branch and passed. Keep a private folder and print the tree that was tested.
- Set `OMP_NUM_THREADS=1` and `OPENBLAS_NUM_THREADS=1` before any run.
- `.unlazy/aghq-general/GATES.md` is ignored by git. The same evidence is in
  `dev/aghq-general/gates.log`.

## Not mine to touch

The rank-one Poisson interval study, including `R/aghq-psi-profile.R`, and the
paired rank-selection lane (itchyshin/gllvmTMB#2158 and
itchyshin/GLLVModels.jl#2079).
