## cursor-cloud-1128: coverage for R/normalise-lambda-constraint.R validation paths.

test_that(".normalise_lambda_constraint_names() maps canonical names to internal slots", {
  norm <- gllvmTMB:::.normalise_lambda_constraint_names
  out <- norm(list(unit = matrix(0, 2, 2), unit_obs = matrix(0, 1, 1)))
  expect_identical(names(out), c("B", "W"))
})

test_that(".normalise_lambda_constraint_names() keeps legacy B/W with a one-shot warning", {
  norm <- gllvmTMB:::.normalise_lambda_constraint_names
  opt <- "gllvmTMB.warned_lambda_constraint_B"
  withr::local_options(stats::setNames(list(FALSE), opt))
  expect_warning(names(norm(list(B = diag(2)))), class = "lifecycle_warning_deprecated")
  expect_silent(norm(list(B = diag(2))))
})

test_that(".normalise_lambda_constraint_names() refuses non-list input", {
  expect_error(
    gllvmTMB:::.normalise_lambda_constraint_names("not a list"),
    "must be a list"
  )
})

test_that(".normalise_lambda_constraint_names() requires named elements", {
  expect_error(
    gllvmTMB:::.normalise_lambda_constraint_names(list(diag(2))),
    "must be named"
  )
  expect_error(
    gllvmTMB:::.normalise_lambda_constraint_names(list(unit = diag(2), diag(3))),
    "must be named"
  )
})

test_that(".normalise_lambda_constraint_names() passes phy and spde through", {
  m <- matrix(0, 1, 1)
  out <- gllvmTMB:::.normalise_lambda_constraint_names(
    list(phy = m, spde = m)
  )
  expect_identical(names(out), c("phy", "spde"))
})

test_that(".normalise_lambda_constraint_names() returns NULL for NULL input", {
  expect_null(gllvmTMB:::.normalise_lambda_constraint_names(NULL))
})