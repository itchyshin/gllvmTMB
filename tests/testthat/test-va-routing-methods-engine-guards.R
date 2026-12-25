## Pure R validation tests. No objective construction, compilation or fitting.

va_guard_error <- function(expr, pattern, guidance = NULL) {
  err <- tryCatch(force(expr), error = identity)
  expect_true(inherits(err, "error"))
  if (!inherits(err, "error")) return(invisible(NULL))
  msg <- conditionMessage(err)
  expect_match(msg, pattern)
  ## rlang preserves the custom '>' bullet in the condition message. cli may
  ## render its bullet with a different glyph depending on the output device.
  if (is.null(guidance)) {
    expect_match(msg, ">", fixed = TRUE)
  } else {
    expect_match(msg, guidance)
  }
  invisible(err)
}

va_guard_data <- function() {
  list(y = c(0, 1, 1, 0), X = matrix(1, 4, 1),
       unit_id = c(0L, 0L, 1L, 1L), trait_id = c(0L, 1L, 0L, 1L),
       N = 2L, T = 2L, q = 1L)
}

va_guard_fit <- function() {
  par <- c(beta = 0.1, beta = -0.2, theta_rr = 0.4, theta_rr = 0.2)
  structure(list(
    integration = "va", eval_method = "gh", family = "binomial", link = "logit",
    objective_type = "ELBO_GH", status = "healthy", calibrated = FALSE,
    n = 2L, p = 2L, q = 1L, beta_names = c("a", "b"),
    score = list(negative_elbo_gh = 3.5), fitted = list(parameters = par),
    engine_result = list(best = list(par = par), objective = list(),
                         latent = list(scores = matrix(c(-1, 1), 2, 1),
                                       se = matrix(c(0.2, 0.4), 2, 1)))
  ), class = c("gllvmTMB_va", "gllvmTMB"))
}

va_guard_args <- function(...) {
  x <- va_guard_data()
  x$n_trials <- rep.int(1L, 4L)
  overrides <- list(...)
  for (key in names(overrides)) x[key] <- overrides[key]
  x
}

test_that("integer and string predicates reject lossy coercions", {
  expect_true(.approximation_whole(1))
  expect_true(.approximation_whole(.Machine$integer.max))
  expect_true(.approximation_whole(0, lower = 0))
  for (bad in list(0, -1, 1.1, NA_real_, NaN, Inf, 2^31, numeric(),
                   c(1, 2), TRUE, "1", matrix(1))) {
    expect_false(.approximation_whole(bad))
  }
  expect_identical(.approximation_engine_scalar_character("gh", "method"), "gh")
  for (bad in list(NULL, character(), "", "  ", NA_character_, c("a", "b"),
                   1, matrix("gh"))) {
    va_guard_error(.approximation_engine_scalar_character(bad, "method"), "method")
  }
  expect_true(.approximation_named_list(list()))
  expect_true(.approximation_named_list(list(a = 1)))
  for (bad in list(1, list(1), list(a = 1, a = 2),
                   setNames(list(1), NA_character_), setNames(list(1), " "), data.frame(a = 1))) {
    expect_false(.approximation_named_list(bad))
  }
})

test_that("dispatch and fixture choices fail before native code", {
  expect_identical(.approximation_choice("va", c("va_r3", "eva"), "engine"), "va_r3")
  expect_true(is.list(.approximation_engine_regime("eva")))
  expect_true(is.list(.approximation_engine_regime("va_r3")))
  for (bad in list(NULL, "", "  ", NA_character_, c("eva", "va_r3"), "unknown", 1L)) {
    va_guard_error(.approximation_engine_fit(bad), "engine")
    va_guard_error(.approximation_engine_regime(bad), "engine")
  }
  for (bad in list("", "bogus", NA_character_, c("bernoulli", "bernoulli_q2"))) {
    va_guard_error(.approximation_engine_eva_fit_fixture(fixture = bad), "fixture")
  }
  va_guard_error(.approximation_engine_eva_fit_fixture(unique = TRUE), "Bernoulli-logit")
  va_guard_error(.approximation_engine_eva_fit_fixture(silent = NA), "silent")
  va_guard_error(.approximation_engine_eva_fit(fixture = "bernoulli", y = 1), "sealed EVA fixture")
  va_guard_error(.approximation_engine_eva_fit(family = "poisson", link = "identity"), "EVA admits")
  va_guard_error(.approximation_engine_eva_fit(family = ""), "family")
  for (bad in list(-1, 0, Inf, NA_real_, numeric(), c(1, 2), "1")) {
    va_guard_error(.approximation_engine_eva_fit(gaussian_sd = bad), "gaussian_sd")
  }
})

test_that("EVA fixture dimensions, binary observations and crossed IDs are checked before coercion", {
  x <- va_guard_data()
  expect_identical(.approximation_engine_validate_eva_fixture(x), x)
  x$q <- 2
  expect_identical(.approximation_engine_validate_eva_fixture(x), x)
  x$unit_id <- as.double(x$unit_id)
  x$trait_id <- as.double(x$trait_id)
  expect_identical(.approximation_engine_validate_eva_fixture(x), x)
  for (key in names(x)) {
    bad <- x
    bad[[key]] <- NULL
    va_guard_error(.approximation_engine_validate_eva_fixture(bad), "complete sealed")
  }
  va_guard_error(.approximation_engine_validate_eva_fixture(c(x, list(q = 1))), "complete sealed")
  va_guard_error(.approximation_engine_validate_eva_fixture(1), "complete sealed")
  for (key in c("N", "T", "q")) {
    for (value in list(0, -1, 1.5, NA_real_, Inf, 2^31, "2", TRUE, c(1, 2), matrix(2))) {
      bad <- x
      bad[[key]] <- value
      va_guard_error(.approximation_engine_validate_eva_fixture(bad), "Bernoulli-logit")
    }
  }
  bad <- x
  bad$q <- 3L
  va_guard_error(.approximation_engine_validate_eva_fixture(bad), "Bernoulli-logit")
  for (value in list(c(0, 1, 2, 0), c(0, 1, NA, 0), matrix(x$y), numeric())) {
    bad <- x
    bad$y <- value
    va_guard_error(.approximation_engine_validate_eva_fixture(bad), "Bernoulli-logit")
  }
  for (value in list(matrix(1, 3, 1), matrix(Inf, 4, 1), rep(1, 4), matrix("x", 4, 1))) {
    bad <- x
    bad$X <- value
    va_guard_error(.approximation_engine_validate_eva_fixture(bad), "Bernoulli-logit")
  }
  for (key in c("unit_id", "trait_id")) {
    for (value in list(0.5, -1, 2, NA_real_, Inf, 2^31)) {
      bad <- x
      bad[[key]][1] <- value
      va_guard_error(.approximation_engine_validate_eva_fixture(bad), "unit-trait cell")
    }
  }
  bad <- x
  bad$unit_id[1] <- -1
  bad$trait_id[1] <- 2
  va_guard_error(.approximation_engine_validate_eva_fixture(bad), "unit-trait cell")
  bad <- x
  bad$trait_id[1] <- 1
  va_guard_error(.approximation_engine_validate_eva_fixture(bad), "unit-trait cell")
  bad <- x
  bad$N <- .Machine$integer.max
  va_guard_error(.approximation_engine_validate_eva_fixture(bad), "unit-trait cell")
})

test_that("shared engine row guards preserve valid inferred dimensions and masked rows", {
  x <- va_guard_data()
  expect_true(do.call(.approximation_validate_rows, x))
  x$N <- x$T <- NULL
  x$q <- 2L
  expect_true(do.call(.approximation_validate_rows, x))
  x$y[1] <- NA_real_
  x$is_y_observed <- c(0L, 1L, 1L, 1L)
  expect_true(do.call(.approximation_validate_rows, x))
  x$is_y_observed <- rep(TRUE, 4)
  va_guard_error(do.call(.approximation_validate_rows, x), "Observed responses")
  for (key in c("y", "unit_id", "trait_id")) {
    bad <- va_guard_data()
    bad[[key]] <- bad[[key]][-1]
    va_guard_error(do.call(.approximation_validate_rows, bad), "matching non-empty rows")
  }
  for (bad in list(va_guard_args(X = matrix(1, 3, 1)), va_guard_args(X = matrix(NA_real_, 4, 1)),
                   va_guard_args(y = matrix(0, 4, 1)))) {
    va_guard_error(do.call(.approximation_validate_rows, bad), "matching non-empty rows")
  }
  for (bad in list(va_guard_args(q = 0), va_guard_args(q = 1.2), va_guard_args(N = Inf),
                   va_guard_args(T = NA_real_))) {
    va_guard_error(do.call(.approximation_validate_rows, bad), "integer dimensions")
  }
  va_guard_error(do.call(.approximation_validate_rows, va_guard_args(q = 3)), "rank q")
  va_guard_error(do.call(.approximation_validate_rows, va_guard_args(unit_id = c(0, 0, 1, 1.5))), "zero-based")
  va_guard_error(do.call(.approximation_validate_rows, va_guard_args(trait_id = c(0, 0, 0, 1))), "unit-trait cell")
  va_guard_error(do.call(.approximation_validate_rows, va_guard_args(n_trials = 1)), "n_trials")
  for (mask in list(TRUE, c(TRUE, FALSE, NA, TRUE), c(1, 2, 1, 1), rep("1", 4))) {
    va_guard_error(do.call(.approximation_validate_rows, va_guard_args(is_y_observed = mask)), "is_y_observed")
  }
  expect_true(.approximation_validate_controls(list(maxit = 0), FALSE, TRUE))
  va_guard_error(.approximation_validate_controls(list(1), FALSE, TRUE), "control")
  va_guard_error(.approximation_validate_controls(list(), 1, TRUE), "rebuild")
  va_guard_error(.approximation_validate_controls(list(iter.max = 2^31), FALSE, TRUE), "iter.max")
})

test_that("VA-R3 rejects malformed options, code vectors and fixed family coordinates before fitting", {
  check <- function(args, pattern) {
    va_guard_error(do.call(.approximation_engine_va_r3_fit, args), pattern)
  }
  check(va_guard_args(family = ""), "family")
  check(va_guard_args(link = c("logit", "log")), "link")
  check(va_guard_args(family = "poisson"), "VA-R3 admits")
  check(va_guard_args(family = "poisson", link = "log", eval_method = "jj"), "only defined")
  check(va_guard_args(eval_method = c("gh", "jj")), "eval_method")
  check(va_guard_args(rank_source = ""), "rank_source")
  check(va_guard_args(optimizer = "other"), "optimizer")
  check(va_guard_args(optimizer_args = list(1)), "optimizer_args")
  check(va_guard_args(optimizer_request = character()), "optimizer_request")
  check(va_guard_args(va_polish = NA), "va_polish")
  check(va_guard_args(control = list(maxit = -1)), "maxit")
  for (h in list(0, 2.5, Inf, NA_real_, c(1, 2), 2^31)) check(va_guard_args(H = h), "H must")
  check(va_guard_args(link_ids = rep(0, 4)), "without family_codes")
  check(va_guard_args(family_codes = rep(1, 4), link_ids = 0), "same length")
  for (codes in list(c(1, 1), c(1, 1, 1, NA), c(1, 1, 1, 1.5),
                     c(1, 1, 1, 16), rep("1", 4))) {
    check(va_guard_args(family_codes = codes), "family_codes")
  }
  check(va_guard_args(family_codes = rep(2, 4), link_ids = rep(1, 4)), "link_ids")
  check(va_guard_args(family_codes = rep(1, 4), link_ids = rep(0.5, 4)), "link_ids")
  check(va_guard_args(family_codes = rep(1, 4), link_ids = rep(1, 4), eval_method = "jj"), "pure binomial")
  for (value in list(1.4, c(1, 1.5), c(1.5, 2), c(1.5, NaN), c(1.5, Inf))) {
    check(va_guard_args(fixed_tweedie_power = value), "fixed_tweedie_power")
  }
  check(va_guard_args(fixed_tweedie_power = c(NA_real_, 1.5), fixed_student_df = c(1, 2)), "fixed_student_df")
  check(va_guard_args(fixed_student_df = c(NA_real_, Inf)), "fixed_student_df")
  check(va_guard_args(X = matrix(1, 3, 1)), "matching non-empty rows")
  va_guard_error(do.call(.approximation_engine_eva_fit, va_guard_args(q = Inf)), "integer dimensions")
})

test_that("VA optimizer controls distinguish omission from malformed explicit requests", {
  auto <- .va_route_optimizer_spec(list())
  expect_identical(auto$primary, "auto")
  expect_identical(auto$control$iter.max, 2000L)
  spec <- function(args = list(), optimizer = "optim") {
    .va_route_optimizer_spec(list(optimizer = optimizer, optimizer_explicit = TRUE, optArgs = args))
  }
  expect_identical(spec()$primary, "bfgs")
  expect_identical(spec(list(control = list(maxit = 0L)))$control$maxit, 0L)
  expect_identical(spec(list(method = "L-BFGS-B", lower = -Inf, upper = c(1, Inf)))$primary, "lbfgsb")
  expect_identical(spec(list(control = list(iter.max = 1L), scale = c(1, 2)), "nlminb")$control$iter.max, 1L)
  for (bad in list(1, list(1), list(a = 1, a = 2))) {
    va_guard_error(.va_route_optimizer_spec(bad), "uniquely named")
  }
  for (bad in list(NA, 1, c(TRUE, FALSE), logical())) {
    va_guard_error(.va_route_optimizer_spec(list(optimizer_explicit = bad)), "optimizer_explicit")
    va_guard_error(.va_route_optimizer_spec(list(va_polish = bad)), "va_polish")
  }
  for (bad in list("", "other", c("optim", "nlminb"), NA_character_)) {
    va_guard_error(.va_route_optimizer_spec(list(optimizer = bad)), "optimizer")
  }
  for (bad in list(1, list(1), list(a = 1, a = 2), setNames(list(1), NA_character_))) {
    va_guard_error(spec(bad), "optArgs")
    va_guard_error(spec(list(control = bad)), "native optimiser")
  }
  for (bad in list("", NA_character_, character(), c("BFGS", "L-BFGS-B"), 1)) {
    va_guard_error(spec(list(method = bad)), "supports only")
  }
  for (value in list(-1, 1.5, 2^31, NA_real_, Inf, c(1, 2), matrix(1))) {
    va_guard_error(spec(list(control = list(maxit = value))), "maxit")
    va_guard_error(spec(list(control = list(iter.max = value)), "nlminb"), "iter.max")
  }
  va_guard_error(spec(list(control = list(REPORT = 0))), "REPORT")
  va_guard_error(spec(list(method = "L-BFGS-B", control = list(lmm = 0))), "lmm")
  va_guard_error(spec(list(control = list(reltol = -0.1))), "reltol")
  va_guard_error(spec(list(control = list(abs.tol = -1)), "nlminb"), "abs.tol")
  va_guard_error(spec(list(scale = 0), "nlminb"), "scale")
  va_guard_error(spec(list(scale = matrix(1)), "nlminb"), "scale")
  va_guard_error(spec(list(lower = Inf), "nlminb"), "lower")
  va_guard_error(spec(list(upper = -Inf), "nlminb"), "upper")
  va_guard_error(spec(list(lower = 2, upper = 1), "nlminb"), "bounds")
  va_guard_error(spec(list(lower = 1:2, upper = 3:5), "nlminb"), "bounds")
})

test_that("routing rejects fractional codes, compensating IDs and recycled vectors", {
  fl <- .va_route_family_link(list(NULL, NULL, NULL), c(0, 1, 15), c(0, 2, 0))
  expect_identical(fl$family_codes, c(0L, 1L, 15L))
  expect_identical(fl$link, c("identity", "cloglog", "log"))
  expect_true(fl$is_mixed)
  for (bad in list(NA_real_, 1.5, -1, 16, Inf, "1")) {
    va_guard_error(.va_route_family_link(list(NULL), bad, 0), "unknown response family", "laplace")
  }
  for (bad in list(-1, 0.5, 3, Inf, "0")) {
    va_guard_error(.va_route_family_link(list(NULL), 1, bad), "family/link pair", "laplace")
  }
  va_guard_error(.va_route_family_link(list(), integer(), integer()), "do not align", "laplace")
  va_guard_error(.va_route_family_link(list(NULL), 1:2, 0), "do not align", "laplace")
  x <- va_guard_data()
  expect_true(.va_route_check_complete_design(x$unit_id, x$trait_id, 2, 2))
  expect_true(.va_route_check_complete_design(0, 0, 1, 1))
  for (bad in list(c(-1, 0, 1, 1), c(0.5, 0, 1, 1), c(0, 0, NA, 1),
                   c(0, 0, 1, Inf), c(0, 0), rep(0, 4))) {
    va_guard_error(.va_route_check_complete_design(bad, x$trait_id, 2, 2), "not complete", "laplace")
  }
  va_guard_error(.va_route_check_complete_design(c(-1, 0, 1, 1), c(2, 1, 0, 1), 2, 2), "not complete", "laplace")
  va_guard_error(.va_route_check_complete_design(0, 0, 2^31, 1), "not complete", "laplace")
})

test_that("ordinal and fixed family metadata cannot silently recycle or unmask observations", {
  ordinal <- function(y = c(1, 2, 3), mask = NULL, ids = rep(0L, 3), codes = rep(14L, 3)) {
    .va_route_ordinal_metadata(y, ids, codes, mask, 1L)
  }
  expect_identical(ordinal()$n_ordinal_cuts_per_trait, 1L)
  expect_identical(ordinal(c(1, 2, NA), c(1, 1, 0))$n_ordinal_cuts_per_trait, 0L)
  for (mask in list(TRUE, c(1, 0, NA), c(1, 2, 1), rep("1", 3))) {
    va_guard_error(ordinal(mask = mask), "mask", "laplace")
  }
  va_guard_error(ordinal(ids = 0L), "metadata", "laplace")
  va_guard_error(ordinal(codes = 14L), "metadata", "laplace")
  va_guard_error(ordinal(c(2, 2, 2)), "fewer than two", "laplace")
  va_guard_error(ordinal(c(1, 3, 3)), "category set", "laplace")
  va_guard_error(ordinal(c(1, 2, 2^31)), "category set", "laplace")
  fixed <- .va_route_fixed_family_parameters(list(list(p = 1.5), list(df = 3)), c(6, 9), c(0, 1), 2)
  expect_equal(fixed$tweedie_power, c(1.5, NA_real_))
  expect_equal(fixed$student_df, c(NA_real_, 3))
  va_guard_error(.va_route_fixed_family_parameters(list(list()), c(6, 6), 0, 1), "metadata", "laplace")
  va_guard_error(.va_route_fixed_family_parameters(list(1), 6, 0, 1), "inconsistent", "laplace")
  va_guard_error(.va_route_fixed_family_parameters(list(list(p = matrix(1.5))), 6, 0, 1), "inconsistent", "laplace")
})

test_that("public routing fails before the engine on invalid rank, parsed structure or row counts", {
  route <- function(rank = 1L, parsed = NULL, X = matrix(1, 4, 1), method = "auto", H = 7L,
                    trials = rep(1L, 4), weights = NULL) {
    x <- va_guard_data()
    if (is.null(parsed)) parsed <- list(covstructs = list(list(kind = "rr", group = quote(site), extra = list(d = rank))))
    .gllvmTMB_va_route(parsed, x$y, trials, X, x$unit_id, x$trait_id, 2L, 2L, "site",
                       rep(list(list()), 4), rep(1L, 4), rep(0L, 4), rep(TRUE, 4),
                       weights, FALSE, NULL, va_eval_method = method, va_H = H)
  }
  va_guard_error(route(parsed = 1), "covariance structure", "laplace")
  va_guard_error(route(parsed = list(covstructs = list(1))), "covariance structure", "laplace")
  for (rank in list(0, NA_real_, 1.5, Inf, 2^31, c(1, 2))) {
    va_guard_error(route(rank), "latent rank", "laplace")
  }
  va_guard_error(route(method = ""), "va_eval_method")
  va_guard_error(route(method = "other"), "evaluation method", "laplace")
  va_guard_error(route(H = 1.5), "quadrature order", "laplace")
  va_guard_error(route(X = matrix(1, 3, 1)), "do not align", "laplace")
  va_guard_error(route(trials = 1L), "do not align", "laplace")
  va_guard_error(route(weights = 1), "do not align", "laplace")
})

test_that("VA printing, summaries and nobs validate shapes without changing valid return types", {
  x <- va_guard_fit()
  expect_identical(stats::nobs(x), 4L)
  expect_identical(.va_elbo(x), -3.5)
  s <- summary(x)
  expect_s3_class(s, "summary.gllvmTMB_va")
  expect_identical(s$estimates$parameter, names(x$fitted$parameters))
  expect_output(print(x, digits = 0), "Variational-approximation")
  expect_output(print(s, digits = 22), "Model parameters")
  for (bad in list(-1, 23, 1.5, Inf, NaN, NA_real_, numeric(), c(1, 2), TRUE, "3")) {
    va_guard_error(print(x, digits = bad), "digits")
    va_guard_error(print(s, digits = bad), "digits")
  }
  for (bad in list(0, 1.5, Inf, NA_real_, c(1, 2), "2", .Machine$integer.max)) {
    y <- x
    y$n <- bad
    va_guard_error(stats::nobs(y), "dimensions")
  }
  y <- x
  y$q <- 3L
  va_guard_error(summary(y), "dimensions")
  y <- x
  y$family <- ""
  va_guard_error(summary(y), "family")
  y <- x
  y$fitted <- 1
  va_guard_error(summary(y), "parameter block")
  y <- x
  y$fitted$parameters <- c(1, 2)
  va_guard_error(summary(y), "named parameter")
  y <- x
  y$score <- 1
  va_guard_error(summary(y), "objective score")
  y <- x
  y$score$negative_elbo_gh <- c(1, 2)
  va_guard_error(summary(y), "objective score")
  y <- x
  y$engine_result$quadrature <- 1
  va_guard_error(print(y), "diagnostics")
  y <- x
  y$engine_result$health <- list(healthy_starts = 3, attempted_starts = 2)
  va_guard_error(print(y), "diagnostics")
  s_bad <- s
  s_bad$header <- 1
  va_guard_error(print(s_bad), "header")
  s_bad <- s
  s_bad$estimates$estimate <- "bad"
  va_guard_error(print(s_bad), "malformed estimates")
})

test_that("Wald preflight rejects malformed retained objects, levels and lossy coefficient indices", {
  x <- va_guard_fit()
  expect_identical(.va_require_healthy_wald_fit(x), x)
  for (bad in list(0, 1, -0.1, 1.1, Inf, NaN, NA_real_, c(0.8, 0.9), numeric(), "0.95", matrix(0.95))) {
    va_guard_error(stats::confint(x, level = bad), "level")
  }
  for (bad in list(1, NULL, list(best = 1, objective = list()),
                   list(best = list(par = 1), objective = list()),
                   list(best = list(par = c(beta = Inf)), objective = list()),
                   list(best = list(par = c(beta = 1)), objective = 1))) {
    y <- x
    y$engine_result <- bad
    va_guard_error(stats::vcov(y), "healthy variational fit")
    va_guard_error(stats::confint(y), "healthy variational fit")
  }
  y <- x
  y$status <- "unhealthy"
  va_guard_error(stats::vcov(y), "healthy variational fit")
  y <- x
  y$engine_result$best$par <- c(theta_rr = 1)
  va_guard_error(stats::confint(y), "no fixed-effect beta block")
  expect_identical(.va_beta_names(list(beta_names = c("x", "x")), 2), c("x", "x.1"))
  expect_identical(.va_beta_names(list(beta_names = c("", "a")), 2), c("beta[1]", "beta[2]"))
  va_guard_error(.va_beta_names(x, 1.5), "positive integer")
  nm <- c("a", "b")
  expect_identical(.va_resolve_beta_parm(NULL, nm), 1:2)
  expect_identical(.va_resolve_beta_parm(beta_names = nm), 1:2)
  expect_identical(.va_resolve_beta_parm(c(2, 1, 2), nm), c(2L, 1L, 2L))
  expect_identical(.va_resolve_beta_parm(c("b", "a"), nm), c(2L, 1L))
  va_guard_error(.va_resolve_beta_parm(1, c("a", "a")), "unique")
  for (bad in list(0, -1, 1.5, 3, 2^31, NA_real_, Inf, NaN, numeric(), matrix(1))) {
    va_guard_error(.va_resolve_beta_parm(bad, nm), "indices")
    va_guard_error(stats::confint(x, parm = bad), "indices")
  }
  for (bad in list("", NA_character_, character(), "not-a-beta", matrix("a"))) {
    va_guard_error(.va_resolve_beta_parm(bad, nm), "Unknown fixed-effect")
  }
  va_guard_error(.va_resolve_beta_parm(TRUE, nm), "numeric indices")
})

test_that("Wald result guards validate interval and Schur blocks without a TMB objective", {
  skip_if_not_installed("testthat", "3.2.0")
  x <- va_guard_fit()
  ci <- data.frame(lower = c(-1, -2), upper = c(1, 2))
  schur <- list(status = "ok", names = c("beta", "beta"), covariance = diag(2))
  dims <- list(N = 2L, q = 1L)
  local_mocked_bindings(
    .va_wald_beta_ci = function(object, level) ci,
    .va_r3_infer_dims = function(nm) dims,
    .va_r3_schur_fixed_covariance = function(...) schur,
    .package = "gllvmTMB"
  )
  out <- stats::confint(x, parm = c("b", "a"), level = 0.9)
  expect_identical(rownames(out), c("b", "a"))
  expect_equal(unname(out[, 1]), c(-2, -1))
  expect_identical(attr(out, "calibrated"), FALSE)
  expect_identical(attr(out, "route"), "va_wald_profile_schur")
  expect_identical(dim(stats::confint(x, parm = 1)), c(1L, 2L))
  v <- stats::vcov(x)
  expect_identical(dimnames(v), list(c("a", "b"), c("a", "b")))
  expect_identical(attr(v, "calibrated"), FALSE)
  ci <- data.frame(lower = 1, upper = 2)
  va_guard_error(stats::confint(x), "interval block")
  ci <- data.frame(lower = c(0, 1), upper = c(-1, Inf))
  va_guard_error(stats::confint(x), "interval block")
  schur <- list(status = "failed")
  va_guard_error(stats::vcov(x), "Schur information is unusable")
  schur <- list(status = "ok", names = c("beta", "beta"), covariance = diag(3))
  va_guard_error(stats::vcov(x), "inconsistent dimensions")
  schur$covariance <- matrix(NA_real_, 2, 2)
  va_guard_error(stats::vcov(x), "non-finite")
  schur$covariance <- diag(2)
  schur$names <- c("theta_rr", "theta_rr")
  va_guard_error(stats::vcov(x), "no fixed-effect beta block")
  schur$names <- c("beta", "theta_rr")
  va_guard_error(stats::vcov(x), "does not match")
  dims <- NULL
  va_guard_error(stats::vcov(x), "Could not infer")
})

test_that("ordination validates rank, packed loadings, posterior matrix and selectors", {
  x <- va_guard_fit()
  ord <- .va_extract_ordination(x, "unit")
  expect_identical(dim(ord$scores), c(2L, 1L))
  expect_identical(dim(ord$loadings), c(2L, 1L))
  expect_identical(ord$row_id, c("unit1", "unit2"))
  expect_equal(.va_extract_ordination(x, "unit", "innovation")$scores, ord$scores)
  expect_true(all(.va_extract_ordination(x, "unit", "mean")$scores == 0))
  expect_null(.va_extract_ordination(x, "W"))
  for (bad in list("", NA_character_, character(), c("unit", "W"), 1)) {
    va_guard_error(.va_extract_ordination(x, bad), "level")
  }
  for (bad in list("", "other", NA_character_, c("total", "mean"))) {
    va_guard_error(.va_extract_ordination(x, "unit", bad), "component")
  }
  y <- x
  y$engine_result <- 1
  va_guard_error(.va_extract_ordination(y, "unit"), "fitted parameter vector")
  y <- x
  y$q <- 1.5
  va_guard_error(.va_extract_ordination(y, "unit"), "dimensions")
  y <- x
  y$engine_result$best$par <- c(theta_rr = 1)
  va_guard_error(.va_extract_ordination(y, "unit"), "theta_rr")
  y <- x
  y$engine_result$latent <- 1
  va_guard_error(.va_extract_ordination(y, "unit"), "no latent posterior")
  for (bad in list(c(1, 2), matrix(1, 1, 2), matrix(Inf, 2, 1), matrix("x", 2, 1))) {
    y <- x
    y$engine_result$latent$scores <- bad
    va_guard_error(.va_extract_ordination(y, "unit"), "posterior scores")
  }
})

test_that("posterior SD guard checks alignment, finiteness and one-unit degeneracy", {
  x <- va_guard_fit()
  scores <- matrix(c(-1, 1), 2, 1, dimnames = list(c("u1", "u2"), "LV1"))
  se <- .va_getLV_se(x, scores)
  expect_identical(dimnames(se), dimnames(scores))
  expect_identical(attr(se, "calibrated"), FALSE)
  expect_match(attr(se, "uncertainty_basis"), "variational posterior")
  y <- x
  y$eval_method <- NA_character_
  va_guard_error(.va_getLV_se(y, scores), "eval_method")
  y <- x
  y$engine_result$latent <- NULL
  va_guard_error(.va_getLV_se(y, scores), "no latent posterior SD")
  for (bad in list(c(0.1, 0.2), matrix(1, 1, 2), matrix(c(-1, 1), 2, 1),
                   matrix(c(NA, 1), 2, 1), matrix(c(Inf, 1), 2, 1))) {
    y <- x
    y$engine_result$latent$se <- bad
    va_guard_error(.va_getLV_se(y, scores), "matching finite")
  }
  va_guard_error(.va_getLV_se(x, c(-1, 1)), "matching finite")
  y <- x
  y$n <- 3L
  va_guard_error(.va_getLV_se(y, scores), "matching finite")
  y <- x
  y$n <- 1L
  y$engine_result$latent$se <- matrix(0.1, 1, 1)
  expect_error(.va_getLV_se(y, matrix(1, 1, 1)), class = "gllvmTMB_getLV_se_va_degenerate")
  y <- x
  y$engine_result$latent$se[,] <- 0.1
  expect_error(.va_getLV_se(y, scores), class = "gllvmTMB_getLV_se_va_degenerate")
  y$eval_method <- "jj"
  expect_error(.va_getLV_se(y, scores), class = "gllvmTMB_getLV_se_va_eval_method_unsupported")
})
