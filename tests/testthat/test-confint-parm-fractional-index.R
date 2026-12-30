# confint() parm tokens: index components must be whole numbers.
# as.integer("1.9") truncates to 1, so a token such as "Lambda:1.9,1"
# silently selected Lambda[1, 1] instead of being rejected. The three
# index parsers now validate the number before coercing it.

test_that("Lambda selectors reject fractional indices", {
  expect_identical(
    unname(gllvmTMB:::.parse_lambda_parm("Lambda:2,1", n_traits = 3L, K = 2L)),
    matrix(c(2L, 1L), nrow = 1L)
  )
  expect_error(
    gllvmTMB:::.parse_lambda_parm("Lambda:1.9,1", n_traits = 3L, K = 2L),
    "must be integers"
  )
  expect_error(
    gllvmTMB:::.parse_lambda_parm("Lambda:1,1.5;2,1", n_traits = 3L, K = 2L),
    "must be integers"
  )
  ## Scientific notation of a whole number is still a whole number.
  expect_identical(
    unname(gllvmTMB:::.parse_lambda_parm("Lambda:1e0,2", n_traits = 3L, K = 2L)),
    matrix(c(1L, 2L), nrow = 1L)
  )
})

test_that("per-trait bracket selectors reject fractional indices", {
  traits <- c("a", "b", "c")
  expect_identical(
    gllvmTMB:::.parse_pertrait_parm("communality:[2]", "communality", traits),
    2L
  )
  expect_error(
    gllvmTMB:::.parse_pertrait_parm("communality:[1.9]", "communality", traits),
    "must be integers"
  )
  expect_error(
    gllvmTMB:::.parse_pertrait_parm("communality:[1,2.5]", "communality", traits),
    "must be integers"
  )
})

test_that("rho pair selectors reject fractional indices", {
  traits <- c("a", "b", "c")
  ok <- gllvmTMB:::.parse_rho_parm("rho:unit:1,2", traits)
  expect_identical(ok$tier, "unit")
  expect_error(
    gllvmTMB:::.parse_rho_parm("rho:unit:1.9,2", traits),
    "must be integers"
  )
  expect_error(
    gllvmTMB:::.parse_rho_parm("rho:unit:1,2.2;2,3", traits),
    "must be integers"
  )
})
