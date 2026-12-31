## Issue #2187: permuting rows could change select_lv()'s chosen rank because
## TMB's pdHess flag decided eligibility, and that flag can flip when the
## smallest Hessian eigenvalue is only numerically different from zero.

.sl2187_quadratic_fit <- function(hessian_diag, pdh = FALSE) {
  n <- length(hessian_diag)
  fn <- function(par) {
    0.5 * sum(hessian_diag * par^2)
  }
  gr <- function(par) {
    hessian_diag * par
  }
  he <- function(par) {
    diag(hessian_diag, n, n)
  }
  list(
    opt = list(par = stats::setNames(rep(0, n), paste0("p", seq_len(n)))),
    tmb_obj = list(
      fn = fn,
      gr = gr,
      he = he,
      env = list(random = integer())
    ),
    sd_report = list(pdHess = pdh),
    aghq = list(ridge_tau = Inf)
  )
}

test_that("select_lv() treats a numerically indefinite Hessian as eligible", {
  near_zero <- .sl2187_quadratic_fit(c(4, -1e-12, 2), pdh = FALSE)
  expect_true(gllvmTMB:::.select_lv_pd_hessian(near_zero, FALSE))

  clear_fail <- .sl2187_quadratic_fit(c(4, -0.5, 2), pdh = FALSE)
  expect_false(gllvmTMB:::.select_lv_pd_hessian(clear_fail, FALSE))

  already_pd <- .sl2187_quadratic_fit(c(4, 0.5, 2), pdh = TRUE)
  expect_true(gllvmTMB:::.select_lv_pd_hessian(already_pd, TRUE))

  unknown <- .sl2187_quadratic_fit(c(4, 0.5, 2), pdh = NA)
  expect_true(is.na(gllvmTMB:::.select_lv_pd_hessian(unknown, NA)))

  no_hessian <- list(opt = list(par = 1), sd_report = list(pdHess = FALSE))
  expect_false(gllvmTMB:::.select_lv_pd_hessian(no_hessian, FALSE))
})

test_that("select_lv() keeps a clearly non-PD mock fit ineligible", {
  local_mocked_bindings(
    gllvmTMB = function(formula, ...) {
      d <- as.integer(sub(".*\\bd = (\\d+).*", "\\1",
                          paste(deparse(formula), collapse = " ")))
      structure(
        list(d = d, ll = -100 + d, opt = list(convergence = 0L),
             sd_report = list(pdHess = d != 2L)),
        class = "gllvmTMB_slmock2187"
      )
    },
    .package = "gllvmTMB"
  )
  registerS3method(
    "logLik", "gllvmTMB_slmock2187",
    function(object, ...) {
      structure(object$ll, df = 3L + 2L * object$d, nobs = 15L,
                class = "logLik")
    },
    envir = asNamespace("stats")
  )
  dat <- data.frame(
    unit = factor(rep(1:5, each = 3)),
    trait = factor(rep(c("a", "b", "c"), 5)),
    value = seq_len(15)
  )
  expect_warning(
    res <- select_lv(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      dat, d_max = 2L
    ),
    class = "gllvmTMB_select_lv_some_failed"
  )
  expect_false(res$table$pd_hessian[2])
  expect_equal(res$selected_d, 1L)
})

test_that("the excluded-fits warning says when an excluded rank scored better", {
  run <- function(ll) {
    local_mocked_bindings(
      gllvmTMB = function(formula, ...) {
        d <- as.integer(sub(".*\\bd = (\\d+).*", "\\1",
                            paste(deparse(formula), collapse = " ")))
        structure(
          list(d = d, ll = ll[d], opt = list(convergence = 0L),
               sd_report = list(pdHess = d != 2L)),
          class = "gllvmTMB_slmock2187b"
        )
      },
      .package = "gllvmTMB"
    )
    registerS3method(
      "logLik", "gllvmTMB_slmock2187b",
      function(object, ...) {
        structure(object$ll, df = 3L + 2L * object$d, nobs = 15L,
                  class = "logLik")
      },
      envir = asNamespace("stats")
    )
    dat <- data.frame(
      unit = factor(rep(1:5, each = 3)),
      trait = factor(rep(c("a", "b", "c"), 5)),
      value = seq_len(15)
    )
    warned <- NULL
    res <- withCallingHandlers(
      select_lv(
        value ~ 0 + trait + latent(0 + trait | unit, d = 1),
        dat, d_max = 2L, criterion = "aic"
      ),
      gllvmTMB_select_lv_some_failed = function(w) {
        warned <<- conditionMessage(w)
        invokeRestart("muffleWarning")
      }
    )
    list(res = res, warned = warned)
  }

  better <- run(c(-99, -80))
  expect_equal(better$res$selected_d, 1L)
  expect_lt(better$res$table$aic[2], better$res$table$aic[1])
  expect_match(
    gsub("\\s+", " ", better$warned),
    "Excluded d = 2 scored better (lower AIC) than the selected d = 1",
    fixed = TRUE
  )

  worse <- run(c(-99, -98))
  expect_match(worse$warned, "excluded from selection")
  expect_false(grepl("scored better", worse$warned))
})

.sl2187_issue_data <- function() {
  set.seed(9238)
  n <- 50
  p <- 8
  L <- cbind(runif(p, .4, .8), runif(p, .4, .8) * rep(c(-1, 1), 4))
  eta <- 1 + matrix(rnorm(2 * n), n) %*% t(L) + matrix(rnorm(n * p, 0, 0.5), n)
  data.frame(
    unit = factor(rep(1:n, p)),
    trait = factor(rep(sprintf("t%02d", 1:p), each = n)),
    value = rnbinom(n * p, mu = exp(as.vector(eta)), size = 2)
  )
}

.sl2187_select <- function(dat) {
  suppressWarnings(suppressMessages(
    select_lv(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = dat, unit = "unit", trait = "trait",
      family = nbinom2(), d_max = 4, criterion = "bic"
    )
  ))
}

test_that("select_lv() chooses the same rank after the issue #2187 rows are permuted", {
  skip_on_cran()
  d <- .sl2187_issue_data()
  orders <- list(seq_len(nrow(d)), sample(nrow(d)))
  fits <- lapply(orders, function(o) .sl2187_select(d[o, , drop = FALSE]))
  expect_equal(fits[[1]]$selected_d, fits[[2]]$selected_d)
  expect_equal(fits[[1]]$table$pd_hessian, fits[[2]]$table$pd_hessian)
  expect_equal(fits[[1]]$table$logLik, fits[[2]]$table$logLik, tolerance = 1e-6)
  expect_true(is.finite(fits[[1]]$table$bic[fits[[1]]$selected_d]))
})
