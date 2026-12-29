## A covariance term for p traits has p(p + 1)/2 distinct entries. More free
## parameters than that cannot be determined by any data.

count_data <- function(p, rows, seed = 1, n = 60) {
  set.seed(seed)
  d <- expand.grid(trait = factor(seq_len(p)), unit = factor(seq_len(n)), rep = seq_len(rows))
  u <- outer(rnorm(p, 1, 0.3), rnorm(n)) + matrix(rnorm(p * n, 0, 0.8), p)
  d$eta <- u[cbind(as.integer(d$trait), as.integer(d$unit))]
  d$y <- d$eta + rnorm(nrow(d), 0, 0.5)
  d$site <- factor((as.integer(d$unit) - 1) %% 20 + 1)
  d
}

count_fit <- function(formula, data, ...) {
  suppressWarnings(suppressMessages(
    gllvmTMB(formula, data = data, trait = "trait", unit = "unit", ...)
  ))
}

count_rows <- function(fit) {
  chk <- suppressWarnings(check_gllvmTMB(fit))
  chk[startsWith(chk$component, "covariance_parameters_"), ]
}

test_that("a latent term with too many parameters is flagged, and one that fits is not", {
  skip_on_cran()
  d <- count_data(p = 4, rows = 2)
  one <- count_rows(count_fit(y ~ 0 + trait + latent(0 + trait | unit, d = 1), d))
  two <- count_rows(count_fit(y ~ 0 + trait + latent(0 + trait | unit, d = 2), d))
  expect_identical(one$component, "covariance_parameters_unit")
  expect_identical(c(one$status, one$value, one$threshold), c("PASS", "8", "<= 10"))
  expect_identical(c(two$status, two$value, two$threshold), c("WARN", "11", "<= 10"))
})

test_that("the residual variance counts only when units are measured once", {
  skip_on_cran()
  once <- count_rows(count_fit(y ~ 0 + trait + dep(0 + trait | unit), count_data(3, 1)))
  twice <- count_rows(count_fit(y ~ 0 + trait + dep(0 + trait | unit), count_data(3, 2)))
  expect_identical(c(once$status, once$value), c("WARN", "7"))
  expect_match(once$message, "residual variance")
  expect_identical(c(twice$status, twice$value), c("PASS", "6"))
})

test_that("a second covariance term does not count against the first", {
  skip_on_cran()
  fit <- count_fit(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) + indep(0 + trait | site),
    count_data(4, 2), cluster = "site"
  )
  ## 13 covariance parameters in all, more than the 10 entries of one term.
  expect_gt(sum(names(fit$opt$par) != "b_fix"), 10)
  expect_identical(count_rows(fit)$status, "PASS")
})

test_that("counts are flagged for non-Gaussian and phylogenetic terms", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- count_data(4, 2)
  d$count <- rpois(nrow(d), exp(0.5 + 0.5 * d$eta))
  pois <- count_rows(count_fit(
    count ~ 0 + trait + latent(0 + trait | unit, d = 2), d, family = poisson()
  ))
  expect_identical(c(pois$status, pois$value), c("WARN", "11"))
  tree <- ape::rcoal(60)
  levels(d$unit) <- tree$tip.label
  A <- ape::vcv(tree, corr = TRUE)
  phylo <- function(k) {
    count_rows(count_fit(
      y ~ 0 + trait + phylo_latent(unit, d = k, vcv = A, unique = TRUE), d,
      cluster = "unit"
    ))
  }
  expect_identical(phylo(1)[, c("component", "status")]$status, "PASS")
  expect_identical(phylo(2)$component, "covariance_parameters_phylo")
  expect_identical(phylo(2)$status, "WARN")
})

test_that("terms whose loadings also enter the mean are not counted", {
  fit <- list(
    opt = list(par = c(theta_rr_B = 0, theta_rr_B = 0, theta_diag_B = 0, theta_diag_B = 0)),
    tmb_data = list(
      n_traits = 2L, family_id_vec = c(1L, 1L), trait_id = 0:1, site_id = c(0L, 0L)
    ),
    use = list(lv_B = FALSE)
  )
  counts <- gllvmTMB:::.gllvmTMB_covariance_counts
  expect_identical(counts(fit)[[1]]$parameters, 4L)
  expect_identical(counts(fit)[[1]]$limit, 3)
  fit$use$lv_B <- TRUE
  expect_length(counts(fit), 0L)
})

test_that("unequal weights keep the residual variance separate", {
  one_row <- list(
    tmb_data = list(family_id_vec = c(0L, 0L), trait_id = 0:1, site_id = c(0L, 0L),
                    weights_i = c(1, 1)),
    use = list(equalto = FALSE)
  )
  separate <- gllvmTMB:::.gllvmTMB_residual_in_unit_term
  expect_true(separate(one_row))
  one_row$tmb_data$weights_i <- c(1, 2)
  expect_false(separate(one_row))
})
