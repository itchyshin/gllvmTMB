# Report-ready tidy tables returned by the covariance/correlation extractors
# carry internal provenance columns (notably `validation_row`, which indexes the
# internal validation register with codes such as "EXT-18"). Those columns are
# required by internal machinery and tests, but they are maintainer bookkeeping,
# not reader-facing content, so they must not surface when the table is printed.
#
# `.reportable_table()` tags such a table with the `gllvmTMB_reportable_table`
# class; the `print` method below hides the internal columns from display while
# leaving them in the object for programmatic and machinery use.

# Columns that are internal provenance and should never print reader-facing.
.reportable_internal_cols <- c("validation_row")

#' @keywords internal
#' @noRd
.reportable_table <- function(x) {
  if (!is.data.frame(x)) {
    return(x)
  }
  class(x) <- unique(c("gllvmTMB_reportable_table", class(x)))
  x
}

#' Print a report-ready gllvmTMB covariance/correlation table
#'
#' Prints the reader-facing columns of a report-ready table returned by
#' [extract_Sigma_table()] or [extract_correlations()]. The complete object is
#' returned invisibly for programmatic use.
#'
#' @param x A `gllvmTMB_reportable_table` object.
#' @param ... Passed to the data-frame print method.
#' @return `x`, invisibly.
#' @keywords internal
#' @exportS3Method print gllvmTMB_reportable_table
print.gllvmTMB_reportable_table <- function(x, ...) {
  if (!is.data.frame(x)) {
    cli::cli_abort(c(
      "{.arg x} must be a data frame.",
      ">" = "Print the original reportable table returned by a covariance extractor."
    ))
  }
  visible <- x
  class(visible) <- "data.frame"
  hidden <- intersect(.reportable_internal_cols, names(visible))
  if (length(hidden) > 0L) {
    visible <- visible[, setdiff(names(visible), hidden), drop = FALSE]
  }
  print_visible <- function(digits = NULL, ..., max_rows = NULL, title = NULL) {
    if (!is.null(digits) && (!is.numeric(digits) || length(digits) != 1L ||
        !is.null(dim(digits)) || !is.finite(digits) || digits != trunc(digits) ||
        digits < 1L || digits > 22L)) {
      cli::cli_abort(c(
        "{.arg digits} must be a single integer between 1 and 22.",
        ">" = "Use a value such as {.code digits = 3} or leave it as NULL."
      ))
    }
    if (identical(max_rows, Inf)) max_rows <- NULL
    if (!is.null(max_rows) && (!is.numeric(max_rows) || length(max_rows) != 1L ||
        !is.null(dim(max_rows)) || !is.finite(max_rows) || max_rows < 0 ||
        max_rows != trunc(max_rows) || max_rows > .Machine$integer.max)) {
      cli::cli_abort(c(
        "{.arg max_rows} must be a single non-negative integer or {.code Inf}.",
        ">" = "Use a row limit such as {.code max_rows = 10} or leave it as NULL."
      ))
    }
    if (!is.null(title) && (!is.character(title) || length(title) != 1L ||
        !is.null(dim(title)) || is.na(title) || !nzchar(trimws(title)))) {
      cli::cli_abort(c(
        "{.arg title} must be a single non-empty character string.",
        ">" = "Supply a descriptive title or leave {.arg title} as NULL."
      ))
    }
    if (!is.null(max_rows) && max_rows < nrow(visible)) {
      visible <- visible[seq_len(max_rows), , drop = FALSE]
    }
    if (!is.null(title)) {
      cat(title, "\n", sep = "")
    }
    print(visible, digits = digits, ...)
  }
  print_visible(...)
  invisible(x)
}
