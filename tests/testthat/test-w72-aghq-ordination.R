# Fixed-parameter checks from gen-w72-aghq-ordination.jl. Julia differentiates
# a tilted log integral. The R calculation uses centred quadrature moments.
.w72_fit <- function(link = "logit", d = 2L) {
  mode <- if (d == 1L) {
    stopifnot(link == "probit")
    c(-.068842507457241, -.797124622010781, 0)
  } else if (link == "logit") {
    c(-.049773954729340, .617140827637029, -.637708263100269, 1.140345253899749, 0, 0)
  } else {
    c(.141683511034990, .527918776674299, -.430673289243113, 1.114789244683218, 0, 0)
  }
  L <- cbind(c(.85, -.5, .3, .7), c(0, .95, .6, -.4))[, seq_len(d), drop = FALSE]
  dat <- expand.grid(trait = letters[1:4], unit = c("cove", "bay", "reef"))
  fixed <- c(-.6, .4, -.2, .1, .2, .3, -.1, -.3, rep(0, 4))
  data <- list(
    X_fix = matrix(fixed), y = c(0, 3, 2, 0, 2, 4, 1, 0, rep(0, 4)),
    n_trials = c(1, 4, 2, 1, 3, 4, 2, 6, rep(1, 4)),
    is_y_observed = c(1, 1, 1, 0, 1, 1, 0, 1, rep(0, 4)),
    site_id = as.integer(dat$unit) - 1L, trait_id = as.integer(dat$trait) - 1L,
    family_id_vec = rep(1L, 12L), link_id_vec = rep(as.integer(link == "probit"), 12L),
    weights_i = rep(1, 12L), offset_vec = rep(0, 12L)
  )
  structure(list(
    use = list(rr_B = TRUE, lv_B = FALSE, diag_B = FALSE),
    n_sites = 3L, n_traits = 4L, d_B = d, unit_col = "unit", trait_col = "trait",
    data = dat, tmb_data = data, report = list(Lambda_B = L),
    tmb_obj = list(env = list(last.par.best = setNames(mode, rep("z_B", length(mode))))),
    opt = list(par = c(b_fix = 1), convergence = 0L),
    aghq = list(used = TRUE, converged = TRUE, k = 9L, route = "template",
                blocks = "z_B", z_B_mode = matrix(mode, d))
  ), class = c("gllvmTMB_multi", "gllvmTMB"))
}

test_that("conditional binomial ordination reproduces tilted Julia integrals", {
  check <- function(fit, means, covariance) {
    u <- ordination_uncertainty(fit, method = "aghq_conditional")
    d <- ncol(means)
    expect_s3_class(u, "gllvmTMB_ordination_uncertainty")
    expect_identical(u$method, "aghq_conditional")
    expect_identical(u$level, "unit")
    expect_identical(dimnames(u$scores), dimnames(extract_ordination(fit)$scores))
    expect_identical(dimnames(u$se), dimnames(u$scores))
    expect_identical(dimnames(u$cov), list(colnames(u$scores), colnames(u$scores),
                                            rownames(u$scores)))
    expect_lt(max(abs(u$scores - means)), 1e-7)
    expect_lt(max(abs(u$cov - covariance)), 1e-7)
    expect_gt(max(abs(u$scores - extract_ordination(fit)$scores)), .01)
    for (i in 1:3) {
      V <- matrix(u$cov[, , i], d, d)
      expect_equal(unname(u$se[i, ])^2, diag(V), tolerance = 1e-12)
      expect_equal(V, t(V), tolerance = 1e-14)
      expect_gt(min(eigen(V, symmetric = TRUE)$values), 0)
    }
    expect_equal(unname(u$scores[3, ]), numeric(d))
    expect_equal(matrix(u$cov[, , 3], d), diag(d))
    expect_output(print(u), "held fixed")
  }
  check(.w72_fit("probit", 1L),
        matrix(c(-.097395671317509, -.818201904202911, 0)),
        array(c(.496035036855435, .247228947806792, 1), c(1, 1, 3)))
  check(.w72_fit("logit"),
        rbind(c(-.083408986376189, .662194655644108),
              c(-.676485914462264, 1.199910558789969), c(0, 0)),
        array(c(.750979125785349, .105414586472302, .105414586472302, .568010437658936,
                .516413282435081, .165962113233094, .165962113233094, .673337303157824,
                1, 0, 0, 1), c(2, 2, 3)))
  check(.w72_fit("probit"),
        rbind(c(.111394123208630, .564412069124777),
              c(-.452049233301092, 1.224559274116201), c(0, 0)),
        array(c(.558456727940846, .125865990905792, .125865990905792, .342145675319493,
                .319614602650738, .145203826186361, .145203826186361, .566574934793277,
                1, 0, 0, 1), c(2, 2, 3)))
})

test_that("masked rows, predictor storage and row order preserve unit identity", {
  fit <- .w72_fit()
  expected <- ordination_uncertainty(fit, method = "aghq_conditional")
  x <- fit$tmb_data
  masked <- !as.logical(x$is_y_observed)
  x$y[masked] <- NA_real_
  x$n_trials[masked] <- -1
  x$offset_vec <- seq(-.5, .5, length.out = length(x$y))
  x$X_fix <- x$X_fix - x$offset_vec
  x$offset_vec[masked] <- NA_real_
  order <- c(7, 3, 8, 10, 2, 6, 12, 1, 4, 9, 11, 5)
  fit$tmb_data <- lapply(x, function(v) if (is.matrix(v)) v[order, , drop = FALSE] else v[order])
  # Covariance and scores must use the same axis signs as the fitted loadings.
  fit$report$Lambda_B[, 2] <- -fit$report$Lambda_B[, 2]
  fit$aghq$z_B_mode[2, ] <- -fit$aghq$z_B_mode[2, ]
  fit$tmb_obj$env$last.par.best[c(2, 4, 6)] <- -fit$tmb_obj$env$last.par.best[c(2, 4, 6)]
  actual <- ordination_uncertainty(fit, method = "aghq_conditional")
  expected$scores[, 2] <- -expected$scores[, 2]
  expected$cov[1, 2, ] <- -expected$cov[1, 2, ]
  expected$cov[2, 1, ] <- -expected$cov[2, 1, ]
  expect_equal(actual, expected, tolerance = 1e-12)
})

test_that("constant extreme log likelihoods cancel even below the probability range", {
  for (link in c("logit", "probit")) {
    fit <- .w72_fit(link)
    fit$report$Lambda_B[,] <- 0
    fit$tmb_obj$env$last.par.best[] <- 0
    fit$aghq$z_B_mode[,] <- 0
    fit$tmb_data$X_fix[] <- if (link == "logit") 800 else -40
    u <- ordination_uncertainty(fit, method = "aghq_conditional")
    expect_lt(max(abs(u$scores)), 1e-12)
    expect_equal(unname(u$cov), array(diag(2), c(2, 2, 3)), tolerance = 1e-12)
  }
})

test_that("unstable integration and stale modes cannot produce score SDs", {
  fit <- .w72_fit("probit", 1L)
  fit$tmb_data$is_y_observed[-1] <- 0
  fit$tmb_data$X_fix[] <- 0
  fit$tmb_data$link_id_vec[] <- 0L
  fit$tmb_data$y[1] <- 1
  with_loading <- function(b) {
    mode <- stats::uniroot(function(z) b * stats::plogis(-b * z) - z,
                           c(0, 1), tol = 1e-13)$root
    fit$report$Lambda_B[1, ] <- b
    fit$tmb_obj$env$last.par.best[] <- c(mode, 0, 0)
    fit$aghq$z_B_mode[] <- c(mode, 0, 0)
    fit
  }
  # A single success at zero intercept has marginal probability 1/2.
  # Symmetry gives E[z^2 | y=1] = 1 for every loading.
  u <- ordination_uncertainty(with_loading(6), method = "aghq_conditional")
  mu <- 2 * integrate(function(z) z * dnorm(z) * plogis(6 * z),
                      -Inf, Inf, rel.tol = 1e-11)$value
  expect_gt(u$nodes[1], 65L)
  expect_lt(abs(u$scores[1] - mu), 1e-7)
  expect_lt(abs(u$cov[1] - (1 - mu^2)), 1e-7)
  fit <- with_loading(47)
  expect_error(ordination_uncertainty(fit, method = "aghq_conditional"),
               class = "gllvmTMB_aghq_ordination_unstable")
  fit$report$Lambda_B[1, ] <- 1
  expect_error(ordination_uncertainty(fit, method = "aghq_conditional"),
               class = "gllvmTMB_aghq_ordination_invalid")
})

test_that("AGHQ score moments refuse unsupported fits and malformed retained data", {
  fit <- .w72_fit()
  conditional <- function(f) ordination_uncertainty(f, method = "aghq_conditional")
  expect_error(ordination_uncertainty(fit), class = "gllvmTMB_aghq_inference_unsupported")
  expect_error(ordination_uncertainty(fit, method = "joint"),
               class = "gllvmTMB_ordination_uncertainty_aghq_unsupported")
  expect_error(ordination_uncertainty(fit, method = "aghq"),
               class = "gllvmTMB_ordination_uncertainty_method")
  for (change in list(list(used = FALSE), list(route = "nested"),
                      list(blocks = c("z_B", "z_W")))) {
    bad <- fit
    bad$aghq[names(change)] <- change
    expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_unsupported")
  }
  for (field in c("family_id_vec", "link_id_vec")) {
    bad <- fit
    bad$tmb_data[[field]][1] <- 2L
    expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_unsupported")
  }
  bad <- fit
  bad$aghq$converged <- FALSE
  expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_unconverged")
  bad <- fit
  bad$opt$convergence <- 1L
  expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_unconverged")
  for (field in c("is_y_observed", "n_trials", "X_fix", "offset_vec", "weights_i",
                  "site_id", "trait_id", "y")) {
    bad <- fit
    bad$tmb_data[[field]][1] <- NA_real_
    expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_invalid", info = field)
  }
  bad <- fit
  bad$tmb_data$n_trials <- 1
  expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_invalid")
  bad <- fit
  bad$tmb_data$y[1] <- 2
  expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_invalid")
  bad <- fit
  bad$tmb_data$weights_i[1] <- 2
  expect_error(conditional(bad), class = "gllvmTMB_aghq_ordination_invalid")
})

test_that("a masked probit fit agrees with direct integration after serialisation", {
  set.seed(9174)
  n <- 30L
  trait <- factor(rep(c("a", "b", "c"), n))
  unit <- factor(rep(seq_len(n), each = 3L))
  x <- rep(seq(-1, 1, length.out = n), each = 3L)
  eta <- rep(c(-.5, .1, .3), n) + rep(c(.2, -.3, .4), n) * x +
    rep(c(.7, -.5, .3), n) * rep(rnorm(n), each = 3L)
  dat <- data.frame(value = rbinom(3L * n, 1, pnorm(eta)), trait, unit, x)
  complete <- dat
  dat$value[c(2, 6, 24)] <- NA
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + trait:x + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "unit", family = binomial("probit"),
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE, loading_ridge = .75, aghq = 9L,
      aghq_n_adapt = 30L, aghq_multistart = FALSE, svd_start = FALSE, n_init = 1L)
  ))
  expect_true(fit$aghq$used)
  expect_true(fit$aghq$converged)
  expect_true(fit$aghq$penalised)
  expect_null(fit$sd_report)
  modes <- getLV(fit)
  restored <- unserialize(serialize(fit, NULL))
  u <- ordination_uncertainty(restored, method = "aghq_conditional")
  expect_identical(getLV(restored), modes)
  expect_gt(max(abs(u$scores - modes)), .01)
  expect_error(ordination_uncertainty(restored), class = "gllvmTMB_aghq_inference_unsupported")

  prior <- data.frame(coefficient = "traita", mean = .2, sd = 2)
  penalised <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + trait:x + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = complete, trait = "trait", unit = "unit", family = binomial("probit"),
    control = gllvmTMBcontrol(fixed_effect_priors = prior, se = FALSE, loading_ridge = .75,
      aghq = 9L, aghq_n_adapt = 30L, aghq_multistart = FALSE, svd_start = FALSE, n_init = 1L)
  )))
  expect_true(penalised$aghq$used)
  expect_error(ordination_uncertainty(penalised, method = "aghq_conditional"),
               class = "gllvmTMB_fixed_prior_inference_unsupported")

  # Reconstruct the likelihood from the original long data. No AGHQ nodes,
  # retained modes, mask indices or local Gaussian approximation enter this integral.
  fixed <- as.numeric(model.matrix(~ 0 + trait + trait:x, dat) %*% coef(fit))
  lambda <- fit$report$Lambda_B[as.integer(trait), 1]
  for (i in seq_len(n)) {
    rows <- which(as.integer(unit) == i & !is.na(dat$value))
    density <- function(z) {
      result <- dnorm(z)
      for (j in rows) {
        result <- result * dbinom(dat$value[j], 1, pnorm(fixed[j] + lambda[j] * z))
      }
      result
    }
    moment <- function(k) {
      integrate(function(z) z^k * density(z), -Inf, Inf, rel.tol = 1e-11)$value
    }
    mass <- moment(0)
    mu <- moment(1) / mass
    expect_lt(abs(u$scores[i, 1] - mu), 1e-7)
    expect_lt(abs(u$cov[1, 1, i] - (moment(2) / mass - mu^2)), 1e-7)
  }
})

test_that("two fitted axes reproduce the joint posterior on a Cartesian grid", {
  skip_on_cran()
  set.seed(5)
  n <- 50L
  L <- cbind(c(1.2, .8, .6, .9, .5, .7), c(0, .7, -.5, .4, .8, -.6))
  eta <- matrix(rnorm(n * 2L), n) %*% t(L) +
    matrix(c(0, .3, -.2, .5, -.5, 0), n, 6L, byrow = TRUE)
  Y <- matrix(rbinom(n * 6L, 1, plogis(eta)), n)
  dat <- data.frame(unit = factor(rep(seq_len(n), each = 6L)),
                    trait = factor(rep(paste0("t", 1:6), n)), value = as.vector(t(Y)))
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 2, unique = FALSE),
    data = dat, trait = "trait", unit = "unit", family = binomial(),
    control = gllvmTMBcontrol(se = FALSE, loading_ridge = .75, aghq = 9L,
                              aghq_multistart = FALSE, n_init = 1L)
  ))
  expect_true(fit$aghq$used)
  expect_true(fit$aghq$converged)
  u <- ordination_uncertainty(fit, method = "aghq_conditional")
  expect_gt(max(abs(u$cov[1, 2, ])), .01)
  expect_length(u$nodes, n)
  expect_true(all(u$nodes >= 17L))

  # Direct two-dimensional integration in the original coordinates. Equal
  # rectangle areas cancel in the normalised moments. No mode or Hessian.
  axis <- seq(-9, 9, by = .15)
  z <- as.matrix(expand.grid(axis, axis))
  p <- plogis(sweep(z %*% t(fit$report$Lambda_B), 2, coef(fit), "+"))
  prior <- dnorm(z[, 1]) * dnorm(z[, 2])
  for (i in c(1L, 2L, 7L, n)) {
    w <- prior
    for (j in 1:6) w <- w * dbinom(Y[i, j], 1, p[, j])
    w <- w / sum(w)
    mu <- colSums(z * w)
    V <- crossprod(z, w * z) - tcrossprod(mu)
    expect_lt(max(abs(u$scores[i, ] - mu)), 1e-7)
    expect_lt(max(abs(u$cov[, , i] - V)), 1e-7)
  }
})
