## Arc O5 (issue #1242, vault D-210): latent-rank ("number of factors")
## selection by information criterion. Companion to the likelihood-ratio
## machinery in R/chibar.R and the `test =` extension of
## anova.gllvmTMB_multi() in R/aghq-report.R.
##
## Oracle: GLLVM.jl `src/model_selection.jl` (`select_lv()`, `LVSelection`).
## `select_lv()` there sweeps K = 1:Kmax through `fit_gllvm(Y; family, K =
## k, kwargs...)` because GLLVM.jl's fitter takes K as a plain keyword
## argument. gllvmTMB's fitter instead takes a FORMULA whose `latent(...)`
## covstruct term carries `d = <rank>` as one of its own arguments -- there
## is no separate top-level "rank" argument to vary. This file's
## `select_lv()` therefore differs from the oracle in exactly one respect:
## it locates the single `latent(...)` call inside the user's formula and
## rewrites its `d` argument for each sweep value, rather than passing a
## keyword through to the fitter. Everything downstream (guard against a
## single failing K, read the criteria off the fits via the SAME
## logLik()/AIC()/BIC() path a single fit would use, tidy-table print with
## the chosen row marked) follows the oracle's shape directly.

## Walk a formula's call tree and count `latent(...)` calls.
.select_lv_count_latent <- function(expr) {
  if (!is.call(expr)) {
    return(0L)
  }
  n <- if (identical(deparse(expr[[1L]]), "latent")) 1L else 0L
  for (i in seq_along(expr)) {
    n <- n + .select_lv_count_latent(expr[[i]])
  }
  n
}

.gllvmTMB_scan_auto_d <- function(formula) {
  sources <- c("phylo_latent", "spatial_latent", "kernel_latent", "animal_latent")
  keywords <- c("latent", sources, "phylo", "phylo_rr", "spatial", "temporal_latent", "rr")
  latent_auto <- 0L
  total_latent <- 0L
  other_auto <- character()
  invalid_latent_d <- character()
  source_latent_found <- character()
  temporal_found <- FALSE

  walk <- function(term) {
    if (!is.call(term)) return(invisible(NULL))
    head <- term[[1L]]
    name <- if (is.symbol(head)) as.character(head) else ""
    if (name %in% c("temporal_indep", "temporal_dep", "temporal_latent")) temporal_found <<- TRUE
    if (name %in% sources) source_latent_found <<- c(source_latent_found, name)
    if (identical(name, "latent")) total_latent <<- total_latent + 1L
    if (name %in% keywords) {
      rank <- term[["d"]]
      if (is.null(rank)) {
        signature <- get0(if (name == "rr") "latent" else name, mode = "function")
        if (!is.null(signature)) {
          matched <- tryCatch(match.call(signature, term), error = function(e) NULL)
          rank <- matched[["d"]]
        }
      }
      if (!is.null(rank)) {
        value <- tryCatch(eval(rank, environment(formula)), error = function(e) rank)
        if (identical(value, "auto")) {
          if (name == "latent") latent_auto <<- latent_auto + 1L else other_auto <<- c(other_auto, name)
        } else if (name == "latent" && !is.null(value) &&
                   !isTRUE(is.numeric(value) && length(value) == 1L && is.finite(value) &&
                           value >= 1L && value <= .Machine$integer.max && value == round(value))) {
          invalid_latent_d <<- c(invalid_latent_d, format(value))
        }
      }
    }
    # Skip the call head and missing arguments such as an empty subscript.
    for (idx in seq_along(term)[-1L]) {
      if (!identical(term[[idx]], quote(expr = ))) walk(term[[idx]])
    }
    invisible(NULL)
  }
  walk(formula)
  list(latent_auto = latent_auto, total_latent = total_latent, other_auto = other_auto,
       invalid_latent_d = invalid_latent_d, source_latent_found = source_latent_found,
       temporal_found = temporal_found)
}

## Return a copy of `formula` with the (single) `latent(...)` call's `d`
## argument set to `k` (added if absent, replaced if present -- both are
## ordinary call-object `$<-` semantics). Assumes exactly one `latent(...)`
## call is present; callers must verify that with
## `.select_lv_count_latent()` first.
.select_lv_set_d <- function(formula, k) {
  walk <- function(expr) {
    if (!is.call(expr)) {
      return(expr)
    }
    if (identical(deparse(expr[[1L]]), "latent")) {
      if (is.null(expr[["d"]])) {
        expr <- tryCatch(match.call(latent, expr), error = function(e) expr)
      }
      expr$d <- k
      return(expr)
    }
    for (i in seq_along(expr)) {
      expr[[i]] <- walk(expr[[i]])
    }
    expr
  }
  walk(formula)
}

## AICc: AIC + 2*npar*(npar+1) / (nobs - npar - 1). Undefined (NA) when the
## small-sample correction's denominator is not positive.
.select_lv_aicc <- function(aic, npar, nobs) {
  denom <- nobs - npar - 1
  ifelse(is.finite(denom) & denom > 0, aic + (2 * npar * (npar + 1)) / denom, NA_real_)
}

## Each rank decides separately whether quadrature can serve it, so one sweep
## can mix AGHQ and Laplace fits, or fits with different nodes or ridges.
## AIC() and BIC() warn about that and anova() refuses; a sweep refuses too,
## because it would otherwise return one rank as the choice.
## `engines` holds the .aghq_engine_label() of the compared ranks, named by
## rank; `penalised` says which log-likelihoods are not at their maximum.
.select_lv_check_one_method <- function(fits, engines, penalised, use_bic_sites,
                                        call = parent.frame()) {
  if (length(unique(engines)) < 2L) {
    return(invisible(NULL))
  }
  ## The lowest ranks that share a method can still be compared, unless a
  ## ridge on them would stop `bic_sites` next.
  n_first <- rle(unname(engines))$lengths[1L]
  first <- names(engines)[seq_len(n_first)]
  shared <- n_first > 1L && !(use_bic_sites && any(penalised[seq_len(n_first)]))
  cli::cli_abort(c(
    "{.fn select_lv}, which {.code latent(d = \"auto\")} also uses, did not choose a rank, because the ranks were fitted by different integration methods. Their log-likelihoods and information criteria are not comparable.",
    .select_lv_method_list(engines),
    .select_lv_method_reason(fits),
    if (shared) c(">" = "Ranks {first} share a method. To compare only those, call {.fn select_lv} with {.code d_max = {first[n_first]}} and set the {.arg criterion} you want: {.fn select_lv} uses {.val bic} by default, {.code latent(d = \"auto\")} uses {.val bic_sites}. This says nothing about higher ranks."),
    if (shared && any(penalised[seq_len(n_first)])) c("!" = "Ranks {first} were fitted with a penalty, so their criteria are not computed at the maximum of the likelihood."),
    .select_lv_method_advice(engines)
  ), class = "gllvmTMB_select_lv_mixed_engine", call = call)
}

## A penalised fit has no unit count because its log-likelihood is not at its
## maximum (`at_maximum` in logLik()). Say that, not that the data are at fault.
.select_lv_check_bic_sites_penalty <- function(fits, engines, penalised,
                                               call = parent.frame()) {
  if (!any(penalised)) {
    return(invisible(NULL))
  }
  cli::cli_abort(c(
    "{.code criterion = \"bic_sites\"}, the default of {.code latent(d = \"auto\")}, is not defined for these fits, because they were fitted with a penalty (a loading ridge or a prior).",
    .select_lv_method_list(engines[penalised]),
    "i" = "The log-likelihood of a penalised fit is not at its maximum, and BIC needs the maximum. The other criteria have the same problem; {.fn select_lv} computes them with a warning.",
    .select_lv_method_reason(fits),
    if (!any(grepl("ridge tau", engines, fixed = TRUE))) c(">" = "You can leave out the ridge or prior that you set."),
    .select_lv_method_advice(engines)
  ), class = "gllvmTMB_select_lv_bic_sites_penalised", call = call)
}

.select_lv_method_list <- function(engines) {
  stats::setNames(sprintf("d = %s: %s", names(engines), engines), rep("*", length(engines)))
}

.select_lv_method_reason <- function(fits) {
  if (any(vapply(fits, function(f) isTRUE(f$laplace_auto_refit$triggered), logical(1L)))) {
    c("i" = "By default, a rank from 1 to 3 is refitted by quadrature with a loading ridge when its Laplace log-likelihood is clearly above the quadrature value. Other ranks stay Laplace fits.")
  }
}

.select_lv_method_advice <- function(engines) {
  c(
    ">" = "You can fit one rank that you choose yourself, for example {.code latent(..., d = 2)}. No criterion then compares the ranks.",
    if (any(grepl("ridge tau", engines, fixed = TRUE))) {
      c(">" = "You can ask for quadrature without a ridge at every rank: {.code control = gllvmTMBcontrol(aghq = 9, aghq_ridge = Inf)}. It is slow and can fail to converge, above all from rank 3, so call {.fn select_lv} with a small {.arg d_max} and check that every rank converged. A rank that quadrature cannot fit is still a Laplace fit.")
    },
    if (any(engines != "Laplace")) {
      c("!" = "{.code gllvmTMBcontrol(aghq = FALSE)} makes every rank a Laplace fit, but with binary responses the Laplace loadings can become extremely large. Check {.fn getLoadings} before you use such a fit.")
    },
    "i" = "None of these choices has been shown to find the true rank."
  )
}

.select_lv_observed_units <- function(fit) {
  unit_ids <- fit$tmb_data$site_id
  mask <- fit$tmb_data$is_y_observed
  if (is.null(unit_ids) || length(unit_ids) != length(mask) || anyNA(mask) || !all(mask %in% 0:1)) {
    return(NA_integer_)
  }
  observed <- unit_ids[mask == 1L]
  if (!length(observed) || anyNA(observed) || any(observed < 0L)) return(NA_integer_)
  length(unique(observed))
}

## Resolve one family constructor (mirrors the string shortcut in fit-multi.R).
.select_lv_resolve_family <- function(f) {
  if (is.character(f) && length(f) == 1L) {
    f <- switch(
      f,
      delta_lognormal = delta_lognormal(),
      delta_gamma = delta_gamma(),
      f
    )
  }
  if (!inherits(f, "family")) {
    f <- f()
  }
  f
}

## Binomial / beta-binomial rows treat `weights` as trial counts, not as
## lme4-style likelihood multipliers (fit-multi.R weights_i construction).
.select_lv_family_uses_likelihood_weights <- function(f) {
  f <- .select_lv_resolve_family(f)
  !identical(f$family, "binomial") && !identical(f$family, "betabinomial")
}

## Same weighted-objective gate as logLik()/AIC()/anova(), evaluated on the
## forwarded `weights =` argument before any sweep fit is attempted.
.select_lv_likelihood_weights_would_be_active <- function(weights, dots, data) {
  if (is.null(weights)) {
    return(FALSE)
  }
  n_obs <- nrow(data)
  if (!is.numeric(weights) || length(weights) != n_obs) {
    return(FALSE)
  }
  weights_i <- as.numeric(weights)
  if (!any(abs(weights_i - 1) > sqrt(.Machine$double.eps))) {
    return(FALSE)
  }
  fam <- dots$family %||% gaussian()
  if (is.list(fam) && !inherits(fam, "family")) {
    fam_var <- attr(fam, "family_var") %||% "family"
    if (!fam_var %in% names(data)) {
      return(TRUE)
    }
    fam_levels <- if (is.factor(data[[fam_var]])) {
      levels(data[[fam_var]])
    } else {
      sort(unique(as.character(data[[fam_var]])))
    }
    if (length(fam_levels) != length(fam)) {
      return(TRUE)
    }
    fam <- .align_mixed_family_list(fam, fam_levels, fam_var)
    fam_idx <- match(as.character(data[[fam_var]]), fam_levels)
    uses_lw <- vapply(fam[fam_idx], .select_lv_family_uses_likelihood_weights, logical(1L))
  } else {
    uses_lw <- rep(.select_lv_family_uses_likelihood_weights(fam), n_obs)
  }
  any(uses_lw & abs(weights_i - 1) > sqrt(.Machine$double.eps))
}

#' Select latent-variable ranks
#'
#' @description
#' Fits the same model at latent rank (number of ordination axes) `d = 1,
#' ..., d_max` by sweeping the `d` argument of the formula's single ordinary
#' `latent(...)` covstruct term, and reports AIC, BIC, and AICc for each. The
#' fit at the `criterion`-minimising rank is reported as `selected_d`.
#' To compare ranks across several covariance sources, supply `ranks`
#' and an explicit `criterion`. This workflow returns `selected_ranks`.
#' Structured rank selection is experimental. It compares candidates for
#' specific response families under a common likelihood or held-out
#' predictive score, as described below. The scores measure relative model
#' support on the candidate grid. Recovery of the generating rank and
#' post-selection interval coverage remain unverified for structured models.
#'
#' `select_lv()` is a **model-selection tool**, not a
#' hypothesis test: it says nothing about statistical significance and
#' carries no interval on the chosen `d`. For a likelihood-ratio test of one
#' additional latent dimension (with the appropriate boundary correction, and
#' an explicit refusal when that correction is not justified), see
#' [anova.gllvmTMB_multi()].
#'
#' @param formula For `d_max`, a gllvmTMB model formula containing **exactly one**
#'   ordinary `latent(...)` term (the between-unit reduced-rank ordination;
#'   `latent(0 + trait | unit, ...)`). Any `d = ` argument already present in
#'   that term is overwritten for each swept value; write it without `d =`,
#'   or with any placeholder value, since it will be replaced. Structured
#'   source-specific terms (`phylo_latent()`, `spatial_latent()`,
#'   `kernel_latent()`, `animal_latent()`) are not swept and are rejected if
#'   present, because their own `d` is a different rank than the one this
#'   workflow selects. For `ranks`, specify the ordinary `latent()`,
#'   `phylo_latent()`, or named `kernel_latent()` terms you want to vary.
#'   Use a wide `traits()` formula for uncensored families and a long
#'   `cbind(y, censored)` formula with `censored_poisson()`.
#' @param data A data frame, as passed to [gllvmTMB()].
#' @param ... Further arguments forwarded to [gllvmTMB()] for every fit in
#'   the sweep (`trait =`, `unit =`, `family =`, `control =`, etc.). Must not
#'   include `REML = TRUE` or non-unit likelihood `weights =` (see Details).
#'   In a named Gaussian `blocked_cv` grid, `gaussian_restarts = TRUE`
#'   enables a bounded restart policy for two positive-rank fixed kernel
#'   terms with trait-specific variances, trait intercepts, one row per
#'   shared group and fixed observation SD. Use default optimizer controls.
#'   The result includes `restart_attempts` with fold labels, optimizer
#'   budgets and fit diagnostics.
#'   The print method ignores these arguments.
#' @param d_max Single positive integer: the largest rank to try. Fitting is
#'   only identifiable up to the number of traits `p` (a `p`-row loading
#'   matrix cannot have rank greater than `p`); `d_max` greater than `p` is
#'   rejected before any fitting is attempted, naming `p`.
#' @param criterion With `d_max`, choose `"aic"`, `"bic"` (default),
#'   `"aicc"`, or `"bic_sites"`. The last option uses the number of units
#'   with observed responses in the BIC penalty. The sweep minimizes the
#'   criterion among converged fits with an available score and no
#'   confirmed non-positive-definite Hessian. A Hessian that is
#'   indefinite only within numerical precision is not confirmed
#'   non-positive-definite.
#'   With `ranks`, explicitly choose `"aic"`, `"bic"` (observed response
#'   cells), `"bic_sites"` (observed units or supplied site groups for crossed kernels), or `"blocked_cv"` (joint
#'   held-out log score for Gaussian, one-part lognormal, Poisson,
#'   right-censored or zero-truncated Poisson, NB1, NB2, Gamma, Beta,
#'   Bernoulli, grouped binomial or beta-binomial, ordinal probit or logit,
#'   Student-t, or the mixed response families described below).
#' @param ranks List of integer rank vectors. An unnamed list supplies one
#'   entry per rank-bearing term in formula order. A scalar supplies one candidate.
#'   A named list can target a subset. Use `tip` for ordinary
#'   `latent()`, `phy` for `phylo_latent()`, and the term's `name` for
#'   `kernel_latent()`. Omitted terms keep their specified ranks. Each
#'   term using `d = "auto"` needs a candidate vector. Where supported,
#'   rank zero retains a diagonal trait covariance for a term with `unique = TRUE`.
#' @param gaussian_restarts Enable bounded training-only restarts for
#'   supported two-kernel Gaussian blocked-CV rank comparisons.
#' @param count_restarts Enable bounded training-only restarts for supported
#'   masked, repeated NB1 and zero-inflated NB2 blocked-CV rank comparisons.
#'   For NB1, the restart applies to the joint rank-one candidate on two
#'   named kernels. For zero-inflated NB2, use a rank-one relationship
#'   kernel and a rank-zero ordinary group effect on the same grouping.
#'   Inspect the restart attempts alongside the fold scores. An ineligible
#'   required fold withholds the selected fit.
#' @param delta_restarts Enable one bounded training-only restart for masked
#'   delta Gamma blocked-CV rank comparisons. Off by default. The restart
#'   applies to the rank-one phylogenetic, rank-zero ordinary candidate (the
#'   `phy = 1`, `tip = 0` cell), which the default fit can leave short of its
#'   optimum. Use `phylo_latent()` and `latent()` terms with trait-specific
#'   diagonals, at least one missing response cell, trait intercepts, and
#'   candidate ranks zero or one. In each training fold the native fit
#'   competes with two fits started from the rank (0, 0) and rank (0, 1)
#'   training fits. The attempt with the highest eligible training likelihood
#'   is kept, and a later attempt must improve it by more than `1e-8`. Every
#'   attempt is listed in `restart_attempts`. The full-data refit is not
#'   restarted. Where the restart does not improve the native fit, the scores
#'   are unchanged. An ineligible required fold withholds the selected fit.
#'   The restarts use `nlminb`, so a `control` that sets another optimizer is
#'   refused. The option cannot be combined with `count_restarts`,
#'   `nb1_restarts` or `gaussian_restarts`.
#' @param nb1_restarts Enable training-only optimizer restarts for log-link NB1
#'   blocked CV with missing response cells and two named fixed kernel terms at
#'   the same repeated unit. Include an explicit `1 +` for trait intercepts.
#'   Use ranks zero or one and trait-specific variances. Only rank (1, 1)
#'   uses restarts, recorded in `restart_attempts`. For each fold and refit,
#'   the native, two PCA starts and one optional variance retry share the
#'   `nlminb` iteration and evaluation budgets.
#' @param max_candidates Maximum candidate grid size. Positional searches default
#'   to 100 candidates.
#' @param tie_atol Absolute score tolerance for ties with `ranks`. Ties
#'   favor the lower total rank, then the ranks in model term order.
#' @param site_groups For crossed kernels with `criterion = "bic_sites"`, one
#'   site label per input row. The BIC sample size counts distinct labels among
#'   rows with at least one measured response.
#' @param folds One fold label per input row for structured
#'   `"blocked_cv"`. Use identical group assignments for all candidates.
#'   With lognormal, zero-inflated counts, right-censored or
#'   zero-truncated Poisson, NB1, NB2, Gamma,
#'   Beta, Bernoulli, grouped binomial or beta-binomial, Student-t, ordinal, and mixed
#'   responses, all rows of each unit group must share a fold label.
#'
#' @details
#' # Caution: rank selection for count data
#' In simulations recorded in December 2026 with gllvmTMB 0.9.3 (commit
#' `95afecf75`), `d_max` sweeps with `criterion = "bic"` often missed the
#' true rank for counts. The data had 8 traits and a true rank of 1 to 3,
#' with 100 simulated datasets per setting. Rates below are pooled over the
#' settings with 150 sites. "Default" is `latent(..., unique = TRUE)`.
#'
#' | Family, 150 sites | Default | `unique = FALSE` |
#' |---|---|---|
#' | Poisson | 0.70 right, 0.05 too high | 0.52 right, 0.44 too high |
#' | Poisson with trait SD 0.5 | 0.70 right | 0.12 right, 0.88 too high |
#' | NB2 | 0.24 right, 0.26 no eligible rank | 0.52 right, 0.13 stopped at 8 GB of memory |
#' | Gaussian, for comparison | 0.89 right | 0.94 right |
#'
#' Rates depended strongly on the setting. With the default, the share right
#' across 12 settings ranged from 0.12 to 1.00 for Poisson, 0.04 to 0.55
#' for NB2 and 0.38 to 1.00 for Gaussian responses. Neither choice of
#' `unique` was better for all count data. Ranks 0 and 4, more traits or
#' sites, missing data and phylogenetic or spatial terms were not studied.
#'
#' The simulations ran before the sweep began to stop when eligible ranks
#' were fitted by different methods (see below). That stop would have
#' applied to 377 of 1,200 Poisson `unique = FALSE` sweeps at 150 sites, so
#' the `unique = FALSE` Poisson rates do not describe what later code returns.
#'
#' # Scope
#' The `d_max` sweep uses ordinary maximum likelihood and rejects
#' `REML = TRUE`. When a selection is possible, the sweep warns about
#' failed fits and retains their rows. Criteria appear as `NA` where the
#' fit or likelihood is unavailable. A nonconverged fit or one with a
#' confirmed non-positive-definite Hessian can retain computed scores
#' but is ineligible. A Hessian whose smallest eigenvalue is negative
#' only within numerical precision is not treated as confirmed
#' non-positive-definite. If standard errors were disabled, Hessian status
#' is `NA` and eligibility depends on the other checks. The sweep errors
#' when no fit is eligible or all eligible scores are unavailable.
#' The warning about excluded fits says when an excluded rank had a lower
#' score than the selected rank.
#'
#' The Hessian flag can be unstable. When a trait-specific standard
#' deviation is estimated close to zero, the likelihood is nearly flat in
#' that direction, and rounding, the order of the rows or the computer can
#' decide the flag. The tolerance above removes some of these changes, not
#' necessarily all, so the chosen rank, or whether any rank is eligible,
#' can still change. Check `table$pd_hessian` and `table$converged` before
#' relying on the choice.
#'
#' `pd_hessian = TRUE` does not mean that the standard errors are usable. A
#' rank shown as `TRUE`, including the selected one, can have TMB's
#' `pdHess = FALSE` and non-finite standard errors, and `select_lv()` does not
#' warn about this. Before reporting standard errors or intervals from
#' `selected_fit`, check `selected_fit$sd_report$pdHess` and that
#' `sqrt(diag(selected_fit$sd_report$cov.fixed))` is finite.
#'
#' With `ranks`, a common grouping column can be inferred from the formula.
#' Supply `unit` through `...` when the formula does not determine one.
#' Supported structured information criteria use unweighted TMB Laplace
#' likelihoods for Gaussian identity, Poisson log, zero-inflated Poisson log,
#' zero-inflated NB2 log, zero-inflated binomial logit, right-censored Poisson log,
#' zero-truncated Poisson log, zero-truncated NB2 log, Bernoulli and
#' multi-trial binomial with logit, probit or complementary log-log links,
#' multi-trial beta-binomial logit, NB1 log, NB2 log, Gamma log, Beta logit,
#' one-part lognormal log, shared-predictor delta lognormal and delta Gamma,
#' Tweedie log, Student-t identity, and ordinal logit
#' or probit responses. For ordinal responses, supply consecutive codes
#' starting at one or ordered factors with every declared level observed.
#' Use NA for unmeasured cells. A held category outside the training
#' category map leaves that fold without a score.
#' Replicate measurements within units to estimate the trait-specific
#' diagonals. The first finite cutpoint is fixed at zero for each trait.
#' For Student-t, `student()` estimates one degree of freedom and one
#' response scale per trait. Supply a finite degree of freedom greater
#' than one with `student(df = ...)` to fix it across traits.
#' Estimated degrees of freedom at or above the native Gaussian-limit
#' diagnostic threshold make the candidate ineligible. The selector
#' checks the conditional mode and signed Hessian for Student-t fits.
#' Every Poisson, NB1, or NB2 trait must have at least one observed positive
#' count. For `zi_poisson()`, use `NA` for unmeasured responses and retain
#' at least one observed zero and one observed positive count per trait.
#' The count predictor carries the ranks. Each trait has one structural-zero
#' intercept. The selector checks the observed conditional curvature
#' standardized by the Gaussian prior.
#' Zero-inflated Poisson supports information criteria and whole-group
#' blocked CV. For blocked CV, use trait intercepts and the same unit
#' grouping for the phylogenetic and nonphylogenetic sources.
#' Each training fold needs at least two observed units, with zeros and
#' positive counts for each trait. With missing counts, the fold table
#' reports measured training and held cells and groups. The joint and
#' training likelihoods use the training fit's count parameters and
#' structural-zero logits. The
#' selector requires finite nonpositive held scores for every fold
#' and candidate.
#' The same information criteria and whole-group blocked workflow apply
#' to `zi_nbinom2()` counts. Use `NA` for unmeasured counts.
#' Each training fit also estimates
#' one NB2 size per trait and uses those sizes to score the held block.
#' A size at or below `1e-6` or at or above `1e4` makes the fit ineligible.
#' For `zi_binomial()`, supply successes and
#' failures in `cbind(successes, failures)` for each trait in `traits()`.
#' A missing success or failure omits both counts for that cell.
#' Every trait needs a measured zero, a positive count and a cell with at least
#' two trials. For whole-group blocked CV each training fold needs
#' the same trait support. The training and joint likelihoods use their
#' respective cell trial counts and the fold's training parameter estimates.
#' With missing cells, the fold table reports measured counts, groups,
#' successes and trials.
#' For information criteria, zero-truncated Poisson and NB2 require
#' positive integer counts and at least one observed count above one per trait
#' to distinguish the zero-rate limit. A zero or nonfinite underlying rate
#' at an observed cell fails the fit diagnostic. Zero-truncated Poisson
#' estimates no separate dispersion. Zero-truncated NB2 estimates one finite
#' positive size per trait. Sizes of at most `1e-6` flag the heavy-tail
#' boundary. Sizes of at least `1e4` flag the zero-truncated Poisson limit.
#' Eligible zero-truncated NB2 fits pass outer and conditional gradient
#' checks. With random effects, the signed conditional Hessian in native
#' TMB coordinates must be positive-definite.
#' For right-censored Poisson, supply long-format `cbind(y, censored)` with
#' a trait column (set `trait` for a custom name). Use `censored = 0` for an
#' exact nonnegative integer count, including zero. Use `censored = 1` and
#' a known positive integer limit `y` to record the event `Y >= y`.
#' For information criteria, each trait needs an exact count and a positive
#' count or censoring limit. If either response column is missing in a row,
#' both `miss_control(response = "drop")`
#' and `miss_control(response = "include")` exclude that observation from
#' its likelihood and BIC count. Censored Poisson estimates no separate dispersion.
#' For Bernoulli responses, supply plain columns of zero and one or logical
#' values with `binomial()`. Each trait needs both outcomes among the
#' observed cells. Binomial candidates must pass the prevalence, loading
#' and fitted-probability saturation screen. Write grouped binomial and
#' beta-binomial responses as `traits(cbind(successes, failures), ...)`
#' with at least two trials per observed cell. Beta-binomial candidates
#' must estimate one finite positive precision per trait. A precision
#' of at least `1e4` flags the binomial limit and excludes the candidate
#' from selection.
#' Probit and complementary log-log rank comparisons use the same
#' measured-cell convention for information criteria and blocked CV.
#' Use replicated measurements within units when estimating
#' trait-specific unit variances for single-trial responses.
#' NB1 uses variance `mu * (1 + phi)` and estimates one dispersion
#' `phi` per trait. Each fitted dispersion must be finite and positive.
#' A dispersion of at most `1e-6` flags the Poisson limit. A dispersion
#' of at least `1e4` flags the heavy-tail boundary. Both diagnostics
#' exclude a candidate from selection while retaining its scores.
#' Observed Gamma responses must
#' be finite and positive. Gamma candidates are ineligible if a fitted
#' trait shape is at most `1e-6` or at least `1e5`. Observed Beta responses
#' must be finite and strictly between zero and one. A Beta candidate is
#' ineligible if any fitted trait precision is missing, nonfinite, or at
#' most `1e-6`. Observed lognormal responses must be finite and positive.
#' Lognormal candidates must estimate and report one finite positive
#' shared residual SD on the log scale. Their likelihood includes the
#' transformation from the log scale to the observed response scale.
#' For mixed responses, supply a `family` list named by all response
#' columns in `traits()`. Choose at least two families from Gaussian
#' identity, Poisson log, Exponential log and Bernoulli logit. Pair Gamma
#' log with Gaussian identity, Poisson log, or both. The model estimates
#' a separate shape for each Gamma trait. Pair NB2 log with Gaussian identity
#' or Poisson log, or use all three together. Gaussian identity can also
#' be combined with Gamma log and NB2 log, with optional Bernoulli logit traits. Each NB2 trait estimates a
#' separate size. With the default optimizer, a blocked training fit that reports singular convergence
#' can retry with BFGS from that fold's fitted parameters if the original
#' gradient and curvature checks pass.
#' The retry also has to pass the diagnostics and match or improve the
#' training likelihood within numerical tolerance. Use
#' [exponential()] for finite positive measured amounts
#' with a log mean and shape fixed at one. A Bernoulli trait uses
#' `binomial(link = "logit")`
#' on a scalar zero-or-one response column. The fitter uses one trial
#' per measured binary response. If you set
#' the list's `family_var` attribute, use `"trait"`. Mixed selection uses
#' trait intercepts, a fixed phylogenetic kernel in `phylo_latent(vcv = ...)`,
#' and `latent()` at the same grouping column.
#' Set `cluster` to that column. When the model includes Gaussian
#' traits, repeat observations of a Gaussian trait within at least one
#' unit to identify the shared Gaussian residual SD. Each Poisson or NB2
#' trait needs at least one observed positive count.
#' A candidate is eligible for information-criterion selection
#' given a comparable likelihood and observation count, optimizer convergence,
#' and passing family diagnostics where
#' applicable. A positive-definite Hessian is not required. The table
#' keeps available scores even when convergence or family diagnostics
#' fail. Use `status` to determine eligibility and `message` for available
#' diagnostic details.
#'
#' Gaussian blocked CV with one row per unit uses trait intercepts and a
#' positive fixed `known_sigma_eps`. Use either a fixed phylogenetic
#' kernel with ordinary latent effects or two `kernel_latent()` terms
#' with distinct names and fixed matrices supplied through `K`. For two
#' named kernels on a shared grouping column, set `unit` and `cluster` to
#' that column. For crossed named kernels, use a separate `unit` column
#' identifying each observed group pair, omit `cluster`, and compare ranks
#' zero and one with `unique = TRUE` on the latent terms. A named
#' `kernel_indep()` can hold one source at rank zero. Crossed Gaussian
#' comparisons support AIC, measured-cell BIC and blocked CV. For blocked
#' CV, hold out whole groups of one source and retain measured training
#' responses in the companion groups used by the held rows.
#' Keep the default `rho = 1` in both terms. A candidate rank of zero retains
#' that source's trait-specific diagonal.
#' With two named kernels sharing the same grouping column, repeated rows
#' can share both latent effects and retain a separate observation SD.
#' Compare ranks zero and one, keep `unique = TRUE` on both sources, and
#' assign each group to one fold. Omit `known_sigma_eps` to estimate a common
#' observation SD when the training cells distinguish it from the source
#' trait variances.
#' Each fold fits the training groups and scores the joint Gaussian
#' density of the measured held responses conditional on the measured
#' training responses. Use `NA` for unmeasured responses.
#'
#' Lognormal blocked CV uses phylogenetic and ordinary latent effects
#' with a fixed phylogenetic kernel and trait intercepts. Set `cluster`
#' to the unit grouping column. It holds out entire groups, including any
#' repeated measurements, and estimates a shared log-scale residual SD
#' from training groups. The held log score is joint on the original
#' response scale and includes the log transformation's Jacobian.
#' Each training fit must converge and each fold must return a finite
#' score. Evidence for the lognormal score is limited to this two-source
#' structure. Predictive calibration remains unverified.
#' Shared-predictor delta lognormal and delta Gamma use repeated measurements
#' within units, trait intercepts and both covariance sources. Use `NA` for
#' unmeasured amounts. Measured zeros still contribute to the likelihood.
#' Assign each unit to one fold for blocked CV and set `cluster` to the
#' unit column. Each training response needs measured zeros and at least
#' two distinct positive amounts. The fold table reports measured counts
#' and groups. Both likelihoods in the held score use the training
#' parameters and the original amount scale.
#' For Tweedie log models, use repeated measurements within units and
#' `NA` for unmeasured amounts. Each measured zero contributes its
#' probability mass. Each training response for blocked CV needs at
#' least two distinct positive amounts. Set `cluster` to the unit
#' column. Use `tweedie(p = 1.5)` for fixed power or `tweedie()` to
#' estimate a power per response in each training fit.
#' For crossed Poisson log models, use distinct, fixed named kernels,
#' trait intercepts, and ranks zero or one with trait-specific source
#' variances. Use a separate measurement unit and omit the observation SD.
#' Blocked CV holds out complete groups of one source and requires
#' measured training responses in the associated groups of each other source.
#' The three-source tutorial example uses explicit BFGS controls.
#'
#' For complete crossed NB2 log counts, the tutorial uses `nbinom2()`
#' with two fixed named kernels, trait intercepts, and the same
#' trait-specific source variances. Use measured-cell BIC and hold out
#' complete groups of one source for blocked CV. A required fold that
#' fails, including at the Poisson-size limit, prevents CV selection.
#'
#' The crossed NB1 tutorial uses the same complete-data layout with
#' the NB1 log likelihood. The NB1 dispersion diagnostic applies to
#' each training fit. A required fold at the Poisson limit cannot
#' supply an eligible held score.
#'
#' The crossed beta-binomial example uses complete responses, two fixed
#' named kernels, trait intercepts, and at least two trials per cell.
#' Use measured-cell BIC or blocked CV with whole groups of one source.
#' Retain trait-specific source variances at ranks zero and one.
#' When the default optimizer reports singular convergence, the selector
#' retries that fit once with BFGS on the same data. This applies to each
#' information-criterion candidate, each training fold and the selected refit.
#' Explicit optimizer settings turn the retry off. A returned fit that used
#' it carries the first message and log likelihood in
#' `betabinomial_rank_restart`.
#'
#' Poisson blocked CV with phylogenetic and ordinary latent sources uses
#' trait intercepts, one response row per unit, and a fold label for each unit.
#' Two named `kernel_latent()` terms with distinct fixed matrices supplied
#' through `K` also support log-Poisson information criteria and blocked CV.
#' For named kernels, set `unit` and `cluster` to the common grouping column.
#' Repeated rows in a group share both latent effects and must use the same
#' fold label. Keep `rho = 1` and `unique = TRUE` on both sources and compare
#' ranks zero and one, with at least three traits for rank one.
#' Set `cluster` to the unit column. Missing response cells are excluded.
#' Each fold needs at least two observed training units, a positive training
#' count for every trait and an observed held response. The approximate
#' joint held log probability is the Laplace log likelihood of all observed
#' cells minus that of the observed training cells. Both calculations use
#' the training parameter estimates and their own conditional modes.
#' With missing responses and trait-specific diagonals, the two kernels
#' must stay distinct on the observed training units of every trait. Fold
#' rows include observed-cell and unit counts.
#' The selector checks the training score against the native fit's likelihood
#' and withholds selection if any candidate fold fails. Predictive calibration
#' of the Poisson approximation remains unverified.
#' Right-censored Poisson blocked CV uses long responses and trait
#' intercepts with the same fixed phylogenetic and ordinary latent
#' sources, both with `unique = TRUE`. Set `cluster` to the unit column.
#' Give all rows from the same unit one fold label, including repeated
#' measurements. A missing count or censoring indicator omits the cell.
#' Every training fold needs at least two observed units and an exact count
#' and a positive count or limit for each trait. The two covariance kernels
#' must remain distinct on the observed training units of each masked trait.
#' An invalid training fold is recorded in the fold table and prevents rank
#' selection.
#' The selector scores exact counts and events `Y >= y` jointly by subtracting
#' the training Laplace log likelihood from the full-data Laplace log likelihood
#' at the native training estimates. Each likelihood uses its own conditional
#' mode and observed Hessian. The selector checks the training likelihood
#' against the native fit and applies the fitted rate diagnostic to training
#' fits and the full-data refit. Predictive calibration remains unverified.
#' NB1 blocked CV uses trait intercepts with the same fixed phylogenetic
#' and ordinary latent covariance sources. Set `cluster` to the unit column.
#' NB1 also accepts two fixed named kernels on the same grouping column
#' for information criteria and blocked CV. Use `unique = TRUE` and `rho = 1`
#' on both sources, compare ranks zero and one, and use at least three traits
#' for rank one.
#' Supply nonnegative integer counts and mark missing cells with `NA`.
#' Give all rows of each unit the same fold label. Every training fold
#' needs at least two units and a positive count for each trait. The selector uses one
#' training dispersion per trait and scores the held responses jointly
#' by subtracting the training Laplace log likelihood from the full-data
#' Laplace log likelihood. Both calculations use the training estimates
#' and their own conditional modes and positive-definite Hessians assembled
#' from the signed observed curvature. The selector checks the training
#' likelihood against the native fit and applies the NB1 dispersion
#' diagnostics to training fits and the full-data refit. The fold table
#' lists failed folds. Selection requires a finite score for every
#' candidate in every fold.
#' Predictive calibration of the approximation remains unverified.
#' NB2 blocked CV uses the same two covariance sources and trait intercepts
#' with nonnegative integer counts and whole-unit folds. Mark missing counts
#' with `NA`. Replicate rows within each unit share a fold label,
#' and `cluster` names the unit column. Each training fold needs
#' at least two units and a positive count
#' for each trait. Two fixed named kernels can share the unit column.
#' For this structure, compare ranks zero and one and retain a
#' trait-specific variance at each source. Each fitted trait size must be
#' greater than `1e-6` and
#' below the native Poisson-limit diagnostic threshold (`1e4` by default).
#' The full and training Laplace calculations use the native training
#' estimates and their own conditional modes and observed Hessians. The
#' selector checks the training likelihood against the native fit before
#' scoring the held responses jointly. For NB1 and NB2, the fold table
#' records observed training and held cell counts when responses are
#' missing. A held fold needs at least one observed count. Predictive
#' calibration of the approximation remains unverified.
#' Zero-truncated Poisson blocked CV uses trait intercepts with the same
#' fixed phylogenetic and ordinary latent covariance sources. Set `cluster`
#' to the unit column and give all rows of each unit the same fold label.
#' Supply positive integer counts and mark unmeasured cells with `NA`.
#' A measured count of one stays in the likelihood. Every training fold
#' needs at least two observed units and a count above one for each trait.
#' Each held fold needs at least one measured count. For masked inputs
#' the fold table reports measured counts and units. An invalid required
#' fold prevents rank selection and stays visible in the fold table. At the
#' native training estimates, the score subtracts the training Laplace log
#' likelihood from the full-data Laplace log likelihood using the count
#' distribution conditional on a positive count. Each calculation uses its
#' own conditional mode and observed Hessian. The selector checks the
#' training likelihood against the native fit. The training fits and the
#' full-data refit must pass the fitted rate diagnostic. Predictive
#' calibration of this approximation remains unverified.
#' Zero-truncated NB2 blocked CV uses the same sources, whole-unit folds and
#' positive-count support. It estimates a size per trait from each training
#' fold. The two Laplace likelihoods condition on positive counts and use
#' signed observed curvature. Each fit must pass the size, rate and
#' conditional mode diagnostics. A missing required fold score withholds
#' the selection.
#' Student-t blocked CV uses measured numeric trait responses, trait
#' intercepts and the same two covariance sources. Use `NA` for
#' unmeasured responses. Set `cluster`
#' to the unit column and assign all rows of each unit to the same
#' fold. Each training fold needs at least two observed units and
#' variation among the measured responses for every trait. The fit
#' estimates one scale per trait and either
#' estimates degrees of freedom per trait or uses the supplied fixed
#' value. The score compares the full and training Laplace likelihoods
#' at the training parameters. Each calculation uses its own mode and
#' signed observed curvature. A fold fails if the conditional
#' precision is unresolved or a residual probe finds a higher
#' conditional log joint. The probes check selected directions, so
#' the held score remains a local Laplace approximation.
#' Ordinal blocked CV uses trait intercepts and two fixed group covariance
#' sources. Missing response cells are excluded from the score. Keep every
#' measurement of each unit in the same fold. Each training fit supplies
#' the category map, cutpoints and covariances for both signed Laplace
#' calculations.
#' A missing required training category or a held code outside that
#' fold's map leaves the fold unavailable.
#'
#' Gamma blocked CV uses trait intercepts with the same fixed phylogenetic
#' and ordinary latent covariance sources. Set `cluster` to the unit column.
#' Supply finite positive responses, mark missing responses with `NA`, and
#' assign one fold label per row. All rows of a unit share a fold. Each
#' training fold needs at least two observed units and measurements for
#' every trait. With missing responses, the fold table reports observed
#' cell and unit counts. If both sources have separate variances per trait,
#' the observed units for each trait must distinguish the two kernels.
#' Each training fit and the full-data refit estimate
#' one Gamma shape per trait, greater than `1e-6` and less than `1e5`.
#' The score subtracts the training Laplace log likelihood from the joint
#' likelihood of measured training and held responses at the training
#' estimates. Each calculation uses its own
#' conditional mode and observed Gamma Hessian. The selector checks the
#' training likelihood against the native fit, retains failed fold rows,
#' and requires a finite score for every candidate and fold. Predictive
#' calibration of the approximation remains unverified.
#' [exponential()] uses the same family layout and observed curvature, with
#' the Gamma shape fixed at one for each trait. The fixed shape contributes
#' zero free parameters to AIC or BIC.
#' Beta logit blocked CV uses trait intercepts and the same fixed
#' phylogenetic and ordinary latent covariance sources. Set `cluster`
#' to the unit column and give all rows of each unit the same fold label.
#' Supply numeric trait columns and mark missing cells with `NA`.
#' Measured responses must lie between `1e-12` and `1 - 1e-12`,
#' inclusive. Each training fold needs at least two observed units and
#' measurements for every trait. Each held fold needs a measured response.
#' For masked inputs the fold table reports measured cells and units.
#' Training fits and the full-data refit estimate one finite precision per
#' trait, greater than `1e-6`. The joint held log score subtracts the
#' training Laplace log likelihood from the full-data Laplace log
#' likelihood at the same training estimates. Each calculation uses its
#' own conditional mode and a positive-definite Hessian from the signed
#' observed Beta curvature. The selector checks the training likelihood
#' against the native fit and retains failed fold rows. Selection requires
#' finite scores for every candidate and fold. Predictive calibration of
#' this approximation remains unverified.
#' Bernoulli and grouped binomial blocked CV use the same two covariance
#' sources and trait intercepts, with `cluster` set to the unit column.
#' Supported links are logit, probit and complementary log-log.
#' For Bernoulli responses, supply zero/one or logical columns
#' in `traits()`. For grouped binomial responses, supply
#' `traits(cbind(successes, failures), ...)` responses with at least two
#' trials per cell. Grouped trial totals may vary across rows and traits.
#' Mark missing counts with NA. If successes or failures are missing,
#' the entire cell is omitted. Masked fold rows report measured cells,
#' units, trials and successes.
#' Every training fold needs at least two units and both outcomes for each
#' Bernoulli trait or both successes and failures for each grouped trait.
#' Each training fit and the full-data refit must pass the binomial
#' prevalence, loading, and fitted-probability saturation screen. With two
#' diagonal sources, masked logit and probit or complementary log-log
#' Bernoulli comparisons check the largest projected latent SD on the link
#' scale (limit 8) in place of the shared-loading ratio checks.
#' The selector compares full-data and training Laplace log likelihoods at
#' the training estimates, using each cell's trial total and the observed
#' curvature for the chosen link. It verifies the training likelihood against
#' the native fit. The fold table retains training or scoring failures, and selection
#' requires a finite score for every candidate and fold. Predictive
#' calibration of the approximation remains unverified.
#'
#' Beta-binomial logit blocked CV uses the same two covariance sources and
#' trait intercepts. Set `cluster` to the unit column and give all rows
#' of a unit the same fold label. Supply
#' `traits(cbind(successes, failures), ...)` responses with at least two
#' trials per measured cell. If either count is missing, omit the whole
#' cell. Every training fold needs at least two observed units and both
#' successes and failures for each trait. Each held fold needs a measured
#' response. The selector checks that subsetting preserves the successes
#' and trial totals of every training cell. For masked inputs the fold
#' table reports measured cells, units, trials and successes.
#' The joint held log score subtracts the training Laplace log likelihood
#' from the full-data Laplace log likelihood at the training estimates,
#' including one precision per trait. Each calculation uses its own
#' conditional mode and a positive-definite Hessian from the signed
#' observed curvature. Held successes and trial totals enter the full-data
#' calculation. The selector checks the training likelihood against the
#' native fit and applies the precision diagnostic to training fits and the
#' full-data refit. Selection requires finite scores for every candidate and
#' fold. Predictive calibration of this approximation remains unverified.
#'
#' Blocked CV for these mixed responses uses the same two covariance sources
#' and trait intercepts. Assign every row of a unit to the same fold.
#' Each training fold needs at least two observed units, repeated measured
#' observations of a Gaussian trait within at least one unit, and a positive
#' observed count for every Poisson trait. Each fold estimates one shared
#' Gaussian residual SD from its measured training responses. An
#' Exponential trait contributes no free shape parameter. Each Bernoulli
#' trait needs both outcomes in the training data, with one trial per
#' measured response. For data
#' with missing responses, the fold table reports observed cell and unit
#' counts. When both sources estimate a separate variance per trait, each
#' trait's training units must distinguish the two kernels.
#' The selector scores the measured held responses jointly by taking the
#' difference of the full and training Laplace log likelihoods at the
#' native training estimates. Each calculation uses its own conditional
#' mode and observed Hessian. The selector checks the training likelihood
#' and observation count against the native fit, retains fold failures,
#' and selects ranks only when every candidate and fold has a finite
#' score. Predictive calibration of the approximation remains unverified.
#'
#' # When the ranks were fitted by different methods
#' The `d_max` sweep stops with an error of class
#' `gllvmTMB_select_lv_mixed_engine` when the eligible ranks were not all
#' fitted by the same integration method: the Laplace approximation, or
#' quadrature with the same number of nodes and the same loading ridge.
#' Their log-likelihoods are then not comparable. The error lists the
#' method of each rank. This can happen with the default settings,
#' because [gllvmTMB()] refits some Laplace fits of rank 1 to 3 by
#' quadrature with a loading ridge (see `laplace_auto_refit` in
#' [gllvmTMBcontrol()]). Ranks above 3 are never refitted. The error is
#' common with binary responses, and it also
#' stops `latent(d = "auto")`.
#'
#' `criterion = "bic_sites"` stops with an error of class
#' `gllvmTMB_select_lv_bic_sites_penalised` when the ranks were fitted
#' with a ridge or prior, because BIC needs the maximum of the likelihood
#' and a penalised fit is not at that maximum.
#' With `"bic"`, `"aic"` or `"aicc"`, ranks fitted with the same ridge or
#' prior are still compared, with a `logLik()` warning, although their
#' criteria are not computed at the likelihood maximum.
#'
#' You can fit one rank that you choose yourself, or call `select_lv()`
#' with a smaller `d_max` when the lower ranks share a method.
#' `control = gllvmTMBcontrol(aghq = 9, aghq_ridge = Inf)` asks for
#' quadrature without a ridge at every rank, where quadrature is available.
#' It is slow and can fail to converge, above all from rank 3, and a rank
#' that did not converge is left out of the choice. `gllvmTMBcontrol(aghq = FALSE)` makes every rank
#' a Laplace fit. With binary responses that can give extremely large
#' loadings, so check [getLoadings()] first. None of these choices has been
#' shown to find the true rank.
#'
#'
#' @return With `d_max`, an object of class `"gllvmTMB_select_lv"` with:
#' \describe{
#'   \item{table}{A `data.frame` with one row per attempted `d`: `d`,
#'     `npar`, `logLik`, `aic`, `bic`, `aicc`, `converged` (optimizer
#'     convergence flag), `pd_hessian`, `seconds`, and `error` (the error
#'     message when a fit failed, else `NA`). `pd_hessian` is `TRUE` when
#'     the Hessian is positive-definite within numerical precision, even if
#'     the fit's own `pdHess` flag is `FALSE` because a near-zero eigenvalue
#'     changed sign. The legacy rank sweep also reports
#'     `logLik_gain` (increase in `logLik` over the best smaller `d` that
#'     fitted, `Inf` for the smallest `d` that fitted; a negative value means
#'     the higher rank fitted worse) and `rank_saturated` (`TRUE` only when
#'     the gain is within numerical precision of zero in either direction, so
#'     the extra axis adds no empirical support; a clearly worse higher rank
#'     is `FALSE`). With `criterion = "bic_sites"`,
#'     the table also includes `n_sites` and `bic_sites`. Eligible fits must
#'     agree on the observed unit count.}
#'   \item{selected_d}{The chosen rank under `criterion`.}
#'   \item{criterion}{The criterion used for selection.}
#'   \item{fits}{A named list (names = `d`) of the fitted [gllvmTMB()]
#'     objects that succeeded; `NULL` for `d` that failed.}
#'   \item{selected_fit}{The fit at `selected_d`.}
#'   \item{engines}{The integration method of each fit (names = `d`), `NA`
#'     for `d` that failed. The compared ranks always share one method. The
#'     print method lists the methods when an excluded rank used another.}
#' }
#' With `ranks`, the result contains the full candidate `table`, the
#' `selected_ranks`, `selected_fit`, tie indices, and completeness flags.
#' The [hurdle_poisson()] and [hurdle_nbinom2()] families support
#' structured AIC, cell BIC, group BIC and blocked CV. The selected fit
#' contains both the Bernoulli occurrence estimates and the native
#' positive-count fit.
#' The logit-logit [delta_beta()] family uses the same occurrence model
#' with a Beta model for positive proportions. It supports the same
#' replicated two-source design and criteria as [hurdle_poisson()].
#' Use measured zeros and interior proportions from `1e-12` to
#' `1 - 1e-12`, inclusive. Each training trait needs both outcomes.
#' The selected `gllvmTMB_hurdle_beta` fit exposes the native model in
#' `positive_fit`, the measured and positive masks in `observed` and
#' `positive_observed`, and supports `logLik()`, `nobs()`,
#' `family()` and printing. The native Beta model estimates its own
#' precision for each trait and uses signed observed curvature.
#' For information criteria, an eligible choice from an incomplete grid
#' is marked `provisional`, with a warning of class
#' `gllvmTMB_select_lv_provisional` that names the candidates left out and
#' why. The choice is then among the remaining candidates only. If no
#' candidate could be compared, `selected_ranks` and `selected_fit` are
#' `NULL` and the warning has class `gllvmTMB_select_lv_none_compared`.
#' One common reason with binary responses is that [gllvmTMB()] refits
#' some Laplace fits by quadrature with a loading ridge (see
#' `laplace_auto_refit` in [gllvmTMBcontrol()]). Such a fit cannot be
#' compared with Laplace fits. Turning the refit off is not a fix, because
#' it keeps the inaccurate Laplace fit, which with binary responses can
#' then fail the loading check.
#' A required fold failure withholds the
#' blocked CV choice. If the full-data refit fails after blocked CV,
#' `selected_ranks` remains available and `refit_message` explains the
#' missing fit. Intervals from a selected fit are conditional on the
#' selected ranks.
#'
#' @seealso [anova.gllvmTMB_multi()], [AIC.gllvmTMB_multi()],
#'   [BIC.gllvmTMB_multi()]
#'
#' @examples
#' \donttest{
#' set.seed(7)
#' n_units <- 70L
#' traits <- paste0("t", 1:4)
#' units <- paste0("u", seq_len(n_units))
#' Lambda_true <- matrix(
#'   c(0.8, 0.5, -0.6, 0.4, 0.3, 0.7, -0.5, 0.6),
#'   nrow = 4, ncol = 2
#' )
#' scores <- matrix(rnorm(n_units * 2), n_units, 2)
#' eta <- tcrossprod(scores, Lambda_true)
#' dat <- do.call(rbind, lapply(seq_len(n_units), function(i) {
#'   data.frame(unit = units[i], trait = traits,
#'     value = eta[i, ] + rnorm(4, sd = 0.2))
#' }))
#' dat$unit <- factor(dat$unit, levels = units)
#' dat$trait <- factor(dat$trait, levels = traits)
#'
#' sel <- select_lv(
#'   value ~ 0 + trait + latent(0 + trait | unit, d = 1),
#'   data = dat, unit = "unit", trait = "trait", d_max = 3,
#'   criterion = "bic",
#'   control = gllvmTMBcontrol(optimizer = "optim", optArgs = list(method = "BFGS"))
#' )
#' sel
#' sel$selected_d
#' }
#'
#' @md
#' @export
select_lv <- function(formula, data, ..., d_max, criterion = c("bic", "aic", "aicc"),
                      ranks = NULL, tie_atol = 1e-8, folds = NULL,
                      max_candidates = NULL, nb1_restarts = FALSE, count_restarts = FALSE,
                      gaussian_restarts = FALSE, site_groups = NULL, delta_restarts = FALSE) {
  usage <- "Call {.code select_lv(formula, data, d_max = ...)}; it refits the model at each rank."
  if (!missing(formula) &&
      inherits(formula, c("gllvmTMB_multi", "gllvmTMB"))) {
    cli::cli_abort(c(
      "{.fn select_lv} takes a formula, not a fitted model.",
      ">" = usage
    ), class = "gllvmTMB_select_lv_bad_args")
  }
  absent <- c("formula", "data")[c(missing(formula), missing(data))]
  if (length(absent)) {
    cli::cli_abort(c(
      "{.fn select_lv} needs {.arg {absent}}.",
      ">" = usage
    ), class = "gllvmTMB_select_lv_bad_args")
  }
  if (!is.null(site_groups) && is.null(ranks)) {
    stop("site_groups requires structured candidate ranks.", call. = FALSE)
  }
  .lv_validate_gaussian_restarts(gaussian_restarts)
  if (gaussian_restarts && is.null(ranks)) {
    stop("gaussian_restarts requires candidate ranks with blocked CV.", call. = FALSE)
  }
  .lv_validate_count_restarts(count_restarts, nb1_restarts)
  .lv_validate_delta_restarts(delta_restarts, count_restarts, nb1_restarts)
  if ((nb1_restarts || count_restarts) && is.null(ranks)) {
    stop(if (count_restarts) "count_restarts" else "nb1_restarts",
         " requires candidate ranks with blocked CV.", call. = FALSE)
  }
  if (delta_restarts && is.null(ranks)) {
    stop("delta_restarts requires candidate ranks with blocked CV.", call. = FALSE)
  }
  if (!is.null(ranks)) {
    if (!missing(d_max) || missing(criterion)) {
      cli::cli_abort("Supply an explicit {.arg criterion} with {.arg ranks} and omit {.arg d_max}.",
                     class = "gllvmTMB_select_lv_bad_args")
    }
    if (!is.null(max_candidates) &&
        (!is.numeric(max_candidates) || length(max_candidates) != 1L ||
         is.na(max_candidates) || max_candidates < 1 ||
         (is.finite(max_candidates) && max_candidates != floor(max_candidates)))) {
      stop("max_candidates must be a positive integer or Inf.", call. = FALSE)
    }
    dots <- list(...)
    term_info <- .lv_rank_terms(formula, 1L, TRUE)
    if (is.null(dots$unit)) {
      groups <- unique(.lv_rank_groups(term_info))
      if (length(groups) == 1L && !is.na(groups)) {
        dots$unit <- groups
        if (is.null(dots$cluster)) dots$cluster <- groups
      }
    }
    if (is.null(dots$unit)) {
      cli::cli_abort("Supply the {.arg unit} column name with {.arg ranks}.",
                     class = "gllvmTMB_select_lv_bad_args")
    }
    result <- do.call(.lv_select_structured, c(list(formula = formula, data = data, ranks = ranks,
                                                criterion = criterion, tie_atol = tie_atol, folds = folds,
                                                nb1_restarts = nb1_restarts, count_restarts = count_restarts,
                                                gaussian_restarts = gaussian_restarts, site_groups = site_groups,
                                                delta_restarts = delta_restarts,
                                                max_candidates = max_candidates %||%
                                                  if (is.null(names(ranks))) 100L else Inf),
                                           dots))
    result$terms <- data.frame(
      term = names(term_info),
      formula = vapply(term_info, function(term) paste(deparse(term$original), collapse = " "),
                       character(1L)),
      row.names = NULL
    )
    return(result)
  }
  if (!missing(tie_atol) || !is.null(folds)) {
    cli::cli_abort(c(
      "{.arg tie_atol} and {.arg folds} apply to selection with {.arg ranks}.",
      ">" = "Pass named candidate ranks to use these arguments."
    ), class = "gllvmTMB_select_lv_bad_args")
  }
  if (!identical(criterion, "bic_sites")) criterion <- match.arg(criterion)
  use_bic_sites <- identical(criterion, "bic_sites")
  dots <- list(...)

  if (grepl("temporal_(indep|dep|latent)",
      paste(deparse(formula), collapse = " "))) {
    cli::cli_abort(c(
      "{.fn select_lv} is not available for {.fn temporal_latent} formulas.",
      "i" = "The rank-selection routine rewrites iid latent terms.",
      ">" = "Temporal rank is fixed at {.code d = 1} in this version."
    ), class = "gllvmTMB_temporal_selection_unsupported")
  }

  if (isTRUE(dots$REML)) {
    cli::cli_abort(c(
      "{.fn select_lv} does not support {.code REML = TRUE}.",
      "i" = "Information-criterion comparisons across models with different latent rank {.arg d} are not meaningful under REML, whose conditioning changes with the random-effect structure being compared.",
      ">" = "Omit {.arg REML} or pass {.code REML = FALSE} (the default)."
    ), class = "gllvmTMB_select_lv_bad_args")
  }
  if (.select_lv_likelihood_weights_would_be_active(dots$weights, dots, data)) {
    cli::cli_abort(c(
      "select_lv() is undefined for a non-unit weighted objective.",
      "i" = "Ordinary information criteria require a maximized likelihood; this fit uses a weighted estimating criterion.",
      ">" = "Refit with unit likelihood weights before likelihood-based model comparison."
    ), class = "gllvmTMB_weighted_objective_no_information_criterion")
  }
  if (missing(d_max)) {
    cli::cli_abort(c(
      "{.fn select_lv} needs {.arg d_max}, the largest latent rank to try.",
      ">" = usage
    ), class = "gllvmTMB_select_lv_bad_args")
  }
  if (!is.numeric(d_max) || length(d_max) != 1L || is.na(d_max) ||
      d_max != as.integer(d_max) || d_max < 1L) {
    cli::cli_abort(
      c(
        "{.arg d_max} must be a single integer >= 1; got {d_max}.",
        ">" = "Pass one whole number giving the largest latent rank to try, e.g. {.code d_max = 3}."
      ),
      class = "gllvmTMB_select_lv_bad_args"
    )
  }
  d_max <- as.integer(d_max)

  n_latent <- .select_lv_count_latent(formula)
  if (n_latent == 0L) {
    cli::cli_abort(c(
      "{.fn select_lv} found no ordinary {.fn latent} term in {.arg formula}.",
      "i" = "It sweeps the {.code d} argument of a single {.code latent(0 + trait | unit, ...)} term.",
      ">" = "Add a {.fn latent} term, or fit and compare models directly if you are selecting a different structure."
    ), class = "gllvmTMB_select_lv_no_latent_term")
  }
  if (n_latent > 1L) {
    cli::cli_abort(c(
      "{.fn select_lv} found {n_latent} {.fn latent} terms in {.arg formula}; it sweeps exactly one.",
      ">" = "Fit and compare models directly when more than one rank is jointly varying."
    ), class = "gllvmTMB_select_lv_ambiguous_latent_term")
  }
  bad_source_fns <- c("phylo_latent", "spatial_latent", "kernel_latent", "animal_latent")
  has_source_latent <- vapply(bad_source_fns, function(fn) {
    grepl(paste0("\\b", fn, "\\s*\\("), paste(deparse(formula), collapse = " "))
  }, logical(1L))
  if (any(has_source_latent)) {
    cli::cli_abort(c(
      "{.fn select_lv} does not sweep structured source-specific latent terms ({paste(bad_source_fns[has_source_latent], collapse = ', ')}).",
      "i" = "Their {.code d} is a different rank than the ordinary {.fn latent} term this function selects.",
      ">" = "Fit and compare those ranks directly."
    ), class = "gllvmTMB_select_lv_unsupported_source_latent")
  }

  trait_arg <- dots$trait
  if (!is.null(trait_arg) && trait_arg %in% names(data)) {
    n_traits_data <- length(unique(data[[trait_arg]]))
    if (d_max > n_traits_data) {
      cli::cli_abort(c(
        "{.arg d_max} = {d_max} exceeds the number of traits ({n_traits_data}) in {.arg data}.",
        "i" = "A p-row loading matrix cannot have rank greater than p; the largest identifiable rank here is {n_traits_data}.",
        ">" = "Pass a smaller {.arg d_max}."
      ), class = "gllvmTMB_select_lv_dmax_too_large")
    }
  }

  ks <- seq_len(d_max)
  rows <- vector("list", d_max)
  fits <- vector("list", d_max)
  names(fits) <- as.character(ks)
  failed <- character(0L)
  penalised <- rep(NA, d_max)
  copy_state <- new.env(parent = emptyenv())
  if (use_bic_sites) n_sites <- rep(NA_integer_, d_max)

  for (k in ks) {
    f_k <- .select_lv_set_d(formula, k)
    t0 <- proc.time()[["elapsed"]]
    ## Every rank refits the same data, so the warning about exact copies of
    ## rows is given once and the later ranks skip the check.
    fit_k <- tryCatch(
      .gllvmTMB_copy_warning_once(
        do.call(gllvmTMB, c(list(formula = f_k, data = data), dots)),
        copy_state
      ),
      error = function(e) e
    )
    elapsed <- proc.time()[["elapsed"]] - t0

    if (inherits(fit_k, "error")) {
      rows[[k]] <- data.frame(
        d = k, npar = NA_integer_, logLik = NA_real_,
        aic = NA_real_, bic = NA_real_, aicc = NA_real_,
        converged = NA, pd_hessian = NA, seconds = elapsed,
        error = conditionMessage(fit_k), stringsAsFactors = FALSE
      )
      failed <- c(failed, sprintf("d = %d: %s", k, conditionMessage(fit_k)))
      next
    }

    fits[[as.character(k)]] <- fit_k
    conv <- isTRUE(fit_k$opt$convergence == 0L)
    ## pdh is NA (not FALSE) when control(se = FALSE) skipped sdreport()
    ## entirely -- "not determined", not "known bad". Eligibility below
    ## therefore excludes a fit only on non-convergence or a CONFIRMED
    ## non-PD Hessian (pdh identically FALSE), never on pdh being merely
    ## unknown; that distinction is also what `failed`'s message names.
    pdh <- if (!is.null(fit_k$sd_report)) isTRUE(fit_k$sd_report$pdHess) else NA
    pdh <- .select_lv_pd_hessian(fit_k, pdh)
    if (!conv || isFALSE(pdh)) {
      failed <- c(failed, sprintf(
        "d = %d: %s", k,
        if (!conv) "optimizer did not report convergence" else "Hessian is not positive-definite"
      ))
    }
    ll <- tryCatch(stats::logLik(fit_k), error = function(e) NULL)
    if (is.null(ll)) {
      rows[[k]] <- data.frame(
        d = k, npar = NA_integer_, logLik = NA_real_,
        aic = NA_real_, bic = NA_real_, aicc = NA_real_,
        converged = conv, pd_hessian = pdh, seconds = elapsed,
        error = "logLik() unavailable for this fit", stringsAsFactors = FALSE
      )
      failed <- c(failed, sprintf("d = %d: logLik() unavailable", k))
      next
    }
    npar_k <- attr(ll, "df")
    n_k <- attr(ll, "nobs")
    ll_k <- as.numeric(ll)
    penalised[k] <- !isTRUE(attr(ll, "at_maximum"))
    if (use_bic_sites && !penalised[k]) {
      n_sites[k] <- .select_lv_observed_units(fit_k)
    }
    aic_k <- -2 * ll_k + 2 * npar_k
    ## BIC counts rows that enter the likelihood with positive weight (#1905);
    ## AICc below keeps `nobs`.
    n_bic_k <- if (inherits(fit_k, "gllvmTMB_multi")) .gllvmTMB_bic_n(fit_k) else n_k
    bic_k <- -2 * ll_k + npar_k * log(n_bic_k)
    rows[[k]] <- data.frame(
      d = k, npar = npar_k, logLik = ll_k,
      aic = aic_k, bic = bic_k,
      aicc = .select_lv_aicc(aic_k, npar_k, n_k),
      converged = conv, pd_hessian = pdh, seconds = elapsed,
      error = NA_character_, stringsAsFactors = FALSE
    )
  }

  table <- do.call(rbind, rows)
  rownames(table) <- NULL
  table <- .select_lv_mark_loglik_saturation(table)
  sat_d <- table$d[!is.na(table$rank_saturated) & table$rank_saturated]
  if (length(sat_d) > 0L) {
    sat_note <- sprintf(
      "d = %s: logLik matches a smaller rank (no gain from extra axes)",
      paste(sat_d, collapse = ", ")
    )
    cli::cli_warn(c(
      "Latent rank(s) {paste(sat_d, collapse = ', ')} report the same logLik as a smaller {.arg d}; the extra axis does not increase empirical support.",
      "i" = sat_note,
      "i" = "With {.arg unique = TRUE}, trait covariance has only p(p + 1)/2 moments; ranks above what the data can support often plateau rather than improve the objective.",
      "i" = "Treat saturated rows as tied at the empirical maximum rank, not as better ordinations."
    ), class = "gllvmTMB_select_lv_rank_saturated")
  }

  ## Eligible = fit succeeded, optimizer converged, and the Hessian is not
  ## CONFIRMED non-PD. pd_hessian == NA (se = FALSE, so sdreport() never
  ## ran) does not disqualify -- there is simply no evidence either way.
  ## A TMB pdHess of FALSE is confirmed only when the smallest Hessian
  ## eigenvalue is negative beyond numerical precision (refs #2187).
  confirmed_non_pd <- !is.na(table$pd_hessian) & !table$pd_hessian
  eligible <- is.na(table$error) & .select_lv_isTRUE_vec(table$converged) &
    !confirmed_non_pd
  if (!any(eligible)) {
    cli::cli_abort(c(
      "No {.code d} in 1:{d_max} produced a converged, positive-definite-Hessian fit.",
      "i" = .gllvmTMB_cli_escape(paste(failed, collapse = "; "))
    ), class = "gllvmTMB_select_lv_no_eligible_fit")
  }
  engines <- vapply(fits, function(f) {
    if (is.null(f)) NA_character_ else .aghq_engine_label(f)
  }, character(1L))
  if (length(failed) > 0L) {
    better <- .select_lv_excluded_better(
      table, eligible, engines, penalised, criterion,
      if (use_bic_sites) n_sites
    )
    cli::cli_warn(c(
      "{length(failed)} of {d_max} fit(s) were excluded from selection (still shown in the table, criteria NA where unavailable).",
      if (!is.null(better)) c("!" = better),
      stats::setNames(.gllvmTMB_cli_escape(failed), rep("i", length(failed)))
    ), class = "gllvmTMB_select_lv_some_failed")
  }
  compared <- eligible & (use_bic_sites | !is.na(table[[criterion]] %||% NA_real_))
  .select_lv_check_one_method(fits[compared], engines[compared], penalised[compared],
                              use_bic_sites)
  if (use_bic_sites) {
    .select_lv_check_bic_sites_penalty(fits[compared], engines[compared], penalised[compared])
    if (anyNA(n_sites[eligible]) || length(unique(n_sites[eligible])) != 1L) {
      cli::cli_abort(c(
        "{.code bic_sites} requires a common observed unit count from eligible maximum-likelihood fits.",
        ">" = "Check that each eligible fit used the same measured responses and that its unit identifiers are available."
      ), class = "gllvmTMB_select_lv_bic_sites_no_units")
    }
    table$n_sites <- n_sites
    table$bic_sites <- -2 * table$logLik + table$npar * log(n_sites)
  }

  crit_col <- table[[criterion]]
  crit_col[!eligible] <- NA_real_
  if (all(is.na(crit_col))) {
    cli::cli_abort(
      c(
        "{.arg criterion} = {.val {criterion}} is not available (NA) for every eligible fit.",
        ">" = "Try another criterion ({.code criterion = \"aic\"}, {.code \"bic\"} or {.code \"aicc\"}), or lower {.arg d_max} -- the criterion is NA when no fit up to that rank converged, so a smaller rank is usually what is fittable on this data."
      ),
      class = "gllvmTMB_select_lv_criterion_unavailable"
    )
  }
  selected_d <- table$d[which.min(crit_col)]

  structure(
    list(
      table = table,
      selected_d = selected_d,
      criterion = criterion,
      d_max = d_max,
      fits = fits,
      selected_fit = fits[[as.character(selected_d)]],
      engines = engines,
      formula = formula,
      call = match.call()
    ),
    class = "gllvmTMB_select_lv"
  )
}

## The sentence for the "excluded from selection" warning when an excluded rank
## has a lower score than the rank the sweep selects, else NULL. Only scores
## that are comparable with the selected one count: same integration method,
## same penalty status and, for `bic_sites`, the same number of units.
.select_lv_excluded_better <- function(table, eligible, engines, penalised,
                                       criterion, n_sites = NULL) {
  score <- if (is.null(n_sites)) {
    table[[criterion]]
  } else {
    -2 * table$logLik + table$npar * log(n_sites)
  }
  scored <- which(eligible & !is.na(score))
  if (length(scored) == 0L || length(unique(engines[as.character(table$d[scored])])) != 1L) {
    return(NULL)
  }
  best <- scored[which.min(score[scored])]
  rank_engine <- unname(engines[as.character(table$d)])
  comparable <- rank_engine == rank_engine[best] & penalised == penalised[best]
  if (!is.null(n_sites)) comparable <- comparable & n_sites == n_sites[best]
  better <- which(!eligible & comparable & score < score[best])
  if (length(better) == 0L) {
    return(NULL)
  }
  label <- switch(criterion, aic = "AIC", bic = "BIC", aicc = "AICc",
                  bic_sites = "BIC_sites", criterion)
  sprintf(
    "Excluded d = %s scored better (lower %s) than the selected d = %d.",
    paste(table$d[better], collapse = ", "), label, table$d[best]
  )
}

## `x$converged`/`x$pd_hessian` may contain NA (fit errored before either was
## known); treat NA as "not eligible" rather than propagating NA through `&`.
.select_lv_isTRUE_vec <- function(x) !is.na(x) & x

## Fixed-parameter Hessian used by sdreport(): the loading-ridge curvature
## when that penalty is active, otherwise TMB's finite-difference Hessian.
.select_lv_fixed_hessian <- function(fit) {
  obj <- fit$tmb_obj
  par <- fit$opt$par
  if (is.null(obj) || is.null(par) || is.null(obj$fn) || is.null(obj$gr)) {
    return(NULL)
  }
  ridge_tau <- fit$aghq$ridge_tau %||% Inf
  tryCatch({
    H <- .gllvmTMB_loading_ridge_hessian(obj, par, ridge_tau)
    if (is.null(H)) {
      H <- if (length(obj$env$random) == 0L && is.function(obj$he)) {
        obj$he(par)
      } else {
        stats::optimHess(par, obj$fn, obj$gr)
      }
    }
    H <- as.matrix(H)
    if (!is.matrix(H) || nrow(H) != ncol(H) || any(!is.finite(H))) {
      return(NULL)
    }
    H
  }, error = function(e) NULL)
}

## TMB sets pdHess from chol(Hessian). At a near-zero trait variance the
## smallest eigenvalue can sit near 1e-11, so the sign -- and therefore
## select_lv() eligibility -- can change with row order even when the
## log-likelihood does not. Keep TMB's TRUE/NA. When TMB reports FALSE,
## treat the Hessian as positive-definite for selection only when the
## smallest eigenvalue of the symmetrised Hessian is negative by no more
## than the same cutoff used for unpenalised curvature checks. If the
## Hessian cannot be recomputed, keep TMB's FALSE.
.select_lv_pd_hessian <- function(fit, pdh) {
  if (!isFALSE(pdh)) {
    return(pdh)
  }
  H <- .select_lv_fixed_hessian(fit)
  if (is.null(H)) {
    return(FALSE)
  }
  ev <- tryCatch(
    eigen((H + t(H)) / 2, symmetric = TRUE, only.values = TRUE)$values,
    error = function(e) NULL
  )
  if (is.null(ev) || any(!is.finite(ev))) {
    return(FALSE)
  }
  cutoff <- sqrt(.Machine$double.eps) * max(1, max(abs(ev)))
  isTRUE(min(ev) >= -cutoff)
}

## For each converged row, compare logLik to the best logLik among strictly
## smaller d values. Ties within sqrt(eps) scaling, in either direction, flag
## rank saturation (the higher rank adds parameters but not likelihood
## support). A clearly lower logLik is a worse fit, not a tie, so it is not
## flagged.
.select_lv_mark_loglik_saturation <- function(table) {
  table$logLik_gain <- NA_real_
  table$rank_saturated <- NA
  ok <- is.na(table$error) & is.finite(table$logLik)
  if (!any(ok)) {
    return(table)
  }
  for (i in which(ok)) {
    di <- table$d[i]
    prior <- ok & table$d < di
    if (!any(prior)) {
      table$logLik_gain[i] <- Inf
      table$rank_saturated[i] <- FALSE
      next
    }
    best_lower <- max(table$logLik[prior], na.rm = TRUE)
    gain <- table$logLik[i] - best_lower
    tol <- sqrt(.Machine$double.eps) * (1 + abs(best_lower))
    table$logLik_gain[i] <- gain
    table$rank_saturated[i] <- is.finite(gain) && abs(gain) <= tol
  }
  table
}

#' @rdname select_lv
#' @param x A `"gllvmTMB_select_lv"` object.
#' @md
#' @export
print.gllvmTMB_select_lv <- function(x, ...) {
  cat(sprintf(
    "gllvmTMB latent-rank selection (criterion = %s, selected d = %d)\n",
    x$criterion, x$selected_d
  ))
  tab <- x$table
  saturated <- tab[["rank_saturated"]]
  mark <- ifelse(tab$d == x$selected_d, "*", " ")
  show <- data.frame(
    mark = mark,
    d = tab$d,
    npar = tab$npar,
    logLik = round(tab$logLik, 3),
    AIC = round(tab$aic, 3),
    BIC = round(tab$bic, 3),
    AICc = round(tab$aicc, 3),
    conv = tab$converged,
    pdHess = tab$pd_hessian,
    check.names = FALSE
  )
  if (!is.null(saturated)) {
    show$saturated <- saturated
  }
  names(show)[1] <- ""
  if ("bic_sites" %in% names(tab)) show$BIC_sites <- round(tab$bic_sites, 3)
  print(show, row.names = FALSE)
  sat_d <- tab$d[saturated %in% TRUE]
  if (length(sat_d)) {
    cat(sprintf(
      "\nRank-saturated (logLik tied to a smaller d): %s\n",
      paste(sat_d, collapse = ", ")
    ))
  }
  if (any(!is.na(tab$error))) {
    cat("\nFailed fits:\n")
    for (i in which(!is.na(tab$error))) {
      cat(sprintf("  d = %d: %s\n", tab$d[i], tab$error[i]))
    }
  }
  engines <- x$engines[!is.na(x$engines)]
  if (length(unique(engines)) > 1L) {
    cat("\nIntegration method by rank (criteria are not comparable across methods):\n")
    cat(sprintf("  d = %s: %s\n", names(engines), engines), sep = "")
  }
  invisible(x)
}

.lv_validate_gaussian_restarts <- function(enabled) {
  if (!is.logical(enabled) || length(enabled) != 1L || is.na(enabled)) {
    stop("gaussian_restarts must be TRUE or FALSE.", call. = FALSE)
  }
}
