# Refs #2177: parametric bootstrap refits for censored_poisson().

.cp_bootstrap_fixture <- function(
  n = 36L,
  limit = 5,
  censored_mode = c("censored", "uncensored_cbind", "uncensored_single"),
  missing_policy = "drop",
  mask_censored_row = FALSE
) {
  censored_mode <- match.arg(censored_mode)
  set.seed(2177)
  z <- rnorm(n)
  lam <- c(0.5, 0.4, -0.4)
  d <- expand.grid(site = factor(seq_len(n)), trait = factor(paste0("t", 1:3)))
  y_raw <- rpois(
    nrow(d),
    exp(log(3) + lam[as.integer(d$trait)] * z[as.integer(d$site)])
  )
  if (identical(censored_mode, "censored")) {
    d$censored <- as.integer(y_raw >= limit)
    d$y <- pmin(y_raw, limit)
    if (!any(d$censored == 1L)) {
      d$y[1L] <- limit
      d$censored[1L] <- 1L
    }
    fml <- cbind(y, censored) ~ 0 + trait +
      latent(0 + trait | site, d = 1, unique = FALSE)
  } else if (identical(censored_mode, "uncensored_cbind")) {
    d$y <- y_raw
    d$censored <- 0L
    if (isTRUE(mask_censored_row)) {
      d$y[1L] <- NA_real_
      d$censored[1L] <- 1L
    }
    fml <- cbind(y, censored) ~ 0 + trait +
      latent(0 + trait | site, d = 1, unique = FALSE)
  } else {
    d$y <- y_raw
    fml <- y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE)
  }
  suppressMessages(suppressWarnings(gllvmTMB(
    fml,
    data = d,
    trait = "trait",
    unit = "site",
    family = censored_poisson(),
    missing = miss_control(response = missing_policy),
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  )))
}

test_that("parametric bootstrap refuses censored_poisson() fits with right-censored rows", {
  fit <- .cp_bootstrap_fixture(censored_mode = "censored")
  expect_true(any(fit$tmb_data$cens_limit > 0))

  err <- expect_error(
    .bootstrap_response_setup(fit),
    regexp = "censored_poisson.*right-censored",
    class = "gllvmTMB_bootstrap_censored_poisson_unsupported"
  )
  expect_s3_class(err, "gllvmTMB_bootstrap_refit_unsupported")

  refitted <- FALSE
  with_mocked_bindings(
    gllvmTMB = function(...) {
      refitted <<- TRUE
      fit
    },
    .package = "gllvmTMB",
    {
      expect_error(
        suppressWarnings(bootstrap_Sigma(
          fit,
          n_boot = 5,
          seed = 11,
          level = "unit",
          what = "Sigma",
          progress = FALSE
        )),
        class = "gllvmTMB_bootstrap_censored_poisson_unsupported"
      )
      expect_error(
        suppressWarnings(.proportions_bootstrap_ci(
          fit,
          nsim = 4,
          seed = 11
        )),
        class = "gllvmTMB_bootstrap_censored_poisson_unsupported"
      )
    }
  )
  expect_false(refitted)

  # Fallback when cens_limit is absent on a paired censored_poisson object.
  fit_no_limit <- fit
  fit_no_limit$tmb_data$cens_limit <- NULL
  expect_error(
    .bootstrap_response_setup(fit_no_limit),
    class = "gllvmTMB_bootstrap_censored_poisson_unsupported"
  )
})

test_that("censored_poisson() fits with no censored rows still bootstrap cleanly", {
  fit_cbind <- .cp_bootstrap_fixture(censored_mode = "uncensored_cbind")
  expect_true(all(fit_cbind$tmb_data$cens_limit == 0))

  boot_cbind <- suppressMessages(suppressWarnings(bootstrap_Sigma(
    fit_cbind,
    n_boot = 3,
    seed = 11,
    level = "unit",
    what = "Sigma",
    progress = FALSE
  )))
  expect_identical(boot_cbind$n_failed, 0L)
  expect_true(all(is.finite(boot_cbind$point$B$Sigma)))

  fit_single <- .cp_bootstrap_fixture(censored_mode = "uncensored_single")
  boot_single <- suppressMessages(suppressWarnings(bootstrap_Sigma(
    fit_single,
    n_boot = 3,
    seed = 11,
    level = "unit",
    what = "Sigma",
    progress = FALSE
  )))
  expect_identical(boot_single$n_failed, 0L)
  expect_true(all(is.finite(boot_single$point$B$Sigma)))
})

test_that("masked-only censored flag and CV response setup behave consistently", {
  fit_masked <- .cp_bootstrap_fixture(
    censored_mode = "uncensored_cbind",
    missing_policy = "include",
    mask_censored_row = TRUE
  )
  masked_idx <- which(fit_masked$tmb_data$is_y_observed == 0L)
  expect_length(masked_idx, 1L)
  expect_true(all(fit_masked$tmb_data$cens_limit == 0))

  r <- .bootstrap_response_setup(fit_masked)
  y_sim <- simulate(fit_masked, nsim = 1, seed = 2177)[, 1L]
  dat <- .bootstrap_response_data(r, y_sim)
  mat <- dat[[r$name]]
  expect_true(all(is.na(mat[masked_idx, ])))
  expect_true(all(mat[-masked_idx, 2L] == 0))

  # CV reuses observed (y, censored) pairs rather than simulated counts.
  fit_cens <- .cp_bootstrap_fixture(censored_mode = "censored")
  cv_resp <- .cv_response_setup(fit_cens, fit_cens$data)
  expect_equal(
    unname(cv_resp$data[[cv_resp$name]]),
    unname(cbind(fit_cens$data$y, fit_cens$data$censored))
  )
})

test_that("mixed-family binomial + censored_poisson checks only right-censored rows", {
  set.seed(2177)
  n <- 30L
  d <- expand.grid(site = factor(seq_len(n)), trait = factor(c("b", "cp")))
  d$family <- as.character(d$trait)
  is_b <- d$trait == "b"
  d$n_tr <- ifelse(is_b, 6L, 0L)
  d$y <- NA_real_
  d$col2 <- NA_real_
  d$y[is_b] <- rbinom(sum(is_b), size = 6L, prob = 0.4)
  d$col2[is_b] <- 6L - d$y[is_b]
  y_cp <- rpois(sum(!is_b), lambda = 3)
  d$y[!is_b] <- y_cp
  d$col2[!is_b] <- 0L

  fit_uncens <- suppressMessages(suppressWarnings(gllvmTMB(
    cbind(y, col2) ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d,
    trait = "trait",
    unit = "site",
    family = list(b = binomial(), cp = censored_poisson()),
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  )))
  r <- .bootstrap_response_setup(fit_uncens)
  expect_true(r$paired)

  d_cens <- d
  d_cens$col2[!is_b] <- as.integer(y_cp >= 4)
  d_cens$y[!is_b] <- pmin(y_cp, 4)
  if (!any(d_cens$col2[!is_b] == 1L)) {
    idx <- which(!is_b)[1L]
    d_cens$y[idx] <- 4
    d_cens$col2[idx] <- 1L
  }
  fit_cens <- suppressMessages(suppressWarnings(gllvmTMB(
    cbind(y, col2) ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d_cens,
    trait = "trait",
    unit = "site",
    family = list(b = binomial(), cp = censored_poisson()),
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  )))
  expect_error(
    .bootstrap_response_setup(fit_cens),
    class = "gllvmTMB_bootstrap_censored_poisson_unsupported"
  )
})
