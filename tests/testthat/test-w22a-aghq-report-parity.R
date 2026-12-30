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
  expect_error(anova(fit, ), "trailing comma")
  expect_error(anova(fit, extra = FALSE), "Pass only objects")
  expect_error(.gllvmTMB_anova_global_check(list()), "Pass the fits")
  bad <- fit
  bad$estimator <- NULL
  expect_error(anova(fit, bad), "Refit every model")
  bad$estimator <- "mspl"
  expect_error(anova(bad), "Refit every model")
})

test_that("anova keeps unambiguous abbreviations and guides invalid test choices", {
  a <- .w22a_fit()
  b <- .w22a_fit(2L)
  expect_identical(anova(a, b), anova(a, b, test = "chibar"))
  expect_identical(anova(a, b, test = "n"), anova(a, b, test = "none"))
  for (test in list(NULL, character(), NA_character_, "", "chi", "bad",
                    TRUE, 1, c("chibar", "chisq", "none"))) {
    expect_error(anova(a, b, test = test), "Choose")
  }
})

test_that("anova printing validates precision before printing", {
  tab <- anova(.w22a_fit(), .w22a_fit(2L))
  expect_output(print(tab, digits = 3), "Likelihood-ratio")
  for (digits in list(NULL, numeric(), 1:2, NA_real_, Inf, 0, -1, 1.5, 23, "4", TRUE)) {
    expect_error(print(tab, digits = digits), "digits = 4")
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
