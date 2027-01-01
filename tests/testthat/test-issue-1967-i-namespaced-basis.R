test_that("I(pkg::fun()) fixed terms evaluate in the formula environment (#1967)", {
  set.seed(7L)
  dd <- expand.grid(
    unit = factor(1:12),
    trait = factor(paste0("t", 1:2))
  )
  dd$x <- rep(stats::runif(12), each = 2)
  dd$value <- stats::rnorm(nrow(dd))
  f <- value ~ 0 + trait + I(splines::ns(x, 2))
  parsed <- gllvmTMB:::parse_multi_formula(f)
  expect_false(is.null(environment(parsed$fixed)))
  expect_no_error(stats::model.frame(parsed$fixed, data = dd, na.action = stats::na.pass))
  fit <- expect_no_error(
    gllvmTMB(
      f,
      data = dd,
      unit = "unit",
      trait = "trait",
      family = gaussian()
    )
  )
  expect_s3_class(fit, "gllvmTMB")
})

test_that("I(pkg::fun()) finds knots held in a local variable of the caller (#1967)", {
  set.seed(7L)
  dd <- expand.grid(
    unit = factor(1:12),
    trait = factor(paste0("t", 1:2))
  )
  dd$x <- rep(stats::runif(12), each = 2)
  dd$value <- stats::rnorm(nrow(dd))
  fit_local <- function(dat) {
    knots_1967 <- 0.5
    gllvmTMB(
      value ~ 0 + trait + I(splines::ns(x, knots = knots_1967)),
      data = dat, unit = "unit", trait = "trait", family = gaussian()
    )
  }
  fit <- expect_no_error(fit_local(dd))
  ## Two trait intercepts plus the two basis columns.
  expect_equal(ncol(fit$X_fix), 4L)
})

test_that("the fixed formula is the user's call, not a parsed copy of its text (#1967)", {
  ## A value inlined by bquote() has no exact text form: the text round trip
  ## changed it.
  third <- 1 / 3
  f <- eval(bquote(value ~ 0 + trait + I(x * .(third))))
  fixed <- gllvmTMB:::parse_multi_formula(f)$fixed
  expect_identical(fixed[[3L]][[3L]][[2L]][[3L]], third)
  expect_identical(environment(fixed), environment(f))
})
