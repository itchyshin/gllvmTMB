## Remaining #1397 follow-ups after the fit-time empty-category warning
## (#1541) and the collapsed-increment boundary flag (#1833):
##   * the original empty-middle repro must WARN in check_gllvmTMB();
##   * a factor response with unused top levels must warn and add a
##     check row, without changing the fitted K;
##   * integer codes still cannot declare intended K.

.ordinal_1397_data <- function(drop_top = FALSE, empty = integer()) {
  set.seed(8)
  n <- 60L
  d <- expand.grid(
    trait = factor("a"),
    unit = factor(sprintf("u%02d", seq_len(n)))
  )
  y <- as.integer(cut(
    rnorm(n) + rnorm(n, sd = 0.7),
    c(-Inf, -1, -0.3, 0.4, 1.2, Inf)
  ))
  for (k in empty) y[y == k] <- k + 1L
  if (isTRUE(drop_top)) y[y == 5L] <- 4L
  d$y_int <- y
  d
}

.fit_ordinal_1397 <- function(data, family = ordinal_probit(), se = FALSE) {
  gllvmTMB(
    value ~ 1,
    data = data,
    unit = "unit",
    trait = "trait",
    family = family,
    control = gllvmTMBcontrol(n_init = 1, se = se)
  )
}

.collect_warnings_1397 <- function(expr) {
  w <- list()
  val <- withCallingHandlers(
    expr,
    warning = function(cnd) {
      w[[length(w) + 1L]] <<- cnd
      invokeRestart("muffleWarning")
    }
  )
  list(value = val, warnings = w)
}

test_that("#1397: empty intermediate category WARNs check_gllvmTMB() via boundary_ordinal_cutpoint", {
  skip_on_cran()
  d <- .ordinal_1397_data(empty = 3L)
  d$value <- d$y_int
  fit <- suppressMessages(suppressWarnings(.fit_ordinal_1397(d, se = TRUE)))
  expect_true("boundary_ordinal_cutpoint" %in% fit$fit_health$boundary_flags)
  chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
  flag_rows <- chk[chk$component == "boundary_flags", , drop = FALSE]
  expect_true(any(flag_rows$status == "WARN"))
  expect_true(any(flag_rows$value == "boundary_ordinal_cutpoint"))
})

test_that("#1397: unused top level of a factor response warns and adds a check row", {
  skip_on_cran()
  d <- .ordinal_1397_data(drop_top = TRUE)
  d$value <- ordered(d$y_int, levels = 1:5)
  for (fam in list(ordinal_probit(), ordinal_logit())) {
    got <- .collect_warnings_1397(
      suppressMessages(.fit_ordinal_1397(d, family = fam))
    )
    unused <- vapply(
      got$warnings,
      function(cnd) inherits(cnd, "gllvmTMB_ordinal_unused_top_level"),
      logical(1)
    )
    expect_true(any(unused))
    msg <- conditionMessage(got$warnings[[which(unused)[[1L]]]])
    expect_match(msg, "top level", fixed = TRUE)
    expect_match(msg, "5", fixed = TRUE)
    expect_match(msg, "K = 4", fixed = TRUE)
    ## Fitted K stays the largest observed code: two free increments.
    expect_length(
      got$value$opt$par[names(got$value$opt$par) == "ordinal_log_increments"],
      2L
    )
    expect_identical(got$value$ordinal_unused_top$unused, "5")
    expect_identical(got$value$ordinal_unused_top$K, 4L)

    chk <- check_gllvmTMB(got$value, laplace_accuracy = FALSE)
    row <- chk[chk$component == "ordinal_unused_top_level_a", , drop = FALSE]
    expect_equal(nrow(row), 1L)
    expect_identical(row$status, "WARN")
    expect_match(row$value, "unused: 5; fitted K = 4", fixed = TRUE)
  }
})

test_that("#1397: two unused top factor levels are both named", {
  skip_on_cran()
  d <- .ordinal_1397_data(drop_top = TRUE)
  d$value <- ordered(d$y_int, levels = 1:6)
  got <- .collect_warnings_1397(
    suppressMessages(.fit_ordinal_1397(d))
  )
  unused <- vapply(
    got$warnings,
    function(cnd) inherits(cnd, "gllvmTMB_ordinal_unused_top_level"),
    logical(1)
  )
  expect_true(any(unused))
  msg <- conditionMessage(got$warnings[[which(unused)[[1L]]]])
  expect_match(msg, "5", fixed = TRUE)
  expect_match(msg, "6", fixed = TRUE)
  expect_identical(got$value$ordinal_unused_top$unused, "5, 6")
})

test_that("#1397: integer unused top category stays silent (K cannot be declared)", {
  skip_on_cran()
  d <- .ordinal_1397_data(drop_top = TRUE)
  d$value <- d$y_int
  got <- .collect_warnings_1397(
    suppressMessages(.fit_ordinal_1397(d))
  )
  unused <- vapply(
    got$warnings,
    function(cnd) inherits(cnd, "gllvmTMB_ordinal_unused_top_level"),
    logical(1)
  )
  expect_false(any(unused))
  expect_null(got$value$ordinal_unused_top)
  expect_length(
    got$value$opt$par[names(got$value$opt$par) == "ordinal_log_increments"],
    2L
  )
  chk <- check_gllvmTMB(got$value, laplace_accuracy = FALSE)
  expect_false(any(grepl("^ordinal_unused_top_level_", chk$component)))
})

test_that("#1397: a fully observed factor response does not warn about unused top levels", {
  skip_on_cran()
  d <- .ordinal_1397_data()
  d$value <- ordered(d$y_int, levels = 1:5)
  got <- .collect_warnings_1397(
    suppressMessages(.fit_ordinal_1397(d))
  )
  unused <- vapply(
    got$warnings,
    function(cnd) inherits(cnd, "gllvmTMB_ordinal_unused_top_level"),
    logical(1)
  )
  expect_false(any(unused))
  expect_null(got$value$ordinal_unused_top)
  chk <- check_gllvmTMB(got$value, laplace_accuracy = FALSE)
  expect_false(any(grepl("^ordinal_unused_top_level_", chk$component)))
  expect_false("boundary_ordinal_cutpoint" %in% got$value$fit_health$boundary_flags)
})

test_that("#1397: unused-top warning does not change the K = 4 fit", {
  skip_on_cran()
  d_int <- .ordinal_1397_data(drop_top = TRUE)
  d_int$value <- d_int$y_int
  d_fac <- d_int
  d_fac$value <- ordered(d_int$y_int, levels = 1:5)
  fit_int <- suppressMessages(.fit_ordinal_1397(d_int))
  fit_fac <- suppressMessages(suppressWarnings(.fit_ordinal_1397(d_fac)))
  expect_equal(fit_fac$opt$objective, fit_int$opt$objective, tolerance = 1e-8)
  expect_equal(
    unname(fit_fac$opt$par),
    unname(fit_int$opt$par),
    tolerance = 1e-8
  )
})
