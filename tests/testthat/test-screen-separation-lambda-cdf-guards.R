# Fast validation tests: no fitted model, optional solver, or RNG required.
.guard_expect <- function(expr, problem, guidance) {
  err <- tryCatch(force(expr), error = identity)
  expect_true(inherits(err, "rlang_error"))
  if (!inherits(err, "error")) return(invisible(NULL))
  msg <- conditionMessage(err)
  expect_match(msg, problem)
  expect_match(msg, guidance)
  # rlang versions differ in how custom bullet names are rendered.
  expect_true(grepl(">", msg, fixed = TRUE) ||
                grepl(guidance, paste(strsplit(msg, "\n", fixed = TRUE)[[1L]][-1L], collapse = " ")))
  invisible(err)
}

.guard_screen_prep <- function() {
  list(data = data.frame(trait = factor(c("a", "a", "b", "b")), z = 1:4),
       trait_col = "trait", formula = z ~ 1, parsed = list(),
       X = cbind(a = c(1, 1, 0, 0), b = c(0, 0, 1, 1)))
}

.guard_screen_block <- function() {
  prep <- .guard_screen_prep()
  list(block = list(block_id = "fixed_01", traits = "a", row_index = 1:2,
                    column_index = 1L, structural_zero_index = 2L,
                    pinned_zero_index = integer(0)),
       X = prep$X, trait = prep$data$trait,
       response = list(valid_global = TRUE, mode = "bernoulli",
                       valid = rep(TRUE, 4), binary_row = rep(TRUE, 4),
                       success = c(0, 1, 0, 1)),
       fam = list(supported = TRUE, link = "logit"), prep = prep,
       offset = list(ok = TRUE, present = FALSE, value = numeric(4)),
       dependency = list(ok = FALSE, severity = "dependency_missing",
                         action = "install_or_disable_separation", message = "not installed"),
       tolerance = 1e-7)
}

test_that("fixed blocks validate dimensions, flags, labels, and zero tolerance", {
  p <- .guard_screen_prep()
  run <- function(X = p$X, trait = p$data$trait, observed = rep(TRUE, 4),
                  active = c(TRUE, TRUE), tol = 0) {
    .screen_fixed_blocks(X, trait, observed, active, tol)
  }
  expect_length(run()$blocks, 2L)
  expect_identical(run(observed = c(1, 1, 1, 1), active = c(1, 0))$blocks[[1]]$column_index, 1L)
  expect_equal(ncol(run(tol = 1)$support), 0L)
  expect_equal(ncol(run(active = c(FALSE, FALSE))$support), 0L)
  expect_length(run(X = matrix(numeric(0), 4, 0), active = logical(0))$blocks, 2L)
  for (x in list(1:4, matrix("a", 4, 1), matrix(numeric(0), 0, 2))) {
    .guard_expect(run(X = x), "matrix", "Rebuild")
  }
  for (x in list(letters[1:3], c("a", "a", "", "b"), c("a", "a", NA, "b"),
                 matrix(letters[1:4], 2))) {
    .guard_expect(run(trait = x), "trait", "Align")
  }
  for (x in list(TRUE, c(TRUE, NA, TRUE, FALSE), c(0, 0, 1, 2), matrix(1, 4, 1))) {
    .guard_expect(run(observed = x), "observed", "Provide")
  }
  for (x in list(TRUE, c(TRUE, NA), c(0, 2), matrix(1, 1, 2))) {
    .guard_expect(run(active = x), "active_columns", "Provide")
  }
  for (x in list(-1, NA_real_, NaN, Inf, c(0, 1), "0", matrix(0), numeric(0))) {
    .guard_expect(run(tol = x), "zero_tolerance", "Supply")
  }
})

test_that("separation preparation and offset handling reject malformed records", {
  p <- .guard_screen_prep()
  fam <- list(supported = TRUE, link = "logit")
  control <- list(separation_tolerance = 1e-7)
  run <- function(prep = p, family = fam, response = NULL, ctl = control) {
    .screen_separation_table(prep, family, response, ctl)
  }
  for (x in list(1L, list(), list(data = data.frame()), list(data = p$data, parsed = 42))) {
    .guard_expect(run(x), "prep", "Recreate")
    .guard_expect(.screen_separation_offset(x), "prep", "Recreate")
  }
  for (x in list(NA_character_, "", "absent", c("trait", "z"), 1L)) {
    q <- p
    q$trait_col <- x
    .guard_expect(run(q), "trait_col", "Supply")
  }
  .guard_expect(run(family = 1), "metadata", "normalized")
  .guard_expect(run(family = list(supported = NA)), "metadata", "normalized")
  .guard_expect(run(response = TRUE), "metadata", "normalized")
  .guard_expect(run(ctl = 1), "metadata", "normalized")
  .guard_expect(run(ctl = list()), "separation_tolerance", "Supply")
  q <- p
  q$X <- p$X[-1, , drop = FALSE]
  .guard_expect(run(q), "trait", "Align")
  q <- p
  colnames(q$X) <- c("a", "a")
  .guard_expect(run(q), "column names", "unique")
  for (x in list(c(1L, 0L), c(1, 1, 2, 0), matrix(1, 4, 1))) {
    q <- p
    q$is_y_observed <- x
    .guard_expect(run(q), "is_y_observed", "Supply")
  }
  for (x in list(-1, Inf, NA_real_, c(1, 2), numeric(0), matrix(1, 4, 1))) {
    q <- p
    q$weights <- x
    .guard_expect(run(q), "weights", "Supply")
  }
  q <- p
  q$X <- NULL
  q$weights <- c(0, 1, 1, 1)
  q$is_y_observed <- c(TRUE, FALSE, NA, TRUE)
  expect_identical(run(q)$n_observed, 2L)
  expect_identical(run(q)$severity, "fixed_design_unavailable")
  expect_identical(.screen_separation_offset(p)$value, numeric(4))
  p$parsed$offset_expr <- quote(2)
  expect_identical(.screen_separation_offset(p)$value, rep(2, 4))
  p$parsed$offset_expr <- quote(z / 2)
  expect_equal(.screen_separation_offset(p)$value, (1:4) / 2)
  for (expr in list(quote(z[1:2]), quote(matrix(z, 2)), quote(Inf), quote("x"), quote(no_such_column))) {
    p$parsed$offset_expr <- expr
    expect_false(.screen_separation_offset(p)$ok)
  }
})

test_that("block indices and normalized row metadata cannot recycle", {
  args <- .guard_screen_block()
  run <- function(x) do.call(.screen_separation_block, x)
  expect_identical(run(args)$severity, "dependency_missing")
  for (field in c("block", "fam", "prep", "offset", "dependency", "response")) {
    a <- args
    a[[field]] <- 42
    .guard_expect(run(a), "metadata", "Pass")
  }
  for (field in c("row_index", "column_index", "structural_zero_index", "pinned_zero_index")) {
    for (x in list(0L, -1L, 5L, 1.5, NA_real_, Inf, c(1, 1), TRUE, matrix(1))) {
      a <- args
      a$block[[field]] <- x
      .guard_expect(run(a), "indices", "Rebuild")
    }
  }
  a <- args
  a$block$traits <- "b"
  .guard_expect(run(a), "labels", "Provide")
  a <- args
  a$block$block_id <- ""
  .guard_expect(run(a), "labels", "Provide")
  for (field in c("valid", "binary_row", "success")) {
    a <- args
    a$response[[field]] <- 1
    .guard_expect(run(a), "response values", "Normalize")
  }
  a <- args
  a$response$valid[1] <- NA
  .guard_expect(run(a), "response values", "Normalize")
  a <- args
  a$response$success[1] <- 2
  expect_identical(run(a)$severity, "invalid_response")
  a$response$success[1] <- NA_real_
  expect_identical(run(a)$severity, "invalid_response")
  a <- args
  a$response$success[3] <- NA_real_
  expect_identical(run(a)$severity, "dependency_missing")
  for (x in list(0, c(0, 0, Inf, 0), matrix(0, 4, 1))) {
    a <- args
    a$offset$value <- x
    .guard_expect(run(a), "normalized offset", "Evaluate")
  }
  a <- args
  a$block$row_index <- integer(0)
  expect_identical(run(a)$severity, "no_observed_response")
  a <- args
  a$block$column_index <- integer(0)
  expect_identical(run(a)$severity, "no_free_coefficients")
  a <- args
  a$X[1, 1] <- NA_real_
  expect_identical(run(a)$severity, "missing_predictor")
  a$X[1, 1] <- Inf
  expect_identical(run(a)$severity, "non_finite_design")
})

test_that("solver boundary validates inputs before loading the optional solver", {
  run <- function(X = matrix(1, 2, 1), y = 0:1, offset = numeric(2),
                  link = "logit", tolerance = 1e-7) {
    .screen_run_detectseparation(X, y, offset, link, tolerance)
  }
  for (x in list(1:2, matrix(c(1, Inf)), matrix(1, 2, 0), matrix("a", 2, 1))) {
    .guard_expect(run(X = x), "design matrix", "Select")
  }
  for (x in list(1L, c(0, 2), c(0, NA), matrix(0:1), c("0", "1"))) {
    .guard_expect(run(y = x), "binary response", "Supply")
  }
  for (x in list(0, c(0, Inf), c(NA, 0), matrix(0, 2, 1))) {
    .guard_expect(run(offset = x), "offset", "Expand")
  }
  for (x in list("", "identity", "gaussian", NA_character_, c("logit", "probit"), 1L)) {
    .guard_expect(run(link = x), "binomial link", "Choose")
  }
  for (x in list(0, -1, NaN, Inf, c(1, 2), matrix(1e-7))) {
    .guard_expect(run(tolerance = x), "tolerance", "Supply")
  }
  for (x in c("logit", "probit", "cloglog", "cauchit", "log")) {
    expect_null(.screen_separation_link(x))
  }
  expect_equal(.screen_separation_scalar(.Machine$double.eps, "tol", TRUE), .Machine$double.eps)
})

test_that("recommendation tables require complete, recognized screening columns", {
  expect_equal(nrow(.screen_recommend_from_separation(NULL)), 0L)
  expect_equal(nrow(.screen_recommend_from_separation(data.frame())), 0L)
  .guard_expect(.screen_recommend_from_separation(list()), "data frame", "Pass")
  tab <- data.frame(status = c("PASS", "WARN", "NOT_CHECKED"), action = "inspect",
                    traits = "a", message = "evidence", stringsAsFactors = FALSE)
  out <- .screen_recommend_from_separation(tab)
  expect_equal(nrow(out), 3L)
  expect_identical(out$status, tab$status)
  expect_match(out$model_implication[2], "penalized")
  for (field in names(tab)) {
    .guard_expect(.screen_recommend_from_separation(tab[setdiff(names(tab), field)]),
                  "separation table", "Use complete")
    bad <- tab
    bad[[field]][1] <- NA_character_
    .guard_expect(.screen_recommend_from_separation(bad), "separation table", "Use complete")
  }
  bad <- tab
  bad$status[1] <- "UNKNOWN"
  .guard_expect(.screen_recommend_from_separation(bad), "separation table", "Use complete")
  bad <- tab
  bad$action[1] <- " "
  .guard_expect(.screen_recommend_from_separation(bad), "separation table", "Use complete")
})

.guard_lambda_fit <- function() {
  structure(list(use = list(rr_B = TRUE, rr_W = TRUE), d_B = 2L, d_W = 1L,
                 n_traits = 2L, trait_col = "trait",
                 data = data.frame(trait = factor(c("b", "a"), levels = c("b", "a")),
                                   unit = 1:2, y = 1:2)),
            class = "gllvmTMB_multi")
}

test_that("constraint dimensions and trait metadata are validated before allocation", {
  f <- .guard_lambda_fit()
  result <- suggest_lambda_constraint(f)
  expect_identical(dim(result$constraint), c(2L, 2L))
  expect_identical(rownames(result$constraint), c("b", "a"))
  expect_identical(colnames(result$constraint), c("f1", "f2"))
  expect_identical(result$n_pins, 1L)
  expect_equal(result$constraint[1, 2], 0)
  expect_identical(suggest_lambda_constraint(f, level = "unit_obs")$d, 1L)
  expect_true(all(is.na(suggest_lambda_constraint(f, convention = "none")$constraint)))
  expect_equal(suggest_lambda_constraint(f, convention = "pin_top_one")$constraint[1, 1], 1)
  expect_identical(suggest_lambda_constraint(f, convention = "lower")$convention, "lower_triangular")
  for (field in c("n_traits", "d_B", "d_W")) {
    for (x in list(NULL, 0, -1, 1.5, NA_real_, Inf, 2^31, c(1, 2), "2", matrix(1))) {
      bad <- f
      bad[[field]] <- x
      level <- if (field == "d_W") "unit_obs" else "unit"
      .guard_expect(suggest_lambda_constraint(bad, level = level), "positive integer", "Check")
    }
  }
  bad <- f
  bad$use <- 1L
  .guard_expect(suggest_lambda_constraint(bad), "metadata", "Pass")
  for (x in list(NULL, "missing", "", NA_character_, c("trait", "unit"), 1L)) {
    bad <- f
    bad$trait_col <- x
    .guard_expect(suggest_lambda_constraint(bad), "factor trait", "Restore")
  }
  bad <- f
  bad$data$trait <- c("a", "b")
  .guard_expect(suggest_lambda_constraint(bad), "factor trait", "Restore")
  bad <- f
  bad$n_traits <- 3L
  .guard_expect(suggest_lambda_constraint(bad), "Trait names", "Check")
  bad <- f
  levels(bad$data$trait) <- c("a", " ")
  .guard_expect(suggest_lambda_constraint(bad), "Trait names", "Check")
  bad <- f
  bad$d_B <- 3L
  .guard_expect(suggest_lambda_constraint(bad), "exceeds number of traits", "Reduce")
})

test_that("formula input rejects missing or ambiguous column selections", {
  dat <- .guard_lambda_fit()$data
  form <- y ~ 0 + trait + latent(0 + trait | unit, d = 1)
  for (x in list(list(y = 1), data.frame(), dat[0, ])) {
    .guard_expect(suggest_lambda_constraint(form, data = x, unit = "unit"), "non-empty data frame", "Supply")
  }
  for (x in list("", NA_character_, c("trait", "y"), 1L)) {
    .guard_expect(suggest_lambda_constraint(form, data = dat, trait = x, unit = "unit"),
                  "column names", "Supply")
    .guard_expect(suggest_lambda_constraint(form, data = dat, unit = x), "column names", "Supply")
  }
  expect_identical(suggest_lambda_constraint(form, data = dat, unit = "unit")$d, 1L)
  bad <- dat
  bad$trait[1] <- NA
  .guard_expect(suggest_lambda_constraint(form, data = bad, unit = "unit"), "trait column", "Use a factor")
  bad <- dat
  bad$other <- bad$trait
  names(bad)[4] <- "trait"
  .guard_expect(suggest_lambda_constraint(form, data = bad, unit = "unit"), "exactly once", "Check")
})

test_that("method validation prevents silent switch defaults and ranking failures", {
  f <- .guard_lambda_fit()
  allowed <- c("none", "pin_top_one", "lower_triangular", "varimax_threshold",
               "wald_retention", "profile_retention")
  for (method in allowed) {
    expect_type(.lambda_constraint_decision_basis(method), "character")
    expect_type(.lambda_constraint_decision_cost(method), "character")
    expect_identical(.recommend_lambda_constraint_method(method), method)
  }
  expect_identical(.recommend_lambda_constraint_method(rev(allowed)), "profile_retention")
  for (x in list(NULL, character(0), 1L, matrix("none"))) {
    .guard_expect(suggest_lambda_constraints(f, methods = x), "non-empty character", "Choose")
    .guard_expect(.recommend_lambda_constraint_method(x), "non-empty character", "Choose")
  }
  for (x in list("bad", "", NA_character_, c("none", "invalid"))) {
    .guard_expect(suggest_lambda_constraints(f, methods = x), "unsupported convention", "Replace")
    .guard_expect(.recommend_lambda_constraint_method(x), "unsupported convention", "Replace")
  }
  for (fn in list(.lambda_constraint_decision_basis, .lambda_constraint_decision_cost)) {
    for (x in list(1L, NULL, character(0), c("none", "pin_top_one"))) {
      .guard_expect(fn(x), "single convention", "Choose")
    }
    .guard_expect(fn("unknown"), "unsupported convention", "Replace")
  }
  for (x in list(NA_character_, "unknown", c("none", "lower_triangular"), 1L)) {
    .guard_expect(suggest_lambda_constraint(f, convention = x), "should be one of", "Supply")
    .guard_expect(suggest_lambda_constraint(f, level = x), "should be one of", "Supply")
  }
  cmp <- suggest_lambda_constraints(f, methods = c("none", "lower_triangular", "none"))
  expect_s3_class(cmp, "gllvmTMB_lambda_constraint_suggestions")
  expect_identical(cmp$summary$method, c("none", "lower_triangular"))
  expect_identical(cmp$recommended_method, "lower_triangular")
  expect_equal(cmp$summary$n_free, c(4, 3))
})

test_that("retention controls are finite scalar probabilities checked before refits", {
  f <- .guard_lambda_fit()
  f$d_B <- 1L
  for (x in list(-1, 1, Inf, NA_real_, NaN, numeric(0), c(0, 0.2), matrix(0.3), "0.3")) {
    .guard_expect(suggest_lambda_constraint(f, convention = "varimax_threshold", threshold = x),
                  "threshold", "Supply")
    .guard_expect(suggest_lambda_constraints(f, methods = c("profile_retention", "wald_retention"), threshold = x),
                  "threshold", "Supply")
  }
  for (x in list(0, 1, -1, Inf, NA_real_, NaN, numeric(0), c(0.2, 0.4), matrix(0.9), "0.9")) {
    .guard_expect(suggest_lambda_constraint(f, convention = "profile_retention", retention_prob = x),
                  "retention_prob", "Supply")
    .guard_expect(suggest_lambda_constraints(f, methods = "wald_retention", retention_prob = x),
                  "retention_prob", "Supply")
  }
  for (x in c(0, 1 - .Machine$double.eps)) {
    expect_identical(suggest_lambda_constraint(f, convention = "varimax_threshold", threshold = x)$n_pins, 0L)
  }
  expect_null(.slc_retention_controls("wald_retention", 0, .Machine$double.eps))
  expect_null(.slc_retention_controls("profile_retention", NA, 1 - .Machine$double.eps))
  expect_identical(suggest_lambda_constraint(f, convention = "none", threshold = NA,
                                            retention_prob = Inf)$n_pins, 0L)
})

test_that("loading and refit records cannot silently recycle", {
  template <- matrix(NA_real_, 2, 2)
  expect_null(.slc_loading_matrix(matrix(0, 2, 2), template, "se", TRUE))
  expect_null(.slc_loading_matrix(matrix(-1, 2, 2), template, "rho"))
  for (x in list(1:4, matrix(1, 4, 1), matrix(Inf, 2, 2), matrix(NA_real_, 2, 2),
                 matrix(-1, 2, 2), matrix("1", 2, 2))) {
    .guard_expect(.slc_loading_matrix(x, template, "se", TRUE), "Invalid se", "Check")
  }
  for (x in list(1L, list(), list(formula = y ~ 1, covstructs = list(1L)),
                 list(formula = y ~ 1, covstructs = list(list(kind = "rr"))),
                 list(formula = y ~ 1, covstructs = list(list(kind = "rr", group = quote(unit), extra = 1))))) {
    .guard_expect(.slc_refit_formula(x), "covariance-structure", "Use the original")
  }
  .guard_expect(suggest_lambda_constraint(.guard_lambda_fit(), convention = "profile_retention"),
                "baseline log-likelihood", "Check convergence")
})

.guard_cdf_fit <- function(fid = 2L, lid = 0L) {
  list(tmb_data = list(trait_id = c(0L, 0L, 1L), family_id_vec = c(fid, fid, 2L),
                       link_id_vec = c(lid, lid, 0L)), report = list())
}

test_that("report indexing rejects truncation while preserving absent and short reports", {
  for (idx in list(NULL, 0, -1, 1.5, Inf, NaN, NA_integer_, c(1, 2), "1", TRUE, matrix(1), 2^31)) {
    .guard_expect(.gllvmTMB_report_at(1:2, idx), "report index", "1-based")
  }
  expect_identical(.gllvmTMB_report_at(NULL, 1), NA_real_)
  expect_identical(.gllvmTMB_report_at(numeric(0), 1), NA_real_)
  expect_identical(.gllvmTMB_report_at(1, 2), NA_real_)
  expect_identical(.gllvmTMB_report_at(1:2, 2), 2)
  expect_identical(.gllvmTMB_report_at(Inf, 1), Inf)
  for (x in list("2", list(2), matrix(2), factor("2"))) {
    if (is.numeric(x) && is.matrix(x) && 1L %in% dim(x)) {
      expect_equal(.gllvmTMB_report_at(x, 1), as.numeric(x)[1L])
      expect_equal(.gllvmTMB_report_at(t(x), 1), as.numeric(x)[1L])
      .guard_expect(.gllvmTMB_report_at(matrix(1:4, nrow = 2L), 1),
                    "numeric vector", "original numeric")
    } else {
      .guard_expect(.gllvmTMB_report_at(x, 1), "numeric vector", "original numeric")
    }
  }
})

test_that("CDF engine metadata and selected trait indices are validated before coercion", {
  f <- .guard_cdf_fit()
  for (x in list(1L, list(), list(tmb_data = 1L, report = list()),
                 list(tmb_data = f$tmb_data, report = 1L),
                 list(tmb_data = f$tmb_data, report = data.frame()))) {
    .guard_expect(.gllvmTMB_family_cdf_args(x, 1), "tmb_data and report", "Pass")
  }
  for (x in list(NULL, integer(0), -1L, 0.5, Inf, NA_real_, "0", matrix(0), .Machine$integer.max)) {
    bad <- f
    bad$tmb_data$trait_id <- x
    .guard_expect(.gllvmTMB_family_cdf_args(bad, 1), "zero-based", "Restore")
  }
  for (x in list(0L, -1L, 1.1, NA_real_, Inf, NaN, "1", TRUE, 1:2, matrix(1), 2^31)) {
    .guard_expect(.gllvmTMB_family_cdf_args(f, x), "single positive integer", "Pass")
  }
  expect_error(.gllvmTMB_family_cdf_args(f, 3), "No rows with trait_id")
  for (x in list(NULL, 2L, c(2L, 2L), c(2, 1, 2), c(2.5, 2.5, 2),
                 c(NA, 2, 2), c(-1, -1, 2), c(Inf, Inf, 2), matrix(2, 3, 1))) {
    bad <- f
    bad$tmb_data$family_id_vec <- x
    .guard_expect(.gllvmTMB_family_cdf_args(bad, 1), "single known family_id", "Check")
  }
  for (x in list(0L, c(0L, 1L), c("0", "0", "0"), matrix(0, 3, 1))) {
    bad <- f
    bad$tmb_data$link_id_vec <- x
    .guard_expect(.gllvmTMB_family_cdf_args(bad, 1), "same length", "Restore")
  }
  expect_identical(.gllvmTMB_family_cdf_args(f, 2)$trait_id, 2L)
  expect_identical(.gllvmTMB_family_cdf_args(f, 1)$family_id, 2L)
  f$tmb_data$link_id_vec <- NULL
  expect_identical(.gllvmTMB_family_cdf_args(f, 1)$dist, "pois")
})

test_that("CDF link and predictor guards retain scalar and vectorized conversions", {
  for (x in list(NULL, c(0, 1, 0), c(3, 3, 0), c(-1, -1, 0),
                 c(0.5, 0.5, 0), c(NA, NA, 0), c(Inf, Inf, 0))) {
    f <- .guard_cdf_fit(1L)
    f$tmb_data$link_id_vec <- x
    .guard_expect(.gllvmTMB_family_cdf_args(f, 1, 0), "supported link_id", "logit")
  }
  eta <- c(-0.5, 0.5)
  for (lid in 0:2) {
    f <- .guard_cdf_fit(1L, lid)
    out <- .gllvmTMB_family_cdf_args(f, 1, eta)
    expected <- switch(lid + 1L, stats::plogis(eta), stats::pnorm(eta), -expm1(-exp(eta)))
    expect_equal(out$args$prob, expected, tolerance = 1e-12)
    expect_identical(out$dist, "binom")
  }
  f <- .guard_cdf_fit()
  for (x in list(numeric(0), TRUE, "1", NA_real_, NaN, Inf, c(0, -Inf), matrix(1:2), list(1))) {
    .guard_expect(.gllvmTMB_family_cdf_args(f, 1, x), "eta", "Supply")
  }
  expect_identical(.gllvmTMB_family_cdf_args(f, 1)$args, list())
  expect_equal(.gllvmTMB_family_cdf_args(f, 1, 0)$args$lambda, 1)
  expect_equal(.gllvmTMB_family_cdf_args(f, 1, eta)$args$lambda, exp(eta))
})

test_that("CDF conversions retain family-specific report semantics and missing values", {
  f <- .guard_cdf_fit(4L)
  f$report$phi_gamma_delta <- 0.5
  expect_identical(.gllvmTMB_family_cdf_args(f, 1)$args$shape, NA_real_)
  f$report$phi_gamma <- 2
  out <- .gllvmTMB_family_cdf_args(f, 1, c(0, log(2)))
  expect_equal(out$args$shape, 2)
  expect_equal(out$args$scale, c(0.5, 1))
  f <- .guard_cdf_fit(13L)
  f$report$phi_gamma_delta <- 0.5
  out <- .gllvmTMB_family_cdf_args(f, 1, 0)
  expect_equal(out$args$shape, 4)
  expect_equal(out$args$scale, 0.25)
  f <- .guard_cdf_fit(9L)
  f$report <- list(sigma_student = 2, df_student = Inf)
  expect_equal(.gllvmTMB_family_cdf_args(f, 1)$args$sd, 2)
  f$report$df_student <- 2
  expect_identical(.gllvmTMB_family_cdf_args(f, 1)$args$sd, NA_real_)
  f <- .guard_cdf_fit(11L)
  f$report <- list(phi_nbinom2 = 9, phi_truncnb2 = 3)
  expect_equal(.gllvmTMB_family_cdf_args(f, 1)$args$size, 3)
})

test_that("ordinal cutpoint reconstruction checks bounds before creating indices", {
  for (fid in c(14L, 20L)) {
    f <- .guard_cdf_fit(fid)
    f$tmb_data$n_ordinal_cuts_per_trait <- c(2L, 0L)
    f$tmb_data$ordinal_offset_per_trait <- c(1L, 0L)
    f$report$ordinal_cutpoints <- c(9, 0.5, 2)
    out <- .gllvmTMB_family_cdf_args(f, 1, c(-1, 1))
    expect_identical(out$args$cutpoints, c(0, 0.5, 2))
    expect_identical(out$args$mean, c(-1, 1))
    for (x in list(NULL, -1, 0.5, Inf, NA_real_, "2", matrix(2))) {
      bad <- f
      bad$tmb_data$n_ordinal_cuts_per_trait <- x
      .guard_expect(.gllvmTMB_family_cdf_args(bad, 1), "cutpoint count", "Restore")
    }
    for (x in list(NULL, -1, 0.5, Inf, NA_real_, 2L, .Machine$integer.max, matrix(1))) {
      bad <- f
      bad$tmb_data$ordinal_offset_per_trait <- x
      .guard_expect(.gllvmTMB_family_cdf_args(bad, 1), "offset or count", "Check")
    }
    for (x in list(matrix(1:3, ncol = 1L), matrix(1:3, nrow = 1L))) {
      valid <- f
      valid$report$ordinal_cutpoints <- x
      expect_equal(.gllvmTMB_family_cdf_args(valid, 1)$args$cutpoints, c(0, 2, 3))
    }
    for (x in list(NULL, 1, c("1", "2", "3"), matrix(1:4, nrow = 2L))) {
      bad <- f
      bad$report$ordinal_cutpoints <- x
      .guard_expect(.gllvmTMB_family_cdf_args(bad, 1), "offset or count", "Check")
    }
    for (x in list(c(9, 0, 1), c(9, 1, 1), c(9, 2, 1), c(9, NA, 1), c(9, 1, Inf))) {
      bad <- f
      bad$report$ordinal_cutpoints <- x
      .guard_expect(.gllvmTMB_family_cdf_args(bad, 1), "strictly increasing", "Inspect")
    }
    f$tmb_data$n_ordinal_cuts_per_trait <- 0L
    f$tmb_data$ordinal_offset_per_trait <- NULL
    f$report <- list()
    expect_identical(.gllvmTMB_family_cdf_args(f, 1)$args$cutpoints, 0)
  }
})
