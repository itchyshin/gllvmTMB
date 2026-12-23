## Issue #2073: confint(method = "bootstrap") on fixed effects used to
## return the Wald interval after one message. nsim and seed were ignored,
## and the matrix had no method tag. The call now stops.

make_fixef_bootstrap_fit <- function(seed = 1L) {
  set.seed(seed)
  n <- 40L
  p <- 3L
  Z <- stats::rnorm(n)
  L <- c(0.8, 0.6, 0.5)
  Y <- outer(Z, L) + matrix(stats::rnorm(n * p, sd = 0.7), n, p)
  df <- data.frame(
    site = factor(rep(seq_len(n), times = p)),
    trait = factor(rep(paste0("t", seq_len(p)), each = n)),
    value = as.vector(Y)
  )
  suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = df,
    unit = "site",
    trait = "trait",
    family = gaussian()
  )))
}

expect_fixef_bootstrap_refused <- function(expr) {
  expr <- substitute(expr)
  err <- tryCatch(eval(expr, parent.frame()), error = function(e) e)
  expect_s3_class(err, "error")
  expect_s3_class(err, "gllvmTMB_fixef_bootstrap_not_implemented")
  msg <- conditionMessage(err)
  expect_match(msg, "not implemented", fixed = TRUE)
  expect_match(msg, "method = \"wald\"", fixed = TRUE)
  expect_match(msg, "method = \"profile\"", fixed = TRUE)
  expect_false(grepl("falling back", msg, fixed = TRUE))
  invisible(err)
}

test_that("confint(method = 'bootstrap') on fixed effects stops (#2073)", {
  skip_on_cran()
  fit <- make_fixef_bootstrap_fit()
  wald <- stats::confint(fit, method = "wald")
  expect_true(is.matrix(wald))
  expect_equal(ncol(wald), 2L)
  expect_true(all(is.finite(wald)))
  expect_true(all(wald[, 1L] < wald[, 2L]))

  t0 <- proc.time()[["elapsed"]]
  expect_fixef_bootstrap_refused(
    stats::confint(fit, method = "bootstrap", nsim = 200L, seed = 1L)
  )
  ## A real 200-replicate bootstrap would refit. The refusal returns at once.
  expect_lt(proc.time()[["elapsed"]] - t0, 5)

  term <- rownames(wald)[[1L]]
  expect_fixef_bootstrap_refused(
    stats::confint(fit, parm = term, method = "bootstrap", nsim = 5L, seed = 1L)
  )
  expect_fixef_bootstrap_refused(
    stats::confint(fit, parm = 1L, method = "bootstrap", nsim = 5L, seed = 2L)
  )

  ## Same refusal for a b_fix label and a direct dispersion parameter.
  ## Those used to fall through to the Wald fallback as well.
  targets <- gllvmTMB::profile_targets(fit)
  b_fix <- targets$parm[targets$tmb_parameter == "b_fix"]
  expect_gte(length(b_fix), 1L)
  expect_fixef_bootstrap_refused(
    stats::confint(fit, parm = b_fix[[1L]], method = "bootstrap", nsim = 5L, seed = 3L)
  )
  sigma_eps <- targets$parm[targets$parm == "sigma_eps"]
  expect_length(sigma_eps, 1L)
  expect_fixef_bootstrap_refused(
    stats::confint(fit, parm = "sigma_eps", method = "bootstrap", nsim = 5L, seed = 4L)
  )

  ## The working Wald route is unchanged, including a single term.
  one <- stats::confint(fit, parm = term, method = "wald")
  expect_equal(one, wald[term, , drop = FALSE])
})
