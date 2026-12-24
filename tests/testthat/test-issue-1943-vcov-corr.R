## Issue #1943: vcov(fit, corr = TRUE) must return correlations, not covariance.

test_that("#1943 vcov(..., corr = TRUE) returns a correlation matrix", {
  skip_on_cran()
  set.seed(26)
  Tn <- 3L
  d <- 2L
  n <- 32L
  Lam <- matrix(stats::rnorm(Tn * d, sd = 0.4), Tn, d)
  U <- matrix(stats::rnorm(n * Tn), n, Tn) %*% t(chol(Lam %*% t(Lam) + diag(0.25, Tn)))
  df <- expand.grid(trait_idx = seq_len(Tn), unit = seq_len(n))
  df$site <- factor(df$unit)
  df$trait <- factor(paste0("t", df$trait_idx), levels = paste0("t", seq_len(Tn)))
  df$value <- stats::rpois(nrow(df), lambda = exp(0.3 + U[cbind(df$unit, df$trait_idx)]))
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 2),
    data = df, unit = "site", family = stats::poisson()
  ))
  V <- vcov(fit)
  C <- vcov(fit, corr = TRUE)

  expect_false(identical(V, C))
  expect_identical(dimnames(C), dimnames(V))
  free <- stats::complete.cases(diag(C))
  expect_equal(unname(diag(C)[free]), rep(1, sum(free)), tolerance = 1e-6)
  expect_equal(C, stats::cov2cor(V), tolerance = 1e-8, ignore_attr = TRUE)

  ## A coefficient held fixed has no sampling covariance or correlation.
  fixed_fit <- fit
  fixed_fit$Xcoef_fixed$status <- c("estimated", "estimated", "fixed")
  cv <- fixed_fit$sd_report$cov.fixed
  idx <- which(rownames(cv) == "b_fix")
  fixed_fit$sd_report$cov.fixed <- cv[-idx[3L], -idx[3L], drop = FALSE]
  fixed_cor <- vcov(fixed_fit, corr = TRUE)
  expect_true(all(is.na(fixed_cor[3L, ])))
  expect_true(all(is.na(fixed_cor[, 3L])))
  expect_equal(unname(fixed_cor[1:2, 1:2]),
               unname(stats::cov2cor(V[1:2, 1:2])), tolerance = 1e-8)
})

test_that("#1943 vcov(..., corr = TRUE) keeps pinned coefficients NA without a warning", {
  skip_on_cran()
  set.seed(1943)
  df <- expand.grid(trait = factor(c("a", "b")), site = factor(seq_len(40L)))
  df$x <- rep(stats::rnorm(40L), each = 2L)
  df$value <- stats::rnorm(nrow(df), 0.3 * df$x)
  pinned <- "traita:x"
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + trait:x,
    data = df, unit = "site", family = stats::gaussian(),
    Xcoef_fixed = stats::setNames(0, pinned)
  )))
  V <- vcov(fit)
  expect_no_warning(C <- vcov(fit, corr = TRUE))
  free <- setdiff(rownames(V), pinned)
  expect_length(free, 3L)
  expect_true(all(is.na(C[pinned, ])) && all(is.na(C[, pinned])))
  expect_equal(C[free, free], stats::cov2cor(V[free, free]), tolerance = 1e-8)
  expect_identical(dimnames(C), dimnames(V))
})

test_that("#1943 vcov(..., corr = TRUE) gives NA for a zero or negative variance", {
  skip_on_cran()
  set.seed(1943)
  df <- expand.grid(trait = factor(c("a", "b")), site = factor(seq_len(40L)))
  df$x <- rep(stats::rnorm(40L), each = 2L)
  df$value <- stats::rnorm(nrow(df), 0.3 * df$x)
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + trait:x,
    data = df, unit = "site", family = stats::gaussian()
  ))
  idx <- which(rownames(fit$sd_report$cov.fixed) == "b_fix")
  fit$sd_report$cov.fixed[idx[1L], idx[1L]] <- 0
  fit$sd_report$cov.fixed[idx[2L], idx[2L]] <- -0.01
  expect_no_warning(C <- vcov(fit, corr = TRUE))
  expect_true(all(is.na(C[1:2, ])) && all(is.na(C[, 1:2])))
  expect_equal(unname(diag(C)[3:4]), c(1, 1))
})
