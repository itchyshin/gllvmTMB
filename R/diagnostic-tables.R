## Report-ready table extraction for gllvmTMB diagnostic objects.

#' Extract report-ready tables from diagnostic objects
#'
#' `diagnostic_table()` turns the metadata attached by [predictive_check()]
#' and [residuals.gllvmTMB_multi()] into plain data frames. It is the
#' public path for articles, reports, and tests that need the plotted
#' diagnostic rows, residual rows, row-status counts, or fit-health table
#' without inspecting object attributes directly.
#'
#' Scope: table extraction from existing
#' `attr(x, "gllvmTMB_diagnostic")` metadata on `predictive_check()`
#' plots and diagnostic residual data frames. This helper does not
#' compute new diagnostics, refit models, run formal residual tests, or
#' calibrate uncertainty. Richer article tables can build on this
#' stable metadata path once the diagnostic examples are restored.
#'
#' @param x A `ggplot` returned by [predictive_check()] or a data frame
#'   returned by `residuals(fit, type = "randomized_quantile")` or
#'   `residuals(fit, type = "simulation_rank")`.
#' @param table Table to extract. `"data"` returns plotted data for
#'   predictive-check plots or the residual rows themselves for residual
#'   objects; `"row_status"` counts residual row `status` values when
#'   present; `"fit_health_status"` returns counts of `PASS` / `WARN` /
#'   `FAIL` rows from [check_gllvmTMB()]; `"check_gllvmTMB"` returns the
#'   full fit-health table attached to the diagnostic object.
#' @return A plain data frame.
#' @export
#' @examples
#' \donttest{
#' set.seed(3)
#' n <- 24
#' df <- data.frame(
#'   unit = factor(rep(seq_len(n), each = 2)),
#'   trait = factor(rep(c("a", "b"), n)),
#'   value = rpois(2 * n, lambda = 2)
#' )
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + latent(0 + trait | unit, d = 1),
#'   data = df,
#'   trait = "trait",
#'   unit = "unit",
#'   family = poisson()
#' )
#' p <- predictive_check(fit, type = "rq_qq", seed = 1)
#' diagnostic_table(p, table = "row_status")
#' diagnostic_table(p, table = "fit_health_status")
#' diagnostic_table(p, table = "data")
#'
#' r <- residuals(fit, type = "randomized_quantile", seed = 1)
#' diagnostic_table(r, table = "data")
#' }
diagnostic_table <- function(
  x,
  table = c("data", "row_status", "fit_health_status", "check_gllvmTMB")
) {
  choices <- c("data", "row_status", "fit_health_status", "check_gllvmTMB")
  if (missing(table)) {
    table <- choices[[1L]]
  } else {
    ## Reject malformed selectors without allowing an explicit NULL or
    ## the full choices vector to silently select the default table.
    if (!is.character(table) || !is.null(dim(table)) ||
        !length(table) || (length(table) == 1L &&
          (is.na(table) || !nzchar(table)))) {
      cli::cli_abort(c(
        "{.arg table} should be one of {.val {choices}}.",
        ">" = "Select one table, for example {.code diagnostic_table(x, table = \"row_status\")}."
      ))
    }
    if (length(table) != 1L) {
      stop("'arg' must be of length 1")
    }
    ## Preserve base match.arg() errors and unambiguous abbreviations.
    table <- match.arg(table, choices)
  }
  if (missing(x)) {
    cli::cli_abort(c(
      "{.arg x} must carry {.pkg gllvmTMB} diagnostic metadata.",
      ">" = "Pass a result of {.fn predictive_check} or diagnostic {.fn residuals}."
    ))
  }
  meta <- .gllvmTMB_diagnostic_metadata(x)

  switch(
    table,
    data = .gllvmTMB_diagnostic_data_table(x, meta),
    row_status = .gllvmTMB_diagnostic_row_status_table(x, meta),
    fit_health_status = .gllvmTMB_diagnostic_fit_health_status_table(meta),
    check_gllvmTMB = .gllvmTMB_diagnostic_check_table(meta)
  )
}

.gllvmTMB_validate_diagnostic_metadata <- function(meta) {
  ## An empty list is legitimate on a residual frame: the frame itself
  ## supplies the rows. Never partially match a similarly named field.
  if (!is.list(meta) || is.data.frame(meta) || !is.null(dim(meta)) ||
      (length(meta) && (is.null(names(meta)) || anyNA(names(meta)) ||
        any(!nzchar(names(meta))) || anyDuplicated(names(meta)) > 0L))) {
    cli::cli_abort(c(
      "{.arg x} does not carry valid {.pkg gllvmTMB} diagnostic metadata.",
      ">" = "Regenerate the diagnostic with {.fn predictive_check} or {.fn residuals} on a {.cls gllvmTMB_multi} fit."
    ))
  }
  meta
}

.gllvmTMB_diagnostic_metadata <- function(x) {
  meta <- attr(x, "gllvmTMB_diagnostic", exact = TRUE)
  if (is.null(meta) || !(is.list(x) || is.environment(x) ||
      inherits(x, c("ggplot", "ggplot2::ggplot")) || is.matrix(x) ||
      inherits(x, "Matrix"))) {
    cli::cli_abort(c(
      "{.arg x} does not carry {.pkg gllvmTMB} diagnostic metadata.",
      ">" = "Use {.fn predictive_check} or {.fn residuals} on a {.cls gllvmTMB_multi} fit before calling {.fn diagnostic_table}."
    ))
  }
  .gllvmTMB_validate_diagnostic_metadata(meta)
}

.gllvmTMB_is_diagnostic_table <- function(x) {
  is.data.frame(x) || is.matrix(x) || inherits(x, "Matrix")
}

.gllvmTMB_diagnostic_data_table <- function(x, meta) {
  meta <- .gllvmTMB_validate_diagnostic_metadata(meta)
  data <- meta[["data", exact = TRUE]]
  if (is.null(data) && .gllvmTMB_is_diagnostic_table(x)) {
    data <- x
  }
  if (!.gllvmTMB_is_diagnostic_table(data)) {
    cli::cli_abort(c(
      "No diagnostic row data are attached to {.arg x}.",
      ">" = "Try {.code diagnostic_table(x, table = \"check_gllvmTMB\")} or refit with the current diagnostic helpers."
    ))
  }
  .gllvmTMB_plain_diagnostic_data_frame(data)
}

.gllvmTMB_diagnostic_row_status_table <- function(x, meta) {
  data <- .gllvmTMB_diagnostic_data_table(x, meta)
  if (!"status" %in% names(data)) {
    return(data.frame(
      status = "not_recorded",
      n = nrow(data),
      stringsAsFactors = FALSE
    ))
  }
  status <- data[["status", exact = TRUE]]
  if (!is.atomic(status) || !is.null(dim(status)) ||
      length(status) != nrow(data)) {
    cli::cli_abort(c(
      "The diagnostic {.field status} column must contain one value per row.",
      ">" = "Regenerate the residual rows or supply a vector of row-status labels."
    ))
  }
  missing_status <- is.na(status)
  status <- tryCatch(as.character(status), error = function(e) NULL)
  if (is.null(status) || length(status) != nrow(data) ||
      !is.null(dim(status))) {
    cli::cli_abort(c(
      "The diagnostic {.field status} column cannot be converted to row labels.",
      ">" = "Supply a character or factor status vector with one entry per row."
    ))
  }
  status[missing_status | is.na(status) | status == ""] <- "missing"
  if (!length(status)) {
    return(data.frame(status = character(), n = integer(), stringsAsFactors = FALSE))
  }
  ## Match table() ordering for ordinary labels, independent of unused
  ## factor levels, names on the source vector, or source row order.
  tab <- table(status, useNA = "no")
  data.frame(
    status = names(tab),
    n = as.integer(tab),
    stringsAsFactors = FALSE
  )
}

.gllvmTMB_diagnostic_fit_health_status_table <- function(meta) {
  meta <- .gllvmTMB_validate_diagnostic_metadata(meta)
  status <- meta[["fit_health_status", exact = TRUE]]
  if (!.gllvmTMB_is_diagnostic_table(status)) {
    cli::cli_abort(c(
      "No fit-health status table is attached to {.arg x}.",
      ">" = "Regenerate the diagnostic with fit-health checks or request {.code table = \"data\"}."
    ))
  }
  .gllvmTMB_plain_diagnostic_data_frame(status)
}

.gllvmTMB_diagnostic_check_table <- function(meta) {
  meta <- .gllvmTMB_validate_diagnostic_metadata(meta)
  check <- meta[["check_gllvmTMB", exact = TRUE]]
  if (.gllvmTMB_is_diagnostic_table(check)) {
    return(.gllvmTMB_plain_diagnostic_data_frame(check))
  }
  # If check_gllvmTMB() was attempted but errored for this fit (its message is
  # captured in fit_health_error), surface the failure as a single diagnostic
  # row rather than aborting: one failing fit must not break a whole report or
  # pkgdown article that tabulates several fits together.
  errors <- meta[["fit_health_error", exact = TRUE]]
  check_error <- NULL
  if ((is.character(errors) || is.list(errors)) && is.null(dim(errors)) &&
      sum(names(errors) %in% "check_gllvmTMB") == 1L) {
    check_error <- errors[["check_gllvmTMB", exact = TRUE]]
  }
  if (is.character(check_error) && is.null(dim(check_error)) &&
      length(check_error) == 1L && !is.na(check_error) &&
      nzchar(trimws(check_error))) {
    return(.gllvmTMB_plain_diagnostic_data_frame(data.frame(
      component = "check_gllvmTMB",
      status = "ERROR",
      value = NA_character_,
      threshold = NA_character_,
      message = paste0("check_gllvmTMB() could not be computed: ", unname(check_error)),
      action = "inspect convergence, sdreport, and identifiability for this fit",
      stringsAsFactors = FALSE
    )))
  }
  cli::cli_abort(c(
    "No {.fn check_gllvmTMB} table is attached to {.arg x}.",
    ">" = "Run {.fn check_gllvmTMB} on the original fit or regenerate the diagnostic with fit-health checks."
  ))
}

.gllvmTMB_plain_diagnostic_data_frame <- function(x) {
  ## Strip container-specific attributes without dropping column classes
  ## (including factors, dates and legitimate list columns). In particular,
  ## do not rely on a tibble or data.table method to reset row names.
  out <- tryCatch({
    if (!.gllvmTMB_is_diagnostic_table(x)) {
      stop("not a two-dimensional diagnostic table")
    }
    if (inherits(x, "Matrix")) {
      x <- as.matrix(x)
    }
    if (is.matrix(x)) {
      ## optional = TRUE preserves supplied names but can leave an unnamed
      ## matrix without column names. Supply base-style defaults only when
      ## names are absent; do not repair duplicate or malformed names.
      if (is.null(colnames(x)) && ncol(x) > 0L) {
        colnames(x) <- paste0("V", seq_len(ncol(x)))
      }
      x <- as.data.frame(x, stringsAsFactors = FALSE, optional = TRUE)
    }
    if (!is.data.frame(x) || typeof(x) != "list") {
      stop("invalid data frame storage")
    }
    class(x) <- "data.frame"
    nr <- nrow(x)
    nm <- names(x)
    if (length(nr) != 1L || is.na(nr) || nr < 0L ||
        length(nm) != length(x) || anyNA(nm) || any(!nzchar(nm)) ||
        anyDuplicated(nm) > 0L ||
        any(!vapply(x, function(column) {
          !is.null(column) && NROW(column) == nr
        }, logical(1L)))) {
      stop("invalid column names or inconsistent row counts")
    }
    attributes(x) <- list(
      names = nm,
      row.names = .set_row_names(nr),
      class = "data.frame"
    )
    x
  }, error = function(e) NULL)
  if (is.null(out)) {
    cli::cli_abort(c(
      "The attached diagnostic table is malformed or cannot be converted to a plain data frame.",
      ">" = "Supply a data frame or matrix with unique column names and consistent row counts, or regenerate the diagnostic."
    ))
  }
  out
}
