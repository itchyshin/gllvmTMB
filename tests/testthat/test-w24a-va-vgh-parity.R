## Small complete grid, with each unit observed on both traits.
.w24_vgh <- function(..., fun = .vgh_validate_data) {
  args <- list(y = c(0, 1, 1, 0, 1, 1), n_trials = rep(1L, 6),
               X = matrix(1, 6, 1), unit_id = rep(1:3, each = 2),
               trait_id = rep(1:2, 3), q = 1L)
  overrides <- list(...)
  args[names(overrides)] <- overrides
  do.call(fun, args)
}

.w24_error <- function(expr, pattern) {
  err <- tryCatch(expr, error = identity)
  expect_s3_class(err, "rlang_error")
  expect_match(conditionMessage(err), pattern)
  expect_match(conditionMessage(err),
               "Use |Choose |Supply |Provide |Remove |Reduce |Renumber |Omit |Set |Repeat |Allow ")
}

test_that("VGH uses the Julia bridge spellings with canonical R codes and links", {
  aliases <- list(gaussian_anchor = c(" Gaussian ", "NORMAL", "gaussian_anchor"),
                  binomial = c("Binomial", "bernoulli", "BINOMIAL_LOGIT",
                               " Bernoulli_Logit\t"),
                  poisson = " PoIsSoN\n")
  for (i in seq_along(aliases)) {
    for (key in aliases[[i]]) {
      family <- names(aliases)[i]
      link <- c("identity", "logit", "log")[i]
      expect_identical(.vgh_family(key)$name, family)
      v <- .w24_vgh(family = key, link = link)
      expect_identical(v$family_name, family)
      expect_identical(v$family, i - 1L)
      expect_identical(v$link, link)
    }
  }
  for (key in list(NULL, 1L, TRUE, NA, NA_character_, character(),
                   factor("binomial"), matrix("binomial"), c("poisson", "binomial"),
                   "", "  ", "nbinom2", "bernoulli_probit", "binomial_cloglog")) {
    .w24_error(.vgh_family(key), "family_name|gaussian_anchor, binomial and poisson")
    .w24_error(.w24_vgh(family = key), "family_name|gaussian_anchor, binomial and poisson")
  }
  .w24_error(.w24_vgh(family = "normal"), "identity link")
  .w24_error(.w24_vgh(family = "Bernoulli", link = "probit"), "logit link")
})

test_that("VGH rejects unsafe orders before coercion or fitting", {
  for (bad in list(NULL, numeric(), NA, NaN, Inf, -Inf, 0, -1, 1.5, 202, 1e30,
                   c(1, 2), "15", TRUE, matrix(1))) {
    .w24_error(.vgh_gh_rule(bad), "Q must be one integer")
    .w24_error(.w24_vgh(Q = bad), "Q must be one integer")
  }
  .w24_error(.w24_vgh(Q = 1.5, fun = .vgh_fit), "Q must be one integer")
  expect_identical(.vgh_gh_rule(1), list(z = 0, w = 1, order = 1L))
  rule <- .vgh_gh_rule(3)
  expect_equal(sum(rule$w), 1)
  expect_equal(sum(rule$w * rule$z^4), 3)
  expect_identical(.vgh_order(201), 201L)
})

test_that("VGH checks dimensions and indices before integer arithmetic", {
  for (bad in list(NA_real_, Inf, 0, -1, 1.5, 1e20, c(1, 2), TRUE, "2", matrix(2))) {
    .w24_error(.w24_vgh(q = bad), "q must be one integer")
    .w24_error(.w24_vgh(N = bad), "N and T")
    .w24_error(.w24_vgh(T = bad), "N and T")
  }
  .w24_error(.w24_vgh(q = 7), "q must be one integer")
  .w24_error(.w24_vgh(q = 3), "q must not exceed T")
  .w24_error(.w24_vgh(N = .Machine$integer.max), "complete observation")
  for (bad in list(rep(NA_real_, 6), rep(Inf, 6), rep(1.5, 6), rep(1e30, 6),
                   rep("1", 6), matrix(1, 6), c(0, 1, 2, 1, 2, 3), -1:4)) {
    .w24_error(.w24_vgh(unit_id = bad, N = 3), "unit_id")
    .w24_error(.w24_vgh(trait_id = bad, T = 2), "trait_id")
  }
  .w24_error(.w24_vgh(trait_id = c(1, 1, 1, 2, 1, 2)), "complete observation")
  .w24_error(.w24_vgh(unit_id = 1:3), "equal length")
  .w24_error(.w24_vgh(trait_id = 1:2), "equal length")
  v <- .w24_vgh(unit_id = rep(0:2, each = 2), trait_id = rep(0:1, 3), q = 2)
  expect_identical(v$unit_id, .w24_vgh()$unit_id)
  expect_identical(v$trait_id, .w24_vgh()$trait_id)
  expect_identical(v$q, 2L)
  expect_equal(.vgh_long_to_wide(v)$Y, matrix(v$y, 3, byrow = TRUE))
})

test_that("VGH checks the design used by the wide fit", {
  for (bad in list(1:6, matrix(1, 5), matrix(1, 6, 0), matrix("x", 6),
                   matrix(NA_real_, 6), matrix(Inf, 6))) {
    .w24_error(.w24_vgh(X = bad), "finite numeric matrix")
  }
  .w24_error(.w24_vgh(X = matrix(1, 6, 2)), "full column rank")
  .w24_error(.w24_vgh(X = matrix(1:6)), "constant within a unit")
  X <- cbind(1, rep(1:3, each = 2))
  expect_equal(.vgh_long_to_wide(.w24_vgh(X = X))$X, unname(X[c(1, 3, 5), ]))
})

test_that("VGH validates counts before coercion and keeps Gaussian data continuous", {
  for (bad in list(numeric(), rep("1", 6), matrix(1, 6), rep(NA_real_, 6),
                   rep(NaN, 6), rep(Inf, 6))) {
    .w24_error(.w24_vgh(y = bad), "y must be finite")
    .w24_error(.w24_vgh(n_trials = bad), "n_trials")
  }
  for (bad in c(-1, 1.5, 1e30)) {
    .w24_error(.w24_vgh(y = rep(bad, 6)), "integer counts in 0")
    .w24_error(.w24_vgh(n_trials = rep(bad, 6)), "n_trials")
    .w24_error(.w24_vgh(y = rep(bad, 6), family = "Poisson", link = "log"),
               "non-negative integer counts")
  }
  .w24_error(.w24_vgh(n_trials = rep(0, 6)), "n_trials")
  .w24_error(.w24_vgh(y = rep(2, 6)), "integer counts in 0")
  grouped <- .w24_vgh(y = rep(2, 6), n_trials = rep(2, 6))
  expect_identical(grouped$n_trials, rep(2L, 6))
  for (bad in list(0, -1, NA_real_, Inf, "1", TRUE, c(1, 2), matrix(1))) {
    .w24_error(.w24_vgh(family = "normal", link = "identity", gaussian_sd = bad),
               "gaussian_sd")
  }
  g <- .w24_vgh(family = "normal", link = "identity", y = rep(-0.25, 6),
                gaussian_sd = 0.5, n_trials = rep(2, 6))
  expect_equal(g$y, rep(-0.25, 6))
  expect_identical(g$n_trials, rep(1L, 6))
})

test_that("VGH rejects malformed loop controls and preserves SQUAREM fallback", {
  for (bad in list(NA_real_, Inf, -1, "1", c(1, 2))) {
    .w24_error(.w24_vgh(fun = .vgh_fit, maxit = bad), "maxit")
    .w24_error(.w24_vgh(fun = .vgh_fit, n_inner = bad), "n_inner")
    .w24_error(.w24_vgh(fun = .vgh_fit, tol = bad), "tol")
  }
  .w24_error(.w24_vgh(fun = .vgh_fit, maxit = 0), "maxit")
  .w24_error(.w24_vgh(fun = .vgh_fit, n_inner = 1.5), "n_inner")
  expect_equal(.vgh_squarem_alpha(c(3, 4), c(0, 1)), -5)
  expect_equal(.vgh_squarem_alpha(1, 2), -1)
  expect_equal(.vgh_squarem_alpha(1, 0), -1)
  expect_equal(.vgh_squarem_alpha(Inf, 1), -1)
  expect_equal(.vgh_squarem_alpha(1, NA_real_), -1)
})
