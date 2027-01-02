.w22a_fit <- function(p = 1L) {
  structure(list(
    estimator = "ML", opt = list(par = numeric(p), objective = 10 - p),
    X_fix_names = letters[seq_len(p)], d_B = 1L, n_traits = 2L,
    formula = value ~ trait, tmb_data = list(y = 1:10, family_id_vec = c(0L, 0L))
  ), class = "gllvmTMB_multi")
}

test_that("AIC accepts zero and fractional penalties and rejects invalid k", {
  fit <- .w22a_fit()
  expect_equal(AIC(fit), 20)
  expect_equal(AIC(fit, k = 0), 18)
  expect_equal(AIC(fit, k = 0.5), 18.5)
  for (k in list(NULL, numeric(), 1:2, NA_real_, NaN, Inf, -1, TRUE, "2", matrix(2))) {
    expect_error(AIC(fit, k = k), "k = 2")
  }
})

test_that("comparison arguments distinguish empty slots, options and fitted models", {
  fit <- .w22a_fit()
  for (fun in list(AIC, BIC)) {
    expect_error(fun(fit, ), "trailing comma")
    expect_error(fun(fit, extra = TRUE), "Pass fitted models")
    expect_error(fun(fit, NULL), "Pass fitted models")
    expect_error(fun(fit, list()), "Pass fitted models")
    expect_equal(nrow(fun(fit, lm(mpg ~ wt, data = mtcars[1:10, ]))), 2L)
  }
  expect_error(BIC(fit, k = 2), "Pass fitted models")
  expect_error(anova(fit, ), "anova\\(\\) received")
  expect_error(anova(fit, ), "trailing comma")
  expect_error(anova(fit, extra = FALSE), "Pass only objects")
  expect_error(.gllvmTMB_anova_global_check(list()), "Pass the fits")
  bad <- fit
  bad$estimator <- NULL
  expect_error(anova(fit, bad), "Refit every model")
  bad$estimator <- "mspl"
  expect_error(anova(bad), "Refit every model")
})

test_that("a later model may be named with a prefix of the internal label", {
  a <- .w22a_fit()
  b <- .w22a_fit(2L)
  for (name in c("f", "fn", "fn_", "fn_label")) {
    args <- stats::setNames(list(a, b), c("", name))
    for (fun in list(AIC, BIC, anova)) {
      expect_equal(nrow(do.call(fun, args)), 2L)
    }
  }
  expect_equal(AIC(a, f = b)$AIC, AIC(a, b)$AIC)
  expect_equal(BIC(a, fn = b)$BIC, BIC(a, b)$BIC)
  expect_identical(anova(a, f = b), anova(a, b))
})

test_that("anova keeps unambiguous abbreviations and guides invalid test choices", {
  a <- .w22a_fit()
  b <- .w22a_fit(2L)
  expect_identical(anova(a, b), anova(a, b, test = "chibar"))
  expect_identical(anova(a, b, test = "n"), anova(a, b, test = "none"))
  ## As with match.arg(): NULL and the full default vector mean the default.
  expect_identical(anova(a, b, test = NULL), anova(a, b))
  expect_identical(anova(a, b, test = c("chibar", "chisq", "none")), anova(a, b))
  for (test in list(character(), NA_character_, "", "chi", "bad",
                    TRUE, 1, c("chisq", "chibar", "none"), c("chibar", "chisq"))) {
    expect_error(anova(a, b, test = test), "Choose")
  }
})

test_that("anova printing keeps every digits form the data frame printer takes", {
  tab <- anova(.w22a_fit(), .w22a_fit(2L))
  expect_output(print(tab, digits = 3), "Likelihood-ratio")
  for (digits in list(NULL, 1.5, 3.5, 22.5, "4", TRUE, c(3, 4), matrix(3))) {
    expect_output(print(tab, digits = digits), "Likelihood-ratio")
  }
  expect_identical(
    capture.output(print(tab, digits = 3.5)),
    capture.output(print(tab, digits = 3))
  )
})

test_that("anova printing rejects unusable digits before printing anything", {
  tab <- anova(.w22a_fit(), .w22a_fit(2L))
  for (digits in list(numeric(), NA_real_, 0, -1, 23, FALSE)) {
    out <- capture.output(
      expect_error(print(tab, digits = digits), "digits = 4")
    )
    expect_identical(out, character())
  }
})

test_that("AIC and BIC accept an S4 model that inherits an S3 logLik method", {
  ## The shape of lme4's fits: class lmerMod, method logLik.merMod.
  methods::setClass("w22aMerMod", methods::representation(ll = "numeric"),
                    where = environment())
  methods::setClass("w22aLmerMod", contains = "w22aMerMod", where = environment())
  registerS3method("logLik", "w22aMerMod", function(object, ...) {
    structure(object@ll, df = 2L, nobs = 10L, class = "logLik")
  }, envir = asNamespace("stats"))
  other <- methods::new(methods::getClass("w22aLmerMod", where = environment()), ll = -5)
  fit <- .w22a_fit()
  expect_equal(AIC(fit, other)$AIC, c(20, 14))
  expect_equal(nrow(BIC(fit, other)), 2L)
})
