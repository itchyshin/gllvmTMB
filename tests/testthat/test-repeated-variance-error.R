## A variance term written twice on one grouping. Only the first indep() was
## read, so its order decided whether trait variances were separate or shared.
## (1 | g) was entered twice, which left only the sum of two variances determined.

repeat_data <- function() {
  set.seed(1)
  d <- expand.grid(trait = factor(1:3), unit = factor(1:30), rep = 1:2)
  d$obs <- factor(paste(d$unit, d$rep))
  d$site <- factor(as.integer(d$unit) %% 10)
  d$year <- factor(as.integer(d$unit) %% 7)
  d$lon <- stats::runif(30)[as.integer(d$unit)]
  d$lat <- stats::runif(30)[as.integer(d$unit)]
  d$y <- stats::rnorm(nrow(d))
  d
}

repeat_fit <- function(terms, ...) {
  suppressWarnings(suppressMessages(gllvmTMB(
    stats::as.formula(paste("y ~ 0 + trait +", terms)),
    data = repeat_data(), trait = "trait", unit = "unit", unit_obs = "obs",
    cluster = "site", cluster2 = "year", ...
  )))
}

test_that("a repeated variance term stops with an error on every grouping", {
  terms <- c(
    "indep(0 + trait | unit, common = TRUE) + indep(0 + trait | unit)",
    "indep(0 + trait | unit) + indep(0 + trait | unit)",
    "indep(0 + trait | obs) + indep(0 + trait | obs, common = TRUE)",
    "indep(0 + trait | site, common = TRUE) + indep(0 + trait | site)",
    "indep(0 + trait | year) + indep(0 + trait | year)",
    "scalar(0 + trait | unit) + indep(0 + trait | unit)",
    "dep(0 + trait | unit) + dep(0 + trait | unit)",
    "(1 | site) + (1 | site)"
  )
  for (term in terms) {
    expect_error(repeat_fit(term), class = "gllvmTMB_repeated_variance", info = term)
  }
  expect_error(repeat_fit(terms[1]), "indep(0 + trait | unit)", fixed = TRUE)
  expect_error(repeat_fit(terms[8]), "(1 | site)", fixed = TRUE)
})

test_that("a repeated spatial variance term stops with an error", {
  skip_if_not_installed("fmesher")
  mesh <- make_mesh(repeat_data(), c("lon", "lat"), cutoff = 0.05)
  terms <- c(
    "spatial_indep(0 + trait | coords, common = TRUE) + spatial_indep(0 + trait | coords)",
    "spatial_dep(0 + trait | coords) + spatial_dep(0 + trait | coords)"
  )
  for (term in terms) {
    expect_error(
      repeat_fit(term, mesh = mesh), class = "gllvmTMB_repeated_variance", info = term
    )
  }
})

test_that("different terms on one grouping and one term per grouping still fit", {
  skip_on_cran()
  count <- function(terms) length(repeat_fit(terms)$opt$par)
  ## Three means and one residual SD, plus the terms named here.
  expect_equal(count("latent(0 + trait | unit, d = 1) + unique(0 + trait | unit)"), 4 + 6)
  expect_equal(count("indep(0 + trait | unit) + indep(0 + trait | site)"), 4 + 6)
  expect_equal(count("(1 | site) + (1 | year)"), 4 + 2)
  expect_equal(count("(1 | unit) + indep(0 + trait | unit)"), 4 + 4)
})
