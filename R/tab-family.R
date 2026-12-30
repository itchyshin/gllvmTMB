#' Tail-adjusted beta family for recorded cover
#'
#' Fits proportions recorded as zero or one in the tails of an underlying
#' beta distribution. Supply the cutoff on the proportion scale. Use this
#' family with native TMB Laplace fits.
#'
#' @param delta Fixed recording cutoff strictly between zero and 0.5.
#'   Recode tail observations to zero or one as specified by the recording
#'   protocol before fitting. Interior values must be in
#'   \code{[delta, 1 - delta]}.
#' @param link Link for the underlying beta mean. The supported link is
#'   \code{"logit"}.
#'
#' @details \code{zi_tab()} adds a separate probability of zero, estimated
#'   per trait and constant across observations. With many rounded zeros,
#'   the data may estimate the total zero probability more precisely than
#'   its extra-zero component. \code{zitab()} is a compatibility alias
#'   for \code{zi_tab()}.
#'
#'   Beta precision is bounded above by 10,000
#'   for numerical stability. Inspect estimates close to that limit.
#'   Simulation is available for the fitted rows. To extract covariance
#'   of the random effects alone, use \code{link_residual = "none"} in
#'   [extract_Sigma()]. Link-scale observation variance is unavailable for
#'   these families because recorded cover includes 0 and 1.
#'
#' @return A family object for [gllvmTMB()].
#'
#' @examples
#' tab(delta = 0.025)
#' zi_tab(delta = 0.025)
#' @export
tab <- function(delta, link = "logit") {
  .validate_tab_delta(delta)
  .validate_tab_link(substitute(link), link)
  family <- .gllvm_family("tab", substitute(link), link, "logit", full = FALSE)
  family$delta <- delta
  family
}

#' @rdname tab
#' @export
zi_tab <- function(delta, link = "logit") {
  .validate_tab_delta(delta)
  .validate_tab_link(substitute(link), link)
  family <- .gllvm_family("zitab", substitute(link), link, "logit", full = FALSE)
  family$delta <- delta
  family
}

#' @rdname tab
#' @export
zitab <- zi_tab

.validate_tab_link <- function(expr, link) {
  if (identical(expr, quote(logit))) return(invisible(NULL))
  value <- tryCatch(link, error = function(e) NULL)
  if (!is.character(value) || length(value) != 1L || !is.null(dim(value)) ||
      is.na(value) || value != "logit") {
    cli::cli_abort(c(
      "{.arg link} must be a single supported link for the tail-adjusted beta family.",
      ">" = "Use {.code link = \"logit\"}."
    ))
  }
  invisible(NULL)
}

.validate_tab_delta <- function(delta) {
  if (missing(delta) || !is.numeric(delta) || length(delta) != 1L ||
      !is.null(dim(delta)) || !is.finite(delta) ||
      delta <= 0 || delta >= 0.5) {
    cli::cli_abort(c(
      "{.arg delta} must be a finite number strictly between 0 and 0.5.",
      ">" = "Supply the rounding threshold in proportion units."
    ))
  }
}

# The interior first moment is the underlying mean times the probability
# of the interior interval under a beta with its first shape increased by one.
.tab_recorded_mean <- function(eta, phi, delta) {
  .validate_tab_delta(delta)
  if (missing(eta) || !is.numeric(eta) || !length(eta) ||
      !is.null(dim(eta)) || any(!is.finite(eta))) {
    cli::cli_abort(c(
      "{.arg eta} must be a non-empty finite numeric vector.",
      ">" = "Supply finite linear predictors on the logit scale."
    ))
  }
  if (missing(phi) || !is.numeric(phi) || !length(phi) ||
      !is.null(dim(phi)) || any(!is.finite(phi)) || any(phi <= 0)) {
    cli::cli_abort(c(
      "{.arg phi} must be a non-empty vector of finite positive numbers.",
      ">" = "Supply a positive beta precision such as {.code phi = 10}."
    ))
  }
  mu <- stats::plogis(eta)
  if (length(mu) == 1L && length(phi) == 1L && (mu == 0 || mu == 1)) return(mu)
  a <- mu * phi
  b <- stats::plogis(-eta) * phi
  left <- stats::pbeta(delta, a + 1, b)
  right <- stats::pbeta(1 - delta, a + 1, b, lower.tail = FALSE)
  interior <- ifelse(
    left < right,
    stats::pbeta(1 - delta, a + 1, b) - left,
    stats::pbeta(delta, a + 1, b, lower.tail = FALSE) - right
  )
  mu * interior + stats::pbeta(1 - delta, a, b, lower.tail = FALSE)
}
