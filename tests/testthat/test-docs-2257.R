## Regression checks for the four documentation fixes from issue #2257
## (refs #1344, #1361 part 3, #1382, #1391).
##
## R CMD check runs tests from <pkg>.Rcheck/tests/testthat; fall back to
## ../../00_pkg_src/gllvmTMB/ like test-oct4-news-doc-fixes.R.

.docs_2257_source_file <- function(...) {
  rel <- do.call(file.path, list(...))
  candidates <- c(
    testthat::test_path("..", "..", rel),
    testthat::test_path("..", "..", "00_pkg_src", "gllvmTMB", rel),
    testthat::test_path("..", "..", "..", "00_pkg_src", "gllvmTMB", rel)
  )
  found <- candidates[file.exists(candidates)]
  if (length(found) == 0L) {
    return(NA_character_)
  }
  found[[1L]]
}

.docs_2257_read <- function(...) {
  path <- .docs_2257_source_file(...)
  testthat::skip_if_not(
    is.character(path) && !is.na(path) && file.exists(path),
    paste("missing", file.path(...))
  )
  paste(readLines(path, warn = FALSE), collapse = "\n")
}

.docs_2257_delimited <- function(text, prefix, open_ch, close_ch, first_only = FALSE) {
  starts <- gregexpr(prefix, text, fixed = TRUE)[[1L]]
  if (length(starts) == 1L && starts[[1L]] < 1L) {
    return(character(0))
  }
  if (first_only) {
    starts <- starts[[1L]]
  }
  chars <- strsplit(text, "", fixed = TRUE)[[1L]]
  n <- length(chars)
  out <- character(length(starts))
  for (idx in seq_along(starts)) {
    open_pos <- starts[[idx]] + nchar(prefix) - 1L
    depth <- 0L
    close_pos <- n
    for (p in seq.int(open_pos, n)) {
      if (chars[[p]] == open_ch) {
        depth <- depth + 1L
      } else if (chars[[p]] == close_ch) {
        depth <- depth - 1L
        if (depth == 0L) {
          close_pos <- p
          break
        }
      }
    }
    out[[idx]] <- substr(text, open_pos + 1L, close_pos - 1L)
  }
  out
}

.docs_2257_rd_value <- function(rd_text) {
  res <- .docs_2257_delimited(rd_text, "\\value{", "{", "}", first_only = TRUE)
  if (length(res) == 0L) "" else res[[1L]]
}

.docs_2257_roxygen_return <- function(r_text, fn_name) {
  fn_m <- regexpr(paste0("\n", fn_name, " <- function"), r_text, fixed = TRUE)
  if (fn_m < 1L) {
    return("")
  }
  head_text <- substr(r_text, 1L, fn_m)
  matches <- gregexpr("#' @return", head_text, fixed = TRUE)[[1L]]
  if (length(matches) == 1L && matches[[1L]] < 1L) {
    return("")
  }
  start <- matches[[length(matches)]]
  tail_text <- substr(head_text, start, nchar(head_text))
  stop_m <- regexpr("\n#' @[a-zA-Z]+|\n[^#]", tail_text)
  if (stop_m > 1L) {
    substr(tail_text, 1L, stop_m - 1L)
  } else {
    tail_text
  }
}

test_that("fit-diagnostics.Rmd matches pd_hessian PASS and three non-PASS rows (#2257, #1344)", {
  text <- .docs_2257_read("vignettes", "articles", "fit-diagnostics.Rmd")
  expect_false(grepl("`pd_hessian` warns here", text, fixed = TRUE))
  expect_false(grepl("the two warnings", text, fixed = TRUE))
  expect_match(text, "`pd_hessian` passes here", fixed = TRUE)
  expect_match(text, "convergence_status", fixed = TRUE)
  expect_match(text, "boundary_flags", fixed = TRUE)
  expect_match(text, "near_zero_psi_unit", fixed = TRUE)
  expect_match(text, "three non-PASS rows", fixed = TRUE)
})

test_that("pitfalls.Rmd passes explicit unit = to suggest_lambda_constraint() (#2257, #1361)", {
  text <- .docs_2257_read("vignettes", "articles", "pitfalls.Rmd")
  calls <- .docs_2257_delimited(text, "suggest_lambda_constraint(", "(", ")")
  nonempty <- calls[nzchar(trimws(calls))]
  expect_gt(length(nonempty), 0L)
  for (args in nonempty) {
    expect_match(args, '\\bunit\\s*=\\s*"site"', perl = TRUE)
  }
})

test_that("bootstrap_Sigma documents coverage_ceiling, level, and what in @return and Rd (#2257, #1382)", {
  rd_val <- .docs_2257_rd_value(.docs_2257_read("man", "bootstrap_Sigma.Rd"))
  r_ret <- .docs_2257_roxygen_return(
    .docs_2257_read("R", "bootstrap-sigma.R"),
    "bootstrap_Sigma"
  )
  for (field in c("coverage_ceiling", "level", "what")) {
    expect_match(rd_val, paste0("\\item{\\code{", field, "}}"), fixed = TRUE)
    expect_match(r_ret, paste0("\\item{`", field, "`}"), fixed = TRUE)
  }
})

test_that("loading_ci documents pd_hessian and ci_status in @return and Rd (#2257, #1391)", {
  rd_val <- .docs_2257_rd_value(.docs_2257_read("man", "loading_ci.Rd"))
  r_ret <- .docs_2257_roxygen_return(
    .docs_2257_read("R", "loading-ci.R"),
    "loading_ci"
  )
  for (field in c("pd_hessian", "ci_status")) {
    expect_match(rd_val, paste0("\\code{", field, "}"), fixed = TRUE)
    expect_match(r_ret, paste0("`", field, "`"), fixed = TRUE)
  }
})
