## #2049: the automatic AGHQ refit can run for many minutes, so it is announced
## before it starts. `fit_once` is stubbed, so nothing is fitted here.
test_that("the automatic refit is announced before it starts", {
  events <- character()
  fit_once <- function(control) {
    events <<- c(events, "refit")
    list(aghq = list(used = TRUE, converged = TRUE, ridge_tau = 2))
  }
  la <- list(evaluated = TRUE, optimism = 5, loglik_laplace = -10,
             loglik_quadrature = -15)
  out <- withCallingHandlers(
    gllvmTMB:::.gllvmTMB_laplace_auto_refit(list(), la, fit_once, list()),
    message = function(m) {
      events <<- c(events, class(m)[1L])
      invokeRestart("muffleMessage")
    }
  )
  expect_identical(events, c("gllvmTMB_laplace_auto_refit_start", "refit",
                             "gllvmTMB_laplace_auto_refit"))
  expect_true(out$laplace_auto_refit$triggered)
})

test_that("nothing is announced when no refit is due", {
  la <- list(evaluated = TRUE, optimism = 1)
  expect_no_message(
    gllvmTMB:::.gllvmTMB_laplace_auto_refit(list(), la, stop, list())
  )
})
