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

test_that("an explicit known_V wins over a different V, with a warning (#2157)", {
  set.seed(2160L)
  df <- expand.grid(
    site = factor(seq_len(15L)),
    trait = factor(paste0("t", 1:2))
  )
  df$value <- rnorm(nrow(df))
  V_used <- diag(0.04, nrow(df))
  V <- diag(0.5, nrow(df))

  warned <- FALSE
  fit <- withCallingHandlers(
    gllvmTMB(
      value ~ 0 + trait + meta_V(V = V),
      data = df, trait = "trait", unit = "site", known_V = V_used
    ),
    warning = function(w) {
      if (inherits(w, "gllvmTMB_known_V_mismatch")) warned <<- TRUE
      invokeRestart("muffleWarning")
    }
  )
  expect_true(warned)

  ref <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + meta_V(V = V_used),
    data = df, trait = "trait", unit = "site"
  ))
  expect_equal(as.numeric(logLik(fit)), as.numeric(logLik(ref)))
})

test_that("a placeholder V in the formula does not break an explicit known_V (#2157)", {
  V_mat <- diag(3)
  f <- y ~ 0 + trait + meta_V(V = no_such_object_2157)
  expect_identical(
    gllvmTMB:::.gllvmTMB_resolve_known_V(f, known_V = V_mat),
    V_mat
  )
})

test_that("formula scanning copes with empty index arguments (#2157)", {
  M <- diag(2)
  expect_null(gllvmTMB:::.gllvmTMB_resolve_known_V(y ~ M[, 1]))
  expect_identical(
    gllvmTMB:::.gllvmTMB_resolve_known_V(y ~ M[, 1] + meta_V(V = M)),
    M
  )
})

test_that("wide traits() input takes V from meta_V (#2157)", {
  set.seed(2161L)
  df <- data.frame(site = factor(seq_len(20L)), a = rnorm(20L), b = rnorm(20L))
  V <- diag(0.04, 40L)

  fit <- suppressWarnings(gllvmTMB(
    traits(a, b) ~ 1 + meta_V(V = V),
    data = df, unit = "site"
  ))
  ref <- suppressWarnings(gllvmTMB(
    traits(a, b) ~ 1 + meta_V(V = V),
    data = df, unit = "site", known_V = V
  ))
  expect_true(isTRUE(fit$use$equalto))
  expect_equal(as.numeric(logLik(fit)), as.numeric(logLik(ref)))
})
