## #1748. Right-censored censored_poisson rows used log(pgamma(mu, C, 1)).
## Once C * eta is very negative that underflows and fn() / gr() are NaN.

test_that("#1748 a right-censored row stays finite for a very negative predictor", {
  skip_on_cran()
  etas <- c(-5, -50, -150, -250, -300, -400, -800)
  for (C in 1:3) {
    n_site <- 8L
    n_trait <- 2L
    dat <- data.frame(
      site = factor(rep(seq_len(n_site), n_trait)),
      trait = factor(rep(seq_len(n_trait), each = n_site)),
      y = C,
      censored = 1L
    )
    fit <- suppressWarnings(suppressMessages(gllvmTMB(
      cbind(y, censored) ~ 0 + trait,
      data = dat, family = censored_poisson(), unit = "site",
      control = gllvmTMBcontrol(se = FALSE, n_init = 1L, laplace_auto_refit = FALSE),
      silent = TRUE
    )))
    expect_equal(fit$tmb_data$family_id_vec[1], 21L)
    obj <- fit$tmb_obj
    for (eta in etas) {
      p <- obj$par
      p[names(p) == "b_fix"] <- eta
      fn <- as.numeric(obj$fn(p))
      gr <- as.numeric(obj$gr(p))
      expect_true(is.finite(fn))
      expect_true(all(is.finite(gr)))
      ref <- log(stats::pgamma(exp(eta), shape = C, rate = 1))
      if (is.finite(ref)) {
        expect_equal(fn, -length(fit$tmb_data$y) * ref, tolerance = 1e-8)
      }
    }
    p <- obj$par
    p[names(p) == "b_fix"] <- -800
    fn <- as.numeric(obj$fn(p))
    n <- length(fit$tmb_data$y)
    expect_equal(
      fn,
      -n * (C * -800 - exp(-800) - lgamma(C + 1)),
      tolerance = 1e-6
    )
  }
})

test_that("#1748 large C right-censored tail matches ppois survival (eta > 0)", {
  skip_on_cran()
  C <- 1000L
  n_site <- 4L
  n_trait <- 2L
  dat <- data.frame(
    site = factor(rep(seq_len(n_site), n_trait)),
    trait = factor(rep(seq_len(n_trait), each = n_site)),
    y = C,
    censored = 1L
  )
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    cbind(y, censored) ~ 0 + trait,
    data = dat, family = censored_poisson(), unit = "site",
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L, laplace_auto_refit = FALSE),
    silent = TRUE
  )))
  obj <- fit$tmb_obj
  n <- length(fit$tmb_data$y)
  for (mu in c(880, 1000)) {
    eta <- log(mu)
    p <- obj$par
    p[names(p) == "b_fix"] <- eta
    fn <- as.numeric(obj$fn(p))
    gr <- as.numeric(obj$gr(p))
    expect_true(is.finite(fn))
    expect_true(all(is.finite(gr)))
    ref <- stats::ppois(C - 1L, mu, lower.tail = FALSE, log.p = TRUE)
    expect_equal(fn, -n * ref, tolerance = 1e-10)
  }
  for (eta in c(0.5, 2, 5)) {
    mu <- exp(eta)
    p <- obj$par
    p[names(p) == "b_fix"] <- eta
    fn <- as.numeric(obj$fn(p))
    ref <- stats::ppois(C - 1L, mu, lower.tail = FALSE, log.p = TRUE)
    expect_equal(fn, -n * ref, tolerance = 1e-10)
  }
})

## The number of series terms has to depend on the limit only. A bound read
## from mu is frozen at the mu of the first evaluation, when the tape is built.
test_that("#1748 the tail is accurate far from the mean the tape was built at", {
  skip_on_cran()
  fd <- function(f, x, h) (f(x + h) - f(x - h)) / (2 * h)
  for (C in c(1L, 2L, 7L, 50L, 1000L, 10000L)) {
    dat <- data.frame(
      site = factor(rep(1:4, 2)), trait = factor(rep(1:2, each = 4)),
      y = C, censored = 1L
    )
    fit <- suppressWarnings(suppressMessages(gllvmTMB(
      cbind(y, censored) ~ 0 + trait,
      data = dat, family = censored_poisson(), unit = "site",
      control = gllvmTMBcontrol(se = FALSE, n_init = 1L, laplace_auto_refit = FALSE),
      silent = TRUE
    )))
    n <- nrow(dat)
    env <- fit$tmb_obj$env
    par <- fit$tmb_obj$par
    obj <- TMB::MakeADFun(
      data = env$data, parameters = env$parList(par * 0), map = env$map,
      DLL = env$DLL, silent = TRUE
    )
    expect_equal(unname(obj$par), c(0, 0))
    log_sf <- function(eta) {
      stats::ppois(C - 1, exp(eta), lower.tail = FALSE, log.p = TRUE)
    }
    mus <- c(C * c(0.01, 0.3, 0.88, 0.99, 1, 1.01), C + 1, C + c(-3, 3) * sqrt(C))
    for (mu in mus[mus > 0]) {
      eta <- log(mu)
      expect_equal(as.numeric(obj$fn(c(eta, eta))) / n, -log_sf(eta), tolerance = 1e-10)
      ## d/d eta log P(Y >= C) = mu * P(Y = C - 1) / P(Y >= C).
      score <- exp(eta + stats::dpois(C - 1, mu, log = TRUE) - log_sf(eta))
      gr <- -sum(obj$gr(c(eta, eta))) / n
      expect_equal(gr, score, tolerance = 1e-8)
      expect_equal(gr, fd(function(x) -as.numeric(obj$fn(c(x, x))) / n, eta, 1e-5),
                   tolerance = 1e-4)
    }
    ## A rate far above the limit, where the survival probability is 1.
    if (C == 1000L) {
      expect_equal(as.numeric(obj$fn(c(39, 39))), 0)
      expect_true(all(is.finite(obj$gr(c(39, 39)))))
    }
  }
})

## The Laplace step needs second and third derivatives of the same tail. At
## C = 1 and eta = 0 the Hessian of log(pgamma(mu, 1, 1)) is NaN.
test_that("#1748 the Laplace gradient is finite and correct with random effects", {
  skip_on_cran()
  set.seed(1748)
  dat <- expand.grid(site = factor(1:15), trait = factor(1:3))
  dat$censored <- rep(c(1L, 1L, 0L), length.out = nrow(dat))
  dat$y <- ifelse(dat$censored == 1L, rep(1:3, length.out = nrow(dat)),
                  stats::rpois(nrow(dat), 1))
  dat$y[dat$censored == 1L & dat$trait == "1"] <- 1
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    cbind(y, censored) ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, family = censored_poisson(), unit = "site",
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L, laplace_auto_refit = FALSE),
    silent = TRUE
  )))
  obj <- fit$tmb_obj
  for (eta in c(-20, -2, 0, 2)) {
    p <- obj$par
    p[names(p) == "b_fix"] <- eta
    p[names(p) != "b_fix"] <- 0.4
    gr <- as.numeric(obj$gr(p))
    num <- vapply(seq_along(p), function(i) {
      h <- replace(numeric(length(p)), i, 1e-4)
      (as.numeric(obj$fn(p + h)) - as.numeric(obj$fn(p - h))) / 2e-4
    }, numeric(1))
    expect_true(all(is.finite(gr)))
    expect_equal(gr, num, tolerance = 1e-5)
  }
})

test_that("#1748 a censoring limit that is not a finite whole number is refused", {
  for (bad in c(2.5, Inf)) {
    dat <- data.frame(
      site = factor(1:5), trait = factor("t1"),
      y = c(1, bad, 3, 4, 5), censored = c(0, 1, 0, 0, 1)
    )
    expect_error(
      gllvmTMB(cbind(y, censored) ~ 1, data = dat, family = censored_poisson(), unit = "site"),
      "finite whole number"
    )
  }
})
