## ---------------------------------------------------------------------
## Small utilities used across the gllvmTMB-native R/ tree.
##
## The legacy package's `R/utils.R` was a 841-line catch-all of
## sdmTMB single-response engine helpers (sdmTMBcontrol(), get_pars(),
## replicate_df(), make_category_svc(), expand_time(), etc.). All of
## those were tied to the cut single-response API; the gllvmTMB-multi
## engine in `R/fit-multi.R` does not use them. What remains here are
## the small helpers that the parser (`R/parsing.R`) and other
## utility-using files (`R/plot.R`) still reach for.
## ---------------------------------------------------------------------

#' Safely deparse a language object back to a single string
#' @keywords internal
#' @noRd
safe_deparse <- function(x, collapse = " ") {
  paste(deparse(x, 500L), collapse = collapse)
}

#' Pull a printable label out of a call expression
#' @keywords internal
#' @noRd
extract_call_name <- function(call_element, max_width = 80) {
  if (is.call(call_element)) {
    text <- safe_deparse(call_element)
  } else {
    text <- as.character(call_element)
  }
  if (nchar(text) > max_width) {
    if (max_width <= 3L) {
      text <- substr(text, 1L, max_width)
    } else {
      text <- paste0(substr(text, 1L, max_width - 3L), "...")
    }
  }
  text
}

#' Make user text safe to paste into a cli message
#'
#' cli reads `{` and `}` in a message as code, so a trait called `a{b}` stops
#' the call with "object 'b' not found". Pass trait names, levels, column names
#' and `conditionMessage()` text through this function before pasting them into
#' a message. Text that belongs inside markup must be interpolated as a value
#' instead, as in `"{.val {trait}}"`, because an unpaired brace breaks the
#' markup even when it is doubled. Interpolated values must not be escaped.
#' @keywords internal
#' @noRd
.gllvmTMB_cli_escape <- function(x) {
  gsub("([{}])", "\\1\\1", x)
}

#' Is the {ggplot2} package installed?
#' @keywords internal
#' @noRd
ggplot2_installed <- function() {
  requireNamespace("ggplot2", quietly = TRUE)
}
