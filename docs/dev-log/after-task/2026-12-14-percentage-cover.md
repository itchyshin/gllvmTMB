# Percentage-cover family implementation

## 1. Goal

Fit recorded proportions with observations at zero and one and expose
analytic response diagnostics for the fitted cover distribution.

## 2. Implemented

Added `tab(delta)` and `zitab(delta)` for native TMB Laplace models.
The rounding cutoff maps the tails of a beta with shapes
`mu * phi` and `(1 - mu) * phi` to the endpoints. ZITAB adds a per-trait
extra-zero probability and scales the beta recording law by its
complement. Prediction uses the expected recorded cover. The simulator
and analytic CDF use the same atoms and beta interior.

## 3a. Decisions and Rejected Alternatives

Require explicit endpoint recoding and a fixed cutoff. The pinned
senlm simulator uses endpoint rounding and its likelihood groups
observations that fall within the tails. Requiring explicit recoding
keeps the recorded zeros visible to the analyst. TMB's beta CDF
derivatives initially disagreed with central differences at integer
shapes. The replacement continued fraction uses fixed counts across
the ordinary and high precision ranges. The cover precision ceiling
of 10,000 bounds the validated near-mean evaluation range.

## 4. Files Touched

- API and fitting: `NAMESPACE`, `R/tab-family.R`, `R/enum.R`,
  `R/gllvmTMB.R`, `R/fit-multi.R`, `src/gllvmTMB.cpp`,
  `src/gllvmTMB_tab.h`.
- Post-fit: `R/diagnose.R`, `R/laplace-accuracy.R`,
  `R/methods-gllvmTMB.R`, `R/predictive-diagnostics.R`.
- Verification: `tests/testthat/test-tab-family.R`,
  `tests/testthat/test-enum-runtime-ids.R`, and the source and protocol
  files under `dev/tab-cover/`. The capability generator is
  `dev/gapclose/build-capability-status.R`.
- Public docs: `NEWS.md`, `_pkgdown.yml`, `man/tab.Rd`,
  `man/predictive_check.Rd`, `man/residuals.gllvmTMB_multi.Rd`, and
  `vignettes/articles/percentage-cover.Rmd`.
- Design and closeout: `docs/design/03-likelihoods.md`,
  `docs/design/35-validation-debt-register.md`, the generated
  `docs/design/capability-status.md`, this report and the
  percentage-cover check-log shard.

## 5. Checks Run

See the [check log](../check-log.d/2026-12-14-percentage-cover.md) for
commands and denominators. The numerical pilot, focused residual
regressions, Linux build, Totoro recovery gates and article render
passed. The first full local package check stopped on an unavailable
suggested dependency. The local rerun is in the acceptance ledger.

## 6. Tests of the Tests

The numerical test rejected TMB's beta-CDF derivative at grid
points where the probability values alone agreed. The fixture with a
recorded value between zero and the cutoff must fail at input
validation. The endpoint likelihood comparison includes both atoms,
so a continuous beta density alone cannot pass. The article stops
on a discrepancy between long and wide fits.

## 7a. Issue Ledger

No cover issue was created or updated. The open-PR sweep found a
separate ordered-beta parity PR, #2079. It has its own observation
model and lane.

## 8. Consistency Audit

The likelihood, simulation, prediction, and diagnostic contracts
match the stated observation law. The public help lists the native
Laplace scope and notes the fitted-row simulation scope. The article
uses `trait = "trait"` in all long calls and the `traits()` formula in
wide calls. The shared help topic has aliases for both exported
families and is in the pkgdown index. The validation register carries
FAM-COVER-TAB and FAM-COVER-ZITAB at partial. The existing formula
grammar and examples required no signature cascade. Roadmap tick
is N/A.

## 9. What Did Not Go Smoothly

Ordinary TMB CDF values did not expose the derivative error. The
first Totoro source transfer included macOS metadata sidecars. A
metadata-free archive fixed that build. The local full check
needed `psych` in its isolated check library. The repository's error
message and capability ledger tests caught omissions that the focused
fits could not detect. The full check was moved outside the source
tree to prevent a baseline temporal fixture from detecting the source
root at the wrong directory depth.

## 10. Known Residuals

Response predictions and diagnostics use fitted random effects where
present. Interval calibration, alternative estimators, and prediction
standard errors are outside the validated scope. Fitted-row
simulations use the recorded response law. Weak separation can make
the extra-zero probability highly variable even when total zero
frequency is estimated precisely. Three-OS GitHub CI remains a
publication gate.

## 11. Team Learning

Noether matched the model components and found the high-precision
continued-fraction limit and a missing argument in the mixed
binomial diagnostic. Pat produced the paired long and wide example
and showed the consequence of omitting moisture. Rose checked
exports and reader-facing scope and caught the newdata simulation
fallback, stale diagnostics family list, and malformed design math.
The follow-up fixes cover those findings.

## 12. Cross-Product Coverage

The gllvmTMB validation does NOT cover the Julia engine, AGHQ, VA,
MSPL, or interval inference. The Julia twin and drmTMB
were checked for reusable post-fit work during planning. No package
or shared contract was edited in either sibling.
