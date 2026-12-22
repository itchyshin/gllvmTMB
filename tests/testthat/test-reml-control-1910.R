## Issue #1910: REML has one route, the `REML` argument of gllvmTMB().
## gllvmTMBcontrol(REML = TRUE) used to be ignored, and the fit was ML.

test_that("gllvmTMBcontrol(REML = TRUE) stops and names gllvmTMB(REML = )", {
  err <- expect_error(
    gllvmTMBcontrol(REML = TRUE), class = "gllvmTMB_control_reml"
  )
  expect_match(conditionMessage(err), "gllvmTMB(..., REML = TRUE)", fixed = TRUE)
  expect_error(
    gllvmTMBcontrol(se = FALSE, REML = TRUE), class = "gllvmTMB_control_reml"
  )
})

test_that("other extra control arguments still only warn", {
  expect_warning(gllvmTMBcontrol(REML = FALSE), "ignored in this version")
  expect_warning(gllvmTMBcontrol(not_an_argument = 1), "ignored in this version")
})

test_that("the top-level REML argument still gives a REML fit", {
  set.seed(1126L)
  d <- expand.grid(site = factor(seq_len(18)), trait = factor(c("t1", "t2")))
  d$value <- stats::rnorm(nrow(d))
  fit <- function(...) {
    suppressWarnings(suppressMessages(gllvmTMB(
      value ~ 0 + trait + latent(1 | site, d = 1),
      data = d, family = gaussian(), unit = "site", silent = TRUE, ...
    )))
  }
  ml <- fit()
  reml <- fit(REML = TRUE)
  expect_false(attr(logLik(ml), "REML"))
  expect_true(attr(logLik(reml), "REML"))
  expect_false(isTRUE(all.equal(as.numeric(logLik(ml)), as.numeric(logLik(reml)))))
})
