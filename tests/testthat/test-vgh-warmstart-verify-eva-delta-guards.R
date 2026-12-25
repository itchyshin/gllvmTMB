## Pure-R fixtures; no model compilation, optimizer or Julia process needed.

.guard_vgh_fit <- function() {
  structure(
    list(
      Lambda = matrix(c(1, 0.3, -0.2, 0.4, 1.2, 0.7), 3L, 2L),
      amean = matrix(c(0.2, -0.5, 1, 0.1, 0.6, 0.4, -0.2, 0.8), 4L, 2L)
    ),
    class = "vgh_fit"
  )
}

.guard_vgh_data <- function() {
  list(
    use_rr_B = 1L, use_diag_B = 0L, use_rr_W = 0L, use_diag_W = 0L,
    n_sites = 3L, n_traits = 2L, d_B = 1L,
    site_id = rep(0:2, each = 2L), trait_id = rep(0:1, 3L),
    is_y_observed = rep(1L, 6L),
    y = c(0, 1, 1, 0, 1, 1), n_trials = rep(1L, 6L)
  )
}

.guard_laplace_fit <- function() {
  list(
    opt = list(
      objective = 100,
      convergence = 0L,
      par = c(b_fix = 2, b_fix = -1, theta_rr_B = 0.3, z_B = 0.4)
    ),
    sd_report = list(pdHess = TRUE),
    report = list(
      Lambda_B = matrix(c(1, 0.5, 0, 1), 2L),
      Lambda_W = matrix(c(0.2, 0.4), 2L),
      eta = c(0.5, 1, -2)
    )
  )
}

.guard_eva_fit <- function() {
  list(
    status = "healthy",
    report = list(mu_by_obs = c(-0.5, 0, 0.5),
                  v_by_obs = c(0, 0.1, 0.3)),
    objective = list(env = list(data = list(
      y = c(0, 1, 2), n_trials = c(2L, 2L, 2L),
      family = 1L, gaussian_sd = 1,
      unit_id = 0:2, trait_id = c(0L, 0L, 0L)
    )))
  )
}

.guard_bad_scalars <- list(
  NULL, numeric(), NA_real_, NaN, Inf, -Inf, "1", TRUE,
  c(1, 2), matrix(1), 1 + 1i
)

test_that("warm-start conversion checks class, matrices, dimensions and tolerance", {
  convert <- gllvmTMB:::.vgh_to_laplace_start
  fit <- .guard_vgh_fit()
  expect_error(convert(unclass(fit)), "vgh_fit")
  expect_error(convert(structure(1, class = "vgh_fit")), "vgh_fit")
  for (bad in c(.guard_bad_scalars, list(-1))) {
    expect_error(convert(fit, tol = bad), "tol")
  }
  for (nm in c("Lambda", "amean")) {
    for (bad in list(NULL, 1:3, list(1), data.frame(x = 1))) {
      x <- fit
      x[[nm]] <- bad
      expect_error(convert(x), "matrices")
    }
    for (bad in list("a", TRUE, 1 + 1i)) {
      x <- fit
      x[[nm]] <- matrix(bad, nrow(fit[[nm]]), 2L)
      expect_error(convert(x), "numeric")
    }
    for (bad in c(NA_real_, NaN, Inf, -Inf)) {
      x <- fit
      x[[nm]][1L] <- bad
      expect_error(convert(x), "non-finite")
    }
  }
  x <- fit
  x$amean <- matrix(1, 3L, 1L)
  expect_error(convert(x), "Rank mismatch")
  x <- fit
  x$Lambda <- matrix(1, 1L, 2L)
  expect_error(convert(x), "exceeds")
  x <- fit
  x$amean <- matrix(numeric(), 0L, 2L)
  expect_error(convert(x), "positive dimensions")
  x$Lambda <- matrix(numeric(), 3L, 0L)
  x$amean <- matrix(numeric(), 4L, 0L)
  expect_error(convert(x), "positive dimensions")
  x <- fit
  x$Lambda[1L] <- 1e300
  expect_error(convert(x), "non-finite")
})

test_that("packing jointly rotates scores and loadings without changing eta or G", {
  fit <- .guard_vgh_fit()
  start <- gllvmTMB:::.vgh_to_laplace_start(fit)
  expect_named(start, c("theta_rr", "z", "loadings", "scores", "diagnostics"))
  expect_equal(tcrossprod(start$scores, start$loadings),
               tcrossprod(fit$amean, fit$Lambda), tolerance = 1e-10)
  expect_equal(tcrossprod(start$loadings), tcrossprod(fit$Lambda),
               tolerance = 1e-10)
  expect_identical(dim(start$z), c(2L, 4L))
  expect_equal(start$z, t(start$scores))
  expect_length(start$theta_rr, 5L)
  expect_equal(start$diagnostics$packed_length, 5L)
  expect_lte(start$diagnostics$upper_tri_max, 1e-8)
  expect_lte(start$diagnostics$eta_rel_dev, 1e-8)
  expect_lte(start$diagnostics$g_rel_dev, 1e-8)

  fit$Lambda <- matrix(c(1, 2, 3), 3L)
  fit$amean <- matrix(c(1, -1), 2L)
  one <- gllvmTMB:::.vgh_to_laplace_start(fit)
  expect_identical(dim(one$z), c(1L, 2L))
  expect_length(one$theta_rr, 3L)
  expect_equal(one$diagnostics$upper_tri_max, 0)
})

test_that("landing checks reject malformed lists, names, shapes and values", {
  landed <- gllvmTMB:::.vgh_assert_start_landed
  start <- list(theta_rr = c(1, 2), z = matrix(c(0, 1, 2), 1L))
  params <- list(theta = start$theta_rr, scores = start$z)
  check <- function(p = params, s = start, a = "theta", b = "scores") {
    landed(p, s, a, b)
  }
  expect_identical(withVisible(check()), list(value = TRUE, visible = FALSE))
  expect_error(check(1), "lists")
  expect_error(check(s = 1), "lists")
  expect_error(check(data.frame(theta = 1)), "lists")
  for (bad in list(NULL, "", " ", NA_character_, 1, c("a", "b"))) {
    expect_error(check(a = bad), "character")
    expect_error(check(b = bad), "character")
  }
  expect_error(check(a = "scores"), "distinct")
  expect_error(check(a = "missing"), "no entry named")
  expect_error(check(c(params, params)), "unique")
  expect_error(check(s = c(start, start)), "unique")

  for (bad in list(NULL, numeric(), 1, c(1, 3), c(1, NA),
                   c(1, Inf), c("1", "2"), matrix(1:2))) {
    p <- params
    p$theta <- bad
    expect_error(check(p), "no entry named|did not land")
    s <- start
    s$theta_rr <- bad
    expect_error(check(s = s), "did not land")
  }
  for (bad in list(NULL, 0:2, matrix(0:2, 3L), matrix(1:3, 1L),
                   matrix(NA_real_, 1L, 3L), matrix("0", 1L, 3L),
                   matrix(numeric(), 0L, 3L))) {
    p <- params
    p$scores <- bad
    expect_error(check(p), "no entry named|did not land")
    s <- start
    s$z <- bad
    expect_error(check(s = s), "did not land")
  }
})

test_that("eligibility is fail-closed and preserves supported model scope", {
  eligible <- gllvmTMB:::.vgh_warm_start_eligible
  d <- .guard_vgh_data()
  for (fam in c("gaussian", "binomial", "poisson")) {
    expect_true(eligible(d, fam))
    expect_true(eligible(d, stats::setNames(fam, "family")))
  }
  one_based <- d
  one_based$site_id <- one_based$site_id + 1L
  one_based$trait_id <- one_based$trait_id + 1L
  expect_true(eligible(one_based, "gaussian"))
  minimal <- d[c("use_rr_B", "n_sites", "n_traits",
                 "is_y_observed", "y")]
  for (fam in c("gaussian", "binomial", "poisson")) {
    expect_true(eligible(minimal, fam))
  }
  logical_flags <- minimal
  logical_flags$use_rr_B <- TRUE
  logical_flags$is_y_observed <- rep(TRUE, 6L)
  expect_true(eligible(logical_flags, "gaussian"))
  expect_match(eligible(1, "gaussian"), "list")
  expect_match(eligible(d, "gamma"), "not one VGH admits")
  for (bad in list(NULL, "", " ", NA_character_, 1, c("a", "b"),
                   matrix("gaussian"))) {
    expect_match(eligible(d, bad), "family")
  }
  decline <- function(nm, value, pattern, fam = "gaussian") {
    x <- d
    x[[nm]] <- value
    expect_match(eligible(x, fam), pattern)
  }
  decline("use_rr_B", NULL, "no between-unit")
  decline("use_rr_B", 0L, "no between-unit")
  decline("use_rr_B", NA_integer_, "no between-unit")
  decline("use_rr_B", 1.2, "no between-unit")
  decline("use_diag_B", 1L, "free between-unit")
  for (nm in c("use_rr_W", "use_diag_W")) {
    decline(nm, TRUE, "within-unit")
  }
  for (nm in c("use_diag_B", "use_rr_W", "use_diag_W")) {
    for (bad in list(NA, Inf, 2, 0.5, c(0, 1), "0")) {
      decline(nm, bad, "flags")
    }
  }
  for (bad in list(NULL, rep(0, 6), c(NA, rep(1, 5)),
                   rep(1, 5), rep("1", 6), matrix(1, 3L, 2L))) {
    decline("is_y_observed", bad, "missing responses")
  }
  for (nm in c("n_sites", "n_traits")) {
    for (bad in c(.guard_bad_scalars, list(0, -1, 1.5, 3e9))) {
      decline(nm, bad, "positive integer")
    }
  }
  decline("y", 1:5, "unbalanced")
  decline("y", rep(NA_real_, 6), "finite")
  decline("y", rep("1", 6), "finite")
  decline("y", rep(-1, 6), "non-negative", "poisson")
  decline("y", rep(0.5, 6), "non-negative", "binomial")
  decline("y", rep(2, 6), "cannot exceed", "binomial")
  for (bad in list(0, -1, 3, 1.5, Inf, NA, "1")) {
    decline("d_B", bad, "d_B")
  }

  ## Trial counts constrain binomial observations only. Eligibility queries
  ## may omit them, but supplied binomial counts must be valid.
  for (bad in list(1, rep(-1, 6), rep(0.5, 6), rep(Inf, 6),
                   rep(NA_real_, 6), rep(3e9, 6), matrix(1, 3L, 2L))) {
    decline("n_trials", bad, "n_trials", "binomial")
    x <- d
    x$n_trials <- bad
    expect_true(eligible(x, "gaussian"))
    expect_true(eligible(x, "poisson"))
  }
  x <- d
  x$n_trials <- NULL
  for (fam in c("gaussian", "binomial", "poisson")) {
    expect_true(eligible(x, fam))
  }
  x <- d
  x$n_trials <- as.integer(x$y)
  expect_true(eligible(x, "binomial"))
  x <- d
  x$y <- rep(-0.5, 6L)
  expect_true(eligible(x, "gaussian"))

  for (nm in c("site_id", "trait_id")) {
    for (bad in list(1, rep(-1, 6), rep(0.5, 6), rep(NA, 6), rep(10, 6))) {
      decline(nm, bad, "indices")
    }
    x <- d
    x[[nm]] <- NULL
    expect_true(eligible(x, "gaussian"))
  }
  decline("site_id", rep(0L, 6L), "unbalanced")
})

test_that("warm-start builder validates controls and declines incomplete data", {
  build <- gllvmTMB:::.vgh_build_warm_start
  d <- .guard_vgh_data()
  for (bad in c(.guard_bad_scalars, list(0, -2, 1.5, 3e9))) {
    expect_error(build(d, "gaussian", maxit = bad), "maxit")
  }
  for (bad in list(NULL, NA, 1, "TRUE", c(TRUE, FALSE), matrix(TRUE))) {
    expect_error(build(d, "gaussian", verbose = bad), "verbose")
  }
  expect_null(build(d, "gamma"))
  expect_message(expect_null(build(d, "gamma", verbose = TRUE)), "declined")
  for (nm in c("site_id", "trait_id", "d_B")) {
    x <- d
    x[[nm]] <- NULL
    for (fam in c("gaussian", "binomial", "poisson")) {
      expect_null(build(x, fam))
      expect_message(expect_null(build(x, fam, verbose = TRUE)),
                     paste0("missing TMB data: ", nm))
    }
  }
  x <- d
  x$n_trials <- NULL
  expect_null(build(x, "binomial"))
  expect_message(expect_null(build(x, "binomial", verbose = TRUE)),
                 "missing TMB data: n_trials")
  for (bad in list(1, rep(-1, 6), rep(0.5, 6), rep(Inf, 6), rep(3e9, 6))) {
    x <- d
    x$n_trials <- bad
    expect_message(expect_null(build(x, "binomial", verbose = TRUE)),
                   "declined: n_trials")
  }
})

test_that("warm-start builder supplies safe non-binomial trial placeholders", {
  build <- gllvmTMB:::.vgh_build_warm_start
  d <- .guard_vgh_data()
  captured <- new.env(parent = emptyenv())
  local_mocked_bindings(
    .vgh_fit = function(...) {
      args <- list(...)
      captured$args <- args
      structure(
        list(
          Lambda = matrix(c(1, 0.5), 2L, 1L),
          amean = matrix(c(-0.1, 0, 0.1), 3L, 1L),
          Beta = matrix(c(0.25, -0.5), 1L, 2L),
          seconds = 0.01,
          elbo = -10
        ),
        class = "vgh_fit"
      )
    },
    .package = "gllvmTMB"
  )

  for (fam in c("gaussian", "poisson")) {
    for (placeholder in list(NULL, 1, rep(-1, 6), rep(0.5, 6),
                             rep(Inf, 6), rep(3e9, 6), "unused")) {
      x <- d
      x$n_trials <- placeholder
      start <- build(x, stats::setNames(fam, "family"))
      expect_type(start, "list")
      expect_identical(dim(start$z), c(1L, 3L))
      expect_length(start$theta_rr, 2L)
      expect_equal(start$b_fix, c(0.25, -0.5))
      expect_identical(captured$args$n_trials, rep(1L, 6L))
      expect_identical(captured$args$unit_id, d$site_id + 1L)
      expect_identical(captured$args$trait_id, d$trait_id + 1L)
      if (fam == "gaussian") {
        expect_identical(captured$args$family, "gaussian_anchor")
        expect_identical(captured$args$link, "identity")
        expect_equal(start$log_sigma_eps, log(captured$args$gaussian_sd))
      } else {
        expect_identical(captured$args$family, "poisson")
        expect_identical(captured$args$link, "log")
        expect_null(start$log_sigma_eps)
      }
    }
  }

  x <- d
  x$site_id <- x$site_id + 1L
  x$trait_id <- x$trait_id + 1L
  x$n_trials <- rep(3L, 6L)
  start <- build(x, "binomial")
  expect_identical(dim(start$z), c(1L, 3L))
  expect_identical(captured$args$n_trials, x$n_trials)
  expect_identical(captured$args$unit_id, x$site_id)
  expect_identical(captured$args$trait_id, x$trait_id)
  expect_identical(captured$args$family, "binomial")
  expect_identical(captured$args$link, "logit")
  expect_null(start$log_sigma_eps)
})

test_that("log likelihood extraction validates fit and objective structure", {
  read <- gllvmTMB:::.vgh_read_loglik
  fit <- .guard_laplace_fit()
  expect_identical(read(fit, "cold"), -100)
  for (bad in list(NULL, 1, "fit", data.frame(x = 1))) {
    expect_error(read(bad, "cold"), "fit list")
  }
  for (bad in list(NULL, "", NA_character_, c("a", "b"), 1)) {
    expect_error(read(fit, bad), "label")
  }
  expect_error(read(list(opt = 1), "cold"), "must be a list")
  expect_error(read(list(), "cold"), "objective")
  for (bad in .guard_bad_scalars) {
    expect_error(read(list(opt = list(objective = bad)), "cold"), "objective")
  }
})

test_that("convergence retains the optimizer-or-Hessian idiom", {
  read <- gllvmTMB:::.vgh_read_converged
  expect_identical(read(list()), NA)
  expect_true(read(list(opt = list(convergence = 0L))))
  expect_false(read(list(opt = list(convergence = 1L))))
  expect_true(read(list(sd_report = list(pdHess = TRUE))))
  expect_false(read(list(sd_report = list(pdHess = FALSE))))
  expect_true(read(list(opt = list(convergence = 1L),
                        sd_report = list(pdHess = TRUE))))
  expect_true(read(list(opt = list(convergence = 0L),
                        sd_report = list(pdHess = FALSE))))

  ## Scalar logical and numeric NA placeholders indicate unavailable
  ## evidence, not a malformed fit or a successful convergence check.
  for (missing in list(NA, NA_integer_, NA_real_)) {
    expect_identical(read(list(opt = list(convergence = missing))), NA)
    expect_identical(read(list(sd_report = list(pdHess = missing))), NA)
    expect_identical(read(list(opt = list(convergence = missing),
                               sd_report = list(pdHess = missing))), NA)
    expect_true(read(list(opt = list(convergence = missing),
                          sd_report = list(pdHess = TRUE))))
    expect_false(read(list(opt = list(convergence = missing),
                           sd_report = list(pdHess = FALSE))))
    expect_true(read(list(opt = list(convergence = 0L),
                          sd_report = list(pdHess = missing))))
    expect_false(read(list(opt = list(convergence = 1L),
                           sd_report = list(pdHess = missing))))
  }

  expect_error(read(1), "fit list")
  expect_error(read(list(sd_report = 1)), "list")
  for (bad in list(Inf, -Inf, NaN, 0.5, "0", TRUE, c(0, 1), matrix(0),
                   NA_character_, matrix(NA_real_), c(NA, NA), numeric())) {
    expect_error(read(list(opt = list(convergence = bad))), "convergence")
    expect_error(read(list(opt = list(convergence = bad),
                           sd_report = list(pdHess = TRUE))), "convergence")
  }
  for (bad in list(1, 0, NaN, Inf, "TRUE", c(TRUE, FALSE), matrix(TRUE),
                   NA_character_, matrix(NA), c(NA, NA), logical())) {
    expect_error(read(list(sd_report = list(pdHess = bad))), "pdHess")
    expect_error(read(list(opt = list(convergence = 0L),
                           sd_report = list(pdHess = bad))), "pdHess")
  }
})

test_that("parameter comparisons validate structure and exclude rotation coordinates", {
  compare <- gllvmTMB:::.vgh_compare_params
  make <- function(p) list(opt = list(par = p))
  cold <- .guard_laplace_fit()
  warm <- cold
  warm$opt$par[3:4] <- -warm$opt$par[3:4]
  expect_identical(compare(cold, warm),
                   list(param_rel_maxdiff = 0, param_compared = 2L))
  warm$opt$par[1] <- 3
  expect_equal(compare(cold, warm)$param_rel_maxdiff, 0.5)
  expect_equal(compare(make(c(0, 2)), make(c(0.1, 2.4)))$param_rel_maxdiff,
               0.2)
  expect_identical(compare(list(), cold),
                   list(param_rel_maxdiff = NA_real_, param_compared = 0L))
  expect_identical(compare(cold, list()),
                   list(param_rel_maxdiff = NA_real_, param_compared = 0L))
  expect_identical(compare(make(numeric()), make(numeric())),
                   list(param_rel_maxdiff = 0, param_compared = 0L))
  expect_identical(compare(make(c(z_B = 1)), make(c(z_B = -1))),
                   list(param_rel_maxdiff = 0, param_compared = 0L))
  expect_identical(compare(make(c(theta_rr = 1, z = 2, zero = 3)),
                           make(c(theta_rr = -1, z = -2, zero = 3))),
                   list(param_rel_maxdiff = 0, param_compared = 1L))
  expect_error(compare(make(1), make(1:2)), "length")
  expect_error(compare(make(c(a = 1)), make(c(b = 1))), "names")
  expect_error(compare(make(c(a = 1)), make(1)), "names")
  for (bad in list(matrix(1), list(1), "1", TRUE, 1 + 1i)) {
    expect_error(compare(make(bad), make(1)), "parameter vector")
    expect_error(compare(list(), make(bad)), "parameter vector")
  }
  for (bad in c(Inf, -Inf, NA_real_, NaN)) {
    expect_error(compare(make(bad), make(1)), "Non-finite")
    expect_error(compare(make(c(theta_rr_B = bad)), make(c(theta_rr_B = 1))),
                 "Non-finite")
    expect_error(compare(make(bad), list()), "Non-finite")
    expect_error(compare(list(), make(bad)), "Non-finite")
  }
  for (nm in c("", " ", NA_character_)) {
    expect_error(compare(make(stats::setNames(1, nm)), make(1)), "names")
  }

  ## Opposite finite extremes overflow on subtraction, but their relative
  ## difference is representable after elementwise scaling.
  expect_identical(compare(make(1e308), make(-1e308)),
                   list(param_rel_maxdiff = 2, param_compared = 1L))
  expect_equal(compare(make(c(1e308, 1)), make(c(-1e308, 4)))$param_rel_maxdiff,
               3)
  expect_error(compare(list(opt = 1), cold), "list")
})

test_that("loading discovery and G statistics reject invalid tiers", {
  find <- gllvmTMB:::.vgh_find_lambdas
  stats_g <- gllvmTMB:::.vgh_tier_g_stats
  fit <- .guard_laplace_fit()
  fit$report$Lambda_phy <- matrix(1, 2L, 1L)
  expect_named(find(fit, "cold"), c("Lambda_B", "Lambda_W", "Lambda_phy"))
  expect_error(find(list(), "cold"), "no loading matrix")
  expect_error(find(list(report = 1), "cold"), "list")
  expect_error(find(list(report = list(Lambda_B = 1)), "cold"), "not a matrix")
  expect_error(find(fit, ""), "label")

  ## Numeric zero-column reports represent disabled TMB tiers, but cannot
  ## serve as the only loading matrix or as an active tier in G statistics.
  disabled <- matrix(numeric(), 2L, 0L)
  partial <- fit
  partial$report$Lambda_W <- disabled
  partial$report$Lambda_phy <- NULL
  expect_named(find(partial, "cold"), "Lambda_B")
  expect_error(find(list(report = list(Lambda_B = disabled)), "cold"),
               "no loading matrix")
  expect_error(find(list(report = list(Lambda_B = matrix(character(), 2L, 0L))),
                    "cold"), "finite numeric")

  a <- fit$report$Lambda_B
  expect_error(stats_g(disabled, disabled, "B"), "finite numeric")
  for (bad in list(matrix("x"), matrix(TRUE), matrix(Inf), matrix(NaN),
                   matrix(NA_real_), matrix(numeric(), 0L, 1L))) {
    expect_error(find(list(report = list(Lambda_B = bad)), "cold"),
                 "finite numeric")
    expect_error(stats_g(bad, a, "B"), "finite numeric")
    expect_error(stats_g(a, bad, "B"), "finite numeric")
  }
  expect_error(stats_g(1, a, "B"), "not a matrix")
  expect_error(stats_g(a, a, NA_character_), "tier")
  expect_error(stats_g(a, matrix(1, 2, 1), "B"), "different shapes")
  expect_error(stats_g(a * 0, a, "B"), "zero or non-finite")
  expect_error(stats_g(a * 1e200, a, "B"), "zero or non-finite")
  expect_error(stats_g(a, a * 1e200, "B"), "non-finite")
})

test_that("G statistics are rotation invariant and use unsquared Frobenius ratios", {
  stats_g <- gllvmTMB:::.vgh_tier_g_stats
  a <- .guard_laplace_fit()$report$Lambda_B
  q <- matrix(c(0, 1, -1, 0), 2L)
  s <- stats_g(a, a %*% q, "B")
  expect_equal(s$g_rel_frob, 0, tolerance = 1e-12)
  expect_equal(s$g_eigen_cold, s$g_eigen_warm, tolerance = 1e-12)
  expect_equal(s$g_eigen_max_absdiff, 0, tolerance = 1e-12)
  expect_true(all(diff(s$g_eigen_cold) <= 0))
  scaled <- stats_g(a, 2 * a, "B")
  expect_equal(scaled$g_rel_frob, 3)
  expect_equal(scaled$g_eigen_warm, 4 * scaled$g_eigen_cold)
  expect_equal(stats_g(a, 0 * a, "B")$g_rel_frob, 1)

  ## G itself remains finite and nonzero even when directly squaring its
  ## entries would overflow or underflow in the Frobenius calculation.
  for (scale in c(1e100, 1e-100)) {
    large_or_small <- a * scale
    s <- stats_g(large_or_small, 2 * large_or_small, "B")
    expect_equal(s$g_rel_frob, 3, tolerance = 1e-12)
    expect_true(all(is.finite(s$g_eigen_cold)))
    expect_true(all(is.finite(s$g_eigen_warm)))
    expect_equal(stats_g(large_or_small, large_or_small, "B")$g_rel_frob, 0)
  }
})

test_that("eta comparison distinguishes missing, incompatible and non-finite values", {
  compare <- gllvmTMB:::.vgh_compare_eta
  make <- function(x) list(report = list(eta = x))
  expect_identical(compare(list(), make(1)),
                   list(eta_max_absdiff = NA_real_, eta_checked = FALSE))
  expect_identical(compare(make(1), list()),
                   list(eta_max_absdiff = NA_real_, eta_checked = FALSE))
  expect_identical(compare(make(1:2), make(1:2)),
                   list(eta_max_absdiff = 0, eta_checked = TRUE))
  expect_identical(compare(make(matrix(1:4, 2L)), make(matrix(1:4, 2L))),
                   list(eta_max_absdiff = 0, eta_checked = TRUE))
  grid <- array(1:8, c(2L, 2L, 2L))
  expect_equal(compare(make(grid), make(grid + 1))$eta_max_absdiff, 1 / 8)
  expect_equal(compare(make(c(-2, 0)), make(c(-1, 0)))$eta_max_absdiff, 0.5)
  expect_equal(compare(make(0.1), make(0.2))$eta_max_absdiff, 0.1)
  expect_error(compare(make(1), make(1:2)), "incompatible shapes")
  expect_error(compare(make(1:2), make(matrix(1:2))), "incompatible shapes")
  expect_error(compare(make(matrix(1:4, 2)), make(matrix(1:4, 1))),
               "incompatible shapes")
  for (bad in list(numeric(), "1", TRUE, list(1), 1 + 1i)) {
    expect_error(compare(make(bad), make(1)), "numeric")
    expect_error(compare(list(), make(bad)), "numeric")
  }
  for (bad in c(NA_real_, NaN, Inf, -Inf)) {
    expect_error(compare(make(bad), make(1)), "Non-finite")
    expect_error(compare(make(bad), list()), "Non-finite")
    expect_error(compare(list(), make(bad)), "Non-finite")
  }

  ## Unlike an absolute log-likelihood difference, the scaled eta
  ## difference remains defined when the raw subtraction overflows.
  expect_identical(compare(make(1e308), make(-1e308)),
                   list(eta_max_absdiff = 2, eta_checked = TRUE))
  expect_equal(compare(make(c(1e308, 1)),
                       make(c(-1e308, 4)))$eta_max_absdiff, 2)
  expect_error(compare(list(report = 1), list()), "list")
})

test_that("optimum comparison validates every tolerance and every reported tier", {
  compare <- gllvmTMB:::.vgh_compare_optima
  f <- .guard_laplace_fit()
  for (nm in c("tol_loglik", "tol_g_rel_frob", "tol_eta", "tol_param")) {
    for (bad in c(.guard_bad_scalars, list(-1))) {
      args <- c(list(f, f), stats::setNames(list(bad), nm))
      expect_error(do.call(compare, args), nm)
    }
  }
  s <- compare(f, f, 0, 0, 0, 0)
  expect_true(s$identical_optimum)
  expect_true(all(s$checks))
  expect_match(s$verdict, "SAME optimum")
  expect_named(s$checks, c("loglik", "converged", "g", "eta", "params"))
  expect_identical(s$tiers, c("Lambda_B", "Lambda_W"))

  w <- f
  w$report$Lambda_B <- -w$report$Lambda_B
  w$opt$par[3:4] <- -w$opt$par[3:4]
  expect_true(compare(f, w)$identical_optimum)
  w <- f
  w$report$Lambda_W <- 2 * w$report$Lambda_W
  s <- compare(f, w)
  expect_false(s$checks[["g"]])
  expect_equal(s$g_rel_frob, 3)
  expect_match(s$verdict, "Lambda_W")
  w$report$Lambda_W <- NULL
  expect_error(compare(f, w), "reports loading tiers")
  w$report$Lambda_W <- matrix(numeric(), 2L, 0L)
  expect_error(compare(f, w), "reports loading tiers")

  w <- f
  w$opt$objective <- 101
  expect_false(compare(f, w)$checks[["loglik"]])
  expect_true(compare(f, w, tol_loglik = 0.01)$identical_optimum)
  w <- f
  w$report$eta[1] <- 2
  w$opt$par[1] <- 2.5
  s <- compare(f, w)
  expect_false(s$checks[["eta"]])
  expect_false(s$checks[["params"]])
  expect_match(s$verdict, "DIFFERENT optima")

  w <- f
  w$opt$convergence <- 1L
  w$sd_report$pdHess <- FALSE
  expect_false(compare(w, w)$checks[["converged"]])
  w$opt$convergence <- NULL
  w$sd_report <- NULL
  expect_false(compare(w, w)$identical_optimum)
  w <- f
  w$opt$convergence <- NA_integer_
  expect_true(compare(f, w)$identical_optimum)
  w$sd_report$pdHess <- NA
  s <- compare(f, w)
  expect_identical(s$converged_warm, NA)
  expect_false(s$checks[["converged"]])
  expect_false(s$identical_optimum)

  w <- f
  w$report$eta <- NULL
  w$opt$par <- NULL
  s <- compare(f, w)
  expect_true(s$identical_optimum)
  expect_false(s$eta_checked)
  expect_true(is.na(s$param_rel_maxdiff))
  expect_match(s$verdict, "not reported")

  cold <- f
  warm <- f
  cold$opt$par[1] <- cold$report$eta[1] <- 1e308
  warm$opt$par[1] <- warm$report$eta[1] <- -1e308
  s <- compare(cold, warm)
  expect_equal(s$param_rel_maxdiff, 2)
  expect_equal(s$eta_max_absdiff, 2)
  expect_false(s$checks[["params"]])
  expect_false(s$checks[["eta"]])
  expect_false(s$identical_optimum)

  w <- f
  f$opt$objective <- 1e308
  w$opt$objective <- -1e308
  expect_error(compare(f, w), "non-finite")
})

test_that("EVA density and curvature validate family, scale and trial vectors", {
  density <- gllvmTMB:::.eva_delta_log_density
  curvature <- gllvmTMB:::.eva_delta_curvature
  eta <- matrix(c(-1, 1), 2L)
  y <- c(0, 1)
  nt <- c(1, 2)
  for (bad in c(.guard_bad_scalars, list(-1, 0.5, 3))) {
    expect_error(density(y, nt, eta, bad, 1), "family")
    expect_error(curvature(nt, y, bad, 1), "family")
  }
  for (bad in c(.guard_bad_scalars, list(0, -1))) {
    expect_error(density(y, nt, eta, 0L, bad), "gaussian_sd")
    expect_error(curvature(nt, y, 0L, bad), "gaussian_sd")
  }
  for (bad in list(NULL, 1, c(1, NA), c(1, Inf), c("1", "2"), matrix(nt))) {
    expect_error(density(y, bad, eta, 1L, 1), "n_trials")
    expect_error(curvature(bad, y, 1L, 1), "n_trials")
  }
  for (bad in list(c(-1, 1), c(1, 1.5))) {
    expect_error(density(y, bad, eta, 1L, 1), "non-negative integers")
    expect_error(curvature(bad, y, 1L, 1), "non-negative integers")
  }
  for (bad in list(numeric(), c(1, Inf), c(1, NA), "1", matrix(y))) {
    expect_error(curvature(nt, bad, 1L, 1), "mu")
    expect_error(density(bad, nt, eta, 1L, 1), "y")
  }
  for (bad in list(1:2, matrix(1), matrix(1, 2, 0), matrix("a", 2),
                   matrix(Inf, 2), matrix(NA_real_, 2))) {
    expect_error(density(y, nt, bad, 1L, 1), "eta")
  }
  expect_error(density(c(-1, 1), nt, eta, 2L, 1), "non-negative")
  expect_error(density(c(0.5, 1), nt, eta, 1L, 1), "non-negative")
  expect_error(density(c(2, 1), nt, eta, 1L, 1), "cannot exceed")
  expect_error(density(1, 1, matrix(1000), 2L, 1), "Non-finite")
  expect_error(curvature(1, 1000, 2L, 1), "Non-finite")
  expect_error(curvature(1, 0, 0L, 1e-300), "Non-finite")
})

test_that("EVA family-specific fields accept only caller-safe omissions", {
  density <- gllvmTMB:::.eva_delta_log_density
  curvature <- gllvmTMB:::.eva_delta_curvature
  y <- c(0, 1)
  nt <- c(1, 2)
  mu <- c(-1, 1)
  eta <- matrix(mu, ncol = 1L)

  for (fam in c(0L, 2L)) {
    expect_equal(density(y, NULL, eta, fam, 1),
                 density(y, nt, eta, fam, 1))
    expect_equal(curvature(NULL, mu, fam, 1),
                 curvature(nt, mu, fam, 1))
    expect_equal(density(y, c(-1, 0.5), eta, fam, 1),
                 density(y, nt, eta, fam, 1))
    expect_equal(curvature(c(-1, 0.5), mu, fam, 1),
                 curvature(nt, mu, fam, 1))
    for (bad in list(1, c(1, Inf), c(NA, 1), matrix(nt), c("1", "2"))) {
      expect_error(density(y, bad, eta, fam, 1), "n_trials")
      expect_error(curvature(bad, mu, fam, 1), "n_trials")
    }
  }

  for (fam in c(1L, 2L)) {
    for (unused in list(NULL, 0, -1, NA_real_)) {
      expect_equal(density(y, nt, eta, fam, unused),
                   density(y, nt, eta, fam, 1))
      expect_equal(curvature(nt, mu, fam, unused),
                   curvature(nt, mu, fam, 1))
    }
  }
})

test_that("EVA log densities and curvature agree with distribution identities", {
  density <- gllvmTMB:::.eva_delta_log_density
  curvature <- gllvmTMB:::.eva_delta_curvature
  y <- c(0, 1, 2)
  nt <- c(2, 3, 4)
  mu <- c(-0.7, 0, 0.8)
  eta <- cbind(mu, mu + 0.5)
  for (fam in 0:2) {
    ell <- density(y, nt, eta, fam, 1.3)
    expect_identical(dim(ell), c(3L, 2L))
    one_node <- density(y, nt, matrix(mu), fam, 1.3)
    expect_identical(dim(one_node), c(3L, 1L))
    expect_equal(as.numeric(one_node), as.numeric(ell[, 1L]))
    for (j in 1:2) {
      expected <- switch(
        fam + 1L,
        stats::dnorm(y, eta[, j], 1.3, log = TRUE),
        stats::dbinom(y, nt, stats::plogis(eta[, j]), log = TRUE),
        stats::dpois(y, exp(eta[, j]), log = TRUE)
      )
      expect_equal(as.numeric(ell[, j]), expected, tolerance = 1e-12)
    }
    h <- 1e-4
    f <- function(x) drop(density(y, nt, matrix(x), fam, 1.3))
    numerical <- (f(mu + h) - 2 * f(mu) + f(mu - h)) / h^2
    expect_equal(curvature(nt, mu, fam, 1.3), numerical, tolerance = 1e-5)
  }
  expect_equal(curvature(nt, mu, 0L, 2), rep(-0.25, 3))
  expect_equal(curvature(nt, mu, 2L, 1), -exp(mu))
  expect_equal(curvature(nt, rep(0, 3), 1L, 1), -nt / 4)
  expect_equal(as.numeric(density(0, 0, matrix(0), 1L, 1)), 0)

  ## Extreme logits must not cause cancellation or Inf - Inf when all
  ## trials have the outcome favoured by the predictor.
  extreme <- density(c(0, 2), c(2, 2), matrix(c(-1e308, 1e308)), 1L, 1)
  expect_equal(as.numeric(extreme), c(0, 0))
  expect_error(density(0, 2, matrix(1e308), 1L, 1),
               "Non-finite log density")
})

test_that("EVA surrogate and delta reject recycling and undefined moments", {
  surrogate <- gllvmTMB:::.eva_delta_surrogate
  delta <- gllvmTMB:::.eva_delta_i
  args <- list(y = c(0, 1), n_trials = c(1, 1), mu = c(0, 0.5),
               v = c(0.1, 0.2), family = 1L)
  for (fun in list(surrogate, delta)) {
    for (nm in c("y", "n_trials", "mu", "v")) {
      x <- args
      x[[nm]] <- 1
      expect_error(do.call(fun, x), "equal length")
    }
    for (nm in c("mu", "v")) {
      for (bad in list(c(1, Inf), c(NA, 0), c(NaN, 0),
                       c("1", "2"), matrix(1:2), c(TRUE, FALSE))) {
        x <- args
        x[[nm]] <- bad
        expect_error(do.call(fun, x), "mu must be finite")
      }
    }
    x <- args
    x$v <- c(0, -1e-12)
    expect_error(do.call(fun, x), "non-negative")
    x <- args
    x$family <- 1.5
    expect_error(do.call(fun, x), "family")

    ## Only Gaussian diagnostics consume gaussian_sd.
    for (fam in c(1L, 2L)) {
      x <- args
      x$family <- fam
      reference <- do.call(fun, x)
      x$gaussian_sd <- 0
      expect_equal(do.call(fun, x), reference)
      x$gaussian_sd <- -1
      expect_equal(do.call(fun, x), reference)
    }
    x <- args
    x$family <- 0L
    x$gaussian_sd <- 0
    expect_error(do.call(fun, x), "gaussian_sd")
    x$gaussian_sd <- -1
    expect_error(do.call(fun, x), "gaussian_sd")

    ## Explicit NULL is a valid non-binomial trial placeholder. Supplying
    ## a vector still requires finite values and observation alignment.
    for (fam in c(0L, 2L)) {
      x <- args
      x$family <- fam
      reference <- do.call(fun, x)
      x["n_trials"] <- list(NULL)
      expect_equal(do.call(fun, x), reference)
      x$n_trials <- 1
      expect_error(do.call(fun, x), "equal length")
      x$n_trials <- c(1, Inf)
      expect_error(do.call(fun, x), "n_trials")
    }
    x <- args
    x["n_trials"] <- list(NULL)
    expect_error(do.call(fun, x), "equal length")

    expect_error(fun(numeric(), numeric(), numeric(), numeric(), 0L), "finite")
    expect_error(fun(c(2, 1), c(1, 1), c(0, 0), c(0, 0), 1L),
                 "cannot exceed")
  }
  for (bad in c(.guard_bad_scalars, list(0, -1, 2, 2.5, 3e9))) {
    expect_error(do.call(delta, c(args, list(H = bad))), "H")
  }
  expect_error(surrogate(1, 1, 700, 1e20, 2L), "Non-finite Taylor surrogate")

  ## sqrt(2 * v) can overflow before the square root. The rescaled
  ## construction keeps eta finite, but a Poisson log density can still
  ## overflow and must be rejected at the density guard.
  expect_error(delta(1, 1, 0, 1e308, 2L), "Non-finite log density")
  expect_equal(delta(0, 0, 0, 1e308, 1L), 0)
})

test_that("EVA delta obeys Gaussian, zero-variance and Poisson identities", {
  delta <- gllvmTMB:::.eva_delta_i
  surrogate <- gllvmTMB:::.eva_delta_surrogate
  y <- c(0, 1, 2)
  nt <- rep(3L, 3)
  mu <- c(-0.4, 0, 0.5)
  v <- c(0.1, 0.2, 0.4)
  expect_equal(delta(y, nt, mu, v, 0L, gaussian_sd = 1.7),
               rep(0, 3), tolerance = 1e-11)
  expect_equal(surrogate(y, nt, mu, v, 0L, 1.7),
               stats::dnorm(y, mu, 1.7, log = TRUE) - v / (2 * 1.7^2))
  for (fam in 0:2) {
    expect_equal(delta(y, nt, mu, rep(0, 3), fam),
                 rep(0, 3), tolerance = 1e-11)
  }
  exact <- -exp(mu) * (exp(v / 2) - 1 - v / 2)
  observed <- delta(y, nt, mu, v, 2L)
  expect_equal(observed, exact, tolerance = 1e-10)
  expect_true(all(observed < 0))
  expect_equal(delta(y + 1, nt, mu, v, 2L), observed, tolerance = 1e-10)
  expect_equal(delta(y, nt, mu, v, 1L),
               delta(nt - y, nt, -mu, v, 1L), tolerance = 1e-10)
  expect_length(delta(1, 1, 0, 0.1, 1L), 1L)
  expect_null(names(delta(y, nt, stats::setNames(mu, letters[1:3]), v, 2L)))
})

test_that("EVA summary validates probabilities and reports concentration", {
  summarize <- gllvmTMB:::.eva_delta_summary
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, "1", TRUE,
                   matrix(1), list(1), 1 + 1i)) {
    expect_error(summarize(bad), "delta must")
  }
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, "1", TRUE,
                   matrix(1), -0.01, 1.01, c(0, NA), c(0, 2))) {
    expect_error(summarize(1:3, bad), "probs")
  }
  expect_error(summarize(c(1e308, -1e308)), "total absolute")
  s <- summarize(c(-9, rep(1, 9)), c(0, 0.5, 1))
  expect_identical(s$n, 10L)
  expect_equal(s$total, 0)
  expect_equal(s$max_abs, 9)
  expect_identical(s$which_max, 1L)
  expect_equal(unname(s$quantiles), c(1, 1, 9))
  expect_equal(s$top_decile_share, 0.5)
  expect_identical(s$n_for_half, 1L)
  diffuse <- summarize(rep(1, 10))
  expect_equal(diffuse$top_decile_share, 0.1)
  expect_identical(diffuse$n_for_half, 5L)
  zero <- summarize(rep(0, 4))
  expect_identical(zero$top_decile_share, NA_real_)
  expect_identical(zero$n_for_half, NA_integer_)
  expect_identical(zero$which_max, 1L)
  expect_equal(summarize(-3)$top_decile_share, 1)
  expect_equal(summarize(1:3, c(1, 0, 1))$quantiles,
               stats::quantile(1:3, c(1, 0, 1)))
})

test_that("EVA fit extraction checks report, objective, data and indices", {
  extract <- gllvmTMB:::.eva_delta_from_fit
  fit <- .guard_eva_fit()
  for (bad in list(NULL, 1, "fit", data.frame(a = 1))) {
    expect_error(extract(bad), "fit list")
  }
  for (bad in list(NULL, 1, list(), list(mu_by_obs = 1))) {
    x <- fit
    x$report <- bad
    expect_error(extract(x), "no usable report")
  }
  expect_error(extract(fit, 2L), "H")
  for (bad in list("", " ", 1, TRUE, NA_real_, c("a", "b"),
                   matrix("healthy"), character())) {
    x <- fit
    x$status <- bad
    expect_error(extract(x), "status")
  }
  for (bad in list(NULL, 1, "bad")) {
    x <- fit
    x$objective <- bad
    expect_error(extract(x), "objective")
    x <- fit
    x$objective$env <- bad
    expect_error(extract(x), "environment")
    x <- fit
    x$objective$env$data <- bad
    expect_error(extract(x), "data list")
  }
  for (nm in c("y", "family", "unit_id", "trait_id")) {
    x <- fit
    x$objective$env$data[[nm]] <- NULL
    expect_error(extract(x), paste0("missing: ", nm))
  }

  ## Binomial trial counts are required even though Gaussian scale is not.
  x <- fit
  x$objective$env$data$n_trials <- NULL
  expect_error(extract(x), "missing: n_trials")
  for (bad in list(1, c(1, 2, Inf), c(1, -1, 2), c(1, 2, 2.5))) {
    x <- fit
    x$objective$env$data$n_trials <- bad
    expect_error(extract(x), "equal length|n_trials")
  }
  x <- fit
  x$objective$env$data$n_trials <- c(2L, 2L, 1L)
  expect_error(extract(x), "cannot exceed")

  for (nm in c("mu_by_obs", "v_by_obs")) {
    for (bad in list(letters[1:3], c(NA, 0, 1), c(0, Inf, 1),
                     numeric(), matrix(1, 2, 2))) {
      x <- fit
      x$report[[nm]] <- bad
      expect_error(extract(x), "finite numeric")
    }
    x <- fit
    x$report[[nm]] <- 1:2
    expect_error(extract(x), "equal length")
  }
  x <- fit
  x$report$v_by_obs[1] <- -1
  expect_error(extract(x), "non-negative")
  for (nm in c("unit_id", "trait_id")) {
    for (bad in list(1, c(1, 2, NA), c(1, 2, Inf), c(0, 1, -1),
                     c(0, 1, 1.5), c(0, 1, 3e9), letters[1:3],
                     matrix(0:2))) {
      x <- fit
      x$objective$env$data[[nm]] <- bad
      expect_error(extract(x), nm)
    }
  }
  x <- fit
  x$objective$env$data$family <- 1.9
  expect_error(extract(x), "family")

  ## Gaussian scale is required and strictly positive for Gaussian fits.
  for (bad in c(.guard_bad_scalars, list(0, -1))) {
    x <- fit
    x$objective$env$data$family <- 0L
    x$objective$env$data$gaussian_sd <- bad
    expect_error(extract(x), "gaussian_sd")
  }
})

test_that("EVA fit extraction respects family-specific objective fields", {
  extract <- gllvmTMB:::.eva_delta_from_fit
  fit <- .guard_eva_fit()

  for (fam in c(1L, 2L)) {
    x <- fit
    x$objective$env$data$family <- fam
    reference <- extract(x)
    for (unused in list(NULL, -1, 0, NA_real_)) {
      x$objective$env$data$gaussian_sd <- unused
      expect_equal(extract(x), reference)
    }
  }

  for (fam in c(0L, 2L)) {
    x <- fit
    x$objective$env$data$family <- fam
    reference <- extract(x)
    x$objective$env$data$n_trials <- NULL
    expect_equal(extract(x), reference)
    if (fam == 2L) {
      x$objective$env$data$gaussian_sd <- NULL
      expect_equal(extract(x), reference)
    }

    ## An omitted trial field is safe; supplied malformed or misaligned
    ## vectors must not be silently recycled by the EVA diagnostic.
    x$objective$env$data$n_trials <- 1L
    expect_error(extract(x), "equal length")
    x$objective$env$data$n_trials <- c(1, NA_real_, 1)
    expect_error(extract(x), "n_trials")
  }

  x <- fit
  x$objective$env$data$family <- 0L
  x$objective$env$data$n_trials <- NULL
  x$objective$env$data$gaussian_sd <- 1.7
  s <- extract(x)
  expect_equal(s$data$delta, rep(0, 3), tolerance = 1e-11)
  expect_equal(s$data$surrogate,
               stats::dnorm(x$objective$env$data$y, s$data$mu, 1.7,
                            log = TRUE) - s$data$v / (2 * 1.7^2))
})

test_that("EVA fit extraction preserves observation alignment and warning semantics", {
  extract <- gllvmTMB:::.eva_delta_from_fit
  fit <- .guard_eva_fit()
  s <- extract(fit)
  expect_named(s, c("data", "summary", "H"))
  expect_identical(s$H, 21L)
  expect_named(s$data, c("obs", "unit_id", "trait_id", "mu", "v",
                         "surrogate", "delta"))
  expect_identical(s$data$obs, 1:3)
  expect_identical(s$data$unit_id, 0:2)
  expect_identical(s$data$trait_id, rep(0L, 3L))
  expect_equal(s$data$mu, fit$report$mu_by_obs)
  expect_equal(s$data$v, fit$report$v_by_obs)
  d <- fit$objective$env$data
  expected <- gllvmTMB:::.eva_delta_i(
    d$y, d$n_trials, fit$report$mu_by_obs, fit$report$v_by_obs,
    d$family, d$gaussian_sd
  )
  expect_equal(s$data$delta, expected)
  expect_equal(s$summary, gllvmTMB:::.eva_delta_summary(expected))
  env <- new.env(parent = emptyenv())
  env$data <- d
  fit$objective$env <- env
  expect_equal(extract(fit), s)

  ## Reports can retain singleton dimensions without changing the
  ## observation order or the vector-valued diagnostic output.
  for (nm in c("mu_by_obs", "v_by_obs")) {
    for (shape in list(c(3L, 1L), c(1L, 3L), c(1L, 3L, 1L))) {
      x <- fit
      x$report[[nm]] <- array(x$report[[nm]], dim = shape)
      expect_equal(extract(x), s)
    }
  }

  fit$report$mu_by_obs <- matrix(fit$report$mu_by_obs, ncol = 1L)
  fit$report$v_by_obs <- matrix(fit$report$v_by_obs, nrow = 1L)
  expect_equal(extract(fit), s)
  fit$status <- c(status = "healthy")
  expect_equal(extract(fit), s)

  for (missing in list(NULL, NA_character_, NA)) {
    x <- fit
    x$status <- missing
    expect_warning(out <- extract(x), "not healthy.*unknown")
    expect_equal(out, s)
  }
  fit$status <- "unhealthy"
  expect_warning(out <- extract(fit), "not healthy")
  expect_equal(out, s)
})

test_that("structured guard failures include actionable next steps", {
  message_for <- function(expr) {
    tryCatch(force(expr), error = function(e) conditionMessage(e))
  }
  expect_match(message_for(gllvmTMB:::.vgh_to_laplace_start(NULL)),
               "Supply the complete result")
  expect_match(message_for(gllvmTMB:::.vgh_read_loglik(list(), "cold")),
               "Supply a fit")
  expect_match(message_for(gllvmTMB:::.eva_delta_summary(numeric())),
               "Supply the per-observation")
})
