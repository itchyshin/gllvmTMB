## select_lv() must say when the ranks it compares were fitted by different
## integration methods, because their log-likelihoods are not comparable.

mixed_engine_fit <- function(aghq, loglik, npar, convergence = 0L) {
  structure(
    list(
      opt = list(par = numeric(npar), objective = -loglik, convergence = convergence),
      objective_components = list(likelihood_nll = -loglik),
      REML = FALSE,
      estimator = "ML",
      aghq = aghq,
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

test_that("select_lv() warns every time when ranks used different methods", {
  engines <- list(nested_aghq(), nested_aghq(), laplace)
  for (i in 1:2) {
    w <- expect_warning(res <- sweep_mock(engines), class = mixed_class)
  }
  text <- gsub("\\s+", " ", conditionMessage(w))
  expect_match(text, "d = 1: AGHQ (k = 9, free unique variances)", fixed = TRUE)
  expect_match(text, "d = 3: Laplace", fixed = TRUE)
  expect_match(text, "aghq = FALSE", fixed = TRUE)
  expect_match(text, "d_max", fixed = TRUE)

  ## The choice and the existing columns are unchanged.
  expect_equal(res$selected_d, 2L)
  expect_named(res$table, c("d", "npar", "logLik", "aic", "bic", "aicc",
                            "converged", "pd_hessian", "seconds", "error"))
  expect_identical(res$engines, c(
    "1" = "AGHQ (k = 9, free unique variances)",
    "2" = "AGHQ (k = 9, free unique variances)",
    "3" = "Laplace"
  ))
})

test_that("print() lists the method of each rank only when methods differ", {
  mixed <- suppressWarnings(sweep_mock(list(nested_aghq(), laplace)))
  out <- capture.output(print(mixed))
  expect_true(any(grepl("Integration method by rank", out, fixed = TRUE)))
  expect_true("  d = 1: AGHQ (k = 9, free unique variances)" %in% out)
  expect_true("  d = 2: Laplace" %in% out)

  same <- sweep_mock(list(laplace, laplace))
  expect_false(any(grepl("Integration method", capture.output(print(same)), fixed = TRUE)))

  ## A result saved before `engines` existed prints as it did.
  mixed$engines <- NULL
  expect_identical(capture.output(print(mixed)),
                   setdiff(out, c("", grep("Integration|^  d = |comparable", out, value = TRUE))))
})

test_that("select_lv() does not warn when every rank used one method", {
  expect_no_warning(sweep_mock(list(laplace, laplace, laplace)))
  expect_no_warning(sweep_mock(list(nested_aghq(), nested_aghq(), nested_aghq())))
})

test_that("select_lv() warns when only the node count or the ridge differs", {
  expect_warning(sweep_mock(list(nested_aghq(9L), nested_aghq(15L))), class = mixed_class)
  w <- capture_warnings(sweep_mock(list(nested_aghq(ridge_tau = 2), nested_aghq())))
  text <- gsub("\\s+", " ", paste(w, collapse = " "))
  expect_match(text, "ridge tau = 2", fixed = TRUE)
  expect_match(text, "aghq_ridge = Inf", fixed = TRUE)
})

test_that("a rank that is excluded from selection does not trigger the warning", {
  warnings_of <- function(...) {
    seen <- list()
    res <- withCallingHandlers(sweep_mock(...), warning = function(w) {
      seen[[length(seen) + 1L]] <<- class(w)
      invokeRestart("muffleWarning")
    })
    list(res = res, classes = unlist(seen))
  }
  excluded <- warnings_of(list(nested_aghq(), nested_aghq(), laplace),
                          convergence = c(0L, 0L, 1L))
  expect_true("gllvmTMB_select_lv_some_failed" %in% excluded$classes)
  expect_false(mixed_class %in% excluded$classes)
  expect_identical(excluded$res$engines[["3"]], "Laplace")

  errored <- warnings_of(list(nested_aghq(), NULL, nested_aghq()))
  expect_false(mixed_class %in% errored$classes)
  expect_identical(errored$res$engines[["2"]], NA_character_)
  expect_false(any(grepl("Integration method", capture.output(print(errored$res)))))
})

test_that("a real Poisson sweep with aghq = 9 reports its mixed methods", {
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
  seen <- character()
  res <- withCallingHandlers(
    select_lv(value ~ 0 + trait + latent(0 + trait | unit), data = dat,
              trait = "trait", unit = "unit", family = stats::poisson(), d_max = 3,
              control = gllvmTMBcontrol(aghq = 9, aghq_ridge = Inf, se = FALSE)),
    warning = function(w) {
      seen <<- c(seen, class(w))
      invokeRestart("muffleWarning")
    }
  )
  expect_true(mixed_class %in% seen)
  expect_true(all(res$table$converged))
  aghq_label <- "AGHQ (k = 9, free unique variances)"
  expect_identical(res$engines, c("1" = aghq_label, "2" = aghq_label, "3" = "Laplace"))
})
