# Issue #1246. See fixtures/gllvmjl-parity/gen-w50-rrr.jl for the live Julia
# reference. Compare Lambda B', never the arbitrary scales or signs of its factors.
w50_rrr_data <- function(name = "poisson", grouped = FALSE) {
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", paste0("data-xcov-", name, ".csv")))
  Y <- matrix(d$y, 5, dimnames = list(unique(d$trait), NULL))
  X <- as.matrix(d[!duplicated(d$site), c("x1", "x2")])
  rownames(X) <- NULL
  N <- NULL
  if (grouped) {
    N <- 2 + outer(seq_len(nrow(Y)), seq_len(ncol(Y)), "+") %% 3
    Y <- Y + Y[, c(ncol(Y), seq_len(ncol(Y) - 1L))]
  }
  list(Y = Y, X = X, N = N,
       family = if (name == "poisson") poisson() else binomial())
}

test_that("rank one with two predictors matches three GLLVModels.jl fits", {
  refs <- list(
    list(-1035.9810359405633,
         c(.9185978372, .4071169159, .0516696223, .6325246888, .1874889707),
         c(.6814564464, .3377651814, .5821216355, .5557149809, .3907827459,
           -.3970713940, -.1968091903, -.3391909351, -.3238042920, -.2277014921),
         c(.8514277059, .8799335931, .4187752576, .7805650272, .6495226961)),
    list(-327.8073584578806,
         c(.2727446449, .0101327573, -.2911334747, .2742912243, -.1042080562),
         c(.1936865555, .3939565130, .3738143804, .4551704298, .2618881832,
           -.2311391859, -.4701347880, -.4460978273, -.5431854696, -.3125287727),
         c(.4105593477, .2175116181, .1801222013, .2285410645, .2764793623)),
    list(-564.1142633820854,
         c(-.5107626674, -.6676788834, -.8990404689, -.5059676869, -.7460215844),
         c(.1218425532, .0601591670, .2720443176, .0889987314, -.0203338976,
           -.0909888299, -.0449252915, -.2031555765, -.0664619233, .0151848225),
         c(.3188334838, .3121014865, .1894480146, .3346137205, .3307995402))
  )
  for (i in seq_along(refs)) {
    d <- w50_rrr_data(if (i == 1) "poisson" else "binomial", grouped = i == 3)
    fit <- do.call(fit_rrr_gllvm, c(d, K = 1))
    ref <- refs[[i]]
    expect_true(fit$converged)
    expect_equal(fit$df, 11)
    expect_lt(abs(fit$loglik - ref[[1]]), 1e-6)
    expect_lt(max(abs(fit$beta - ref[[2]])), 1e-5)
    expect_lt(max(abs(fit$slopes - ref[[3]])), 1e-5)
    expect_equal(fit$slopes, tcrossprod(fit$Lambda, fit$B), tolerance = 1e-12)
    expect_equal(qr(fit$slopes)$rank, 1L)
    x <- d$X[1, , drop = FALSE]
    expect_lt(max(abs(predict_rrr(fit, x) - ref[[4]])), 1e-5)
    z <- predict_rrr(fit, d$X, type = "scores")
    expect_equal(z, d$X %*% fit$B)
    expect_equal(predict_rrr(fit, d$X, "link"), fit$beta + tcrossprod(fit$Lambda, z))
    mu <- predict_rrr(fit, d$X, "mean")
    ll <- switch(i, dpois(d$Y, mu, log = TRUE), dbinom(d$Y, 1, mu, log = TRUE),
                 dbinom(d$Y, d$N, mu, log = TRUE))
    expect_equal(fit$loglik, sum(ll), tolerance = 1e-12)
  }
})

test_that("rank zero is the intercept MLE and full rank recovers separate GLMs", {
  for (d in list(w50_rrr_data(), w50_rrr_data("binomial", TRUE))) {
    null <- do.call(fit_rrr_gllvm, c(d, K = 0))
    fit <- do.call(fit_rrr_gllvm, c(d, K = 2))
    reduced <- do.call(fit_rrr_gllvm, c(d, K = 1))
    expect_true(null$converged && fit$converged)
    expect_equal(null$df, 5)
    expect_equal(dim(null$B), c(2L, 0L))
    expect_equal(fit$df, 15)
    expect_lt(null$loglik, reduced$loglik)
    expect_lt(reduced$loglik, fit$loglik)
    prob <- if (is.null(d$N)) rowMeans(d$Y) else rowSums(d$Y) / rowSums(d$N)
    expect_equal(null$beta, d$family$linkfun(prob))
    expect_equal(as.vector(predict_rrr(null, d$X)), rep(unname(prob), nrow(d$X)))
    ci <- confint_rrr(fit)
    for (j in seq_len(nrow(d$Y))) {
      y <- d$Y[j, ]
      if (!is.null(d$N)) y <- cbind(y, d$N[j, ] - y)
      g <- glm(y ~ d$X, family = d$family, control = glm.control(epsilon = 1e-12))
      idx <- j + c(0, 5, 10)
      expect_lt(max(abs(ci$estimate[idx] - coef(g))), 1e-5)
      expect_lt(max(abs(ci$std.error[idx] - sqrt(diag(vcov(g))))), 1e-5)
    }
    padded <- do.call(fit_rrr_gllvm, c(d, K = 3))
    expect_equal(padded$df, fit$df)
    expect_equal(dim(padded$B), c(2L, 3L))
    expect_equal(padded$slopes, fit$slopes)
  }
})

test_that("two axes match Julia and Wald errors match an independent numerical Hessian", {
  d <- w50_rrr_data()
  X <- with(as.data.frame(d$X), cbind(x1, x2, interaction = x1 * x2, square = x1^2))
  fit <- fit_rrr_gllvm(d$Y, X, 2)
  expect_true(fit$converged)
  expect_equal(fit$df, 19)
  expect_lt(abs(fit$loglik + 999.152438188685), 1e-6)
  expect_lt(max(abs(fit$beta - c(.8476339924, .5807772472, -.0471602782,
                                 .6807488977, .3312743475))), 1e-5)
  expect_lt(max(abs(fit$slopes - c(
    .4817774572, .5146474357, .3819835752, .6987055213, .5817714687,
    -.3689539495, -.2189676226, -.3092652824, -.4068209163, -.2754394081,
    .1230336292, -.1255523082, .1221016393, -.0097428947, -.1009766487,
    .1396179889, -.3270045029, .1561908793, -.1461775832, -.2937781380
  ))), 1e-5)

  # Work in original units and anchor on columns 1 and 2, independently of
  # the fitter's orthogonal basis. Differentiate the scalar likelihood and
  # the mapping to the full 25 coefficients by central differences.
  A <- fit$slopes[, 1:2]
  theta <- c(fit$beta, A, qr.solve(A, fit$slopes[, 3:4]))
  coef_at <- function(b) {
    A <- matrix(b[6:15], 5)
    c(b[1:15], A %*% matrix(b[16:19], 2))
  }
  nll <- function(b) {
    eta <- matrix(coef_at(b), 5) %*% t(cbind(1, X))
    -sum(dpois(d$Y, exp(eta), log = TRUE))
  }
  H <- optimHess(theta, nll, control = list(ndeps = rep(1e-4, 19)))
  J <- apply(diag(19) * 1e-5, 2, function(h) (coef_at(theta + h) - coef_at(theta - h)) / 2e-5)
  se <- sqrt(diag(J %*% solve(H, t(J))))
  ci <- confint_rrr(fit, level = .9)
  expect_equal(ci$term, rep(c("(Intercept)", colnames(X)), each = 5))
  expect_equal(ci$response, rep(rownames(d$Y), 5))
  expect_lt(max(abs(ci$std.error - se)), 1e-5)
  expect_equal(ci$conf.low, ci$estimate - qnorm(.95) * ci$std.error)
  expect_equal(ci$conf.high, ci$estimate + qnorm(.95) * ci$std.error)
})

test_that("units, row order and changes of axis basis preserve estimable effects", {
  d <- w50_rrr_data("binomial", TRUE)
  fit <- do.call(fit_rrr_gllvm, c(d, K = 1))
  s <- rev(seq_len(nrow(d$X)))
  t <- c(3, 2, 5, 4, 1)
  X <- d$X[s, ]
  X[, 1] <- X[, 1] * 1e6 + 3e6
  X[, 2] <- X[, 2] * -1e-4
  alt <- fit_rrr_gllvm(d$Y[t, s], X, 1, binomial(), d$N[t, s])
  expect_true(alt$converged)
  expect_equal(alt$loglik, fit$loglik, tolerance = 1e-10)
  expect_equal(predict_rrr(alt, X), predict_rrr(fit, d$X)[t, s], tolerance = 1e-7)
  expect_equal(alt$slopes[, 1] * 1e6, fit$slopes[t, 1], tolerance = 1e-7)
  expect_equal(alt$slopes[, 2] * -1e-4, fit$slopes[t, 2], tolerance = 1e-7)
  se <- matrix(confint_rrr(fit)$std.error, 5)
  alt_se <- matrix(confint_rrr(alt)$std.error, 5)
  expect_equal(alt_se[, 2] * 1e6, se[t, 2], tolerance = 1e-7)
  expect_equal(alt_se[, 3] * 1e-4, se[t, 3], tolerance = 1e-7)
  changed <- fit
  changed$B <- -2 * fit$B
  changed$Lambda <- fit$Lambda / -2
  expect_equal(predict_rrr(changed, d$X), predict_rrr(fit, d$X))
})

test_that("null fits estimate only intercepts and boundary fits withhold intervals", {
  d <- w50_rrr_data()
  null <- fit_rrr_gllvm(d$Y, matrix(1, ncol(d$Y)), 0)
  ci <- confint_rrr(null)
  expect_equal(nrow(ci), 5L)
  expect_equal(ci$std.error, unname(1 / sqrt(rowSums(d$Y))))
  short <- fit_rrr_gllvm(d$Y, d$X, 1, iterations = 1)
  sep <- fit_rrr_gllvm(rbind(0:1, 1:0), matrix(0:1), 1, binomial())
  collapse <- fit_rrr_gllvm(matrix(2, 3, nrow(d$X)), d$X, 1)
  for (bad in list(short, sep, collapse)) {
    expect_false(bad$converged)
    expect_error(confint_rrr(bad), "converged")
  }
  fit <- fit_rrr_gllvm(d$Y, d$X, 1)
  expect_error(confint_rrr(fit, level = 1), "level")
  fit$weight[] <- 0
  expect_error(confint_rrr(fit), "singular")
})

test_that("grouped trials respect response and site labels wherever supplied", {
  d <- w50_rrr_data("binomial", TRUE)
  rownames(d$N) <- rownames(d$Y)
  sites <- paste0("s", seq_len(ncol(d$Y)))
  rownames(d$X) <- colnames(d$Y) <- colnames(d$N) <- sites
  expect_true(do.call(fit_rrr_gllvm, c(d, K = 1))$converged)
  expect_error(fit_rrr_gllvm(d$Y, d$X, 1, binomial(), d$N[5:1, ]), "labels")
  expect_error(fit_rrr_gllvm(d$Y, d$X, 1, binomial(), d$N[, rev(sites)]), "labels")
  expect_error(fit_rrr_gllvm(d$Y, d$X[rev(sites), ], 1, binomial(), d$N), "labels")
  expect_error(fit_rrr_gllvm(unname(d$Y), d$X, 1, binomial(), d$N[, rev(sites)]), "labels")
})

test_that("invalid matrix fits and predictions give a concrete next step", {
  d <- w50_rrr_data("binomial")
  X <- d$X
  Y <- d$Y
  for (K in list(-1, 6, 1.5, TRUE, NA, c(1, 2))) {
    expect_error(fit_rrr_gllvm(Y, X, K), "Choose a whole number")
  }
  for (bad in list(Y + .5, Y - 1, c(Y), replace(Y, 1, NA), replace(Y, 1, Inf))) {
    expect_error(fit_rrr_gllvm(bad, X, 1), "Pass non-negative")
  }
  for (bad in list(Y - 1, Y + .5, Y[, -1], replace(Y, 1, Inf))) {
    expect_error(fit_rrr_gllvm(Y, X, 1, binomial(), bad), "Use whole numbers")
  }
  expect_error(fit_rrr_gllvm(Y, X, 1, mask = Y == 0), "without a mask")
  expect_error(fit_rrr_gllvm(Y, X, 1, N = Y), "omit N")
  expect_error(fit_rrr_gllvm(Y + 1, X, 1, binomial()), "Use whole numbers")
  expect_error(fit_rrr_gllvm(Y * 0, X, 1), "all-zero")
  expect_error(fit_rrr_gllvm(Y, X, 1, binomial(), Y), "no failures")
  expect_error(fit_rrr_gllvm(Y, X, 1, gaussian()), "logit link")
  expect_error(fit_rrr_gllvm(Y, X, 1, binomial("probit")), "logit link")
  expect_error(fit_rrr_gllvm(Y, X, 1, iterations = 0), "positive integer")
  expect_error(fit_rrr_gllvm(Y, X, 1, g_tol = Inf), "positive finite")
  expect_error(fit_rrr_gllvm(Y, t(X), 1), "Supply the rows")
  expect_error(fit_rrr_gllvm(Y, replace(X, 1, NaN), 1), "Supply the rows")
  expect_error(fit_rrr_gllvm(Y, cbind(X, 1), 1), "Drop constant")
  expect_error(fit_rrr_gllvm(Y, cbind(X, X[, 1]), 1), "Remove redundant")
  fit <- fit_rrr_gllvm(Y, X, 1, binomial())
  expect_error(predict_rrr(fit, X[, 2:1]), "column order")
  expect_error(predict_rrr(fit, X[, 1]), "column order")
  expect_error(predict_rrr(fit, X, "prob"), "Choose")
  expect_equal(dim(predict_rrr(fit, X[1, , drop = FALSE])), c(5L, 1L))
})

# No random site term enters fully constrained ordination.
# Symbol     | Fit input | Generating equation  | Check                  | Truth
# beta       | Y, X      | Poisson intercept    | fit$beta               | log(128)
# C          | K = 1     | a b'                 | fit$slopes             | outer(a, b)
# eta        | X         | beta + C X'          | predict_rrr(...,"link")| eta
# mu         | poisson() | exp(eta)             | predict_rrr(fit, X)    | mu
# pi         | N         | mu / (mu + 128)      | predict_rrr(logit, X)  | pi
test_that("a zero first loading does not trap a deterministic axis at zero", {
  X <- as.matrix(expand.grid(x = c(-1, 1), y = c(-1, 1), z = c(-1, 1)))
  a <- c(0, 1, -1, 1)
  b <- log(2) * c(1, 2, 0)
  C <- outer(a, b)
  eta <- log(128) + tcrossprod(C, X)
  mu <- round(exp(eta))
  # Every cell attains its individual maximum at these coefficients.
  fit <- fit_rrr_gllvm(mu, X, K = 1)
  logit <- fit_rrr_gllvm(mu, X, K = 1, family = binomial(), N = mu + 128)
  expect_true(fit$converged && logit$converged)
  expect_lt(max(abs(fit$slopes - C)), 1e-7)
  expect_lt(max(abs(logit$slopes - C)), 1e-7)
  expect_lt(max(abs(predict_rrr(fit, X, "link") - eta)), 1e-7)
  expect_lt(max(abs(predict_rrr(logit, X) - mu / (mu + 128))), 1e-7)
  # A separate seeded recovery check on 24 sites.
  withr::local_seed(1246)
  sites <- rep(seq_len(8), 3)
  Y <- matrix(rpois(4 * length(sites), mu[, sites]), 4)
  noisy <- fit_rrr_gllvm(Y, X[sites, ], K = 1)
  expect_true(noisy$converged)
  expect_lt(max(abs(noisy$beta - log(128))), .12)
  expect_lt(max(abs(noisy$slopes - C)), .12)
  expect_lt(max(abs(predict_rrr(noisy, X) / mu - 1)), .2)
})

test_that("zero trials contribute nothing and new-site predictions guard the inverse link", {
  d <- w50_rrr_data("binomial", TRUE)
  d$N[, 1] <- d$Y[, 1] <- 0
  fit <- do.call(fit_rrr_gllvm, c(d, K = 1))
  subset <- fit_rrr_gllvm(d$Y[, -1], d$X[-1, ], 1, binomial(), d$N[, -1])
  expect_true(fit$converged && subset$converged)
  expect_lt(abs(fit$loglik - subset$loglik), 1e-7)
  expect_lt(max(abs(fit$slopes - subset$slopes)), 1e-5)
  po <- w50_rrr_data()
  count <- do.call(fit_rrr_gllvm, c(po, K = 1))
  X <- rbind(c(1e4, 0), c(-1e4, 0))
  expect_gt(min(abs(predict_rrr(count, X, "link"))), 30)
  expect_equal(as.vector(predict_rrr(count, X)), rep(exp(c(30, -30)), each = 5))
})
