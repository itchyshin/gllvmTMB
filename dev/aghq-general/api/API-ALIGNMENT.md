# Aligning the new AGHQ engine with Laplace

**Status: `api-alignment.patch` is ready and tested, but not applied. It needs
Shinichi's approval, because it changes files outside the approved list,
including one function (`aghq_psi_profile()`) in a file owned by the interval
study.**

Boole with Wickham, Emmy and Pat compared the new engine with Laplace and with
the three older AGHQ routes on 21 December 2026. Emmy wrote the patch, a fresh
reviewer checked it, and Curie wrote the agreement tests.

## What was already aligned

The fitted object has the same fields. `logLik`, `AIC`, `coef`, `predict`,
`fitted`, `residuals`, `simulate`, `extract_Sigma()`, the correlation,
communality and loading functions, and the ordination functions return the
same shape as for Laplace. No value left over from the Laplace start was found
in the estimates, scores or Hessian.

`tests/testthat/test-aghq-laplace-agreement.R` (151 checks, committed) shows
that the two methods agree on data-rich panels, that the Laplace error falls at
about one over the count, and that an independent integral sides with AGHQ at
small counts.

## What the patch changes

No estimate, default or choice of route changes. The reviewer compared six
fits before and after and found the numbers identical.

| Now | With the patch |
|---|---|
| `summary()` suggests `standard_errors()`, which then refuses | It says standard errors are not available and what to do instead |
| `gllvmTMB_diagnose()` says "Converged: FAIL" for a converged AGHQ fit | It reads the AGHQ convergence record and explains unique SDs at zero once |
| "engine = AGHQ (k = 9)" on every route | "AGHQ (k = 9, free unique variances)" or "(k = 9, loadings only, ridge tau = 2)" |
| Help covers rank-one Poisson only and says a ridge always applies | A table of the four routes, with families, ranks, ridge and node minimum |
| `fit$aghq` has different fields on each route | Twelve shared fields on every route, including `route` |
| No ridge is stored as `NA` on the new route and `Inf` elsewhere | `Inf` everywhere |
| `aghq = "auto"` on these models suggests `unique = FALSE` | It says to type `aghq = 9` |
| The missing-standard-errors warning repeats at every fit | Once per session, and it says the estimates can be used |
| The Laplace restart number is reported as the AGHQ start | It is empty, and the AGHQ start is shown |
| Refusals have a Poisson-only class | A general class comes first; the old one is kept |
| A refusal can read `predict(se.fit = TRUE)()` | `predict(se.fit = TRUE)` |
| `check_gllvmTMB()` shows four WARN rows for missing standard errors | INFO, "withheld", on both routes that have none |
| Nothing says that three factors are slow | The help says 2 to 7 minutes on panels of 25 to 80 sites. This needs a second figure before release: with 200 sites and eight traits the median was 31 to 65 minutes |

Two existing test files had to change: one pinned the old label, the other
compared a diagnostic table that now differs by design.

**Without the patch, a first-time user of the new route is told that a good fit
"did NOT converge" by `gllvmTMB_diagnose()`, because one unique SD at zero is
common. The patch should go in before anyone else uses the route.**

## Rehearsal, 22 December

In scratch copies, the branch merged with `main` (aeb816c19) without conflicts,
the patch applied, and seven AGHQ and message test files passed. After one fix
to the patch, 28 related files passed on the unmerged branch with the patch
(2,774 checks, none skipped). `devtools::document()` also rewrites three help
pages that are already out of date on `main`; the patch does not cause that.

A trial by a simulated first-time user found no wrong AGHQ numbers. A second
reviewer confirmed these gaps, which the patch does not close:

- Nothing says that AIC and log-likelihood should not be compared between a
  Laplace fit and an AGHQ fit.
- `print()` does not say when AGHQ was requested but not used. The warning
  appears once per session for each reason, so a second such fit is silent.
- `summary()` does not say how many unique variances are at zero.
- When a missing cell rules AGHQ out, the message does not say how many sites
  are affected.
- `aghq = TRUE` still gives a reason in developer terms ("Stage 1a"), although
  the advice under it is now right.

Two more concern Laplace fits on `main` as well: `gllvmTMB_diagnose()` prints
"FAIL" for a converged fit with a variance at zero, and `summary()` shows
correlations without the link residual while `extract_correlations()` includes
it, and does not say so.

## Choices left for Shinichi

1. **Ridge default.** Typing `aghq = 9` applies a loading ridge (tau = 2) for
   loadings-only models and for rank-one Poisson, but none on the new route.
   The team recommends documenting this now (the patch does) and choosing one
   default only after a study of the ridge.
2. **`aghq = "auto"`.** It never uses the new route. Letting it do so would
   change results for current users.
3. **`aghq = TRUE`.** It means `"auto"`. One proposal is to refuse it, which
   would break existing code.

## Not checked

Rank three in the agreement tests; the help example as run by `R CMD check`; how weakly a model with very few sites (fewer
than its parameters) is identified. The engine, like Laplace, fits those
without a warning.
