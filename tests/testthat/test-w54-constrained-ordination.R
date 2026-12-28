# #1246. Regenerate with fixtures/gllvmjl-parity/gen-w54-constrained.jl
# at GLLVModels.jl 75a7a9e1. The axes can change sign between optimisers.
# Compare Lambda B', the first K columns of Lambda Lambda', and the
# loading-oriented scores. All six fits converged with positive Hessians.
w54_reference <- list(
  poisson = list(
    loglik = -919.3262406,
    dispersion = NaN,
    beta = c(0.4551289293, 0.5018685145, -0.1342544854, 0.3898116241, 0.3084908254),
    effects = c(0.6924646643, -0.02847451892, 0.4983046441, 0.5216641926, -0.03377436634,
                -0.4707161223, 0.01935609977, -0.3387321287, -0.3546112294, 0.02295877259),
    shared = c(0.9430445153, -0.03877849698, 0.6786244639, 0.7104370533, -0.04599618229),
    eta = c(0.8181005457, 0.4869429267, 0.1269435966, 0.663254162, 0.2907871981),
    scores = 0.3737718316,
    se = c(0.1415421818, 0.1709118202)
  ),
  rank2 = list(
    loglik = -830.6348875,
    dispersion = NaN,
    beta = c(0.4587328568, 0.2294377137, -0.1829317099, 0.2301434848, -0.2222681535),
    effects = c(0.6037079358, 0.1890425008, 0.3662438117, 0.7034050815, 0.2792968411,
                -0.4175555189, -0.2105091153, -0.2291738843, -0.5613125904, -0.3074616084),
    shared = c(1.075479992, -0.4398069295, 0.8874847482, 0.524765224, -0.6152119292,
               -0.4398069295, 0.4642511963, -0.4490027881, 0.05212633502, 0.6590997336),
    eta = c(1.094967747, -1.382465637, 0.751196791, -0.7271391709, -2.523113154),
    scores = c(1.403081112, -2.198273937),
    se = c(0.1459873364, 0.142760287)
  ),
  grouped = list(
    loglik = -861.6578319,
    dispersion = NaN,
    beta = c(-0.6699770347, -0.9536585675, -1.58903066, -0.9651947361, -1.18170645),
    effects = c(1.258814188, -0.087797008, 0.5665196446, 0.6976768313, -0.1018787658,
                -0.925437775, 0.06454540194, -0.4164861537, -0.512908498, 0.0748978358),
    shared = c(4.229755057, -0.2950076684, 1.903568735, 2.344271405, -0.3423239339),
    eta = c(0.2050996799, -1.014691497, -1.195209114, -0.4801980184, -1.252528448),
    scores = 0.4254891779,
    se = c(0.2526353632, 0.1466225962)
  ),
  nbinom2 = list(
    loglik = -843.6503582,
    dispersion = 0.8743669041,
    beta = c(0.7457843812, 0.4309795054, -0.2310994381, 0.4512592736, -0.02495294275),
    effects = c(0.7706947904, 0.2634244765, 0.7642045235, 0.5073672144, 0.6600714123,
                -0.4604996832, -0.1573993875, -0.4566216683, -0.3031581949, -0.3944008446),
    shared = c(0.08976632519, 0.03068224609, 0.0890103743, 0.05909536554, 0.07688151754),
    eta = c(-0.5596863327, -0.01523207356, -1.525576366, -0.4081639998, -1.143040036),
    scores = -4.357229249,
    se = c(0.1475050749, 1.326338174)
  ),
  gamma = list(
    loglik = -727.0585453,
    dispersion = 3.818692488,
    beta = c(0.1975178894, 0.3732573133, 0.5882806611, 0.7504718214, 1.022446735),
    effects = c(0.05071863532, 0.03739333084, 0.02431878238, 0.02336129755, 0.01622241844,
                0.1660203496, 0.1224018316, 0.0796041283, 0.07646993581, 0.05310181483),
    shared = c(0.8843957741, 0.6520385174, 0.4240537671, 0.4073578223, 0.2828750857),
    eta = c(0.9291809183, 0.9126905519, 0.9391014958, 1.087480056, 1.256470063),
    scores = 0.7780146615,
    se = c(0.1092315322, 0.1216067752)
  ),
  beta = list(
    loglik = 211.4827757,
    dispersion = 11.31595155,
    beta = c(-0.2405188211, -0.1082754322, 0.1067128962, 0.216427475, 0.4078416828),
    effects = c(0.1058278852, 0.0874560302, 0.06229953941, 0.03199152579, 0.0319766751,
                0.08022429475, 0.0662972555, 0.04722702909, 0.02425161941, 0.02424036164),
    shared = c(0.7124580065, 0.5887743936, 0.4194150301, 0.2153744134, 0.2152744351),
    eta = c(0.2200782621, 0.2723614136, 0.3778605818, 0.3556649117, 0.5470144845),
    scores = 0.5456844118,
    se = c(0.1047383599, 0.1259788539)
  )
)

w54_panel <- function(which) {
  read_panel <- function(file) {
    utils::read.csv(test_path("fixtures", "gllvmjl-parity", paste0("data-", file, ".csv")))
  }
  raw <- read_panel("xcov-poisson")
  X <- as.matrix(raw[seq(1, 500, 5), c("x1", "x2")])
  rownames(X) <- NULL
  family <- switch(which, rank2 = "poisson", grouped = "binomial", which)
  data <- switch(which,
    binomial = read_panel("xcov-binomial"),
    nbinom2 = read_panel("xcov-nbinom2"),
    gamma = read_panel("cl-gamma"),
    beta = read_panel("cl-beta"),
    raw
  )
  Y <- matrix(data$y[1:500], 5, 100)
  N <- NULL
  if (which == "grouped") {
    N <- 4 + (row(Y) + col(Y)) %% 4
    Y <- pmin(Y, N)
  }
  list(Y = Y, X = X, family = family, K = if (which == "rank2") 2L else 1L, N = N)
}

for (case in names(w54_reference)) {
  test_that(paste("concurrent ordination matches Julia for", case), {
    ref <- w54_reference[[case]]
    data <- w54_panel(case)
    fit <- do.call(fit_concurrent_gllvm, data)
    expect_true(fit$converged)
    expect_lt(abs(fit$loglik - ref$loglik), 1e-6)
    expect_equal(fit$dispersion, ref$dispersion, tolerance = 1e-5)
    expect_lt(max(abs(fit$beta - ref$beta)), 1e-5)
    effects <- tcrossprod(fit$Lambda, fit$B)
    shared <- tcrossprod(fit$Lambda)[, seq_len(data$K), drop = FALSE]
    expect_lt(max(abs(effects - ref$effects)), 1e-5)
    expect_lt(max(abs(shared - ref$shared)), 1e-5)
    expect_lt(max(abs(getLV_constrained(fit)[1, ] - ref$scores)), 1e-5)
    eta <- predict_constrained(fit, type = "link")
    expect_lt(max(abs(eta[, 1] - ref$eta)), 1e-5)
    expect_equal(eta, fit$beta + fit$Lambda %*% t(getLV_constrained(fit, rotate = FALSE)))
    mu <- if (fit$link == "logit") plogis(eta) else exp(eta)
    expect_equal(predict_constrained(fit), mu)
    ci <- confint_constrained(fit)
    expect_true(ci$pd_hessian)
    expect_length(ci$term, fit$nparams)
    expect_lt(max(abs(ci$se[match(c("beta[1]", "B[1,1]"), ci$term)] - ref$se)), 2e-5)
    if (!is.nan(ref$dispersion)) {
      j <- fit$nparams
      expect_equal(ci$term[j], "dispersion")
      expect_equal(ci$upper[j], fit$dispersion * exp(qnorm(.975) * ci$se[j]))
    }
  })
}

test_that("an independent Poisson mode solve recovers the site integral", {
  Y <- matrix(c(4, 1, 0, 5, 1, 2), 2)
  X <- cbind(1:3, c(-1, 1, 0))
  L <- matrix(c(.55, -.4))
  beta <- c(.3, -.2)
  B <- matrix(c(.45, -.25))
  ll <- function(L, B, X = cbind(1:3, c(-1, 1, 0))) {
    constrained_marginal_loglik_laplace(Y, X, beta, L, B, "poisson")
  }
  independent <- function(B) sum(vapply(1:3, function(i) {
    eta <- function(u) beta + drop(L) * (sum(X[i, ] * B) + u)
    score <- function(u) sum(L * (Y[, i] - exp(eta(u)))) - u
    u <- uniroot(score, c(-20, 20), tol = 1e-12)$root
    mu <- exp(eta(u))
    sum(dpois(Y[, i], mu, log = TRUE)) - (u^2 + log1p(sum(mu * L^2))) / 2
  }, numeric(1)))
  expect_equal(ll(L, B), independent(B), tolerance = 1e-10)
  expect_equal(ll(L, B * 0), independent(B * 0), tolerance = 1e-10)
  expect_equal(ll(L, B * 0), ll(L, B, X * 0))
  expect_equal(ll(L * 0, B), sum(dpois(Y, exp(beta), log = TRUE)))
  expect_equal(ll(-L, -B), ll(L, B))
  # A simultaneous rotation also preserves the marginal beyond rank one.
  L <- cbind(L, c(.25, .3))
  B <- cbind(B, c(.1, .2))
  Q <- matrix(c(.6, .8, -.8, .6), 2)
  expect_equal(ll(L, B), ll(L %*% Q, B %*% Q), tolerance = 1e-10)
})

test_that("analytic Laplace scores include implicit modes and log dispersion", {
  for (case in c("poisson", "grouped", "nbinom2", "gamma", "beta")) {
    a <- w54_panel(case)
    Y <- a$Y[1:3, 1:6]
    N <- if (!is.null(a$N)) a$N[1:3, 1:6]
    d <- .co_data(Y, a$X[1:6, ], a$family, 2L, N, 100L, 1e-10)
    par <- c(.1, -.2, .25, .4, -.3, .2, -.15, .25, .7, -.4, .05, .3,
             if (!is.null(d$disp)) log(3))
    numeric_score <- vapply(seq_along(par), function(j) {
      step <- numeric(length(par))
      step[j] <- 1e-5
      (.co_eval(d, par + step)$loglik - .co_eval(d, par - step)$loglik) / 2e-5
    }, numeric(1))
    expect_lt(max(abs(numeric_score - .co_eval(d, par)$gradient)), 1e-6)
  }
})

test_that("unstable axes and incomplete mode searches cannot give Wald limits", {
  a <- w54_panel("binomial")
  # Julia exhausted its budget on this panel, reporting a positive
  # Hessian despite B diverging as the loadings collapsed.
  fit <- do.call(fit_concurrent_gllvm, a)
  expect_false(fit$converged)
  expect_true(all(is.na(confint_constrained(fit)$se)))
  a <- w54_panel("poisson")
  short <- do.call(fit_constrained_gllvm, c(a, iterations = 1))
  expect_false(short$converged)
  expect_true(all(is.na(confint_constrained(short)$lower)))
  expect_error(do.call(fit_constrained_gllvm, c(a, newton_maxiter = 1)), "site mode")
  a$Y[] <- 1
  expect_error(do.call(fit_constrained_gllvm, a), "axis|rank")
})

test_that("Julia's predictor and mean bounds keep fixed extreme densities finite", {
  ll <- function(family, y, b, r = NULL) {
    constrained_marginal_loglik_laplace(matrix(y), matrix(0), b,
      matrix(0), matrix(0), family, dispersion = r)
  }
  expect_equal(ll("binomial", 0, 40), dbinom(0, 1, 1 - 1e-12, log = TRUE))
  expect_equal(ll("poisson", 1, -50), dpois(1, 1e-12, log = TRUE))
  expect_equal(ll("poisson", 1, 50), dpois(1, exp(30), log = TRUE))
  expect_equal(ll("beta", .3, -15, 5), dbeta(.3, 5e-6, 5 - 5e-6, log = TRUE))
})

test_that("observed-site predictions respect grouped trials and site order", {
  a <- w54_panel("grouped")
  rownames(a$Y) <- rownames(a$N) <- paste0("bird", 1:5)
  colnames(a$Y) <- colnames(a$N) <- rownames(a$X) <- paste0("site", 1:100)
  fit <- do.call(fit_concurrent_gllvm, a)
  j <- c(8, 4, 10, 1)
  Y <- a$Y[, j]
  X <- a$X[j, ]
  N <- a$N[, j]
  expect_equal(getLV_constrained(fit, Y, X, N = N),
               getLV_constrained(fit)[j, , drop = FALSE])
  mu <- predict_constrained(fit)
  expect_identical(dimnames(mu), dimnames(a$Y))
  expect_equal(predict_constrained(fit, Y, X, N = N, type = "mean"), mu[, j])
  expect_true(all(mu > 0 & mu < 1))
  expect_error(predict_constrained(fit, Y, X), "trial")
  expect_error(predict_constrained(fit, Y, X, N = N[, 4:1]), "labels")
  expect_error(predict_constrained(fit, Y, X[, 2:1], N = N), "predictor")
  expect_error(getLV_constrained(fit, Y[5:1, ], X, N = N[5:1, ]), "response")
  expect_error(getLV_constrained(fit, X = X), "together")
  expect_error(getLV_constrained(fit, rotate = NA), "rotate")
  expect_error(predict_constrained(fit, type = "marginal"), "type")
  expect_equal(fit$nparams, 12)
  expect_equal(fit$loglik, constrained_marginal_loglik_laplace(
    a$Y, a$X, fit$beta, fit$Lambda, fit$B, "binomial", a$N
  ), tolerance = 1e-10)
})

test_that("the optimiser returns original-scale slopes, intercepts and intervals", {
  a <- w54_panel("poisson")
  fit <- do.call(fit_constrained_gllvm, a)
  # An affine change to both gradients and a site permutation.
  shift <- c(3, -2)
  scale <- c(30, .01)
  j <- 100:1
  X <- sweep(sweep(a$X[j, ], 2, scale, "*"), 2, shift, "+")
  other <- fit_concurrent_gllvm(a$Y[, j], X, "poisson", 1)
  expect_true(other$converged)
  expect_equal(fit$loglik, other$loglik, tolerance = 1e-9)
  effects <- tcrossprod(other$Lambda, other$B)
  expect_equal(tcrossprod(fit$Lambda, fit$B), sweep(effects, 2, scale, "*"),
               tolerance = 1e-5)
  expect_equal(fit$beta, other$beta + drop(effects %*% shift), tolerance = 1e-5)
  expect_equal(predict_constrained(fit)[, j], predict_constrained(other), tolerance = 1e-5)
  ci <- confint_constrained(fit, parm = "B")
  ci2 <- confint_constrained(other, parm = "B")
  expect_equal(ci$se, ci2$se * scale, tolerance = 1e-5)
  # Differentiate the likelihood on the original scale, independently
  # of the fit's standardisation Jacobian.
  d <- .co_data(a$Y, a$X, "poisson", 1, NULL, 100, 1e-9)
  p <- c(fit$beta, fit$Lambda, fit$B)
  H <- optimHess(p, function(x) -.co_eval(d, x)$loglik,
                 control = list(ndeps = rep(1e-4, length(p))))
  expect_equal(confint_constrained(fit)$se, sqrt(diag(solve(H))), tolerance = 1e-5)
  sel <- confint_constrained(fit, level = .9, parm = c("B[2,1]", "beta", "beta[1]"))
  expect_identical(sel$term, c("B[2,1]", paste0("beta[", 1:5, "]")))
  expect_equal(sel$lower, sel$estimate - qnorm(.95) * sel$se)
  expect_error(confint_constrained(fit, level = 1), "level")
  expect_error(confint_constrained(fit, parm = "B[3,1]"), "selector")
})

test_that("two correlated environmental effects and shared covariance recover together", {
  # Symbol | model input      | draw                  | check            | truth
  # x      | X                | two normal gradients  | design           | corr .4
  # u      | K = 1            | standard normal       | scores - X B     | Var 1
  # beta   | intercepts       | fixed                 | fit$beta         | b
  # L B'   | conditional mean | L times x B           | Lambda B'        | L B'
  # L L'   | shared residual  | L times u             | Lambda Lambda'   | L L'
  set.seed(5401246)
  n <- 350
  x <- rnorm(n)
  X <- cbind(x, .4 * x + sqrt(1 - .4^2) * rnorm(n))
  b <- c(.9, .8, 1, .75)
  L <- matrix(c(.7, -.6, .5, .4))
  B <- matrix(c(.65, -.45))
  u <- rnorm(n)
  eta <- b + tcrossprod(L, X %*% B + u)
  Y <- matrix(rpois(length(eta), exp(eta)), nrow(L))
  fit <- fit_concurrent_gllvm(Y, X, "poisson", 1)
  expect_true(fit$converged)
  expect_lt(max(abs(fit$beta - b)), .15)
  expect_lt(max(abs(tcrossprod(fit$Lambda, fit$B) - tcrossprod(L, B))), .15)
  expect_lt(max(abs(tcrossprod(fit$Lambda) - tcrossprod(L))), .15)
  expect_gt(cor(c(fit$Lambda %*% fit$modes), c(L %*% t(u))), .8)
  expect_gt(cor(c(predict_constrained(fit, type = "link")), c(eta)), .85)
})

test_that("concurrent input errors give an actionable next step", {
  a <- w54_panel("grouped")
  invalid <- function(...) {
    args <- utils::modifyList(a, list(...), keep.null = TRUE)
    expect_error(do.call(fit_concurrent_gllvm, args), "\n> ")
  }
  invalid(Y = as.vector(a$Y))
  invalid(Y = replace(a$Y, 2, NA))
  invalid(X = a$X[-1, ])
  invalid(X = cbind(1, a$X))
  invalid(X = cbind(a$X, a$X[, 1]))
  invalid(X = replace(a$X, 3, Inf))
  invalid(K = 0)
  invalid(K = 6)
  invalid(K = 1.5)
  invalid(K = NA)
  invalid(g_tol = NaN)
  invalid(iterations = -1)
  invalid(newton_tol = 0)
  invalid(newton_maxiter = c(5, 8))
  invalid(family = "gaussian")
  invalid(family = "poisson")
  invalid(family = "poisson", N = NULL, Y = replace(a$Y, 1, .5))
  invalid(family = "nbinom2", N = NULL, Y = replace(a$Y, 1, -1))
  invalid(family = "gamma", N = NULL, Y = replace(a$Y, 1, 0))
  invalid(family = "beta", N = NULL, Y = replace(a$Y / a$N, 1, 1))
  invalid(family = "poisson", N = NULL, Y = a$Y * 0)
  invalid(Y = a$N)
  invalid(Y = a$N + 1)
  invalid(N = t(a$N))
  invalid(N = replace(a$N, 1, 0))
  invalid(N = replace(a$N, 2, 2.1))
  invalid(N = replace(a$N, 3, NA))
  invalid(mask = a$Y > 0)
  ll <- constrained_marginal_loglik_laplace
  Y <- matrix(1, 2, 3)
  X <- matrix(1:3)
  expect_error(ll(Y, X, c(1, 0), c(1, 2), matrix(0), "poisson"), "matrices")
  expect_error(ll(Y, X, 0, matrix(1:2), matrix(0), "poisson"), "dimensions")
  expect_error(ll(Y, X, c(1, 0), matrix(1:2), matrix(1:2), "poisson"), "dimensions")
  expect_error(ll(Y, X, c(1, 0), matrix(1:2), matrix(0), "gamma"), "dispersion")
  expect_error(ll(Y, X, c(1, 0), matrix(1:2), matrix(0), "nbinom2",
                  dispersion = -1), "dispersion")
})

test_that("triangular loading starts keep axes carried by early responses", {
  # The second singular vector points along response 1. Simply removing
  # the upper triangle would erase it, leaving both L[, 2] and B[, 2] zero.
  Y <- rbind(rep(c(1, 2, 1, 2), 10), rep(c(4, 4, 0, 0), 10))
  d <- .co_data(Y, matrix(seq_len(ncol(Y))), "poisson", 2, NULL, 100, 1e-9)
  start <- .co_unpack(d, .co_start(d))
  z <- log(Y + .5)
  expect_equal(tcrossprod(start$Lambda), tcrossprod(z - rowMeans(z)) / ncol(Y),
               tolerance = 1e-12)
  expect_equal(start$Lambda[1, 2], 0)
  expect_equal(qr(start$Lambda)$rank, 2)
  expect_null(.co_information(d, numeric(length(.co_start(d)))))
})

test_that("the one-gradient special case agrees with native TMB", {
  skip_on_cran()
  a <- w54_panel("poisson")
  X <- a$X[, 1, drop = FALSE]
  fit <- fit_constrained_gllvm(a$Y, X, "poisson", 1)
  dat <- utils::read.csv(test_path("fixtures", "gllvmjl-parity", "data-xcov-poisson.csv"))
  dat$trait <- factor(dat$trait)
  dat$site <- factor(dat$site)
  native <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE, lv = ~ x1),
    data = dat, trait = "trait", unit = "site", family = poisson()
  ))
  expect_true(fit$converged)
  expect_equal(native$opt$convergence, 0)
  expect_lt(abs(as.numeric(logLik(native)) - fit$loglik), 1e-5)
  effects <- suppressMessages(extract_lv_effects(native, type = "trait_effect"))
  slopes <- effects$estimate[order(as.character(effects$trait))]
  expect_lt(max(abs(slopes - tcrossprod(fit$Lambda, fit$B))), 1e-4)
  S <- suppressMessages(extract_Sigma(native, level = "unit", part = "shared"))$Sigma
  expect_lt(max(abs(S - tcrossprod(fit$Lambda))), 1e-4)
})
