## exponential(): Gamma kernel with the per-trait shape pinned at exactly 1.
## Parity row jonly_exponential (GLLVModels.jl scorecard #1649): the R twin of
## GLLVModels.jl's fit_exponential_gllvm().

test_that("exponential() matches the direct exponential likelihood", {
  set.seed(1649)
  n <- 120L
  dat <- data.frame(
    individual = factor(seq_len(n)),
    trait = factor(rep("wait", n)),
    value = stats::rexp(n, rate = 0.5)
  )
  fit <- suppressMessages(gllvmTMB(
    value ~ 1, data = dat, unit = "individual", trait = "trait",
    family = exponential()
  ))
  expect_identical(fit$opt$convergence, 0L)
  ll <- stats::logLik(fit)
  ## Intercept-only exponential MLE: mu-hat = mean(y).
  ll_direct <- sum(stats::dexp(dat$value, rate = 1 / mean(dat$value), log = TRUE))
  expect_equal(as.numeric(ll), ll_direct, tolerance = 1e-8)
  mu <- stats::predict(fit, type = "response")$est
  expect_equal(mu, rep(mean(dat$value), n), tolerance = 1e-6)
  expect_identical(as.numeric(fit$report$phi_gamma), 1)
  expect_identical(as.integer(attr(ll, "df")), 1L)
  expect_equal(stats::AIC(fit), -2 * as.numeric(ll) + 2)

  ## The character shortcut resolves to the same constructor.
  fit_chr <- suppressMessages(gllvmTMB(
    value ~ 1, data = dat, unit = "individual", trait = "trait",
    family = "exponential"
  ))
  expect_equal(as.numeric(stats::logLik(fit_chr)), as.numeric(ll), tolerance = 1e-10)
})

test_that("exponential() pins only its own trait's shape in mixed fits", {
  set.seed(1650)
  n <- 120L
  traits <- c("wait", "size")
  dat <- data.frame(
    individual = factor(rep(seq_len(n), each = 2L)),
    trait = factor(rep(traits, n), levels = traits),
    value = as.vector(rbind(stats::rexp(n, rate = 0.5),
                            stats::rgamma(n, shape = 9, scale = 2 / 9)))
  )
  dat$family <- dat$trait
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait, data = dat, unit = "individual", trait = "trait",
    family = list(wait = exponential(), size = stats::Gamma(link = "log"))
  ))
  shape <- as.numeric(fit$report$phi_gamma)
  expect_length(shape, 2L)
  expect_identical(shape[1L], 1)
  expect_gt(shape[2L], 2)
  expect_identical(as.integer(attr(stats::logLik(fit), "df")), 3L)
})

test_that("a single trait cannot mix exponential() and Gamma rows", {
  set.seed(1651)
  n <- 60L
  dat <- data.frame(
    individual = factor(seq_len(n)),
    trait = factor(rep("wait", n)),
    value = stats::rexp(n, rate = 0.5)
  )
  dat$family <- factor(rep(c("e", "g"), length.out = n))
  expect_error(
    suppressMessages(gllvmTMB(
      value ~ 1, data = dat, unit = "individual", trait = "trait",
      family = list(e = exponential(), g = stats::Gamma(link = "log"))
    )),
    "cannot mix"
  )
})

test_that("exponential() matches GLLVModels.jl fit_exponential_gllvm", {
  skip_on_cran()
  ## fixtures/gllvmjl-parity/data-exponential.csv and the reference numbers
  ## below come from gen-exponential.jl (GLLVModels.jl main dc132ec95,
  ## 2026-12-04): p = 5 traits, n = 80 sites, K = 1, Laplace on both sides.
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-exponential.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = exponential()
  ))
  expect_identical(fit$opt$convergence, 0L)
  ll_jl <- -508.6034084008466
  ## Same band as test-gllvmjl-parity-fixtures.R (1e-4 on logLik).
  expect_lt(abs(as.numeric(stats::logLik(fit)) - ll_jl), 1e-4)
  lambda_jl <- c(-1.0468198730791052, 0.6116401377035469, -0.5879917576908233,
                 2.2627109790350445e-5, 0.7703775288948612)
  LL_jl <- tcrossprod(lambda_jl)
  LL_r <- unname(suppressMessages(
    extract_Sigma(fit, level = "unit", part = "shared")
  )$Sigma)
  expect_identical(dim(LL_r), dim(LL_jl))
  expect_lt(max(abs(LL_r - LL_jl)) / max(abs(LL_jl)), 1e-3)
  expect_identical(as.integer(attr(stats::logLik(fit), "df")), 10L)
})

test_that("exponential() rejects non-log links", {
  expect_error(exponential(link = "identity"), "only the log link")
})

test_that("exponential() family metadata uses dispersion 1 and the exponential AIC", {
  fam <- exponential()
  expect_identical(fam$dispersion, 1)
  y <- c(0.4, 1.3, 2.2)
  mu <- c(0.8, 1.1, 2.5)
  expect_equal(
    fam$aic(y, 1, mu, rep(1, 3), 0),
    -2 * sum(stats::dexp(y, rate = 1 / mu, log = TRUE))
  )
  ## Weights multiply each log-density.
  expect_equal(
    fam$aic(y, 1, mu, c(1, 2, 3), 0),
    -2 * sum(c(1, 2, 3) * stats::dexp(y, rate = 1 / mu, log = TRUE))
  )
  ## A tiny positive mean makes 1 / mu overflow, but the log-density is finite.
  tiny <- 1e-310
  expect_true(is.infinite(1 / tiny))
  expect_equal(fam$aic(tiny, 1, tiny, 1, 0), -2 * (-log(tiny) - 1))
  expect_true(is.finite(fam$aic(tiny, 1, tiny, 1, 0)))
})
