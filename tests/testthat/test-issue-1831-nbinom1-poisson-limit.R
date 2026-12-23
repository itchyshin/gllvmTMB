## refs #1831: the decided rule counts a dispersion at its limit as a boundary.
## nbinom1() has Var(y) = mu * (1 + phi), so phi -> 0 is the Poisson limit. A
## fit there was "converged" with empty boundary_params.

nb1_object <- function(phi) {
  list(
    tmb_data = list(family_id_vec = rep(15L, length(phi)),
                    trait_id = seq_along(phi) - 1L),
    report = list(phi_nbinom1 = phi)
  )
}

test_that("an nbinom1 dispersion at the Poisson limit is a boundary parameter", {
  floor <- eval(formals(check_gllvmTMB)$phi_nbinom1_floor_thresh)
  expect_identical(floor, 1e-3)
  at <- function(phi) gllvmTMB:::.gllvmTMB_dispersion_ceiling_params(nb1_object(phi))
  expect_null(at(c(0.02, 5)))
  expect_null(at(floor * 1.01))
  expect_identical(at(floor)$kind, "dispersion")
  expect_identical(nrow(at(c(3e-10, 0.3, 4e-8))), 2L)
  ## The upper end is still flagged.
  expect_identical(nrow(at(c(0.3, 1e4))), 1L)
})

test_that("the lower limit is nbinom1 only: a small NB2 or beta-binomial phi is not the simpler model", {
  small <- function(fid, report) {
    gllvmTMB:::.gllvmTMB_dispersion_ceiling_params(list(
      tmb_data = list(family_id_vec = fid, trait_id = 0L),
      report = stats::setNames(list(1e-8), report)
    ))
  }
  expect_null(small(5L, "phi_nbinom2"))
  expect_null(small(11L, "phi_truncnb2"))
  expect_null(small(8L, "phi_betabinom"))
  expect_null(small(9L, "df_student"))
})

test_that("nbinom1 on Poisson counts is a boundary fit and check_gllvmTMB() warns", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  set.seed(1)
  n <- 200L
  d <- expand.grid(unit = factor(seq_len(n)), trait = factor(c("a", "b", "c")))
  d$value <- stats::rpois(nrow(d), exp(1 + 0.3 * as.integer(d$trait)))
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait, data = d, unit = "unit", trait = "trait",
    family = nbinom1()
  )))
  phi <- fit$report$phi_nbinom1
  expect_true(all(phi[1:2] < 1e-6))
  expect_gt(phi[3], 1e-3)
  expect_identical(fit$fit_health$convergence_status, "boundary")
  expect_false(fit$fit_health$converged)
  bp <- fit$fit_health$boundary_params
  expect_setequal(bp$name, c("phi_nbinom1_a", "phi_nbinom1_b"))
  expect_identical(unique(bp$kind), "dispersion")
  ## The restart gate reads `boundary_flags`, which must not change.
  expect_identical(fit$fit_health$boundary_flags, character(0))

  chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
  rows <- chk[startsWith(chk$component, "boundary_phi_nbinom1_"), ]
  expect_identical(rows$status, c("WARN", "WARN", "PASS"))
  expect_match(rows$message[1], "Poisson limit", fixed = TRUE)
  expect_match(rows$action[1], "poisson()", fixed = TRUE)
  expect_identical(chk$status[chk$component == "boundary_flags"], "WARN")
  expect_identical(chk$status[chk$component == "convergence_status"], "WARN")
  ## The floor is the caller's to move, as the ceiling is.
  chk0 <- check_gllvmTMB(fit, laplace_accuracy = FALSE, phi_nbinom1_floor_thresh = 0)
  expect_true(all(chk0$status[startsWith(chk0$component, "boundary_phi_nbinom1_")] == "PASS"))
})

test_that("an ordinary overdispersed nbinom1 fit is not flagged", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  set.seed(2)
  n <- 200L
  d <- expand.grid(unit = factor(seq_len(n)), trait = factor(c("a", "b", "c")))
  mu <- exp(1 + 0.3 * as.integer(d$trait))
  d$value <- stats::rnbinom(nrow(d), mu = mu, size = mu / 0.8)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait, data = d, unit = "unit", trait = "trait",
    family = nbinom1()
  )))
  expect_true(all(fit$report$phi_nbinom1 > 0.3))
  expect_identical(fit$fit_health$convergence_status, "converged")
  expect_identical(nrow(fit$fit_health$boundary_params), 0L)
  chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
  expect_true(all(chk$status[startsWith(chk$component, "boundary_phi_nbinom1_")] == "PASS"))
})
