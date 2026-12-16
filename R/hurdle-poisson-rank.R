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
  inherits(family, c("gllvmTMB_hurdle_poisson_family", "gllvmTMB_hurdle_nbinom2_family"))
}

.lv_hurdle_is_nb2 <- function(family) inherits(family, "gllvmTMB_hurdle_nbinom2_family")

.lv_hurdle_label <- function(family) if (.lv_hurdle_is_nb2(family)) "Hurdle NB2" else "Hurdle Poisson"

.lv_hurdle_occurrence <- function(responses, label) {
  measured <- colSums(!is.na(responses))
  positive <- colSums(responses > 0, na.rm = TRUE)
  if (any(positive == 0L | positive == measured)) {
    stop(label, " requires zeros and positive counts for every trait.", call. = FALSE)
  }
  if (any(colSums(responses > 1L, na.rm = TRUE) == 0L)) {
    stop(label, " requires a count above one for every trait.", call. = FALSE)
  }
  probability <- positive / measured
  data.frame(trait = colnames(responses), measured = unname(measured), positive = unname(positive),
             probability = unname(probability), logit = unname(stats::qlogis(probability)),
             loglik = unname(positive * log(probability) + (measured - positive) * log1p(-probability)))
}

.lv_hurdle_fit <- function(family, count_fit, occurrence, responses, groups) {
  observed <- !is.na(responses)
  positive <- observed & responses > 0
  if (!isTRUE(stats::nobs(count_fit) == sum(positive))) {
    stop(.lv_hurdle_label(family), " count fit did not retain the expected number of positive cells.",
         call. = FALSE)
  }
  structure(
    list(family = family, count_fit = count_fit, occurrence = occurrence,
         observed = observed, count_observed = positive,
         n_groups = length(unique(groups[rowSums(observed) > 0L]))),
    class = if (.lv_hurdle_is_nb2(family)) "gllvmTMB_hurdle_nbinom2" else "gllvmTMB_hurdle_poisson"
  )
}

.lv_hurdle_blocked_score <- function(fit, responses, counts, training, groups, kernel) {
  count_fit <- fit$count_fit
  count_result <- list(fit = count_fit, loglik = as.numeric(stats::logLik(count_fit)),
                       nobs = stats::nobs(count_fit))
  count_label <- if (.lv_hurdle_is_nb2(fit$family)) "Zero-truncated NB2" else "Zero-truncated Poisson"
  count_score <- .lv_count_blocked_log_score(count_result, counts, training, groups, kernel, count_label)
  held <- responses[!training, , drop = FALSE]
  measured <- colSums(!is.na(held))
  positive <- colSums(held > 0, na.rm = TRUE)
  probability <- fit$occurrence$probability
  count_score + sum(positive * log(probability) + (measured - positive) * log1p(-probability))
}

#' @exportS3Method stats::logLik
logLik.gllvmTMB_hurdle_poisson <- function(object, ...) {
  count <- stats::logLik(object$count_fit)
  structure(as.numeric(count) + sum(object$occurrence$loglik), class = "logLik",
            df = attr(count, "df") + nrow(object$occurrence),
            nobs = stats::nobs(object), estimator = attr(count, "estimator"),
            at_maximum = attr(count, "at_maximum"), engine = attr(count, "engine"))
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
  cat(stats::nobs(x), "measured cells in", x$n_groups, "groups,",
      stats::nobs(x$count_fit), "positive counts\n")
  cat("Log likelihood:", format(as.numeric(stats::logLik(x))), "\n")
  invisible(x)
}

#' @exportS3Method stats::logLik
logLik.gllvmTMB_hurdle_nbinom2 <- logLik.gllvmTMB_hurdle_poisson

#' @exportS3Method stats::nobs
nobs.gllvmTMB_hurdle_nbinom2 <- nobs.gllvmTMB_hurdle_poisson

#' @exportS3Method stats::family
family.gllvmTMB_hurdle_nbinom2 <- family.gllvmTMB_hurdle_poisson

#' @export
print.gllvmTMB_hurdle_nbinom2 <- print.gllvmTMB_hurdle_poisson
