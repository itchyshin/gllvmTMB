test_that("long-format response NA rows are dropped before fitting", {
  set.seed(71)
  long <- gllvmTMB::simulate_site_trait(
    n_sites = 24,
    n_species = 1,
    n_traits = 3,
    mean_species_per_site = 1,
    seed = 71
  )$data
  missing_rows <- c(2L, 17L, 55L)
  long$value[missing_rows] <- NA_real_
  weights <- seq(1, 2, length.out = nrow(long))

  msgs <- character()
  withCallingHandlers(
    fit <- suppressWarnings(gllvmTMB::gllvmTMB(
      value ~ 0 +
        trait +
        latent(0 + trait | site, d = 1) +
        unique(0 + trait | site),
      data = long,
      weights = weights,
      control = gllvmTMBcontrol(se = FALSE)
    )),
    message = function(m) {
      msgs <<- c(msgs, conditionMessage(m))
      invokeRestart("muffleMessage")
    }
  )

  keep <- !is.na(long$value)
  expect_equal(fit$opt$convergence, 0L)
  expect_equal(nrow(fit$data), sum(keep))
  expect_false(anyNA(fit$tmb_data$y))
  expect_equal(fit$tmb_data$weights_i, weights[keep], tolerance = 1e-12)
  expect_true(
    any(grepl("\\b3\\b", msgs) & grepl("(?i)dropp", msgs, perl = TRUE)),
    info = paste(msgs, collapse = " | ")
  )
})

test_that("cbind binomial response rows are dropped when either component is NA", {
  set.seed(72)
  n <- 60
  dat <- data.frame(
    site = factor(rep(seq_len(20), each = 3)),
    trait = factor(rep(paste0("trait_", seq_len(3)), times = 20)),
    succ = stats::rbinom(n, size = 6, prob = 0.45)
  )
  dat$fail <- 6L - dat$succ
  dat$succ[4L] <- NA_integer_
  dat$fail[29L] <- NA_integer_

  msgs <- character()
  withCallingHandlers(
    fit <- suppressWarnings(gllvmTMB::gllvmTMB(
      cbind(succ, fail) ~ 0 +
        trait +
        latent(0 + trait | site, d = 1) +
        unique(0 + trait | site),
      data = dat,
      family = binomial(),
      control = gllvmTMBcontrol(se = FALSE)
    )),
    message = function(m) {
      msgs <<- c(msgs, conditionMessage(m))
      invokeRestart("muffleMessage")
    }
  )

  keep <- stats::complete.cases(dat[, c("succ", "fail")])
  expect_equal(fit$opt$convergence, 0L)
  expect_equal(nrow(fit$data), sum(keep))
  expect_false(anyNA(fit$tmb_data$y))
  expect_equal(fit$tmb_data$n_trials, rep(6, sum(keep)))
  expect_true(
    any(grepl("\\b2\\b", msgs) & grepl("(?i)dropp", msgs, perl = TRUE)),
    info = paste(msgs, collapse = " | ")
  )
})

test_that("bare missing = character is refused with miss_control guidance (#1912)", {
  long <- expand.grid(
    unit = factor(1:12),
    trait = factor(paste0("sp", 1:3))
  )
  long$y <- stats::rnorm(nrow(long))

  expect_error(
    gllvmTMB::gllvmTMB(
      y ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = long,
      unit = "unit",
      trait = "trait",
      missing = "include",
      control = gllvmTMBcontrol(se = FALSE)
    ),
    regexp = "miss_control\\(response = [\"']include[\"']\\)"
  )
})

test_that("other bare or partial missing values get a valid example (#1912)", {
  long <- expand.grid(
    unit = factor(1:12),
    trait = factor(paste0("sp", 1:3))
  )
  set.seed(1912)
  long$y <- stats::rnorm(nrow(long))
  fit <- function(missing) {
    gllvmTMB::gllvmTMB(
      y ~ 0 + trait,
      data = long,
      unit = "unit",
      missing = missing,
      control = gllvmTMBcontrol(se = FALSE)
    )
  }

  err <- expect_error(fit("model"), regexp = "output of `miss_control\\(\\)`")
  expect_match(conditionMessage(err), 'response = "include"', fixed = TRUE)
  expect_no_match(conditionMessage(err), 'response = "model"', fixed = TRUE)
  ## A plain list keeps working, as it did before the check was added.
  expect_equal(
    suppressMessages(fit(list(response = "include")))$opt$objective,
    suppressMessages(fit(miss_control(response = "include")))$opt$objective
  )
  expect_equal(
    suppressMessages(fit(NULL))$opt$objective,
    suppressMessages(fit(miss_control()))$opt$objective
  )
})
