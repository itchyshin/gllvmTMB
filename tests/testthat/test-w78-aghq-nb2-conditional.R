# #1739. A small, deterministic fit record with explicit NB2 sizes. The
# independent Julia reference uses shifted likelihoods, not R's moment sums.
.w78_nb2 <- function(rank = 1L, site = 1L) {
  L <- cbind(c(.8, -.5, .3, .65, -.75), c(0, .6, -.4, .45, -.25))
  beta <- c(.3, 1.1, -.5, .7, -.2)
  y <- list(c(0, 6, 2), c(8, NA, 0), c(0, 0, 0))[[site]]
  data <- list(
    y = c(y, NA, NA), is_y_observed = c(1L, as.integer(site != 2), 1L, 0L, 0L),
    site_id = rep(0L, 5), trait_id = 0:4, family_id_vec = rep(5L, 5),
    link_id_vec = rep(0L, 5), weights_i = rep(1, 5), X_fix = diag(5),
    offset_vec = c(.2, -.5, .1, -.25, .4)
  )
  structure(list(
    n_sites = 1L, n_traits = 5L, d_B = rank, use = list(rr_B = TRUE),
    aghq = list(used = TRUE, converged = TRUE, route = "template", k = 5L),
    opt = list(convergence = 0L, par = stats::setNames(beta, rep("b_fix", 5))),
    report = list(Lambda_B = L[, seq_len(rank), drop = FALSE],
                  phi_nbinom2 = c(1.3, 4, .6, 2.5, .4)),
    tmb_data = data
  ), class = c("gllvmTMB_multi", "gllvmTMB"))
}

test_that("NB2 scores and joint predictions match Julia likelihood tilts", {
  ref <- read.csv(test_path("fixtures", "gllvmjl-parity", "w78-aghq-nb2.csv"))
  expect_equal(nrow(ref), 102L)
  for (d in 1:2) for (s in 1:3) {
    fit <- .w78_nb2(d, s)
    x <- .aghq_nb2_conditional(fit, rows = 4:5)[[1]]
    block <- ref[ref$rank == d & ref$site == s, ]
    for (key in unique(block$quantity)) {
      vals <- block[block$quantity == key, ]
      expect_equal(vals$index, seq_along(x[[key]]))
      expect_lt(max(abs(as.vector(x[[key]]) - vals$value)), 1e-8)
    }
    expect_lt(x$count_cov[1, 2], 0)
    expect_equal(x$count_cov - x$rate_cov, diag(x$sampling_var))
    expect_equal(x$sampling_var, x$rate_mean +
      (x$rate_mean^2 + diag(x$rate_cov)) / fit$report$phi_nbinom2[4:5])
    expect_true(all(x$sampling_var > x$rate_mean + x$rate_mean^2 /
                      fit$report$phi_nbinom2[4:5]))
  }
})

# Adaptive one-dimensional integration of R's normalised NB2 density. This
# route uses neither the fitted mode nor the quadrature or score equations.
.w78_integral <- function(fit, rows, poisson = FALSE) {
  data <- fit$tmb_data
  use <- which(data$site_id == data$site_id[rows[1]] &
               data$is_y_observed == 1L & data$weights_i > 0)
  trait <- data$trait_id + 1L
  beta <- fit$opt$par[names(fit$opt$par) == "b_fix"]
  eta <- as.vector(data$X_fix %*% beta) + data$offset_vec
  L <- fit$report$Lambda_B[trait, 1]
  size <- fit$report$phi_nbinom2[trait]
  rate <- function(i, z) exp(eta[i] + L[i] * z)
  density <- function(z) {
    logp <- dnorm(z, log = TRUE)
    for (i in use) {
      ll <- if (poisson) dpois(data$y[i], rate(i, z), log = TRUE) else
        dnbinom(data$y[i], mu = rate(i, z), size = size[i], log = TRUE)
      logp <- logp + data$weights_i[i] * ll
    }
    exp(logp)
  }
  integral <- function(f) {
    integrate(function(z) density(z) * f(z), -14, 14, rel.tol = 1e-11,
              abs.tol = 1e-16, subdivisions = 500L)$value
  }
  Z <- integral(function(z) 1)
  E <- function(f) integral(f) / Z
  a <- E(identity)
  m <- vapply(rows, function(i) E(function(z) rate(i, z)), numeric(1))
  score_rate <- vapply(rows, function(i) {
    E(function(z) (z - a) * rate(i, z))
  }, numeric(1))
  V <- matrix(0, length(m), length(m))
  for (i in seq_along(m)) for (j in seq_along(m)) {
    V[i, j] <- E(function(z) {
      (rate(rows[i], z) - m[i]) * (rate(rows[j], z) - m[j])
    })
  }
  sampling <- if (poisson) m else vapply(rows, function(i) {
    E(function(z) rate(i, z) * (1 + rate(i, z) / size[i]))
  }, numeric(1))
  list(score_mean = a, score_cov = matrix(E(function(z) (z - a)^2)),
       rate_mean = m, score_rate_cov = matrix(score_rate, 1L), rate_cov = V,
       sampling_var = sampling, count_cov = V + diag(sampling, nrow = length(m)))
}

test_that("weighted scores and predictions use only observed counts", {
  f <- .w78_nb2()
  f$tmb_data$weights_i <- c(.25, 2, 0, 1, 1)
  f$tmb_data$y[3:5] <- c(NA, 1e20, -1)
  f$tmb_data$offset_vec[3] <- NA
  x <- .aghq_nb2_conditional(f)[[1]]
  ref <- .w78_integral(f, 4:5)
  expect_equal(x[names(ref)], ref, tolerance = 1e-9)
  f$tmb_data$weights_i[1:3] <- c(1, 1, 0)
  f$report$phi_nbinom2[] <- 1e12
  limit <- .w78_integral(f, 4:5, poisson = TRUE)
  expect_equal(.aghq_nb2_conditional(f)[[1]][names(limit)], limit, tolerance = 1e-8)
})

test_that("fully masked sites give the exact joint lognormal moments", {
  for (d in 1:2) {
    f <- .w78_nb2(d)
    f$tmb_data$is_y_observed[] <- 0L
    f$tmb_data$y[] <- NA
    r <- c(5L, 3L, 1L)
    x <- .aghq_nb2_conditional(f, r)[[1]]
    L <- f$report$Lambda_B[r, , drop = FALSE]
    m <- exp(c(.2, -.4, .5) + rowSums(L^2) / 2)
    expect_identical(x$nodes, 0L)
    expect_equal(x$score_mean, numeric(d))
    expect_equal(x$score_cov, diag(d))
    expect_equal(x$rate_mean, m)
    expect_equal(x$score_rate_cov, t(L * m))
    expect_equal(x$rate_cov, outer(m, m) * (exp(tcrossprod(L)) - 1))
    expect_equal(x$sampling_var, m + m^2 * exp(rowSums(L^2)) / c(.4, .6, 1.3))
    expect_identical(x$rows, r)
    f$tmb_data$is_y_observed[c(2, 4)] <- 1L
    f$tmb_data$weights_i[c(2, 4)] <- 0
    expect_identical(.aghq_nb2_conditional(f, r)[[1]], x)
  }
})

test_that("offsets rescale rates, while hidden rows cannot change the posterior", {
  f <- .w78_nb2(2L, 2L)
  x <- .aghq_nb2_conditional(f, 4:5)[[1]]
  f$tmb_data$offset_vec[2] <- NA
  f$tmb_data$X_fix[2, ] <- NA
  f$tmb_data$y[c(2, 4, 5)] <- c(-1, Inf, 33)
  expect_identical(.aghq_nb2_conditional(f, 4:5)[[1]], x)
  f$tmb_data$offset_vec[4:5] <- f$tmb_data$offset_vec[4:5] + log(c(3, .1))
  y <- .aghq_nb2_conditional(f, 5:4)[[1]]
  expect_identical(y$score_mean, x$score_mean)
  expect_identical(y$score_cov, x$score_cov)
  expect_equal(y$rate_mean, rev(x$rate_mean * c(3, .1)))
  expect_equal(y$rate_cov, (x$rate_cov * tcrossprod(c(3, .1)))[2:1, 2:1])
  expect_equal(y$score_rate_cov, (x$score_rate_cov %*% diag(c(3, .1)))[, 2:1])
  expect_true(all(eigen(y$count_cov, symmetric = TRUE)$values > 0))
})

test_that("rotating the axes preserves joint predictions and rotates score moments", {
  f <- .w78_nb2(2L)
  x <- .aghq_nb2_conditional(f)[[1]]
  Q <- matrix(c(.6, .8, -.8, .6), 2L)
  f$report$Lambda_B <- f$report$Lambda_B %*% Q
  y <- .aghq_nb2_conditional(f)[[1]]
  expect_equal(y$rate_mean, x$rate_mean, tolerance = 1e-9)
  expect_equal(y$count_cov, x$count_cov, tolerance = 1e-9)
  expect_equal(y$score_mean, as.vector(crossprod(Q, x$score_mean)), tolerance = 1e-9)
  expect_equal(y$score_cov, crossprod(Q, x$score_cov %*% Q), tolerance = 1e-9)
  expect_equal(y$score_rate_cov, crossprod(Q, x$score_rate_cov), tolerance = 1e-9)
})

test_that("tiny loadings retain variation and extreme inputs fail safely", {
  f <- .w78_nb2()
  f$report$Lambda_B[4:5, ] <- c(0, 1e-11)
  x <- .aghq_nb2_conditional(f)[[1]]
  expect_equal(x$rate_cov[1, ], c(0, 0))
  expect_equal(x$rate_cov[2, 2] / (1e-11 * x$rate_mean[2])^2,
               x$score_cov[1, 1], tolerance = 1e-9)
  f$tmb_data$offset_vec[1] <- 1000
  expect_true(all(is.finite(.aghq_nb2_conditional(f)[[1]]$count_cov)))
  f$tmb_data$offset_vec[4] <- 1000
  expect_error(.aghq_nb2_conditional(f), "numerical range")
  f <- .w78_nb2()
  f$report$Lambda_B[4, 1] <- 17
  expect_error(.aghq_nb2_conditional(f), "did not stabilise")
})

test_that("the diagnostic refuses unsupported fits and corrupted saved inputs", {
  f <- .w78_nb2()
  for (r in list(1, 0, 6, 4.5, c(4, 4), NA_real_, Inf, TRUE, integer())) {
    expect_error(.aghq_nb2_conditional(f, r), "distinct missing")
  }
  bad <- function(expr, message) {
    z <- f
    eval(substitute(expr))
    expect_error(.aghq_nb2_conditional(z), message)
  }
  bad(z$aghq$used <- FALSE, "converged")
  bad(z$aghq$converged <- FALSE, "converged")
  bad(z$opt$convergence <- 1L, "converged")
  bad(z$convergence_status <- "not_converged", "converged")
  bad(z$fit_health$convergence_status <- "degenerate", "converged")
  bad(z$use$diag_B <- TRUE, "shared axes")
  bad(z$tmb_data$family_id_vec[2] <- 2L, "log-link")
  bad(z$tmb_data$link_id_vec[2] <- 1L, "log-link")
  bad(z$tmb_data$trait_id[3] <- 5L, "row data")
  bad(z$tmb_data$site_id[3] <- -1L, "row data")
  bad(z$tmb_data$is_y_observed[1] <- NA, "row data")
  bad(z$tmb_data$weights_i[1] <- -1, "weights")
  bad(z$tmb_data$offset_vec <- NULL, "row data")
  bad(z$opt$par <- z$opt$par[-1], "row data")
  bad(z$report$phi_nbinom2[1] <- 0, "row data")
  bad(z$tmb_data$y[2] <- 2.1, "observed nonnegative counts")
  bad(z$tmb_data$offset_vec[5] <- NA, "finite predictors")
})

test_that("conditional moments retain a dispersion boundary on a converged fit", {
  f <- .w78_nb2()
  f$report$phi_nbinom2[5] <- 5e6
  f$convergence_status <- "boundary"
  f$fit_health <- list(convergence_status = "boundary",
                       boundary_params = data.frame(name = "phi_nbinom2_e",
                                                    kind = "dispersion"))
  blocks <- .aghq_nb2_conditional(f)
  expect_identical(attr(blocks, "convergence_status"), "boundary")
  expect_identical(attr(blocks, "boundary_params"), f$fit_health$boundary_params)
  ref <- .w78_integral(f, 4:5)
  expect_equal(blocks[[1]][names(ref)], ref, tolerance = 1e-9)
})

test_that("a saved NB2 AGHQ fit keeps offsets, slopes and within-site covariance", {
  set.seed(42)
  n <- 70L
  site <- factor(rep(seq_len(n), each = 5))
  trait <- factor(rep(letters[1:5], n))
  x <- rep(seq(-1, 1, length.out = n), each = 5)
  off <- rep(c(.1, -.2, .15, 0, -.3), n) + .2 * x
  eta <- off + rep(c(2.4, 2, 2.3, 1.7, 1.6), n) + .4 * x +
    rep(rnorm(n), each = 5) * c(.9, -.7, .55, .42, -.6)
  y <- rnbinom(length(eta), size = c(2, 2.5, 1.8, 2.2, 2.8), mu = exp(eta))
  y[c(2, 4, 7, 13:15)] <- NA
  fit <- gllvmTMB(
    y ~ 0 + trait + x + offset(off) + latent(0 + trait | site, d = 1, unique = FALSE),
    data = data.frame(site, trait, x, off, y), trait = "trait", unit = "site",
    family = nbinom2(), missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(aghq = 5L, loading_ridge = 1, se = FALSE,
                               aghq_multistart = FALSE, n_init = 1L, svd_start = FALSE)
  )
  expect_true(fit$aghq$used)
  expect_true(fit$aghq$converged)
  expect_true(fit$aghq$penalised)
  expect_equal(fit$tmb_data$offset_vec, off)
  result <- .aghq_nb2_conditional(fit)
  expect_identical(attr(result, "convergence_status"), fit$convergence_status)
  expect_named(result, c("1", "2", "3"))
  expect_equal(unname(unlist(lapply(result, "[[", "rows"))), which(is.na(y)))
  for (block in result) {
    ref <- .w78_integral(fit, block$rows)
    expect_equal(block[names(ref)], ref, tolerance = 1e-8)
  }
  saved <- unserialize(serialize(fit, NULL))
  saved$tmb_obj <- saved$aghq$z_B_mode <- saved$report$eta <- NULL
  expect_identical(.aghq_nb2_conditional(saved), result)
  # This internal check does not calibrate or enable the public interval API.
  expect_error(predict_missing(fit, se = TRUE),
               class = "gllvmTMB_aghq_missing_se_unsupported")
})
