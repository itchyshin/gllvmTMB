## refs #2157: meta_V(V = V) must wire known_V without a duplicate top-level arg.

test_that("meta_V(V = V) resolves known_V from the formula (#2157)", {
  set.seed(2157L)
  n_eff <- 30L
  n_trait <- 2L
  df <- expand.grid(
    site = factor(seq_len(n_eff)),
    trait = factor(paste0("t", seq_len(n_trait)))
  )
  df$value <- rnorm(nrow(df), sd = 0.5)
  df$sampling_var <- runif(nrow(df), min = 0.02, max = 0.08)
  V <- diag(df$sampling_var)

  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1) + meta_V(V = V),
    data = df,
    trait = "trait",
    unit = "site"
  ))

  expect_s3_class(fit, "gllvmTMB_multi")
  expect_equal(fit$opt$convergence, 0L)
  expect_true(isTRUE(fit$use$equalto))
})

test_that("meta_V with block_V matrix resolves without known_V (#2157)", {
  set.seed(2158L)
  df <- expand.grid(
    species = factor(paste0("sp", seq_len(20L))),
    trait = factor(c("a", "b"))
  )
  df$value <- rnorm(nrow(df), sd = 0.4)
  df$variance <- runif(nrow(df), 0.01, 0.05)
  V_mat <- block_V(
    study_id = df$species,
    sampling_var = df$variance,
    rho_within = 0
  )

  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait +
      latent(0 + trait | species, d = 1) +
      meta_V(V = V_mat),
    data = df,
    trait = "trait",
    unit = "species"
  ))

  expect_s3_class(fit, "gllvmTMB_multi")
  expect_equal(fit$opt$convergence, 0L)
})

test_that("explicit known_V = V remains accepted with meta_V (#2157)", {
  set.seed(2159L)
  df <- expand.grid(
    site = factor(seq_len(15L)),
    trait = factor(paste0("t", 1:2))
  )
  df$value <- rnorm(nrow(df))
  V <- diag(runif(nrow(df), 0.02, 0.06))

  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + meta_V(V = V),
    data = df,
    trait = "trait",
    unit = "site",
    known_V = V
  ))

  expect_s3_class(fit, "gllvmTMB_multi")
  expect_equal(fit$opt$convergence, 0L)
})

test_that("mismatched known_V and meta_V(V) aborts (#2157)", {
  df <- expand.grid(
    site = factor(seq_len(6L)),
    trait = factor("t1")
  )
  df$value <- rnorm(nrow(df))
  V <- diag(0.04, nrow(df))
  V_bad <- diag(0.05, nrow(df))

  expect_error(
    gllvmTMB(
      value ~ 0 + trait + meta_V(V = V),
      data = df,
      trait = "trait",
      unit = "site",
      known_V = V_bad
    ),
    "does not match"
  )
})