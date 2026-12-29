## There is no trait-covariance slot on the `cluster` grouping. `latent()` and
## `dep()` terms there used to lose their loadings, or vanish, without a message.

cluster_data <- function() {
  set.seed(1)
  d <- expand.grid(trait = factor(1:3), unit = factor(1:30), rep = 1:2)
  d$site <- factor((as.integer(d$unit) - 1) %% 10 + 1)
  d$species <- d$site
  d$w <- rnorm(nrow(d))
  d$y <- rnorm(nrow(d))
  d
}

cluster_fit <- function(formula, ..., cluster = "site") {
  suppressWarnings(suppressMessages(gllvmTMB(
    formula, data = cluster_data(), trait = "trait", unit = "unit",
    cluster = cluster, ...
  )))
}

test_that("latent() and dep() on the cluster grouping stop with an error", {
  terms <- list(
    y ~ 0 + trait + latent(0 + trait | site, d = 1),
    y ~ 0 + trait + latent(1 | site, d = 1),
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    y ~ 0 + trait + dep(0 + trait | site),
    y ~ 0 + trait + trait:w + latent(1 + w | site, d = 1),
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) + dep(0 + trait | site)
  )
  for (term in terms) {
    expect_error(cluster_fit(term), class = "gllvmTMB_cluster_covariance", info = deparse1(term))
  }
})

test_that("the error names the grouping and a model that fits", {
  term <- y ~ 0 + trait + latent(0 + trait | site, d = 1)
  expect_error(cluster_fit(term), "indep(0 + trait | site)", fixed = TRUE)
  expect_error(cluster_fit(term), "unit = \"site\"", fixed = TRUE)
})

test_that("the default cluster name is covered too", {
  expect_error(
    cluster_fit(y ~ 0 + trait + latent(0 + trait | species, d = 1), cluster = NULL),
    class = "gllvmTMB_cluster_covariance"
  )
})

test_that("terms that have a slot still fit", {
  skip_on_cran()
  loadings <- function(fit) sum(names(fit$opt$par) == "theta_rr_B")
  expect_equal(loadings(cluster_fit(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) + indep(0 + trait | site)
  )), 3)
  expect_equal(loadings(cluster_fit(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1), cluster = "unit"
  )), 3)
})
