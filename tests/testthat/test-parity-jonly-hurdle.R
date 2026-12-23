test_that("separate occurrence and truncated Poisson fits match Julia's hurdle fit", {
  skip_on_cran()
  # Scope of the two-fit mapping: one latent factor on the positive counts, a
  # separate presence intercept for each trait, and Laplace integration.
  # Seed 20261204. References are from fit_hurdle_poisson_gllvm(Y; K = 1)
  # in GLLVModels.jl dc132ec95c90a1172dda90e2f7ba25c885698898.
  fixture <- test_path("fixtures", "gllvmjl-parity")
  counts <- read.csv(file.path(fixture, "data-hurdle-poisson.csv"))
  reference <- read.csv(file.path(fixture, "reference-hurdle-poisson.csv"))
  dat <- data.frame(
    site = factor(rep(seq_len(nrow(counts)), each = ncol(counts))),
    trait = factor(rep(names(counts), nrow(counts)), levels = names(counts)),
    y = as.vector(t(as.matrix(counts)))
  )
  dat$present <- as.integer(dat$y > 0)
  occurrence <- gllvmTMB(
    present ~ 0 + trait,
    data = dat,
    trait = "trait",
    unit = "site",
    family = binomial()
  )
  positive <- gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    # Sites with no positive count contribute nothing to this part, and this
    # package refuses empty unit levels, so drop them.
    data = droplevels(dat[dat$present == 1L, ]),
    trait = "trait",
    unit = "site",
    family = truncated_poisson(),
    control = gllvmTMBcontrol(laplace_auto_refit = FALSE)
  )

  expect_identical(occurrence$opt$convergence, 0L)
  expect_identical(positive$opt$convergence, 0L)
  joint_loglik <- as.numeric(logLik(occurrence)) + as.numeric(logLik(positive))
  expect_lt(
    abs(joint_loglik - reference$value[reference$quantity == "loglik"]),
    1e-4
  )

  covariance <- extract_Sigma(positive, level = "unit", part = "shared")$Sigma
  expect_identical(rownames(covariance), names(counts))
  loadings <- reference[reference$quantity == "LL", ]
  occurrence_ref <- reference[reference$quantity == "occurrence", ]
  positive_ref <- reference[reference$quantity == "count", ]
  actual <- c(
    coef(occurrence)[paste0("trait", names(counts)[occurrence_ref$i])],
    coef(positive)[paste0("trait", names(counts)[positive_ref$i])],
    covariance[cbind(loadings$i, loadings$j)]
  )
  expected <- c(occurrence_ref$value, positive_ref$value, loadings$value)
  scale <- pmax(abs(actual), abs(expected))
  tolerance <- ifelse(scale < 0.05, 1e-4, 1e-6) + 1e-4 * scale
  expect_length(actual, 18L)
  expect_lte(max(abs(actual - expected) / tolerance), 1)
})
