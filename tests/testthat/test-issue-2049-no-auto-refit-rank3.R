## #2049: with 3 or more latent variables the Laplace accuracy check warns
## instead of running the slow AGHQ refit. The audit is mocked so that the tests
## stay quick; the fits themselves are real.

rank_fixture <- function(n = 40L, p = 5L) {
  set.seed(2049)
  L <- matrix(stats::rnorm(p * 3L, 0, 0.6), p, 3L)
  L[upper.tri(L)] <- 0
  eta <- matrix(stats::rnorm(n * 3L), n, 3L) %*% t(L)
  y <- matrix(stats::rbinom(n * p, 1, stats::pnorm(eta)), n, p)
  data.frame(
    unit = factor(rep(seq_len(n), each = p)),
    trait = factor(rep(paste0("t", seq_len(p)), n)),
    value = as.vector(t(y))
  )
}

rank_fit <- function(d, ...) {
  suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = d, unique = FALSE),
    data = rank_fixture(), trait = "trait", unit = "unit",
    family = binomial(link = "probit"),
    control = gllvmTMBcontrol(se = FALSE, ...)
  ))
}

flagged_audit <- function(object, k = NULL) {
  list(evaluated = TRUE, optimism = 17, loglik_laplace = -100,
       loglik_quadrature = -117, k = 5L, d = object$d_B)
}

test_that("a flagged d = 3 fit is returned as Laplace with one warning (#2049)", {
  local_mocked_bindings(.gllvmTMB_laplace_accuracy = flagged_audit)
  warnings <- list()
  fit <- withCallingHandlers(
    rank_fit(3L),
    warning = function(w) {
      warnings[[length(warnings) + 1L]] <<- w
      invokeRestart("muffleWarning")
    }
  )
  expect_false(isTRUE(fit$aghq$used))
  expect_identical(fit$laplace_auto_refit$skipped, "latent_rank")
  expect_false(fit$laplace_auto_refit$triggered)
  skipped <- Filter(
    function(w) inherits(w, "gllvmTMB_laplace_auto_refit_skipped"), warnings
  )
  expect_length(skipped, 1L)
  msg <- cli::ansi_strip(conditionMessage(skipped[[1L]]))
  expect_match(msg, "may be inaccurate", fixed = TRUE)
  expect_match(msg, "gllvmTMBcontrol(aghq = 9)", fixed = TRUE)
  ## the plain optimism warning is not repeated on top
  expect_false(any(grepl("are unreliable",
                         vapply(warnings, conditionMessage, ""), fixed = TRUE)))
})

test_that("the d = 3 skip never calls the refit; d = 2 still does (#2049)", {
  la <- list(evaluated = TRUE, optimism = 17, loglik_laplace = -100,
             loglik_quadrature = -117)
  calls <- 0L
  fit_once <- function(.control) {
    calls <<- calls + 1L
    stop("boom")
  }
  expect_warning(
    gllvmTMB:::.gllvmTMB_laplace_auto_refit(
      list(d_B = 3L), la, fit_once, gllvmTMBcontrol()),
    class = "gllvmTMB_laplace_auto_refit_skipped"
  )
  expect_identical(calls, 0L)
  expect_message(
    gllvmTMB:::.gllvmTMB_laplace_auto_refit(
      list(d_B = 2L), la, fit_once, gllvmTMBcontrol()),
    class = "gllvmTMB_laplace_auto_refit_failed"
  )
  expect_identical(calls, 1L)
})

test_that("an explicit aghq request still integrates a d = 3 model (#2049)", {
  ## 3 nodes keep the test quick; the path is the same as aghq = 9.
  fit <- suppressWarnings(rank_fit(3L, aghq = 3L))
  expect_true(fit$aghq$used)
  expect_identical(as.integer(fit$aghq$k), 3L)
  expect_null(fit$laplace_auto_refit)
})

test_that("rank selection does not compare a flagged d = 3 fit (#2049)", {
  flagged <- list(laplace_auto_refit = list(triggered = FALSE,
                                            skipped = "latent_rank"))
  err <- tryCatch(gllvmTMB:::.lv_stop_not_laplace(flagged), error = identity)
  expect_match(conditionMessage(err), "clearly above the quadrature value")
  expect_false(inherits(err, "gllvmTMB_select_lv_refitted"))

  local_mocked_bindings(.gllvmTMB_laplace_accuracy = function(object, k = NULL) {
    out <- flagged_audit(object)
    if (object$d_B < 3L) out$optimism <- 0
    out
  })
  expect_error(
    suppressWarnings(suppressMessages(select_lv(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE),
      data = rank_fixture(n = 100L, p = 6L), trait = "trait", unit = "unit",
      family = binomial(link = "probit"),
      control = gllvmTMBcontrol(se = FALSE), d_max = 3L
    ))),
    class = "gllvmTMB_select_lv_mixed_engine"
  )
})
