## Only one latent() term is read for each grouping. A second one used to be
## ignored without a message, so d = 1 plus d = 2 was fitted as d = 1.

second_data <- function() {
  set.seed(1)
  d <- expand.grid(trait = factor(1:3), unit = factor(1:30), rep = 1:2)
  d$obs <- factor(paste(d$unit, d$rep))
  d$lon <- stats::runif(30)[as.integer(d$unit)]
  d$lat <- stats::runif(30)[as.integer(d$unit)]
  d$y <- stats::rnorm(nrow(d))
  d
}

second_fit <- function(formula, ...) {
  suppressWarnings(suppressMessages(gllvmTMB(
    formula, data = second_data(), trait = "trait", unit = "unit", ...
  )))
}

test_that("two latent() terms on one grouping stop with an error", {
  terms <- list(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) + latent(0 + trait | unit, d = 2),
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) +
      latent(0 + trait | unit, d = 1, unique = FALSE),
    y ~ 0 + trait + latent(1 | unit, d = 1) + latent(0 + trait | unit, d = 1),
    y ~ 0 + trait + latent(0 + trait | obs, d = 1) + latent(0 + trait | obs, d = 2)
  )
  for (term in terms) {
    expect_error(
      second_fit(term, unit_obs = "obs"),
      class = "gllvmTMB_repeated_latent", info = deparse1(term)
    )
  }
  expect_error(second_fit(terms[[1]]), "d = K", fixed = TRUE)
})

test_that("two spatial_latent() terms stop with an error", {
  skip_if_not_installed("fmesher")
  mesh <- make_mesh(second_data(), c("lon", "lat"), cutoff = 0.05)
  expect_error(
    second_fit(
      y ~ 0 + trait + spatial_latent(0 + trait | coords, d = 1) +
        spatial_latent(0 + trait | coords, d = 2),
      mesh = mesh
    ),
    class = "gllvmTMB_repeated_latent"
  )
})

test_that("one latent() term on each grouping still fits", {
  skip_on_cran()
  fit <- second_fit(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) + latent(0 + trait | obs, d = 1),
    unit_obs = "obs"
  )
  expect_equal(sum(names(fit$opt$par) == "theta_rr_B"), 3)
  expect_equal(sum(names(fit$opt$par) == "theta_rr_W"), 3)
})

test_that("one spatial_latent() term with its trait variances still fits", {
  skip_on_cran()
  skip_if_not_installed("fmesher")
  mesh <- make_mesh(second_data(), c("lon", "lat"), cutoff = 0.05)
  fit <- second_fit(
    y ~ 0 + trait + spatial_latent(0 + trait | coords, d = 1, unique = TRUE),
    mesh = mesh
  )
  expect_equal(sum(names(fit$opt$par) == "theta_rr_spde_lv"), 3)
})
