## Profile-likelihood CIs for derived quantities (ICC / repeatability,
## communality, cross-trait correlations, phylogenetic signal H^2).
##
## Two implementation strategies, mirroring the McCune/Nakagawa
## `coxme_icc_ci()` precedent and the metafor `confint.rma.uni()` pattern:
##
##   1. **Linear-in-parameters quantities** (ICC / repeatability,
##      log-variance ratios) are profiled directly via TMB::tmbprofile()'s
##      `lincomb` argument. `lincomb` builds a contrast in the parameter
##      vector; the inner C++ optim warm-starts from the joint MLE and
##      solves the constrained max in milliseconds. CI bounds are then
##      transformed monotonically via plogis() (for variance ratios) or
##      a straight exp() (for log-variances).
##
##   2. **Non-linear derived quantities** (communality, cross-trait
##      correlations, multi-component phylogenetic signal H^2) require a
##      Lagrange-style fix-and-refit: choose a candidate target value
##      `q_0`, refit the model with q == q_0 enforced via a quadratic
##      penalty in R-side `nlminb()` warm-started from the joint MLE, and
##      use uniroot() to find `q_0` values where the constrained
##      deviance crosses qchisq(level, 1).
##
## Both follow the coxme_icc_ci() conceptual pattern (fix the target,
## refit, find the deviance crossing) but warm-start the inner optim from
## the joint MLE in TMB's C++ rather than in pure R, giving 10-50x speed
## up over the McCune/Nakagawa coxme_icc_ci() and metafor confint.rma.uni().

## ---- Helpers --------------------------------------------------------------

#' @keywords internal
#' @noRd
.zero_lincomb <- function(fit) {
  numeric(length(fit$opt$par))
}

#' @keywords internal
#' @noRd
.par_indices <- function(fit, name) {
  which(names(fit$opt$par) == name)
}

#' @keywords internal
#' @noRd
.has_param <- function(fit, name) {
  any(names(fit$opt$par) == name)
}

## ---- Repeatability / ICC: lincomb profile ----------------------------------
## R_t = sigma2_B,t / (sigma2_B,t + sigma2_W,t)
##     = 1 / (1 + exp(-2*(theta_diag_B[t] - theta_diag_W[t])))
##
## Profile L = 2*(theta_diag_B[t] - theta_diag_W[t]) (a single-coefficient
## linear contrast); transform CI bounds via plogis().

#' Profile-likelihood CI for per-trait diag-only repeatability
#'
#' Computes the profile-likelihood CI for the **diag-only** per-trait
#' repeatability
#' \eqn{R^\text{diag}_t = \sigma^2_{\text{diag},B,t} /
#'                       (\sigma^2_{\text{diag},B,t} +
#'                        \sigma^2_{\text{diag},W,t})}
#' — i.e. only the trait-specific unique components, *not* the standard
#' full-\eqn{\boldsymbol\Sigma} repeatability. For the
#' Bell-2009 / Nakagawa-Schielzeth-2010 standard
#' \eqn{R = \boldsymbol\Sigma_{B,tt} /
#'        (\boldsymbol\Sigma_{B,tt} + \boldsymbol\Sigma_{W,tt})}
#' (which includes the shared latent contributions
#' \eqn{(\boldsymbol\Lambda_B\boldsymbol\Lambda_B^\top)_{tt}} and
#' \eqn{(\boldsymbol\Lambda_W\boldsymbol\Lambda_W^\top)_{tt}}), use
#' [extract_repeatability()] instead.
#'
#' Internally profiles the linear contrast
#' \eqn{2 (\theta_{\text{diag},B,t} - \theta_{\text{diag},W,t}) =
#'      \log(\sigma^2_{\text{diag},B} / \sigma^2_{\text{diag},W})} via
#' [TMB::tmbprofile()] and back-transforms the bounds via
#' \eqn{\mathrm{plogis}}. Fast and accurate for that specific quantity.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param trait_idx Integer index of the trait (1-based). `NULL` (the
#'   default) returns CIs for all traits.
#' @param level Confidence level. Default 0.95.
#' @return A data frame with columns `trait`, `R` (point estimate),
#'   `lower`, `upper`, `method`.
#'
#' @section Boundary behaviour:
#' When the within-unit variance is near zero (R close to 1) the
#' constrained log-likelihood is flat as `theta_diag_W -> -Inf` and the
#' upper bound on R is reported as **1** (the natural boundary). Same
#' applies symmetrically for R close to 0 -> lower bound **0**. `NA` is
#' reserved for genuine profile failure (e.g. tmbprofile() error or too
#' few points to bracket the threshold).
#'
#' @keywords internal
#' @noRd
profile_ci_repeatability <- function(fit, trait_idx = NULL, level = 0.95) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  .temporal_assert_no_iid_inference(fit, "profile_ci_repeatability")
  ix_B <- .par_indices(fit, "theta_diag_B")
  ix_W <- .par_indices(fit, "theta_diag_W")
  if (length(ix_B) == 0L || length(ix_W) == 0L) {
    cli::cli_abort(c(
      "Repeatability requires both {.code theta_diag_B} and {.code theta_diag_W} in the fit.",
      "i" = "Refit with ordinary {.code latent(0 + trait | <unit>, d = K)} and {.code latent(0 + trait | <obs>, d = K)} tiers so each tier has default diagonal Psi.",
      ">" = "Use {.code indep(0 + trait | ...)} for standalone diagonal tiers."
    ))
  }
  T <- length(ix_B)
  trait_names <- levels(fit$data[[fit$trait_col]])
  if (is.null(trait_idx)) {
    trait_idx <- seq_len(T)
  }
  out_list <- vector("list", length(trait_idx))
  for (k in seq_along(trait_idx)) {
    t <- trait_idx[k]
    if (t < 1L || t > T) {
      cli::cli_abort("{.arg trait_idx} = {t} out of range [1, {T}].")
    }
    lc <- .zero_lincomb(fit)
    lc[ix_B[t]] <- 2
    lc[ix_W[t]] <- -2
    ## Transform: log(sigma2_B/sigma2_W) -> R = plogis(L)
    ci_log <- tmbprofile_wrapper(
      fit,
      lincomb = lc,
      level = level,
      transform = stats::plogis
    )
    out_list[[k]] <- data.frame(
      trait = trait_names[t],
      R = unname(ci_log["estimate"]),
      lower = unname(ci_log["lower"]),
      upper = unname(ci_log["upper"]),
      method = "profile",
      stringsAsFactors = FALSE,
      row.names = NULL
    )
  }
  do.call(rbind, out_list)
}

## ---- Phylogenetic signal H^2: exact profile (phylo_indep + indep) ----------
## H^2_t = P_t / (P_t + N_t), with P_t the whole phylogenetic variance of
## trait t (shared loadings plus phylogenetic Psi) and N_t the species-level
## non-phylogenetic variance.
##
## The model profiled here is a lone `phylo_indep()` whose only species-level
## companion is `indep(0 + trait | species)`. R/fit-multi.R stores a lone
## diagonal phylogenetic term in the phylo_rr slot with a diagonal loading
## matrix, so P_t = theta_rr_phy[t]^2 (the loading itself, not its log) and
## N_t = exp(2 * log-SD of the species variance). That log-SD is
## theta_diag_species[t] when `unit` is not the species column and
## theta_diag_B[t] when it is; `common = TRUE` leaves one value shared by all
## traits. The ratio is not a linear contrast of the fitted parameters, so the
## constraint H^2_t = q is imposed exactly by elimination: optimise over
## log|loading| and put
##   log-SD = log|loading| - qlogis(q) / 2.
## Terms that are not in H^2 (anything at the site level when `unit` is not
## the species column) stay free and do not affect the constraint.
##
## Every other model gets the Wald interval with its own label. In particular
## `use$phylo_diag` is TRUE only when the fit ALSO has shared phylogenetic
## loadings, so the former contrast `log_sd_phy_diag[t] - theta_diag_species[t]`
## always left the shared variance out of H^2 and must not come back.

## Species-level terms whose variance is in neither part of H^2, as they are
## written in a formula.
#' @keywords internal
#' @noRd
.phylo_signal_omitted_terms <- function(fit) {
  use <- fit$use
  species <- as.character(fit$cluster_col %||% fit$species_col)
  ## The grouping of each term of this kind that puts rows together exactly as
  ## the species column does, whatever its name.
  partition <- function(x) match(x, unique(x))
  on_species <- function(kind) {
    groups <- vapply(
      Filter(function(term) identical(term$kind, kind), fit$covstructs),
      function(term) paste(deparse(term$group), collapse = ""), character(1)
    )
    Filter(function(group) {
      identical(group, species) || (!is.null(fit$data[[group]]) &&
        identical(
          partition(fit$data[[group]]), partition(fit$data[[species]])
        ))
    }, groups)
  }
  intercepts <- on_species("re_int")
  c(
    if (isTRUE(use$propto)) "{.code phylo_scalar()}",
    if (length(intercepts) > 0L) paste0("{.code (1 | ", intercepts, ")}"),
    if (length(on_species("phylo_slope")) > 0L || isTRUE(use$phylo_latent_slope)) {
      "the phylogenetic random slope"
    },
    if (.phylo_signal_unit_is_cluster(fit) &&
          (isTRUE(use$rr_B_slope) || isTRUE(use$diag_B_slope))) {
      "the species-level random slope"
    }
  )
}

## Warn that the reported H^2 leaves out some species-level variance.
#' @keywords internal
#' @noRd
.phylo_signal_warn_omitted_terms <- function(fit) {
  terms <- .phylo_signal_omitted_terms(fit)
  if (length(terms) == 0L) {
    return(invisible(NULL))
  }
  cli::cli_warn(
    c(
      paste0(
        "The phylogenetic signal leaves out the variance of ",
        paste(terms, collapse = " and "), "."
      ),
      "i" = "{.field H2} compares only the phylogenetic and the other species-level variance that the model estimates for each trait. It is not a share of all species-level variance here."
    ),
    class = "gllvmTMB_phylo_signal_omitted_term"
  )
}

## Which parameters carry H^2 when the exact profile applies; NULL otherwise.
#' @keywords internal
#' @noRd
.phylo_signal_profile_route <- function(fit) {
  use <- fit$use
  if (length(.phylo_signal_omitted_terms(fit)) > 0L) {
    return(NULL)
  }
  lone_phylo_indep <-
    isTRUE(use$phylo_rr) &&
    isTRUE(use$phylo_unique) &&
    !isTRUE(use$phylo_diag)
  if (!lone_phylo_indep) {
    return(NULL)
  }
  ## The species-level non-phylogenetic log-SD. With `unit` on the species
  ## column the unit tier IS species-level, so a latent or slope term there
  ## is in H^2 (or beside it) and the fit goes to Wald.
  non_name <- NULL
  if (.phylo_signal_unit_is_cluster(fit)) {
    unit_extra <- isTRUE(use$rr_B) || isTRUE(use$lv_B) ||
      isTRUE(use$rr_B_slope) || isTRUE(use$diag_B_slope) ||
      isTRUE(use$diag_species)
    if (isTRUE(use$diag_B) && !unit_extra) {
      non_name <- "theta_diag_B"
    }
  } else if (isTRUE(use$diag_species)) {
    non_name <- "theta_diag_species"
  }
  if (is.null(non_name)) {
    return(NULL)
  }
  n_traits <- nlevels(fit$data[[fit$trait_col]])
  ix_phy <- .par_indices(fit, "theta_rr_phy")
  ix_non <- .par_indices(fit, non_name)
  if (length(ix_non) == 1L) {
    ## `indep(..., common = TRUE)`: one species variance for all traits.
    ix_non <- rep(ix_non, n_traits)
  }
  if (length(ix_phy) != n_traits || length(ix_non) != n_traits) {
    return(NULL)
  }
  ## The profiled ratio must be the reported H^2. Any variance this route does
  ## not know about shows up here as a mismatch and sends the fit to Wald.
  par <- fit$opt$par
  phy <- unname(par[ix_phy])^2
  ratio <- phy / (phy + exp(2 * unname(par[ix_non])))
  reported <- tryCatch(
    suppressMessages(extract_phylo_signal(fit))$H2,
    error = function(e) NULL
  )
  if (is.null(reported) || length(reported) != n_traits ||
        !all(is.finite(reported)) || max(abs(reported - ratio)) > 1e-6) {
    return(NULL)
  }
  list(ix_phy = ix_phy, ix_non = ix_non, H2 = reported)
}

## Lowest and highest H^2 the exact profile is evaluated at. A profile that
## has not crossed the cutoff by then reports the boundary 0 or 1.
.phylo_signal_profile_floor <- 1e-4

## Tolerances, all on the deviance or gradient scale of the constrained refit.
.phylo_signal_profile_tol <- list(
  ## nlminb can stop with "false convergence" at a true minimum, for example
  ## when the residual SD is held near zero and the likelihood is only accurate
  ## to about 1e-8. Such a refit counts only when every gradient element, per
  ## `.phylo_signal_units()` step and so free of the units of the response, is
  ## below this.
  gradient = 0.01,
  ## Two starts agree when their negative log-likelihoods differ by less.
  agree = 1e-5,
  ## A returned bound has |deviance - cutoff| below this.
  bound = 5e-4,
  ## A refit whose deviance is below minus this has a higher likelihood than
  ## the fitted model, so the fitted model is not at its maximum.
  below_fit = 0.01,
  ## A deviance below this at both ends of the range carries no information.
  flat = 1e-3
)

## Units of the response for each trait, and the size of a unit step for each
## fitted parameter. Loadings carry the units of the response and coefficients
## those of the response over the covariate; log-SDs carry none. A response with
## a log or logit link has no units, so its traits get 1.
#' @keywords internal
#' @noRd
.phylo_signal_units <- function(fit) {
  data <- fit$tmb_data
  n_traits <- nlevels(fit$data[[fit$trait_col]])
  trait <- data$trait_id + 1L
  seen <- data$is_y_observed == 1L
  trait_sd <- vapply(seq_len(n_traits), function(t) {
    rows <- trait == t & seen
    if (!any(rows) || any(data$family_id_vec[rows] != 0L)) {
      return(1)
    }
    sd_t <- stats::sd(data$y[rows])
    if (is.finite(sd_t) && sd_t > 0) sd_t else 1
  }, numeric(1))

  par_names <- names(fit$opt$par)
  step <- rep(1, length(par_names))
  typical <- exp(mean(log(trait_sd)))
  coefs <- which(par_names == "b_fix")
  if (length(coefs) == ncol(data$X_fix)) {
    step[coefs] <- vapply(seq_along(coefs), function(j) {
      x <- data$X_fix[, j]
      used <- x != 0
      if (!any(used)) {
        return(1)
      }
      exp(mean(log(trait_sd[trait[used]]))) / sqrt(mean(x[used]^2))
    }, numeric(1))
  }
  for (name in unique(grep("^theta_rr_", par_names, value = TRUE))) {
    ix <- which(par_names == name)
    ## Packed by the engine as the diagonal, then each column below it.
    rank <- which(vapply(seq_len(n_traits), function(d) {
      n_traits * d - d * (d - 1) / 2 == length(ix)
    }, logical(1)))
    step[ix] <- if (name == "theta_rr_phy" && length(ix) == n_traits) {
      trait_sd
    } else if (length(rank) == 1L) {
      trait_sd[c(seq_len(rank), unlist(lapply(seq_len(rank), function(k) {
        seq_len(n_traits)[seq_len(n_traits) > k]
      })))]
    } else {
      typical
    }
  }
  list(trait_sd = trait_sd, step = step)
}

## Species-level total variance of each trait as fitted, but not below a tenth
## of the variance of the response: a fit that never left its starting values
## has totals that are nowhere near the data.
#' @keywords internal
#' @noRd
.phylo_signal_totals <- function(par, loadings, log_sds, trait_sd) {
  pmax(par[loadings]^2 + exp(2 * par[log_sds]), trait_sd^2 / 10)
}

## With `indep(common = TRUE)` one species variance is shared by all traits, and
## the likelihood can have a separate maximum for each way of splitting the
## traits' totals. Starts for it run from well below the smallest total to above
## the largest in steps of at most a factor of three.
#' @keywords internal
#' @noRd
.phylo_signal_shared <- function(totals) {
  ends <- log(c(min(totals) / 50, 2 * max(totals)))
  exp(seq(ends[1], ends[2], length.out = ceiling(diff(ends) / log(3)) + 1))
}

## `par` with the size of each loading in `loadings` chosen for a given shared
## variance: the one of a few multiples of the trait's total with the lowest
## `nll(par)`. With a small shared variance the phylogeny alone must explain
## the species differences, which can take many times the fitted total.
#' @keywords internal
#' @noRd
.phylo_signal_share <- function(par, loadings, totals, nll) {
  par[loadings] <- sqrt(totals)
  for (j in seq_along(loadings)) {
    sizes <- sqrt(totals[j] * c(0.02, 0.3, 1, 5, 30))
    tried <- vapply(sizes, function(size) {
      par[loadings[j]] <- size
      nll(par)
    }, numeric(1))
    par[loadings[j]] <- sizes[which.min(tried)]
  }
  par
}

## Is there a higher likelihood than the fitted one? Asked only with
## `indep(common = TRUE)`, where the fit itself can stop at a lesser maximum
## that no refit near it reveals.
#' @keywords internal
#' @noRd
.phylo_signal_fit_beaten <- function(fit, route) {
  par_hat <- fit$opt$par
  loadings <- route$ix_phy
  log_sd <- unique(route$ix_non)
  if (length(log_sd) == length(loadings)) {
    return(FALSE)
  }
  obj <- fit$tmb_obj
  checkpoint <- .gllvmTMB_profile_tmb_checkpoint(obj)
  on.exit(.gllvmTMB_restore_profile_tmb_checkpoint(obj, checkpoint))
  units <- .phylo_signal_units(fit)
  totals <- .phylo_signal_totals(par_hat, loadings, log_sd, units$trait_sd)
  not_evaluable <- .Machine$double.xmax / 1e3
  fn <- function(free) {
    val <- tryCatch(obj$fn(free * units$step), error = function(e) NA_real_)
    if (is.finite(val)) val else not_evaluable
  }
  gr <- function(free) as.numeric(obj$gr(free * units$step)) * units$step
  for (shared in .phylo_signal_shared(totals)) {
    start <- par_hat
    start[log_sd] <- log(shared) / 2
    start <- .phylo_signal_share(
      start, loadings, totals, function(par) fn(par / units$step)
    )
    refit <- .phylo_signal_refit(start / units$step, fn, gr, not_evaluable)
    if (!is.null(refit) && 2 * (refit$value - fit$opt$objective) <
          -.phylo_signal_profile_tol$below_fit) {
      return(TRUE)
    }
  }
  FALSE
}

## Returns function(q, thorough = FALSE): the negative log-likelihood minimised
## under H^2_t = q, or NA when no start gave an acceptable refit. Every solution
## is kept, and the nearest one starts the next refit. `thorough = TRUE` also
## starts from the fitted model with collapsed variances opened up; when the
## starts disagree or fail, more are tried and the lowest value is kept.
#' @keywords internal
#' @noRd
.phylo_signal_constrained_nll <- function(fit, ix_phy, ix_non) {
  obj <- fit$tmb_obj
  par_hat <- fit$opt$par
  sgn <- if (par_hat[ix_phy] < 0) -1 else 1
  phy_hat <- par_hat[ix_phy]^2
  non_hat <- exp(2 * par_hat[ix_non])
  not_evaluable <- .Machine$double.xmax / 1e3
  solved_q <- numeric(0)
  solved_free <- list()

  units <- .phylo_signal_units(fit)
  loadings <- which(names(par_hat) == "theta_rr_phy")
  log_sds <- which(names(par_hat) == names(par_hat)[ix_non])
  this <- match(ix_phy, loadings)
  common <- length(log_sds) < length(loadings)
  totals <- .phylo_signal_totals(par_hat, loadings, log_sds, units$trait_sd)

  ## The fitted values with every collapsed variance opened up to half of its
  ## trait's total. The gradient is zero at a loading of zero, so an optimiser
  ## started there cannot leave it, but another trait's loading can move away
  ## from zero once H^2_t is held fixed.
  lifted <- par_hat
  low <- par_hat[loadings]^2 < totals / 2
  lifted[loadings[low]] <- sqrt(totals[low] / 2)
  if (!common) {
    lifted[log_sds] <- pmax(par_hat[log_sds], log(totals / 2) / 2)
  }
  for (name in setdiff(
    grep("^theta_diag_", names(par_hat), value = TRUE), names(par_hat)[ix_non]
  )) {
    ix <- which(names(par_hat) == name)
    lifted[ix] <- pmax(par_hat[ix], max(par_hat[ix]) - 2)
  }

  ## The optimiser works on parameters divided by their unit step, so that
  ## neither its path nor the gradient test depends on the units of the data.
  step <- units$step
  step[ix_phy] <- 1
  step <- step[-ix_non]

  function(q, thorough = FALSE) {
    checkpoint <- .gllvmTMB_profile_tmb_checkpoint(obj)
    on.exit(.gllvmTMB_restore_profile_tmb_checkpoint(obj, checkpoint))
    half_logit <- stats::qlogis(q) / 2
    ## `free` is the parameter vector without the species log-SD, holding
    ## log|loading| where the loading was, divided by `step`.
    expand <- function(free) {
      par <- par_hat
      par[-ix_non] <- free * step
      par[ix_non] <- par[ix_phy] - half_logit
      par[ix_phy] <- sgn * exp(par[ix_phy])
      par
    }
    fn <- function(free) {
      val <- tryCatch(obj$fn(expand(free)), error = function(e) NA_real_)
      if (is.finite(val)) val else not_evaluable
    }
    gr <- function(free) {
      par <- expand(free)
      g <- as.numeric(obj$gr(par))
      g[ix_phy] <- g[ix_phy] * par[ix_phy] + g[ix_non]
      g[-ix_non] * step
    }
    start_at <- function(par, phy) {
      par[ix_phy] <- log(phy) / 2
      par[-ix_non] / step
    }
    refits <- list()
    run <- function(starts) {
      for (start in starts) {
        if (all(is.finite(start))) {
          refits[[length(refits) + 1L]] <<-
            .phylo_signal_refit(start, fn, gr, not_evaluable)
        }
      }
    }
    accepted <- function() {
      Filter(function(r) r$ok, refits)
    }

    fitted_total <- q * (phy_hat + non_hat)
    nearest <- if (length(solved_q) > 0L) {
      which.min(abs(stats::qlogis(solved_q) - stats::qlogis(q)))
    }
    values <- function(x) vapply(x, `[[`, numeric(1), "value")
    if (is.null(nearest)) {
      run(list(start_at(par_hat, fitted_total)))
    } else {
      run(solved_free[nearest])
      if (thorough || length(accepted()) == 0L) {
        run(list(start_at(par_hat, fitted_total)))
      }
    }
    if (thorough || length(accepted()) == 0L) {
      run(list(start_at(lifted, q * totals[this])))
      good <- accepted()
      if (common) {
        ## Holding H^2_t moves every trait, so start from a range of shared
        ## variances.
        run(lapply(.phylo_signal_shared(totals), function(shared) {
          phy <- shared * q / (1 - q)
          par <- .phylo_signal_share(
            par_hat, loadings[-this], totals[-this],
            function(par) fn(start_at(par, phy))
          )
          start_at(par, phy)
        }))
      }
      if (length(good) < length(refits) || length(good) < 2L ||
            diff(range(values(good))) > .phylo_signal_profile_tol$agree) {
        run(list(
          start_at(par_hat, phy_hat),
          start_at(par_hat, non_hat * q / (1 - q))
        ))
      }
    }

    good <- accepted()
    if (length(good) == 0L) {
      return(NA_real_)
    }
    best <- good[[which.min(values(good))]]
    ## A failed refit that got lower shows that `best` is not the minimum.
    if (best$value - min(values(refits)) > .phylo_signal_profile_tol$bound / 2) {
      return(NA_real_)
    }
    if (q %in% solved_q) {
      solved_free[[which(solved_q == q)]] <<- best$free
    } else {
      solved_q <<- c(solved_q, q)
      solved_free <<- c(solved_free, list(best$free))
    }
    best$value
  }
}

## One constrained refit from one start: nlminb, then BFGS when nlminb does not
## report convergence. Returns list(value, free, ok), or NULL when nothing
## could be evaluated.
#' @keywords internal
#' @noRd
.phylo_signal_refit <- function(start, fn, gr, not_evaluable) {
  quiet <- function(expr) {
    tryCatch(
      withCallingHandlers(expr, warning = function(w) {
        if (grepl("NA/NaN", conditionMessage(w), fixed = TRUE)) {
          invokeRestart("muffleWarning")
        }
      }),
      error = function(e) NULL
    )
  }
  small_gradient <- function(free) {
    g <- quiet(gr(free))
    !is.null(g) && all(is.finite(g)) &&
      max(abs(g)) <= .phylo_signal_profile_tol$gradient
  }
  result <- NULL
  free <- start
  for (attempt in 1:2) {
    opt <- quiet(stats::nlminb(
      free, fn, gr, control = list(eval.max = 1000, iter.max = 1000)
    ))
    if (!is.null(opt) && opt$objective < not_evaluable) {
      free <- opt$par
      result <- list(value = opt$objective, free = free)
      result$ok <- identical(as.integer(opt$convergence), 0L) ||
        small_gradient(free)
      if (result$ok) {
        return(result)
      }
    }
    opt <- quiet(stats::optim(
      free, fn, gr, method = "BFGS",
      control = list(maxit = 1000, reltol = 1e-12)
    ))
    if (!is.null(opt) && opt$value < not_evaluable &&
          (is.null(result) || opt$value <= result$value)) {
      free <- opt$par
      result <- list(value = opt$value, free = free, ok = small_gradient(free))
      if (result$ok) {
        return(result)
      }
    }
  }
  result
}

## Exact profile bounds for one trait: list(lower, upper, reason). A bound that
## could not be established is NA, and `reason` says why.
#' @keywords internal
#' @noRd
.phylo_signal_profile_bounds <- function(fit, route, t, level) {
  floor <- .phylo_signal_profile_floor
  tol <- .phylo_signal_profile_tol
  missing_both <- function(reason) {
    list(lower = NA_real_, upper = NA_real_, reason = reason)
  }
  ref <- as.numeric(fit$opt$objective)
  checkpoint <- .gllvmTMB_profile_tmb_checkpoint(fit$tmb_obj)
  at_fit <- tryCatch(
    as.numeric(fit$tmb_obj$fn(fit$opt$par)), error = function(e) NA_real_
  )
  .gllvmTMB_restore_profile_tmb_checkpoint(fit$tmb_obj, checkpoint)
  if (!is.finite(at_fit) || 2 * abs(at_fit - ref) > tol$below_fit) {
    return(missing_both("other_objective"))
  }

  nll <- .phylo_signal_constrained_nll(fit, route$ix_phy[t], route$ix_non[t])
  lowest <- Inf
  deviance <- function(q, thorough = FALSE) {
    dev <- 2 * (nll(q, thorough) - ref)
    lowest <<- min(lowest, dev, na.rm = TRUE)
    dev
  }
  q_hat <- min(max(route$H2[t], floor), 1 - floor)
  cutoff <- 2 * .qchisq_threshold(level)
  dev_hat <- deviance(q_hat, thorough = TRUE)
  if (is.na(dev_hat) || dev_hat >= cutoff) {
    return(missing_both("refit_failed"))
  }
  lower <- .phylo_signal_profile_bound(deviance, q_hat, dev_hat, floor, cutoff)
  upper <- .phylo_signal_profile_bound(
    deviance, q_hat, dev_hat, 1 - floor, cutoff
  )
  if (lowest < -tol$below_fit) {
    return(missing_both("fit_not_at_maximum"))
  }
  if (!anyNA(c(lower, upper)) && lower <= floor && upper >= 1 - floor) {
    ends <- c(deviance(floor), deviance(1 - floor))
    if (!anyNA(ends) && max(ends) < tol$flat) {
      return(missing_both("flat"))
    }
  }
  if (!is.na(lower) && lower <= floor) lower <- 0
  if (!is.na(upper) && upper >= 1 - floor) upper <- 1
  list(
    lower = lower, upper = upper,
    reason = if (is.na(lower) || is.na(upper)) "refit_failed" else NA_character_
  )
}

## The value of H^2 between `q_hat` and `limit` where the constrained deviance
## equals `cutoff`; `limit` when the deviance is still within the cutoff there;
## NA when it cannot be established. Works on the logit scale with the square
## root of the deviance, which is close to linear. A value whose refit failed is
## stepped around and never interpolated over.
#' @keywords internal
#' @noRd
.phylo_signal_profile_bound <- function(deviance, q_hat, dev_hat, limit,
                                        cutoff) {
  tol <- .phylo_signal_profile_tol$bound
  root <- function(dev) sqrt(max(dev, 0))
  if (q_hat == limit) {
    return(limit)
  }
  inside <- stats::qlogis(q_hat)
  dev_inside <- dev_hat
  end <- stats::qlogis(limit)
  ## A value within the cutoff is conclusive from one start, because further
  ## starts can only lower it.
  dev_end <- deviance(limit)
  if (is.na(dev_end) || dev_end > cutoff) {
    dev_end <- deviance(limit, thorough = TRUE)
  }
  if (!is.na(dev_end) && dev_end <= cutoff) {
    return(limit)
  }
  outside <- end
  dev_outside <- dev_end
  if (is.na(dev_end)) {
    ## The limit itself cannot be evaluated: look for a crossing before it.
    steps <- inside + (end - inside) * c(0.05, 0.1, 0.2, 0.3, 0.45, 0.6, 0.8, 0.9)
    for (x in steps) {
      dev <- deviance(stats::plogis(x), thorough = TRUE)
      if (is.na(dev)) {
        next
      }
      if (dev > cutoff) {
        outside <- x
        dev_outside <- dev
        break
      }
      inside <- x
      dev_inside <- dev
    }
    if (is.na(dev_outside)) {
      return(NA_real_)
    }
  }
  far <- outside
  dev_far <- dev_outside
  thorough <- FALSE
  for (iter in seq_len(80L)) {
    if (iter == 21L && !thorough) {
      ## Refits from one start are switching between solutions.
      thorough <- TRUE
      outside <- far
      dev_outside <- dev_far
    }
    fraction <- (sqrt(cutoff) - root(dev_inside)) /
      (root(dev_outside) - root(dev_inside))
    fraction <- if (iter %% 4L == 0L) 0.5 else min(max(fraction, 0.02), 0.98)
    dev <- NA_real_
    for (f in c(fraction, 0.5, 0.3, 0.7, 0.1, 0.9)) {
      x <- inside + f * (outside - inside)
      dev <- deviance(stats::plogis(x), thorough = thorough)
      if (!is.na(dev)) {
        break
      }
    }
    if (is.na(dev)) {
      return(NA_real_)
    }
    if (abs(dev - cutoff) <= tol) {
      ## Accept only if no other start finds a lower value here. If one does,
      ## earlier values may be too high as well, so search again from the outer
      ## end with every start.
      dev <- deviance(stats::plogis(x), thorough = TRUE)
      if (is.na(dev)) {
        return(NA_real_)
      }
      if (abs(dev - cutoff) <= tol) {
        return(stats::plogis(x))
      }
      thorough <- TRUE
      outside <- far
      dev_outside <- dev_far
    }
    if (abs(outside - inside) < 1e-6) {
      ## The deviance jumps over the cutoff. That can be one start caught in a
      ## poor solution; with every start tried, there is no exact crossing.
      if (thorough) {
        return(NA_real_)
      }
      thorough <- TRUE
      outside <- far
      dev_outside <- dev_far
      next
    }
    if (dev > cutoff) {
      outside <- x
      dev_outside <- dev
    } else {
      inside <- x
      dev_inside <- dev
    }
  }
  NA_real_
}

## Bounds for the requested traits: list(lower, upper, reason), one value per
## trait. A fit that is not at its maximum gives a wrong cutoff for every trait,
## so evidence of that from any trait, requested or not, removes all bounds.
#' @keywords internal
#' @noRd
.phylo_signal_profile_all <- function(fit, route, trait_idx, level) {
  bounds <- lapply(trait_idx, function(t) {
    .phylo_signal_profile_bounds(fit, route, t, level)
  })
  out <- list(
    lower = vapply(bounds, `[[`, numeric(1), "lower"),
    upper = vapply(bounds, `[[`, numeric(1), "upper"),
    reason = vapply(bounds, `[[`, character(1), "reason")
  )
  not_at_maximum <- "fit_not_at_maximum" %in% out$reason ||
    (!"other_objective" %in% out$reason && .phylo_signal_fit_beaten(fit, route))
  for (t in setdiff(seq_along(route$H2), trait_idx)) {
    if (not_at_maximum) {
      break
    }
    ## The usual poor solution keeps a small phylogenetic variance where the
    ## maximum has none.
    nll <- .phylo_signal_constrained_nll(fit, route$ix_phy[t], route$ix_non[t])
    dev <- 2 * (nll(.phylo_signal_profile_floor) - fit$opt$objective)
    not_at_maximum <- isTRUE(dev < -.phylo_signal_profile_tol$below_fit)
  }
  if (not_at_maximum) {
    out$lower[] <- NA_real_
    out$upper[] <- NA_real_
    out$reason[] <- "fit_not_at_maximum"
  }
  out
}

## One warning for all bounds that could not be established.
#' @keywords internal
#' @noRd
.phylo_signal_warn_missing_bounds <- function(traits, reasons) {
  missing <- !is.na(reasons)
  if (!any(missing)) {
    return(invisible(NULL))
  }
  text <- c(
    other_objective = "the fit was not made by maximising the likelihood that is profiled here",
    refit_failed = "the refits with the signal held fixed did not converge near the limit",
    flat = "the likelihood is the same at every value of the signal, so the data hold no information about it",
    fit_not_at_maximum = "a refit with the signal held fixed has a higher likelihood than the fitted model, so the fitted model is not at its maximum"
  )
  lines <- vapply(unique(reasons[missing]), function(reason) {
    paste0(
      paste(traits[reasons %in% reason], collapse = ", "), ": ",
      text[[reason]], "."
    )
  }, character(1))
  not_at_maximum <- any(reasons[missing] == "fit_not_at_maximum")
  cli::cli_warn(
    c(
      "Some profile limits for phylogenetic signal could not be found and are {.code NA}.",
      stats::setNames(
        gsub("}", "}}", gsub("{", "{{", lines, fixed = TRUE), fixed = TRUE),
        rep("i", length(lines))
      ),
      if (not_at_maximum) {
        c(">" = "Refit from several starting points with {.code control = gllvmTMBcontrol(n_init = 10)}, then ask for the interval again. This does not always find the maximum. If the values of the response are very large or very small, divide them by their standard deviation first; the signal does not depend on their units.")
      },
      ">" = "{.code confint(fit, parm = \"phylo_signal\", method = \"wald\")} and {.code method = \"bootstrap\"} do not use these refits, but their coverage has not been established."
    ),
    class = "gllvmTMB_phylo_signal_profile_incomplete"
  )
}

## Why there is no profile for this model; a cli string.
#' @keywords internal
#' @noRd
.phylo_signal_no_profile_reason <- function(fit) {
  terms <- .phylo_signal_omitted_terms(fit)
  paste0(
    "A profile-likelihood interval for phylogenetic signal is available only ",
    "when {.code phylo_indep(0 + trait | species)} and ",
    "{.code indep(0 + trait | species)} are the only species-level terms.",
    if (length(terms) > 0L) {
      paste0(" This model also has ", paste(terms, collapse = " and "), ".")
    }
  )
}

#' Confidence interval for per-trait phylogenetic signal H^2
#'
#' Phylogenetic signal is
#' \eqn{H^2_t = P_t / (P_t + N_t)}, where \eqn{P_t} is all the phylogenetic
#' variance that the model estimates for trait \eqn{t} itself (shared
#' `phylo_latent()` loadings plus the phylogenetic `Psi`) and \eqn{N_t} is its
#' non-phylogenetic variance at the species level. The variance of a
#' `phylo_scalar()`, `(1 | species)` or random-slope term is in neither, and a
#' warning says so. The interval is always for this \eqn{H^2_t}, the value that
#' [extract_phylo_signal()] reports.
#'
#' A profile-likelihood interval is computed when
#' `phylo_indep(0 + trait | species)` and `indep(0 + trait | species)` are
#' the only species-level terms. The fit may have site-level terms, `unit`
#' may or may not be the species column, and `indep()` may use
#' `common = TRUE`. There \eqn{H^2_t} depends on two parameters, and
#' the model is refitted with \eqn{H^2_t} held exactly at each candidate
#' value. A bound is 0 or 1 when the likelihood does not rule out that end.
#' A bound is `NA`, with a warning that gives the reason, when the refits
#' near it do not converge, when they show that the fitted model is not at
#' its maximum (a fit that never left its starting values, for example), or
#' when the likelihood is the same at every value of \eqn{H^2_t}.
#'
#' The limits do not change with the units of the response, as long as the model
#' itself fits well in those units. If the SD of the response is very small
#' (below about 1e-5) or very large, divide the response by its SD first.
#'
#' With `common = TRUE` the likelihood can have several maxima. The refits
#' start from a range of shared variances, but a better solution can still be
#' missed, and a limit would then be too close to the estimate.
#'
#' With few species, limits from maximum likelihood cover less often than their
#' level says, and most misses are intervals that lie too low. All figures here
#' come from small simulations with 5 sites and true \eqn{H^2} of 0.71, 0.56
#' and 0.25. In 339 datasets with 40 species and an observation-level
#' `latent()`, 95% intervals held the true value in 87%, 79% and 94% of the
#' datasets. For a Gaussian fit, `REML = TRUE` in [gllvmTMB()] largely repairs
#' this: a separate REML likelihood, applied to the same simulated data one
#' trait at a time, gave 95.6%, 95.3% and 98.5%. More species help only slowly.
#' In simulations of one trait at a time (about 1900 datasets for each number of
#' species, coalescent trees), maximum likelihood covered 86%, 84% and 94% with
#' 40 species, 89%, 89% and 82% with 100, and 93%, 92% and 87% with 400. REML
#' covered 92% to 98% with 40 to 400 species.
#'
#' For every other model, including
#' `phylo_latent(species, d, unique = TRUE)` with
#' `indep(0 + trait | species)`, no profile is available. The function says
#' so and returns the delta-method Wald interval, labelled
#' `method = "wald(numeric)"`. The same happens in the rare fit that holds a
#' species variance fixed instead of estimating it. Use
#' `confint(fit, parm = "phylo_signal", method = "bootstrap")` for a
#' parametric-bootstrap interval; its coverage has not been established.
#'
#' New structured source attenuation is excluded: this source-allocation
#' interval does not account for rho. Use [extract_Sigma()] for point trait
#' covariance and source-strength metadata.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param trait_idx Integer index of the trait, or `NULL` for all.
#' @param level Confidence level. Default 0.95.
#' @return A data frame with columns `trait`, `H2`, `lower`, `upper`,
#'   `method`. `method` is `"profile"` or `"wald(numeric)"`. A profile bound
#'   that could not be found is `NA`.
#'
#' @keywords internal
#' @export
profile_ci_phylo_signal <- function(fit, trait_idx = NULL, level = 0.95) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  .temporal_assert_no_iid_inference(fit, "profile_ci_phylo_signal")
  .structured_rho_source_allocation_assert(fit, "profile_ci_phylo_signal")
  .gllvmTMB_mspl_assert_inference(fit, "profile_ci_phylo_signal")
  .gllvmTMB_require_unweighted_inference(fit, "profile_ci_phylo_signal")
  has_phy <- isTRUE(fit$use$phylo_rr) || isTRUE(fit$use$phylo_diag)
  if (!has_phy) {
    cli::cli_abort(c(
      "Phylogenetic signal requires a phylogenetic component.",
      "i" = "Refit with {.code phylo_latent()}."
    ))
  }
  trait_names <- levels(fit$data[[fit$trait_col]])
  T <- length(trait_names)
  if (is.null(trait_idx)) {
    trait_idx <- seq_len(T)
  }

  route <- .phylo_signal_profile_route(fit)
  if (!is.null(route)) {
    out_list <- vector("list", length(trait_idx))
    bounds <- .phylo_signal_profile_all(fit, route, trait_idx, level)
    for (k in seq_along(trait_idx)) {
      t <- trait_idx[k]
      out_list[[k]] <- data.frame(
        trait = trait_names[t],
        H2 = route$H2[t],
        lower = bounds$lower[k],
        upper = bounds$upper[k],
        method = "profile",
        stringsAsFactors = FALSE,
        row.names = NULL
      )
    }
    .phylo_signal_warn_missing_bounds(trait_names[trait_idx], bounds$reason)
    return(do.call(rbind, out_list))
  }

  cli::cli_inform(c(
    .phylo_signal_no_profile_reason(fit),
    "i" = "Returning the delta-method Wald interval for the reported H^2, labelled {.code method = \"wald(numeric)\"}.",
    ">" = "Use {.code confint(fit, parm = \"phylo_signal\", method = \"bootstrap\")} for a parametric-bootstrap interval."
  ))
  .phylo_signal_wald_ci(fit, trait_idx = trait_idx, level = level)
}

## ---- Lagrange-style fix-and-refit penalty driver --------------------------
## Given a target function `target_fn(par, fit) -> scalar` and a candidate
## value q_0, refit the model with a quadratic penalty
##   penalised_nll(par) = nll(par) + lambda * (target_fn(par, fit) - q_0)^2
## warm-started from the joint MLE. lambda is taken large enough to enforce
## the constraint to numerical precision (default 1e8). Returns the
## constrained -log-likelihood (the inner-max value).

## The constraint tolerance this route accepts. The stated reason the public
## nonlinear-profile routes were withdrawn is that a penalty "could accept loose
## constraints and unconverged refits" (R/extractors.R:264) -- this constant is
## HOW loose, and for a target on [0, 1] such as communality it is 5% of the
## whole parameter range. Named rather than inlined so it is greppable and can
## be reported. See issue #813.
.fix_and_refit_constraint_tol <- 0.05

#' @keywords internal
#' @noRd
.fix_and_refit_nll <- function(
  fit,
  target_fn,
  q_0,
  lambda = 1e6,
  target_grad = NULL,
  control = list(eval.max = 100, iter.max = 100, rel.tol = 1e-7),
  .details = FALSE
) {
  ## `.details = TRUE` returns the ACHIEVED target value and the constrained
  ## refit's convergence status alongside the nll, instead of collapsing every
  ## failure mode to a bare NA. Both were already computed here and thrown
  ## away, which is why the stated withdrawal reason could not be checked from
  ## any output at all (issue #813, step 1). The default path returns the same
  ## bare numeric it always did, so no existing caller changes behaviour.
  detail <- function(nll, achieved = NA_real_, converged = NA, status) {
    if (!.details) {
      return(nll)
    }
    list(
      nll = nll,
      achieved = achieved,
      constraint_error = if (is.na(achieved)) NA_real_ else achieved - q_0,
      converged = converged,
      status = status
    )
  }
  obj <- fit$tmb_obj
  profile_checkpoint <- .gllvmTMB_profile_tmb_checkpoint(obj)
  on.exit(
    .gllvmTMB_restore_profile_tmb_checkpoint(obj, profile_checkpoint),
    add = TRUE
  )
  par0 <- fit$opt$par
  ## Penalised NLL
  fn_pen <- function(par) {
    val <- tryCatch(obj$fn(par), error = function(e) NA_real_)
    if (is.na(val) || !is.finite(val)) {
      return(.Machine$double.xmax / 1e3)
    }
    q <- as.numeric(target_fn(par, fit))
    if (is.na(q) || !is.finite(q)) {
      return(.Machine$double.xmax / 1e3)
    }
    val + lambda * (q - q_0)^2
  }
  ## When the caller supplies an analytic gradient of the target quantity, drive
  ## nlminb with the exact penalised gradient (TMB's own gradient + the penalty
  ## term) instead of finite-differencing the whole objective -- an order-of-
  ## magnitude speedup for derived-quantity profiles. Falls back to finite
  ## differences when target_grad is NULL (existing behaviour for other profiles).
  gr_pen <- if (is.null(target_grad)) {
    NULL
  } else {
    function(par) {
      g <- tryCatch(as.numeric(obj$gr(par)), error = function(e) NULL)
      q <- as.numeric(target_fn(par, fit))
      dq <- tryCatch(as.numeric(target_grad(par, fit)), error = function(e) NULL)
      if (is.null(g) || is.null(dq) || anyNA(g) || anyNA(dq) ||
            is.na(q) || !is.finite(q)) {
        return(rep(0, length(par)))
      }
      g + 2 * lambda * (q - q_0) * dq
    }
  }
  opt_pen <- tryCatch(
    stats::nlminb(
      start = par0, objective = fn_pen, gradient = gr_pen, control = control
    ),
    error = function(e) {
      NULL
    }
  )
  if (is.null(opt_pen) || !is.finite(opt_pen$objective)) {
    return(detail(NA_real_, status = "refit_failed"))
  }
  refit_converged <- isTRUE(identical(as.integer(opt_pen$convergence), 0L))
  ## Pull the underlying NLL at the constrained optimum (sans penalty)
  par_hat <- opt_pen$par
  q_hat_ach <- as.numeric(target_fn(par_hat, fit))
  ## If the constraint wasn't met to reasonable precision, the penalty
  ## was too small or the optimum was elsewhere; flag and return NA.
  if (is.na(q_hat_ach) || abs(q_hat_ach - q_0) > .fix_and_refit_constraint_tol) {
    return(detail(
      NA_real_,
      achieved = q_hat_ach,
      converged = refit_converged,
      status = "constraint_missed"
    ))
  }
  nll_at_constraint <- tryCatch(obj$fn(par_hat), error = function(e) NA_real_)
  if (is.na(nll_at_constraint) || !is.finite(nll_at_constraint)) {
    return(detail(
      NA_real_,
      achieved = q_hat_ach,
      converged = refit_converged,
      status = "nll_nonfinite"
    ))
  }
  detail(
    nll_at_constraint,
    achieved = q_hat_ach,
    converged = refit_converged,
    status = "ok"
  )
}

## ---- Generic profile CI via fix-and-refit + uniroot ----------------------
## Run the penalty-based refit at a small grid + uniroot, returning the
## CI bounds where 2*(L_max - L_constrained) = qchisq(level, 1).

#' @keywords internal
#' @noRd
.profile_ci_via_refit <- function(
  fit,
  target_fn,
  q_hat,
  level = 0.95,
  crit = NULL,
  target_grad = NULL,
  q_lo_hint = NULL,
  q_hi_hint = NULL,
  q_lo_floor = -Inf,
  q_hi_ceiling = Inf,
  lambda = 1e6,
  max_expand = 8L,
  root_tol = 0.005,
  root_maxiter = 25L
) {
  ## Default reference is chi-square_1 (on the L_max - L_c scale). The internal
  ## B_lv prototype can pass an explicit t-sensitivity cutoff, but that route is
  ## not exported or taught.
  if (is.null(crit)) crit <- .qchisq_threshold(level)
  mle_val <- as.numeric(fit$opt$objective)
  ## Build a fast deviance-excess function for uniroot
  excess <- function(q_0) {
    nll <- .fix_and_refit_nll(
      fit, target_fn, q_0, lambda = lambda, target_grad = target_grad
    )
    if (is.na(nll)) {
      return(NA_real_)
    }
    (nll - mle_val) - crit
  }
  ## Default search ranges: spread out from q_hat
  if (is.null(q_lo_hint)) {
    q_lo_hint <- q_hat - 0.3
  }
  if (is.null(q_hi_hint)) {
    q_hi_hint <- q_hat + 0.3
  }

  interp_root <- function(q_in, e_in, q_out, e_out) {
    vals <- c(q_in, e_in, q_out, e_out)
    if (!all(is.finite(vals)) || e_out == e_in) {
      return(q_out)
    }
    q_in + (0 - e_in) * (q_out - q_in) / (e_out - e_in)
  }

  root_between <- function(q_in, q_out, e_in, e_out) {
    bound <- tryCatch(
      stats::uniroot(
        excess,
        interval = sort(c(q_in, q_out)),
        extendInt = "no",
        tol = root_tol,
        maxiter = root_maxiter
      )$root,
      error = function(e) NA_real_
    )
    if (is.finite(bound)) {
      return(bound)
    }
    ## Rough non-Gaussian surfaces can contain isolated failed constrained
    ## refits inside an otherwise valid bracket. Keep the bound finite by
    ## interpolating between the two finite endpoints, mirroring the profile
    ## curve inverter's finite-point rule.
    interp_root(q_in, e_in, q_out, e_out)
  }

  ## Bracket on each side with a finite probe ledger. Isolated constrained
  ## refit failures are skipped rather than allowed to erase a later valid
  ## crossing. If finite probes reach the parameter floor/ceiling and the
  ## profile still has not crossed the chi-square threshold, the bound IS the
  ## parameter boundary (matches `.profile_bounds()` boundary semantics).
  find_bound <- function(direction) {
    if (direction == "lower") {
      step <- (q_hat - q_lo_hint)
      sign <- -1
      lim <- q_lo_floor
    } else {
      step <- (q_hi_hint - q_hat)
      sign <- 1
      lim <- q_hi_ceiling
    }
    step <- abs(step)
    if (!is.finite(step) || step <= 0) {
      step <- 0.3
    }

    max_expand <- as.integer(max_expand)
    if (is.na(max_expand) || max_expand < 1L) {
      max_expand <- 1L
    }
    trials <- q_hat + sign * step * (1.6 ^ seq.int(0L, max_expand - 1L))
    if (direction == "lower") {
      if (is.finite(lim)) {
        trials <- pmax(trials, lim)
        trials <- c(trials, lim)
      }
    } else if (is.finite(lim)) {
      trials <- pmin(trials, lim)
      trials <- c(trials, lim)
    }
    trials <- unique(trials)

    q_inside <- q_hat
    e_inside <- -crit
    finite_probe_seen <- FALSE

    for (trial in trials) {
      e_trial <- excess(trial)
      if (is.na(e_trial) || !is.finite(e_trial)) {
        next
      }
      finite_probe_seen <- TRUE
      if (e_trial >= 0) {
        return(root_between(q_inside, trial, e_inside, e_trial))
      }
      q_inside <- trial
      e_inside <- e_trial
    }

    ## Iterations exhausted or the finite boundary was reached. If at least
    ## one constrained refit on this side was valid, report the natural
    ## boundary for a flat/one-sided profile. With no finite probe beyond the
    ## MLE, report NA because the side genuinely failed.
    if (finite_probe_seen && is.finite(lim)) {
      return(lim)
    }
    NA_real_
  }
  lo <- find_bound("lower")
  hi <- find_bound("upper")
  list(lower = lo, upper = hi, estimate = q_hat)
}

## ---- Communality: fix-and-refit profile -----------------------------------
## c2_t = (Lambda Lambda^T)_tt / Sigma_tt
## Profile via fix-and-refit. Slow (one nlminb per uniroot step).

#' Profile-likelihood CI for per-trait communality
#'
#' Communality \eqn{c^2_t = (\Lambda \Lambda^\top)_{tt} / \Sigma_{tt}} is
#' the proportion of trait \eqn{t}'s variance attributable to shared
#' factors. We compute its CI by Lagrange-style fix-and-refit: at each
#' candidate \eqn{c^2_0}, refit with a quadratic penalty enforcing
#' \eqn{c^2_t(\hat\theta) = c^2_0}, find the constrained -loglik, and
#' use [stats::uniroot()] to locate values where the deviance crosses
#' \eqn{\chi^2_1(\text{level})}.
#'
#' This mirrors the McCune/Nakagawa `coxme_icc_ci()` pattern but
#' warm-starts the inner optim from the joint MLE in TMB's C++.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param level Confidence level. Default 0.95.
#' @param tier `"unit"`, `"unit_obs"`, or `"phy"`. Legacy aliases `"B"` and
#'   `"W"` are accepted.
#' @param trait_idx Integer index of trait, or `NULL` for all.
#' @return A data frame with columns `trait`, `tier`, `c2`, `lower`,
#'   `upper`, `method`.
#'
#' @keywords internal
#' @noRd
profile_ci_communality <- function(
  fit,
  tier = c("unit", "unit_obs", "phy", "B", "W"),
  trait_idx = NULL,
  level = 0.95
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  .gllvmTMB_refuse_nested_inference(fit, "profile_ci_communality")
  .temporal_assert_no_iid_inference(fit, "profile_ci_communality")
  tier <- match.arg(tier)
  tier <- .normalise_level(tier, arg_name = "tier")
  rr_used <- switch(
    tier,
    B = isTRUE(fit$use$rr_B),
    W = isTRUE(fit$use$rr_W),
    phy = isTRUE(fit$use$phylo_rr),
    FALSE
  )
  diag_used <- switch(
    tier,
    B = isTRUE(fit$use$diag_B),
    W = isTRUE(fit$use$diag_W),
    phy = isTRUE(fit$use$phylo_diag),
    FALSE
  )
  if (!rr_used) {
    cli::cli_abort(
      "Communality at tier {.val {tier}} requires a shared latent term in the fit."
    )
  }
  trait_names <- levels(fit$data[[fit$trait_col]])
  T <- length(trait_names)
  if (is.null(trait_idx)) {
    trait_idx <- seq_len(T)
  }

  ## Point estimate
  c2_pt <- extract_communality(fit, level = tier)
  if (is.null(c2_pt)) {
    cli::cli_abort(
      "Could not compute communality point estimate at tier {.val {tier}}."
    )
  }

  ## Per-trait target function: re-build Lambda from theta_rr_<tier> and
  ## sigma2_t from theta_diag_<tier>; return c2_t.
  par_names <- names(fit$opt$par)
  rr_name <- switch(
    tier,
    B = "theta_rr_B",
    W = "theta_rr_W",
    phy = "theta_rr_phy"
  )
  diag_name <- switch(
    tier,
    B = "theta_diag_B",
    W = "theta_diag_W",
    phy = "log_sd_phy_diag"
  )
  ix_rr <- which(par_names == rr_name)
  ix_diag <- which(par_names == diag_name)
  if (length(ix_rr) == 0L || length(ix_diag) == 0L) {
    cli::cli_abort(c(
      "Communality profiling requires a shared latent tier with an explicit diagonal Psi component at tier {.val {tier}}.",
      "i" = "Ordinary {.code latent()} includes {.code Psi} by default. For phylogenetic communality, use the folded {.code phylo_latent(..., unique = TRUE)} contract."
    ))
  }
  d_tier <- switch(
    tier,
    B = fit$d_B,
    W = fit$d_W,
    phy = fit$d_phy
  )
  n_traits <- length(ix_diag)
  ## Length expected for theta_rr: n_traits * d - d*(d-1)/2 (lower-tri packed)
  expected_nt <- n_traits * d_tier - d_tier * (d_tier - 1) / 2
  if (length(ix_rr) != expected_nt) {
    cli::cli_abort(
      "theta_rr_{tier} has length {length(ix_rr)} but expected {expected_nt}."
    )
  }

  build_Lambda <- function(theta_rr, p, rank) {
    L <- matrix(0, p, rank)
    if (length(theta_rr) == 0L || rank == 0L) {
      return(L)
    }
    lam_diag <- theta_rr[seq_len(rank)]
    lam_lower <- theta_rr[-seq_len(rank)]
    ## Diagonal entries
    for (j in seq_len(rank)) {
      L[j, j] <- lam_diag[j]
    }
    ## Strict-lower entries packed column by column (column j has p-j
    ## entries at rows j+1, ..., p), matching the engine's TMB packing.
    idx <- 1L
    for (j in seq_len(rank)) {
      if (j < p) {
        for (i in (j + 1L):p) {
          if (idx <= length(lam_lower)) {
            L[i, j] <- lam_lower[idx]
          }
          idx <- idx + 1L
        }
      }
    }
    L
  }

  out_list <- vector("list", length(trait_idx))
  for (k in seq_along(trait_idx)) {
    t <- trait_idx[k]
    target_fn <- function(par, fit) {
      th_rr <- par[ix_rr]
      th_diag <- par[ix_diag]
      L <- build_Lambda(th_rr, p = n_traits, rank = d_tier)
      LLt <- L %*% t(L)
      shared <- LLt[t, t]
      sigma2 <- exp(2 * th_diag[t])
      total <- shared + sigma2
      if (total <= 0) {
        return(NA_real_)
      }
      shared / total
    }
    q_hat <- c2_pt[t]
    bounds <- .profile_ci_via_refit(
      fit,
      target_fn,
      q_hat,
      level = level,
      q_lo_hint = max(q_hat - 0.3, 0.001),
      q_hi_hint = min(q_hat + 0.3, 0.999),
      q_lo_floor = 0.001,
      q_hi_ceiling = 0.999
    )
    out_list[[k]] <- data.frame(
      trait = trait_names[t],
      tier = tier,
      c2 = q_hat,
      lower = bounds$lower,
      upper = bounds$upper,
      method = "profile",
      stringsAsFactors = FALSE,
      row.names = NULL
    )
  }
  do.call(rbind, out_list)
}

## ---- Total unit variance: shared builder + profile + delta-Wald -----------
## V_t = (Lambda Lambda^T)_tt + psi_t^2 = diag(Sigma_unit)_t, the per-trait total
## variance at a covariance tier -- the rotation-INVARIANT, bounded, right-
## skewed location-axis variance component whose percentile-bootstrap interval
## under-covers (misses are "truth above upper"). `.total_variance_spec()` is the
## SINGLE source of truth for V_t and its exact gradient, so the penalty-profile
## route (`.profile_ci_total_variance`, always route-only) and the delta-method
## log-SD Wald (`.wald_ci_total_variance_logsd`, a diagnostic companion) target
## the IDENTICAL functional. psi is reconstructed through `.expand_mapped_diag`
## so mapped-off single-trial-binary psi (issue #717) is handled, not misindexed;
## the theta_rr -> Lambda packing is LINEAR, so d vec(Lambda)/d theta_rr is a
## constant 0/1 map obtained once via build_Lambda on basis vectors (no hand-
## derived packing-index arithmetic).
#' @keywords internal
#' @noRd
.total_variance_spec <- function(
  fit,
  tier = c("unit", "unit_obs", "phy", "B", "W")
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  tier <- match.arg(tier)
  tier <- .normalise_level(tier, arg_name = "tier")

  par_names <- names(fit$opt$par)
  rr_name <- switch(tier, B = "theta_rr_B", W = "theta_rr_W", phy = "theta_rr_phy")
  diag_name <- switch(
    tier,
    B = "theta_diag_B",
    W = "theta_diag_W",
    phy = "log_sd_phy_diag"
  )
  d_tier <- switch(tier, B = fit$d_B, W = fit$d_W, phy = fit$d_phy)

  ix_rr <- which(par_names == rr_name)
  ix_diag <- which(par_names == diag_name)
  if (length(ix_rr) == 0L && length(ix_diag) == 0L) {
    cli::cli_abort(
      "Total-variance intervals at tier {.val {tier}} need a latent and/or diagonal component in the fit."
    )
  }
  ## V_t is CONTRACTUALLY (Lambda Lambda^T)_tt + psi_t^2. When the tier carries
  ## loadings but no diagonal component there is no psi_t^2 to add, and every psi
  ## term below silently evaluates to zero -- so both routes keep reporting, but
  ## they report Sigma_tt under the name V_t. That silent substitution produced a
  ## confidently wrong coverage curve (0.517 -> 0.300 -> 0.096) whose
  ## point-estimate gaps tracked the planted psi_t^2 almost exactly. Refuse the fit
  ## rather than quietly change the estimand.
  if (length(ix_diag) == 0L) {
    cli::cli_abort(c(
      "Total-variance intervals at tier {.val {tier}} need the diagonal component {.val {diag_name}}, which this fit does not carry.",
      "x" = "V_t = (Lambda Lambda^T)_tt + psi_t^2; without {.val {diag_name}} the psi_t^2 term is identically zero, so V_t would silently reduce to Sigma_tt.",
      "i" = "Fit the tier with {.code unique = TRUE} so psi_t is estimated, or target Sigma_tt directly if that is the intended estimand."
    ))
  }

  trait_names <- levels(fit$data[[fit$trait_col]])
  n_traits <- length(trait_names)
  if (n_traits == 0L) {
    n_traits <- length(ix_diag)
  }

  has_rr <- length(ix_rr) > 0L
  rank <- if (has_rr) as.integer(d_tier) else 0L

  build_Lambda <- function(theta_rr, p, rank) {
    L <- matrix(0, p, rank)
    if (length(theta_rr) == 0L || rank == 0L) {
      return(L)
    }
    lam_diag <- theta_rr[seq_len(rank)]
    lam_lower <- theta_rr[-seq_len(rank)]
    for (j in seq_len(rank)) {
      L[j, j] <- lam_diag[j]
    }
    idx <- 1L
    for (j in seq_len(rank)) {
      if (j < p) {
        for (i in (j + 1L):p) {
          if (idx <= length(lam_lower)) {
            L[i, j] <- lam_lower[idx]
          }
          idx <- idx + 1L
        }
      }
    }
    L
  }

  ## Constant linear map d vec(Lambda)/d theta_rr as 0/1 basis matrices.
  basis_L <- if (has_rr) {
    lapply(seq_along(ix_rr), function(m) {
      e <- numeric(length(ix_rr))
      e[m] <- 1
      build_Lambda(e, p = n_traits, rank = rank)
    })
  } else {
    list()
  }

  ## trait -> free theta_diag par index (for the psi gradient term); NA if the
  ## trait's psi is mapped off / pinned (no free parameter to differentiate).
  diag_map <- fit$tmb_map[[diag_name]]
  diag_free_for_trait <- function(t) {
    if (length(ix_diag) == 0L) {
      return(NA_integer_)
    }
    if (is.null(diag_map)) {
      if (length(ix_diag) == n_traits) {
        return(ix_diag[t])
      }
      if (length(ix_diag) == 1L) {
        return(ix_diag[1L])
      }
      return(NA_integer_)
    }
    lvl <- as.integer(diag_map)
    if (
      t > length(lvl) || is.na(lvl[t]) || lvl[t] < 1L || lvl[t] > length(ix_diag)
    ) {
      return(NA_integer_)
    }
    ix_diag[lvl[t]]
  }

  psi_full <- function(par) {
    if (length(ix_diag) == 0L) {
      return(rep(0, n_traits))
    }
    exp(2 * .expand_mapped_diag(fit, diag_name, par[ix_diag], n_traits))
  }

  V_of_par <- function(par, t) {
    llt <- if (has_rr) {
      sum(build_Lambda(par[ix_rr], p = n_traits, rank = rank)[t, ]^2)
    } else {
      0
    }
    psi_t <- if (length(ix_diag) > 0L) psi_full(par)[t] else 0
    llt + psi_t
  }

  ## Exact natural-scale gradient dV_t/dpar over the fit$opt$par vector.
  dV_dpar <- function(par, t) {
    g <- numeric(length(par))
    if (has_rr) {
      Lt <- build_Lambda(par[ix_rr], p = n_traits, rank = rank)[t, ]
      for (m in seq_along(ix_rr)) {
        contrib <- 2 * sum(Lt * basis_L[[m]][t, ])
        if (contrib != 0) {
          g[ix_rr[m]] <- contrib
        }
      }
    }
    di <- diag_free_for_trait(t)
    if (!is.na(di)) {
      g[di] <- g[di] + 2 * psi_full(par)[t]
    }
    g
  }

  list(
    tier = tier,
    n_traits = n_traits,
    trait_names = trait_names,
    ix_rr = ix_rr,
    ix_diag = ix_diag,
    has_rr = has_rr,
    V_of_par = V_of_par,
    dV_dpar = dV_dpar
  )
}

## Route A -- ROUTE-ONLY PENALTY-PROFILE APPROXIMATION on log(V_t).
## Profiled on the LOG scale (transformation-invariant, so an identical interval
## to profiling V_t directly) which makes the fixed `.fix_and_refit_nll`
## constraint tolerance act as a relative tolerance and maps V_t -> 0 to
## q -> -Inf cleanly. `crit` is chi-square_1 (NOT the `.qt_threshold` sensitivity
## cutoff). The analytic `target_grad` (mandatory for the fix-and-refit speedup)
## is dV/dpar / V from the shared spec.
#' @keywords internal
#' @noRd
.profile_ci_total_variance <- function(
  fit,
  tier = c("unit", "unit_obs", "phy", "B", "W"),
  trait_idx = NULL,
  level = 0.95
) {
  spec <- .total_variance_spec(fit, tier)
  if (is.null(trait_idx)) {
    trait_idx <- seq_len(spec$n_traits)
  }
  out_list <- vector("list", length(trait_idx))
  for (k in seq_along(trait_idx)) {
    t <- trait_idx[k]
    target_fn <- function(par, fit) {
      V <- spec$V_of_par(par, t)
      if (is.na(V) || V <= 0) {
        return(NA_real_)
      }
      log(V)
    }
    target_grad <- function(par, fit) {
      V <- spec$V_of_par(par, t)
      if (is.na(V) || V <= 0) {
        return(numeric(length(par)))
      }
      spec$dV_dpar(par, t) / V
    }
    V_hat <- spec$V_of_par(fit$opt$par, t)
    if (is.na(V_hat) || V_hat <= 0) {
      out_list[[k]] <- data.frame(
        trait = spec$trait_names[t], tier = spec$tier, estimate = NA_real_,
        lower = NA_real_, upper = NA_real_, method = "profile",
        stringsAsFactors = FALSE, row.names = NULL
      )
      next
    }
    q_hat <- log(V_hat)
    bounds <- .profile_ci_via_refit(
      fit, target_fn, q_hat, level = level, target_grad = target_grad,
      q_lo_hint = q_hat - 0.35, q_hi_hint = q_hat + 0.35,
      q_lo_floor = q_hat - 15, q_hi_ceiling = q_hat + 15
    )
    out_list[[k]] <- data.frame(
      trait = spec$trait_names[t], tier = spec$tier, estimate = V_hat,
      lower = if (is.na(bounds$lower)) NA_real_ else exp(bounds$lower),
      upper = if (is.na(bounds$upper)) NA_real_ else exp(bounds$upper),
      method = "profile", stringsAsFactors = FALSE, row.names = NULL
    )
  }
  do.call(rbind, out_list)
}

## Claim-boundary marker for the rows profile_ci_total_variance() returns.
##
## The 2026-07-29 and 2026-08-25 campaigns measured the implemented penalty
## approximation, but neither retained enough endpoint detail to establish an
## exact constrained-refit LR contract. Every computed row therefore remains
## route-only until the mechanism is repaired and recalibrated.
.total_variance_interval_status <- function(fit, tier, level, lower, upper) {
  status <- rep("route-only", length(lower))
  ## A row with no interval is point-only, not an uncertified interval.
  status[is.na(lower) & is.na(upper)] <- "none"
  status
}

#' Profile-likelihood CI for per-trait total variance
#'
#' Penalty-based chi-square_1 profile approximations (via fix-and-refit on
#' `log V_t`) for
#' the per-trait total variance `V_t = (Lambda Lambda')[t,t] + psi[t]^2`, the
#' diagonal of the requested covariance tier. This is the same functional
#' [extract_Sigma()] returns on its diagonal, and the same one
#' [bootstrap_Sigma()] resamples.
#'
#' @section What the coverage evidence does and does not cover:
#' The 2026-07-29 Gaussian `n_units = 150`, `d` in `{1, 2}` campaign and the
#' 2026-08-25 `n_units = 400`, `d = 2` campaign both measured the
#' implemented penalty-profile approximation. The numerical coverage gates
#' passed in those cells, but the retained endpoints do not establish that
#' every constrained refit converged and attained its requested `log(V_t)`
#' exactly. The implementation can accept target mismatch up to its numerical
#' tolerance and interpolate after failed interior refits. Those campaigns are
#' therefore **measured, not exact-profile certificates**. Every computed row
#' is labelled `"route-only"`; a row with no interval is labelled `"none"`.
#' This route must be repaired and recalibrated before any coverage certificate
#' is restored.
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param tier Covariance tier: `"unit"`, `"unit_obs"`, `"phy"`, or the
#'   soft-deprecated legacy aliases `"B"` / `"W"`. Default `"unit"`.
#' @param trait_idx Integer indices of traits, or `NULL` for all.
#' @param level Confidence level. Default 0.95. No level currently carries an
#'   exact-profile coverage certificate.
#' @return A data frame with one row per trait and columns:
#' \describe{
#'   \item{`trait`, `tier`}{Trait name and the canonical tier name.}
#'   \item{`estimate`}{Point estimate of `V_t`.}
#'   \item{`lower`, `upper`}{Two-sided profile bounds, `NA` when the profile
#'     could not be computed.}
#'   \item{`method`}{Always `"profile"`.}
#'   \item{`interval_status`}{Claim-boundary marker:
#'     `"route-only"` for a computed but uncertified interval and `"none"`
#'     for a point-only row with no interval.}
#' }
#' @seealso [extract_Sigma()] for the point estimate, [bootstrap_Sigma()] for
#'   the resampling route to the same estimand.
#' @export
profile_ci_total_variance <- function(
  fit,
  tier = c("unit", "unit_obs", "phy", "B", "W"),
  trait_idx = NULL,
  level = 0.95
) {
  .temporal_assert_no_iid_inference(fit, "profile_ci_total_variance")
  .gllvmTMB_mspl_assert_inference(fit, "profile_ci_total_variance")
  .gllvmTMB_require_unweighted_inference(fit, "profile_ci_total_variance")
  tier <- match.arg(tier)
  out <- .profile_ci_total_variance(
    fit,
    tier = tier,
    trait_idx = trait_idx,
    level = level
  )
  if (is.null(out) || nrow(out) == 0L) {
    return(out)
  }
  ## Speak the canonical tier name on the public surface; the internal spec
  ## carries the legacy slot name. `.canonical_level_name()` is scalar-only, so
  ## map it element-wise over the one-row-per-trait column.
  out$tier <- vapply(
    out$tier,
    .canonical_level_name,
    character(1),
    USE.NAMES = FALSE
  )
  out$interval_status <- .total_variance_interval_status(
    fit,
    tier = tier,
    level = level,
    lower = out$lower,
    upper = out$upper
  )
  out
}

## Route B -- DIAGNOSTIC COMPANION (never a certificate). Delta-method Wald on
## the log-SD scale g_t = 0.5*log(V_t): SE(V_t) = sqrt(J' cov.fixed J) with the
## EXACT analytic Jacobian J = dV_t/dpar from the shared spec (so it targets the
## identical estimand and inherits the mapped-off-psi handling), then
## SE(g)=SE(V)/(2V) and interval g +/- z*SE(g) back-transformed. z (not t): df =
## n_unit-1 makes the t-quantile cosmetic. Structurally symmetric on log-SD, so
## it under-corrects the generalized-chi-square right-skew -- expect under-
## coverage on small-loading (esp. binomial, loadings-only) traits. Gates on
## pdHess; NA-guards V_t -> 0.
#' @keywords internal
#' @noRd
.wald_ci_total_variance_logsd <- function(
  fit,
  tier = c("unit", "unit_obs", "phy", "B", "W"),
  trait_idx = NULL,
  level = 0.95
) {
  spec <- .total_variance_spec(fit, tier)
  if (is.null(trait_idx)) {
    trait_idx <- seq_len(spec$n_traits)
  }
  has_sd <- !is.null(fit$sd_report) && inherits(fit$sd_report, "sdreport")
  pd_ok <- has_sd && isTRUE(fit$sd_report$pdHess)
  cov_fixed <- if (has_sd) fit$sd_report$cov.fixed else NULL
  dim_ok <- !is.null(cov_fixed) && nrow(cov_fixed) == length(fit$opt$par)
  z <- stats::qnorm(0.5 + level / 2)

  na_row <- function(t, V, status) {
    data.frame(
      trait = spec$trait_names[t], tier = spec$tier, estimate = V,
      lower = NA_real_, upper = NA_real_, se_logsd = NA_real_,
      method = "wald_logsd", pd_hessian = pd_ok, ci_status = status,
      stringsAsFactors = FALSE, row.names = NULL
    )
  }

  out_list <- lapply(trait_idx, function(t) {
    V <- spec$V_of_par(fit$opt$par, t)
    if (!pd_ok || !dim_ok) {
      status <- if (!has_sd) {
        "no_sdreport"
      } else if (!dim_ok) {
        "cov_dim_mismatch"
      } else {
        "pdHess_false"
      }
      return(na_row(t, V, status))
    }
    ## NA-guard the small-V boundary: SE(g)=SE(V)/(2V) is non-normal as V -> 0.
    if (is.na(V) || V <= 1e-8) {
      return(na_row(t, V, "boundary_na"))
    }
    J <- spec$dV_dpar(fit$opt$par, t)
    varV <- as.numeric(t(J) %*% cov_fixed %*% J)
    seV <- sqrt(max(varV, 0))
    if (!is.finite(seV)) {
      return(na_row(t, V, "se_nonfinite"))
    }
    se_g <- seV / (2 * V)
    ## The log-SD delta method is a first-order approximation valid only when V
    ## is well-separated from the zero boundary relative to its SE. se_g =
    ## SE(V)/(2V) is half the coefficient of variation of V; when it is large the
    ## component is barely identified (e.g. a collapsed binomial loading) and the
    ## interval spans many orders of magnitude -- uninformative, and it would
    ## spuriously "cover" everything. Emit NA rather than a garbage-wide bound;
    ## the NA rate is itself a diagnostic. Route B is also uncalibrated.
    if (se_g > 2.5) {
      return(na_row(t, V, "wide_na"))
    }
    g <- 0.5 * log(V)
    data.frame(
      trait = spec$trait_names[t], tier = spec$tier, estimate = V,
      lower = exp(2 * (g - z * se_g)), upper = exp(2 * (g + z * se_g)),
      se_logsd = se_g, method = "wald_logsd", pd_hessian = TRUE,
      ci_status = "ok", stringsAsFactors = FALSE, row.names = NULL
    )
  })
  do.call(rbind, out_list)
}

## ---- Cross-trait correlation: fix-and-refit profile ----------------------
## rho_ij = Sigma_ij / sqrt(Sigma_ii * Sigma_jj). Profile via fix-and-refit
## using the same penalty driver.

## Expand a mapped diagonal (Psi) parameter block back to one value per trait.
## A TMB `map` can collapse or fix entries: the common-diagonal case maps every
## trait to one shared level, and the mixed-family auto-Psi skip pins
## `theta_diag_B[t] = log(1e-6)` and maps single-trial binary traits off
## (R/fit-multi.R). In the skip case the free vector in `fit$opt$par` is shorter
## than `n_traits` and neither scalar nor full length, so scattering it back by
## position recycles and mis-assembles Sigma (issue #717). Reconstruct the full
## per-trait vector: free traits take their estimated value via the map level;
## mapped-off traits keep the engine's pinned start value (negligible Psi).
.expand_mapped_diag <- function(fit, name, free_vals, n_traits) {
  map <- fit$tmb_map[[name]]
  if (is.null(map)) {
    ## No map: the free block is already one value per trait, or a single
    ## shared value to recycle across traits.
    if (length(free_vals) == 1L) {
      return(rep(free_vals, n_traits))
    }
    return(free_vals)
  }
  lvl <- as.integer(map) # length n_traits; NA marks a fixed / mapped-off trait
  fixed <- tryCatch(
    as.numeric(fit$tmb_obj$env$parameters[[name]]),
    error = function(e) NULL
  )
  full <- if (!is.null(fixed) && length(fixed) == n_traits) {
    fixed
  } else {
    rep(log(1e-6), n_traits)
  }
  ok <- !is.na(lvl) & lvl >= 1L & lvl <= length(free_vals)
  full[ok] <- free_vals[lvl[ok]]
  full
}

#' Profile-likelihood CI for one cross-trait correlation
#'
#' For a fit returned by [gllvmTMB()], computes the profile-likelihood
#' confidence interval for one cross-trait correlation
#' \eqn{\rho_{ij} = \Sigma_{ij} / \sqrt{\Sigma_{ii}\Sigma_{jj}}} at one
#' covariance level. Cross-trait correlations are first-class outputs of the
#' factor-analytic decomposition and need accurate CIs at scale (a 6-trait
#' fit has 60 of them across four covariance levels).
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param tier `"unit"`, `"unit_slope"`, `"unit_obs"`, `"cluster"`,
#'   `"cluster2"`, `"phy"`, or `"spatial"`. Legacy aliases `"B"`, `"W"`,
#'   and `"spde"` are accepted. `"cluster"` and `"cluster2"` fail loud as
#'   diagonal-only structural-zero point routes; they are not profile targets.
#'   `"unit_slope"` is a selected-entry Gaussian canary for augmented
#'   ordinary random-regression coefficients.
#' @param i,j Trait indices (1-based, `i < j`). For `tier = "unit_slope"`,
#'   these are augmented coefficient indices on the interleaved `2T` vector.
#' @param level Confidence level. Default 0.95.
#' @param diag_resid Optional length-2 numeric giving CONSTANT link-residual
#'   variances to add to the tier-`Sigma` diagonal at rows `i` and `j` before
#'   forming the correlation (Option (b), AUTO scale). Supply this to profile a
#'   cross-family `contrast_r` on the same observation scale as `multiple_r`
#'   and the analytic truth: with `diag_resid = link_residual_per_trait(fit)[c(i, j)]`
#'   the profiled/reported correlation is the AUTO-scale quantity. Must be
#'   finite; only certified for compile-time-constant residuals (gaussian,
#'   binomial, multinomial-contrast). `NULL` (default) profiles on the fitted
#'   `link_residual = "none"` scale.
#' @return Length-3 numeric vector (`estimate`, `lower`, `upper`).
#'
#' @keywords internal
#' @noRd
profile_ci_correlation <- function(
  fit,
  tier = c(
    "unit", "unit_slope", "unit_obs", "cluster", "cluster2",
    "phy", "spatial", "B", "W", "spde"
  ),
  i,
  j,
  level = 0.95,
  diag_resid = NULL
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  .gllvmTMB_refuse_nested_inference(fit, "profile_ci_correlation")
  .temporal_assert_no_iid_inference(fit, "profile_ci_correlation")
  tier <- match.arg(tier)
  tier <- .normalise_level(tier, arg_name = "tier")
  if (tier %in% c("cluster", "cluster2")) {
    .profile_abort_point_only_rho(tier)
  }
  if (i >= j) {
    cli::cli_abort("Provide {.arg i} < {.arg j}.")
  }
  ## Option (b) AUTO-scale augmentation: diag_resid carries the two CONSTANT
  ## link-residual variances for rows i, j. Validate up front -- a
  ## parameter-dependent (NA / non-finite) residual is not certifiable.
  if (!is.null(diag_resid)) {
    if (!is.numeric(diag_resid) || length(diag_resid) != 2L ||
        !all(is.finite(diag_resid))) {
      cli::cli_abort(c(
        "{.arg diag_resid} must be a length-2 finite numeric.",
        "i" = "It carries the constant link-residual variances for rows {.val {i}} and {.val {j}}."
      ), class = "gllvmTMB_profile_diag_resid_invalid")
    }
  }

  Sigma_pt <- suppressMessages(
    extract_Sigma(
      fit,
      level = tier,
      part = "total",
      link_residual = "none",
      .skip_warn = TRUE
    )
  )
  if (is.null(Sigma_pt)) {
    cli::cli_abort("Could not extract Sigma at tier {.val {tier}}.")
  }
  n_dim <- nrow(Sigma_pt$R)
  if (i < 1L || j < 1L || i > n_dim || j > n_dim) {
    cli::cli_abort(c(
      "Correlation indices {.val {paste0(i, ',', j)}} out of range for tier {.val {tier}}.",
      "i" = "Valid indices for this tier are 1:{n_dim}."
    ))
  }
  ## Point estimate. With diag_resid, recompute rho_hat from the COVARIANCE with
  ## the augmented diagonal (the reported estimate is then the AUTO-scale
  ## quantity, commensurable with multiple_r); otherwise use the none-scale
  ## correlation directly.
  if (is.null(diag_resid)) {
    rho_hat <- Sigma_pt$R[i, j]
  } else {
    Scov <- Sigma_pt$Sigma
    sii <- Scov[i, i] + diag_resid[1L]
    sjj <- Scov[j, j] + diag_resid[2L]
    if (sii <= 0 || sjj <= 0) {
      cli::cli_abort(
        "Augmented diagonal is non-positive at tier {.val {tier}}; cannot form the AUTO-scale correlation."
      )
    }
    rho_hat <- Scov[i, j] / sqrt(sii * sjj)
  }

  ## Build target function from the tier's parameter blocks
  par_names <- names(fit$opt$par)
  if (tier == "B_slope") {
    fids <- fit$tmb_data$family_id_vec %||% 0L
    if (any(fids != 0L)) {
      cli::cli_abort(c(
        "{.code rho:unit_slope} profile intervals are currently a Gaussian-only canary.",
        "i" = "Non-Gaussian augmented ordinary random-regression profiles need a separate calibration gate."
      ))
    }
    ix_rr <- which(par_names == "theta_rr_B_slope")
    ix_diag <- which(par_names == "theta_diag_B_slope")
    rank <- fit$d_B_slope
    use_rr <- isTRUE(fit$use$rr_B_slope)
    use_diag <- isTRUE(fit$use$diag_B_slope)
  } else if (tier == "B") {
    ix_rr <- which(par_names == "theta_rr_B")
    ix_diag <- which(par_names == "theta_diag_B")
    rank <- fit$d_B
    use_rr <- isTRUE(fit$use$rr_B)
    use_diag <- isTRUE(fit$use$diag_B)
  } else if (tier == "W") {
    ix_rr <- which(par_names == "theta_rr_W")
    ix_diag <- which(par_names == "theta_diag_W")
    rank <- fit$d_W
    use_rr <- isTRUE(fit$use$rr_W)
    use_diag <- isTRUE(fit$use$diag_W)
  } else if (tier == "phy") {
    ix_rr <- which(par_names == "theta_rr_phy")
    ix_diag <- which(par_names == "log_sd_phy_diag")
    rank <- fit$d_phy
    use_rr <- isTRUE(fit$use$phylo_rr)
    use_diag <- isTRUE(fit$use$phylo_diag)
  } else {
    # spde
    ix_rr <- which(par_names == "theta_rr_spde_lv")
    ix_diag <- which(par_names == "log_tau_spde")
    rank <- fit$d_spde_lv
    use_rr <- isTRUE(fit$use$spatial_latent)
    use_diag <- isTRUE(fit$use$spatial_latent_unique)
  }
  if (!use_rr) {
    cli::cli_abort(
      "Tier {.val {tier}} has no {.code latent()} term; correlation profile not available."
    )
  }
  n_traits <- n_dim
  ## Name of the diagonal (Psi) parameter block for this tier, used to reconcile
  ## a TMB-mapped free vector back to one value per trait (#717).
  diag_name <- switch(
    tier,
    B_slope = "theta_diag_B_slope",
    B = "theta_diag_B",
    W = "theta_diag_W",
    phy = "log_sd_phy_diag",
    "log_tau_spde"
  )

  build_Lambda <- function(theta_rr, p, rank) {
    L <- matrix(0, p, rank)
    if (length(theta_rr) == 0L || rank == 0L) {
      return(L)
    }
    lam_diag <- theta_rr[seq_len(rank)]
    lam_lower <- theta_rr[-seq_len(rank)]
    ## Diagonal entries
    for (jj in seq_len(rank)) {
      L[jj, jj] <- lam_diag[jj]
    }
    ## Strict-lower entries packed column by column (column j has p-j
    ## entries at rows j+1, ..., p), matching the engine's TMB packing.
    idx <- 1L
    for (jj in seq_len(rank)) {
      if (jj < p) {
        for (ii in (jj + 1L):p) {
          if (idx <= length(lam_lower)) {
            L[ii, jj] <- lam_lower[idx]
          }
          idx <- idx + 1L
        }
      }
    }
    L
  }
  target_fn <- function(par, fit) {
    th_rr <- if (length(ix_rr) > 0L) par[ix_rr] else numeric(0)
    L <- build_Lambda(th_rr, p = n_traits, rank = rank)
    LLt <- L %*% t(L)
    Sigma <- LLt
    if (use_diag) {
      ## Reconcile the (possibly TMB-mapped) free diagonal block back to one
      ## value per trait before adding it to diag(Sigma); a mixed-family fit
      ## carries fewer free theta_diag_B entries than traits (#717).
      th_diag <- .expand_mapped_diag(fit, diag_name, par[ix_diag], n_traits)
      if (tier == "spde") {
        diag(Sigma) <- diag(Sigma) + exp(-2 * th_diag)
      } else {
        diag(Sigma) <- diag(Sigma) + exp(2 * th_diag)
      }
    }
    ## Option (b) AUTO scale: add the constant link residuals to the i, j
    ## diagonals so the profiled correlation matches the AUTO-scale point
    ## estimate + analytic truth. The off-diagonal Sigma[i, j] is untouched.
    sii <- Sigma[i, i]
    sjj <- Sigma[j, j]
    if (!is.null(diag_resid)) {
      sii <- sii + diag_resid[1L]
      sjj <- sjj + diag_resid[2L]
    }
    if (sii <= 0 || sjj <= 0) {
      return(NA_real_)
    }
    Sigma[i, j] / sqrt(sii * sjj)
  }

  ## Reconstruction self-check: the target function evaluated at the fitted
  ## parameters must reproduce the reported point estimate. Under a default
  ## unique = TRUE cross-family fit the K-1 contrast rows' Psi auto-suppresses
  ## (mapped-off), so target_fn routes the diagonal through .expand_mapped_diag()
  ## -- a mis-mapping there silently corrupts the INTERVAL while leaving the
  ## extract_Sigma-based estimate correct. Fail loud rather than emit a
  ## silently-wrong CI. The mapped-diagonal risk exists ONLY when a TMB map is
  ## present for the diagonal block; a no-map fit reconstructs the diagonal
  ## trivially (free_vals as-is), so gate the check on map presence (this also
  ## leaves hand-mocked / fake-fit wiring smoke tests, which decouple a mocked
  ## extract_Sigma from `par`, untouched).
  if (!is.null(fit$tmb_map[[diag_name]])) {
    q0 <- suppressWarnings(tryCatch(target_fn(fit$opt$par, fit),
                                    error = function(e) NA_real_))
    if (!is.finite(q0) || abs(q0 - rho_hat) > 1e-4) {
      cli::cli_abort(c(
        "Profile target reconstruction does not match the reported correlation at tier {.val {tier}}.",
        "x" = "target_fn(theta_hat) = {.val {q0}} vs rho_hat = {.val {rho_hat}} (indices {i}, {j}).",
        "i" = "The mapped-diagonal reconstruction is inconsistent; refusing to return a possibly-corrupt interval."
      ), class = "gllvmTMB_profile_reconstruction_mismatch")
    }
  }

  bounds <- .profile_ci_via_refit(
    fit,
    target_fn,
    q_hat = rho_hat,
    level = level,
    q_lo_hint = max(rho_hat - 0.3, -0.999),
    q_hi_hint = min(rho_hat + 0.3, 0.999),
    q_lo_floor = -0.999,
    q_hi_ceiling = 0.999
  )
  ## Boundary guarantee: a confidence interval must contain its own point
  ## estimate. When the latent-scale correlation MLE sits at the natural
  ## boundary (|rho_hat| = 1 -- e.g. a rank-1 latent block where
  ## Sigma = Lambda Lambda^T is rank-deficient), the refit grid is floored /
  ## ceiled just inside +/-0.999 and cannot represent the MLE, so the
  ## boundary-side bound can be returned on the wrong side of rho_hat
  ## (lower > estimate, or upper < estimate). Clamp finite bounds so
  ## lower <= estimate <= upper always holds: the boundary side collapses to
  ## rho_hat = +/-1, which is the standard pinned-parameter CI semantic (the
  ## data are consistent with the correlation right up to the boundary).
  lower <- bounds$lower
  upper <- bounds$upper
  if (is.finite(lower)) lower <- min(lower, rho_hat)
  if (is.finite(upper)) upper <- max(upper, rho_hat)
  c(estimate = rho_hat, lower = lower, upper = upper)
}

## ---- Variance proportions: fix-and-refit profile -------------------------
## extract_proportions(fit) returns per-trait variance partitions across all
## components (shared_unit, unique_unit, shared_unit_obs, unique_unit_obs,
## unique_cluster, unique_cluster2, shared_phy, unique_phy, shared_spatial,
## unique_spatial, shared_temporal, unique_temporal, residual,
## link_residual).
## profile_ci_proportions() supplies profile-likelihood CIs for each
## (trait, component) by Lagrange-style fix-and-refit on the proportion itself
## (not the raw numerator).
##
## The constraint is on `p_c,t(theta) = component_c,t(theta) / sum_c' component_c',t(theta)`,
## with the denominator floated across all tiers and the link-residual
## term (constant in family-aware terms for the families we currently
## support) added when present in the point-estimate decomposition.

## Internal: build a single per-(trait, component) target function that
## returns the proportion `p_c,t(theta)`. The denominator floats across
## all parameter blocks present in the fit (i.e. variance from all tiers
## the user has fitted, plus link_residual when non-zero).
##
## Returns NULL if the requested component is not present in the fit
## (caller should skip / omit, not error).
#' @keywords internal
#' @noRd
.proportion_target_fn <- function(fit, component, trait_idx) {
  par_names <- names(fit$opt$par)
  T <- fit$n_traits %||% length(levels(fit$data[[fit$trait_col]]))

  ## Read each tier's parameters through the TMB map, so entries the engine
  ## fixed (the pinned Psi of binary traits, the zero lower triangle of a
  ## diagonal phylo_indep() loading block) or tied (indep(common = TRUE)) come
  ## back at full length. Indexing the free vector by trait read another
  ## trait's value whenever a block was partly fixed. Fits without a TMB
  ## object (unit-test fakes) read the named entries of `par` directly.
  par_list <- fit$tmb_obj$env$parList
  blocks <- function(par) {
    if (is.function(par_list)) {
      return(par_list(par))
    }
    split(unname(par), factor(par_names, levels = unique(par_names)))
  }
  b_hat <- blocks(fit$opt$par)
  has_block <- function(name, used) used && length(b_hat[[name]]) > 0L

  d_B   <- fit$d_B %||% 0L
  d_W   <- fit$d_W %||% 0L
  d_phy <- fit$d_phy %||% 0L

  use_rr_B   <- has_block("theta_rr_B", isTRUE(fit$use$rr_B))
  use_diag_B <- has_block("theta_diag_B", isTRUE(fit$use$diag_B))
  use_rr_W   <- has_block("theta_rr_W", isTRUE(fit$use$rr_W))
  use_diag_W <- has_block("theta_diag_W", isTRUE(fit$use$diag_W))
  use_diag_cluster <- has_block(
    "theta_diag_species",
    isTRUE(fit$use$diag_species)
  )
  use_diag_cluster2 <- has_block(
    "theta_diag_cluster2",
    isTRUE(fit$use$diag_cluster2)
  )
  use_rr_phy <- has_block("theta_rr_phy", isTRUE(fit$use$phylo_rr))
  use_diag_phy <- has_block("log_sd_phy_diag", isTRUE(fit$use$phylo_diag))
  spatial_hat <- .variance_share_spatial_components(fit)
  temporal_hat <- .variance_share_temporal_components(fit)
  use_rr_spatial <- !is.null(spatial_hat$shared)
  use_diag_spatial <- !is.null(spatial_hat$unique)
  use_rr_temporal <- !is.null(temporal_hat$shared)
  use_diag_temporal <- !is.null(temporal_hat$unique)
  d_spde <- fit$d_spde_lv %||% fit$tmb_data$spde_lv_k %||% 0L
  temporal_rank <- if (identical(fit$temporal$mode, "dep")) {
    T
  } else {
    as.integer(fit$temporal$d %||% 0L)
  }

  ## Gaussian/lognormal observation residual sigma_eps^2 (#1399), one slot
  ## per family. It always enters the denominator, including a sigma_eps the
  ## engine fixed because a per-row diagonal term is present. Its own
  ## proportion has a target only when sigma_eps is free and the trait uses
  ## it; a fixed or structurally zero residual is a constant, like the link
  ## residual.
  resid_slots <- .variance_share_residual_slots(fit)
  use_resid <- length(resid_slots) == T &&
    any(resid_slots > 0L) &&
    length(b_hat$log_sigma_eps) > 0L
  resid_var <- function(b) {
    v <- numeric(T)
    on <- resid_slots > 0L
    ls <- b$log_sigma_eps
    v[on] <- exp(2 * ls[pmin(resid_slots[on], length(ls))])
    v
  }
  resid_target <- use_resid &&
    any(par_names == "log_sigma_eps") &&
    all(resid_slots[trait_idx] > 0L)

  ## Per-trait link-residual is constant w.r.t. fitted parameters for the
  ## families this stage supports (Gaussian -> 0, binomial -> pi^2/3,
  ## cloglog -> pi^2/6, probit -> 1). It enters the denominator as a
  ## fixed offset; for mean-dependent families (Poisson, Gamma, etc.)
  ## extract_proportions() uses the point-estimate fitted mean -- we
  ## reuse the same point-estimate offset here so the denominator
  ## representation matches the extractor at theta = theta_hat.
  link_resid_vec <- tryCatch(
    as.numeric(link_residual_per_trait(fit)),
    error = function(e) rep(0, T)
  )
  if (length(link_resid_vec) != T) link_resid_vec <- rep(0, T)

  ## Local Lambda builder (mirror of the engine packing, copy of the
  ## ones inside profile_ci_communality / profile_ci_correlation).
  build_Lambda <- function(theta_rr, p, rank) {
    L <- matrix(0, p, rank)
    if (length(theta_rr) == 0L || rank == 0L) {
      return(L)
    }
    lam_diag <- theta_rr[seq_len(rank)]
    lam_lower <- theta_rr[-seq_len(rank)]
    for (j in seq_len(rank)) {
      L[j, j] <- lam_diag[j]
    }
    idx <- 1L
    for (j in seq_len(rank)) {
      if (j < p) {
        for (i in (j + 1L):p) {
          if (idx <= length(lam_lower)) {
            L[i, j] <- lam_lower[idx]
          }
          idx <- idx + 1L
        }
      }
    }
    L
  }
  loading_var <- function(theta_rr, rank) {
    L <- build_Lambda(theta_rr, p = T, rank = rank)
    diag(L %*% t(L))[trait_idx]
  }
  diag_var <- function(theta) exp(2 * theta[trait_idx])

  ## Per-component numerator builder (function of the block list). NULL when
  ## the component is structurally absent or constant in theta.
  num_fn <- switch(
    component,
    shared_unit = if (use_rr_B) {
      function(b) loading_var(b$theta_rr_B, d_B)
    } else NULL,
    unique_unit = if (use_diag_B) {
      function(b) diag_var(b$theta_diag_B)
    } else NULL,
    shared_unit_obs = if (use_rr_W) {
      function(b) loading_var(b$theta_rr_W, d_W)
    } else NULL,
    unique_unit_obs = if (use_diag_W) {
      function(b) diag_var(b$theta_diag_W)
    } else NULL,
    unique_cluster = if (use_diag_cluster) {
      function(b) diag_var(b$theta_diag_species)
    } else NULL,
    unique_cluster2 = if (use_diag_cluster2) {
      function(b) diag_var(b$theta_diag_cluster2)
    } else NULL,
    shared_phy = if (use_rr_phy) {
      function(b) loading_var(b$theta_rr_phy, d_phy)
    } else NULL,
    unique_phy = if (use_diag_phy) {
      function(b) diag_var(b$log_sd_phy_diag)
    } else NULL,
    shared_spatial = if (use_rr_spatial) {
      function(b) {
        scale <- .variance_share_matern_marginal_scale(exp(b$log_kappa_spde))
        loading_var(b$theta_rr_spde_lv, d_spde) * scale
      }
    } else NULL,
    unique_spatial = if (use_diag_spatial) {
      function(b) {
        scale <- .variance_share_matern_marginal_scale(exp(b$log_kappa_spde))
        ltau <- as.numeric(b$log_tau_spde)
        if (length(ltau) == 1L) ltau <- rep(ltau, T)
        exp(-2 * ltau[trait_idx]) * scale
      }
    } else NULL,
    shared_temporal = if (use_rr_temporal) {
      function(b) loading_var(b$theta_temporal_rr, temporal_rank)
    } else NULL,
    unique_temporal = if (use_diag_temporal) {
      function(b) diag_var(b$theta_temporal_diag)
    } else NULL,
    residual = if (resid_target) {
      function(b) resid_var(b)[trait_idx]
    } else NULL,
    link_residual = NULL,
    NULL
  )
  if (is.null(num_fn)) {
    return(NULL)
  }

  ## Full denominator: sum of all component variances at trait t,
  ## across whatever tiers the fit uses, plus the link-residual offset.
  total_fn <- function(b) {
    s <- rep(0, length(trait_idx))
    ## A constrained refit can move the range below what the mesh resolves,
    ## where the continuum factor no longer holds.
    if ((use_rr_spatial || use_diag_spatial) &&
        .variance_share_spatial_unresolved(fit, exp(b$log_kappa_spde))) {
      return(s + NA_real_)
    }
    if (use_rr_B) s <- s + loading_var(b$theta_rr_B, d_B)
    if (use_diag_B) s <- s + diag_var(b$theta_diag_B)
    if (use_rr_W) s <- s + loading_var(b$theta_rr_W, d_W)
    if (use_diag_W) s <- s + diag_var(b$theta_diag_W)
    if (use_diag_cluster) s <- s + diag_var(b$theta_diag_species)
    if (use_diag_cluster2) s <- s + diag_var(b$theta_diag_cluster2)
    if (use_rr_phy) s <- s + loading_var(b$theta_rr_phy, d_phy)
    if (use_diag_phy) s <- s + diag_var(b$log_sd_phy_diag)
    if (use_rr_spatial || use_diag_spatial) {
      scale <- .variance_share_matern_marginal_scale(exp(b$log_kappa_spde))
      if (use_rr_spatial) {
        s <- s + loading_var(b$theta_rr_spde_lv, d_spde) * scale
      }
      if (use_diag_spatial) {
        ltau <- as.numeric(b$log_tau_spde)
        if (length(ltau) == 1L) ltau <- rep(ltau, T)
        s <- s + exp(-2 * ltau[trait_idx]) * scale
      }
    }
    if (use_rr_temporal) {
      s <- s + loading_var(b$theta_temporal_rr, temporal_rank)
    }
    if (use_diag_temporal) {
      s <- s + diag_var(b$theta_temporal_diag)
    }
    if (use_resid) s <- s + resid_var(b)[trait_idx]
    s + link_resid_vec[trait_idx]
  }

  function(par, fit) {
    b <- blocks(par)
    num <- num_fn(b)
    den <- total_fn(b)
    if (any(!is.finite(num)) || any(!is.finite(den)) || any(den <= 0)) {
      return(NA_real_)
    }
    as.numeric(num / den)
  }
}

#' Profile-likelihood CIs for per-trait variance proportions
#'
#' For each `(trait, component)` returned by [extract_proportions()],
#' computes a profile-likelihood CI for the proportion of total trait
#' variance attributable to that component. The constraint is applied
#' to the proportion itself (Lagrange-style fix-and-refit), so the
#' denominator floats across all parameter blocks during the
#' constrained refit (i.e. the CI on `p_c,t = sigma2_c,t / sum_{c'}
#' sigma2_c',t` correctly accounts for the fact that fixing the
#' numerator shifts the denominator as nuisance parameters re-optimise).
#'
#' @param fit A fit returned by [gllvmTMB()].
#' @param components Character vector of component names to include
#'   (e.g. `c("shared_unit", "unique_unit")`). `NULL` (default) uses all
#'   components present in `extract_proportions(fit)`.
#' @param trait_idx Integer vector of 1-based trait indices, or `NULL`
#'   (default) for all traits.
#' @param level Confidence level. Default `0.95`.
#' @return A data frame with one row per `(trait, component)`:
#'   * `trait`: trait name (character).
#'   * `component`: component name (character).
#'   * `proportion`: point estimate (matches [extract_proportions()]).
#'   * `lower`, `upper`: profile-likelihood bounds.
#'   * `method`: `"profile"` for successful inversions; `"(unavailable)"`
#'     when the component is structurally pinned (e.g. `link_residual`
#'     for fixed-scale families like Gaussian / binomial; the bounds
#'     collapse to the point estimate); `NA` when uniroot could not
#'     bracket.
#'
#' @section Implementation notes:
#' `shared_*` and `unique_*` components are profiled via the shared
#' internal `profile_ci_communality()` driver `.profile_ci_via_refit()` applied
#' to a custom target function that returns the (trait, component)
#' proportion as a function of all model parameters. For
#' `link_residual`, fixed-scale families (Gaussian, binomial with any
#' standard link, probit) give a constant-in-theta numerator and a
#' point-estimate denominator: bounds collapse to the point with
#' `method = "(unavailable)"`. Mean-dependent residuals (Poisson,
#' Gamma, Tweedie, ...) are not yet profiled and return `NA` bounds
#' with `method = "(unavailable)"`.
#'
#' @seealso [extract_proportions()].
#'
#' @keywords internal
#' @noRd
profile_ci_proportions <- function(
  fit,
  components = NULL,
  trait_idx  = NULL,
  level      = 0.95
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  .temporal_assert_no_iid_inference(fit, "profile_ci_proportions")
  pt <- suppressMessages(extract_proportions(fit, format = "long"))
  ## Sanity: extract_proportions() may add link_residual conditionally.
  comps_present <- as.character(unique(pt$component))
  trait_names <- levels(fit$data[[fit$trait_col]])
  T <- length(trait_names)

  if (is.null(trait_idx)) {
    trait_idx <- seq_len(T)
  }
  if (!is.numeric(trait_idx) || any(trait_idx < 1L) || any(trait_idx > T)) {
    cli::cli_abort(
      "{.arg trait_idx} must be integers in 1:{T}; got {.val {trait_idx}}."
    )
  }
  trait_idx <- as.integer(trait_idx)

  ## Component filter.
  if (is.null(components)) {
    components <- comps_present
  } else {
    components <- as.character(components)
    bad <- setdiff(components, comps_present)
    if (length(bad) > 0L) {
      cli::cli_abort(c(
        "{cli::qty(length(bad))} component name{?s} not present in this fit: {.val {bad}}.",
        i = "Available components: {.val {comps_present}}."
      ))
    }
  }

  ## Build a (trait x component) matrix of point-estimate PROPORTIONS
  ## from the long-format extractor (the wide format returns absolute
  ## variances, not proportions).
  pt_mat <- matrix(
    NA_real_,
    nrow = T,
    ncol = length(comps_present),
    dimnames = list(trait_names, comps_present)
  )
  for (cc in comps_present) {
    rows_c <- pt[as.character(pt$component) == cc, , drop = FALSE]
    row_idx <- match(as.character(rows_c$trait), trait_names)
    pt_mat[row_idx, cc] <- rows_c$proportion
  }

  ## Helper: which families is `link_residual` constant in theta for?
  ## Gaussian / binomial(any standard link) / Bernoulli-like all give a
  ## numerator that does not depend on the fitted theta. Mean-dependent
  ## families (Poisson, Gamma, Tweedie, ...) DO depend on theta via the
  ## fitted mu_t -- those are reported as method="(unavailable)" with NA
  ## bounds until a dedicated profile path lands.
  is_link_resid_fixed <- function() {
    fids <- fit$tmb_data$family_id_vec
    if (is.null(fids)) return(TRUE)
    fid_set <- unique(fids)
    ## family ids: 0 = gaussian, 1 = binomial. Anything else may be
    ## mean-dependent; mark as not-fixed to flag the issue.
    all(fid_set %in% c(0L, 1L))
  }

  out_rows <- list()
  for (comp in components) {
    for (t in trait_idx) {
      p_hat <- pt_mat[t, comp]
      base_row <- data.frame(
        trait = trait_names[t],
        component = comp,
        proportion = p_hat,
        lower = NA_real_,
        upper = NA_real_,
        method = NA_character_,
        stringsAsFactors = FALSE,
        row.names = NULL
      )

      if (identical(comp, "link_residual")) {
        ## Structurally fixed numerator for the families currently
        ## supported. Collapse bounds to the point with method =
        ## "(unavailable)" rather than producing a noisy NA.
        if (is_link_resid_fixed()) {
          base_row$lower <- p_hat
          base_row$upper <- p_hat
          base_row$method <- "(unavailable)"
        } else {
          base_row$method <- "(unavailable)"
        }
        out_rows[[length(out_rows) + 1L]] <- base_row
        next
      }

      target_fn <- .proportion_target_fn(fit, component = comp, trait_idx = t)
      if (is.null(target_fn)) {
        ## Component absent at the model-state level (shouldn't happen
        ## here because we filtered against extract_proportions() which
        ## also gates on fit$use$*, but defensive).
        base_row$method <- "(unavailable)"
        out_rows[[length(out_rows) + 1L]] <- base_row
        next
      }

      ## Adapt the search floor / ceiling to p_hat: if the point
      ## estimate is itself near 0 or 1, the default safety floor (0.001)
      ## would sit ABOVE p_hat and the lower-bound search would report
      ## the floor as the bound, breaking lower <= p_hat. Set the floor
      ## strictly below p_hat in those cases.
      q_floor <- min(0.001, max(p_hat / 10, .Machine$double.eps))
      q_ceil <- max(0.999, min(1 - (1 - p_hat) / 10, 1 - .Machine$double.eps))
      bounds <- tryCatch(
        .profile_ci_via_refit(
          fit,
          target_fn,
          q_hat = p_hat,
          level = level,
          q_lo_hint = max(p_hat - 0.3, q_floor),
          q_hi_hint = min(p_hat + 0.3, q_ceil),
          q_lo_floor = q_floor,
          q_hi_ceiling = q_ceil
        ),
        error = function(e) list(lower = NA_real_, upper = NA_real_)
      )
      base_row$lower <- bounds$lower
      base_row$upper <- bounds$upper
      base_row$method <- "profile"
      out_rows[[length(out_rows) + 1L]] <- base_row
    }
  }
  do.call(rbind, out_rows)
}

## ---- Profile CI for predictor-informed latent-score effects B_lv ----------

#' Profile confidence intervals for predictor-informed latent-score effects
#'
#' Likelihood-profile confidence intervals for the trait-scale effects
#' \eqn{B_{lv} = \Lambda_B \alpha^\top} of a predictor-informed latent term
#' (\code{latent(..., lv = ~ x)}), obtained by inverting the likelihood-ratio
#' test for each selected entry via constrained refit. Unlike a delta-method
#' Wald interval, this route follows the fitted likelihood away from the point
#' estimate and does not use the target's local Hessian approximation. The
#' constrained refits must still be numerically stable, and a computed interval
#' is not evidence of repeated-sampling calibration. The default reference is
#' the standard asymptotic \eqn{\chi^2_1} likelihood-ratio cutoff.
#'
#' `B_lv` is rotation-invariant, so it is a valid recovery/inference target for
#' any latent rank; the raw loadings and raw \eqn{\alpha} are not.
#'
#' `r lifecycle::badge("experimental")`
#'
#' @section Interval calibration:
#' Software tests exercise the profile route, but broad empirical interval
#' coverage has not been established. Treat the returned bounds as experimental,
#' especially for small samples, boundary targets, non-Gaussian likelihoods, and
#' mixed-family fits. A finite interval only shows that the constrained numerical
#' profile crossed the requested cutoff.
#'
#' @param fit A fitted \code{gllvmTMB} model with a predictor-informed latent
#'   term.
#' @param trait,predictor Optional integer indices selecting entries of
#'   \eqn{B_{lv}} (traits x predictors); default is every entry.
#' @param level Confidence level (default \code{0.95}).
#' @param reference \code{"chisq"} (default) for the standard asymptotic
#'   likelihood-ratio cutoff, or \code{"t"} for an explicit sensitivity
#'   analysis using \code{qt((1 + level) / 2, df)^2}. The t-based option is not
#'   a calibrated finite-sample correction for this model.
#' @param df Degrees of freedom supplied by the user when
#'   \code{reference = "t"}. There is no generally justified automatic rule for
#'   this target, so the function does not infer \code{df} from the number of
#'   units or latent dimensions.
#'
#' @return A data frame with one row per selected entry: \code{trait},
#'   \code{predictor}, \code{estimate}, \code{lower}, \code{upper},
#'   \code{level}, \code{method}, \code{reference}, \code{df}.
#'
#' @keywords internal
#' @noRd
profile_ci_lv_effects <- function(fit,
                                  trait = NULL,
                                  predictor = NULL,
                                  level = 0.95,
                                  reference = c("chisq", "t"),
                                  df = NULL) {
  .temporal_assert_no_iid_inference(fit, "profile_ci_lv_effects")
  reference <- match.arg(reference)
  B_hat <- fit$report[["B_lv_unit"]]
  if (is.null(B_hat)) {
    cli::cli_abort(c(
      "{.fn profile_ci_lv_effects} needs a predictor-informed latent term.",
      "i" = "Fit with {.code latent(0 + trait | unit, d = K, lv = ~ x)}."
    ))
  }
  B_hat <- as.matrix(B_hat)
  n_tr <- nrow(B_hat)
  n_pr <- ncol(B_hat)
  d_B <- tryCatch(ncol(as.matrix(fit$report[["Lambda_B"]])), error = function(e) 1L)

  if (identical(reference, "t") && is.null(df)) {
    cli::cli_abort(c(
      "The t-based sensitivity analysis requires an explicit {.arg df}.",
      "i" = "There is no generally justified automatic degrees-of-freedom rule for {.code B_lv}.",
      ">" = "Use the default {.code reference = \"chisq\"}, or supply a scientifically justified {.arg df} and report it as a sensitivity analysis."
    ))
  }
  crit <- if (identical(reference, "t")) {
    .qt_threshold(level, df)
  } else {
    .qchisq_threshold(level)
  }

  ## B_lv = Lambda_B alpha^T is a pure function of the FIXED params. For rank 1
  ## it is theta_rr_B[t] * alpha_lv_B[j] (fast, no inner solve); for higher rank
  ## fall back to the engine report at the constrained par (exact, slower).
  nm <- names(fit$opt$par)
  idx_th <- which(nm == "theta_rr_B")
  idx_al <- which(nm == "alpha_lv_B")
  fast_rank1 <- d_B == 1L && length(idx_th) == n_tr && length(idx_al) >= n_pr
  make_target <- function(ti, pj) {
    force(ti); force(pj)
    if (fast_rank1) {
      function(par, fit) par[idx_th[ti]] * par[idx_al[pj]]
    } else {
      function(par, fit) {
        fit$tmb_obj$fn(par)
        as.numeric(as.matrix(fit$tmb_obj$report()[["B_lv_unit"]])[ti, pj])
      }
    }
  }
  ## Analytic gradient of B_lv[ti, pj] = theta_rr_B[ti] * alpha_lv_B[pj] w.r.t.
  ## the fixed parameter vector (rank 1). Drives the constrained refit far faster
  ## than finite differences; NULL (finite-diff) for the higher-rank fallback.
  make_grad <- function(ti, pj) {
    force(ti); force(pj)
    if (!fast_rank1) {
      return(NULL)
    }
    function(par, fit) {
      g <- numeric(length(par))
      g[idx_th[ti]] <- par[idx_al[pj]]
      g[idx_al[pj]] <- par[idx_th[ti]]
      g
    }
  }

  trait_ids <- if (is.null(trait)) seq_len(n_tr) else as.integer(trait)
  pred_ids <- if (is.null(predictor)) seq_len(n_pr) else as.integer(predictor)
  tr_names <- rownames(B_hat) %||% paste0("trait", seq_len(n_tr))
  pr_names <- colnames(B_hat) %||% paste0("lv", seq_len(n_pr))

  rows <- list()
  for (ti in trait_ids) {
    for (pj in pred_ids) {
      bounds <- .profile_ci_via_refit(
        fit,
        make_target(ti, pj),
        q_hat = B_hat[ti, pj],
        level = level,
        crit = crit,
        target_grad = make_grad(ti, pj)
      )
      rows[[length(rows) + 1L]] <- data.frame(
        trait = tr_names[ti],
        predictor = pr_names[pj],
        estimate = B_hat[ti, pj],
        lower = bounds$lower,
        upper = bounds$upper,
        level = level,
        method = "profile",
        reference = reference,
        df = if (identical(reference, "t")) df else NA_real_,
        stringsAsFactors = FALSE
      )
    }
  }
  do.call(rbind, rows)
}
