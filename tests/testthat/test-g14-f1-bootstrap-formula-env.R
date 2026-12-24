# G14-F1: .reconstruct_multi_formula() must keep the fitted formula's
# environment.
#
# The rebuilt formula ended in as.formula(paste(deparse(...))), which attaches
# the helper's own frame instead of environment(fit$formula). A model term that
# refers to an object living only in the fit's environment (here `pw` inside
# I(x^pw)) could then not be resolved on refit, so every bootstrap replicate
# failed.

make_g14f1_fit <- function() {
  ## `pw` exists only inside this function's frame, which is the environment
  ## of the fitted formula; it is deliberately not a global.
  pw <- 2
  set.seed(14L)
  n <- 40L
  long <- data.frame(
    site = factor(rep(seq_len(n), each = 3L)),
    trait = factor(rep(c("a", "b", "c"), n)),
    x = stats::rnorm(3L * n)
  )
  u <- stats::rnorm(n)
  long$value <- 0.5 + 0.4 * long$x^pw +
    rep(u, each = 3L) * c(1, 0.8, 0.6)[as.integer(long$trait)] +
    stats::rnorm(3L * n, sd = 0.4)
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + I(x^pw) + latent(0 + trait | site, d = 1L),
    data = long, trait = "trait", unit = "site", family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
}

test_that(".reconstruct_multi_formula keeps the fitted formula environment (G14-F1)", {
  skip_on_cran()
  fit <- make_g14f1_fit()
  expect_false(exists("pw", envir = globalenv(), inherits = FALSE))
  rebuilt <- .reconstruct_multi_formula(fit)
  expect_identical(environment(rebuilt), environment(fit$formula))
})

test_that("bootstrap_Sigma refits resolve objects held in the formula environment (G14-F1)", {
  skip_on_cran()
  fit <- make_g14f1_fit()
  res <- suppressMessages(suppressWarnings(
    bootstrap_Sigma(fit, n_boot = 3L, level = "unit", seed = 1L,
                    progress = FALSE)
  ))
  expect_equal(res$n_failed, 0L)
})

test_that("the predict_missing() boot refit keeps the fitted formula environment (G14-F1)", {
  skip_on_cran()
  make_fit <- function() {
    pw <- 2
    set.seed(15L)
    n <- 40L
    long <- data.frame(
      site = factor(rep(seq_len(n), each = 3L)),
      trait = factor(rep(c("a", "b", "c"), n)),
      x = stats::rnorm(3L * n)
    )
    u <- stats::rnorm(n)
    long$value <- 0.5 + 0.4 * long$x^pw +
      rep(u, each = 3L) * c(1, 0.8, 0.6)[as.integer(long$trait)] +
      stats::rnorm(3L * n, sd = 0.4)
    long$value[c(3L, 15L, 47L)] <- NA_real_
    suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + I(x^pw) +
        latent(0 + trait | site, d = 1L, unique = FALSE),
      data = long, trait = "trait", unit = "site", family = gaussian(),
      missing = miss_control(response = "include")
    )))
  }
  fit <- make_fit()
  spec <- gllvmTMB:::.gllvmTMB_predict_missing_boot_refit_spec(fit)
  expect_identical(environment(spec$formula), environment(fit$formula))
  pm <- suppressMessages(suppressWarnings(predict_missing(
    fit, se = TRUE, se_route = "boot", n_boot = 25L, boot_seed = 1L
  )))
  expect_true(all(pm$n_boot_ok > 0L))
})
