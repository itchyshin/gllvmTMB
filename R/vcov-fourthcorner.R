#' @rdname gllvmTMB_multi-vcov
#' @description
#' `extract_fourthcorner()` shows how a measured species trait changes the
#' response to an environmental gradient. It reads numeric interactions from
#' a long-format TMB fit. It does not fit a new model or expand factor contrasts.
#' The optional Wald intervals are approximate. Their coverage is unverified.
#'
#' @param fit A long-format [gllvmTMB()] fit with a numeric interaction for
#'   each requested pair of columns.
#' @param environment Names of numeric columns with one value per site
#'   (the grouping variable passed as `unit`), in the desired row order.
#' @param traits Names of numeric columns with one value per species, in
#'   the desired column order. The species identifier passed as `trait`
#'   groups the rows. Use measured traits such as body mass here.
#' @param level Confidence level strictly between 0 and 1. Leave it at
#'   `NULL` for point estimates, including fits made with `se = FALSE`.
#'   Intervals require a converged, unpenalised fit with unit likelihood
#'   weights and an estimated covariance for all selected coefficients.
#' @section Fourth-corner coefficients:
#' With site measurements `X` and species traits `TR`, the interaction adds
#' `TR %*% t(C) %*% t(X)` to the species-by-site linear predictor. For example,
#' `C["temp", "mass"]` is the change in the temperature slope per unit of
#' body mass, on the link scale. Use the same units as in the model.
#' The slopes include only the selected interactions. Add any separate
#' temperature main effect to obtain the slope including that term.
#' @return
#' `extract_fourthcorner()` returns a list with the environment-by-trait
#' coefficient matrix `C`, the matching coefficient names in `terms`, and
#' the species-by-environment matrix `slopes = TR %*% t(C)`. Species follow
#' the fitted factor order, omitting those with no contributing observations.
#' With `level` set, the list also contains `level`, `vcov` in the order of
#' `as.vector(C)`, and matrices `se`, `lower`, `upper` for `C` and `slope_se`,
#' `slope_lower`, `slope_upper` for `slopes`. Slope intervals account for
#' covariance among the selected coefficients and treat the measured
#' traits as fixed.
#' @examples
#' # Does body mass change the temperature slope of log abundance?
#' counts <- expand.grid(species = factor(c("a", "b", "c")), site = 1:6)
#' counts$temp <- c(-2, -1, 0, 1, 2, 3)[counts$site]
#' counts$mass <- c(1, 2, 4)[counts$species]
#' counts$y <- c(2, 4, 1, 3, 2, 3, 1, 5, 2, 3, 5, 4, 2, 7, 6, 4, 6, 8)
#' mod <- gllvmTMB(y ~ 0 + species + temp:mass, data = counts,
#'                 trait = "species", unit = "site", family = poisson())
#' fc <- extract_fourthcorner(mod, "temp", "mass", level = 0.95)
#' fc$C
#' fc$slopes
#' @export
extract_fourthcorner <- function(fit, environment, traits, level = NULL) {
  if (missing(fit) || !inherits(fit, "gllvmTMB_multi") ||
      !is.data.frame(fit$data) || !is.matrix(fit$X_fix) ||
      !all(c(fit$unit_col, fit$trait_col) %in% names(fit$data)) ||
      is.null(fit$unit_col) || is.null(fit$trait_col)) {
    cli::cli_abort(c(
      "Fourth-corner coefficients require a long-format gllvmTMB fit.",
      ">" = "Fit with {.fn gllvmTMB}, specifying {.arg trait}, {.arg unit} and numeric interactions."
    ))
  }
  if (!is.null(level) && (!is.numeric(level) || length(level) != 1L ||
      !is.null(dim(level)) || !is.finite(level) || level <= 0 || level >= 1)) {
    cli::cli_abort(c(
      "{.arg level} must be a single number in (0, 1).",
      ">" = "Use {.code level = 0.95} for 95% intervals or {.code NULL} for estimates alone."
    ))
  }

  environment <- .fourthcorner_names(environment, "environment")
  traits <- .fourthcorner_names(traits, "traits")
  if (length(intersect(environment, traits))) {
    cli::cli_abort(c(
      "{.arg environment} and {.arg traits} must name distinct columns.",
      ">" = "Use site measurements for {.arg environment} and species measurements for {.arg traits}."
    ))
  }

  # Use the fitted likelihood rows. Masked cells can contain placeholders.
  keep <- fit$tmb_data$is_y_observed == 1L & fit$tmb_data$weights_i > 0
  if (length(keep) != nrow(fit$data) || anyNA(keep) || !any(keep) ||
      length(keep) != nrow(fit$X_fix)) {
    cli::cli_abort(c(
      "The fitted design and contributing rows cannot be aligned.",
      ">" = "Refit with the current package and keep the original data in the fit."
    ))
  }
  data <- fit$data[keep, , drop = FALSE]
  .fourthcorner_check_columns(data, environment, "environment", fit$unit_col)
  .fourthcorner_check_columns(data, traits, "traits", fit$trait_col)

  # model.matrix() can reverse either pair as it orders formula variables.
  # Match both spellings exactly, even when predictor names share a prefix.
  beta <- stats::coef(fit)
  quote_name <- function(x) deparse1(as.name(x), backtick = TRUE)
  label <- vapply(c(environment, traits), quote_name, character(1))
  C <- matrix(NA_real_, length(environment), length(traits),
              dimnames = list(environment, traits))
  terms <- matrix(NA_character_, nrow(C), ncol(C), dimnames = dimnames(C))
  for (x in environment) {
    # model.matrix() uses doubles even when both predictors are integers.
    site_value <- as.double(data[[x]])
    for (z in traits) {
      pair <- paste(label[c(x, z)], label[c(z, x)], sep = ":")
      i <- which(names(beta) %in% pair)
      if (length(i) != 1L || !is.finite(beta[i]) ||
          !isTRUE(all(fit$X_fix[keep, i] == site_value * data[[z]]))) {
        cli::cli_abort(c(
          "Expected exactly one fitted numeric interaction for {.val {pair[1]}}.",
          ">" = "Include {.code {pair[1]}} in the formula and check the names in {.code coef(fit)}."
        ))
      }
      terms[x, z] <- names(beta)[i]
      C[x, z] <- beta[i]
    }
  }

  species <- droplevels(as.factor(data[[fit$trait_col]]))
  TR <- as.matrix(data[match(levels(species), species), traits, drop = FALSE])
  rownames(TR) <- levels(species)
  out <- list(C = C, terms = terms, slopes = tcrossprod(TR, C))
  if (is.null(level)) return(out)
  .fourthcorner_wald(fit, out, TR, level)
}

.fourthcorner_names <- function(columns, arg) {
  if (missing(columns) || !is.character(columns) || !is.null(dim(columns)) ||
      !length(columns) || anyNA(columns) || any(!nzchar(trimws(columns))) ||
      anyDuplicated(columns)) {
    cli::cli_abort(c(
      "{.arg {arg}} must contain distinct column names.",
      ">" = "Pass a character vector of names from the fitting data."
    ))
  }
  unname(columns)
}

.fourthcorner_check_columns <- function(data, columns, arg, group) {
  first <- match(data[[group]], data[[group]])
  for (nm in columns) {
    v <- data[[nm]]
    if (!is.numeric(v) || !is.null(dim(v)) || any(!is.finite(v))) {
      cli::cli_abort(c(
        "{.val {nm}} must name a finite numeric column in the fitting data.",
        ">" = "Check {.arg {arg}} against the names and units of the original numeric predictors."
      ))
    }
    if (any(v != v[first])) {
      cli::cli_abort(c(
        "{.val {nm}} must be constant within each {.val {group}}.",
        ">" = "Check how you joined the site and species measurements before fitting."
      ))
    }
  }
}

.fourthcorner_wald <- function(fit, out, TR, level) {
  .gllvmTMB_require_unweighted_inference(fit, "extract_fourthcorner")
  if (!isTRUE(fit$opt$convergence == 0) ||
      !identical(fit$fit_health$convergence_status, "converged") ||
      .gllvmTMB_has_penalty(fit)) {
    cli::cli_abort(c(
      "Fourth-corner intervals require a converged fit without a loading penalty.",
      ">" = "Check the fit with {.fn check_gllvmTMB} or omit {.arg level} for estimates alone."
    ))
  }
  # Subset the inverse of the full information matrix, never invert a sub-block.
  nm <- as.vector(out$terms)
  V <- stats::vcov(fit)[nm, nm, drop = FALSE]
  R <- if (all(is.finite(V))) tryCatch(chol(V), error = function(e) NULL)
  if (is.null(R)) {
    cli::cli_abort(c(
      "The selected interactions lack a positive definite sampling covariance.",
      ">" = "Check for fixed coefficients and Hessian warnings or omit {.arg level}."
    ))
  }
  out$level <- level
  out$vcov <- V
  out$se <- matrix(sqrt(diag(V)), nrow(out$C), dimnames = dimnames(out$C))
  z <- stats::qnorm((1 - level) / 2, lower.tail = FALSE)
  out$lower <- out$C - z * out$se
  out$upper <- out$C + z * out$se
  # For each environment, Var(TR[t, ] %*% C[k, ]) is a squared norm
  # because V = t(R) %*% R. Avoid building a species-by-species covariance.
  out$slope_se <- out$slopes
  for (k in seq_len(nrow(out$C))) {
    idx <- seq.int(k, ncol(V), by = nrow(out$C))
    out$slope_se[, k] <- sqrt(rowSums(tcrossprod(TR, R[, idx, drop = FALSE])^2))
  }
  out$slope_lower <- out$slopes - z * out$slope_se
  out$slope_upper <- out$slopes + z * out$slope_se
  out
}
