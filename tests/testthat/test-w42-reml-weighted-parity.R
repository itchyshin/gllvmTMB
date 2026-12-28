## Small numerical checks, not a bias or coverage study.
## Symbol | formula           | draw             | checked via         | truth
## beta   | 0 + trait         | fixed            | X_fix               | b
## z_s    | latent(..., d=1)  | rnorm            | site covariance     | Var = 1
## L      | unique=FALSE      | fixed loadings   | Lambda_B %*% t(L)   | L L'
## e_st   | gaussian()        | rnorm            | sigma_eps^2         | .55^2
## y_st   | poisson/binomial  | rpois/rbinom     | conditional log PMF | g^-1(eta)
.w42_fixture <- function(family) {
  binary <- family == "binomial"
  set.seed(if (binary) 1792L else 4202L)
  n <- if (binary) 60L else 40L
  L <- if (binary) c(1.1, -1.2, 1.1, -1.1, 1.3, -1, 1.2, -1.1) else
    c(.9, -.85, .9, -1, .85, -.9)
  b <- if (binary) 0 else seq(-.2, .2, length.out = length(L))
  d <- expand.grid(trait = factor(paste0("t", seq_along(L))), site = factor(seq_len(n)))
  eta <- rep(rnorm(n), each = length(L)) * L + b
  d$y <- switch(family,
    gaussian = rnorm(nrow(d), eta, .55),
    poisson = rpois(nrow(d), exp(eta)),
    binomial = rbinom(nrow(d), 1, plogis(eta))
  )
  d
}

.w42_formula <- y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE)

test_that("the dense Gaussian calculation matches Julia and direct GLS", {
  ## GLLVModels.jl/test/test_wtier_crosscov.jl, no W loading, pin 896a0a228.
  i <- rep(1:4, 6)
  s <- rep(1:6, each = 4)
  y <- sin(.9 * i + 1.7 * s) + .3 * cos(2.1 * i * s)
  X <- cbind(1, .1 * (i - s))
  S <- tcrossprod(c(.8, -.4, .5, .3)) +
    diag(.6^2 + c(.10, .20, .05, .15) + c(.07, .03, .12, .09))
  V <- kronecker(diag(6), S)
  a <- .w42_gaussian_reml(y, X, V)
  M <- crossprod(X, solve(V, X))
  expect_lt(abs(a$reml + 30.425916489143344), 1e-10)
  expect_lt(abs(a$correction + .5 * log(det(M))), 1e-12)
  expect_equal(a$beta, drop(solve(M, crossprod(X, solve(V, y)))), tolerance = 1e-12)
  expect_equal(a$reml - a$profile_ml, log(2 * pi) + a$correction, tolerance = 1e-12)
  shifted <- .w42_gaussian_reml(y + drop(X %*% c(3, -1)), X, V)
  expect_lt(abs(shifted$reml - a$reml), 1e-10)
  expect_error(.w42_gaussian_reml(y, cbind(X, X[, 2]), V), "Remove redundant")
  expect_error(.w42_gaussian_reml(y, X, -V), "positive definite")
  V[1, 2] <- 5
  expect_error(.w42_gaussian_reml(y, X, V), "symmetric")
})

test_that("finite tail predictors keep their likelihood on the link scale", {
  ## Zero loading reduces this check to the single row's log probability.
  fit <- list(REML = FALSE, report = list(Lambda_B = matrix(0), eta = 40),
              tmb_data = list(y = 0, n_trials = 1, family_id_vec = 1L,
                              n_sites = 1L, trait_id = 0L, site_id = 0L))
  expect_equal(.w42_count_laplace(fit), -40, tolerance = 1e-12)
  fit$report$eta <- -800
  fit$tmb_data$family_id_vec <- 2L
  fit$tmb_data$y <- 1
  expect_equal(.w42_count_laplace(fit), -800, tolerance = 1e-12)
})

test_that("ML, integrated fixed effects and a loading prior use the intended objectives", {
  ridge_sd <- 1.5
  for (family in list(gaussian(), poisson(), binomial())) {
    d <- .w42_fixture(family$family)
    fit <- function(reml, tau = NULL) {
      suppressMessages(gllvmTMB(
        .w42_formula, data = d, family = family, unit = "site", trait = "trait",
        REML = reml, control = gllvmTMBcontrol(
          se = FALSE, aghq = FALSE, loading_ridge = tau, allow_nongaussian_reml = TRUE
        )
      ))
    }
    ml <- fit(FALSE)
    if (family$family == "gaussian") {
      re <- fit(TRUE)
      prior <- fit(TRUE, ridge_sd)
    } else {
      expect_warning(re <- fit(TRUE), "EXPERIMENTAL")
      expect_warning(prior <- fit(TRUE, ridge_sd), "EXPERIMENTAL")
    }
    expect_warning(a <- .w42_reml_audit(ml, re, prior), "penalised MAP")
    expect_true(a$stable)
    expect_identical(a$family, family$family)
    expect_lt(max(abs(a$objective_error)), 1e-6)
    expect_true(all(is.finite(a$logLik)))
    expect_gt(abs(a$logLik[2] - a$logLik[1]), 1e-3)
    expect_gt(a$loading_norm[2], 0)
    expect_lt(a$loading_norm[3], a$loading_norm[2])
    expect_gt(a$prior_penalty, 0)
    penalty <- sum(prior$report$Lambda_B^2) / (2 * ridge_sd^2)
    expect_lt(abs(a$prior_penalty - penalty), 1e-10)
    expect_lt(abs(prior$opt$objective + a$logLik[3] - a$prior_penalty), 1e-7)
    expect_equal(a$shared_variance[, 2], rowSums(re$report$Lambda_B^2))
    expect_gt(max(abs(a$covariance_change)), 1e-5)
    if (family$family == "gaussian") {
      ## Balanced trait means cost one site degree of freedom at every trait.
      scale <- nlevels(d$site) / (nlevels(d$site) - 1)
      expect_lt(max(abs(a$shared_variance[, 2] / a$shared_variance[, 1] - scale)), 1e-4)
      expect_lt(abs(a$residual_variance[2] / a$residual_variance[1] - scale), 1e-4)
      expect_lt(abs(a$gaussian$reml - a$logLik[2]), 1e-7)
      bad <- re
      bad$tmb_data$y[1] <- 0
      expect_error(.w42_reml_audit(ml, bad), "same data")
      bad <- re
      bad$known_sigma_eps <- .25
      expect_error(.w42_reml_audit(ml, bad), "same data")
      expect_error(.w42_reml_audit(ml, ml), "REML")
      expect_error(.w42_reml_audit(ml, re, re), "loading ridge")
      bad <- re
      bad$fit_health$convergence_status <- "boundary"
      expect_false(.w42_reml_audit(ml, bad)$stable)
      bad <- re
      bad$opt$objective <- re$opt$objective + .1
      expect_false(.w42_reml_audit(ml, bad)$stable)
    } else {
      expect_null(a$gaussian)
      expect_true(all(is.na(a$residual_variance)))
      expect_error(gllvmTMB(.w42_formula, data = d, family = family, unit = "site",
                            REML = TRUE), "allow_nongaussian_reml")
    }
    pri <- data.frame(coefficient = "traitt1", mean = 0, sd = 2)
    expect_error(gllvmTMB(.w42_formula, data = d, family = family, unit = "site",
                          REML = TRUE, control = gllvmTMBcontrol(fixed_effect_priors = pri)),
                 class = "gllvmTMB_fixed_prior_unsupported")
  }
})

test_that("Fletcher profiles weighted totals but selects w on unseen blocks", {
  w <- theta <- c(.25, .5, .75)
  fixed <- .w42_weight_grid(-10, -30, w)
  expect_equal(fixed$profile, c(-25, -20, -15))
  expect_equal(fixed$profile_w, .75)
  expect_null(fixed$cv_w)

  ## Each row is one block. The two sources prefer different means.
  a <- -outer(c(.9, 1, 1.1), theta, "-")^2
  b <- -outer(c(.1, 0, -.1), theta, "-")^2
  out <- .w42_weight_grid(a, b, w, blocks = list(1:3, 1:3))
  expect_equal(out$candidate, 1:3)
  expect_equal(out$profile, -3 * w * (1 - w) - .02)
  expect_equal(out$cv_w, .5)
  expect_equal(out$cv, colMeans((a + b) / 2))
  ## A high-leverage block changes the training maximiser when left out.
  ## Unequal source sizes must not change the relative validation weights.
  a[1, ] <- c(0, -30, -60)
  b <- b[c(1, 1, 2, 3), ]
  block <- c(1, 1, 2, 3)
  cv <- .w42_weight_grid(a, b, w, list(1:3, block))
  expect_false(all(cv$fold_candidate[1, ] == cv$candidate))
  manual <- sapply(w, function(v) {
    sum(vapply(1:3, function(k) {
      fit <- which.max(v * colSums(a[-k, ]) + (1 - v) * colSums(b[block != k, ]))
      .5 * (a[k, fit] / 3 + sum(b[block == k, fit]) / 4)
    }, numeric(1)))
  })
  expect_equal(cv$cv, manual)
  expect_equal(cv$cv_w, w[which.max(manual)])
})

test_that("sandwich uses squared weights, paired cross terms and the literal Eq. 10 scale", {
  H <- matrix(2)
  S <- matrix(c(-1, 1))
  equal <- .w42_weight_se(.5, H, H, S, S)
  expect_equal(equal$naive_se, sqrt(.5))
  expect_equal(equal$sandwich_se, .5)
  expect_true(equal$naive_fenced)
  expect_false(equal$weights_flagged)
  expect_true(.w42_weight_se(.5, H, H, S, S, misweighted = TRUE)$weights_flagged)
  skew <- .w42_weight_se(.75, H, H, S, S)
  expect_true(skew$weights_flagged && skew$naive_fenced)
  expect_equal(skew$sandwich_se^2, .3125)
  expect_equal(.w42_weight_se(.75, H, H, S, S, paired = TRUE)$sandwich_se^2, .5)

  H1 <- matrix(c(5, 1, 1, 3), 2)
  H2 <- matrix(c(4, -2, -2, 6), 2)
  S1 <- rbind(c(1, -1), c(2, 3), c(-3, -2))
  S2 <- rbind(c(1, 1), c(-1, -1))
  v <- .w42_weight_se(.3, H1, H2, S1, S2)
  inv <- solve(.3 * H1 + .7 * H2)
  V <- inv %*% (.09 * crossprod(S1) + .49 * crossprod(S2)) %*% inv
  expect_equal(v$sandwich, V, tolerance = 1e-12)
  expect_equal(v$sandwich_se, sqrt(diag(V)), tolerance = 1e-12)
  expect_equal(v$naive_se, sqrt(diag(inv)), tolerance = 1e-12)
  colnames(S1) <- colnames(S2) <- c("a", "b")
  labelled <- .w42_weight_se(.3, H1, H2, S1, S2)
  expect_identical(names(labelled$sandwich_se), c("a", "b"))
  expect_error(.w42_weight_se(.3, H1, H2, S1, S2[, 2:1]), "parameter order")
})

test_that("weighting errors give the next step", {
  for (w in list(0, 1, NA_real_, Inf, c(.1, .1), numeric())) {
    expect_error(.w42_weight_grid(0, 0, w), "strictly between")
  }
  H <- diag(2)
  expect_error(.w42_weight_grid(H, 0, .3), "same candidate")
  expect_error(.w42_weight_grid(matrix(1e308, 2), 0, .3), "scale")
  expect_error(.w42_weight_grid(H, H, .3, list(1:2, 1:3)), "block label")
  expect_error(.w42_weight_grid(H, H, .3, list(1:2, 1:2 + 1)), "same blocks")
  expect_error(.w42_weight_se(c(.1, .9), H, H, H, H), "single")
  expect_error(.w42_weight_se(.5, H, H, H, H[, 1]), "score")
  expect_error(.w42_weight_se(.5, H, H, H, -H[1, , drop = FALSE], paired = TRUE), "align")
  expect_error(.w42_weight_se(.5, H, -H, H, H), "positive definite")
  expect_error(.w42_weight_se(.5, H, H, 1e200 * H, H), "Rescale")
})

test_that("duplicate keys retain species and optional replicate identifiers", {
  d <- expand.grid(site = 1:2, species = c("a", "b"), trait = c("x", "y"))
  expect_identical(.w42_duplicate_keys(d), integer())
  expect_identical(.w42_duplicate_keys(d[, 1:2]), 5:8)
  d <- rbind(d, d[c(1, 1, 7), ])
  d$y <- seq_len(nrow(d))
  expect_identical(.w42_duplicate_keys(d), 9:11)
  d$visit <- c(rep(1, 8), 2, 3, 2)
  expect_identical(.w42_duplicate_keys(d, c("site", "species", "trait", "visit")), integer())
  expect_error(.w42_duplicate_keys(d, c("site", "missing")), "column names")
  d$site[1] <- NA
  expect_error(.w42_duplicate_keys(d), "missing keys")
})

test_that("positive likelihood rows, public nobs and trial counts stay distinct", {
  d <- .w42_fixture("gaussian")
  d$y[c(3, 7)] <- NA_real_
  d$w <- 1
  d$w[c(1, 3, 12)] <- 0
  ctrl <- gllvmTMBcontrol(se = FALSE)
  expect_warning(fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait, data = d, unit = "site", weights = w, control = ctrl,
    missing = miss_control(response = "include")
  )), "weighted objective")
  used <- !is.na(d$y) & d$w > 0
  ref <- suppressMessages(gllvmTMB(
    y ~ 0 + trait, data = d[used, ], unit = "site", control = ctrl
  ))
  expect_equal(nobs(fit), nrow(d) - 2L)
  expect_identical(.w42_effective_nobs(fit), sum(used))
  expect_identical(.w42_effective_nobs(fit), nobs(ref))
  expect_lt(abs(fit$opt$objective - ref$opt$objective), 1e-6)
  expect_lt(max(abs(fit$opt$par - ref$opt$par)), 1e-5)
  expect_error(vcov(fit), class = "gllvmTMB_weighted_inference_unsupported")
  expect_error(logLik(fit), "weighted objective")
  bad <- fit
  bad$tmb_data$weights_i <- c(0, 1)
  expect_error(.w42_effective_nobs(bad), "one weight")
  bad$tmb_data$weights_i <- -fit$tmb_data$weights_i
  expect_error(.w42_effective_nobs(bad), "non-negative")
  bad <- fit
  bad$tmb_data$is_y_observed <- as.character(bad$tmb_data$is_y_observed)
  expect_error(.w42_effective_nobs(bad), "observation flag")

  set.seed(1905)
  d$n <- rep(c(4, 7), length.out = nrow(d))
  d$y <- rbinom(nrow(d), d$n, .4)
  trials <- suppressMessages(gllvmTMB(
    y ~ 0 + trait, data = d, family = binomial(), unit = "site", weights = n, control = ctrl
  ))
  expect_equal(.w42_effective_nobs(trials), nrow(d))
  expect_true(all(trials$tmb_data$weights_i == 1))
  expect_equal(trials$tmb_data$n_trials, d$n)
})

test_that("Fletcher totals reproduce a live weighted Gaussian objective", {
  d <- .w42_fixture("gaussian")
  first <- as.integer(d$site) <= 25
  d$w <- ifelse(first, .3, .7)
  expect_warning(fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait, data = d, unit = "site", weights = w, control = gllvmTMBcontrol(se = FALSE)
  )), "weighted objective")
  ll <- dnorm(d$y, fit$report$eta, fit$report$sigma_eps, log = TRUE)
  profile <- .w42_weight_grid(sum(ll[first]), sum(ll[!first]), .3)
  expect_lt(abs(profile$profile + fit$opt$objective), 1e-7)
  expect_equal(.w42_effective_nobs(fit), nrow(d))
})

test_that("Poisson BIC recovers both fixture ranks and reproduces the Julia likelihoods", {
  ## The second fixture has rank two by construction (fixtures/gllvmjl-parity/gen-data.R).
  path <- test_path("fixtures", "gllvmjl-parity")
  d2 <- read.csv(file.path(path, "data-poisson.csv"))
  d2$trait <- factor(d2$trait)
  d2$site <- factor(d2$site)
  ranks <- integer(2)
  for (k in 1:2) {
    dat <- if (k == 1L) .w42_fixture("poisson") else d2
    sel <- suppressMessages(select_lv(
      .w42_formula, data = dat, d_max = 2L, criterion = "bic", family = poisson(),
      unit = "site", trait = "trait", control = gllvmTMBcontrol(se = FALSE, aghq = FALSE)
    ))
    audit <- .w42_rank_audit(sel, true_d = k)
    expect_true(audit$complete && audit$monotone)
    expect_true(audit$bic_ok && audit$selection_ok)
    expect_true(audit$recovered)
    expect_equal(audit$bic, -2 * sel$table$logLik + sel$table$npar * log(nrow(dat)))
    ranks[k] <- sel$selected_d
  }
  expect_identical(ranks, 1:2)
  ref <- read.csv(file.path(path, "reference.csv"))
  julia <- ref[ref$quantity == "loglik", ]
  ll <- julia$value[match(paste0("poisson_K", 1:2), julia$case)]
  expect_lt(max(abs(sel$table$logLik - ll)), 1e-4)

  bad <- sel
  bad$table$logLik[2] <- bad$table$logLik[1] - .01
  x <- .w42_rank_audit(bad, 2)
  expect_false(x$monotone)
  expect_false(x$bic_ok)
  expect_false(x$selection_ok)
  bad <- sel
  bad$table$pd_hessian[2] <- FALSE
  x <- .w42_rank_audit(bad, 2)
  expect_false(x$complete)
  expect_false(x$recovered)
  bad <- sel
  bad$d_max <- 3L
  expect_error(.w42_rank_audit(bad, 2), "d_max")
  bad <- sel
  bad$fits[[2]]$tmb_data$y[1] <- -1
  expect_error(.w42_rank_audit(bad, 2), "same observed rows")
  expect_error(.w42_rank_audit(sel, 0), "positive integer")
  sel$criterion <- "aic"
  expect_error(.w42_rank_audit(sel, 2), "bic")
})
