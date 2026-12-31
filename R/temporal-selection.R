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
  ## same observations, whatever their row names.
  if (is.matrix(y) && ncol(y) == 1L) y <- as.vector(y)
  unname(y)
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
  ## ties. Compare the series, time, replicate and trait of each row where the
  ## fitted data have matching size. Row names are arbitrary, so ignore them.
  ## Times are compared by their order within each series, so a rescaled or
  ## recoded time column still matches. Two fits may also use different columns
  ## (series under other labels): then compare which rows share a label.
  column_names <- function(x) {
    temporal <- x[["temporal"]]
    list(trait = x[["trait_col"]], series = temporal[["series_col"]],
      time = temporal[["time_col"]], replicate = temporal[["replicate_col"]])
  }
  row_values <- function(x, y, column) {
    data <- x[["data"]]
    if (is.null(column) || !is.data.frame(data) || nrow(data) != NROW(y)) return(NULL)
    data[[column]]
  }
  row_order <- function(x, y, role) {
    values <- row_values(x, y, column_names(x)[[role]])
    if (is.null(values)) return(NULL)
    if (role == "time") {
      series <- row_values(x, y, column_names(x)[["series"]])
      if (is.null(series)) series <- rep(1L, length(values))
      return(as.numeric(stats::ave(xtfrm(values), as.character(series),
        FUN = function(z) match(z, sort(unique(z))))))
    }
    match(values, unique(values))
  }
  for (role in c("trait", "series", "time", "replicate")) {
    for (i in seq_along(fits)[-1L]) {
      for (j in seq_len(i - 1L)) {
        left <- column_names(fits[[j]])[[role]]
        right <- column_names(fits[[i]])[[role]]
        if (identical(left, right) && role != "time") {
          a <- row_values(fits[[j]], responses[[j]], left)
          b <- row_values(fits[[i]], responses[[i]], right)
          if (!is.null(a)) a <- as.character(a)
          if (!is.null(b)) b <- as.character(b)
        } else {
          a <- row_order(fits[[j]], responses[[j]], role)
          b <- row_order(fits[[i]], responses[[i]], role)
        }
        if (!is.null(a) && !is.null(b) && !identical(a, b)) {
          .temporal_abort("Temporal candidates must use identical response rows and ordering.")
        }
      }
    }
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
