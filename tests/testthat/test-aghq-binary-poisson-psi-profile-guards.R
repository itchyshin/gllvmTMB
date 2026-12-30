# These fixtures use exact one-point Gaussian rules or small explicit rules.
# No model fitting, TMB compilation or random-number generation is required.
aghq_guard_error <- function(expr, pattern, guidance, class = NULL) {
  err <- tryCatch(force(expr), error = identity)
  expect_true(inherits(err, "error"))
  if (!inherits(err, "error")) return(invisible(NULL))
  if (!is.null(class)) expect_true(inherits(err, class))
  # cli renders the `>` bullet differently across terminals and cli versions.
  # Check the actual next-step text after removing wrapping and ANSI styling.
  msg <- gsub("[[:space:]]+", " ", cli::ansi_strip(conditionMessage(err)))
  expect_match(msg, pattern, ignore.case = TRUE)
  expect_match(msg, guidance, ignore.case = TRUE)
  invisible(err)
}

aghq_guard_binary <- function() {
  list(Y = matrix(c(1L, 0L, 0L, 1L), 2L),
       base = matrix(c(0.1, -0.2, 0.3, -0.4), 2L),
       L = matrix(c(0.3, -0.2, 0.1, 0.4), 2L),
       grid = list(nodes = matrix(c(0, 0), 1L, 2L), logw = log(2 * pi)))
}

aghq_guard_binary_eval <- function(x) {
  do.call(gllvmTMB:::.aghq_binary_eval, x)
}

aghq_guard_poisson <- function(n = 2L, p = 2L) {
  size <- n * p
  data <- list(n_sites = n, n_traits = p,
               site_id = rep(seq_len(n) - 1L, p),
               trait_id = rep(seq_len(p) - 1L, each = n),
               y = rep(c(0L, 1L, 2L, 3L), length.out = size),
               X_fix = matrix(1, size, 1L), offset_vec = numeric(size))
  par <- c(b_fix = 0.1, rep(0, p), rep(log(0.2), p))
  names(par) <- c("b_fix", rep("theta_rr_B", p), rep("theta_diag_B", p))
  list(data = data, par = par,
       grid = list(nodes = matrix(0, 1L, 1L), logw = log(2 * pi) / 2))
}

aghq_guard_objective <- function(x) {
  gllvmTMB:::.aghq_poisson_unique_objective(x$data, x$par, x$grid)
}

aghq_guard_profile_fit <- function(n = 2L, p = 2L) {
  x <- aghq_guard_poisson(n, p)
  labels <- letters[seq_len(p)]
  structure(list(
    aghq = list(nested_poisson = TRUE, converged = TRUE, ridge_tau = Inf, k = 3L),
    data = data.frame(trait = factor(rep(labels, each = n), levels = labels)),
    trait_col = "trait", tmb_data = x$data,
    opt = list(par = x$par, objective = 4)
  ), class = "gllvmTMB_multi")
}

test_that("binary responses must be complete nonempty binary matrices", {
  x <- aghq_guard_binary()
  for (bad in list(NULL, 0:1, matrix(numeric(), 0L, 2L),
                   matrix(numeric(), 2L, 0L), matrix(c(0, 1, NA, 0), 2L),
                   matrix(c(0, 1, Inf, 0), 2L), matrix(2, 2L, 2L),
                   matrix(0.5, 2L, 2L), matrix("1", 2L, 2L),
                   matrix(1 + 0i, 2L, 2L), data.frame(y = 0:1))) {
    x[["Y"]] <- bad
    # Retain an explicit NULL argument rather than deleting it from do.call.
    if (is.null(bad)) x["Y"] <- list(NULL)
    aghq_guard_error(aghq_guard_binary_eval(x), "binary response", "Supply a complete")
  }
  f <- factor(c(0, 1, 1, 0))
  dim(f) <- c(2L, 2L)
  x$Y <- f
  aghq_guard_error(aghq_guard_binary_eval(x), "binary response", "Supply a complete")
})

test_that("binary predictors, loadings and warm starts preserve dimensions", {
  x <- aghq_guard_binary()
  for (field in c("base", "L", "mode")) {
    for (bad in list(1:4, matrix(0, 4L, 1L), matrix(0, 1L, 2L),
                     matrix(NA_real_, 2L, 2L), matrix(Inf, 2L, 2L),
                     matrix("0", 2L, 2L), matrix(TRUE, 2L, 2L))) {
      z <- x
      z[[field]] <- bad
      pattern <- switch(field, base = "predictor", L = "loading", mode = "mode")
      aghq_guard_error(aghq_guard_binary_eval(z), pattern, "Supply")
    }
  }
  x$mode <- NULL
  expect_true(is.finite(aghq_guard_binary_eval(x)$value))
  x$mode <- matrix(0L, 2L, 2L)
  expect_true(is.finite(aghq_guard_binary_eval(x)$value))
})

test_that("binary quadrature rejects malformed rules before coercion", {
  x <- aghq_guard_binary()
  for (bad in list(NULL, 1, list(), list(nodes = matrix(0, 1L, 2L)),
                   list(nodes = matrix(0, 1L, 2L), logweights = 0))) {
    x["grid"] <- list(bad)
    aghq_guard_error(aghq_guard_binary_eval(x), "quadrature", "Build a two-dimensional")
  }
  x <- aghq_guard_binary()
  for (bad in list(c(0, 0), matrix(0, 2L, 1L), matrix(0, 1L, 3L),
                   matrix(numeric(), 0L, 2L), matrix(c(0, NA), 1L),
                   matrix(c(Inf, 0), 1L), matrix("0", 1L, 2L),
                   array(0, c(1L, 2L, 1L)), data.frame(a = factor(0), b = 0),
                   data.frame(a = 0), data.frame(a = 0, b = 0, c = 0),
                   data.frame(a = numeric(), b = numeric()))) {
    x$grid$nodes <- bad
    aghq_guard_error(aghq_guard_binary_eval(x), "nodes", "Supply one row")
  }
  x <- aghq_guard_binary()
  for (bad in list(numeric(), c(0, 0), NA_real_, NaN, Inf, -Inf,
                   "0", factor(0), TRUE, array(0, c(1L, 1L, 1L)))) {
    x$grid$logw <- bad
    aghq_guard_error(aghq_guard_binary_eval(x), "logw", "Supply one log weight")
  }
  x$grid <- list(nodes = matrix(0, 4L, 2L), logw = matrix(0, 2L, 2L))
  aghq_guard_error(aghq_guard_binary_eval(x), "logw", "Supply one log weight")
})

test_that("binary zero loadings recover independent Bernoulli likelihood and score", {
  x <- aghq_guard_binary()
  x$Y <- x$Y == 1L
  x$L[,] <- 0
  dimnames(x$base) <- list(c("s1", "s2"), c("a", "b"))
  dimnames(x$L) <- list(c("a", "b"), c("u", "v"))
  ans <- aghq_guard_binary_eval(x)
  expected <- -sum(stats::dbinom(x$Y, 1L, stats::plogis(x$base), log = TRUE))
  expect_named(ans, c("value", "base", "L", "mode"))
  expect_equal(ans$value, expected, tolerance = 1e-12)
  expect_equal(ans$base, stats::plogis(x$base) - x$Y, tolerance = 1e-12)
  expect_equal(ans$L, x$L, tolerance = 1e-12)
  expect_equal(ans$mode, matrix(0, 2L, 2L))
  expect_identical(dimnames(ans$base), dimnames(x$base))
  expect_identical(dimnames(ans$L), dimnames(x$L))
})

test_that("binary singleton dimensions, integer inputs and equivalent grid shapes work", {
  x <- list(Y = matrix(1L, 1L, 1L), base = matrix(0L, 1L, 1L),
            L = matrix(c(0L, 0L), 1L, 2L),
            grid = list(nodes = matrix(0L, 1L, 2L),
                        logw = matrix(log(2 * pi), 1L, 1L)))
  ans <- aghq_guard_binary_eval(x)
  expect_equal(ans$value, log(2), tolerance = 1e-12)
  expect_identical(dim(ans$base), c(1L, 1L))
  expect_identical(dim(ans$L), c(1L, 2L))
  expect_identical(dim(ans$mode), c(1L, 2L))
  x$grid$nodes <- data.frame(u = 0, v = 0)
  expect_equal(aghq_guard_binary_eval(x), ans)
  x$mode <- matrix(0L, 1L, 2L)
  expect_identical(aghq_guard_binary_eval(x)$mode, matrix(0, 1L, 2L))
  x$mode <- NULL
  x$Y <- matrix(c(0L, 1L), 2L, 1L)
  x$base <- matrix(c(-1000, 1000), 2L, 1L)
  ans <- aghq_guard_binary_eval(x)
  expect_true(all(is.finite(unlist(ans))))
  expect_equal(ans$value, 0, tolerance = 1e-12)
})

test_that("binary adaptive gradients agree with finite differences and warm starts", {
  x <- aghq_guard_binary()
  x$grid <- list(nodes = as.matrix(expand.grid(u = c(-1, 1), v = c(-1, 1))),
                 logw = rep(log(2 * pi / 4) + 1, 4L))
  ans <- aghq_guard_binary_eval(x)
  for (field in c("base", "L")) {
    gradient <- vapply(seq_along(x[[field]]), function(i) {
      plus <- minus <- x
      plus[[field]][i] <- plus[[field]][i] + 1e-5
      minus[[field]][i] <- minus[[field]][i] - 1e-5
      (aghq_guard_binary_eval(plus)$value - aghq_guard_binary_eval(minus)$value) / 2e-5
    }, numeric(1))
    expect_equal(as.vector(ans[[field]]), gradient, tolerance = 2e-6)
  }
  x$mode <- ans$mode + 0.01
  warm <- aghq_guard_binary_eval(x)
  expect_equal(warm$value, ans$value, tolerance = 1e-10)
  expect_equal(warm$base, ans$base, tolerance = 1e-9)
  expect_equal(warm$L, ans$L, tolerance = 1e-9)
  expect_equal(unname(warm$mode), unname(ans$mode), tolerance = 1e-9)
  x$grid$nodes <- x$grid$nodes[4:1, , drop = FALSE]
  x$grid$logw <- matrix(x$grid$logw[4:1], ncol = 1L)
  expect_equal(aghq_guard_binary_eval(x)$value, ans$value, tolerance = 1e-10)
})

test_that("binary numerical overflow produces actionable errors instead of NaN", {
  x <- aghq_guard_binary()
  x$L[1L, 1L] <- 1e200
  aghq_guard_error(aghq_guard_binary_eval(x), "loading products", "Check the scale")
  x <- aghq_guard_binary()
  x$grid$nodes[,] <- 1e200
  aghq_guard_error(aghq_guard_binary_eval(x), "quadrature mass", "Check the scale")
})

test_that("Poisson data lists and dimensions are checked before allocating cells", {
  x <- aghq_guard_poisson()
  for (bad in list(NULL, 1, list(), data.frame(y = 1))) {
    x$data <- bad
    aghq_guard_error(aghq_guard_objective(x), "Poisson data", "Supply the complete")
  }
  for (field in c("n_sites", "n_traits", "site_id", "trait_id", "y", "X_fix", "offset_vec")) {
    x <- aghq_guard_poisson()
    x$data[[field]] <- NULL
    aghq_guard_error(aghq_guard_objective(x), "Poisson data", "Supply the complete")
  }
  for (field in c("n_sites", "n_traits")) {
    for (bad in list(0, -1L, 1.5, NA_integer_, NaN, Inf, TRUE, "2",
                     integer(), 1:2, matrix(2, 1L), factor(2))) {
      x <- aghq_guard_poisson()
      x$data[[field]] <- bad
      aghq_guard_error(aghq_guard_objective(x), "n_sites", "Set n_sites")
    }
  }
  x <- aghq_guard_poisson()
  x$data$n_sites <- 100000L
  x$data$n_traits <- 100000L
  aghq_guard_error(aghq_guard_objective(x), "too large", "Check the panel")
})

test_that("Poisson IDs must describe a complete zero-based panel", {
  for (field in c("site_id", "trait_id")) {
    for (bad in list(0:2, c(0, 1, 0, 2), c(-1, 0, 1, 0), c(0, 1, 0, NA),
                     c(0, 1, 0, Inf), c(0, 1, 0, 0.5), rep(TRUE, 4L),
                     factor(c(0, 1, 0, 1)), matrix(0:3, 2L),
                     array(0, c(4L, 1L, 1L)))) {
      x <- aghq_guard_poisson()
      x$data[[field]] <- bad
      aghq_guard_error(aghq_guard_objective(x), "site_id or trait_id", "Supply n_sites")
    }
  }
  x <- aghq_guard_poisson()
  x$data$site_id[2L] <- x$data$site_id[1L]
  aghq_guard_error(aghq_guard_objective(x), "duplicated", "Remove duplicate")
  x <- aghq_guard_poisson()
  f <- factor(x$data$site_id)
  dim(f) <- c(4L, 1L)
  x$data$site_id <- f
  aghq_guard_error(aghq_guard_objective(x), "site_id", "Supply n_sites")
})

test_that("Poisson responses, design and offsets reject invalid storage and values", {
  for (bad in list(0:2, c(0, 1, 2, -1), c(0, 1, 2, 0.1), c(0, 1, 2, NA),
                   c(0, 1, 2, Inf), factor(0:3), as.character(0:3),
                   rep(TRUE, 4L), matrix(0:3, 2L), array(0:3, c(4L, 1L, 1L)))) {
    x <- aghq_guard_poisson()
    x$data$y <- bad
    aghq_guard_error(aghq_guard_objective(x), "response", "Supply complete counts")
  }
  for (bad in list(1:4, matrix(1, 3L, 1L), matrix(NA_real_, 4L, 1L),
                   matrix(Inf, 4L, 1L), matrix("1", 4L, 1L),
                   data.frame(a = 1:4), array(1, c(4L, 1L, 1L)))) {
    x <- aghq_guard_poisson()
    x$data$X_fix <- bad
    aghq_guard_error(aghq_guard_objective(x), "X_fix", "Supply a design")
  }
  for (bad in list(numeric(), 1:2, 1:5, NA_real_, Inf, "0", factor(0),
                   matrix(0, 2L, 2L), c(0, 0, 0, NaN))) {
    x <- aghq_guard_poisson()
    x$data$offset_vec <- bad
    aghq_guard_error(aghq_guard_objective(x), "offset_vec", "Use zero")
  }
})

test_that("Poisson sparse designs preserve finite-value validation", {
  skip_if_not_installed("Matrix")
  x <- aghq_guard_poisson()
  expected <- aghq_guard_objective(x)(x$par)
  x$data$X_fix <- Matrix::Matrix(x$data$X_fix, sparse = TRUE)
  expect_equal(aghq_guard_objective(x)(x$par), expected, tolerance = 1e-12)
  for (bad in c(NA_real_, NaN, Inf, -Inf)) {
    x$data$X_fix[1L, 1L] <- bad
    aghq_guard_error(aghq_guard_objective(x), "X_fix", "Supply a design")
  }
})

test_that("Poisson parameter and quadrature layouts cannot be silently recycled", {
  x <- aghq_guard_poisson()
  for (bad in list(NULL, numeric(), unname(x$par), as.character(x$par),
                   matrix(x$par, ncol = 1L), factor(x$par))) {
    z <- x
    z$par <- bad
    aghq_guard_error(aghq_guard_objective(z), "parameter vector", "Supply the fitted")
  }
  for (i in seq_along(x$par)) {
    z <- x
    z$par <- z$par[-i]
    aghq_guard_error(aghq_guard_objective(z), "parameter layout", "Match b_fix")
  }
  z <- x
  names(z$par)[1L] <- NA_character_
  aghq_guard_error(aghq_guard_objective(z), "parameter vector", "Supply the fitted")
  z <- x
  z$data$X_fix <- cbind(z$data$X_fix, 1)
  aghq_guard_error(aghq_guard_objective(z), "b_fix", "Match b_fix")
  for (bad in list(NULL, 1, list(), list(nodes = 0), list(logw = 0))) {
    z <- x
    z$grid <- bad
    aghq_guard_error(aghq_guard_objective(z), "quadrature", "Build a one-dimensional")
  }
  for (bad in list(numeric(), NA_real_, Inf, "1", TRUE, factor(1),
                   matrix(0, 2L, 2L), array(0, c(1L, 1L, 1L)))) {
    z <- x
    z$grid$nodes <- bad
    aghq_guard_error(aghq_guard_objective(z), "nodes", "Supply one-dimensional")
  }
  for (bad in list(numeric(), 1:2, NA_real_, -Inf, "1", TRUE, factor(1),
                   array(0, c(1L, 1L, 1L)))) {
    z <- x
    z$grid$logw <- bad
    aghq_guard_error(aghq_guard_objective(z), "logw", "Supply matching")
  }
  z <- x
  z$grid <- list(nodes = 1:4, logw = matrix(0, 2L, 2L))
  aghq_guard_error(aghq_guard_objective(z), "logw", "Supply matching")
})

test_that("Poisson objective distinguishes structural errors from numerical trial failures", {
  x <- aghq_guard_poisson()
  fn <- aghq_guard_objective(x)
  expect_true(is.function(fn))
  for (bad in list(NULL, x$par[-1L], c(x$par, 0), matrix(x$par, ncol = 1L),
                   as.character(x$par), rev(x$par))) {
    aghq_guard_error(fn(bad), "objective parameter", "Pass the original")
  }
  for (bad in c(NA_real_, NaN, Inf, -Inf, 1000)) {
    trial <- x$par
    trial[1L] <- bad
    expect_identical(fn(trial), Inf)
  }
  for (bad in c(NA_real_, NaN, Inf, 1000)) {
    trial <- x$par
    trial[4L] <- bad
    expect_identical(fn(trial), Inf)
  }
  expect_equal(fn(unname(x$par)), fn(x$par), tolerance = 1e-12)
  trial <- x$par
  trial[4:5] <- -Inf
  expect_true(is.finite(fn(trial)))
})

test_that("zero Poisson variances recover independent counts including singleton panels", {
  for (dims in list(c(1L, 1L), c(1L, 2L), c(3L, 1L), c(2L, 2L))) {
    x <- aghq_guard_poisson(dims[1L], dims[2L])
    x$par[names(x$par) == "theta_diag_B"] <- -Inf
    x$data$offset_vec <- seq_along(x$data$y) / 20
    fn <- aghq_guard_objective(x)
    expected <- -sum(stats::dpois(x$data$y, exp(0.1 + x$data$offset_vec), log = TRUE))
    expect_equal(fn(x$par), expected, tolerance = 2e-7)
    x$grid$nodes <- 0L
    x$grid$logw <- matrix(x$grid$logw, 1L, 1L)
    x$data$n_sites <- as.double(x$data$n_sites)
    x$data$n_traits <- as.double(x$data$n_traits)
    for (field in c("site_id", "trait_id", "y", "offset_vec")) {
      x$data[[field]] <- matrix(as.double(x$data[[field]]), ncol = 1L)
    }
    expect_equal(aghq_guard_objective(x)(x$par), expected, tolerance = 2e-7)
  }
})

test_that("Poisson objective is invariant to observation ordering and scalar offsets", {
  x <- aghq_guard_poisson()
  x$par[2:3] <- c(0.2, -0.1)
  x$data$X_fix[, 1L] <- c(1, 2, 0.5, -1)
  x$data$offset_vec <- c(0.01, -0.02, 0.03, 0.04)
  x$grid <- list(nodes = c(-1, 1), logw = rep(log(2 * pi) / 2 - log(2) + 0.5, 2L))
  original <- aghq_guard_objective(x)(x$par)
  expect_true(is.finite(original))
  perm <- c(4L, 1L, 3L, 2L)
  for (field in c("site_id", "trait_id", "y", "offset_vec")) {
    x$data[[field]] <- x$data[[field]][perm]
  }
  x$data$X_fix <- x$data$X_fix[perm, , drop = FALSE]
  x$grid$nodes <- matrix(x$grid$nodes, ncol = 1L)
  x$grid$logw <- matrix(x$grid$logw, nrow = 1L)
  expect_equal(aghq_guard_objective(x)(x$par), original, tolerance = 1e-10)
  x$data$offset_vec <- 0.1
  scalar <- aghq_guard_objective(x)(x$par)
  x$data$offset_vec <- rep(0.1, 4L)
  expect_equal(aghq_guard_objective(x)(x$par), scalar, tolerance = 1e-12)
})

test_that("Poisson objective accepts an empty fixed-effect block and integer parameters", {
  x <- aghq_guard_poisson(1L, 1L)
  x$data$X_fix <- matrix(numeric(), 1L, 0L)
  x$par <- c(theta_rr_B = 0L, theta_diag_B = 0L)
  fn <- aghq_guard_objective(x)
  expect_true(is.finite(fn(x$par)))
  expect_equal(fn(x$par), fn(as.double(x$par)), tolerance = 1e-12)
})

test_that("Poisson fit validates node order, initial result and optional controls", {
  x <- aghq_guard_poisson()
  run <- function(opt = list(par = x$par), k = 3L, control = list()) {
    gllvmTMB:::.aghq_poisson_unique_fit(x$data, opt, k, control)
  }
  for (bad in list(NULL, 0, -1L, 1.1, NA_real_, Inf, TRUE, "3", 1:2,
                   matrix(3L, 1L), factor(3))) {
    aghq_guard_error(run(k = bad), "node count", "Supply an explicit")
  }
  for (bad in list(NULL, list(), 3, list(params = x$par))) {
    aghq_guard_error(run(opt = bad), "optimiser result", "Supply the original")
  }
  bad <- x$par
  bad[1L] <- Inf
  aghq_guard_error(run(opt = list(par = bad)), "starting parameters", "Supply finite")
  bad <- x$par
  bad[4L] <- 1000
  aghq_guard_error(run(opt = list(par = bad)), "log-SDs", "Supply log-standard")
  aghq_guard_error(run(control = 1), "control", "Use")
  for (bad in list(0, -1, -Inf, NA_real_, NaN, TRUE, "2", numeric(), 1:2,
                   matrix(2L, 1L))) {
    aghq_guard_error(run(control = list(aghq_ridge = bad)), "aghq_ridge", "Use a positive")
  }
  for (bad in list(0, 1L, NA, c(TRUE, FALSE), logical(), "TRUE", matrix(TRUE, 1L))) {
    aghq_guard_error(run(control = list(aghq_multistart = bad)),
                     "aghq_multistart", "Set")
  }
})

test_that("Poisson optimiser validates inputs and retains bounded quadratic solutions", {
  optim <- gllvmTMB:::.aghq_poisson_optim
  criterion <- function(x) sum((x - c(1, -2))^2)
  for (bad in list(NULL, numeric(), TRUE, "1", NA_real_, Inf, matrix(1, 1L))) {
    aghq_guard_error(optim(bad, criterion, -Inf), "starting vector", "Supply one finite")
  }
  aghq_guard_error(optim(c(0, 0), NULL, -Inf), "criterion", "Supply a function")
  for (bad in list(NULL, numeric(), NA_real_, Inf, c(0, 1, 2), TRUE,
                   matrix(0, 2L, 1L), "0")) {
    aghq_guard_error(optim(c(0, 0), criterion, bad), "lower bounds", "Use")
  }
  ans <- optim(c(0L, 0L), criterion, c(-Inf, 0))
  expect_equal(ans$convergence, 0L)
  expect_equal(ans$par, c(1, 0), tolerance = 1e-5)
  expect_equal(ans$value, 4, tolerance = 1e-8)
  ans <- optim(c(0, 0), criterion, -Inf)
  expect_equal(ans$par, c(1, -2), tolerance = 1e-5)
})

test_that("Poisson report backend validates dependencies and computes derivatives", {
  backend <- gllvmTMB:::.aghq_poisson_report_backend
  fn <- function(x) sum(x^2)
  for (bad in list(NULL, 1, list(), list(fn = 1))) {
    aghq_guard_error(backend(bad, fn, 1), "backend", "Supply the original")
  }
  aghq_guard_error(backend(list(fn = fn), NULL, 1), "objective", "Supply the callable")
  for (bad in list(NULL, numeric(), NA_real_, Inf, TRUE, "1", matrix(1, 1L))) {
    aghq_guard_error(backend(list(fn = fn), fn, bad), "report parameters", "Supply the fitted")
  }
  calls <- 0L
  old <- function(x) {
    calls <<- calls + 1L
    sum(x)
  }
  obj <- backend(list(fn = old, marker = "retained"), fn, c(1L, 2L))
  expect_identical(calls, 1L)
  expect_identical(obj$marker, "retained")
  expect_identical(obj$fn, fn)
  expect_equal(obj$gr(c(1L, 2L)), c(2, 4), tolerance = 1e-6)
  expect_equal(obj$gr(c(1, 2)), c(2, 4), tolerance = 1e-6)
  expect_equal(obj$he(c(1, 2)), diag(2) * 2, tolerance = 1e-4)
  named_fn <- function(x) {
    expect_identical(names(x), c("a", "b"))
    sum(x^2)
  }
  named <- backend(list(fn = fn), named_fn, c(a = 1, b = 2))
  expect_equal(named$gr(c(a = 1, b = 2)), c(2, 4), tolerance = 1e-6)
  expect_equal(named$gr(c(a = 1L, b = 2L)), c(2, 4), tolerance = 1e-6)
  for (bad in list(1, c(1, NA), c(1, Inf), matrix(1:2, 2L))) {
    aghq_guard_error(obj$gr(bad), "derivative", "Evaluate the gradient")
    aghq_guard_error(obj$he(bad), "derivative", "Evaluate the gradient")
  }
  env <- new.env(parent = emptyenv())
  env$fn <- old
  ans <- backend(env, fn, 2)
  expect_identical(ans, env)
  expect_identical(calls, 2L)
  expect_equal(ans$gr(2), 4, tolerance = 1e-6)
})

test_that("profile route checks preserve diagnostic error classes and guidance", {
  profile <- gllvmTMB::aghq_psi_profile
  cls <- "gllvmTMB_aghq_psi_profile_fit"
  for (bad in list(NULL, list(), 1, structure(1, class = "gllvmTMB_multi"),
                   structure(list(aghq = 1), class = "gllvmTMB_multi"))) {
    aghq_guard_error(profile(bad, "a", 0), "converged", "Fit the model", cls)
  }
  fit <- aghq_guard_profile_fit()
  fit$aghq$nested_general <- TRUE
  aghq_guard_error(profile(fit, "a", 0), "general nested", "For a profile", cls)
  for (field in c("nested_poisson", "converged", "ridge_tau")) {
    fit <- aghq_guard_profile_fit()
    fit$aghq[[field]] <- NULL
    aghq_guard_error(profile(fit, "a", 0), "unpenalised", "Fit the model", cls)
  }
  for (field in c("nested_poisson", "converged")) {
    fit <- aghq_guard_profile_fit()
    fit$aghq[[field]] <- matrix(TRUE, 1L, 1L)
    aghq_guard_error(profile(fit, "a", 0), "unpenalised", "Fit the model", cls)
    fit$aghq[[field]] <- c(flag = TRUE)
    aghq_guard_error(profile(fit, "a", -1), "nonnegative", "Supply a grid",
                     "gllvmTMB_aghq_psi_profile_grid")
  }
  for (bad in list(2, -Inf, NA_real_, c(Inf, Inf), matrix(Inf, 1L), "Inf")) {
    fit <- aghq_guard_profile_fit()
    fit$aghq$ridge_tau <- bad
    aghq_guard_error(profile(fit, "a", 0), "unpenalised", "Fit the model", cls)
  }
})

test_that("profile trait and variance guards reject dimensioned or ambiguous inputs", {
  profile <- gllvmTMB::aghq_psi_profile
  fit <- aghq_guard_profile_fit()
  for (bad in list(NULL, character(), NA_character_, "", "unknown", c("a", "b"),
                   factor("a"), 1L, matrix("a", 1L), array("a", c(1L, 1L, 1L)))) {
    aghq_guard_error(profile(fit, bad, 0), "one fitted trait", "Choose one",
                     "gllvmTMB_aghq_psi_profile_trait")
  }
  for (bad in list(NULL, numeric(), -1, NA_real_, NaN, Inf, -Inf, c(0, -0.1),
                   c(0, NA), TRUE, "0", factor(0), matrix(0, 1L),
                   array(0, c(1L, 1L, 1L)), 1 + 0i)) {
    aghq_guard_error(profile(fit, "a", bad), "nonnegative", "Supply a grid",
                     "gllvmTMB_aghq_psi_profile_grid")
  }
  # Validation of the grid follows successful matching of an attributed label.
  aghq_guard_error(profile(fit, structure("a", names = "chosen"), -1),
                   "nonnegative", "Supply a grid", "gllvmTMB_aghq_psi_profile_grid")
})

test_that("profile validates fitted trait metadata before indexing", {
  profile <- gllvmTMB::aghq_psi_profile
  cls <- "gllvmTMB_aghq_psi_profile_fit"
  for (bad in list(NULL, 0L, 2L, 1.5, NA_character_, "missing", c("trait", "trait"),
                   matrix("trait", 1L), factor("trait"))) {
    fit <- aghq_guard_profile_fit()
    fit$trait_col <- bad
    aghq_guard_error(profile(fit, "a", 0), "trait_col", "Refit the complete", cls)
  }
  for (bad in list(NULL, 1, list(trait = c("a", "b")), list(trait = factor()))) {
    fit <- aghq_guard_profile_fit()
    fit$data <- bad
    aghq_guard_error(profile(fit, "a", 0), "trait", "Refit the complete", cls)
  }
  fit <- aghq_guard_profile_fit()
  fit$data <- list(trait = fit$data$trait, trait = fit$data$trait)
  aghq_guard_error(profile(fit, "a", 0), "trait_col", "Refit the complete", cls)
  fit <- aghq_guard_profile_fit()
  f <- fit$data$trait
  dim(f) <- c(length(f), 1L)
  fit$data <- list(trait = f)
  aghq_guard_error(profile(fit, "a", 0), "factor vector", "Refit the complete", cls)
  fit <- aghq_guard_profile_fit()
  fit$data$trait <- factor(rep("a", 4L))
  aghq_guard_error(profile(fit, "a", 0), "n_traits", "Refit the complete", cls)
  fit <- aghq_guard_profile_fit()
  fit$trait_col <- 1L
  aghq_guard_error(profile(fit, "a", -1), "nonnegative", "Supply a grid",
                   "gllvmTMB_aghq_psi_profile_grid")
})

test_that("profile rejects malformed fitted parameters, objective and node metadata", {
  profile <- gllvmTMB::aghq_psi_profile
  cls <- "gllvmTMB_aghq_psi_profile_fit"
  for (bad in list(NULL, 1, list(), list(params = 1))) {
    fit <- aghq_guard_profile_fit()
    fit$opt <- bad
    aghq_guard_error(profile(fit, "a", 0), "optimiser", "Refit the complete", cls)
  }
  for (bad in list(NULL, numeric(), NA_real_, Inf, -Inf, TRUE, "4", 1:2, matrix(1, 1L))) {
    fit <- aghq_guard_profile_fit()
    fit$opt$objective <- bad
    aghq_guard_error(profile(fit, "a", 0), "objective", "Refit the complete", cls)
  }
  for (bad in list(NULL, 0L, -1, 1.5, NA_real_, Inf, TRUE, 1:2, matrix(3, 1L))) {
    fit <- aghq_guard_profile_fit()
    fit$aghq$k <- bad
    aghq_guard_error(profile(fit, "a", 0), "node count", "Refit the complete", cls)
  }
  for (bad in list(NULL, 1, list(), list(n_sites = 2L))) {
    fit <- aghq_guard_profile_fit()
    fit$tmb_data <- bad
    aghq_guard_error(profile(fit, "a", 0), "Poisson", "Refit the complete", cls)
  }
  fit <- aghq_guard_profile_fit()
  fit$tmb_data$site_id[1L] <- 1L
  aghq_guard_error(profile(fit, "a", 0), "duplicated", "Refit the complete", cls)
  fit <- aghq_guard_profile_fit()
  original <- fit$opt$par
  for (bad in list(unname(original), original[-4L], original[-2L],
                   matrix(original, ncol = 1L), replace(original, 1L, NA_real_),
                   replace(original, 4L, Inf))) {
    fit$opt$par <- bad
    aghq_guard_error(profile(fit, "a", 0), "parameter", "Refit the complete", cls)
  }
  fit <- aghq_guard_profile_fit()
  fit$opt$par[4L] <- 400
  aghq_guard_error(profile(fit, "a", 0), "overflow", "Refit the complete", cls)
  fit <- aghq_guard_profile_fit()
  fit$opt$par[5L] <- 1000
  aghq_guard_error(profile(fit, "a", 0), "overflow", "Refit the complete", cls)
})

test_that("profile grid ordering, fitted floor and failure statuses are stable", {
  # Mock only the optimiser and grid builder: exercise the real profile layout,
  # objective construction, grid deduplication and likelihood bookkeeping.
  skip_if_not(exists("local_mocked_bindings", envir = asNamespace("testthat"),
                     inherits = FALSE))
  calls <- 0L
  testthat::local_mocked_bindings(
    .gllvmTMB_aghq_grid = function(d, k) {
      list(nodes = matrix(0, 1L, 1L), logw = log(2 * pi) / 2)
    },
    .aghq_poisson_optim = function(init, criterion, lower) {
      calls <<- calls + 1L
      list(convergence = 0L, value = 3, par = init)
    },
    .package = "gllvmTMB"
  )
  fit <- aghq_guard_profile_fit()
  fit$aghq$ridge_tau <- c(unpenalised = Inf)
  fit$aghq$k <- 3
  fit$opt$par[4L] <- log(0.5)
  ans <- gllvmTMB::aghq_psi_profile(fit, c(selected = "a"), c(1, 0, 0.5, 1, 0))
  expect_s3_class(ans, "data.frame")
  expect_named(ans, c("trait", "variance", "nll", "delta_nll", "status"))
  expect_equal(ans$variance, c(0, 0.25, 0.5, 1), tolerance = 1e-12)
  expect_identical(ans$trait, rep("a", 4L))
  expect_equal(ans$nll, rep(3, 4L))
  expect_equal(ans$delta_nll, rep(-1, 4L))
  expect_identical(ans$status, rep("better_than_fit", 4L))
  expect_true(calls >= 4L)
  fit$opt$par[4L] <- log(1e-6)
  fit$opt$objective <- 3
  ans <- gllvmTMB::aghq_psi_profile(fit, "a", c(0L, 0L))
  expect_identical(nrow(ans), 1L)
  expect_equal(ans$variance, 0)
  expect_equal(ans$delta_nll, 0)
  expect_identical(ans$status, "ok")
})

test_that("profile constrained points use exact zero variance and preserve failed refits", {
  skip_if_not(exists("local_mocked_bindings", envir = asNamespace("testthat"),
                     inherits = FALSE))
  seen <- list()
  testthat::local_mocked_bindings(
    .gllvmTMB_aghq_grid = function(d, k) {
      list(nodes = 0, logw = log(2 * pi) / 2)
    },
    .aghq_poisson_unique_objective = function(data, par, grid) {
      function(par) {
        seen[[length(seen) + 1L]] <<- par
        if (par[5L] == -Inf) return(Inf)
        5 + exp(2 * par[5L])
      }
    },
    .aghq_poisson_optim = function(init, criterion, lower) {
      list(convergence = 0L, value = criterion(init), par = init)
    },
    .package = "gllvmTMB"
  )
  fit <- aghq_guard_profile_fit()
  fit$opt$par[5L] <- log(0.5)
  fit$opt$objective <- 5
  ans <- gllvmTMB::aghq_psi_profile(fit, "b", c(0, 1))
  expect_equal(ans$variance, c(0, 0.25, 1), tolerance = 1e-12)
  expect_identical(ans$status, c("failed", "ok", "ok"))
  expect_true(is.na(ans$nll[1L]))
  expect_true(is.na(ans$delta_nll[1L]))
  expect_equal(ans$delta_nll[-1L], c(0.25, 1), tolerance = 1e-12)
  expect_true(any(vapply(seen, function(point) point[5L] == -Inf, logical(1))))
  expect_true(all(vapply(seen, function(point) {
    abs(point[4L] - fit$opt$par[4L]) < 1e-12
  }, logical(1))))
})

test_that("Poisson fit preserves defaults, multistart selection and failure fallback", {
  skip_if_not(exists("local_mocked_bindings", envir = asNamespace("testthat"),
                     inherits = FALSE))
  attempts <- 0L
  fail <- FALSE
  testthat::local_mocked_bindings(
    .gllvmTMB_aghq_grid = function(d, k) {
      list(nodes = 0, logw = log(2 * pi) / 2)
    },
    .aghq_poisson_unique_objective = function(data, par, grid) {
      function(par) sum(par^2)
    },
    .aghq_poisson_optim = function(init, criterion, lower) {
      attempts <<- attempts + 1L
      list(convergence = if (fail) 1L else 0L, value = criterion(init),
           par = init, counts = c(`function` = 1L), message = "mock fit")
    },
    .package = "gllvmTMB"
  )
  x <- aghq_guard_poisson()
  run <- function(control) {
    gllvmTMB:::.aghq_poisson_unique_fit(x$data, list(par = x$par), 3, control)
  }
  ans <- run(NULL)
  expect_identical(attempts, 2L)
  expect_identical(ans$info$n_starts, 2L)
  expect_identical(ans$info$k, 3L)
  expect_equal(ans$info$ridge_tau, 2)
  expect_true(ans$info$penalised)
  expect_true(ans$info$converged)
  expect_equal(ans$opt$objective, ans$fn(ans$opt$par))
  expect_identical(names(ans$opt$par), names(x$par))
  ans <- run(list(aghq_ridge = Inf, aghq_multistart = FALSE))
  expect_identical(attempts, 3L)
  expect_identical(ans$info$n_starts, 1L)
  expect_false(ans$info$penalised)
  expect_identical(ans$info$ridge_tau, Inf)
  ans <- run(list(aghq_ridge = 1e-200, aghq_multistart = c(enabled = FALSE)))
  expect_identical(attempts, 4L)
  expect_identical(ans$info$n_starts, 1L)
  expect_true(is.finite(ans$opt$objective))
  fail <- TRUE
  expect_null(run(list(aghq_multistart = FALSE)))
})
