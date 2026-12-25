## Lightweight parity and state-guard tests. No TMB fit or simulation is
## required; the consistency backend is replaced only within individual tests.

guard_diagnostic <- function(meta, x = list()) {
  attr(x, "gllvmTMB_diagnostic") <- meta
  x
}

guard_auto_fit <- function(fids = c(1L, 1L, 2L, 2L),
                           tids = c(0L, 0L, 1L, 1L)) {
  structure(list(
    tmb_data = list(family_id_vec = fids, trait_id = tids),
    data = data.frame(trait = factor(c("a", "a", "b", "b"))),
    trait_col = "trait"
  ), class = "gllvmTMB_multi")
}

guard_cc_fit <- function(par = c(a = 0, b = 1)) {
  structure(list(
    tmb_data = list(y = c(1, 2, 3)),
    tmb_obj = list(
      par = par,
      simulate = function(complete) {
        stopifnot(isTRUE(complete))
        list(y = c(3, 2, 1))
      }
    )
  ), class = "gllvmTMB_multi")
}

guard_cc_result <- function() {
  structure(list(
    marginal_p_value = 0.8,
    marginal_bias = c(a = 0.1, b = -0.1),
    joint_p_value = NA_real_,
    flagged_parameters = character(),
    n_sim = 10L,
    threshold = 0.5,
    diagnostics = "no_centring_warning",
    raw = list(),
    warnings = character(),
    call = quote(gllvmTMB_check_consistency(fit))
  ), class = "gllvmTMB_check_consistency")
}

guard_cc_raw <- function(obj, n, estimate) {
  lapply(seq_len(n), function(i) list(gradient = c(i, -i)))
}

test_that("diagnostic selection is scalar, exact or unambiguously abbreviated", {
  rows <- data.frame(value = 1:3)
  x <- guard_diagnostic(list(data = rows))
  expect_identical(diagnostic_table(x), rows)
  expect_identical(diagnostic_table(x, "data"), rows)
  expect_identical(diagnostic_table(x, "d"), rows)
  expect_identical(diagnostic_table(x, "row"), diagnostic_table(x, "row_status"))
  for (bad in list(NULL, NA_character_, 1L, TRUE, factor("data"),
                   matrix("data"), list("data"), "", character())) {
    expect_error(diagnostic_table(x, bad), "table", class = "rlang_error")
  }
  for (bad in c(" ", "DATA", "other")) {
    expect_error(diagnostic_table(x, bad), "should be one of", class = "simpleError")
  }
  expect_error(diagnostic_table(x, c("data", "row_status")),
               "must be of length 1", class = "simpleError")
  err <- tryCatch(diagnostic_table(x, "not_a_table"), error = identity)
  expect_s3_class(err, "simpleError")
  msg <- gsub("[[:space:]]+", " ", conditionMessage(err))
  expect_match(msg, "should be one of", fixed = TRUE)
  expect_match(msg, "row_status", fixed = TRUE)
  expect_error(diagnostic_table(), "metadata")
  expect_error(diagnostic_table(NULL), "metadata")
  expect_error(diagnostic_table(data.frame(a = 1)), "metadata")
  expect_error(diagnostic_table(guard_diagnostic(list(data = rows), 1)), "metadata")
  partial <- structure(list(), gllvmTMB_diagnostic_extra = list(data = rows))
  expect_error(diagnostic_table(partial), "metadata")
})

test_that("diagnostic metadata rejects corrupt containers and partial field names", {
  for (bad in list(1, TRUE, "metadata", data.frame(a = 1), list(1),
                   matrix(list(1)), structure(list(1), names = NA_character_),
                   structure(list(1, 2), names = c("data", "data")))) {
    expect_error(diagnostic_table(guard_diagnostic(bad)), "metadata")
  }
  expect_error(.gllvmTMB_diagnostic_data_table(list(), 1), "metadata")
  expect_error(.gllvmTMB_diagnostic_check_table(FALSE), "metadata")
  expect_error(.gllvmTMB_diagnostic_fit_health_status_table("bad"), "metadata")
  x <- guard_diagnostic(list(data_extra = data.frame(a = 1)))
  expect_error(diagnostic_table(x), "No diagnostic row data")
  expect_error(diagnostic_table(x, "fit_health_status"), "fit-health")
  expect_error(diagnostic_table(x, "check_gllvmTMB"), "check_gllvmTMB")
  for (bad in list(1, "rows", list(value = 1:3), array(1, c(1, 1, 1)))) {
    expect_error(diagnostic_table(guard_diagnostic(list(data = bad))), "row data")
  }
})

test_that("plain diagnostic frames are deterministic and do not mutate source objects", {
  rows <- data.frame(
    status = factor(c("ok", "bad"), levels = c("unused", "bad", "ok")),
    when = as.Date(c("2025-01-01", "2025-01-02")),
    row.names = c("first", "second")
  )
  rows$details <- I(list(1:2, 3:4))
  attr(rows, "method") <- "randomized_quantile"
  attr(rows, "other_cache") <- TRUE
  class(rows) <- c("mock_diagnostic_frame", "data.frame")
  x <- guard_diagnostic(list(), rows)
  before <- x
  out <- diagnostic_table(x)
  expect_identical(class(out), "data.frame")
  expect_identical(names(out), c("status", "when", "details"))
  expect_identical(rownames(out), c("1", "2"))
  expect_null(attr(out, "method"))
  expect_null(attr(out, "other_cache"))
  expect_null(attr(out, "gllvmTMB_diagnostic"))
  expect_identical(out$status, rows$status)
  expect_identical(out$when, rows$when)
  expect_identical(out$details, rows$details)
  expect_identical(x, before)
  expect_identical(diagnostic_table(x), out)
  expect_identical(.gllvmTMB_plain_diagnostic_data_frame(out), out)
  override <- data.frame(value = 42L)
  expect_identical(diagnostic_table(guard_diagnostic(list(data = override), rows)), override)
  expect_identical(.gllvmTMB_plain_diagnostic_data_frame(data.frame()), data.frame())
  zero_cols <- data.frame(row.names = c("x", "y"))
  expect_identical(dim(.gllvmTMB_plain_diagnostic_data_frame(zero_cols)), c(2L, 0L))
})

test_that("matrix and tibble diagnostic tables reduce to ordinary frames", {
  m <- matrix(1:6, 3, dimnames = list(c("a", "b", "c"), c("u", "v")))
  expected <- data.frame(u = 1:3, v = 4:6)
  x <- guard_diagnostic(list(data = m, fit_health_status = m, check_gllvmTMB = m))
  for (which in c("data", "fit_health_status", "check_gllvmTMB")) {
    expect_identical(diagnostic_table(x, which), expected)
  }
  expect_identical(diagnostic_table(guard_diagnostic(list(), m)), expected)
  unnamed <- matrix(1:4, 2)
  plain <- .gllvmTMB_plain_diagnostic_data_frame(unnamed)
  expect_identical(dim(plain), c(2L, 2L))
  expect_identical(plain, data.frame(V1 = 1:2, V2 = 3:4))
  expect_identical(diagnostic_table(guard_diagnostic(list(data = unnamed))), plain)
  expect_null(colnames(unnamed))
  duplicate <- unnamed
  colnames(duplicate) <- c("a", "a")
  expect_error(.gllvmTMB_plain_diagnostic_data_frame(duplicate), "malformed")
  if (requireNamespace("Matrix", quietly = TRUE)) {
    sparse <- Matrix::Matrix(m, sparse = TRUE)
    out <- diagnostic_table(guard_diagnostic(list(data = sparse)))
    expect_identical(class(out), "data.frame")
    expect_equal(out, expected)
    expect_identical(rownames(out), c("1", "2", "3"))
  }
  if (requireNamespace("tibble", quietly = TRUE)) {
    tbl <- tibble::as_tibble(expected)
    expect_identical(diagnostic_table(guard_diagnostic(list(data = tbl))), expected)
    expect_identical(diagnostic_table(guard_diagnostic(list(), tbl)), expected)
  }
})

test_that("broken frame storage and malformed status columns are rejected", {
  uneven <- structure(list(a = 1:2, b = 1:3), class = "data.frame", row.names = 1:2)
  duplicated <- data.frame(a = 1, b = 2)
  names(duplicated) <- c("a", "a")
  for (bad in list(uneven, duplicated, list(a = 1), 1, NULL)) {
    expect_error(.gllvmTMB_plain_diagnostic_data_frame(bad), "malformed")
  }
  list_status <- data.frame(id = 1:2)
  list_status$status <- I(list("ok", "bad"))
  matrix_status <- data.frame(id = 1:2)
  matrix_status$status <- I(matrix(1:4, 2))
  for (bad in list(list_status, matrix_status)) {
    expect_error(diagnostic_table(guard_diagnostic(list(data = bad)), "row_status"), "status")
  }
})

test_that("row counts preserve missing values, unused levels and empty schemas", {
  rows <- data.frame(status = factor(c("ok", NA, "", "bad", "ok", "missing"),
                                    levels = c("ok", "", "missing", "bad", "unused")))
  x <- guard_diagnostic(list(data = rows))
  counts <- diagnostic_table(x, "row_status")
  expect_identical(names(counts), c("status", "n"))
  expect_identical(counts$status, c("bad", "missing", "ok"))
  expect_identical(counts$n, c(1L, 3L, 2L))
  expect_identical(sum(counts$n), nrow(rows))
  expect_identical(diagnostic_table(guard_diagnostic(list(data = rows[6:1, , drop = FALSE])),
                                    "row_status"), counts)
  empty <- guard_diagnostic(list(data = rows[0, , drop = FALSE]))
  expect_identical(diagnostic_table(empty, "row_status"),
                   data.frame(status = character(), n = integer()))
  no_status <- guard_diagnostic(list(data = data.frame(id = 1:3)))
  expect_identical(diagnostic_table(no_status, "row_status"),
                   data.frame(status = "not_recorded", n = 3L))
  all_missing <- guard_diagnostic(list(data = data.frame(status = c(NA_real_, NaN))))
  expect_identical(diagnostic_table(all_missing, "row_status"),
                   data.frame(status = "missing", n = 2L))
})

test_that("fit-health extraction preserves captured failures without partial matching", {
  health <- data.frame(status = c("PASS", "WARN"), n = c(2L, 1L))
  check <- data.frame(component = "gradient", status = "PASS")
  meta <- list(fit_health_status = health, check_gllvmTMB = check,
               fit_health_error = c(check_gllvmTMB = "ignored"))
  expect_identical(.gllvmTMB_diagnostic_fit_health_status_table(meta), health)
  expect_identical(.gllvmTMB_diagnostic_check_table(meta), check)
  meta$check_gllvmTMB <- NULL
  meta$fit_health_error <- c(other = "unrelated", check_gllvmTMB = "solver {failed}")
  err <- .gllvmTMB_diagnostic_check_table(meta)
  expect_identical(class(err), "data.frame")
  expect_identical(nrow(err), 1L)
  expect_identical(names(err), c("component", "status", "value", "threshold", "message", "action"))
  expect_identical(err$status, "ERROR")
  expect_identical(err$component, "check_gllvmTMB")
  expect_identical(err$value, NA_character_)
  expect_match(err$message, "solver {failed}", fixed = TRUE)
  expect_match(err$action, "convergence")
  expect_identical(.gllvmTMB_diagnostic_check_table(list(
    fit_health_error = list(check_gllvmTMB = "solver {failed}")
  )), err)
  for (bad in list(NULL, "unnamed", NA_character_, c(check_gllvmTMB = ""),
                   c(check_gllvmTMB = NA_character_), c(check_gllvmTMB = "  "),
                   list(check_gllvmTMB = 1), list(check_gllvmTMB = c("a", "b")),
                   c(check_gllvmTMB_extra = "wrong"), c(check_gllvmTMB = "a", check_gllvmTMB = "b"))) {
    expect_error(.gllvmTMB_diagnostic_check_table(list(fit_health_error = bad)), "check_gllvmTMB")
  }
})

test_that("family ID lookup is positional, canonical and safe on invalid input", {
  ids <- c(0:15, 20L)
  labels <- c("gaussian", "binomial", "poisson", "lognormal", "Gamma",
              "nbinom2", "tweedie", "Beta", "betabinomial", "student",
              "truncated_poisson", "truncated_nbinom2", "delta_lognormal",
              "delta_gamma", "ordinal_probit", "nbinom1", "ordinal_logit")
  expect_identical(.family_name_from_id(ids), labels)
  expect_identical(.family_name_from_id(as.double(ids)), labels)
  expect_identical(.family_name_from_id(as.character(ids)), labels)
  expect_identical(.family_name_from_id(c(a = 20L, b = 14L)), rev(labels[c(15, 17)]))
  expect_identical(.family_name_from_id(integer()), character())
  expect_identical(.family_name_from_id(NULL), character())
  bad <- c(NA_real_, NaN, Inf, -Inf, -1, 1.5, 16, 19, 21, 1e100)
  expect_identical(.family_name_from_id(bad), rep(NA_character_, length(bad)))
  expect_identical(.family_name_from_id(c(2, NA, 20, -1)),
                   c("poisson", NA_character_, "ordinal_logit", NA_character_))
  expect_identical(.family_name_from_id(c("02", "1.0", "unknown", NA)), rep(NA_character_, 4))
  expect_identical(.family_name_from_id(factor(c("1", "2"))), rep(NA_character_, 2))
  expect_identical(.family_name_from_id(list(0, 1)), rep(NA_character_, 2))
  expect_identical(.family_name_from_id(TRUE), NA_character_)
})

test_that("auto residual validates fit, cache and legacy single-family storage", {
  for (bad in list(NULL, 1, "fit", list(), data.frame(a = 1))) {
    expect_error(check_auto_residual(bad))
  }
  expect_error(check_auto_residual(), class = "gllvmTMB_auto_residual_invalid_fit")
  expect_error(check_auto_residual(structure(1, class = "gllvmTMB_multi")), "storage")
  fit <- guard_auto_fit()
  ok <- list(status = "ok", messages = character())
  result <- withVisible(check_auto_residual(fit))
  expect_false(result$visible)
  expect_identical(result$value, ok)
  expect_silent(check_auto_residual(fit))
  for (bad in list(NULL, 1, "bad", data.frame(x = 1), matrix(1))) {
    broken <- fit
    broken$tmb_data <- bad
    expect_error(check_auto_residual(broken), "tmb_data")
  }
  broken <- fit
  broken$report <- 1
  expect_error(check_auto_residual(broken), "report")
  fit$report <- function() stop("must not evaluate")
  expect_identical(check_auto_residual(fit), ok)
  fit$report <- new.env(parent = emptyenv())
  expect_identical(check_auto_residual(fit), ok)
  fit$tmb_data <- list()
  expect_identical(check_auto_residual(fit), ok)
  fit$tmb_data <- list(family_id = 14L)
  expect_identical(check_auto_residual(fit), ok)
  fit$tmb_data <- list(family_id = 999L)
  expect_error(check_auto_residual(fit), "family_id")
  expect_identical(check_auto_residual(guard_auto_fit(integer(), integer())), ok)
  expect_identical(check_auto_residual(guard_auto_fit(c(2L, 2L), NULL)), ok)
  expect_error(check_auto_residual(guard_auto_fit(c(1L, 2L), NULL)), "trait_id")
})

test_that("auto residual rejects malformed family and trait vectors without coercion", {
  for (bad in list(NA_integer_, NaN, Inf, -Inf, -1L, 1.25, 16L, 999L,
                   "2", TRUE, factor("2"), list(2L), matrix(2L), 1e50)) {
    fit <- guard_auto_fit(bad, 0L)
    expect_error(check_auto_residual(fit), class = "gllvmTMB_auto_residual_invalid_fit")
  }
  for (bad in list(NA_integer_, NaN, Inf, -Inf, -1L, 0.5, 2L, 1e50,
                   TRUE, "0", factor("0"), list(0), matrix(0))) {
    fit <- guard_auto_fit(2L, bad)
    expect_error(check_auto_residual(fit), "trait_id")
  }
  expect_error(check_auto_residual(guard_auto_fit(2L, 0:1)), "same length")
  expect_error(check_auto_residual(guard_auto_fit(c(1L, NA), c(0L, 0L))), "family_id_vec")
  fit <- guard_auto_fit()
  fit$data$trait <- as.character(fit$data$trait)
  expect_error(check_auto_residual(fit), "factor")
  fit <- guard_auto_fit()
  fit$trait_col <- "other"
  expect_error(check_auto_residual(fit), "trait_col")
  fit$trait_col <- c("trait", "trait")
  expect_error(check_auto_residual(fit), "trait_col")
})

test_that("mixed families retain their condition class and ordinal traits stay silent", {
  fit <- guard_auto_fit(c(14, 14, 20, 20))
  expect_silent(check_auto_residual(fit))
  expect_identical(check_auto_residual(fit)$status, "ok")
  fit$tmb_data <- list2env(fit$tmb_data, parent = emptyenv())
  expect_silent(check_auto_residual(fit))
  fit <- guard_auto_fit(c(1L, 2L, 14L, 20L))
  levels(fit$data$trait) <- c("trait {one}", "trait two")
  err <- tryCatch(check_auto_residual(fit), error = identity)
  expect_s3_class(err, "gllvmTMB_auto_residual_incoherent")
  expect_match(conditionMessage(err), "Within-trait family mixing")
  expect_match(conditionMessage(err), "binomial, poisson")
  expect_match(conditionMessage(err), "ordinal_probit, ordinal_logit")
  expect_match(conditionMessage(err), "trait {one}", fixed = TRUE)
  expect_match(conditionMessage(err), "none")
})

test_that("simulation probes are defensive and compare response values, not attributes", {
  fit <- guard_cc_fit()
  expect_true(.gllvmTMB_cc_simulation_available(fit))
  for (bad in list(NULL, 1, list(), list(tmb_data = 1), list(tmb_obj = 1))) {
    expect_false(.gllvmTMB_cc_simulation_available(bad))
  }
  for (bad in list(NULL, 1, function(...) stop("no simulation"),
                   function(...) NULL, function(...) 1, function(...) list(),
                   function(...) list(y = 1:3),
                   function(...) list(y = c(a = 1, b = 2, c = 3)),
                   function(...) list(y = c(1, NA, 3)),
                   function(...) list(y = c(1, Inf, 3)),
                   function(...) list(y = 1:2),
                   function(...) list(y = matrix(3:1)),
                   function(...) list(y_extra = 3:1))) {
    broken <- fit
    broken$tmb_obj$simulate <- bad
    expect_false(.gllvmTMB_cc_simulation_available(broken))
  }
  fit$tmb_obj <- list2env(fit$tmb_obj, parent = emptyenv())
  fit$tmb_data <- list2env(fit$tmb_data, parent = emptyenv())
  expect_true(.gllvmTMB_cc_simulation_available(fit))
  fit$tmb_data$y <- numeric()
  expect_false(.gllvmTMB_cc_simulation_available(fit))
})

test_that("consistency fit and argument guards run before backend work", {
  for (bad in list(NULL, 1, list(), "fit")) {
    expect_error(gllvmTMB_check_consistency(bad))
  }
  expect_error(gllvmTMB_check_consistency(), "fitted")
  expect_error(gllvmTMB_check_consistency(structure(1, class = "gllvmTMB_multi")), "storage")
  fit <- guard_cc_fit()
  for (bad in list(-1, 1.5, Inf, NaN, NA_integer_, TRUE, "1", 1:2,
                   numeric(), matrix(1), .Machine$integer.max + 1)) {
    expect_error(gllvmTMB_check_consistency(fit, seed = bad), "seed")
  }
  for (bad in list(NA, 1, "TRUE", c(TRUE, FALSE), logical(), matrix(TRUE))) {
    expect_error(gllvmTMB_check_consistency(fit, estimate = bad), "estimate")
  }
  for (bad in list(NULL, 0L, 1L, -1L, 2.5, Inf, NaN, NA_real_, "10",
                   TRUE, 3:4, numeric(), matrix(3), .Machine$integer.max + 1)) {
    expect_error(gllvmTMB_check_consistency(fit, n_sim = bad, seed = 0L), "n_sim")
  }
  expect_error(gllvmTMB_check_consistency(fit, 2L),
               class = "gllvmTMB_check_consistency_n_sim_too_small")
  fit$tmb_obj$simulate <- NULL
  expect_error(gllvmTMB_check_consistency(fit, 0L),
               class = "gllvmTMB_check_consistency_simulation_unavailable")
  fit$tmb_obj <- NULL
  expect_error(gllvmTMB_check_consistency(fit), "simulation not available")
})

test_that("an available simulation adapter reaches n_sim before backend validation", {
  testthat::local_mocked_bindings(
    .gllvmTMB_cc_simulation_available = function(fit) TRUE,
    .gllvmTMB_cc_raw = function(...) stop("unexpected backend call"),
    .package = "gllvmTMB"
  )
  fit <- structure(list(tmb_obj = NULL), class = "gllvmTMB_multi")
  for (bad in list(1L, NA_integer_)) {
    err <- tryCatch(gllvmTMB_check_consistency(fit, n_sim = bad), error = identity)
    expect_s3_class(err, "error")
    msg <- gsub("[[:space:]]+", " ", conditionMessage(err))
    expect_match(msg, "n_sim", fixed = TRUE)
    expect_match(msg, "replicate count larger than the number of fixed parameters", fixed = TRUE)
    expect_match(msg, "n_sim = 100L", fixed = TRUE)
  }
  expect_error(gllvmTMB_check_consistency(fit, 3L),
               class = "gllvmTMB_check_consistency_simulation_unavailable")
  fit$tmb_obj <- list(par = numeric(150))
  err <- tryCatch(gllvmTMB_check_consistency(fit, 1L), error = identity)
  msg <- gsub("[[:space:]]+", " ", conditionMessage(err))
  expect_match(msg, "n_sim = 151L", fixed = TRUE)
  expect_no_match(msg, "n_sim = 100L", fixed = TRUE)
  expect_error(gllvmTMB_check_consistency(fit, 150L),
               class = "gllvmTMB_check_consistency_n_sim_too_small")
  fit$tmb_obj <- list(par = NULL)
  expect_error(gllvmTMB_check_consistency(fit, 3L),
               class = "gllvmTMB_check_consistency_invalid_state")
})

test_that("invalid model parameters and score outputs cannot produce a verdict", {
  for (bad in list(NULL, numeric(), NA_real_, Inf, NaN, -Inf, "1", list(1), matrix(1))) {
    expect_error(gllvmTMB_check_consistency(guard_cc_fit(bad), 4L), "parameter")
  }
  for (bad in list(NULL, list(), list(1),
                   list(list(gradient = 1), list()),
                   list(list(gradient = numeric())),
                   list(list(gradient = 1:2), list(gradient = 1)),
                   list(list(gradient = c(1, Inf))),
                   list(list(gradient = c(1, NA_real_))),
                   list(list(gradient = NaN)),
                   list(list(gradient = "1")))) {
    expect_error(.gllvmTMB_cc_validate_scores(bad),
                 class = "gllvmTMB_check_consistency_invalid_state")
  }
  expect_error(.gllvmTMB_cc_validate_scores(list(list(gradient = 1:2), list(gradient = c(1, 2)))),
               class = "gllvmTMB_check_consistency_simulation_unavailable")
  expect_silent(.gllvmTMB_cc_validate_scores(list(list(gradient = 1e300), list(gradient = -1e300))))
  expect_silent(.gllvmTMB_cc_validate_scores(list(list(gradient = 1e-300), list(gradient = 2e-300))))
  for (bad in list(Inf, -Inf, NaN, -0.1, 1.1, c(0.1, 0.2), "0.5", TRUE,
                   matrix(c(0.1, 0.2)), matrix(Inf), matrix("0.5"), array(0.5, c(1, 1, 1)))) {
    expect_error(.gllvmTMB_cc_p_value(bad, "marginal"), "p-value")
  }
  expect_identical(.gllvmTMB_cc_p_value(NULL, "joint"), NA_real_)
  expect_identical(.gllvmTMB_cc_p_value(numeric(), "joint"), NA_real_)
  expect_identical(.gllvmTMB_cc_p_value(NA, "joint"), NA_real_)
  expect_identical(.gllvmTMB_cc_p_value(0, "joint"), 0)
  expect_identical(.gllvmTMB_cc_p_value(1, "joint"), 1)
  expect_identical(.gllvmTMB_cc_p_value(matrix(0.25), "marginal"), 0.25)
  expect_identical(.gllvmTMB_cc_p_value(matrix(NA_real_), "joint"), NA_real_)
})

test_that("synthetic consistency runs preserve return schema, flags and thresholds", {
  state <- new.env(parent = emptyenv())
  state$summary <- list(marginal = list(p.value = 0.8, bias = c(a = 0.5, b = -0.5)),
                        joint = list(p.value = 0.9))
  testthat::local_mocked_bindings(
    .gllvmTMB_cc_raw = function(obj, n, estimate) {
      state$n <- n
      state$estimate <- estimate
      guard_cc_raw(obj, n, estimate)
    },
    .gllvmTMB_cc_summary = function(raw) state$summary,
    .package = "gllvmTMB"
  )
  fit <- guard_cc_fit()
  out <- gllvmTMB_check_consistency(fit, 4, seed = 1, estimate = TRUE)
  expect_s3_class(out, "gllvmTMB_check_consistency")
  expect_identical(names(out), names(guard_cc_result()))
  expect_identical(state$n, 4L)
  expect_true(state$estimate)
  expect_identical(out$n_sim, 4L)
  expect_identical(out$threshold, 0.5)
  expect_identical(out$diagnostics, "no_centring_warning")
  expect_identical(out$flagged_parameters, character())
  expect_identical(out$warnings, character())
  expect_identical(out$marginal_bias, c(a = 0.5, b = -0.5))
  expect_identical(out$marginal_p_value, 0.8)
  expect_identical(out$joint_p_value, 0.9)
  expect_length(out$raw, 4L)
  expect_true(is.call(out$call))
  state$summary$marginal$bias <- c(a = 0.51, b = -0.8)
  state$summary$joint$p.value <- 0.05
  out <- gllvmTMB_check_consistency(fit, 3L)
  expect_identical(out$flagged_parameters, c("a", "b"))
  expect_setequal(out$diagnostics, c("joint_score_non_centred", "marginal_score_non_centred"))
  state$summary$marginal$p.value <- 0.05
  out <- gllvmTMB_check_consistency(fit, 3L)
  expect_identical(sum(out$diagnostics == "marginal_score_non_centred"), 1L)
  state$summary <- list(marginal = list(p.value = numeric()), joint = NULL)
  out <- gllvmTMB_check_consistency(fit, 3L)
  expect_identical(out$diagnostics, "marginal_p_value_unavailable")
  expect_identical(out$marginal_bias, numeric())
  expect_identical(out$joint_p_value, NA_real_)
  state$summary <- list(marginal = list(p.value = 0.2, bias = c(0.7, 0)))
  expect_identical(gllvmTMB_check_consistency(fit, 3L)$flagged_parameters, "a")
  for (bad in list(Inf, NaN, "bad", NA_real_, list(1))) {
    state$summary$marginal$bias <- bad
    expect_error(gllvmTMB_check_consistency(fit, 3L), "bias")
  }
})

test_that("summary errors remain distinguishable from singular information", {
  state <- new.env(parent = emptyenv())
  state$singular <- FALSE
  testthat::local_mocked_bindings(
    .gllvmTMB_cc_raw = guard_cc_raw,
    .gllvmTMB_cc_summary = function(raw) {
      if (!state$singular) stop("synthetic summary failure")
      warning("Failed to invert information matrix")
      list(marginal = list(p.value = NA_real_, bias = c(a = NA_real_)))
    },
    .package = "gllvmTMB"
  )
  out <- gllvmTMB_check_consistency(guard_cc_fit(), 3L)
  expect_match(out$warnings, "summary\\(\\) failed")
  expect_match(out$warnings, "synthetic summary failure")
  expect_identical(out$diagnostics, "marginal_p_value_unavailable")
  state$singular <- TRUE
  expect_silent(out <- gllvmTMB_check_consistency(guard_cc_fit(), 3L))
  expect_identical(out$diagnostics, "information_matrix_singular")
  expect_match(out$warnings, "invert information matrix")
  expect_identical(out$flagged_parameters, character())
})

test_that("consistency print validates its complete display state before output", {
  out <- guard_cc_result()
  expect_silent(.gllvmTMB_cc_validate_print(out))
  for (field in c("n_sim", "marginal_p_value", "joint_p_value", "diagnostics",
                  "flagged_parameters", "threshold")) {
    broken <- out
    broken[[field]] <- NULL
    expect_error(print(broken), class = "gllvmTMB_check_consistency_invalid_print")
  }
  invalid <- list(
    n_sim = 1L, n_sim = 2.5, marginal_p_value = c(0.2, 0.3),
    joint_p_value = Inf, diagnostics = character(), diagnostics = NA_character_,
    diagnostics = list("bad"), flagged_parameters = NA_character_,
    threshold = -1, threshold = Inf, threshold = NaN,
    marginal_bias = c(0, Inf), marginal_bias = "bad",
    marginal_bias = NaN, marginal_bias = matrix(0.1), marginal_bias = list(0.1)
  )
  for (i in seq_along(invalid)) {
    broken <- out
    broken[[names(invalid)[i]]] <- invalid[[i]]
    expect_error(print(broken), class = "gllvmTMB_check_consistency_invalid_print")
  }
  expect_error(print.gllvmTMB_check_consistency(list()), "Malformed")
  expect_error(print.gllvmTMB_check_consistency(1), "Malformed")
  out$diagnostics <- "information_matrix_singular"
  out$marginal_p_value <- NA_real_
  out$marginal_bias <- c(a = NA_real_)
  expect_silent(.gllvmTMB_cc_validate_print(out))
  out$threshold <- 0
  expect_silent(.gllvmTMB_cc_validate_print(out))
})

test_that("consistency print accepts absent or NULL optional sections without partial matching", {
  minimal <- structure(list(
    n_sim = 5L,
    marginal_p_value = 0.12,
    joint_p_value = NA_real_,
    diagnostics = "no_centring_warning",
    flagged_parameters = character(),
    threshold = 0.1
  ), class = "gllvmTMB_check_consistency")
  explicit_null <- minimal
  explicit_null[c("marginal_bias", "joint_bias", "raw")] <- list(NULL, NULL, NULL)
  partial <- minimal
  partial$marginal_bias_extra <- "not a bias vector"
  without_bias <- guard_cc_result()
  without_bias$marginal_bias <- NULL
  expect_silent(.gllvmTMB_cc_validate_print(without_bias))
  for (x in list(minimal, explicit_null, partial)) {
    expect_silent(.gllvmTMB_cc_validate_print(x))
    txt <- paste(cli::cli_fmt(result <- withVisible(print(x))), collapse = " ")
    expect_false(result$visible)
    expect_identical(result$value, x)
    expect_match(txt, "n_sim: 5", fixed = TRUE)
    expect_match(txt, "Marginal-score p-value: 0.12", fixed = TRUE)
    expect_match(txt, "did not detect score non-centring", fixed = TRUE)
    expect_no_match(txt, "Marginal bias per parameter", fixed = TRUE)
  }
  singular <- minimal
  singular$n_sim <- 3L
  singular$marginal_p_value <- NA_real_
  singular$joint_p_value <- 0.5
  singular$diagnostics <- "information_matrix_singular"
  singular$flagged_parameters <- "b_fix[1]"
  singular$threshold <- 0.05
  txt <- paste(cli::cli_fmt(result <- print(singular)), collapse = " ")
  expect_identical(result, singular)
  expect_match(txt, "b_fix[1]", fixed = TRUE)
  expect_match(txt, "NA (information matrix singular)", fixed = TRUE)
  expect_no_match(txt, "did not detect score non-centring", fixed = TRUE)
})
