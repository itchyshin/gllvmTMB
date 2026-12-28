## #2289: with `latent(..., unique = FALSE)` and one row per trait x unit cell,
## the shared Gaussian residual variance is each trait's unique variance.
## `extract_communality()` left it out (all 1s) and `gllvmTMB_diagnose()` called
## a Heywood case healthy.

long_2289 <- function(Y) {
  data.frame(
    y = as.vector(Y),
    unit = factor(rep(seq_len(nrow(Y)), times = ncol(Y))),
    trait = factor(rep(colnames(Y), each = nrow(Y)), levels = colnames(Y))
  )
}

fit_2289 <- function(df, unique = FALSE) {
  form <- if (unique) {
    y ~ 0 + trait + latent(1 | unit, d = 1, unique = TRUE)
  } else {
    y ~ 0 + trait + latent(1 | unit, d = 1, unique = FALSE)
  }
  suppressWarnings(suppressMessages(gllvmTMB(
    form, data = df, trait = "trait", unit = "unit", family = gaussian()
  )))
}

## One factor, residual SD 0.5. `scale` multiplies the last trait.
sim_2289 <- function(scale = 1, n = 150) {
  set.seed(2289)
  lambda <- c(0.9, 0.7, -0.6, 0.8, 0.5)
  Y <- outer(stats::rnorm(n), lambda) +
    matrix(stats::rnorm(n * 5, sd = 0.5), n, 5)
  Y[, 5] <- Y[, 5] * scale
  colnames(Y) <- paste0("t", 1:5)
  Y
}

expected_c2 <- function(fit) {
  shared <- rowSums(as.matrix(fit$report$Lambda_B)^2)
  unname(shared / (shared + fit$report$sigma_eps[1L]^2))
}

uniqueness_row <- function(fit) {
  chk <- check_gllvmTMB(fit)
  chk[chk$component == "near_zero_uniqueness_unit", , drop = FALSE]
}

test_that("same-scale unique = FALSE fit: communality uses sigma_eps^2, no Heywood flag", {
  skip_on_cran()
  fit <- fit_2289(long_2289(sim_2289()))
  c2 <- suppressMessages(extract_communality(fit))
  expect_named(c2, paste0("t", 1:5))
  expect_equal(unname(c2), expected_c2(fit), tolerance = 1e-10)
  truth <- c(0.9, 0.7, 0.6, 0.8, 0.5)^2
  expect_lt(max(abs(c2 - truth / (truth + 0.25))), 0.15)
  ## sigma_eps^2 is a fitted variance, not a link residual.
  expect_equal(
    suppressMessages(extract_communality(fit, link_residual = "none")), c2
  )
  expect_identical(fit$fit_health$convergence_status, "converged")
  expect_identical(uniqueness_row(fit)$status, "PASS")
  dx <- suppressMessages(gllvmTMB_diagnose(fit, verbose = FALSE))
  expect_false(any(grepl("Heywood", dx$hints)))
  expect_equal(dx$communality_B, c2)
})

test_that("mixed-scale unique = FALSE fit is flagged as a Heywood case", {
  skip_on_cran()
  fit <- fit_2289(long_2289(sim_2289(scale = 200)))
  c2 <- suppressMessages(extract_communality(fit))
  expect_equal(unname(c2), expected_c2(fit), tolerance = 1e-10)
  expect_gt(c2[["t5"]], 0.999)
  expect_lt(c2[["t5"]], 1)
  expect_lt(max(c2[1:4]), 0.9)

  expect_identical(fit$opt$convergence, 0L)
  expect_identical(fit$fit_health$convergence_status, "boundary")
  expect_identical(fit$fit_health$boundary_params$name, "uniqueness_t5")
  expect_identical(fit$fit_health$boundary_params$kind, "heywood")

  row <- uniqueness_row(fit)
  expect_identical(row$status, "WARN")
  expect_match(row$message, "trait(s) t5 ", fixed = TRUE)

  msgs <- character()
  utils::capture.output(dx <- withCallingHandlers(
    gllvmTMB_diagnose(fit),
    message = function(m) {
      msgs <<- c(msgs, conditionMessage(m))
      invokeRestart("muffleMessage")
    }
  ))
  expect_true(any(grepl("Heywood case.*t5", dx$hints)))
  expect_false(any(grepl("did NOT converge", dx$hints)))
  expect_false(any(grepl("Nothing flagged", msgs)))
  expect_identical(sum(grepl("is latent-only", msgs)), 1L)
})

test_that("sigma_eps^2 is not added where it is not the tier's unique variance", {
  skip_on_cran()
  Y <- sim_2289()
  ## Psi fitted: unchanged Lambda Lambda^T + Psi definition.
  with_psi <- fit_2289(long_2289(Y), unique = TRUE)
  shared <- rowSums(as.matrix(with_psi$report$Lambda_B)^2)
  expect_equal(
    unname(suppressMessages(extract_communality(with_psi))),
    unname(shared / (shared + as.numeric(with_psi$report$sd_B)^2)),
    tolerance = 1e-10
  )
  expect_identical(nrow(uniqueness_row(with_psi)), 0L)

  ## Replicated cells: sigma_eps^2 is within-unit variance.
  set.seed(1)
  twice <- rbind(long_2289(Y), long_2289(Y))
  twice$y <- twice$y + stats::rnorm(nrow(twice), sd = 0.3)
  replicated <- fit_2289(twice)
  expect_equal(
    unname(suppressMessages(extract_communality(replicated))), rep(1, 5)
  )
  expect_identical(nrow(uniqueness_row(replicated)), 0L)
})

test_that("survival::pbc laboratory traits: platelet Heywood case (#2289)", {
  skip_on_cran()
  skip_if_not_installed("survival")
  labs <- c("bili", "chol", "albumin", "copper", "alk.phos", "ast", "trig",
            "platelet", "protime")
  pbc <- survival::pbc
  Y <- as.matrix(pbc[stats::complete.cases(pbc[, c(labs, "age", "stage")]), labs])
  logged <- setdiff(labs, c("albumin", "platelet", "protime"))
  Y[, logged] <- log(Y[, logged])
  expect_identical(nrow(Y), 276L)

  fit <- fit_2289(long_2289(Y))
  expect_equal(-fit$opt$objective, -3986.938452, tolerance = 1e-7)
  c2 <- suppressMessages(extract_communality(fit))
  expect_equal(1 - c2[["platelet"]], 5.66e-5, tolerance = 1e-2)
  expect_true(all(c2[setdiff(labs, "platelet")] < 0.08))
  expect_identical(fit$fit_health$convergence_status, "boundary")
  expect_identical(fit$fit_health$boundary_params$name, "uniqueness_platelet")
  dx <- suppressMessages(gllvmTMB_diagnose(fit, verbose = FALSE))
  expect_true(any(grepl("Heywood case.*platelet", dx$hints)))
})

test_that("two-tier fit: sigma_eps^2 joins only the per-row tier without Psi", {
  skip_on_cran()
  set.seed(2289)
  lambda_unit <- c(0.9, 0.7, -0.6, 0.8, 0.5)
  lambda_obs <- rev(lambda_unit)
  df <- expand.grid(obs = 1:240, trait = 1:5)
  df$unit <- (df$obs - 1) %/% 4 + 1
  unit_specific <- matrix(stats::rnorm(60 * 5, sd = 0.4), 60, 5)
  df$y <- lambda_unit[df$trait] * stats::rnorm(60)[df$unit] +
    unit_specific[cbind(df$unit, df$trait)] +
    lambda_obs[df$trait] * stats::rnorm(240)[df$obs] +
    stats::rnorm(nrow(df), sd = 0.5)
  df[c("obs", "unit", "trait")] <- lapply(df[c("obs", "unit", "trait")], factor)
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    y ~ 0 + trait + latent(1 | unit, d = 1, unique = TRUE) +
      latent(1 | obs, d = 1, unique = FALSE),
    data = df, trait = "trait", unit = "unit", unit_obs = "obs"
  )))
  share <- function(Lambda, own) {
    shared <- rowSums(as.matrix(Lambda)^2)
    unname(shared / (shared + own))
  }
  expect_equal(
    unname(suppressMessages(extract_communality(fit, "unit"))),
    share(fit$report$Lambda_B, as.numeric(fit$report$sd_B)^2),
    tolerance = 1e-10
  )
  expect_equal(
    unname(suppressMessages(extract_communality(fit, "unit_obs"))),
    share(fit$report$Lambda_W, fit$report$sigma_eps[1L]^2),
    tolerance = 1e-10
  )
})
