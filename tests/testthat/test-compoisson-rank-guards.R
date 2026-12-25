cmp_guard_error <- function(expr, pattern, guidance = NULL) {
  condition <- tryCatch(force(expr), error = identity)
  expect_s3_class(condition, "error")
  if (!inherits(condition, "error")) return(invisible(NULL))
  expect_true(inherits(condition, "rlang_error") ||
                inherits(condition, "cli_error"))
  message <- gsub("[[:space:]]+", " ", conditionMessage(condition))
  expect_match(message, pattern, ignore.case = TRUE)
  if (!is.null(guidance)) {
    expect_match(message, guidance, ignore.case = TRUE)
  }
  invisible(condition)
}

cmp_guard_inputs <- function() {
  list(y = c(1, 2, 3, 4, 2, 1),
       group = c(1L, 1L, 2L, 2L, 3L, 3L),
       trait = rep(1:2, 3L),
       kernels = list(diag(3), diag(3)))
}

cmp_guard_data <- function(...) {
  args <- cmp_guard_inputs()
  changes <- list(...)
  for (key in names(changes)) args[key] <- changes[key]
  do.call(gllvmTMB:::.compoisson_rank_data, args)
}

cmp_guard_report <- function() {
  list(eta = c(0, 0), log_partition = c(1, 1))
}

cmp_guard_tape <- function() {
  list(par = c(intercept = 0, log_exponent = 0),
       fn = function(parameters) 2,
       gr = function(parameters) rep(0, length(parameters)),
       report = cmp_guard_report)
}

cmp_guard_object <- function() {
  structure(list(loglik = -12.5, nobs = 6L,
                 parameters = c(intercept_1 = 0.2, log_exponent = 0,
                                intercept_2 = -0.3, variance_left_1 = 0),
                 traits = c("a", "b")),
            class = "gllvmTMB_compoisson_rank_fit")
}

cmp_guard_selection <- function(...) {
  args <- list(formula = traits(a, b) ~ 1,
               data = data.frame(a = c(1, 2), b = c(2, 3), site = c("x", "y")),
               ranks = list(left = 0L, right = 0L),
               criterion = "blocked_cv", unit = "site", dots = list(),
               tie_atol = 0, folds = 1:2, max_candidates = Inf)
  changes <- list(...)
  for (key in names(changes)) args[key] <- changes[key]
  do.call(gllvmTMB:::.lv_compoisson_rank_selection, args)
}

test_that("COM-Poisson family retains its public specification", {
  family <- COMPoisson()
  expect_identical(class(family), c("gllvmTMB_compoisson_rank_family", "family"))
  expect_identical(family$family, "compoisson_rate")
  expect_identical(family$link, "log")
  expect_identical(names(family), c("family", "link"))
  expect_length(formals(COMPoisson), 0L)
})

test_that("numeric predicates distinguish vectors, scalars and integer boundaries", {
  numeric_vector <- gllvmTMB:::.compoisson_rank_numeric
  scalar <- gllvmTMB:::.compoisson_rank_scalar
  integer_vector <- gllvmTMB:::.compoisson_rank_integer
  expect_true(numeric_vector(c(a = 1L, b = 2L)))
  expect_true(numeric_vector(numeric()))
  expect_true(scalar(c(a = 1)))
  expect_true(integer_vector(c(0, 1, .Machine$integer.max)))
  for (x in list(TRUE, "1", factor("1"), matrix(1), list(1),
                 as.Date("2020-01-01"), 1 + 1i)) {
    expect_false(numeric_vector(x))
    expect_false(scalar(x))
    expect_false(integer_vector(x))
  }
  for (x in list(numeric(), NA_real_, NaN, Inf, -Inf, c(1, 2))) {
    expect_false(scalar(x))
  }
  for (x in list(numeric(), -1, 0.1, Inf, NaN, NA_real_,
                 .Machine$integer.max + 1)) {
    expect_false(integer_vector(x))
  }
})

test_that("native data preserve cell ordering, aggregation and support", {
  d <- cmp_guard_data()
  expect_identical(d$compoisson_rank_objective, 1L)
  expect_equal(unname(d$observed_count), rep(1, 6))
  expect_equal(unname(d$count_sum), cmp_guard_inputs()$y)
  expect_equal(unname(d$log_factorial_sum), lgamma(cmp_guard_inputs()$y + 1))
  expect_identical(d$group_index, rep(0:2, each = 2L))
  expect_identical(d$trait_index, rep(0:1, 3L))
  expect_equal(d$left_root, diag(3))
  expect_equal(d$right_root, diag(3))
  expect_equal(d$support_log_factorial, lgamma(1:91))
  expect_silent(gllvmTMB:::.compoisson_rank_check_data(d))

  repeated <- cmp_guard_data(group = c(1, 1, 1, 1, 3, 3), support = 1)
  expect_equal(unname(repeated$observed_count), c(2, 2, 1, 1))
  expect_equal(unname(repeated$count_sum), c(4, 6, 2, 1))
  expect_identical(repeated$group_index, c(0L, 0L, 1L, 1L))
  expect_equal(repeated$support_log_factorial, c(0, 0))
  expect_equal(dim(repeated$left_root), c(2L, 2L))
  expect_silent(gllvmTMB:::.compoisson_rank_check_data(repeated))
})

test_that("native count vectors and logical masks are checked before indexing", {
  for (y in list(NULL, numeric(), "1", TRUE, factor(1:6), matrix(1:6, 3),
                 list(1), 1 + 1i, as.Date("2020-01-01"))) {
    cmp_guard_error(cmp_guard_data(y = y), "count vector", "logical vector")
  }
  for (keep in list(NULL, TRUE, rep(1, 6), rep(NA, 6),
                    matrix(TRUE, 3, 2), factor(rep(TRUE, 6)))) {
    cmp_guard_error(cmp_guard_data(keep = keep), "mask value", "logical vector")
  }
  for (bad in list(-1, 0.5, Inf, -Inf, NaN)) {
    y <- cmp_guard_inputs()$y
    y[1] <- bad
    cmp_guard_error(cmp_guard_data(y = y), "nonnegative integer", "original counts")
    expect_silent(cmp_guard_data(y = y, keep = c(FALSE, rep(TRUE, 5))))
  }
  cmp_guard_error(cmp_guard_data(keep = rep(FALSE, 6)), "nonnegative integer")
  cmp_guard_error(cmp_guard_data(y = rep(NA_real_, 6)), "nonnegative integer")
  missing <- cmp_guard_data(y = c(NA_real_, 0, 3, 4, 2, 1))
  expect_equal(sum(missing$observed_count), 5)
  expect_true(0 %in% missing$count_sum)
  expect_silent(cmp_guard_data(y = rep(0L, 6)))
  expect_silent(cmp_guard_data(y = c(-1, 2, 3, 4, 2, 1),
                              keep = c(FALSE, rep(TRUE, 5))))
})

test_that("native group and trait indices reject malformed and unsupported values", {
  bad_indices <- list(NULL, 1L, rep("1", 6), rep(TRUE, 6),
                      matrix(1:6, 3), factor(rep(1:2, 3)),
                      c(0, 1:5), c(-1, 1:5), c(1.5, 1:5),
                      c(NA_real_, 1:5), c(NaN, 1:5), c(Inf, 1:5),
                      c(.Machine$integer.max + 1, 1:5))
  for (x in bad_indices) {
    cmp_guard_error(cmp_guard_data(group = x), "positive integer group", "one-based")
    cmp_guard_error(cmp_guard_data(trait = x), "positive integer group", "one-based")
  }
  cmp_guard_error(cmp_guard_data(trait = rep(c(1, 3), 3)),
                  "consecutive trait", "without gaps")
  cmp_guard_error(cmp_guard_data(keep = rep(c(TRUE, FALSE), 3)),
                  "measured count for every trait", "training split")
  cmp_guard_error(cmp_guard_data(y = rep(c(1, NA_real_), 3)),
                  "measured count for every trait")
  expect_silent(cmp_guard_data(group = rep(c(1, 3), each = 3)))
})

test_that("native support and kernels enforce type, dimensions and definiteness", {
  for (x in list(NULL, numeric(), "90", TRUE, matrix(2), 0, -1, 1.5,
                 NA_real_, NaN, Inf, -Inf, c(1, 2), .Machine$integer.max)) {
    cmp_guard_error(cmp_guard_data(support = x), "positive integer endpoint",
                    "single positive integer")
  }
  for (x in list(NULL, list(), list(diag(3)), rep(list(diag(3)), 3),
                 diag(2), data.frame(a = 1, b = 2))) {
    cmp_guard_error(cmp_guard_data(kernels = x), "two group kernels", "exactly two")
  }
  asymmetric <- diag(3)
  asymmetric[1, 2] <- 0.5
  for (x in list(NULL, 1:3, matrix("a", 3, 3), matrix(TRUE, 3, 3),
                 matrix(1, 2, 3), diag(2), asymmetric,
                 diag(c(1, NA_real_, 1)), diag(c(1, Inf, 1)),
                 diag(c(1, NaN, 1)))) {
    cmp_guard_error(cmp_guard_data(kernels = list(x, diag(3))),
                    "finite symmetric matrix", "row and column")
  }
  for (x in list(matrix(1, 3, 3), diag(c(1, -1, 1)), diag(c(1, 0, 1)))) {
    cmp_guard_error(cmp_guard_data(kernels = list(diag(3), x)),
                    "positive definite", "duplicate group")
  }
  expect_silent(cmp_guard_data(kernels = list(diag(c(1, 1, 0)), diag(3)),
                              keep = c(TRUE, TRUE, TRUE, TRUE, FALSE, FALSE)))
})

test_that("oversized counts and aggregated statistics fail cleanly", {
  y <- cmp_guard_inputs()$y
  y[1] <- .Machine$double.xmax
  cmp_guard_error(suppressWarnings(cmp_guard_data(y = y)),
                  "too large|nonfinite", "data-entry")
  y <- rep(1e305, 6)
  cmp_guard_error(suppressWarnings(cmp_guard_data(y = y, group = rep(1, 6))),
                  "aggregated|too large", "data-entry")
})

test_that("partition support vectors reject malformed log factorials", {
  check <- gllvmTMB:::.compoisson_rank_support
  expect_silent(check(c(0, 0)))
  expect_silent(check(lgamma(1:91)))
  for (x in list(NULL, numeric(), 0, TRUE, c("0", "0"), matrix(c(0, 0)),
                 c(0, NA_real_), c(0, NaN), c(0, Inf),
                 c(-1, 0), c(0, 1), c(1, 1), c(0, 0, 2, 1))) {
    cmp_guard_error(check(x), "support_log_factorial", "lgamma")
  }
})

test_that("tail guards reject invalid reports and dispersion without recycling", {
  tail_bound <- gllvmTMB:::.compoisson_rank_tail
  support <- lgamma(1:91)
  report <- cmp_guard_report()
  bad_reports <- list(NULL, 1, list(), data.frame(eta = 0, log_partition = 1),
                      list(eta = 0), list(log_partition = 1),
                      list(eta = numeric(), log_partition = numeric()),
                      list(eta = c(0, 1), log_partition = 1))
  for (x in bad_reports) {
    cmp_guard_error(tail_bound(x, 1, support), "eta and log_partition", "fresh report")
  }
  for (key in c("eta", "log_partition")) {
    for (x in list(c("0", "1"), c(TRUE, FALSE), matrix(1:2),
                   c(NA_real_, 1), c(NaN, 1), c(Inf, 1), c(-Inf, 1))) {
      bad <- report
      bad[[key]] <- x
      cmp_guard_error(tail_bound(bad, 1, support), "eta and log_partition")
    }
  }
  for (x in list(NULL, numeric(), TRUE, "1", matrix(1), c(1, 2),
                 0, -1, NA_real_, NaN, Inf, -Inf)) {
    cmp_guard_error(tail_bound(report, x, support), "finite positive", "natural scale")
  }
  cmp_guard_error(tail_bound(report, 1, c(0, NA_real_)), "support_log_factorial")
})

test_that("tail calculations retain finite and unsafe-support behavior", {
  tail_bound <- gllvmTMB:::.compoisson_rank_tail
  report <- cmp_guard_report()
  bound <- tail_bound(report, 1, lgamma(1:91))
  expect_length(bound, 1L)
  expect_true(is.finite(bound))
  expect_gte(bound, 0)
  expect_lt(bound, 1e-11)
  expect_identical(tail_bound(report, 1, c(0, 0)), Inf)
  expect_identical(tail_bound(list(eta = 100, log_partition = 100),
                              1, lgamma(1:91)), Inf)
  expect_identical(tail_bound(list(eta = .Machine$double.xmax, log_partition = 1),
                              1, lgamma(1:91)), Inf)
  expect_equal(tail_bound(list(eta = 0, log_partition = 1), 1, lgamma(1:91)),
               bound)
})

test_that("native objective lists require complete data and consistent statistics", {
  check <- gllvmTMB:::.compoisson_rank_check_data
  d <- cmp_guard_data()
  for (x in list(NULL, 1, list(), data.frame(a = 1))) {
    cmp_guard_error(check(x), "complete native", "Rebuild")
  }
  for (key in names(d)) {
    bad <- d
    bad[[key]] <- NULL
    cmp_guard_error(check(bad), "complete native")
  }
  for (x in list(0, 2, TRUE, "1", NA_real_, c(1, 1), matrix(1))) {
    bad <- d
    bad$compoisson_rank_objective <- x
    cmp_guard_error(check(bad), "complete native")
  }
  for (key in c("observed_count", "count_sum", "log_factorial_sum")) {
    for (x in list(numeric(), "1", TRUE, matrix(rep(1, 6)), 1,
                   c(-1, rep(1, 5)), c(Inf, rep(1, 5)),
                   c(NA_real_, rep(1, 5)), c(NaN, rep(1, 5)))) {
      bad <- d
      bad[[key]] <- x
      cmp_guard_error(check(bad), "cell statistics", "Recompute")
    }
  }
  for (key in c("observed_count", "count_sum")) {
    bad <- d
    bad[[key]][1] <- 1.5
    cmp_guard_error(check(bad), "cell statistics")
  }
  bad <- d
  bad$observed_count[1] <- 0
  cmp_guard_error(check(bad), "cell statistics")
  bad <- d
  bad$support_log_factorial <- c(0, Inf)
  cmp_guard_error(check(bad), "support_log_factorial")
})

test_that("native data indices and kernel roots are safe for tape construction", {
  check <- gllvmTMB:::.compoisson_rank_check_data
  d <- cmp_guard_data()
  for (key in c("group_index", "trait_index")) {
    for (x in list(1L, matrix(0:5), rep(TRUE, 6), rep("1", 6),
                   c(-1, rep(0, 5)), c(0.5, rep(0, 5)),
                   c(NA_real_, rep(0, 5)), c(Inf, rep(0, 5)),
                   rep(1, 6), rep(c(0, 2), 3),
                   c(.Machine$integer.max, rep(0, 5)))) {
      bad <- d
      bad[[key]] <- x
      cmp_guard_error(check(bad), "zero-based", "without gaps")
    }
  }
  for (key in c("left_root", "right_root")) {
    for (x in list(1:3, diag(2), matrix(1, 3, 2), matrix("1", 3, 3),
                   diag(c(1, 0, 1)), diag(c(1, -1, 1)),
                   diag(c(1, NA_real_, 1)), diag(c(1, Inf, 1)))) {
      bad <- d
      bad[[key]] <- x
      cmp_guard_error(check(bad), "kernel root", "Cholesky")
    }
  }
})

test_that("rank, starting exponent, scale and loading signs fail before TMB", {
  tape <- gllvmTMB:::.compoisson_rank_tape
  check <- gllvmTMB:::.compoisson_rank_check_ranks
  for (x in list(c(0L, 0L), c(1, 0), c(left = 1, right = 1))) {
    expect_silent(check(x))
  }
  for (x in list(NULL, numeric(), 1, 0:2, c("0", "1"), c(TRUE, FALSE),
                 matrix(0:1), c(0, NA_real_), c(0, Inf), c(0, NaN),
                 c(-1, 0), c(0, 2), c(0, 0.5))) {
    cmp_guard_error(tape(NULL, x), "ranks zero and one", "rank 0 or 1")
    cmp_guard_error(gllvmTMB:::.compoisson_rank_fit(NULL, x), "ranks zero and one")
  }
  for (x in list(NULL, numeric(), "1", TRUE, matrix(1), c(1, 1),
                 NA_real_, NaN, Inf, -Inf, 0, -1)) {
    cmp_guard_error(tape(NULL, 0:1, exponent = x), "exponent", "strictly positive")
    cmp_guard_error(tape(NULL, 0:1, scale = x), "starting scale", "strictly positive")
  }
  for (x in list(NULL, numeric(), TRUE, "1", matrix(1), 0, 2, 0.5,
                 c(1, NA_real_), c(1, NaN), c(1, Inf), c(-1, 0))) {
    cmp_guard_error(tape(NULL, 0:1, right_loading_sign = x),
                    "right_loading_sign", "repeating vector")
  }
  for (x in list(1, -1, c(1, -1), c(1, -1, 1))) {
    cmp_guard_error(tape(NULL, 0:1, right_loading_sign = x), "complete native")
  }
  cmp_guard_error(gllvmTMB:::.compoisson_rank_fit_start(NULL, 0:1, 1, 1),
                  "complete native")
  cmp_guard_error(gllvmTMB:::.compoisson_rank_fit(NULL, 0:1), "complete native")
  zeros <- cmp_guard_data(y = rep(c(0, 1), 3))
  cmp_guard_error(tape(zeros, 0:1), "positive measured count", "training split")
})

test_that("packed parameter checks preserve repeated TMB parameter names", {
  check <- gllvmTMB:::.compoisson_rank_parameters
  par <- c(intercept = 0, intercept = 1, log_exponent = log(1.2),
           sd_left = 0, sd_right = 0.5)
  expect_equal(unname(check(par)), 1.2)
  for (x in list(NULL, numeric(), 1, TRUE, "1", matrix(1),
                 c(intercept = 1), c(log_exponent = 0, log_exponent = 0),
                 stats::setNames(c(1, 0), c("", "log_exponent")),
                 stats::setNames(c(1, 0), c(NA_character_, "log_exponent")))) {
    cmp_guard_error(check(x), "exactly one log_exponent", "parameter vector")
  }
  for (x in list(Inf, -Inf, NA_real_, NaN, 1000, -1000)) {
    cmp_guard_error(check(c(log_exponent = x)), "finite positive domain",
                    "strictly positive")
  }
  for (x in list(NA_real_, NaN, Inf, -Inf)) {
    cmp_guard_error(check(c(intercept = x, log_exponent = 0)),
                    "must all be finite", "starting estimates")
  }
})

test_that("evaluation validates tape functions, parameter order and support first", {
  evaluate <- gllvmTMB:::.compoisson_rank_evaluate
  tape <- cmp_guard_tape()
  d <- cmp_guard_data()
  for (x in list(NULL, 1, list(), list(fn = function(x) 1),
                 list(fn = 1, report = cmp_guard_report),
                 list(fn = function(x) 1, report = FALSE))) {
    cmp_guard_error(evaluate(x, tape$par, d), "callable fn and report", "fresh objective")
  }
  cmp_guard_error(evaluate(tape, unname(tape$par), d), "named numeric vector")
  cmp_guard_error(evaluate(tape, rev(tape$par), d), "order or length", "ordering")
  cmp_guard_error(evaluate(tape, c(tape$par, extra = 1), d), "order or length")
  bad <- tape
  bad$par <- "x"
  cmp_guard_error(evaluate(bad, tape$par, d), "order or length")
  for (x in list(NULL, 1, list(), data.frame(a = 1))) {
    cmp_guard_error(evaluate(tape, tape$par, x), "data containing", "partition support")
  }
  bad <- tape
  bad$fn <- function(parameters) {
    cli::cli_abort(c(
      "Unexpected objective evaluation.",
      ">" = "Validate the supplied support before calling the objective."
    ))
  }
  cmp_guard_error(evaluate(bad, tape$par, list(support_log_factorial = 0)),
                  "support_log_factorial")
  expect_equal(evaluate(tape, tape$par, d)$loss, 2)
  expect_lt(evaluate(tape, tape$par, d)$tail, 1e-11)
  tape$par <- NULL
  expect_equal(evaluate(tape, c(log_exponent = 0),
                        list(support_log_factorial = lgamma(1:91)))$loss, 2)
})

test_that("evaluation rejects invalid objective results and unsafe partition bounds", {
  evaluate <- gllvmTMB:::.compoisson_rank_evaluate
  d <- cmp_guard_data()
  for (x in list(NULL, numeric(), TRUE, "1", c(1, 2), NA_real_, NaN, Inf, -Inf)) {
    tape <- cmp_guard_tape()
    tape$fn <- local({
      value <- x
      function(parameters) value
    })
    cmp_guard_error(evaluate(tape, tape$par, d), "finite partition check", "finite loss")
  }
  tape <- cmp_guard_tape()
  tape$report <- function() list(eta = Inf, log_partition = 1)
  cmp_guard_error(evaluate(tape, tape$par, d), "eta and log_partition")
  tape <- cmp_guard_tape()
  tape$report <- function() list(eta = 100, log_partition = 100)
  cmp_guard_error(evaluate(tape, tape$par, d), "finite partition check", "increase")
  tape <- cmp_guard_tape()
  d$support_log_factorial <- c(0, 0)
  cmp_guard_error(evaluate(tape, tape$par, d), "finite partition check")
})

test_that("structured selection checks its boundary before dispatching rank helpers", {
  cmp_guard_error(cmp_guard_selection(criterion = "aic"),
                  "requires blocked CV", "group-aligned")
  for (x in list(NULL, "a ~ 1", a ~ 1, ~ 1, cbind(a, b) ~ 1)) {
    cmp_guard_error(cmp_guard_selection(formula = x), "wide", "left-hand side")
  }
  for (x in list(traits(a) ~ 1, traits(a, log(b)) ~ 1, traits(a, 1) ~ 1)) {
    cmp_guard_error(cmp_guard_selection(formula = x), "at least two", "transformations")
  }
  cmp_guard_error(cmp_guard_selection(formula = traits(a, a) ~ 1),
                  "distinct numeric", "nonempty data frame")
  for (x in list(NULL, 1, matrix(1:4, 2), data.frame(),
                 data.frame(a = 1, b = "b", site = "x"),
                 data.frame(a = factor(1), b = 2, site = "x"),
                 data.frame(a = 1, b = 2))) {
    cmp_guard_error(cmp_guard_selection(data = x), "distinct numeric")
  }
  for (x in list(NULL, "", "unknown", NA_character_, TRUE, c("site", "a"),
                 matrix("site"))) {
    cmp_guard_error(cmp_guard_selection(unit = x), "existing unit")
  }
  for (x in list(NULL, TRUE, "0", matrix(0), -1, Inf, -Inf,
                 NA_real_, NaN, c(0, 1))) {
    cmp_guard_error(cmp_guard_selection(tie_atol = x), "tie tolerance", "greater than")
  }
  for (x in list(NULL, TRUE, "1", matrix(1), -1, 0, -Inf, 1.5,
                 NA_real_, NaN, c(1, 2))) {
    cmp_guard_error(cmp_guard_selection(max_candidates = x),
                    "maximum number", "whole number")
  }
})

test_that("structured selection rejects malformed controls and group labels", {
  for (x in list(NULL, TRUE, list(1), list(extra = TRUE),
                 list(missing = "omit"), list(silent = TRUE, silent = FALSE),
                 data.frame(silent = TRUE))) {
    cmp_guard_error(cmp_guard_selection(dots = x), "default fitting", "Remove extra")
  }
  for (x in list(1, "TRUE", NA, logical(), c(TRUE, FALSE), matrix(TRUE))) {
    cmp_guard_error(cmp_guard_selection(dots = list(silent = x)),
                    "silent control", "TRUE")
  }
  for (x in list(c("", "y"), c(NA_character_, "y"), c(1, Inf),
                 c(1, NaN), c(1, NA_real_))) {
    d <- data.frame(a = 1:2, b = 2:3, site = x)
    cmp_guard_error(cmp_guard_selection(data = d), "nonmissing unit", "group|identifier")
  }
  d <- data.frame(a = 1:2, b = 2:3)
  d$site <- I(list("x", "y"))
  cmp_guard_error(cmp_guard_selection(data = d), "nonmissing unit")
  d$site <- I(matrix(1:4, 2))
  cmp_guard_error(cmp_guard_selection(data = d), "nonmissing unit")
})

test_that("selected fit methods retain logLik attributes and coefficient order", {
  fit <- cmp_guard_object()
  value <- stats::logLik(fit)
  expect_s3_class(value, "logLik")
  expect_identical(as.numeric(value), -12.5)
  expect_identical(attr(value, "df"), NA_integer_)
  expect_identical(attr(value, "nobs"), 6L)
  expect_identical(stats::nobs(fit), 6L)
  expect_identical(stats::coef(fit), c(a = 0.2, b = -0.3))
  expect_identical(stats::coef(fit, ignored = TRUE), c(a = 0.2, b = -0.3))
  fit$nobs <- 6
  expect_identical(stats::nobs(fit), 6)
  expect_identical(attr(stats::logLik(fit), "nobs"), 6)
})

test_that("selected fit methods reject malformed objects and likelihood fields", {
  methods <- list(gllvmTMB:::logLik.gllvmTMB_compoisson_rank_fit,
                  gllvmTMB:::nobs.gllvmTMB_compoisson_rank_fit,
                  gllvmTMB:::coef.gllvmTMB_compoisson_rank_fit)
  for (method in methods) {
    for (x in list(NULL, list(), 1, unclass(cmp_guard_object()),
                   structure(1, class = "gllvmTMB_compoisson_rank_fit"))) {
      cmp_guard_error(method(x), "selected COM-Poisson rank fit", "blocked")
    }
  }
  for (x in list(NULL, numeric(), TRUE, "6", matrix(6), c(1, 2), 0, -1,
                 1.5, NA_real_, NaN, Inf, -Inf)) {
    fit <- cmp_guard_object()
    fit$nobs <- x
    cmp_guard_error(stats::nobs(fit), "positive integer nobs", "measured responses")
    cmp_guard_error(stats::logLik(fit), "positive integer nobs")
  }
  for (x in list(NULL, numeric(), TRUE, "1", matrix(1), c(1, 2),
                 NA_real_, NaN, Inf, -Inf)) {
    fit <- cmp_guard_object()
    fit$loglik <- x
    cmp_guard_error(stats::logLik(fit), "finite scalar loglik", "converged fit")
  }
  fit <- cmp_guard_object()
  fit$parameters <- NULL
  expect_identical(stats::nobs(fit), 6L)
  expect_equal(as.numeric(stats::logLik(fit)), -12.5)
})

test_that("coef verifies parameters, names and trait-to-intercept correspondence", {
  for (x in list(NULL, numeric(), TRUE, "1", matrix(1), c(1, 2),
                 c(intercept_1 = NA_real_, intercept_2 = 0),
                 c(intercept_1 = Inf, intercept_2 = 0),
                 c(intercept_1 = 1, intercept_1 = 2),
                 stats::setNames(1:2, c("", "intercept_2")),
                 stats::setNames(1:2, c(NA_character_, "intercept_2")))) {
    fit <- cmp_guard_object()
    fit$parameters <- x
    cmp_guard_error(stats::coef(fit), "parameters vector", "named parameters")
  }
  for (x in list(NULL, character(), 1:2, factor(c("a", "b")), matrix(c("a", "b")),
                 "a", c("a", "a"), c("a", ""), c("a", NA_character_),
                 c("a", "b", "c"))) {
    fit <- cmp_guard_object()
    fit$traits <- x
    cmp_guard_error(stats::coef(fit), "one intercept", "matching lengths")
  }
  fit <- cmp_guard_object()
  fit$parameters <- c(log_exponent = 0)
  cmp_guard_error(stats::coef(fit), "one intercept")
  fit <- cmp_guard_object()
  fit$loglik <- NULL
  fit$nobs <- NULL
  expect_identical(stats::coef(fit), c(a = 0.2, b = -0.3))
})

test_that("held scoring validates training metadata before creating a native tape", {
  score <- gllvmTMB:::.compoisson_rank_held_score
  d <- cmp_guard_data()
  fit <- list(ranks = c(0L, 0L), packed = cmp_guard_tape()$par,
              nobs = 4L, loglik = -2)
  for (x in list(NULL, 1, list(), data.frame(a = 1))) {
    cmp_guard_error(score(x, d), "complete COM-Poisson training fit", "converged")
  }
  for (key in names(fit)) {
    bad <- fit
    bad[[key]] <- NULL
    cmp_guard_error(score(bad, d), "complete COM-Poisson training fit")
  }
  for (x in list(TRUE, "4", 0, -1, 1.5, Inf, NA_real_, NaN, c(1, 2))) {
    bad <- fit
    bad$nobs <- x
    cmp_guard_error(score(bad, d), "positive integer nobs")
  }
  for (x in list(TRUE, "1", Inf, NA_real_, NaN, c(1, 2))) {
    bad <- fit
    bad$loglik <- x
    cmp_guard_error(score(bad, d), "finite loglik")
  }
  bad <- fit
  bad$ranks <- c(0, 2)
  cmp_guard_error(score(bad, d), "ranks zero and one")
  bad <- fit
  bad$packed <- c(intercept = 1)
  cmp_guard_error(score(bad, d), "log_exponent")
  cmp_guard_error(score(fit, NULL), "complete native")
  for (n in c(6L, 7L)) {
    bad <- fit
    bad$nobs <- n
    cmp_guard_error(score(bad, d), "valid held-block score", "training split")
  }
})

test_that("mocked held scoring preserves the joint likelihood difference", {
  testthat::local_mocked_bindings(
    .compoisson_rank_tape = function(data, ranks, ...) cmp_guard_tape(),
    .package = "gllvmTMB"
  )
  d <- cmp_guard_data()
  fit <- list(ranks = c(0L, 0L), packed = cmp_guard_tape()$par,
              nobs = 4L, loglik = -1.5)
  result <- gllvmTMB:::.compoisson_rank_held_score(fit, d)
  expect_equal(result$log_score, -0.5)
  expect_equal(result$n_train, 4)
  expect_equal(result$n_held, 2)
  expect_lt(result$tail, 1e-11)
  fit$packed <- rev(fit$packed)
  cmp_guard_error(gllvmTMB:::.compoisson_rank_held_score(fit, d),
                  "parameter orders differ", "kernel names")
  fit$packed <- cmp_guard_tape()$par
  fit$loglik <- -3
  cmp_guard_error(gllvmTMB:::.compoisson_rank_held_score(fit, d),
                  "valid held-block score", "held groups")
})

test_that("mocked fitting keeps repeated starts and selects the best finite endpoint", {
  starts <- list()
  testthat::local_mocked_bindings(
    .compoisson_rank_fit_start = function(data, ranks, exponent, scale,
                                          right_loading_sign = 1) {
      starts[[length(starts) + 1L]] <<- list(exponent, scale, right_loading_sign)
      list(loglik = -abs(exponent - 1.1),
           parameters = c(intercept = 1, log_exponent = log(exponent)),
           packed = c(intercept = 1, log_exponent = log(exponent)),
           active = c(FALSE, FALSE), information = 1, tail = 0,
           converged = TRUE, diagnostic = NULL)
    },
    .package = "gllvmTMB"
  )
  result <- gllvmTMB:::.compoisson_rank_fit(cmp_guard_data(), c(1L, 1L))
  expect_true(result$converged)
  expect_equal(result$chosen, 3L)
  expect_equal(result$nobs, 6)
  expect_equal(result$npar, 2L)
  expect_equal(result$loglik, 0)
  expect_length(starts, 3L)
  expect_equal(starts[[1L]], list(0.85, 1, 1))
  expect_equal(starts[[2L]], list(1.35, 0.6, 1))
  expect_equal(starts[[3L]], list(1.1, 0.8, c(1, -1)))
  starts <- list()
  result <- gllvmTMB:::.compoisson_rank_fit(cmp_guard_data(), c(0L, 1L))
  expect_length(starts, 2L)
  expect_true(result$converged)
})

test_that("mocked failed starts retain their diagnostics without a compiled fit", {
  testthat::local_mocked_bindings(
    .compoisson_rank_fit_start = function(data, ranks, exponent, scale, ...) {
      list(loglik = NA_real_, converged = FALSE,
           diagnostic = paste("Rejected exponent", exponent))
    },
    .package = "gllvmTMB"
  )
  result <- gllvmTMB:::.compoisson_rank_fit(NULL, c(1L, 1L))
  expect_false(result$converged)
  expect_null(result$fit)
  expect_true(is.na(result$loglik))
  expect_length(result$attempts, 3L)
  expect_match(result$diagnostic, "No native COM-Poisson training start qualified")
  expect_match(result$diagnostic, "Start 3")
  expect_match(result$diagnostic, "Rejected exponent")
})

test_that("optimizer tape and gradient guards work with lightweight R functions", {
  fake <- cmp_guard_tape()
  fake$gr <- NULL
  testthat::local_mocked_bindings(
    .compoisson_rank_tape = function(...) fake,
    .package = "gllvmTMB"
  )
  start <- gllvmTMB:::.compoisson_rank_fit_start
  cmp_guard_error(start(NULL, 0:1, 1, 1), "gradient, and report", "Rebuild")
  fake <- cmp_guard_tape()
  fake$par <- c(intercept = 0)
  cmp_guard_error(start(NULL, 0:1, 1, 1), "log_exponent")
  fake <- cmp_guard_tape()
  fake$gr <- function(parameters) numeric()
  result <- start(cmp_guard_data(), 0:1, 1, 1)
  expect_false(result$converged)
  expect_match(result$raw$message, "invalid type or length")
  expect_match(result$diagnostic, "optimizer did not return an endpoint")
  fake <- cmp_guard_tape()
  fake$gr <- function(parameters) rep(Inf, length(parameters))
  result <- start(cmp_guard_data(), 0:1, 1, 1)
  expect_false(result$converged)
  expect_match(result$raw$message, "gradient is nonfinite")
})

test_that("pure R quadratic tape exercises the checked optimizer happy path", {
  fake <- cmp_guard_tape()
  fake$fn <- function(parameters) 2 + sum(parameters^2) / 2
  fake$gr <- function(parameters) unname(parameters)
  testthat::local_mocked_bindings(
    .compoisson_rank_tape = function(...) fake,
    .package = "gllvmTMB"
  )
  result <- gllvmTMB:::.compoisson_rank_fit_start(cmp_guard_data(), 0:1, 1, 1)
  expect_true(result$converged)
  expect_equal(result$loglik, -2)
  expect_equal(result$information, 1, tolerance = 1e-8)
  expect_equal(result$packed, fake$par)
  expect_equal(result$score, c(0, 0))
  expect_lt(result$tail, 1e-11)
})

test_that("mocked structured selection validates measured counts and training masks", {
  kernels <- list(diag(2), diag(2))
  for (j in seq_along(kernels)) {
    dimnames(kernels[[j]]) <- list(c("x", "y"), c("x", "y"))
  }
  training <- c(TRUE, FALSE)
  failed <- FALSE
  testthat::local_mocked_bindings(
    .lv_rank_terms = function(...) {
      list(left = list(matched = quote(kernel_latent(d = 1L))),
           right = list(matched = quote(kernel_latent(d = 1L))))
    },
    .lv_rank_grid = function(...) list(left = 0L, right = 0L),
    .lv_named_blocked_kernels = function(...) kernels,
    .lv_select_blocked_grid = function(grid, folds, measured, score, refit,
                                       tie_atol, groups, ...) {
      score(list(left = 0L, right = 0L), training)
    },
    .compoisson_rank_fit = function(data, ranks) {
      if (failed) {
        return(list(converged = FALSE, diagnostic = "Mock training failure"))
      }
      list(converged = TRUE, fit = list(ranks = ranks))
    },
    .compoisson_rank_held_score = function(fit, full_data) {
      list(log_score = -1)
    },
    .package = "gllvmTMB"
  )
  expect_equal(cmp_guard_selection(), -1)
  for (x in list(-1, 0.5, Inf, -Inf, NaN)) {
    d <- data.frame(a = c(1, x), b = 2:3, site = c("x", "y"))
    cmp_guard_error(cmp_guard_selection(data = d), "finite nonnegative integer",
                    "original count")
  }
  for (x in list(TRUE, c(TRUE, NA), c(1, 0), matrix(c(TRUE, FALSE)))) {
    training <- x
    cmp_guard_error(cmp_guard_selection(), "training mask", "fold assignment")
  }
  training <- c(TRUE, FALSE)
  failed <- TRUE
  cmp_guard_error(cmp_guard_selection(), "Mock training failure", "training counts")
})

test_that("mocked structured refit preserves trait names and variance labels", {
  kernels <- list(diag(2), diag(2))
  for (j in seq_along(kernels)) {
    dimnames(kernels[[j]]) <- list(c("x", "y"), c("x", "y"))
  }
  configuration <- list(left = 1L, right = 0L)
  testthat::local_mocked_bindings(
    .lv_rank_terms = function(...) {
      list(left = list(matched = quote(kernel_latent(d = 1L))),
           right = list(matched = quote(kernel_latent(d = 1L))))
    },
    .lv_rank_grid = function(...) list(left = 1L, right = 0L),
    .lv_named_blocked_kernels = function(...) kernels,
    .lv_rank_formula = function(formula, terms, configuration) formula,
    .lv_select_blocked_grid = function(grid, folds, measured, score, refit,
                                       tie_atol, groups, ...) refit(configuration),
    .compoisson_rank_fit = function(data, ranks) {
      list(converged = TRUE, attempts = list(),
           fit = list(ranks = ranks, loglik = -4, nobs = 4L,
                      parameters = c(intercept = 1, intercept = 2,
                                     log_exponent = 0, sd_left = 0,
                                     sd_left = 1, sd_right = 0, sd_right = 1)))
    },
    .package = "gllvmTMB"
  )
  result <- cmp_guard_selection()
  expect_s3_class(result$fit, "gllvmTMB_compoisson_rank_fit")
  expect_identical(stats::coef(result$fit), c(a = 1, b = 2))
  expect_identical(stats::nobs(result$fit), 4L)
  expect_identical(names(result$fit$parameters),
                   c("intercept_1", "intercept_2", "log_exponent",
                     "variance_left_1", "variance_left_2",
                     "variance_right_1", "variance_right_2"))
  configuration <- list(left = 2, right = 0)
  cmp_guard_error(cmp_guard_selection(), "ranks zero and one", "rank 0 or 1")
})
