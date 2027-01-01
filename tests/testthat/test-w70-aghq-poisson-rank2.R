# Fixed point shared with gen-w70-aghq-poisson-rank2.jl. Its likelihood
# ratios use shifted priors and re-adapted nodes for each moment.
.w70_poisson_fit <- function() {
  y <- c(2, 0, 99, 4, 99)
  seen <- c(TRUE, TRUE, FALSE, TRUE, FALSE)
  base <- c(.3, -.4, .55, .1, -.2) + c(.1, -.25, .35, .15, -.4)
  L <- rbind(c(.8, 0), c(-.4, .65), c(.9, -.55), c(.25, .45), c(-.7, .6))
  nll <- function(z) {
    eta <- base[seen] + drop(L[seen, ] %*% z)
    sum(z^2) / 2 + sum(exp(eta) - y[seen] * eta)
  }
  mode <- stats::nlm(nll, c(0, 0), gradtol = 1e-10)$estimate
  structure(list(
    n_sites = 1L, n_traits = 5L, d_B = 2L, use = list(rr_B = TRUE),
    opt = list(convergence = 0L),
    aghq = list(used = TRUE, converged = TRUE, route = "template", blocks = "z_B",
                z_B_mode = matrix(mode, 2L), report_eta_includes_z_B = FALSE),
    tmb_data = list(y = y, is_y_observed = as.integer(seen), weights_i = rep(1, 5),
                    family_id_vec = rep(2L, 5), link_id_vec = rep(0L, 5),
                    site_id = rep(0L, 5), trait_id = 0:4),
    report = list(eta = base, Lambda_B = L)
  ), class = "gllvmTMB_multi")
}

test_that("two-axis Poisson score and rate moments agree with Julia likelihood tilts", {
  fit <- .w70_poisson_fit()
  s <- .aghq_poisson_rank2_prediction(fit)[[1]]
  expect_identical(s$model_row, c(3L, 5L))
  expect_equal(s$log_likelihood, -5.503230509190068, tolerance = 1e-10)
  expect_equal(s$score_mean, c(.4614133032004123, .483644855532502), tolerance = 1e-9)
  expect_equal(s$score_cov, matrix(c(.3720572404, -.00645029304,
                                     -.00645029304, .6028583397), 2), tolerance = 2e-8)
  expect_equal(s$rate_mean, c(3.6398681048933166, .649291044251337), tolerance = 1e-9)
  expect_equal(s$rate_cov, matrix(c(8.052487676486015, -.8344899734882356,
                                    -.8344899734882356, .203939327592777), 2),
               tolerance = 1e-9)
  expect_equal(s$score_rate_cov, matrix(c(1.1674228509631777, -1.285027425282593,
                                          -.17721987903254727, .2263480231124044), 2),
               tolerance = 1e-9)
  expect_equal(s$count_cov, s$rate_cov + diag(s$rate_mean))
  expect_gt(max(abs(s$score_mean - fit$aghq$z_B_mode)), .01)
  joint <- rbind(cbind(s$score_cov, s$score_rate_cov),
                 cbind(t(s$score_rate_cov), s$rate_cov))
  expect_gt(min(eigen(joint, symmetric = TRUE, only.values = TRUE)$values), 0)
})

test_that("link residuals use observed cells while prediction keeps missing offsets", {
  set.seed(124)
  dat <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-k3-poisson.csv"))[1:240, ]
  dat$site <- factor(dat$site)
  dat$trait <- factor(dat$trait)
  dat$off <- rep(c(.1, -.12, .09, .2, -.25, .1), 40)
  dat$y[c(1, 4, 11, 13:18)] <- NA_real_
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + offset(off) + latent(0 + trait | site, d = 2, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = poisson(),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE, aghq = 5L, loading_ridge = 1,
      aghq_n_adapt = 30L, n_init = 1L, aghq_multistart = FALSE)
  ))
  expect_true(isTRUE(fit$aghq$used) && isTRUE(fit$aghq$converged))
  expected <- vapply(levels(dat$trait), function(t) {
    i <- dat$trait == t & !is.na(dat$y)
    log1p(1 / mean(exp(fit$report$eta[i])))
  }, numeric(1))
  expect_equal(link_residual_per_trait(fit), expected)
  total <- function(f) suppressMessages(extract_Sigma(f, "unit", part = "total")$Sigma)
  expect_equal(unname(total(fit)), tcrossprod(fit$report$Lambda_B) + diag(expected))
  pred <- .aghq_poisson_rank2_prediction(fit)
  expect_identical(names(pred), c("1", "2", "3"))
  expect_identical(unlist(lapply(pred, "[[", "model_row"), use.names = FALSE),
                   predict_missing(fit, type = "link")$model_row)
  expect_identical(dim(pred[["2"]]$count_cov), c(1L, 1L))
  expect_equal(pred[["3"]]$score_cov, diag(2))
  expect_equal(pred[["3"]]$rate_mean, exp(unname(coef(fit)) + dat$off[13:18] +
    rowSums(fit$report$Lambda_B^2) / 2))
  expect_error(predict_missing(fit, se = TRUE), class = "gllvmTMB_aghq_missing_se_unsupported")

  # Double exposure only for the first masked cell in the retained report.
  changed <- fit
  changed$report$eta[1] <- changed$report$eta[1] + log(2)
  expect_equal(total(changed), total(fit))
  again <- .aghq_poisson_rank2_prediction(changed)
  expect_equal(again[-1], pred[-1])
  a <- pred[[1]]
  b <- again[[1]]
  expect_equal(b$score_mean, a$score_mean)
  expect_equal(b$score_cov, a$score_cov)
  expect_equal(b$log_likelihood, a$log_likelihood)
  expect_equal(b$rate_mean, c(2, 1) * a$rate_mean)
  expect_equal(b$rate_cov, tcrossprod(c(2, 1)) * a$rate_cov)
  expect_equal(b$count_cov[1, 1], 4 * a$rate_cov[1, 1] + 2 * a$rate_mean[1])
})

test_that("masked fitted means match Julia and leave constant residuals alone", {
  # The last trait is entirely missing. Julia returns NaN for it.
  f <- list(
    data = data.frame(trait = factor(rep(letters[1:3], 3))),
    trait_col = "trait",
    tmb_data = list(family_id_vec = rep(2L, 9), link_id_vec = rep(0L, 9),
                    trait_id = rep(0:2, 3), is_y_observed = c(1,0,0, 0,1,0, 1,0,0)),
    report = list(eta = log(c(2,1e5,1, 1e6,2,2, 4,1e7,3)))
  )
  expect_warning(x <- link_residual_per_trait(f), "unavailable for trait.*c")
  expect_equal(x, c(a = .2876820724517809, b = .4054651081081644, c = NA_real_))
  f$tmb_data$family_id_vec[c(3, 6, 9)] <- 1L
  expect_equal(link_residual_per_trait(f), c(a = log1p(1/3), b = log1p(1/2), c = pi^2/3))
  for (mask in list(c(1, 0), rep(NA, 9), rep(2L, 9), matrix(TRUE, 3, 3), rep("1", 9))) {
    f$tmb_data$is_y_observed <- mask
    expect_error(link_residual_per_trait(f), class = "gllvmTMB_link_residual_bad_mask")
  }
})

test_that("all mean-dependent link residuals agree for included and dropped cells", {
  # Compare a masked outlier with a pre-mask fit that never had that row.
  ids <- c(2L, 6L, 7L, 8L, 10L, 15L, 17L, 21L)
  make_fit <- function(eta, observed = NULL) {
    n <- length(eta)
    list(data = data.frame(trait = factor(rep(letters[seq_along(ids)], n))),
         trait_col = "trait",
         tmb_data = list(family_id_vec = rep(ids, n), link_id_vec = rep(0L, n * length(ids)),
                         trait_id = rep(seq_along(ids) - 1L, n),
                         is_y_observed = rep(observed, each = length(ids))),
         report = list(eta = rep(eta, each = length(ids)), p_tweedie = 1.5))
  }
  expected <- link_residual_per_trait(make_fit(c(-1, .2)))
  masked <- make_fit(c(-1, 700, .2), c(TRUE, FALSE, TRUE))
  expect_equal(link_residual_per_trait(masked), expected)
  masked$tmb_data$is_y_observed <- NULL
  expect_true(all(link_residual_per_trait(masked) != expected))
})

test_that("conditional scores and rate covariances are equivariant to row and axis order", {
  fit <- .w70_poisson_fit()
  orig <- .aghq_poisson_rank2_prediction(fit)[[1]]
  # A synchronized report and a tape report must include the mode exactly once.
  fit$report$eta <- .aghq_conditional_training_eta(fit)
  fit$aghq$report_eta_includes_z_B <- TRUE
  expect_equal(.aghq_poisson_rank2_prediction(fit)[[1]], orig)
  p <- c(5, 2, 4, 3, 1)
  Q <- rbind(c(.6, -.8), c(.8, .6))
  fit$tmb_data <- lapply(fit$tmb_data, function(x) x[p])
  fit$tmb_data$y[c(1, 4)] <- c(NA, Inf)
  fit$report$eta <- fit$report$eta[p]
  fit$report$Lambda_B <- fit$report$Lambda_B %*% Q
  fit$aghq$z_B_mode <- crossprod(Q, fit$aghq$z_B_mode)
  got <- .aghq_poisson_rank2_prediction(fit)[[1]]
  expect_identical(got$model_row, c(1L, 4L))
  expect_equal(got$log_likelihood, orig$log_likelihood)
  expect_equal(got$rate_mean, rev(orig$rate_mean))
  expect_equal(got$rate_cov, orig$rate_cov[2:1, 2:1])
  expect_equal(got$score_mean, drop(crossprod(Q, orig$score_mean)))
  expect_equal(got$score_cov, crossprod(Q, orig$score_cov %*% Q))
  expect_equal(got$score_rate_cov, crossprod(Q, orig$score_rate_cov[, 2:1]))
})

test_that("an unobserved axis retains its Gaussian prior and lognormal covariance", {
  # Only axis one enters the likelihood. Direct integration checks its
  # non-Gaussian score posterior independently of either quadrature grid.
  grids <- lapply(c(31, 41), function(k) .aghq_grid(2, k))
  B <- cbind(0, c(.7, -.4, 0, 1e-16))
  b <- c(.2, -.3, .1, log(1e16))
  s <- .aghq_poisson_rank2_site(1, 0, matrix(c(.8, 0), 1), b, B, c(0, 0), grids, 1)
  integral <- function(power) stats::integrate(function(z) {
    z^power * stats::dnorm(z) * stats::dpois(1, exp(.8 * z))
  }, -12, 12, rel.tol = 1e-12)$value
  first <- integral(1) / integral(0)
  expect_equal(s$log_likelihood, log(integral(0)), tolerance = 1e-10)
  expect_equal(s$score_mean, c(first, 0), tolerance = 1e-9)
  expect_equal(s$score_cov, diag(c(integral(2) / integral(0) - first^2, 1)),
               tolerance = 1e-9)
  mu <- exp(b + rowSums(B^2) / 2)
  expect_equal(s$rate_mean, mu)
  expect_equal(s$rate_cov, tcrossprod(mu) * expm1(tcrossprod(B)), tolerance = 1e-9)
  expect_equal(s$score_rate_cov, t(B * mu), tolerance = 1e-9)
  expect_equal(s$rate_cov[4, 4], 1, tolerance = 1e-9)
  expect_identical(s$rate_cov[3, ], numeric(4))
  expect_equal(s$count_cov[3, 3], exp(.1))
})

test_that("fully masked sites use exact prior moments even for long tails", {
  fit <- .w70_poisson_fit()
  fit$tmb_data$is_y_observed[] <- 0L
  fit$aghq$z_B_mode[] <- 0
  fit$report$Lambda_B[1, 1] <- 4
  L <- fit$report$Lambda_B
  mu <- exp(fit$report$eta + rowSums(L^2) / 2)
  s <- .aghq_poisson_rank2_prediction(fit, 3L)[[1]]
  expect_equal(s$log_likelihood, 0)
  expect_equal(s$score_cov, diag(2))
  expect_equal(s$rate_mean, mu)
  expect_equal(s$rate_cov, tcrossprod(mu) * expm1(tcrossprod(L)))
  expect_equal(s$score_rate_cov, t(L * mu))
  expect_lt(s$rate_cov[1, 2], 0)
})

test_that("unreliable Poisson uncertainty is refused before returning moments", {
  fit <- .w70_poisson_fit()
  bad <- "gllvmTMB_aghq_poisson_rank2_unreliable"
  expect_error(.aghq_poisson_rank2_prediction(fit, 3L), class = bad)
  for (k in list(1L, 3.5, 1e5, TRUE, NA, c(11, 21))) {
    expect_error(.aghq_poisson_rank2_prediction(fit, k), "nodes per axis")
  }
  for (value in list(-1, .2, Inf, NA, 2^54)) {
    f <- fit
    f$tmb_data$y[1] <- value
    expect_error(.aghq_poisson_rank2_prediction(f), class = "gllvmTMB_aghq_poisson_rank2_data")
  }
  for (field in c("weights_i", "family_id_vec", "trait_id", "site_id", "is_y_observed", "link_id_vec")) {
    f <- fit
    f$tmb_data[[field]][1] <- 9L
    expect_error(.aghq_poisson_rank2_prediction(f), class = "gllvmTMB_aghq_poisson_rank2_data")
  }
  for (field in c("used", "converged", "route", "blocks")) {
    f <- fit
    f$aghq[[field]] <- FALSE
    expect_error(.aghq_poisson_rank2_prediction(f), class = "gllvmTMB_aghq_poisson_rank2_unsupported")
  }
  f <- fit
  f$report$eta[3] <- 500
  expect_error(.aghq_poisson_rank2_prediction(f), class = bad)
  f <- fit
  f$report$Lambda_B[3, ] <- 1e308
  expect_error(.aghq_poisson_rank2_prediction(f), "Check offsets", class = bad)
  f <- fit
  f$aghq$z_B_mode[1] <- 1
  expect_error(.aghq_poisson_rank2_prediction(f), class = bad)
  for (field in c("lv_B", "diag_B")) {
    f <- fit
    f$use[[field]] <- TRUE
    expect_error(.aghq_poisson_rank2_prediction(f),
                 class = "gllvmTMB_aghq_poisson_rank2_unsupported")
  }
  fit$tmb_data$is_y_observed[] <- 1L
  expect_identical(.aghq_poisson_rank2_prediction(fit), list())
})
