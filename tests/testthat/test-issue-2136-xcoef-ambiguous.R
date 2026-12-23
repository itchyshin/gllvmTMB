## #2136: a constraint name shared by two fixed-effect columns pinned the first
## one and left the other free without a message.

test_that("Xcoef_fixed refuses a name that matches two fixed-effect columns", {
  x_names <- c("(Intercept)", "fy", "fy", "z")
  expect_error(
    gllvmTMB:::.normalise_Xcoef_fixed(c(fy = 0), x_names),
    "fy",
    class = "gllvmTMB_xcoef_fixed_ambiguous"
  )
  ## A repeated name that the constraint does not use is not affected.
  ok <- gllvmTMB:::.normalise_Xcoef_fixed(c(z = 0), x_names)
  expect_identical(
    ok$status, c("estimated", "estimated", "estimated", "fixed")
  )
})

test_that("gllvmTMB() stops on an ambiguous Xcoef_fixed name", {
  set.seed(2136)
  d <- expand.grid(site = factor(1:40), trait = factor(c("t1", "t2")))
  d$f <- factor(sample(c("x", "y"), nrow(d), replace = TRUE))
  d$fy <- stats::rnorm(nrow(d))
  d$value <- 0.5 * (d$f == "y") + 2 * d$fy + stats::rnorm(nrow(d), sd = 0.3)
  expect_error(
    suppressMessages(gllvmTMB(
      value ~ 0 + trait + f + fy, data = d, unit = "site",
      family = gaussian(), Xcoef_fixed = c(fy = 0), silent = TRUE
    )),
    class = "gllvmTMB_xcoef_fixed_ambiguous"
  )
  ## Renaming the numeric predictor, as the message asks, works.
  d$slope <- d$fy
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + f + slope, data = d, unit = "site",
    family = gaussian(), Xcoef_fixed = c(fy = 0), silent = TRUE
  ))
  expect_identical(
    fit$Xcoef_fixed$status, c("estimated", "estimated", "fixed", "estimated")
  )
})
