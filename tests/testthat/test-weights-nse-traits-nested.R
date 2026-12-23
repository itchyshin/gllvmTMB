test_that("traits() wide path resolves weights column from data (refs #1940)", {
  skip_if_not_installed("gllvmTMB")
  skip_if_not_installed("tidyr")

  options(gllvmTMB.warn_unit_default = FALSE)

  set.seed(1126L)
  dw <- data.frame(
    site = factor(1:5),
    t1 = rnorm(5),
    t2 = rnorm(5),
    wt = 1:5
  )

  fit_symbol <- suppressMessages(gllvmTMB(
    traits(t1, t2) ~ 1,
    data = dw,
    unit = "site",
    family = gaussian(),
    weights = wt,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  ))
  fit_explicit <- suppressMessages(gllvmTMB(
    traits(t1, t2) ~ 1,
    data = dw,
    unit = "site",
    family = gaussian(),
    weights = dw$wt,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  ))

  expect_equal(coef(fit_symbol), coef(fit_explicit), tolerance = 1e-8)
  expect_equal(
    fit_symbol$tmb_data$weights_i,
    fit_explicit$tmb_data$weights_i,
    tolerance = 1e-8
  )
})

test_that("nested call resolves weights = column from data on traits() (refs #1940)", {
  skip_if_not_installed("gllvmTMB")
  skip_if_not_installed("tidyr")

  options(gllvmTMB.warn_unit_default = FALSE)

  set.seed(1126L)
  dw <- data.frame(
    site = factor(1:5),
    t1 = rnorm(5),
    t2 = rnorm(5),
    wt = 1:5
  )

  fit_nested_traits <- function(dat) {
    suppressMessages(gllvmTMB(
      traits(t1, t2) ~ 1,
      data = dat,
      unit = "site",
      family = gaussian(),
      weights = wt,
      control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    ))
  }

  fit_nested_long <- function(dat) {
    suppressMessages(gllvmTMB(
      value ~ 0 + trait,
      data = dat,
      trait = "trait",
      unit = "site",
      family = gaussian(),
      weights = wt,
      control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    ))
  }

  long <- tidyr::pivot_longer(
    dw,
    c(t1, t2),
    names_to = "trait",
    values_to = "value"
  )

  fit_traits <- fit_nested_traits(dw)
  fit_traits_exp <- suppressMessages(gllvmTMB(
    traits(t1, t2) ~ 1,
    data = dw,
    unit = "site",
    family = gaussian(),
    weights = dw$wt,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  ))

  fit_long <- fit_nested_long(long)
  fit_long_exp <- suppressMessages(gllvmTMB(
    value ~ 0 + trait,
    data = long,
    trait = "trait",
    unit = "site",
    family = gaussian(),
    weights = long$wt,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  ))

  expect_equal(coef(fit_traits), coef(fit_traits_exp), tolerance = 1e-8)
  expect_equal(coef(fit_long), coef(fit_long_exp), tolerance = 1e-8)
})

test_that("ridge_path() resolves a weights column and keeps it (refs #1940)", {
  set.seed(1129L)
  df <- expand.grid(site = factor(1:20), trait = factor(c("a", "b", "c")))
  df$value <- rnorm(nrow(df)) + rep(rnorm(20), 3)
  df$wt <- runif(nrow(df), 0.5, 1.5)
  ## A decoy: every grid refit must use the weights the caller chose.
  df$weights <- rep(c(0.1, 5), length.out = nrow(df))
  f <- value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE)
  ctl <- gllvmTMBcontrol(n_init = 1L, se = FALSE)

  by_column <- suppressMessages(ridge_path(
    f, data = df, family = gaussian(), unit = "site", tau = 2,
    weights = wt, control = ctl
  ))
  by_vector <- suppressMessages(ridge_path(
    f, data = df, family = gaussian(), unit = "site", tau = 2,
    weights = df$wt, control = ctl
  ))
  unweighted <- suppressMessages(ridge_path(
    f, data = df, family = gaussian(), unit = "site", tau = 2, control = ctl
  ))
  direct <- suppressMessages(suppressWarnings(gllvmTMB(
    f, data = df, family = gaussian(), unit = "site", weights = df$wt,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE, loading_ridge = 2)
  )))

  expect_true(all(is.na(by_column$fit_error)))
  expect_equal(by_column, by_vector)
  ## logLik() is undefined for a weighted objective, so compare the loadings.
  direct_max <- gllvmTMB:::.gllvmTMB_max_loading_by_trait(direct)
  expect_equal(
    by_column$max_loading,
    direct_max$max_loading[match(by_column$trait, direct_max$trait)]
  )
  expect_false(isTRUE(all.equal(by_column$max_loading, unweighted$max_loading)))
})

test_that("screen_gllvmTMB() resolves a weights column from data (refs #1940)", {
  set.seed(1130L)
  df <- expand.grid(site = factor(1:20), trait = factor(c("a", "b")))
  df$n <- rep(4:5, length.out = nrow(df))
  df$value <- rbinom(nrow(df), df$n, 0.5)
  by_column <- suppressMessages(suppressWarnings(screen_gllvmTMB(
    value ~ 0 + trait, data = df, family = binomial(), unit = "site",
    weights = n
  )))
  by_vector <- suppressMessages(suppressWarnings(screen_gllvmTMB(
    value ~ 0 + trait, data = df, family = binomial(), unit = "site",
    weights = df$n
  )))
  expect_equal(by_column$traits, by_vector$traits)
})
