## Issue #1952 (option A, 2026-11-26): unused levels on the unit factor must not
## allocate phantom sites in getLV() / ordination output. Refuse and name the
## level(s), same contract as #1387 for trait.

.issue1952_data <- function() {
  set.seed(901)
  sim <- simulate_unit_trait(
    n_units = 20L, n_obs_per_unit = 2L, n_traits = 4L,
    Lambda_B = matrix(0.5, 4, 1), psi_B = rep(0.2, 4)
  )
  dat <- sim$data
  used <- unique(as.character(dat$unit))
  dat$unit <- factor(dat$unit, levels = c(used, "ghost1", "ghost2"))
  dat
}

.issue1952_fit <- function(dat) {
  gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = TRUE),
    data = dat, trait = "trait", unit = "unit",
    control = gllvmTMBcontrol(se = TRUE)
  )
}

test_that("unused unit levels abort, naming the levels and droplevels() (#1952)", {
  skip_on_cran()
  dat <- .issue1952_data()
  err <- expect_error(.issue1952_fit(dat), class = "gllvmTMB_empty_unit_level")
  expect_match(conditionMessage(err), "ghost1", fixed = TRUE)
  expect_match(conditionMessage(err), "ghost2", fixed = TRUE)
  expect_match(conditionMessage(err), "droplevels()", fixed = TRUE)
})

test_that("droplevels() on unit removes the guard and fits 20 sites (#1952)", {
  skip_on_cran()
  dat <- transform(.issue1952_data(), unit = droplevels(unit))
  fit <- .issue1952_fit(dat)
  expect_equal(fit$n_sites, 20L)
  expect_equal(nrow(getLV(fit)), 20L)
})

## A unit that has rows, but only NA responses, is in the data. Dropping its rows
## must not turn it into an "unused level", in any entry point or in a refit.
.issue1952_na_unit_data <- function() {
  dat <- droplevels(.issue1952_data())
  dat$value[dat$unit == levels(dat$unit)[3]] <- NA_real_
  dat
}

test_that("a unit whose responses are all NA is not refused (#1952)", {
  skip_on_cran()
  dat <- .issue1952_na_unit_data()
  fit <- suppressMessages(.issue1952_fit(dat))
  expect_equal(fit$opt$convergence, 0L)
  expect_equal(fit$n_sites, 20L)

  ## Refits reuse fit$data, where that unit has no rows left.
  refit <- .issue1952_fit(fit$data)
  expect_equal(refit$opt$objective, fit$opt$objective, tolerance = 1e-6)
  boot <- suppressMessages(suppressWarnings(
    bootstrap_Sigma(fit, n_boot = 2L, level = "unit", what = "Sigma", seed = 1L)
  ))
  expect_equal(boot$n_failed, 0L)

  ## An extra level without rows is still refused, and only that level is named.
  dat$unit <- factor(dat$unit, levels = c(levels(dat$unit), "ghost1"))
  err <- expect_error(
    suppressMessages(.issue1952_fit(dat)),
    class = "gllvmTMB_empty_unit_level"
  )
  expect_match(conditionMessage(err), "has 1 level with no rows", fixed = TRUE)
  expect_match(conditionMessage(err), "ghost1", fixed = TRUE)
})

test_that("wide input separates all-NA units from unused unit levels (#1952)", {
  skip_on_cran()
  set.seed(1952)
  Y <- matrix(rnorm(60), 20, 3, dimnames = list(paste0("u", 1:20), c("a", "b", "c")))
  Y <- Y + rnorm(20)
  Y[3, ] <- NA
  wide <- data.frame(unit = factor(rownames(Y), levels = rownames(Y)), Y)
  fit_wide <- function(d) {
    suppressMessages(suppressWarnings(gllvmTMB(
      traits(a, b, c) ~ 1 + latent(1 | unit, d = 1),
      data = d, unit = "unit",
      control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    )))
  }
  expect_equal(fit_wide(wide)$n_sites, 20L)

  fit_matrix <- suppressMessages(suppressWarnings(gllvmTMB_wide(
    Y, d = 1, control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_equal(fit_matrix$n_sites, 20L)

  levels(wide$unit) <- c(levels(wide$unit), "ghost1")
  err <- expect_error(fit_wide(wide), class = "gllvmTMB_empty_unit_level")
  expect_match(conditionMessage(err), "has 1 level with no rows", fixed = TRUE)
})

test_that("unused unit levels are accepted without a term on the unit (#1952)", {
  skip_on_cran()
  dat <- .issue1952_data()
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait, data = dat, trait = "trait", unit = "unit",
    control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_equal(fit$opt$convergence, 0L)
})
