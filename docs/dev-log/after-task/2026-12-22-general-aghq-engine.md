# After Task: a general AGHQ engine, and where it beats Laplace

**Branch**: `claude/general-aghq-design-1221` (draft pull request)
**Date**: `2026-12-22`
**Roles (engaged)**: `Ada / Gauss / Fisher / Curie / Boole / Wickham / Emmy / Pat / Rose`

## 1. Goal

Build one adaptive quadrature (AGHQ) engine that several non-Gaussian families
can share, for the default `latent()` with its free unique variances, with one
to three shared factors and complete data. Check it against methods that share
no code with it, and find out where it gives better answers than Laplace.

### The short version

- The engine works. `gllvmTMBcontrol(aghq = 9)` now fits Poisson with two or
  three factors, and binomial (logit, at least two trials) with one to three.
  The last review found no error in its numbers.
- It beats Laplace when data are sparse. AGHQ was materially better in 11 of
  16 settings and Laplace in none; the new engine covers nine of those settings
  and was better in seven. A smaller run with three factors gave the same
  picture: better in both sparse settings, equal in the control. With two trials and large variances, Laplace
  underestimated the variance by 25% at 200 sites and 30% at 800. AGHQ was within
  7% and 2%.
- Laplace is fine when data are rich (20 trials, or counts near 10), and it
  stays the default.
- **One planned gate is not met:** G7, restarts. In the 450 pilot datasets no restart beat a fit
  (in later data one did, see section 10), but some
  stopped early and the fit did not say so (section 10). The engine then got three
  more starts and a wider retry, and met new rules on 600 new datasets
  (`dev/aghq-general/retest/RESULTS.md`). G7 itself was not rerun.
- There are no standard errors yet. A prototype works for means and for most
  variances. For correlations it fails in very sparse data.

### Decisions for Shinichi

1. **Merge?** The branch is pushed as a draft pull request (approved 22
   December). Merging changes what `aghq = 9` does for these models, so it needs a separate yes.
2. **API patch: applied 22 December, approved by Shinichi.** Before it,
   `gllvmTMB_diagnose()` said that a good fit did not converge. It adds one
   refusal to `R/aghq-psi-profile.R`, which the interval study owns. See
   `dev/aghq-general/api/API-ALIGNMENT.md`.
3. **One ridge default for all AGHQ routes?** Recommended: document the
   difference now, and study the ridge before changing it.
4. **Build standard errors next?** Recommended: yes, for means and variances,
   with a new study before any claim.
5. **NB2 and Gamma with one observation per site and trait.** The package now
   fits both a free unique variance and a free dispersion. For NB2 these can
   rarely be told apart. This affects Laplace too and deserves its own issue
   (`dev/aghq-general/dispersion/DISPERSION.md`).
6. **Add a register row at `partial`?** Draft text is in section 10.

## 2. Implemented

- `R/aghq-nested.R`: the engine. Each family is a small table entry with its
  log-likelihood and two derivatives. A fit is called converged only after its
  slope has been measured by central differences. It also refits the
  log-likelihood with six more nodes and warns if that moves it by over 0.01.
- `R/fit-multi.R`: one new branch that admits these models when the user types a
  node count of at least 9. Every refusal names its reason and what to do.
- `profile_ci_correlation()`, `profile_ci_communality()`, `profile_correlation()`
  and `profile_communality()` refuse these fits instead of returning
  Laplace-based intervals (approved on 21 December). `confint()` was not edited,
  but the shared refusal message it shows was reworded.
- Studies: accuracy gates, a 500-dataset pilot, the 2,400-dataset sparse-data
  comparison, a standard-error prototype, a restart check, a study of NB2 and
  Gamma dispersion, and a trial of the same method inside a TMB template.

## 3. Files Changed

- Package code: `R/aghq-nested.R` (new), `R/fit-multi.R`, `R/profile-derived.R`,
  `R/profile-derived-curves.R`.
- Tests: `tests/testthat/test-aghq-nested.R`, `test-aghq-laplace-agreement.R`,
  `helper-aghq-nested.R` (all new).
- Studies and evidence: `dev/aghq-general/`.
- Lane notes: `docs/dev-log/lanes/claude-general-aghq/`, this report, and
  `docs/dev-log/check-log.d/2026-12-22-general-aghq-engine.md`.

The API patch then changed 12 files in `R/`, `man/gllvmTMBcontrol.Rd` and three
test files, including small edits to `R/aghq-poisson-unique.R`,
`R/aghq-psi-profile.R` and the wording of one `confint()` refusal in
`R/z-confint-gllvmTMB.R`. No interval changed.

Not changed: `src/`, `NAMESPACE`, `NEWS.md`, vignettes, the validation register.

## 3a. Decisions and Rejected Alternatives

- We chose an R engine over a TMB template. Fixed rules decided it. The template
  trial gave exact gradients and is workable. Against it: it was 2 to 3 times
  slower, used up to 3 GB, was tested on one easy dataset, and would change code
  that every user compiles. Its value also depends on where the site search
  starts unless that search takes at least four steps. Confidence: high
  for now; the trial is kept in `dev/aghq-general/tmb-spike/`.
- The new route has no ridge. A penalty would change what is estimated, and
  the comparison with Laplace would no longer be fair. Confidence: medium; it
  differs from the older routes.
- The build stopped and restarted once. Rule K2 fired on the first run: 8 of 20 panels
  were over the limit. The engine was right; the reference grid was too coarse. After
  Shinichi's approval the check was repeated with a finer grid and the same limit.
- Assumptions made without asking: nine nodes as the minimum; a unique SD below
  1e-4 counts as zero (the retry now starts at 0.01); replicate counts set by timing runs.

## 4. Checks Run

`Rscript --vanilla dev/aghq-general/gates.R <gate>`; the full output is in
`dev/aghq-general/gates.log`.

| Gate | What it shows | Result |
|---|---|---|
| G1 | 20 fixed-parameter cases against direct integration (prototype) | MET, largest gap 2.5e-8 |
| G2 | Shipped engine: rank one equals the older route; ranks 1 to 3 against fixed grids | MET |
| G3 | Shipped family tables, and broken copies that must fail | MET |
| G4 | 20 fits against an independent optimiser (prototype) | MET, largest gap 3.4e-4, limit 1e-3 |
| G4P | The same 20 through the package | MET, 3.4e-4 at 9 nodes, 5.1e-6 at 15 |
| G4B | Binomial ranks 1 to 3 and Poisson rank 3 against an independent optimiser | MET on the second run: 20, 19, 20 and 19 of 20 within 1e-3 (needs 18) |
| G5 | Change from 11 to 15 nodes (prototype) | MET, 1.2e-4 |
| G6 | Convergence check and refusals | MET, 93 checks |
| G7 | Restarts agree, or the fit says they do not | **NOT MET** |
| G7E | Same, with the engine's own start routine (added after G7) | **NOT MET**, 1 of 1,350 |
| G8 | All AGHQ test files | MET, 152 tests, 2,388 checks, none skipped |
| G9 | Binomial against fixed grids and `lme4::glmer` | MET, 5.7e-13 |
| G11 | No protected file changed | MET before the API patch, which Shinichi approved. The patch edits `R/aghq-poisson-unique.R`, `R/aghq-psi-profile.R`, `man/gllvmTMBcontrol.Rd` and one refusal message used by `confint()` |

- **Full test suite, after the change to seven starts:** 863 files, 37,281 checks passed;
  the same four files need git history and pass in the worktree.
- **Full test suite, first run:** all 862 test files pass. On Totoro 858 passed; the other
  four need git history, which that copy lacked, and passed in the real worktree
  (`dev/aghq-general/suite/`). The tests' own conditions skipped 932 checks in
  193 files, none of them AGHQ files.
- `R CMD check` on Totoro, without the test suite (run separately), vignettes or
  the PDF manual: 0 errors, 0 warnings, 1 note, both with and without the API
  patch. The note, about `tail()` in `.confint_named_kernel_psi_bootstrap`, comes
  from code already on `main`. The proposed help example was not run; it is
  marked `\donttest`.
- What G4B can and cannot show: it bounds the integration error and the distance
  to the optimum together. The distance alone was at most 0.0003. On 7 of 80
  datasets the reference search started at the true values stopped lower than the
  one started at the engine's answer, so there the engine's answer is confirmed
  as an optimum but not as the best one by an independent start.
- `dev/aghq-general/optimum-gate.csv` records the reference's own error for
  every dataset, measured on a finer grid.
- Reviews: a four-part review with refutation, a check of the fixes, an API
  review, a check of the API patch, and a final review of the statistics, the
  code and the claims.

## 5. Tests of the Tests

- Reverting each review fix made at least one test fail.
- Six deliberate faults in the engine each made the agreement tests fail.
- The ten API tests failed on the code without the patch.
- The sparse-data rule was tried on seven made-up cases, including one that
  favours Laplace.

## 6. Consistency Audit

- `git diff --name-only af71e2f33` against the protected paths: none touched.
- `rg -n 'refuse_nested_inference' R`: every interval function that would have
  returned Laplace-based numbers for these fits now refuses.
- `rg -n 'multimodal' R tests`: set in one place and read nowhere in the package.
- Gates that looked only one way: one found (G7) and fixed. Gates that tested a
  copy: G3 now tests the shipped code, and G4P and G4B cover what G1, G4 and G5
  show only for the prototype.

## 7. Roadmap Tick

N/A.

## 7a. GitHub Issue Ledger

No issue was opened, commented on or closed: nothing was approved for GitHub.
Related and open: calibrated intervals (itchyshin/gllvmTMB#1739) and the older
AGHQ gradient (itchyshin/gllvmTMB#1776). Worth filing: decision 5 above.

## 8. What Did Not Go Smoothly

- I went over a core limit. One script used about 250 Totoro cores for 3.5
  minutes; my limit was 30. Later scripts refuse to start unless threads are set.
- The first reference grid was checked at one easy point only, which caused the
  false alarm on K2. I then repeated the mistake: the first G4B run failed for
  Poisson with three factors on 20 of 20 datasets, because that reference was
  too coarse for large counts. A more precise reference, with the limit
  unchanged, gave 19 of 20. The one outside (0.0020) is a dataset where the
  reference's own error is about 0.002; measured on the finer grid, its gap is
  about 0.0001. The first run is kept in
  `dev/aghq-general/optimum-gate-first-run.csv`.
- The first engine was very slow at large variances. That was fixed before any
  comparison ran (commit 4d8343ebf); the timings were not saved.
- A gate that could not fail (G7) stood until the results looked too good.
- My first explanation of the poor correlation intervals was wrong in part, and
  a reviewer caught it.

## 9. Team Learning (per AGENTS.md Standing Review Roles)

- **Curie**: write each check so that it fails when every run fails. A row of
  exact zeros is a reason to look, not to celebrate.
- **Fisher**: check a reference at the fitted optimum as well as at the start.
- **Gauss**: moment gradients are cheap and good for the search, but measure
  convergence on the reported objective itself.
- **Boole and Emmy**: the numbers lined up with Laplace at once; the messages
  around them did not.
- **Rose**: record which version of the engine produced each result file.

## 10. Known Limitations And Next Actions

- **G7.** In 96 of 450 datasets at least one of three random restarts stopped
  below the fit, and the fit's `multimodal` field said FALSE. No restart did
  better. In a follow-up, 140 restarts ended worse, 139 of them with a unique SD
  at zero; all 140 reached the fit's answer after one move off zero, which the
  engine already does for its own starts. The field was replaced on
  22 December by `starts_agree`, which can also say "not known", and
  `check_gllvmTMB()` shows it. A new name does not meet this gate.
- **Missed optimum.** In 240 new sparse datasets with two factors, one fit was 0.385
  log-likelihood below a second optimum and reported convergence with
  `starts_agree = TRUE`. A wider retry alone did not help (`dev/aghq-general/retry/RESULTS.md`).
  With three random starts added, the fit reaches the better optimum. This lowers the
  risk and cannot remove it.
- **G7E**, added later: the engine's full start routine from random starts on all
  450 datasets. Not met, by 1 of 1,350 restarts. A unique SD had stopped just above
  the size at which the engine lifts it off zero. See
  `dev/aghq-general/pilot/fixed-engine/README.md`.
- AGHQ does not always help. With two trials and modest variances both
  methods are poor. In four binomial settings with 200 sites, AGHQ had less bias but
  more spread, and its covariance matrix was slightly further from the truth.
  Three of those four are among the 11 wins.
- `print()`, `summary()` and `gllvmTMB_diagnose()` do not mention starts that disagree.
  Only `check_gllvmTMB()` does, as information.
- It is slow. These times are for the engine with four starts; with seven, fits took about
  1.5 times as long. 5 to 118 times the processor time of Laplace with one or two
  factors, and 130 to 420 times with three. Three factors took a median of 31 to 65 minutes per fit with 200 sites and eight traits.
- Not covered: missing cells, repeated rows, weights, other links, other
  families, phylogenetic, spatial or kernel terms, mixed families, one-trial
  binary data. This work does NOT cover standard errors, intervals or model
  tests for these fits. Model comparison by AIC was not studied.
- Not run: other operating systems; a wider set of true values.

Draft register row, not applied:

> AGHQ-NEST-01 | Nested AGHQ for one ordinary latent block with free
> trait-specific variances: Poisson log ranks 2 to 3, binomial logit with at
> least two trials ranks 1 to 3 | `partial` | `test-aghq-nested.R`;
> `test-aghq-laplace-agreement.R` | Explicit node count of at least 9, complete
> unit-weight panels, trait minimum 3, 5 and 6 by rank. Fitted optima agree with
> independent integration. Recovery was compared with Laplace at one set of true
> values per setting, for one to three factors. No standard errors or intervals.
