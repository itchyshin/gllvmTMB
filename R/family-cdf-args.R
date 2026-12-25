## Internal per-trait dispersion-parameter accessor (issue #1080).
##
## The quantities on `fit$report` are named after the ENGINE's internal
## parameterisation (src/gllvmTMB.cpp), not after standard R distribution
## arguments, and several names are correctness traps:
##
##   * `phi_gamma` (Gamma, fid 4) is the SHAPE, not a dispersion;
##     scale = mu / shape, CV = 1 / sqrt(shape).
##   * `phi_gamma_delta` (delta_gamma, fid 13) is the CV of the positive
##     part; shape = 1 / phi^2, scale = mu * phi^2.
##   * `sigma_student` (student, fid 9) is the SCALE, not the SD;
##     SD = sigma * sqrt(df / (df - 2)), undefined for df <= 2.
##   * `phi_truncnb2` (truncated_nbinom2, fid 11) is a SEPARATE per-trait
##     vector from `phi_nbinom2` (its own log_phi_truncnb2 PARAMETER_VECTOR).
##   * `sigma_eps` has one within-family shared slot in pure fits. When
##     gaussian (fid 0) and lognormal (fid 3) coexist it has two slots:
##     Gaussian raw-scale SD, then lognormal log-scale SD. It is not per-trait.
##
## `.gllvmTMB_family_cdf_args()` converts a trait's reported values into
## standard R distribution arguments once, in one place. NOTE ON THE SOURCE
## OF TRUTH: `.gllvmTMB_exact_rq_residuals()` (R/predictive-diagnostics.R)
## performs the same conversions inline per row; its branches interleave the
## conversion lines with per-row status handling, support checks, and RNG,
## so extracting them would restructure the loop rather than only the
## conversions. The accessor therefore mirrors those branches EXACTLY and
## tests/testthat/test-family-cdf-args-1080.R pins the agreement between the
## two on fitted objects. Any change to a conversion here or in the residual
## branches must keep that test green.

.gllvmTMB_cdf_indices <- function(x, lower = 0, upper = .Machine$integer.max) {
  is.numeric(x) && is.null(dim(x)) && length(x) > 0L &&
    all(is.finite(x)) && all(x == floor(x) & x >= lower & x <= upper)
}

## Engine reports may retain a singleton row or column dimension.
.gllvmTMB_cdf_report_vector <- function(x) {
  is.numeric(x) && (is.null(dim(x)) || length(dim(x)) == 1L ||
    (is.matrix(x) && 1L %in% dim(x)))
}

## Read element t of a per-trait report vector, NA when absent/short.
.gllvmTMB_report_at <- function(v, t) {
  if (length(t) != 1L || !.gllvmTMB_cdf_indices(t, lower = 1)) {
    rlang::abort(c(
      "The report index `t` must be a single positive integer.",
      ">" = "Use the 1-based position of the requested trait in the report vector."
    ))
  }
  if (is.null(v) || length(v) < t) return(NA_real_)
  if (!.gllvmTMB_cdf_report_vector(v)) {
    rlang::abort(c(
      "A per-trait report field must be a numeric vector.",
      ">" = "Use the original numeric engine report rather than a table or character conversion."
    ))
  }
  as.numeric(v[t])
}

.gllvmTMB_cdf_cuts <- function(td, report, t) {
  counts <- td[["n_ordinal_cuts_per_trait"]]
  offsets <- td[["ordinal_offset_per_trait"]]
  flat <- report[["ordinal_cutpoints"]] %||% numeric(0)
  if (!is.numeric(counts) || !is.null(dim(counts)) || length(counts) < t ||
      !.gllvmTMB_cdf_indices(counts[t])) {
    rlang::abort(c(
      "The ordinal cutpoint count is missing or invalid for this trait.",
      ">" = "Restore the non-negative integer count for each ordinal trait in tmb_data."
    ))
  }
  n <- counts[t]
  if (n == 0) return(0)
  if (!is.numeric(offsets) || !is.null(dim(offsets)) || length(offsets) < t ||
      !.gllvmTMB_cdf_indices(offsets[t]) || !.gllvmTMB_cdf_report_vector(flat) ||
      as.double(offsets[t]) + as.double(n) > length(flat)) {
    rlang::abort(c(
      "The ordinal cutpoint offset or count is outside the reported cutpoint vector.",
      ">" = "Check the zero-based ordinal offsets, per-trait counts, and flattened cutpoint report."
    ))
  }
  extra <- as.numeric(flat[as.double(offsets[t]) + seq_len(n)])
  cuts <- c(0, extra)
  if (any(!is.finite(cuts)) || any(diff(cuts) <= 0)) {
    rlang::abort(c(
      "Ordinal cutpoints must be finite and strictly increasing from zero.",
      ">" = "Inspect the fitted ordinal thresholds and their ordering before evaluating the CDF."
    ))
  }
  cuts
}

#' Standard-R distribution arguments for one trait's family
#'
#' Internal accessor converting the engine-parameterised dispersion
#' quantities on `fit$report` into standard R distribution arguments for
#' the family of one trait. With `eta` supplied (the linear-predictor
#' value(s) for rows of that trait), the mean-dependent arguments are
#' completed; without it, only the per-trait constants are returned and
#' `note` records what `eta` would complete.
#'
#' @param fit A fitted `gllvmTMB_multi` object (or a list carrying
#'   `tmb_data` and `report` in the same layout).
#' @param trait_id 1-based trait index (matching
#'   `fit$tmb_data$trait_id + 1L`).
#' @param eta Optional numeric vector of linear-predictor values for rows
#'   of this trait, used to complete mean-dependent arguments.
#' @return A list with `trait_id`, `family_id`, `family`, `dist` (the
#'   base-R distribution stem for `p*/q*/d*` functions, or `NA` when none
#'   exists), `report` (the raw reported per-trait values, under their
#'   report names), `args` (the converted standard-R arguments), and
#'   `note` (character; conversion formula and caveats).
#' @keywords internal
#' @noRd
.gllvmTMB_family_cdf_args <- function(fit, trait_id, eta = NULL) {
  if (!is.list(fit) || !is.list(fit[["tmb_data"]]) ||
      !is.list(fit[["report"]]) || is.data.frame(fit[["report"]])) {
    rlang::abort(c(
      "`fit` must contain tmb_data and report lists.",
      ">" = "Pass a fitted multivariate model or a list carrying its original engine data and report."
    ))
  }
  td <- fit[["tmb_data"]]
  tids <- td[["trait_id"]]
  fids <- td[["family_id_vec"]]
  lids <- td[["link_id_vec"]]
  if (!.gllvmTMB_cdf_indices(tids, upper = .Machine$integer.max - 1)) {
    rlang::abort(c(
      "`fit$tmb_data$trait_id` must be a non-empty vector of zero-based integer indices.",
      ">" = "Restore one finite, non-negative trait index per engine row."
    ))
  }
  n_traits <- length(unique(tids))
  if (length(trait_id) != 1L || !.gllvmTMB_cdf_indices(trait_id, lower = 1)) {
    rlang::abort(c(
      "`trait_id` must be a single positive integer.",
      ">" = sprintf("Pass a value from 1 to %d matching fit$tmb_data$trait_id + 1L.", n_traits)
    ))
  }
  trait_id <- as.integer(trait_id)
  tid_rows <- as.integer(tids) + 1L
  rows <- which(tid_rows == trait_id)
  if (length(rows) == 0L) {
    cli::cli_abort(c(
      "No rows with trait_id {trait_id} in {.code fit$tmb_data$trait_id}.",
      ">" = "This fit has {n_traits} trait(s); pass a {.arg trait_id} from 1 to {n_traits}."
    ))
  }
  if (length(fids) != length(tids) || !.gllvmTMB_cdf_indices(fids) ||
      length(unique(fids[rows])) != 1L) {
    rlang::abort(c(
      sprintf("Trait %d does not map to a single known family_id.", trait_id),
      ">" = "Check fit$family_input and supply one non-negative integer family_id_vec entry per engine row."
    ))
  }
  fid <- as.integer(fids[rows[1L]])
  has_links <- length(lids) > 0L
  if (has_links && (!is.numeric(lids) || !is.null(dim(lids)) ||
      length(lids) != length(tids))) {
    rlang::abort(c(
      "`link_id_vec` must have the same length as the engine trait indices.",
      ">" = "Restore one numeric link identifier per engine row without recycling."
    ))
  }
  lid <- NA_integer_
  selected <- if (has_links) lids[rows] else integer(0)
  if (fid == 1L) {
    if (!.gllvmTMB_cdf_indices(selected, upper = 2) || length(unique(selected)) != 1L) {
      rlang::abort(c(
        "A binomial trait must map to a single supported link_id.",
        ">" = "Use 0 for logit, 1 for probit, or 2 for cloglog consistently within the trait."
      ))
    }
    lid <- as.integer(selected[1L])
  } else if (.gllvmTMB_cdf_indices(selected, lower = -.Machine$integer.max) &&
             length(unique(selected)) == 1L) {
    ## Preserve available link metadata without requiring it for other families.
    lid <- as.integer(selected[1L])
  }
  rep_ <- fit[["report"]]
  t <- trait_id
  has_eta <- !is.null(eta)
  if (has_eta) {
    if (!is.numeric(eta) || !is.null(dim(eta)) || !length(eta) || any(!is.finite(eta))) {
      rlang::abort(c(
        "`eta` must be a non-empty finite numeric vector.",
        ">" = "Supply finite linear predictors for the requested trait or omit eta for constants only."
      ))
    }
    eta <- as.numeric(eta)
  }

  out <- list(
    trait_id = t,
    family_id = fid,
    family = .gllvmTMB_family_label_from_id(fid),
    dist = NA_character_,
    report = list(),
    args = list(),
    note = character(0)
  )

  if (fid == 0L) {
    ## Gaussian, identity link: y ~ Normal(eta, sigma_eps). Joint Gaussian-
    ## lognormal fits use the raw-scale Gaussian slot.
    sigma_eps <- .gllvmTMB_sigma_eps_for_family(fit, 0L)
    out$dist <- "norm"
    out$report <- list(sigma_eps = sigma_eps)
    out$args <- list(sd = sigma_eps)
    if (has_eta) out$args$mean <- eta
    out$note <- paste(
      "Gaussian raw-scale sigma_eps; shared by Gaussian traits; mean = eta."
    )
  } else if (fid == 1L) {
    ## Binomial: prob = linkinv(eta) per link_id (0 logit, 1 probit,
    ## 2 cloglog); size is the row-level n_trials, not a trait constant.
    out$dist <- "binom"
    if (has_eta && !is.na(lid) && lid %in% c(0L, 1L, 2L)) {
      out$args$prob <- .gllvmTMB_binom_prob(eta, lid)
    }
    out$note <- paste(
      "prob = linkinv(eta) by link_id (0 logit, 1 probit, 2 cloglog);",
      "size = the row's n_trials (row-level, not per-trait)."
    )
  } else if (fid == 2L) {
    out$dist <- "pois"
    if (has_eta) out$args$lambda <- exp(eta)
    out$note <- "lambda = exp(eta)."
  } else if (fid == 3L) {
    ## Lognormal: log(y) ~ Normal(eta, sigma_eps). Joint Gaussian-lognormal
    ## fits use the distinct log-scale slot.
    sigma_eps <- .gllvmTMB_sigma_eps_for_family(fit, 3L)
    out$dist <- "lnorm"
    out$report <- list(sigma_eps = sigma_eps)
    out$args <- list(sdlog = sigma_eps)
    if (has_eta) out$args$meanlog <- eta
    out$note <- paste(
      "lognormal log-scale sigma_eps; shared by lognormal traits;",
      "meanlog = eta."
    )
  } else if (fid == 4L) {
    ## Gamma: phi_gamma is the SHAPE (mean-shape parameterisation).
    shape <- .gllvmTMB_report_at(rep_[["phi_gamma"]], t)
    out$dist <- "gamma"
    out$report <- list(phi_gamma = shape)
    out$args <- list(shape = shape)
    if (has_eta) out$args$scale <- exp(eta) / shape
    out$note <- paste(
      "phi_gamma is the SHAPE, not a dispersion: scale = exp(eta) / shape,",
      "E(y) = exp(eta), CV(y) = 1 / sqrt(shape)."
    )
  } else if (fid == 5L) {
    size <- .gllvmTMB_report_at(rep_$phi_nbinom2, t)
    out$dist <- "nbinom"
    out$report <- list(phi_nbinom2 = size)
    out$args <- list(size = size)
    if (has_eta) out$args$mu <- exp(eta)
    out$note <- "phi_nbinom2 is the NB size; Var(y) = mu + mu^2 / size."
  } else if (fid == 6L) {
    ## Tweedie: no base-R CDF; args follow tweedie::ptweedie() naming.
    phi <- .gllvmTMB_report_at(rep_$phi_tweedie, t)
    power <- .gllvmTMB_report_at(rep_$p_tweedie, t)
    out$report <- list(phi_tweedie = phi, p_tweedie = power)
    out$args <- list(phi = phi, power = power)
    if (has_eta) out$args$mu <- exp(eta)
    out$note <- paste(
      "No base-R CDF; args follow tweedie::ptweedie() (mu = exp(eta),",
      "phi = dispersion, power = p in (1, 2))."
    )
  } else if (fid == 7L) {
    ## Beta: phi_beta is the PRECISION (mean-precision parameterisation);
    ## the engine hardcodes the logit link for this family.
    phi <- .gllvmTMB_report_at(rep_$phi_beta, t)
    out$dist <- "beta"
    out$report <- list(phi_beta = phi)
    if (has_eta) {
      mu <- stats::plogis(eta)
      out$args <- list(shape1 = mu * phi, shape2 = (1 - mu) * phi)
    }
    out$note <- paste(
      "phi_beta is the precision: shape1 = mu * phi, shape2 = (1 - mu) * phi",
      "with mu = plogis(eta) (logit link is hardcoded for this family)."
    )
  } else if (fid == 8L) {
    ## Beta-binomial: precision of the Beta mixing distribution; no base-R
    ## CDF exists (see .gllvmTMB_betabinom_cdf).
    phi <- .gllvmTMB_report_at(rep_$phi_betabinom, t)
    out$report <- list(phi_betabinom = phi)
    if (has_eta) {
      mu <- stats::plogis(eta)
      out$args <- list(shape1 = mu * phi, shape2 = (1 - mu) * phi)
    }
    out$note <- paste(
      "phi_betabinom is the Beta-mixing precision: a = mu * phi,",
      "b = (1 - mu) * phi with mu = plogis(eta); size = the row's n_trials.",
      "No base-R CDF (see .gllvmTMB_betabinom_cdf)."
    )
  } else if (fid == 9L) {
    ## Student-t, identity link: sigma_student is the SCALE, not the SD.
    sigma <- .gllvmTMB_report_at(rep_$sigma_student, t)
    df <- .gllvmTMB_report_at(rep_$df_student, t)
    out$dist <- "t"
    out$report <- list(sigma_student = sigma, df_student = df)
    out$args <- list(df = df, scale = sigma)
    out$args$sd <- if (isTRUE(df == Inf)) {
      ## df = Inf is the normal limit: SD = scale (#1487).
      sigma
    } else if (is.finite(df) && df > 2) {
      sigma * sqrt(df / (df - 2))
    } else {
      NA_real_
    }
    if (has_eta) out$args$location <- eta
    out$note <- paste(
      "sigma_student is the SCALE, not the SD: SD = scale *",
      "sqrt(df / (df - 2)), undefined (NA) for df <= 2. CDF:",
      "pt((y - eta) / scale, df)."
    )
  } else if (fid == 10L) {
    out$dist <- "pois"
    if (has_eta) out$args$lambda <- exp(eta)
    out$note <- paste(
      "Zero-truncated Poisson: lambda = exp(eta) of the UNtruncated",
      "distribution; renormalise the CDF by 1 - ppois(0, lambda)."
    )
  } else if (fid == 11L) {
    ## Truncated NB2: its OWN per-trait size vector, not phi_nbinom2.
    size <- .gllvmTMB_report_at(rep_$phi_truncnb2, t)
    out$dist <- "nbinom"
    out$report <- list(phi_truncnb2 = size)
    out$args <- list(size = size)
    if (has_eta) out$args$mu <- exp(eta)
    out$note <- paste(
      "phi_truncnb2 is a SEPARATE per-trait size from phi_nbinom2 (its own",
      "parameter vector); mu = exp(eta) of the UNtruncated NB2; renormalise",
      "the CDF by 1 - pnbinom(0, size, mu = mu)."
    )
  } else if (fid == 12L) {
    ## delta_lognormal (hurdle): sdlog of the positive part; presence
    ## probability plogis(eta) at the SAME shared eta.
    sdlog <- .gllvmTMB_report_at(rep_$sigma_lognormal_delta, t)
    out$dist <- "lnorm"
    out$report <- list(sigma_lognormal_delta = sdlog)
    out$args <- list(sdlog = sdlog)
    if (has_eta) out$args$meanlog <- eta
    out$note <- paste(
      "Hurdle positive part only: log(y) | y > 0 ~ Normal(eta, sdlog);",
      "presence P(y > 0) = plogis(eta) at the same shared eta."
    )
  } else if (fid == 13L) {
    ## delta_gamma (hurdle): phi_gamma_delta is the CV of the positive
    ## part, NOT a shape.
    cv <- .gllvmTMB_report_at(rep_$phi_gamma_delta, t)
    out$dist <- "gamma"
    out$report <- list(phi_gamma_delta = cv)
    out$args <- list(shape = 1 / cv^2)
    if (has_eta) out$args$scale <- exp(eta) * cv^2
    out$note <- paste(
      "phi_gamma_delta is the CV of the positive part, NOT a shape:",
      "shape = 1 / phi^2, scale = exp(eta) * phi^2, E(y | y > 0) = exp(eta);",
      "presence P(y > 0) = plogis(eta) at the same shared eta."
    )
  } else if (fid == 14L) {
    ## ordinal_probit: cutpoints tau_1 = 0 fixed, tau_2..tau_{K-1} read
    ## from the flattened report (same reconstruction as the residual and
    ## simulate paths).
    cuts <- .gllvmTMB_cdf_cuts(td, rep_, t)
    out$report <- list(ordinal_cutpoints = cuts)
    out$args <- list(cutpoints = cuts)
    if (has_eta) out$args$mean <- eta
    out$note <- paste(
      "Threshold model with unit link-scale variance: P(y <= k) =",
      "pnorm(tau_k - eta), tau_1 = 0 fixed."
    )
  } else if (fid == 20L) {
    ## ordinal_logit: identical cutpoint reconstruction to fid 14, with the
    ## logistic CDF instead of pnorm (link-scale variance pi^2/3, not 1).
    cuts <- .gllvmTMB_cdf_cuts(td, rep_, t)
    out$report <- list(ordinal_cutpoints = cuts)
    out$args <- list(cutpoints = cuts)
    if (has_eta) out$args$mean <- eta
    out$note <- paste(
      "Threshold model with pi^2/3 link-scale variance: P(y <= k) =",
      "plogis(tau_k - eta), tau_1 = 0 fixed."
    )
  } else if (fid == 15L) {
    ## NB1: linear mean-variance Var = mu * (1 + phi); the NB size is
    ## mu / phi, so it is mean-dependent.
    phi <- .gllvmTMB_report_at(rep_$phi_nbinom1, t)
    out$dist <- "nbinom"
    out$report <- list(phi_nbinom1 = phi)
    if (has_eta) {
      mu <- exp(eta)
      out$args <- list(size = mu / phi, mu = mu)
    }
    out$note <- paste(
      "phi_nbinom1 gives the linear overdispersion Var(y) = mu * (1 + phi);",
      "the NB size is mu / phi (mean-dependent), NOT phi."
    )
  } else {
    out$note <- paste0(
      "No scalar CDF conversion for family_id ", fid,
      " (unordered categorical or unsupported)."
    )
  }

  out
}
