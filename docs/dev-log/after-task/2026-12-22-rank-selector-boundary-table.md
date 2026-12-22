# Rank selection: what R and Julia accept, and what the restart does

## 1. Goal

Give a user the same documented answer in both languages for four audit
cases: S44 (which families, source layouts and scores the named-source
selector accepts), S02 and S15 (the optional restart for two Gaussian kernels
and for repeated NB1 counts), and S54 (zero-inflated NB2 with a restart).
Where the two languages differ, the guide says so.

## 2. Implemented

- One table in the rank-selection article lists 40 response-family setups
  against five source layouts and two score groups (information scores, blocked
  CV). Each cell reads Both, R, Julia or Neither. The Julia guide carries the
  same table.
- The S02, S15 and S54 sections now say the restart is off by default, say the
  default can withhold a winner or pick a different rank from Julia, and give the
  paired numbers from the shared fixtures. The S54 paragraph reports the inner
  fold agreement and the outer predictive score as two separate results, limited
  to its one fixture.
- `tests/testthat/test-select-lv-boundary-table.R` pins eight of the listed
  limits.
- `tests/testthat/test-select-lv-boundary-cells.R` (new) re-runs the 47 shared
  small datasets from `tests/testthat/fixtures/rank-boundary-table/`. For one
  representative family of each table row it checks every column and both kinds
  of score (refused with the stated message, or routed), and it adds one case
  for each distinct refusal or design no-winner message the table relies on.
  It also covers the `animal_latent` route and a tiny COM-Poisson example. It
  checks the route, not whether a winner comes back. Runtime about 35 seconds.
  Cells for the other families in a row rest on the one-time comparison, and the
  guide says so.
- Table correction found while pinning: the one-time comparison had passed a
  `control` argument that `COMPoisson()` refuses, so R looked unable to run
  COM-Poisson blocked CV. With default controls R accepts it for two fixed
  kernels at one grouping (and refuses the `phylo_latent()` plus `latent()`
  spelling, one kernel, and information scores). The COM-Poisson row now reads
  Neither / R in the two-source column. Julia needs a kernel plus an identity
  group source.
- `tests/testthat/test-select-lv-refusal-classes.R`: the mocked fit's `logLik`
  fell as rank rose, which a maximum-likelihood fit cannot do, so the rank
  saturation warning (correctly) fired and broke the test that no warning
  escapes before the no-eligible-fit error. The mock now rises by one per added
  axis, below the penalty, so `d = 1` stays the AIC and BIC choice. The warning
  itself was left unchanged.
- `NEWS.md` now defines `logLik_gain` and `rank_saturated` and carries `refs
  #1989`.
- The help page for `select_lv()` again defines `logLik_gain` and
  `rank_saturated` in full (wording from #1998 that the later merge had shortened).
- No function, default or tolerance changed.

## 3a. Decisions and Rejected Alternatives

Not changed, for Shinichi to decide:

1. Several two-source layouts that Julia fits return, in R, a result with no
   winner and the message "cannot be fitted under this design".
   Turning that into an error changes what R returns for input it accepts today.
2. For crossed kernels with a family outside the crossed list, `bic_sites` with
   `site_groups` stops with "site_groups requires crossed kernels". The sentence
   is true but points the wrong way. A reword changes no accepted input; it was
   left because the table and the new test now pin the existing text.
3. Julia needs `site_groups` for blocked CV on several families; R refuses
   `site_groups` outside crossed kernels. Aligning them changes the accepted
   call.
4. Julia fits hurdle, mixed-family and most single-family two-source layouts that
   R does not. Porting them is new capability, not a fix.
5. Turning the restarts on by default. Evidence is two fixtures per case.

## 4. Files Touched

- `vignettes/articles/model-selection-latent-rank.Rmd`, `NEWS.md`
- `R/select-lv.R` (comment text only), `man/select_lv.Rd`
- `tests/testthat/test-select-lv-boundary-table.R`,
  `tests/testthat/test-select-lv-boundary-cells.R`,
  `tests/testthat/fixtures/rank-boundary-table/`,
  `tests/testthat/test-select-lv-refusal-classes.R`

## 5. Checks Run

R 4.6.1 and Julia 1.10.14 and 1.13.5 on Totoro; receipts in
`docs/dev-log/rank-selection/receipts/parity-finish/P4/final2/` of the evidence
worktree. `verdict.txt` there names the exact heads that were tested, with the
counts of passes, failures, errors and skips for every run. This report carries
no run counts so that it does not move the tested head.

## 6. Tests of the Tests

Planted faults (a shifted Julia fold score, an unscored fold, a planted
Julia refusal) each made the matching check exit non-zero, and a deliberately
wrong refusal pattern and a deliberately wrong accepted-route claim each made
the cell test fail. Details are in the receipts.

## 7a. Issue Ledger

refs #1998, #2111 (content compared; nothing left out except two documentation
files from #2111), refs GLLVModels.jl #2084 (all added lines present).

Issue 1989 (no rank-saturation notice for tied `logLik`): the branch adds the
`rank_saturated` column, `logLik_gain` and the
`gllvmTMB_select_lv_rank_saturated` warning, which is the notice the issue asks
for. The tie itself is a property of the model (a rank above what the data can
support adds no likelihood), so it stays. Whether the issue's own example now
shows the notice was run at the tested head; the result is in the receipts
(`issue1989.txt`). The issue stays open here; closing it is the maintainer's
step.

## 8. What Did Not Go Smoothly

- Julia 1.13.5 differs from 1.10.14 in one fold of the NB1 restart on the
  original mask (held score gap 1.07 against R; 0.00018 on 1.10.14). The winner
  is the same. The guide states both numbers.
- The first Julia probe for Delta and Tweedie did not pass `site_groups`, so it
  looked as if Julia refused them. They were rerun with the labels.
- The mocked `d_max` test in `test-select-lv-refusal-classes.R` failed because
  its `logLik` fell as rank rose (new relative to main; it arrives with the
  rank-saturation warning from #1998). The earlier report called this
  "inherited"; that was imprecise. Fixed by making the mock realistic, as above.
- Pinning the table found the COM-Poisson cell wrong (above); the earlier check
  of the table against stored rows could not see it because the stored rows
  came from the same call.
- The saturation warning is also raised for a non-converged row whose `logLik`
  matches a smaller rank, before the no-eligible-fit error. That is arguably
  correct; noted, not changed.

## 9. Known Limitations And Next Actions

The table rests on one small dataset per family and layout. It records the
route a call takes, not whether your data will give a winner.
