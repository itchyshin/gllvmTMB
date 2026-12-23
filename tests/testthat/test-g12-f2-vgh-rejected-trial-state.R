# G12-F2: a rejected SQUAREM trial must not overwrite the accepted variational
# state in .vgh_fit().
#
# sweep_once() carries the variational state (amean, Pvec) in the enclosing
# frame. The SQUAREM trial sweeps wrote to it too, and when a trial was
# rejected (its ELBO fell below the plain two-sweep ELBO) `cur` kept the
# earlier iterate while the carried state kept the trial's. The returned amean
# then belonged to a different iterate than the returned Beta / Lambda / Svec,
# and the next outer iteration warm-started from the rejected trial.

test_that("rejected SQUAREM trials leave the returned iterate self-consistent (G12-F2)", {
  ## Seed 3 / maxit 20 ends on an outer iteration whose last SQUAREM trial is
  ## rejected, which is the case where the stale state is returned.
  set.seed(3L)
  n <- 60L; Tt <- 6L; q <- 2L
  Lambda <- matrix(stats::rnorm(Tt * q, 0, 0.7), Tt, q)
  beta <- stats::rnorm(Tt, 0, 0.4)
  U <- matrix(stats::rnorm(n * q), n, q)
  eta <- matrix(beta, n, Tt, byrow = TRUE) + U %*% t(Lambda)
  Y <- matrix(stats::rbinom(n * Tt, 1L, stats::plogis(eta)), n, Tt)

  ## Record every variational update the fit performs.
  real_update <- .vgh_update_variational
  calls <- list()
  testthat::local_mocked_bindings(
    .vgh_update_variational = function(...) {
      out <- real_update(...)
      calls[[length(calls) + 1L]] <<- out
      out
    },
    .package = "gllvmTMB"
  )
  f <- .vgh_fit(
    as.numeric(t(Y)), rep(1L, n * Tt), matrix(1, n * Tt, 1),
    rep(seq_len(n), each = Tt), rep(seq_len(Tt), times = n),
    q = q, N = n, T = Tt, family = "binomial", link = "logit",
    Q = 9L, maxit = 20L, tol = 0
  )

  ## The scenario needs at least one rejected trial: sweeps beyond the two
  ## plain ones per outer iteration, minus the accepted extrapolations.
  rejected <- f$sweeps - 2L * f$outer - f$accelerations
  expect_gt(rejected, 0L)

  ## The returned Svec comes from one specific sweep; the returned amean must
  ## be the amean of that very sweep, not of a later rejected trial.
  hit <- which(vapply(calls, function(z) identical(z$Svec, f$Svec), logical(1)))
  expect_gt(length(hit), 0L)
  expect_true(any(vapply(
    calls[hit],
    function(z) identical(z$amean, f$amean),
    logical(1)
  )))
})
