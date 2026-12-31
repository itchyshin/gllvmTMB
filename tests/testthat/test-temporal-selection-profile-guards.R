temporal_guard_mock <- function(mode = "indep", structure_name = "ar1",
                                unique = FALSE) {
  parameters <- list(theta_temporal_time = 0.25,
    theta_temporal_diag = log(c(1, 2, 3)))
  pairs <- data.frame(series = rep(c("s1", "s2"), each = 3L),
    time = rep(1:3, 2L), stringsAsFactors = FALSE)
  structure(list(
    temporal = list(active = TRUE, mode = mode, structure = structure_name,
      replicate_col = NULL, workflow = "unreplicated", pair_table = pairs,
      d = if (mode == "latent") 1L else 0L, unique = unique),
    data = data.frame(trait = factor(c("a", "b", "c")),
      y = c(1, 2, 3), z = c(3, 5, 7)),
    formula = y ~ 1, trait_col = "trait",
    opt = list(objective = 12, convergence = 0L, par = c(theta = 0.25)),
    tmb_data = list(y = c(1, 2, 3), family_id_vec = 0L),
    tmb_obj = list(env = list(parList = function(x) parameters)),
    report = list(Lambda_temporal = if (mode == "dep") diag(3L) else
      matrix(c(-1, 2, 3), ncol = 1L))
  ), class = "gllvmTMB_multi")
}

test_that("temporal selection requires distinct nonempty candidate names", {
  expect_error(compare_temporal(), "at least two")
  expect_error(compare_temporal(a = NULL), "at least two")
  expect_error(compare_temporal(NULL, NULL), "named")
  expect_error(compare_temporal(a = NULL, NULL), "named")
  expect_error(compare_temporal(`   ` = NULL, b = NULL), "named")
  expect_error(compare_temporal(a = NULL, a = NULL), "unique|duplicate")
  expect_error(compare_temporal(a = NULL, b = NULL), "native temporal fit")
  bad <- structure(list(temporal = NA), class = "gllvmTMB_multi")
  expect_error(compare_temporal(a = bad, b = bad), "native temporal fit")
})

test_that("selection uses likelihood responses before formula data", {
  fit <- temporal_guard_mock()
  fit$data$y <- c(NA_real_, 100, 200)
  fit$formula <- stop("the LHS must not run") ~ 1
  expect_identical(.temporal_selection_response(fit), c(1, 2, 3))
  fit$tmb_data$y <- matrix(c(7, 8), ncol = 1L)
  expect_identical(.temporal_selection_response(fit), c(7, 8))
  rownames(fit$tmb_data$y) <- c("one", "two")
  expect_identical(.temporal_selection_response(fit), c(7, 8))
  fit$tmb_data$y <- matrix(1:6, ncol = 2L)
  expect_identical(.temporal_selection_response(fit), fit$tmb_data$y)
  for (bad in list(numeric(), NA_real_, NaN, Inf, "1", array(1, c(1, 1, 1)))) {
    fit$tmb_data$y <- bad
    expect_error(.temporal_selection_response(fit), "response")
  }
})

test_that("formula response fallback evaluates transformations without recursive indexing", {
  fit <- temporal_guard_mock()
  fit$tmb_data$y <- NULL
  fit$formula <- log(y) ~ 1
  expect_equal(.temporal_selection_response(fit), log(fit$data$y))
  fit$formula <- I(y + z) ~ 1
  expect_equal(as.numeric(.temporal_selection_response(fit)), c(4, 7, 10))
  fit$formula <- cbind(y, z) ~ 1
  expect_equal(.temporal_selection_response(fit), unname(with(fit$data, cbind(y, z))))
  fit$formula <- rep(4, 3) ~ 1
  expect_equal(.temporal_selection_response(fit), rep(4, 3))
  offset_value <- 20
  fit$formula <- y + offset_value ~ 1
  expect_equal(.temporal_selection_response(fit), fit$data$y + 20)
  fit$formula <- nonexistent_temporal_response ~ 1
  expect_error(.temporal_selection_response(fit), "response")
  fit$formula <- rep(1, 2) ~ 1
  expect_error(.temporal_selection_response(fit), "response")
  fit$formula <- ~ y
  expect_error(.temporal_selection_response(fit), "response")
  fit$formula <- NULL
  expect_error(.temporal_selection_response(fit), "response")
  fit$formula <- rep(4, 3) ~ 1
  fit$data <- NULL
  expect_error(.temporal_selection_response(fit), "response")
})

test_that("comparison validates fitted rows and optimizer diagnostics before AIC", {
  testthat::local_mocked_bindings(
    .gllvmTMB_predict_unhandled_re_tiers = function(object, handled) character(),
    .temporal_selection_aic = function(x) {
      2 * x$opt$objective + 2 * length(x$opt$par)
    },
    .package = "gllvmTMB"
  )
  fit <- temporal_guard_mock()
  other <- fit
  other$opt$convergence <- 1
  out <- compare_temporal(first = fit, second = other)
  expect_identical(out$model, c("first", "second"))
  expect_identical(out$convergence, c(0L, 1L))
  expect_identical(out$df, c(1L, 1L))
  expect_equal(out$AIC, -2 * out$logLik + 2 * out$df)
  expect_false("p.value" %in% names(out))

  other <- fit
  other$tmb_data$y <- rev(fit$tmb_data$y)
  expect_error(compare_temporal(a = fit, b = other), "identical response")
  other$tmb_data$y <- fit$tmb_data$y[-1L]
  expect_error(compare_temporal(a = fit, b = other), "identical response")
  other <- fit
  other$tmb_data$y <- matrix(fit$tmb_data$y, ncol = 1L)
  expect_equal(compare_temporal(a = fit, b = other)$AIC, c(26, 26))
  # Row names are not data: renamed rows and named responses are accepted.
  other <- fit
  row.names(other$data) <- c("r1", "r2", "r3")
  other$tmb_data$y <- c(x = 1, y = 2, z = 3)
  expect_equal(compare_temporal(a = fit, b = other)$AIC, c(26, 26))
  other <- fit
  rownames(other$data) <- c("r1", "r2", "r3")
  names(other$tmb_data$y) <- c("r1", "r2", "r3")
  expect_equal(compare_temporal(a = fit, b = other)$AIC, c(26, 26))
  timed <- fit
  timed$data$year <- c(1L, 2L, 3L)
  timed$temporal$time_col <- "year"
  other <- timed
  other$data$year <- c(1, 2, 3)
  expect_equal(compare_temporal(a = timed, b = other)$AIC, c(26, 26))
  other$data$year <- c(2, 1, 3)
  expect_error(compare_temporal(a = timed, b = other), "identical response")
  other <- fit
  fit$tmb_data$y <- other$tmb_data$y <- c(1, 1, 2)
  other$data <- other$data[c(2, 1, 3), , drop = FALSE]
  expect_error(compare_temporal(a = fit, b = other), "identical response")
  fit <- temporal_guard_mock()
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, c(1, 2),
                   "0", TRUE, matrix(1))) {
    other <- fit
    other$opt$objective <- bad
    expect_error(compare_temporal(a = fit, b = other), "objective")
    other <- fit
    other$opt$convergence <- bad
    expect_error(compare_temporal(a = fit, b = other), "convergence")
  }
  for (bad in list(1.5, .Machine$integer.max + 1)) {
    other <- fit
    other$opt$convergence <- bad
    expect_error(compare_temporal(a = fit, b = other), "convergence")
  }
  for (bad in list(NULL, numeric(), NA_real_, Inf, "0", TRUE, matrix(1))) {
    other <- fit
    other$opt$par <- bad
    expect_error(compare_temporal(a = fit, b = other), "parameter")
  }
  other <- fit
  other$opt <- NULL
  expect_error(compare_temporal(a = fit, b = other), "objective")
})

test_that("composed source refusals precede likelihood evaluation", {
  testthat::local_mocked_bindings(
    .gllvmTMB_predict_unhandled_re_tiers = function(object, handled) {
      if (isTRUE(object$composed)) "spatial" else character()
    },
    .temporal_selection_aic = function(x) stop("AIC must not run"),
    tmbprofile_wrapper = function(...) stop("profiling must not run"),
    .package = "gllvmTMB"
  )
  fit <- temporal_guard_mock()
  other <- fit
  other$composed <- TRUE
  other$tmb_data$y <- NA_real_
  expect_error(compare_temporal(a = fit, b = other),
    class = "gllvmTMB_temporal_selection_composed")
  expect_error(profile_temporal(other), "temporal source by itself")
})

test_that("profile levels must be finite numeric scalars inside the unit interval", {
  fit <- temporal_guard_mock()
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, -0.1, 0, 1,
                   1.1, c(0.9, 0.95), TRUE, "0.95", matrix(0.95))) {
    expect_error(profile_temporal(fit, level = bad), "level")
  }
  expect_error(profile_temporal(NULL), "native temporal fit")
  fit$temporal$active <- FALSE
  expect_error(profile_temporal(fit), "native temporal fit")
})

test_that("profile eligibility guards refuse malformed Gaussian metadata", {
  fit <- temporal_guard_mock()
  for (bad in list(NULL, integer(), NA_integer_, c(0L, NA_integer_),
                   1L, "0", matrix(0L))) {
    fit$tmb_data$family_id_vec <- bad
    expect_error(profile_temporal(fit), "unreplicated Gaussian")
  }
  fit <- temporal_guard_mock("dep")
  expect_error(profile_temporal(fit), "temporal_indep")
  fit <- temporal_guard_mock()
  fit$temporal$replicate_col <- "measurement"
  expect_error(profile_temporal(fit), "unreplicated Gaussian")
  fit <- temporal_guard_mock()
  fit$temporal$workflow <- "replicated"
  expect_error(profile_temporal(fit), "unreplicated Gaussian")
})

test_that("profile validates structure and forwards the correct transform", {
  testthat::local_mocked_bindings(
    .gllvmTMB_predict_unhandled_re_tiers = function(object, handled) character(),
    tmbprofile_wrapper = function(object, name, level, transform, ...) {
      list(name = name, level = level, value = transform(0.25), dots = list(...))
    },
    .package = "gllvmTMB"
  )
  fit <- temporal_guard_mock()
  for (bad in list(NULL, NA_character_, "unknown", c("ar1", "ou"), matrix("ar1"))) {
    other <- fit
    other$temporal$structure <- bad
    expect_error(profile_temporal(other), "structure")
  }
  out <- profile_temporal(fit, level = 0.9, trace = FALSE)
  expect_identical(out$name, "theta_temporal_time")
  expect_equal(out$level, 0.9)
  expect_equal(out$value, (1 - 1e-6) * tanh(0.25))
  expect_identical(out$dots, list(trace = FALSE))
  fit$temporal$structure <- "ou"
  expect_equal(profile_temporal(fit)$value, exp(0.25))
})

test_that("temporal constructors capture bare columns and preserve valid modes", {
  indep <- temporal_indep(0 + trait | series, occasion)
  dep <- temporal_dep(0 + trait | series, occasion, "ou", measurement)
  latent <- temporal_latent(0 + trait | series, occasion, 1L, "ou",
    measurement, TRUE)
  expect_s3_class(indep, "gllvmTMB_temporal_indep")
  expect_s3_class(dep, "gllvmTMB_temporal_dep")
  expect_s3_class(latent, "gllvmTMB_temporal_latent")
  expect_identical(indep$time, quote(occasion))
  expect_null(indep$replicate)
  expect_true(indep$unique)
  expect_false(dep$unique)
  expect_identical(dep$structure, "ou")
  expect_identical(dep$replicate, quote(measurement))
  expect_identical(latent$d, 1L)
  expect_true(latent$unique)
  expect_false(temporal_latent(0 + trait | series, occasion)$unique)
  expect_identical(temporal_indep(0 + trait | series, occasion,
    structure = c(choice = "ar1"))$structure, "ar1")
  expect_null(temporal_indep(0 + species | series, occasion, replicate = NULL)$replicate)
})

test_that("temporal constructors reject invalid column and structure arguments", {
  for (constructor in list(temporal_indep, temporal_dep, temporal_latent)) {
    expect_error(constructor(), "formula")
    expect_error(constructor(0 + trait | series), "time")
    expect_error(constructor(0 + trait, occasion), "formula")
    expect_error(constructor(1 + trait | series, occasion), "formula")
    expect_error(constructor(trait | series, occasion), "formula")
    expect_error(constructor(0 + log(trait) | series, occasion), "formula")
    expect_error(constructor(0 + trait | interaction(series, group), occasion), "formula")
    expect_error(constructor(0 + trait | series, "occasion"), "time")
    expect_error(constructor(0 + trait | series, NULL), "time")
    expect_error(constructor(0 + trait | series, NA), "time")
    expect_error(constructor(0 + trait | series, log(occasion)), "time")
    expect_error(constructor(0 + trait | series, occasion,
      replicate = "measurement"), "replicate")
    expect_error(constructor(0 + trait | series, occasion,
      replicate = NA), "replicate")
    expect_error(constructor(0 + trait | series, occasion,
      replicate = measurement + 1), "replicate")
    for (bad in list(NULL, character(), NA_character_, "AR1", "", 1,
                     c("ar1", "ou"), matrix("ar1"))) {
      expect_error(constructor(0 + trait | series, occasion,
        structure = bad), "structure")
    }
  }
})

test_that("rank and uniqueness are validated without coercion", {
  for (bad in list(NULL, numeric(), c(1, 1), NA_real_, NaN, Inf, -Inf,
                   0, -1, 1.5, 2L, TRUE, "1", matrix(1))) {
    expect_error(temporal_latent(0 + trait | series, occasion, d = bad),
      "rank one")
  }
  for (bad in list(NULL, logical(), NA, c(TRUE, FALSE), 0, 1, "TRUE",
                   matrix(TRUE))) {
    expect_error(temporal_latent(0 + trait | series, occasion, unique = bad),
      "unique")
  }
})

test_that("temporal formula parsing retains positional and named validation", {
  d <- expand.grid(series = "s1", occasion = 1:3, trait = letters[1:3],
    KEEP.OUT.ATTRS = FALSE)
  d$y <- seq_len(nrow(d))
  parsed <- .parse_temporal_latent_formula(
    y ~ temporal_indep(0 + trait | series, occasion, "ou"), d)
  expect_identical(parsed$spec$structure, "ou")
  expect_identical(parsed$spec$time_col, "occasion")
  named <- .parse_temporal_latent_formula(
    y ~ temporal_indep(time = occasion, structure = "ou",
      formula = 0 + trait | series), d)
  expect_identical(named$spec, parsed$spec)
  expect_error(.parse_temporal_latent_formula(
    y ~ temporal_latent(0 + trait | series, occasion, d = Inf), d), "rank one")
  expect_error(.parse_temporal_latent_formula(
    y ~ temporal_latent(0 + trait | series, occasion, unique = NA), d), "unique")
  expect_error(.parse_temporal_latent_formula(
    y ~ temporal_dep(0 + trait | series, occasion, structure = NA_character_), d),
    "structure")
  expect_error(.parse_temporal_latent_formula(
    y ~ temporal_indep(0 + trait | series, log(occasion)), d), "time")
  expect_error(.parse_temporal_latent_formula(
    y ~ temporal_indep(0 + trait | series, occasion, replicate = "r"), d),
    "replicate")
  expect_error(.parse_temporal_latent_formula(
    y ~ temporal_indep(1 + trait | series, occasion), d), "trait-intercept")
  # A one-column matrix or 1-d array of occasions is read as a vector.
  want <- .parse_temporal_latent_formula(
    y ~ temporal_indep(0 + trait | series, occasion), d)
  for (shaped in list(matrix(d$occasion, ncol = 1L), array(d$occasion))) {
    x <- d
    x$occasion <- shaped
    got <- .parse_temporal_latent_formula(
      y ~ temporal_indep(0 + trait | series, occasion), x)
    expect_identical(got$spec, want$spec)
    expect_identical(got$data$occasion, shaped)
  }
  x <- d
  x$occasion <- cbind(d$occasion, d$occasion)
  expect_error(.parse_temporal_latent_formula(
    y ~ temporal_indep(0 + trait | series, occasion), x), "finite numeric")
})

test_that("loading sign is stable for rank-one matrices, vectors and ties", {
  loading <- matrix(c(-2, 5, 1), ncol = 1L,
    dimnames = list(c("a", "b", "c"), NULL))
  sign <- .temporal_report_sign(loading)
  expect_equal(sign$multiplier, -1)
  expect_identical(sign$anchor_trait, "a")
  expect_false(sign$first_loading_negligible)
  expect_equal(sign$anchor_loading, -2)
  loading[, 1L] <- c(1e-12, -4, 4)
  sign <- .temporal_report_sign(loading)
  expect_true(sign$first_loading_negligible)
  expect_identical(sign$anchor_trait, "b")
  expect_equal(sign$multiplier, -1)
  expect_equal(.temporal_report_sign(loading[, 1L]), sign)
  zero <- .temporal_report_sign(matrix(0, nrow = 3L, ncol = 1L))
  expect_equal(zero$multiplier, 1)
  expect_identical(zero$anchor_trait, "1")
  expect_false(zero$first_loading_negligible)
  expect_equal(.temporal_report_sign(matrix(-2, 1L, 1L))$multiplier, -1)
  for (bad in list(NULL, numeric(), matrix(numeric(), 0L, 1L),
                   matrix(numeric(), 3L, 0L), NA_real_, c(1, Inf),
                   matrix(c(NaN, 1), ncol = 1L), "bad")) {
    expect_error(.temporal_report_sign(bad), "loadings")
  }
})

test_that("extraction retains the temporal output contract without optional reports", {
  fit <- temporal_guard_mock()
  fit$report <- NULL
  out <- extract_temporal(fit)
  expect_named(out, c("parameters", "time", "pair_index", "loadings", "variance"))
  expect_null(out$loadings)
  expect_identical(out$time$parameter, "phi")
  expect_equal(out$time$value, (1 - 1e-6) * tanh(0.25))
  expect_equal(out$variance$value, c(1, 4, 9))
  expect_true(all(out$variance$component == "temporal_indep_variance"))
  expect_equal(out$parameters$n_series, 2)
  expect_equal(out$parameters$n_pairs, 6)
  expect_identical(out$pair_index, fit$temporal$pair_table)

  fit <- temporal_guard_mock("latent", "ou", TRUE)
  out <- extract_temporal(fit)
  expect_identical(dim(out$loadings), c(3L, 1L))
  expect_identical(rownames(out$loadings), c("a", "b", "c"))
  expect_equal(out$loadings[, 1L], c(a = -1, b = 2, c = 3))
  expect_identical(out$time$parameter, "ou_rate")
  expect_equal(out$time$value, exp(0.25))
  expect_true(all(out$variance$component == "temporal_Psi_variance"))
  fit$report$Lambda_temporal <- c(-1, 2, 3)
  fit$temporal$unique <- FALSE
  fit$tmb_obj$env$parList <- function(x) list(theta_temporal_time = matrix(0.25))
  no_psi <- extract_temporal(fit)
  expect_identical(dim(no_psi$loadings), c(3L, 1L))
  expect_identical(nrow(no_psi$variance), 0L)
  expect_named(no_psi$variance, c("trait", "value", "component"))

  fit <- temporal_guard_mock("dep")
  fit$temporal$d <- NULL
  dep <- extract_temporal(fit)
  expect_identical(dim(dep$loadings), c(3L, 3L))
  expect_identical(nrow(dep$variance), 0L)
})

test_that("extraction refuses invalid temporal state with actionable errors", {
  for (bad in list(NULL, 1, list(), structure(list(temporal = FALSE),
    class = "gllvmTMB_multi"), structure(list(temporal = list(active = FALSE)),
    class = "gllvmTMB_multi"))) {
    expect_error(extract_temporal(bad), "temporal covariance term")
  }
  fit <- temporal_guard_mock()
  fit$temporal$structure <- NULL
  expect_error(extract_temporal(fit), "structure")
  fit <- temporal_guard_mock()
  fit$temporal$mode <- "unknown"
  expect_error(extract_temporal(fit), "mode")
  fit <- temporal_guard_mock()
  fit$temporal$pair_table <- NULL
  expect_error(extract_temporal(fit), "pair index")
  fit <- temporal_guard_mock()
  fit$temporal$workflow <- "unknown"
  expect_error(extract_temporal(fit), "workflow")
  fit <- temporal_guard_mock()
  fit$temporal$pair_table <- fit$temporal$pair_table[0, , drop = FALSE]
  expect_error(extract_temporal(fit), "pair index")
  fit <- temporal_guard_mock()
  fit$temporal$pair_table$time[1L] <- Inf
  expect_error(extract_temporal(fit), "pair index")
  for (bad in list(NULL, numeric(), NA_real_, Inf, matrix(1))) {
    fit <- temporal_guard_mock()
    fit$opt$par <- bad
    expect_error(extract_temporal(fit), "parameters")
  }
  fit <- temporal_guard_mock()
  fit$tmb_obj <- NULL
  expect_error(extract_temporal(fit), "parameter")
  fit <- temporal_guard_mock()
  fit$tmb_obj$env$parList <- function(x) NULL
  expect_error(extract_temporal(fit), "parameter list")
  fit$tmb_obj$env$parList <- function(x) stop("unavailable TMB state")
  expect_error(extract_temporal(fit), "parameter list")
  for (bad in list(NULL, numeric(), NA_real_, Inf, c(1, 2), "1")) {
    fit <- temporal_guard_mock()
    fit$tmb_obj$env$parList <- function(x) list(theta_temporal_time = bad)
    expect_error(extract_temporal(fit), "time parameter")
  }
  for (bad in list(NULL, numeric(), NA_real_, c(1, 2), c(1, Inf, 3),
                   c(0, 1000, 0))) {
    fit <- temporal_guard_mock()
    fit$tmb_obj$env$parList <- function(x) list(theta_temporal_time = 0,
      theta_temporal_diag = bad)
    expect_error(extract_temporal(fit), "diagonal")
  }
  fit <- temporal_guard_mock("indep", "ou")
  fit$tmb_obj$env$parList <- function(x) list(theta_temporal_time = 1000)
  expect_error(extract_temporal(fit), "OU rate")
  for (bad in list(NULL, numeric(), matrix(1, 2L, 1L), matrix(1, 3L, 2L),
                   matrix(c(1, NA, 3), 3L, 1L))) {
    fit <- temporal_guard_mock("latent")
    fit$report$Lambda_temporal <- bad
    expect_error(extract_temporal(fit), "loadings")
  }
  fit <- temporal_guard_mock("dep")
  fit$report$Lambda_temporal <- matrix(1, 3L, 1L)
  expect_error(extract_temporal(fit), "loadings")
})

test_that("iid inference guard preserves its refusal class and invisible pass-through", {
  fit <- temporal_guard_mock("latent")
  expect_error(.temporal_assert_no_iid_inference(fit, "confint"),
    class = "gllvmTMB_temporal_inference_unsupported")
  expect_error(.temporal_assert_no_iid_inference(
    list(temporal = list(active = TRUE)), "profile"),
    class = "gllvmTMB_temporal_inference_unsupported")
  for (object in list(NULL, 42, list(), list(temporal = FALSE),
                      list(temporal = list(active = FALSE)),
                      list(temporal = list(active = NA)))) {
    result <- withVisible(.temporal_assert_no_iid_inference(object, "profile"))
    expect_false(result$visible)
    expect_identical(result$value, object)
  }
})

test_that("comparison matches observations by series, occasion and trait", {
  testthat::local_mocked_bindings(
    .gllvmTMB_predict_unhandled_re_tiers = function(object, handled) character(),
    .temporal_selection_aic = function(x) 26,
    .package = "gllvmTMB"
  )
  fit <- temporal_guard_mock()
  fit$temporal$series_col <- "series"
  fit$temporal$time_col <- "occasion"
  fit$data$series <- "s1"
  fit$data$occasion <- 1:3
  fit$data$trait <- factor(c("a", "a", "a"))
  fit$tmb_data$y <- c(1, 1, 1)
  accepted <- function(other) {
    expect_equal(compare_temporal(a = fit, b = other)$AIC, c(26, 26))
  }
  other <- fit
  row.names(other$data) <- c("x", "y", "z")
  accepted(other)
  other$data$occasion <- c(10, 20, 30)
  accepted(other)
  other$data$series <- factor(other$data$series)
  accepted(other)
  other <- fit
  other$data$occasion <- c(2L, 1L, 3L)
  expect_error(compare_temporal(a = fit, b = other), "identical response")
  other <- fit
  other$data$series <- "s2"
  expect_error(compare_temporal(a = fit, b = other), "identical response")
})

test_that("renamed rows and matrix occasions compare as before", {
  d <- expand.grid(series = c("a", "b", "c"), occasion = 1:4,
    trait = c("t1", "t2", "t3"), KEEP.OUT.ATTRS = FALSE)
  set.seed(260911L)
  d$value <- stats::rnorm(nrow(d))
  fit <- function(data, structure) {
    form <- stats::as.formula(sprintf(paste0(
      "value ~ 0 + trait + temporal_indep(0 + trait | series, ",
      "time = occasion, structure = '%s')"), structure))
    suppressWarnings(gllvmTMB(form, data = data, unit = "series",
      family = gaussian(), silent = TRUE,
      control = gllvmTMBcontrol(se = FALSE)))
  }
  ar1 <- fit(d, "ar1")
  want <- compare_temporal(ar1 = ar1, ou = fit(d, "ou"))
  renamed <- d
  row.names(renamed) <- paste0("row", seq_len(nrow(renamed)))
  expect_equal(compare_temporal(ar1 = ar1, ou = fit(renamed, "ou")), want)
  shaped <- d
  shaped$occasion <- matrix(d$occasion, ncol = 1L)
  expect_equal(compare_temporal(ar1 = fit(shaped, "ar1"), ou = fit(d, "ou")), want)
})
