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
