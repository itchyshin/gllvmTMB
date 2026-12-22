test_that("weights = bare column name resolves from data (refs #1920)", {
  skip_if_not_installed("gllvmTMB")

  options(gllvmTMB.warn_unit_default = FALSE)

  set.seed(1126L)
  df <- expand.grid(
    site = factor(1:10),
    trait = c("a", "b"),
    KEEP.OUT.ATTRS = FALSE
  )
  df$value <- rnorm(nrow(df))
  df$wt <- runif(nrow(df), 0.8, 1.2)

  fit_symbol <- suppressMessages(gllvmTMB(
    value ~ 0 + trait,
    data = df,
    unit = "site",
    family = gaussian(),
    weights = wt
  ))
  fit_explicit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait,
    data = df,
    unit = "site",
    family = gaussian(),
    weights = df$wt
  ))

  expect_equal(coef(fit_symbol), coef(fit_explicit), tolerance = 1e-8)
  expect_equal(
    fit_symbol$tmb_data$weights_i,
    fit_explicit$tmb_data$weights_i,
    tolerance = 1e-8
  )
})

test_that("a data column wins over a same-named calling variable (refs #1920)", {
  set.seed(1127L)
  df <- expand.grid(site = factor(1:10), trait = c("a", "b"))
  df$value <- rnorm(nrow(df))
  df$wt <- runif(nrow(df), 0.8, 1.2)
  wt <- rep(1, nrow(df))
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait, data = df, unit = "site", weights = wt
  ))
  expect_equal(fit$tmb_data$weights_i, df$wt)
})

test_that("rank_candidates refuses a bare weights column by name (refs #1920)", {
  df <- data.frame(site = factor(1:6), a = rnorm(6), b = rnorm(6), wt = 1)
  expect_error(
    gllvmTMB(
      traits(a, b) ~ 1 + latent(1 | site, d = 1),
      data = df, unit = "site", weights = wt,
      rank_candidates = list(tip = 0:1), rank_criterion = "bic"
    ),
    regexp = "omit .*weights",
    class = "gllvmTMB_rank_selection_bad_args"
  )
})

test_that("internal callers do not pick up a same-named data column (refs #1920)", {
  set.seed(1128L)
  df <- expand.grid(site = factor(1:20), trait = factor(c("a", "b", "c")))
  df$value <- rnorm(nrow(df)) + rep(rnorm(20), 3)
  df_col <- df
  df_col$weights <- rep(c(0.1, 5), length.out = nrow(df))
  plain <- suppressMessages(ridge_path(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = df, family = gaussian(), unit = "site", tau = 2,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  ))
  no_arg <- suppressMessages(ridge_path(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = df_col, family = gaussian(), unit = "site", tau = 2,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  ))
  expect_true(all(is.na(plain$fit_error)))
  expect_equal(no_arg, plain)

  Y <- matrix(rnorm(60), 20, 3, dimnames = list(NULL, c("a", "b", "c")))
  fit <- suppressMessages(suppressWarnings(gllvmTMB_wide(
    Y, X = data.frame(w_long = runif(20, 2, 3)), d = 1
  )))
  expect_true(all(fit$tmb_data$weights_i == 1))
})
