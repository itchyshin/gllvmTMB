test_that("rank-two adaptive gradients include motion of the nodes", {
  Y <- matrix(rep(c(0, 1, 1, 0, 1), 4), 5)
  x <- sin(seq_len(28))
  for (k in c(4L, 9L)) {
    grid <- .gllvmTMB_aghq_grid(2L, k)
    evaluate <- function(z) {
      .aghq_binary_eval(Y, matrix(z[1:20], 5), matrix(z[21:28], 4), grid)
    }
    result <- evaluate(x)
    numerical <- apply(diag(28) * 1e-5, 2, function(delta) {
      (evaluate(x + delta)$value - evaluate(x - delta)$value) / 2e-5
    })
    expect_equal(c(result$base, result$L), numerical, tolerance = 1e-7)
    null <- evaluate(numeric(28))
    expect_equal(null$value, length(Y) * log(2))
    expect_equal(null$base, 0.5 - Y)
    expect_lt(max(abs(null$L)), 1e-12)
  }
})

test_that("warm modes preserve the re-adapted rule across blocks", {
  # At nine nodes and sixteen responses this crosses the evaluator's
  # node-by-response memory limit, including a partial final block.
  n <- 800L
  p <- 16L
  Y <- matrix(as.integer(seq_len(n * p) %% 7L < 2L), n)
  base <- matrix(sin(seq_len(n * p)), n)
  L <- cbind(seq(-2, 3, length.out = p), cos(seq_len(p)))
  grid <- .gllvmTMB_aghq_grid(2L, 9L)
  old <- .aghq_binary_eval(Y, base - 2, -L, grid)
  cold <- .aghq_binary_eval(Y, base, L, grid)
  warm <- .aghq_binary_eval(Y, base, L, grid, mode = old$mode)
  expect_gt(max(abs(old$mode - cold$mode)), 1)
  expect_equal(warm, cold, tolerance = 1e-9)
  expect_error(.aghq_binary_eval(Y, base, L, grid, mode = old$mode[-1L, ]))
})

test_that("a reduced Bernoulli fit retains the native quadrature objective", {
  set.seed(341)
  n <- 100
  p <- 6
  x <- rep(0:1, each = n / 2)
  L <- cbind(c(1, .4, .8, -.7, .8, .4), c(0, 1, .7, .6, -.6, .7))
  eta <- tcrossprod(matrix(rnorm(2 * n), n), L) + 0.2 * x
  dat <- expand.grid(site = factor(seq_len(n)), species = factor(letters[1:p]))
  dat$x <- rep(x, p)
  dat$y <- rbinom(n * p, 1, plogis(eta))
  fit <- gllvmTMB(
    y ~ 0 + species + species:x + latent(0 + species | site, d = 2, unique = FALSE),
    data = dat, family = binomial(), trait = "species", unit = "site",
    Xcoef_fixed = c("speciesa:x" = 0),
    control = gllvmTMBcontrol(aghq = 4L, aghq_ridge = Inf, se = FALSE)
  )
  expect_true(fit$aghq$converged)
  expect_match(fit$aghq$stop_reason, "fully adapted")
  expect_equal(as.numeric(fit$tmb_obj$fn(fit$opt$par)), fit$opt$objective,
               tolerance = 1e-8)
  expect_equal(length(fit$opt$par), 4 * p - 2)
})

test_that("only a nested release of coefficient zeros is an interior step", {
  make <- function(pinned) {
    x <- c("a", "b", "c")
    list(X_fix_names = x, Xcoef_fixed = list(terms = pinned),
         d_B = 2L, use = list(rr_B = TRUE), tmb_map = list(),
         tmb_data = list(X_fix = diag(3)), opt = list(par = numeric(3 - length(pinned))))
  }
  classify <- function(a, b) .gllvmTMB_anova_classify_step(a, b)$kind
  x <- make(c("a", "b"))
  y <- make("a")
  expect_identical(classify(x, y), "released")
  expect_identical(classify(x, make("c")), "not_nested")
  y$tmb_data$X_fix[1, 1] <- 2
  expect_identical(classify(x, y), "compound")
  y <- make("a")
  y$lambda_constraint <- list(a = 1)
  expect_identical(classify(x, y), "compound")
  y <- make("a")
  y$X_fix_names <- c(y$X_fix_names, "d")
  expect_identical(classify(x, y), "compound")
  y <- make("a")
  y$tmb_map$theta_rr_B <- factor(c(1, NA))
  expect_identical(classify(x, y), "compound")
})
