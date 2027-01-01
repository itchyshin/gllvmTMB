test_that("TAB fits rounded cover and agrees with independent beta references", {
  # mu: fixed intercept, beta draw with mu = 0.4, checked via fitted link.
  # phi: observation precision, beta draw with phi = 4, checked via phi_beta.
  # delta: recording rule, deterministic tail rounding at 0.15, checked via CDF.
  set.seed(671)
  delta <- 0.15
  data <- data.frame(unit = factor(seq_len(180)), trait = factor("cover"))
  y <- rbeta(nrow(data), 1.6, 2.4)
  y[y < delta] <- 0
  y[y > 1 - delta] <- 1
  data$value <- y
  fit_cover <- function(d) {
    gllvmTMB(value ~ 1, data = d, unit = "unit", trait = "trait",
             family = tab(delta), control = gllvmTMBcontrol(se = FALSE))
  }
  expect_true(any(y == 0) && any(y == 1))
  fit <- suppressMessages(fit_cover(data))
  expect_equal(fit$opt$convergence, 0L)
  eta <- fitted(fit, type = "link")[1]
  phi <- fit$report$phi_beta[1]
  expect_lt(abs(plogis(eta) - 0.4), 0.08)
  expect_lt(abs(phi - 4), 1.5)
  a <- plogis(eta) * phi
  b <- plogis(-eta) * phi
  p0 <- pbeta(delta, a, b)
  p1 <- pbeta(1 - delta, a, b, lower.tail = FALSE)
  interior <- y > 0 & y < 1
  ll <- sum(log(p0) * (y == 0) + log(p1) * (y == 1)) +
    sum(dbeta(y[interior], a, b, log = TRUE))
  expect_equal(as.numeric(logLik(fit)), ll, tolerance = 1e-7)
  mean_ref <- p1 + integrate(function(x) x * dbeta(x, a, b),
                             delta, 1 - delta)$value
  expect_equal(fitted(fit), rep(mean_ref, length(y)), tolerance = 1e-7)
  seed <- .Random.seed
  rq <- residuals(fit, scale = "uniform", seed = 94L)
  expect_identical(.Random.seed, seed)
  expect_identical(rq, residuals(fit, scale = "uniform", seed = 94L))
  expect_equal(rq$cdf_lower, ifelse(y == 0, 0, ifelse(y == 1, 1 - p1,
                                                   pbeta(y, a, b))))
  expect_equal(rq$cdf_upper, ifelse(y == 0, p0, pbeta(y, a, b)))
  yy <- unlist(simulate(fit, nsim = 50L, seed = 12L, condition_on_RE = TRUE))
  expect_true(all(yy == 0 | yy == 1 | (yy >= delta & yy <= 1 - delta)))
  expect_lt(abs(mean(yy == 0) - p0), 4 * sqrt(p0 * (1 - p0) / length(yy)))
  expect_lt(abs(mean(yy == 1) - p1), 4 * sqrt(p1 * (1 - p1) / length(yy)))

  expect_error(simulate(fit, newdata = data), "fitted rows only")

  bad <- data
  bad$value[1] <- delta / 2
  expect_error(fit_cover(bad), class = "gllvmTMB_response_support")
  expect_error(tab(0.5), "strictly between")
})

test_that("TAB integrates with a mixed-family latent fit and missing responses", {
  # z: one unit score, latent(d = 1), N(0,1), checked via finite fitted scores.
  # Lambda: trait loadings 0.8, -1.0 and 0.7, checked via the fitted path.
  # Cover precision: 5. Endpoint rounding: 0.15, checked by the residual bounds.
  set.seed(673)
  n <- 80L
  delta <- 0.15
  unit <- factor(seq_len(n))
  z <- rnorm(n)
  mu <- plogis(-0.3 + 0.8 * z)
  cover <- rbeta(n, mu * 5, (1 - mu) * 5)
  cover[cover < delta] <- 0
  cover[cover > 1 - delta] <- 1
  cover[3L] <- NA_real_
  data <- data.frame(
    unit = rep(unit, 3L),
    trait = factor(rep(c("cover", "height", "present"), each = n)),
    family = rep(c("cover", "height", "present"), each = n),
    value = c(cover, 1 - z + rnorm(n, sd = 0.35), rbinom(n, 1, plogis(0.7 * z)))
  )
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = data, unit = "unit", trait = "trait",
    family = list(cover = tab(delta), height = gaussian(), present = binomial()),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_equal(fit$opt$convergence, 0L)
  expect_true(all(is.finite(fitted(fit))))
  rq <- residuals(fit, seed = 92L)
  expect_length(rq$residual, nrow(data))
  expect_identical(which(is.na(rq$residual)), 3L)
  expect_true(all(is.finite(rq$residual[-3L])))
  expect_equal(unique(rq$family[rq$family_id == 22L]), "tab")
  ## The masked response (row 3) is NA in every draw; every observed row is finite.
  draws <- simulate(fit, seed = 54L, condition_on_RE = TRUE)
  expect_identical(which(is.na(draws)), 3L)
  expect_true(all(is.finite(draws[-3L])))
})

test_that("ZITAB prediction and residuals account for both sources of zeros", {
  set.seed(674)
  n <- 240L
  delta <- 0.1
  y <- rbeta(n, 3.3, 2.7)
  y[y < delta] <- 0
  y[y > 1 - delta] <- 1
  y[runif(n) < 0.24] <- 0
  data <- data.frame(unit = factor(seq_len(n)), trait = factor("cover"), value = y)
  fit <- suppressMessages(gllvmTMB(
    value ~ 1, data = data, unit = "unit", trait = "trait",
    family = zi_tab(delta), control = gllvmTMBcontrol(se = FALSE)
  ))
  legacy <- suppressMessages(gllvmTMB(
    value ~ 1, data = data, unit = "unit", trait = "trait",
    family = zitab(delta), control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_identical(zi_tab, zitab)
  expect_identical(fit$tmb_data$family_id_vec, legacy$tmb_data$family_id_vec)
  expect_equal(fit$opt$par, legacy$opt$par)
  expect_equal(logLik(fit), logLik(legacy))
  expect_equal(fit$opt$convergence, 0L)
  eta <- fitted(fit, type = "link")[1]
  phi <- fit$report$phi_beta[1]
  pi <- fit$report$zi[1]
  expect_lt(abs(pi - 0.24), 0.1)
  a <- plogis(eta) * phi
  b <- plogis(-eta) * phi
  p0 <- pi + (1 - pi) * pbeta(delta, a, b)
  p1 <- (1 - pi) * pbeta(1 - delta, a, b, lower.tail = FALSE)
  adj_mean <- p1 + (1 - pi) * integrate(
    function(x) x * dbeta(x, a, b), delta, 1 - delta
  )$value
  expect_equal(fitted(fit), rep(adj_mean, n))
  rq <- residuals(fit, scale = "uniform", seed = 57L)
  expect_equal(unique(rq$cdf_upper[y == 0]), p0)
  expect_equal(unique(rq$cdf_lower[y == 1]), 1 - p1)
  draws <- unlist(simulate(fit, nsim = 40L, seed = 58L, condition_on_RE = TRUE))
  expect_lt(abs(mean(draws == 0) - p0), 4 * sqrt(p0 * (1 - p0) / length(draws)))
})
