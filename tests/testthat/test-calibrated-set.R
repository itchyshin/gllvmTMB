test_that("experimental set bookkeeping preserves holes and missing points", {
  grid <- c(0, .25, .5, .75, 1)
  s <- gllvmTMB:::.calibrated_components(grid, c(TRUE, FALSE, NA, FALSE, TRUE))
  expect_identical(s$status, "partial_set")
  expect_equal(unname(s$components), matrix(c(0,.125,.875,1),2,byrow=TRUE))
  expect_identical(gllvmTMB:::.calibrated_components(grid, rep(TRUE,5))$status, "full_range")
  expect_identical(gllvmTMB:::.calibrated_components(grid, rep(FALSE,5))$status, "empty_set")
  expect_error(gllvmTMB:::.calibrated_components(c(.1, 1), c(TRUE, TRUE)), "including 0 and 1")
})


test_that("exact zero and an unknown fitted fraction have distinct states", {
  status <- gllvmTMB:::.calibrated_fit_status
  expect_identical(status(0, "ok"), "undefined_fraction")
  expect_identical(status(.1, "uncertified_fraction"), "unresolved_fit")
  expect_null(status(.1, "ok"))
  d <- gllvmTMB:::.calibrated_components(seq(0, 1, .25), c(TRUE,FALSE,FALSE,FALSE,TRUE))
  expect_identical(d$status, "resolved_set")
  expect_equal(nrow(d$components), 2L)
})
