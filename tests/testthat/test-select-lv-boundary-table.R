## Boundary table for named-source rank selection (shared with the Julia guide).
## Each block pins one row of the table in the rank-selection article: the
## refusal text a user sees, the "no winner" answer for a crossed design the
## selector cannot fit, or a combination the selector accepts.

boundary_fixture <- function(family = "gamma") {
  set.seed(4401)
  n <- 20L
  d <- data.frame(g = factor(sprintf("g%02d", seq_len(n))))
  for (j in 1:4) {
    mu <- exp(0.4 + 0.3 * stats::rnorm(n))
    d[[paste0("t", j)]] <- switch(family,
      gamma = stats::rgamma(n, shape = 3, rate = 3 / mu),
      poisson = stats::rpois(n, 4 * mu),
      tweedie = stats::rgamma(n, shape = 3, rate = 3 / mu))
  }
  K <- 0.5^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(levels(d$g), levels(d$g))
  list(data = d, K = K)
}

boundary_call <- function(fixture, family, criterion = "aic", ranks = list(a = 0:1), ...) {
  K_a <- fixture$K
  fo <- traits(t1, t2, t3, t4) ~ 1 +
    kernel_latent(g, K = K_a, name = "a", d = "auto", unique = TRUE)
  select_lv(fo, fixture$data, ranks = ranks, criterion = criterion, family = family,
            unit = "g", cluster = "g", control = gllvmTMBcontrol(se = FALSE), ...)
}

test_that("boundary table: links other than the family default are refused", {
  fx <- boundary_fixture("gamma")
  expect_error(boundary_call(fx, Gamma(link = "inverse")), "cannot score Gamma \\(link inverse\\)")
  fp <- boundary_fixture("poisson")
  expect_error(boundary_call(fp, poisson(link = "identity")), "cannot score poisson \\(link identity\\)")
})

test_that("boundary table: COM-Poisson needs blocked CV", {
  fp <- boundary_fixture("poisson")
  expect_error(boundary_call(fp, COMPoisson(), criterion = "aic"), "requires blocked CV")
})

test_that("boundary table: Tweedie and delta families need the phylogeny plus ordinary pair", {
  ft <- boundary_fixture("tweedie")
  expect_error(boundary_call(ft, tweedie()), "Tweedie rank selection needs")
  expect_error(boundary_call(ft, delta_gamma()), "Delta Gamma rank selection needs")
})

test_that("boundary table: Beta mixed with Gamma is outside the mixed-family list", {
  fx <- boundary_fixture("gamma")
  expect_error(
    boundary_call(fx, list(t1 = Beta(), t2 = Beta(), t3 = Gamma(link = "log"), t4 = Gamma(link = "log"))),
    "Mixed rank selection supports"
  )
})

test_that("boundary table: site_groups is only for crossed kernels", {
  fp <- boundary_fixture("poisson")
  expect_error(
    boundary_call(fp, poisson(), criterion = "bic_sites", site_groups = fp$data$g),
    "site_groups requires crossed kernels"
  )
})

test_that("boundary table: a single named Poisson source scores with the information criteria", {
  skip_on_cran()
  fp <- boundary_fixture("poisson")
  res <- boundary_call(fp, poisson(), criterion = "bic")
  expect_true(isTRUE(res$complete))
  expect_error(boundary_call(fp, poisson(), criterion = "blocked_cv", folds = (seq_len(20) - 1L) %% 4L + 1L),
               "Named-kernel Poisson blocked CV requires exactly two")
})

test_that("boundary table: crossed Gamma returns no winner and says why", {
  skip_on_cran()
  set.seed(4402)
  d <- data.frame(measurement = factor(sprintf("m%02d", 1:20)),
                  left = factor(sprintf("l%d", rep(1:4, 5))),
                  right = factor(sprintf("r%d", rep(1:5, each = 4))))
  for (j in 1:4) d[[paste0("t", j)]] <- stats::rgamma(20, shape = 3, rate = 1)
  K_left <- 0.5^abs(outer(1:4, 1:4, "-")); dimnames(K_left) <- list(levels(d$left), levels(d$left))
  K_right <- 0.5^abs(outer(1:5, 1:5, "-")); dimnames(K_right) <- list(levels(d$right), levels(d$right))
  fo <- traits(t1, t2, t3, t4) ~ 1 +
    kernel_latent(left, K = K_left, name = "left", d = "auto", unique = TRUE) +
    kernel_latent(right, K = K_right, name = "right", d = "auto", unique = TRUE)
  res <- suppressWarnings(suppressMessages(select_lv(
    fo, d, ranks = list(left = 0L, right = 0:1), criterion = "aic", family = Gamma(link = "log"),
    unit = "measurement", control = gllvmTMBcontrol(se = FALSE))))
  expect_false(isTRUE(res$complete))
  expect_match(paste(res$table$message, collapse = " "), "Crossed kernels require")
})
