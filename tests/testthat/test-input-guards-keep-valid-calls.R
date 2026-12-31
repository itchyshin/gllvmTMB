# Fits that worked before the input guards must still work with them.

guard_fit_data <- function(n_units = 20L) {
  set.seed(1230)
  d <- expand.grid(trait = paste0("t", 1:3), unit = seq_len(n_units))
  d$unit <- factor(d$unit)
  z <- stats::rnorm(n_units)
  d$latent <- z[as.integer(d$unit)] + stats::rnorm(nrow(d), sd = 0.5)
  d$y <- d$latent
  d
}

test_that("a plain control list still fits, and summary() survives a broken report", {
  skip_on_cran()
  d <- guard_fit_data()
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d, trait = "trait", unit = "unit", control = list(n_init = 1), silent = TRUE
  )))
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_equal(fit$opt$convergence, 0)

  empty <- stats::setNames(numeric(), character())
  same <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d, trait = "trait", unit = "unit", Xcoef_fixed = empty,
    control = list(n_init = 1), silent = TRUE
  )))
  expect_equal(same$opt$objective, fit$opt$objective)

  fit$report$Lambda_B[] <- NaN
  fit$report$Sigma_B[] <- NaN
  broken <- suppressMessages(suppressWarnings(summary(fit)))
  expect_false(is.null(broken))
})

test_that("cutpoints of a fit with only binary ordinal traits are an empty table", {
  skip_on_cran()
  d <- guard_fit_data()
  d$y <- factor(ifelse(d$latent > 0, 2, 1), ordered = TRUE)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d, trait = "trait", unit = "unit", family = ordinal_probit(), silent = TRUE
  )))
  expect_identical(nrow(extract_cutpoints(fit, quiet = TRUE)), 0L)
})

test_that("bootstrap repeatability bounds are matched by name before their length", {
  expect_identical(
    .repeatability_bootstrap_bound(c(c = 3, a = 1, b = 2), c("a", "b"), "lower"),
    c(1, 2)
  )
  expect_error(.repeatability_bootstrap_bound(1:3, c("a", "b"), "lower"),
               class = "gllvmTMB_invalid_bootstrap_Sigma")
})

test_that("one-column matrix coordinates work in the UTM helpers", {
  skip_if_not_installed("sf")
  d <- data.frame(lon = c(-130, -131.4), lat = c(52.1, 53.4))
  m <- d
  m$lon <- matrix(d$lon)
  m$lat <- matrix(d$lat)
  expect_equal(suppressMessages(suppressWarnings(get_crs(m, c("lon", "lat")))),
               suppressMessages(suppressWarnings(get_crs(d, c("lon", "lat")))))
  expect_equal(
    suppressMessages(suppressWarnings(add_utm_columns(m, c("lon", "lat"))))[c("X", "Y")],
    suppressMessages(suppressWarnings(add_utm_columns(d, c("lon", "lat"))))[c("X", "Y")]
  )
})

temporal_mock <- function(data, series_col = "series", time_col = "time") {
  structure(list(
    temporal = list(active = TRUE, series_col = series_col, time_col = time_col),
    data = data, trait_col = "trait",
    opt = list(objective = 12, convergence = 0L, par = c(theta = 0.25)),
    tmb_data = list(y = seq_len(nrow(data)))
  ), class = "gllvmTMB_multi")
}

test_that("temporal fits timed in different units on the same rows compare", {
  local_mocked_bindings(
    .gllvmTMB_predict_unhandled_re_tiers = function(object, handled) character(),
    .temporal_selection_aic = function(x) 26,
    .package = "gllvmTMB"
  )
  d <- data.frame(
    trait = factor(rep("a", 6L)),
    series = rep(c("s1", "s2"), each = 3L), site = rep(c("x", "y"), each = 3L),
    time = c(1:3, 1:3)
  )
  d$day <- d$time * 7
  ar1 <- temporal_mock(d)
  ou <- temporal_mock(d, series_col = "site", time_col = "day")
  expect_identical(compare_temporal(ar1 = ar1, ou = ou)$model, c("ar1", "ou"))
  ou$data$day <- c(14, 7, 21, 7, 14, 21)
  expect_error(compare_temporal(ar1 = ar1, ou = ou), "identical response rows")
  ou$data$day <- d$day
  ou$data$site <- c("x", "x", "y", "y", "y", "y")
  expect_error(compare_temporal(ar1 = ar1, ou = ou), "identical response rows")
})

test_that("factor axis labels and a logical group still build a constraint", {
  M <- confirmatory_lambda(c("a", "b"), c("A", "B"), 2, c(A = 1, B = 2),
                           axis_labels = factor(c("x", "y")))
  expect_identical(colnames(M), c("x", "y"))
  group <- c(TRUE, FALSE)
  expect_identical(
    confirmatory_lambda(c("a", "b"), group, 1, c("TRUE" = 1)),
    confirmatory_lambda(c("a", "b"), as.character(group), 1, c("TRUE" = 1))
  )
})

test_that("a short tree that is ultrametric up to rounding is accepted", {
  star <- function(lengths) {
    structure(list(edge = cbind(3L, 1:2), edge.length = lengths,
                   tip.label = c("a", "b"), Nnode = 1L), class = "phylo")
  }
  expect_true(.gllvm_validate_phylo_tree(star(c(0.01, 0.01 + 1e-9)))$is_ultrametric)
  expect_error(.gllvm_validate_phylo_tree(star(c(0.01, 0.0101 + 1e-5))), "ultrametric")
})

test_that("print() of a reportable table accepts max_rows = Inf", {
  x <- .reportable_table(data.frame(value = c(1, 2, 3)))
  expect_identical(capture.output(print(x, max_rows = Inf)), capture.output(print(x)))
})

test_that("Wald repeatability keeps the estimates when the covariance has gaps", {
  fit <- structure(list(
    data = data.frame(trait = factor(c("a", "b"))), trait_col = "trait",
    sd_report = list(cov.fixed = matrix(NaN, 1L, 1L), pdHess = TRUE),
    tmb_obj = list(
      env = list(last.par.best = 0, random = integer()),
      report = function(par) list(sd_B = rep(exp(par), 2L), sd_W = c(1, 1))
    )
  ), class = "gllvmTMB_multi")
  local_mocked_bindings(
    .confint_require_sdreport = function(...) NULL,
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .gllvmTMB_require_unweighted_inference = function(...) NULL,
    link_residual_per_trait = function(...) numeric(2L),
    .icc_observation_residual = function(...) numeric(2L),
    .package = "gllvmTMB"
  )
  for (cov in list(matrix(NaN), matrix(NA_real_))) {
    fit$sd_report$cov.fixed <- cov
    out <- extract_repeatability(fit)
    expect_equal(out$R, c(0.5, 0.5))
    expect_true(all(is.na(out$lower)) && all(is.na(out$upper)))
  }
})

test_that("bootstrap repeatability keeps the other traits when one is NA", {
  fit <- structure(list(
    data = data.frame(trait = factor(c("a", "b"))), trait_col = "trait"
  ), class = "gllvmTMB_multi")
  local_mocked_bindings(
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .gllvmTMB_require_unweighted_inference = function(...) NULL,
    bootstrap_Sigma = function(...) list(
      point_est = list(ICC_site = c(a = NA_real_, b = 0.4)),
      ci_lower = list(ICC_site = c(a = NaN, b = 0.2)),
      ci_upper = list(ICC_site = c(a = NaN, b = 0.6))
    ),
    .package = "gllvmTMB"
  )
  out <- extract_repeatability(fit, method = "bootstrap", nsim = 2)
  expect_identical(out$trait, c("a", "b"))
  expect_equal(out$R, c(NA, 0.4))
  expect_equal(out$lower, c(NaN, 0.2))
  expect_equal(out$upper, c(NaN, 0.6))
})
