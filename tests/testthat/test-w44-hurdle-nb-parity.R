## #2063, 96 sites by four traits. The occurrence and count parts have
## separate intercepts, and the latent score enters the count part only.
## Symbol    | model                      | draw       | quantity   | truth
## beta_z    | Bernoulli, 0 + trait       | runif      | occurrence | logit p
## beta_c    | truncated NB2, 0 + trait   | qnbinom    | count      | log mu at z=0
## z_s       | latent(d=1, unique=FALSE)  | rnorm      | site mode  | N(0,1)
## lambda    | same latent term           | outer      | Sigma      | lambda lambda'
## r         | shared or per-trait size  | NB2 size   | size       | 2.5
.w44_hurdle_counts <- function() {
  set.seed(20261204)
  n <- 96L
  beta_z <- c(-0.4, 0.1, 0.5, 0.8)
  beta_c <- c(1.4, 1.9, 1.6, 2)
  lambda <- c(0.8, -0.6, 0.7, 0.45)
  mu <- exp(outer(rnorm(n), lambda) + rep(beta_c, each = n))
  present <- matrix(runif(length(mu)), n) < rep(plogis(beta_z), each = n)
  u <- matrix(runif(length(mu)), n)
  p0 <- dnbinom(0, size = 2.5, mu = mu)
  y <- present * qnbinom(p0 + u * (1 - p0), size = 2.5, mu = mu)
  colnames(y) <- paste0("t", 1:4)
  y
}

.w44_check_count <- function(fit, traits, loglik, count, lambda, size) {
  expect_identical(fit$convergence, 0L)
  expect_lt(abs(fit$logLik - loglik), 1e-6)
  expect_named(fit$count, traits)
  expect_lt(max(abs(fit$count - count)), 1e-5)
  expect_identical(dimnames(fit$Sigma), list(traits, traits))
  expect_lt(max(abs(fit$Sigma - tcrossprod(lambda))), 1e-5)
  expect_length(fit$size, length(size))
  if (length(size) > 1L) expect_named(fit$size, traits)
  # Above 1e6 GLLVModels flags the Poisson limit. The precise large
  # estimate has no meaning, so compare it on the inverse-size scale.
  expect_identical(unname(fit$size > 1e6), is.infinite(size))
  finite <- is.finite(size)
  expect_lt(max(abs(fit$size[finite] - size[finite])), 1e-4)
  expect_lt(max(abs(1 / fit$size - 1 / size)), 1e-5)
}

test_that("both dispersion models and both curvatures match Julia for hurdle NB2", {
  skip_on_cran()
  y <- .w44_hurdle_counts()
  expect_true(any(rowSums(y) == 0))
  fit <- .hurdle_nb_parity(y)

  ## GLLVModels.jl 75a7a9e1, Julia 1.12.6, fit_hurdle_nb_gllvm(permutedims(Y); K=1).
  ## Both Julia selectors use Fisher weights at this revision. Compare the
  ## covariance, since either sign of the loading vector represents this fit.
  occurrence <- c(-0.29376111834, 0.08338161035, 0.33647223405, 1.21302261822)
  expect_named(fit$occurrence, colnames(y))
  expect_equal(fit$occurrence, qlogis(colMeans(y > 0)), tolerance = 1e-12)
  expect_lt(max(abs(fit$occurrence - occurrence)), 1e-5)
  .w44_check_count(
    fit$shared$fisher, colnames(y), -901.607372284180,
    c(1.67716911938, 1.99879712086, 1.69794224525, 1.95056887445),
    c(-0.69673554513, 0.51406939208, -0.67941001349, -0.43765670699),
    2.91572047199
  )

  ## The other three references use the same Julia revision, profiled
  ## occurrence logits plus fit_truncated_nbinom2_gllvm[_pertrait] on
  ## permutedims(Y) with mask = permutedims(Y .> 0), K=1 and the named
  ## hessian. These fitting paths DO distinguish the two curvatures.
  .w44_check_count(
    fit$shared$observed, colnames(y), -901.515809418712,
    c(1.73951941483, 2.03089287298, 1.75940689769, 1.97876241525),
    c(-0.69413186880, 0.52357594412, -0.67677266914, -0.44267573398),
    2.85731299598
  )
  .w44_check_count(
    fit$per_trait$observed, colnames(y), -899.702529118657,
    c(1.76533603345, 2.05878875359, 1.66913876776, 1.98760870746),
    c(-0.63202320867, 0.50587715170, -0.83301941503, -0.37545868092),
    c(2.58950879226, 2.97916796925, Inf, 1.93457330990)
  )
  ## Use g_tol=1e-8 and newton_tol=1e-12 in Julia to resolve the
  ## shallow optimum of the third trait's size on this scale.
  .w44_check_count(
    fit$per_trait$fisher, colnames(y), -899.666888582883,
    c(1.70175477682, 2.01447133406, 1.68065972755, 1.97023773910),
    c(-0.67442188432, 0.54076121820, -0.77508025607, -0.36057863920),
    c(3.21349944467, 3.46509108842, 11.99398222411, 1.90148962277)
  )

  ## Distinguish evaluating two criteria at ONE point from reoptimising.
  expect_lt(abs(fit$shared$fisher$observed_logLik + 901.802822860698), 1e-5)
  expect_lt(abs(fit$shared$observed$fisher_logLik + 901.906309885558), 1e-5)
  for (pair in list(fit$shared, fit$per_trait)) {
    expect_gt(pair$observed$logLik, pair$fisher$observed_logLik)
    expect_gt(pair$fisher$logLik, pair$observed$fisher_logLik)
  }
  for (criterion in c("observed", "fisher")) {
    expect_gt(fit$per_trait[[criterion]]$logLik, fit$shared[[criterion]]$logLik)
  }
})

test_that("all-zero sites affect only occurrence and trait order is preserved", {
  skip_on_cran()
  y <- .w44_hurdle_counts()
  # Compare with the full fixture above after changing both axes and the
  # number of sites in the occurrence model. The positive sample is fixed.
  j <- c(3, 1, 4, 2)
  x <- y[rev(which(rowSums(y) > 0)), j]
  fit <- .hurdle_nb_parity(x)
  occurrence_ll <- function(z) {
    k <- colSums(z > 0)
    sum(k * log(k / nrow(z)) + (nrow(z) - k) * log1p(-k / nrow(z)))
  }
  shift <- occurrence_ll(x) - occurrence_ll(y)
  expect_gt(abs(shift), 1)
  expect_equal(fit$occurrence, qlogis(colMeans(x > 0)), tolerance = 1e-12)
  expect_lt(abs(fit$shared$fisher$logLik - shift + 901.607372284180), 1e-6)
  expect_lt(abs(fit$per_trait$observed$logLik - shift + 899.702529118657), 1e-6)
  expect_named(fit$per_trait$observed$size, colnames(x))
  expect_identical(names(which(fit$per_trait$observed$size > 1e6)), "t3")
  expect_identical(rownames(fit$shared$fisher$Sigma), colnames(x))
  lambda <- c(-0.69673554513, 0.51406939208, -0.67941001349, -0.43765670699)
  expect_lt(max(abs(fit$shared$fisher$Sigma - tcrossprod(lambda[j]))), 1e-5)
})

test_that("site log determinants agree with independent conditional NB2 derivatives", {
  ## Non-contiguous rows of each site, opposite residual signs, and a
  ## singleton site distinguish a site Hessian from a per-cell correction.
  y <- c(1, 8, 5, 3, 2)
  eta <- log(c(0.3, 1.8, 4, 0.7, 3))
  size <- 1.25
  loading <- c(0.4, -0.5, -0.5, 0.7, 0.4)
  site <- c(1L, 2L, 1L, 3L, 2L)
  log_mass <- function(x, e) {
    dnbinom(x, size = size, mu = exp(e), log = TRUE) -
      pnbinom(0, size = size, mu = exp(e), lower.tail = FALSE, log.p = TRUE)
  }
  h <- 1e-4
  obs <- -(log_mass(y, eta + h) - 2 * log_mass(y, eta) + log_mass(y, eta - h)) / h^2
  fisher <- vapply(eta, function(e) {
    x <- 1:300
    s <- (log_mass(x, e + h) - log_mass(x, e - h)) / (2 * h)
    sum(exp(log_mass(x, e)) * s^2)
  }, numeric(1))
  log_det <- function(w) sum(log1p(tapply(loading^2 * w, site, sum)))
  expected <- (log_det(obs) - log_det(fisher)) / 2
  expect_gt(abs(expected), 0.01)
  correction <- .hurdle_nb_logdet(y, eta, size, loading, site)
  expect_lt(abs(correction - expected), 1e-6)
  expect_equal(.hurdle_nb_logdet(y, eta, size, -loading, site), correction)
  expect_error(.hurdle_nb_logdet(1, log(10), 0.2, 10, 1L), "positive site curvatures")
  expect_equal(.hurdle_nb_logdet(y, eta, size, 0 * loading, site), 0)
  expect_lt(abs(.hurdle_nb_logdet(y, eta, 1e14, loading, site)), 1e-12)
  expect_equal(.hurdle_nb_logdet(1, -800, 2, 0.5, 1L), 0)
  expect_error(.hurdle_nb_logdet(1, Inf, 2, 0.5, 1L), "positive site curvatures")
})

test_that("the hurdle comparison refuses invalid counts and separated occurrence", {
  x <- matrix(rep(0:3, 3), 4, 3)
  for (bad in list(NULL, as.vector(x), x[, 1, drop = FALSE], x + 0.1,
                   -x, x + NA_real_, x + Inf, x > 0)) {
    expect_error(.hurdle_nb_parity(bad), "non-negative integer")
  }
  for (label in c("", "a", NA_character_)) {
    colnames(x) <- c("a", label, "c")
    expect_error(.hurdle_nb_parity(x), "distinct and non-empty")
  }
  colnames(x) <- NULL
  x[, 2] <- c(0, 1, 0, 1)
  expect_error(.hurdle_nb_parity(x), "greater than one")
  for (value in c(0, 1)) {
    x[, 2] <- value
    expect_error(.hurdle_nb_parity(x), "zero and a positive count")
  }
})
