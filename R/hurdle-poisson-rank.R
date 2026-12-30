#' Hurdle Poisson for structured rank selection
#'
#' Use this family with named ranks in [select_lv()] or with
#' `rank_candidates` in [gllvmTMB()]. The occurrence of a positive count
#' has one logit intercept per trait. Conditional on occurrence, positive
#' counts follow a zero-truncated Poisson distribution with a log link and
#' the two covariance sources in the formula. Each measured zero contributes
#' to occurrence, and `NA` denotes an unmeasured cell.
#'
#' @details
#' Use a wide `traits(...)` formula with trait intercepts, a fixed
#' `phylo_latent(vcv = ..., unique = TRUE)` source and a
#' `latent(unique = TRUE)` source at the same unit grouping. Supply
#' `cluster` equal to `unit` and use repeated measurements within units.
#' Each training trait needs both zeros and positive counts, including
#' at least one count above one. Both source diagonals are retained at
#' rank zero. The count fit uses unweighted maximum likelihood with
#' Laplace integration.
#'
#' AIC, cell BIC and group BIC use the combined likelihood, with one
#' additional parameter per occurrence intercept. Cell BIC counts measured
#' zeros and positive counts. Group BIC counts groups with any measured
#' cells. For blocked cross-validation, the held score adds the Bernoulli
#' log probabilities from training-only rates to the difference between
#' the joint and training positive-count log likelihoods at the fitted
#' training parameters.
#'
#' @return A family specification. The selected fit has class
#'   `gllvmTMB_hurdle_poisson`. Inspect `count_fit` for the native
#'   positive-count fit and its two covariance sources, and `occurrence`
#'   for the per-trait rates, logits, counts and Bernoulli log likelihoods.
#'   The matrices `observed` and `count_observed` identify the measured
#'   and positive cells in the input. The fit supports `logLik()`,
#'   `nobs()`, `family()` and printing.
#' @export
#' @examples
#' hurdle_poisson()
hurdle_poisson <- function() {
  structure(list(family = "hurdle_poisson", link = c("logit", "log")),
            class = c("gllvmTMB_hurdle_poisson_family", "family"))
}

#' Hurdle NB2 for structured rank selection
#'
#' Use this family with named ranks in [select_lv()] or with
#' `rank_candidates` in [gllvmTMB()]. Each trait has an occurrence logit
#' intercept and a positive-count [truncated_nbinom2()] model. The count
#' model estimates a separate size parameter per trait and uses the log
#' link and the two covariance sources in the formula.
#'
#' @details
#' Use the replicated two-source design described in [hurdle_poisson()].
#' A measured zero contributes to the Bernoulli part and to the BIC
#' observation basis. A positive count also contributes to the count
#' likelihood. For blocked cross-validation, every required training fit
#' must pass the zero-truncated NB2 diagnostics, including the size limit.
#' The held score uses the training occurrence rates and the native
#' zero-truncated NB2 likelihood with signed observed curvature.
#'
#' @return A family specification. The selected fit has class
#'   `gllvmTMB_hurdle_nbinom2` and the same component fields and methods as
#'   [hurdle_poisson()]. Inspect the positive-count fit in `count_fit` for
#'   the fitted sizes and covariance sources.
#' @export
#' @examples
#' hurdle_nbinom2()
hurdle_nbinom2 <- function() {
  structure(list(family = "hurdle_nbinom2", link = c("logit", "log")),
            class = c("gllvmTMB_hurdle_nbinom2_family", "family"))
}

.lv_is_hurdle_rank_family <- function(family) {
  if (missing(family) || !is.list(family) || !inherits(family, "family") ||
      !identical(family[["link"]], c("logit", "log"))) {
    return(FALSE)
  }
  poisson <- inherits(family, "gllvmTMB_hurdle_poisson_family")
  nb2 <- inherits(family, "gllvmTMB_hurdle_nbinom2_family")
  xor(poisson, nb2) &&
    identical(family[["family"]], if (nb2) "hurdle_nbinom2" else "hurdle_poisson")
}

.lv_hurdle_is_nb2 <- function(family) {
  !missing(family) && .lv_is_hurdle_rank_family(family) &&
    inherits(family, "gllvmTMB_hurdle_nbinom2_family")
}

.lv_hurdle_is_beta <- function(family) {
  !missing(family) && is.list(family) && inherits(family, "family") &&
    isTRUE(family[["delta"]]) &&
    identical(family[["family"]], c("binomial", "Beta"))
}

.lv_hurdle_label <- function(family) {
  if (.lv_hurdle_is_beta(family)) return("Hurdle Beta")
  if (!.lv_is_hurdle_rank_family(family)) {
    cli::cli_abort(c(
      "{.arg family} must be a supported hurdle family.",
      ">" = "Use {.fn hurdle_poisson}, {.fn hurdle_nbinom2}, or a hurdle Beta family."
    ))
  }
  if (.lv_hurdle_is_nb2(family)) "Hurdle NB2" else "Hurdle Poisson"
}

.lv_hurdle_occurrence <- function(responses, label, count = TRUE) {
  if (missing(label) || !is.character(label) || length(label) != 1L ||
      !is.null(dim(label)) || is.na(label) || !nzchar(trimws(label))) {
    cli::cli_abort(c(
      "{.arg label} must be one non-empty string.",
      ">" = "Supply the name of the hurdle family."
    ))
  }
  if (!is.logical(count) || length(count) != 1L || !is.null(dim(count)) || is.na(count)) {
    cli::cli_abort(c(
      "{.arg count} must be a single non-missing logical value.",
      ">" = "Use {.code TRUE} for counts or {.code FALSE} for proportions."
    ))
  }
  if (!missing(responses) && inherits(responses, "Matrix")) {
    responses <- as.matrix(responses)
  }
  if (missing(responses) || !is.matrix(responses) || !is.numeric(responses) ||
      !length(responses) || any(is.nan(responses)) || any(is.infinite(responses)) ||
      any(responses < 0, na.rm = TRUE) ||
      (count && any(responses != floor(responses), na.rm = TRUE)) ||
      (!count && any(responses > 1, na.rm = TRUE))) {
    cli::cli_abort(c(
      "{.arg responses} must be a non-empty numeric matrix of non-negative counts or proportions.",
      ">" = "Supply whole counts or proportions in [0, 1], using {.code NA} for unmeasured cells."
    ))
  }
  measured <- colSums(!is.na(responses))
  positive <- colSums(responses > 0, na.rm = TRUE)
  if (any(positive == 0L | positive == measured)) {
    amount <- if (count) "counts" else "proportions"
    cli::cli_abort(c(
      "{label} requires zeros and positive {amount} for every trait.",
      ">" = "Include at least one measured zero and one positive observation for each trait."
    ))
  }
  if (count && any(colSums(responses > 1L, na.rm = TRUE) == 0L)) {
    cli::cli_abort(c(
      "{label} requires a count above one for every trait.",
      ">" = "Include at least one measured count greater than one for each trait."
    ))
  }
  probability <- positive / measured
  data.frame(trait = colnames(responses), measured = unname(measured), positive = unname(positive),
             probability = unname(probability), logit = unname(stats::qlogis(probability)),
             loglik = unname(positive * log(probability) + (measured - positive) * log1p(-probability)))
}

.lv_hurdle_fit <- function(family, positive_fit, occurrence, responses, groups) {
  label <- .lv_hurdle_label(family)
  observed <- !is.na(responses)
  positive <- observed & responses > 0
  beta <- .lv_hurdle_is_beta(family)
  retained <- tryCatch(stats::nobs(positive_fit), error = function(e) NULL)
  if (!is.numeric(retained) || length(retained) != 1L || !is.finite(retained) ||
      !isTRUE(retained == sum(positive))) {
    component <- if (beta) "Beta" else "count"
    cli::cli_abort(c(
      "{label} {component} fit did not retain the expected number of positive cells.",
      ">" = "Refit the positive component using exactly the measured positive cells."
    ))
  }
  fit_class <- if (beta) {
    "gllvmTMB_hurdle_beta"
  } else if (.lv_hurdle_is_nb2(family)) {
    "gllvmTMB_hurdle_nbinom2"
  } else "gllvmTMB_hurdle_poisson"
  fit <- list(family = family, count_fit = positive_fit, occurrence = occurrence,
              observed = observed, count_observed = positive,
              n_groups = length(unique(groups[rowSums(observed) > 0L])))
  if (beta) names(fit)[c(2L, 5L)] <- c("positive_fit", "positive_observed")
  structure(fit, class = fit_class)
}

.lv_hurdle_positive_fit <- function(fit) {
  if (missing(fit) || !is.list(fit)) {
    cli::cli_abort(c(
      "{.arg fit} must be a hurdle fit with a positive component.",
      ">" = "Supply a fitted hurdle model rather than a family specification."
    ))
  }
  component <- if (inherits(fit, "gllvmTMB_hurdle_beta")) "positive_fit" else "count_fit"
  positive <- fit[[component]]
  if (is.null(positive) || (!is.list(positive) && !is.environment(positive) && !isS4(positive))) {
    cli::cli_abort(c(
      "The hurdle fit has no usable positive component.",
      ">" = "Refit the hurdle model and retain its {.field {component}} component."
    ))
  }
  positive
}

.lv_hurdle_blocked_score <- function(fit, responses, counts, training, groups, kernel) {
  positive_fit <- .lv_hurdle_positive_fit(fit)
  positive_result <- list(fit = positive_fit, loglik = as.numeric(stats::logLik(positive_fit)),
                          nobs = stats::nobs(positive_fit))
  positive_score <- if (.lv_hurdle_is_beta(fit$family)) {
    .lv_beta_blocked_log_score(positive_result, counts, training, groups, kernel)
  } else {
    label <- if (.lv_hurdle_is_nb2(fit$family)) "Zero-truncated NB2" else "Zero-truncated Poisson"
    .lv_count_blocked_log_score(positive_result, counts, training, groups, kernel, label)
  }
  held <- responses[!training, , drop = FALSE]
  measured <- colSums(!is.na(held))
  positive <- colSums(held > 0, na.rm = TRUE)
  probability <- fit$occurrence$probability
  positive_score + sum(positive * log(probability) + (measured - positive) * log1p(-probability))
}

#' @exportS3Method stats::logLik
logLik.gllvmTMB_hurdle_poisson <- function(object, ...) {
  positive <- stats::logLik(.lv_hurdle_positive_fit(object))
  structure(as.numeric(positive) + sum(object$occurrence$loglik), class = "logLik",
            df = attr(positive, "df") + nrow(object$occurrence),
            nobs = stats::nobs(object), estimator = attr(positive, "estimator"),
            at_maximum = attr(positive, "at_maximum"), engine = attr(positive, "engine"))
}

#' @exportS3Method stats::nobs
nobs.gllvmTMB_hurdle_poisson <- function(object, ...) {
  sum(object$observed)
}

#' @exportS3Method stats::family
family.gllvmTMB_hurdle_poisson <- function(object, ...) {
  object$family
}

#' @export
print.gllvmTMB_hurdle_poisson <- function(x, ...) {
  cat(.lv_hurdle_label(x$family), " rank fit\n", sep = "")
  amount <- if (.lv_hurdle_is_beta(x$family)) "positive proportions" else "positive counts"
  cat(stats::nobs(x), "measured cells in", x$n_groups, "groups,",
      stats::nobs(.lv_hurdle_positive_fit(x)), paste0(amount, "\n"))
  cat("Log likelihood:", format(as.numeric(stats::logLik(x))), "\n")
  invisible(x)
}

#' @exportS3Method stats::logLik
logLik.gllvmTMB_hurdle_beta <- logLik.gllvmTMB_hurdle_poisson

#' @exportS3Method stats::nobs
nobs.gllvmTMB_hurdle_beta <- nobs.gllvmTMB_hurdle_poisson

#' @exportS3Method stats::family
family.gllvmTMB_hurdle_beta <- family.gllvmTMB_hurdle_poisson

#' @export
print.gllvmTMB_hurdle_beta <- print.gllvmTMB_hurdle_poisson

#' @exportS3Method stats::logLik
logLik.gllvmTMB_hurdle_nbinom2 <- logLik.gllvmTMB_hurdle_poisson

#' @exportS3Method stats::nobs
nobs.gllvmTMB_hurdle_nbinom2 <- nobs.gllvmTMB_hurdle_poisson

#' @exportS3Method stats::family
family.gllvmTMB_hurdle_nbinom2 <- family.gllvmTMB_hurdle_poisson

#' @export
print.gllvmTMB_hurdle_nbinom2 <- print.gllvmTMB_hurdle_poisson
