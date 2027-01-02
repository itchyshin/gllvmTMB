# At zero loading the integral is a product of independent Poisson masses.
# Its loading information is diag(mu) - (y - mu) %*% t(y - mu).
test_that("Poisson information includes the covariance of the node scores", {
  y <- c(0, 2, 3)
  mu <- c(0.5, 1.4, 2.5)
  grid <- .gllvmTMB_aghq_grid(1L, 9L)
  ans <- .aghq_poisson_site(y, log(mu), numeric(3), diag(3), grid)
  expected <- diag(mu) - tcrossprod(y - mu)
  expect_equal(ans$loglik, sum(dpois(y, mu, log = TRUE)), tolerance = 1e-12)
  for (part in list(ans$frozen, ans$moving)) {
    expect_equal(part$score, c(y - mu, numeric(3)), tolerance = 1e-12)
    expect_equal(part$information[1:3, 1:3], diag(mu), tolerance = 1e-12)
    expect_equal(part$information[4:6, 4:6], expected, tolerance = 1e-12)
  }
})

.w58_poisson_data <- function(mask = TRUE) {
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-poisson.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  if (mask) d$y[c(1, 3, 9, 40, 67, 233, 355, 388, 397)] <- NA
  d$o <- 0.18 * sin(seq_len(nrow(d)) * 0.7)
  d
}

.w58_poisson_fit <- function(tau = Inf, k = 9L) {
  d <- .w58_poisson_data()
  suppressMessages(gllvmTMB(
    y ~ 0 + trait + offset(o) + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = poisson(),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(aghq = k, loading_ridge = tau,
                             aghq_multistart = TRUE, aghq_n_adapt = 30L)
  ))
}

test_that("masked Poisson information matches the fitted template and Julia", {
  f <- .w58_poisson_fit()
  expect_true(f$aghq$used)
  expect_true(f$aghq$converged)
  out <- .aghq_poisson_information(f)
  expect_identical(out$target, "likelihood")
  expect_equal(out$nobs, 491L)
  expect_equal(out$loglik, as.numeric(logLik(f)), tolerance = 1e-10)
  expect_lt(max(abs(out$frozen$score + as.vector(f$tmb_obj$gr(f$opt$par)))), 1e-7)
  expect_lt(max(abs(out$frozen$information - f$tmb_obj$he(f$opt$par))), 1e-7)
  expect_identical(out$frozen$status, "ok")
  expect_identical(out$moving$status, "ok")

  # GLLVModels.jl 75a7a9e1, gen-w58-aghq-poisson-information.jl.
  # The public vcov uses the frozen grid. The second vector comes from
  # differentiating the moving grid with ForwardDiff at the same Julia fit.
  frozen <- c(.127867390631, .124211413709, .134277372489, .089735639733, .114354573053,
              .106019018375, .098906171483, .118809427406, .088496291718, .091579953921)
  moving <- c(.127867969545, .124210795580, .134276983703, .089735242523, .114353689758,
              .106006136682, .098901389712, .118806095785, .088493140136, .091576439952)
  expect_lt(abs(out$loglik + 883.777806242019), 1e-6)
  expect_lt(max(abs(out$frozen$se - frozen)), 2e-6)
  expect_lt(max(abs(out$moving$se - moving)), 2e-6)
  expect_gt(max(abs(out$moving$se - out$frozen$se)), 1e-5)
  # Align the arbitrary sign of the one latent axis before comparing
  # beta/loading cross derivatives and the held-out rate gradient.
  align <- -sign(f$report$Lambda_B[1, 1])
  cross <- c(-71.07722578, 78.99943575, -47.12920895, -91.55350436, 82.88077718)
  expect_lt(max(abs(align * diag(out$moving$information[1:5, 6:10]) - cross)), .002)
  grad <- c(1.63128718, .72121282, 0, -.44489174, .43873704,
            .12469575, .30253937, 0, .48262516, -.07443361)
  expect_lt(max(abs(out$rate_gradient[1, ] * rep(c(1, align), each = 5) - grad)), 2e-5)
  p <- out$missing
  expect_equal(p$row, which(is.na(f$data$y)))
  expect_lt(abs(p$rate[1] - 1.631287182468), 2e-5)
  expect_lt(abs(p$parameter_se[1] - .178776163652), 2e-6)
  expect_equal(p$count_variance, p$rate + p$rate_variance)
  expect_true(all(p$rate_variance > 0))
  expect_true(all(p$parameter_se > 0))

  # Remove optimizer variability. At Julia's parameters, locate the modes
  # independently and require the same derivatives to numerical precision.
  beta <- c(.5757819224485815, .31186527717232004, -.23406332213409153,
            .7118706114764065, .2948683583697703)
  l <- c(-.9226104601110131, .7724014029551077, -.5499043321397185,
         -.4677929107280336, .6393644878164062)
  d <- .w58_poisson_data()
  grid <- .gllvmTMB_aghq_grid(1L, 9L)
  sites <- lapply(split(seq_len(nrow(d)), d$site), function(i) {
    eta <- beta + d$o[i]
    mode <- uniroot(function(z) sum(l * (d$y[i] - exp(eta + l * z)), na.rm = TRUE) - z,
                    c(-12, 12), tol = 1e-14)$root
    .aghq_poisson_site(d$y[i], eta, l, diag(5), grid, mode)
  })
  H <- Reduce("+", lapply(sites, function(s) s$moving$information))
  Hf <- Reduce("+", lapply(sites, function(s) s$frozen$information))
  g <- sites[[1]]$gradient[1, ]
  expect_lt(abs(sum(vapply(sites, `[[`, numeric(1), "loglik")) + 883.777806242019), 1e-10)
  expect_lt(max(abs(sqrt(diag(solve(Hf))) - frozen)), 1e-11)
  expect_lt(max(abs(sqrt(diag(solve(H))) - moving)), 1e-11)
  expect_lt(max(abs(diag(H[1:5, 6:10]) - cross)), 1e-8)
  expect_lt(max(abs(g - grad)), 1e-8)
  expect_lt(abs(sqrt(sum(g * solve(H, g))) - .178776163652), 1e-11)
})

test_that("complete panels keep shared predictors and have no held-out rows", {
  d <- .w58_poisson_data(mask = FALSE)
  d$x <- sin(.5 * as.integer(d$site))
  f <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + x + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = poisson(),
    control = gllvmTMBcontrol(aghq = 9L, loading_ridge = Inf, se = FALSE,
                             aghq_n_adapt = 30L)
  ))
  result <- .aghq_poisson_information(f)
  expect_equal(result$nobs, 500L)
  expect_equal(nrow(result$missing), 0L)
  expect_equal(dim(result$rate_gradient), c(0L, 11L))
  expect_equal(names(result$frozen$se)[1:6], names(coef(f)))
  expect_lt(max(abs(result$frozen$information - f$tmb_obj$he(f$opt$par))), 1e-7)
  expect_lt(max(abs(result$frozen$score + as.vector(f$tmb_obj$gr(f$opt$par)))), 1e-7)
})

test_that("node movement includes the mode, scale, Jacobian and posterior weights", {
  # Independent scalar root and integration. The design shares a slope across
  # responses and the missing row comes first in a non-canonical trait order.
  y <- c(NA, 0, 4, 1)
  X <- cbind(1, c(-1, 1.3, 0.2, -0.8))
  trait <- c(3, 1, 4, 2)
  offset <- c(0.2, 0, -0.3, 0.4)
  theta <- c(.6, -.4, .8, -.5, .3, .6)
  evaluate <- function(par, k, direct = FALSE) {
    eta <- as.vector(X %*% par[1:2]) + offset
    l <- par[2 + trait]
    mu <- function(z, j) exp(eta[j] + l[j] * z)
    joint <- function(z) {
      dnorm(z) * dpois(y[2], mu(z, 2)) * dpois(y[3], mu(z, 3)) * dpois(y[4], mu(z, 4))
    }
    if (direct) {
      moment <- function(power) {
        integrate(function(z) joint(z) * mu(z, 1)^power, -12, 12,
                  rel.tol = 1e-12, abs.tol = 1e-14)$value
      }
      mass <- moment(0)
      rate <- moment(1) / mass
      return(c(log(mass), rate, moment(2) / mass - rate^2))
    }
    mode <- uniroot(function(z) sum(l[-1] * (y[-1] - mu(z, 2:4))) - z,
                    c(-10, 10), tol = 1e-14)$root
    grid <- .gllvmTMB_aghq_grid(1L, k)
    scale <- 1 / sqrt(1 + sum(l[-1]^2 * mu(mode, 2:4)))
    z <- mode + scale * as.vector(grid$nodes)
    w <- exp(grid$logw) * scale * joint(z)
    list(value = c(log(sum(w)), weighted.mean(mu(z, 1), w)), mode = mode, eta = eta)
  }
  ref <- evaluate(theta, direct = TRUE)
  for (k in c(1L, 3L, 31L)) {
    a <- evaluate(theta, k)
    s <- .aghq_poisson_site(y, a$eta, theta[-(1:2)], X, .gllvmTMB_aghq_grid(1L, k),
                            a$mode, trait)
    expect_equal(c(s$loglik, s$mean), a$value, tolerance = 1e-12)
    if (k == 31L) {
      expect_lt(max(abs(c(s$loglik, s$mean, s$variance) - ref)), 1e-10)
    }
    # At high order, also compare derivatives to integration without a grid.
    value <- function(t) if (k == 31L) evaluate(t, direct = TRUE)[1:2] else evaluate(t, k)$value
    eps <- 1e-5
    fd <- vapply(seq_along(theta), function(j) {
      h <- diag(length(theta))[, j] * eps
      (value(theta + h) - value(theta - h)) / (2 * eps)
    }, numeric(2))
    expect_lt(max(abs(s$moving$score - fd[1, ])), 1e-7)
    expect_lt(max(abs(s$gradient - fd[2, ])), 1e-7)
    H <- optimHess(theta, function(t) -value(t)[1], control = list(ndeps = rep(1e-4, 6)))
    expect_lt(max(abs(s$moving$information - H)), 2e-6)
  }
})

test_that("a completely unmeasured site has the exact lognormal prior moments", {
  l <- c(.75, -1.2)
  eta <- c(-.4, .1)
  s <- .aghq_poisson_site(c(NA, NA), eta, l, diag(2), .gllvmTMB_aghq_grid(1L, 3L))
  rate <- exp(eta + l^2 / 2)
  expect_equal(s$loglik, 0, tolerance = 1e-14)
  expect_true(all(s$moving$information == 0))
  expect_true(all(s$frozen$score == 0))
  expect_equal(s$mean, rate, tolerance = 1e-12)
  expect_equal(s$variance, rate^2 * expm1(l^2), tolerance = 1e-12)
  expect_equal(s$gradient, cbind(diag(rate), diag(rate * l)), tolerance = 1e-12)
})

test_that("a loading ridge affects only the loading block and enters once", {
  tau <- 1.5
  f <- .w58_poisson_fit(tau)
  x <- .aghq_poisson_information(f)
  expect_identical(x$target, "local_posterior")
  expect_identical(x$moving$status, "ok")
  expect_equal(x$penalty, sum(f$report$Lambda_B^2) / (2 * tau^2))
  expect_equal(x$penalty - x$loglik, f$objective_components$optimization_nll)
  par <- f$opt$par
  precision <- as.numeric(names(par) == "theta_rr_B") / tau^2
  expect_lt(max(abs(x$frozen$score + f$tmb_obj$gr(par) + precision * par)), 1e-7)
  expect_lt(max(abs(x$frozen$information - f$tmb_obj$he(par) - diag(precision))), 1e-7)
  expect_equal(unname(x$moving$vcov %*% x$moving$information), diag(10), tolerance = 1e-10)
  G <- x$rate_gradient
  expect_equal(x$missing$parameter_se^2, diag(G %*% solve(x$moving$information) %*% t(G)))
  expect_gt(max(abs(x$missing$parameter_se^2 - as.vector(G^2 %*% x$moving$se^2))), 1e-4)
})

test_that("a stationary frozen surrogate can have a large moving score", {
  f <- .w58_poisson_fit(k = 5L)
  x <- .aghq_poisson_information(f)
  expect_true(f$aghq$converged)
  expect_identical(x$frozen$status, "ok")
  expect_true(all(is.finite(x$frozen$se)))
  expect_gt(max(abs(x$moving$score)), 0.05)
  expect_identical(x$moving$status, "not_stationary")
  expect_true(all(is.na(x$moving$vcov)))
  expect_true(all(is.na(x$missing$parameter_se)))
  expect_true(all(is.finite(x$missing$rate)))
  f$aghq$converged <- FALSE
  failed <- .aghq_poisson_information(f)
  expect_identical(failed$frozen$status, "fit_not_converged")
  expect_true(all(is.na(failed$frozen$se)))
  expect_true(all(is.na(failed$moving$se)))
})

test_that("singular, indefinite or numerically unreliable curvature cannot supply SEs", {
  check <- function(H, status) {
    result <- .aghq_poisson_curvature(c(0, 0), H, TRUE, 1e-6)
    expect_identical(result$status, status)
    expect_true(all(is.na(result$se)))
    expect_true(all(is.na(result$vcov)))
  }
  check(diag(c(1, 0)), "not_positive_definite")
  check(diag(c(1, -1)), "not_positive_definite")
  check(diag(c(1, 1e-12)), "ill_conditioned")
  check(diag(c(1, NA)), "nonfinite")
})

test_that("masked placeholders do not enter the fit and results follow row order", {
  f <- .w58_poisson_fit()
  base <- .aghq_poisson_information(f)
  # The serialized object and the original must not depend on a live tape.
  f$tmb_obj <- NULL
  d <- f$tmb_data
  d$y[d$is_y_observed == 0L] <- NaN
  # Separate rows of a site, reverse trait order and preserve the site keys.
  idx <- order(-d$trait_id, d$site_id)
  for (field in c("y", "site_id", "trait_id", "offset_vec", "is_y_observed", "weights_i")) {
    d[[field]] <- d[[field]][idx]
  }
  d$X_fix <- d$X_fix[idx, ]
  f$tmb_data <- d
  shuffled <- .aghq_poisson_information(f)
  expect_equal(shuffled$moving, base$moving, tolerance = 1e-10)
  expect_equal(shuffled$frozen, base$frozen, tolerance = 1e-10)
  j <- match(idx[shuffled$missing$row], base$missing$row)
  expect_equal(shuffled$missing$rate, base$missing$rate[j])
  expect_equal(shuffled$missing$parameter_se, base$missing$parameter_se[j])
  expect_equal(shuffled$rate_gradient, base$rate_gradient[j, ])

  # An offset in a held-out row multiplies its rate and SE only.
  f$tmb_data$offset_vec[shuffled$missing$row[1]] <-
    d$offset_vec[shuffled$missing$row[1]] + log(3)
  changed <- .aghq_poisson_information(f)
  expect_equal(changed$moving, shuffled$moving)
  expect_equal(changed$missing$rate[1], 3 * shuffled$missing$rate[1])
  expect_equal(changed$missing$rate_variance[1], 9 * shuffled$missing$rate_variance[1])
  expect_equal(changed$missing$parameter_se[1], 3 * shuffled$missing$parameter_se[1])
  expect_equal(changed$missing[-1, ], shuffled$missing[-1, ])
})

test_that("Poisson diagnostics refuse other estimators and inconsistent fit data", {
  info <- .aghq_poisson_information
  f <- .w58_poisson_fit()
  expect_error(info(NULL), "loadings-only")
  bad <- f
  bad$family <- binomial()
  expect_error(info(bad), "loadings-only")
  bad <- f
  bad$aghq$used <- FALSE
  expect_error(info(bad), "loadings-only")
  bad <- f
  bad$aghq$route <- "nested"
  expect_error(info(bad), "loadings-only")
  bad <- f
  bad$d_B <- 2L
  expect_error(info(bad), "rank-one")
  bad <- f
  bad$aghq$k <- 1L
  expect_error(info(bad), "multiple nodes")
  bad <- f
  bad$aghq$grad_tol_rel <- Inf
  expect_error(info(bad), "finite gradient tolerances")
  bad <- f
  bad$aghq$z_B_mode <- NULL
  expect_error(info(bad), "site modes")
  bad <- f
  bad$aghq$z_B_mode[1] <- bad$aghq$z_B_mode[1] + 0.1
  expect_error(info(bad), "not stationary")
  bad <- f
  bad$opt$objective <- bad$opt$objective + 1
  expect_error(info(bad), "disagrees")
  bad <- f
  bad$tmb_data$y[2] <- -1
  expect_error(info(bad), "nonnegative counts")
  bad <- f
  bad$tmb_data$trait_id[1] <- f$n_traits
  expect_error(info(bad), "aligned")
  bad <- f
  bad$tmb_data$weights_i[2] <- 0.5
  expect_error(info(bad), "unit weights")
  bad <- f
  bad$tmb_data$offset_vec[1] <- Inf
  expect_error(info(bad), "finite offsets")
  bad$tmb_data$offset_vec[1] <- 1000
  expect_error(info(bad), "held-out")
})
