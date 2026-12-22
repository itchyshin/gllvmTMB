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
  limits (11 expectations).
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
- `tests/testthat/test-select-lv-boundary-table.R`

## 5. Checks Run

R 4.6.1 and Julia 1.10.14 and 1.13.5 on Totoro; receipts in
`docs/dev-log/rank-selection/receipts/parity-finish/P4/` of the evidence
worktree, with `verdict.txt` naming both heads.

## 6. Tests of the Tests

Three planted faults (a shifted Julia fold score, an unscored fold, a planted
Julia refusal) each made the matching check exit non-zero.

## 7a. Issue Ledger

refs #1998, #2111 (content compared; nothing left out except two documentation
files from #2111), refs GLLVModels.jl #2084 (all added lines present).

## 8. What Did Not Go Smoothly

- Julia 1.13.5 differs from 1.10.14 in one fold of the NB1 restart on the
  original mask (held score gap 1.07 against R; 0.00018 on 1.10.14). The winner
  is the same. The guide states both numbers.
- The first Julia probe for Delta and Tweedie did not pass `site_groups`, so it
  looked as if Julia refused them. They were rerun with the labels.
- The R focused run has one failure that the lane base already had: a mocked
  `d_max` test now sees the rank-saturation warning (refs #1998). It is listed
  for a decision and was not edited.

## 9. Known Limitations And Next Actions

The table rests on one small dataset per family and layout. It records the
route a call takes, not whether your data will give a winner.
