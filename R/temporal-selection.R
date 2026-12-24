## Prefer the response actually supplied to the likelihood. A formula can
## contain a transformation, multiple variables, or no variables at all.
.temporal_selection_response <- function(x) {
  tmb_data <- x[["tmb_data"]]
  y <- if (is.list(tmb_data)) tmb_data[["y"]] else NULL
  if (is.null(y)) {
    formula <- x[["formula"]]
    data <- x[["data"]]
    if (!inherits(formula, "formula") || length(formula) != 3L ||
        !is.data.frame(data)) {
      .temporal_abort("Cannot determine the fitted response for a temporal candidate.")
    }
    env <- environment(formula)
    if (is.null(env)) env <- baseenv()
    y <- tryCatch(
      eval(formula[[2L]], envir = data, enclos = env),
      error = function(e) NULL
    )
    if (is.null(y) || NROW(y) != nrow(data)) {
      .temporal_abort("Cannot determine a fitted response with one row per observation for a temporal candidate.")
    }
  }
  if (is.null(y) || !length(y) || !is.numeric(y) ||
      (!is.null(dim(y)) && !is.matrix(y)) || any(!is.finite(y))) {
    .temporal_abort("Temporal candidates must have an available, finite numeric response.")
  }
  ## A single-column TMB matrix and its vector representation describe the
  ## same observations. Preserve row names when dropping that dimension.
  if (is.matrix(y) && ncol(y) == 1L) {
    rows <- rownames(y)
    y <- as.vector(y)
    if (!is.null(rows)) names(y) <- rows
  }
  y
}

## Keep generic dispatch separate from the validation path so that guard
## tests do not need an optimized TMB object.
.temporal_selection_aic <- function(x) stats::AIC(x)

#' Compare supplied temporal model candidates
#' @param ... Named fitted temporal models.
#' @return AIC comparison table; no likelihood-ratio test is assigned.
#' @export
compare_temporal <- function(...) {
  fits <- list(...)
  if (length(fits) < 2L) .temporal_abort("Supply at least two named temporal fits.")
  if (is.null(names(fits)) || anyNA(names(fits)) ||
      any(!nzchar(trimws(names(fits))))) {
    .temporal_abort("Temporal candidates must be named.")
  }
  if (anyDuplicated(names(fits))) {
    .temporal_abort("Temporal candidate names must be unique; duplicate names are not allowed.")
  }
  ok <- vapply(fits, .temporal_is_fit, logical(1))
  if (!all(ok)) .temporal_abort("Every candidate must be a native temporal fit.")
  composed <- vapply(fits, function(x) {
    length(.gllvmTMB_predict_unhandled_re_tiers(x, handled = "temporal")) > 0L
  }, logical(1))
  if (any(composed)) {
    .temporal_abort(c(
      "{.fn compare_temporal} currently requires the temporal source by itself.",
      "i" = "Candidate(s) with another covariance tier: {.val {names(fits)[composed]}}.",
      ">" = "AIC comparison for temporal source pairs needs its own selection contract and evidence."
    ), class = "gllvmTMB_temporal_selection_composed")
  }
  responses <- lapply(fits, .temporal_selection_response)
  if (!all(vapply(responses[-1L], identical, logical(1), responses[[1L]]))) {
    .temporal_abort("Temporal candidates must use identical response rows and ordering.")
  }
  ## Response values alone cannot distinguish reordered observations with
  ## ties. Compare row identifiers where the fitted data have matching size.
  rows <- Map(function(x, y) {
    data <- x[["data"]]
    if (is.data.frame(data) && nrow(data) == NROW(y)) rownames(data) else NULL
  }, fits, responses)
  rows <- Filter(Negate(is.null), rows)
  if (length(rows) > 1L &&
      !all(vapply(rows[-1L], identical, logical(1), rows[[1L]]))) {
    .temporal_abort("Temporal candidates must use identical response rows and ordering.")
  }
  objective <- vapply(fits, function(x) {
    opt <- x[["opt"]]
    value <- if (is.list(opt)) opt[["objective"]] else NULL
    if (!.temporal_finite_scalar(value)) {
      .temporal_abort("Every temporal candidate must have a finite scalar optimizer objective.")
    }
    as.numeric(value)
  }, numeric(1), USE.NAMES = FALSE)
  convergence <- vapply(fits, function(x) {
    value <- x[["opt"]][["convergence"]]
    if (!.temporal_finite_scalar(value) || value != trunc(value) ||
        abs(value) > .Machine$integer.max) {
      .temporal_abort("Every temporal candidate must have a finite integer optimizer convergence code.")
    }
    as.integer(value)
  }, integer(1), USE.NAMES = FALSE)
  df <- vapply(fits, function(x) {
    par <- x[["opt"]][["par"]]
    if (!is.numeric(par) || !is.null(dim(par)) || !length(par) ||
        any(!is.finite(par))) {
      .temporal_abort("Every temporal candidate must have a non-empty finite numeric optimizer parameter vector.")
    }
    length(par)
  }, integer(1), USE.NAMES = FALSE)
  aic <- vapply(fits, function(x) {
    value <- .temporal_selection_aic(x)
    if (!.temporal_finite_scalar(value)) {
      .temporal_abort("Every temporal candidate must have a finite scalar AIC.")
    }
    as.numeric(value)
  }, numeric(1), USE.NAMES = FALSE)
  data.frame(model = names(fits), logLik = -objective, df = df, AIC = aic,
    convergence = convergence, row.names = NULL, stringsAsFactors = FALSE)
}
