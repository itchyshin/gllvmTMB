## select_lv() must stop when the ranks it compares were fitted by different
## integration methods, because their log-likelihoods are not comparable.

mixed_engine_fit <- function(aghq, loglik, npar, convergence = 0L) {
  structure(
    list(
      opt = list(par = numeric(npar), objective = -loglik, convergence = convergence),
      objective_components = list(likelihood_nll = -loglik),
      REML = FALSE,
      estimator = "ML",
      aghq = aghq,
      laplace_auto_refit = if (isTRUE(aghq$auto)) list(triggered = TRUE),
      likelihood_weights = list(active = FALSE),
      tmb_data = list(y = seq_len(200L), family_id_vec = rep(2L, 200L), is_y_observed = NULL),
      missing_data = list(counts = list(likelihood_rows = 200L))
    ),
    class = "gllvmTMB_multi"
  )
}

nested_aghq <- function(k = 9L, ridge_tau = Inf) {
  list(used = TRUE, k = k, route = "nested", ridge_tau = ridge_tau)
}
laplace <- list(used = FALSE)

## Runs the real select_lv() with one stored fit per rank in place of gllvmTMB().
sweep_mock <- function(aghq, convergence = 0L, ...) {
  convergence <- rep_len(convergence, length(aghq))
  loglik <- c(-120, -100, -99)
  rank <- 0L
  testthat::local_mocked_bindings(
    gllvmTMB = function(...) {
      rank <<- rank + 1L
      if (is.null(aghq[[rank]])) stop("no fit at this rank")
      mixed_engine_fit(aghq[[rank]], loglik[rank], c(10L, 14L, 17L)[rank],
                       convergence[rank])
    }
  )
  select_lv(value ~ 0 + trait + latent(0 + trait | unit),
            data = data.frame(value = 1), d_max = length(aghq), ...)
}

mixed_class <- "gllvmTMB_select_lv_mixed_engine"
penalised_class <- "gllvmTMB_select_lv_bic_sites_penalised"
flat <- function(cnd) gsub("\\s+", " ", conditionMessage(cnd))

## The error of a sweep, without the logLik() warning that every ridged fit gives.
sweep_error <- function(...) {
  suppressWarnings(tryCatch({
    sweep_mock(...)
    NULL
  }, error = identity))
}

test_that("select_lv() stops when ranks used different methods", {
  engines <- list(nested_aghq(), nested_aghq(), laplace)
  for (criterion in c("bic", "aic", "aicc", "bic_sites")) {
    err <- sweep_error(engines, criterion = criterion)
    expect_s3_class(err, mixed_class)
  }
  text <- flat(err)
  expect_match(text, "d = 1: AGHQ (k = 9, free unique variances)", fixed = TRUE)
  expect_match(text, "d = 2: AGHQ (k = 9, free unique variances)", fixed = TRUE)
  expect_match(text, "d = 3: Laplace", fixed = TRUE)
  expect_match(text, "d_max", fixed = TRUE)
  ## Laplace for every rank is never offered without its risk on binary data.
  expect_match(text, "aghq = FALSE", fixed = TRUE)
  expect_match(text, "binary responses the Laplace loadings can become extremely large", fixed = TRUE)
})

test_that("select_lv() stops when only the node count or the ridge differs", {
  expect_s3_class(sweep_error(list(nested_aghq(9L), nested_aghq(15L))), mixed_class)
  err <- sweep_error(list(nested_aghq(ridge_tau = 2), nested_aghq()))
  expect_s3_class(err, mixed_class)
  expect_match(flat(err), "ridge tau = 2", fixed = TRUE)
})

test_that("select_lv() does not stop when every rank used one method", {
  expect_no_warning(res <- sweep_mock(list(laplace, laplace, laplace)))
  expect_equal(res$selected_d, 2L)
  expect_named(res$table, c("d", "npar", "logLik", "aic", "bic", "aicc",
                            "converged", "pd_hessian", "seconds", "error",
                            "logLik_gain", "rank_saturated"))
  expect_no_warning(res <- sweep_mock(list(nested_aghq(), nested_aghq(), nested_aghq())))
  expect_identical(unique(unname(res$engines)), "AGHQ (k = 9, free unique variances)")
})

test_that("a rank that is excluded from selection does not stop the sweep", {
  expect_warning(
    excluded <- sweep_mock(list(nested_aghq(), nested_aghq(), laplace),
                           convergence = c(0L, 0L, 1L)),
    class = "gllvmTMB_select_lv_some_failed"
  )
  expect_identical(excluded$engines[["3"]], "Laplace")
  ## The table still shows the excluded rank, so print() names its method.
  out <- capture.output(print(excluded))
  expect_true(any(grepl("Integration method by rank", out, fixed = TRUE)))
  expect_true("  d = 1: AGHQ (k = 9, free unique variances)" %in% out)
  expect_true("  d = 3: Laplace" %in% out)
  ## A result saved before `engines` existed prints as it did.
  excluded$engines <- NULL
  expect_false(any(grepl("Integration method", capture.output(print(excluded)), fixed = TRUE)))

  errored <- suppressWarnings(sweep_mock(list(nested_aghq(), NULL, nested_aghq())))
  expect_identical(errored$engines[["2"]], NA_character_)
  expect_false(any(grepl("Integration method", capture.output(print(errored)))))
})

test_that("bic_sites names the ridge when every rank is penalised", {
  ridged <- list(nested_aghq(ridge_tau = 2), nested_aghq(ridge_tau = 2))
  err <- sweep_error(ridged, criterion = "bic_sites")
  expect_s3_class(err, penalised_class)
  text <- flat(err)
  expect_match(text, "d = 1: AGHQ (k = 9, free unique variances, ridge tau = 2)", fixed = TRUE)
  expect_match(text, "not at its maximum", fixed = TRUE)
  expect_no_match(text, "unit identifiers", fixed = TRUE)

  ## Every rank is already a Laplace fit, so `aghq = FALSE` would change nothing.
  local_mocked_bindings(.aghq_engine_label = function(fit) "Laplace")
  text <- flat(sweep_error(ridged, criterion = "bic_sites"))
  expect_match(text, "leave out the ridge or prior that you set", fixed = TRUE)
  expect_no_match(text, "aghq = FALSE", fixed = TRUE)
})

test_that("bic_sites reports mixed methods before the ridge", {
  err <- sweep_error(list(nested_aghq(ridge_tau = 2), laplace), criterion = "bic_sites")
  expect_s3_class(err, mixed_class)

  ## Ridged ranks that share a method would stop `bic_sites` again, so a
  ## smaller `d_max` is suggested only for the other criteria.
  engines <- list(nested_aghq(ridge_tau = 2), nested_aghq(ridge_tau = 2), laplace)
  expect_no_match(flat(sweep_error(engines, criterion = "bic_sites")), "share a method", fixed = TRUE)
  text <- flat(sweep_error(engines, criterion = "bic"))
  expect_match(text, "Ranks 1 and 2 share a method", fixed = TRUE)
  expect_match(text, "d_max = 2` and set the `criterion` you want", fixed = TRUE)
  expect_match(text, "Ranks 1 and 2 were fitted with a penalty", fixed = TRUE)
  unpenalised <- list(nested_aghq(), nested_aghq(), laplace)
  expect_no_match(flat(sweep_error(unpenalised)), "were fitted with a penalty", fixed = TRUE)
})

test_that("a stopped sweep still names the ranks that were left out", {
  for (criterion in c("bic", "bic_sites")) {
    expect_warning(
      expect_error(
        sweep_mock(list(laplace, laplace, nested_aghq()), convergence = c(0L, 1L, 0L),
                   criterion = criterion),
        class = mixed_class
      ),
      "d = 2", class = "gllvmTMB_select_lv_some_failed"
    )
  }
})

test_that("both errors explain the default refit when it happened", {
  refitted <- c(nested_aghq(ridge_tau = 2), auto = TRUE)
  reason <- "By default, a rank from 1 to 3 is refitted"
  mixed <- sweep_error(list(laplace, refitted), criterion = "bic_sites")
  expect_s3_class(mixed, mixed_class)
  expect_match(flat(mixed), reason, fixed = TRUE)
  ridged <- sweep_error(list(refitted, refitted), criterion = "bic_sites")
  expect_s3_class(ridged, penalised_class)
  expect_match(flat(ridged), reason, fixed = TRUE)
  expect_no_match(flat(sweep_error(list(laplace, nested_aghq()))), reason, fixed = TRUE)
})

test_that("bic_sites still names the unit count when that is the cause", {
  err <- sweep_error(list(laplace, laplace), criterion = "bic_sites")
  expect_s3_class(err, "gllvmTMB_select_lv_bic_sites_no_units")
})

test_that("a real Poisson sweep with aghq = 9 stops at mixed methods", {
  skip_on_cran()
  withr::local_seed(3)
  n <- 40L
  p <- 5L
  Lambda <- cbind(c(0.7, 0.5, -0.6, 0.4, 0.6), c(0, 0.6, 0.4, -0.5, 0.3))
  eta <- 1.2 + tcrossprod(matrix(stats::rnorm(2L * n), n), Lambda) +
    matrix(stats::rnorm(n * p, sd = 0.3), n)
  dat <- data.frame(
    unit = factor(rep(seq_len(n), p)),
    trait = factor(rep(paste0("t", seq_len(p)), each = n)),
    value = stats::rpois(n * p, exp(eta))
  )
  ## Quadrature serves ranks 1 and 2. Rank 3 needs six traits, so it is a
  ## Laplace fit.
  err <- suppressWarnings(tryCatch(
    select_lv(value ~ 0 + trait + latent(0 + trait | unit), data = dat,
              trait = "trait", unit = "unit", family = stats::poisson(), d_max = 3,
              control = gllvmTMBcontrol(aghq = 9, aghq_ridge = Inf, se = FALSE)),
    error = identity
  ))
  expect_s3_class(err, mixed_class)
  expect_match(flat(err), "d = 2: AGHQ (k = 9, free unique variances)", fixed = TRUE)
  expect_match(flat(err), "d = 3: Laplace", fixed = TRUE)
  expect_match(flat(err), "Ranks 1 and 2 share a method", fixed = TRUE)
})

test_that("latent(d = \"auto\") on binary data names the cause", {
  skip_on_cran()
  refits <- 0L
  auto_error <- function(seed, n = 40L, p = 3L, ...) {
    refits <<- 0L
    withr::local_seed(seed)
    Lambda <- matrix(stats::rnorm(2L * p), p)
    z <- matrix(stats::rnorm(2L * n), n)
    eta <- tcrossprod(z, Lambda) + rep(stats::rnorm(p, 0, 0.5), each = n)
    dat <- data.frame(
      unit = factor(rep(seq_len(n), p)),
      trait = factor(rep(paste0("t", seq_len(p)), each = n)),
      value = stats::rbinom(n * p, 1, stats::plogis(eta))
    )
    suppressMessages(suppressWarnings(tryCatch(
      withCallingHandlers(
        gllvmTMB(value ~ 0 + trait + latent(0 + trait | unit, d = "auto"),
                 data = dat, trait = "trait", unit = "unit",
                 family = stats::binomial(), control = gllvmTMBcontrol(se = FALSE, ...)),
        gllvmTMB_laplace_auto_refit = function(m) refits <<- refits + 1L
      ),
      error = identity
    )))
  }
  ## A ridge set by the user gives this error on every platform.
  err <- auto_error(1, loading_ridge = 2)
  expect_s3_class(err, penalised_class)
  expect_match(flat(err), "leave out the ridge or prior that you set", fixed = TRUE)

  ## Which ranks the default refit replaces can depend on the platform. The
  ## mocked tests above cover the same two errors without real fits.
  skip_unless_refits <- function(expected, seed) {
    skip_if(refits != expected, sprintf("the default refit replaced %d rank(s) for seed %d, not %d",
                                        refits, seed, expected))
  }
  ## The default refit replaces rank 2 only.
  err <- auto_error(22)
  skip_unless_refits(1L, 22L)
  expect_s3_class(err, mixed_class)
  expect_match(flat(err), "d = 1: Laplace", fixed = TRUE)
  expect_match(flat(err), "d = 2: AGHQ (k = 9, loadings only, ridge tau = 2)", fixed = TRUE)
  expect_match(flat(err), "By default, a rank from 1 to 3 is refitted", fixed = TRUE)
  ## The default refit replaces both ranks.
  err <- auto_error(1)
  skip_unless_refits(2L, 1L)
  expect_s3_class(err, penalised_class)
  expect_match(flat(err), "By default, a rank from 1 to 3 is refitted", fixed = TRUE)
})
