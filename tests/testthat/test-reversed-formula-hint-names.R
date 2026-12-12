test_that("reversed formula hints select and quote the response name", {
  d <- data.frame(y = factor("a"), count = 1)
  err <- tryCatch(.gllvmTMB_abort_all_response_rows_missing(0 + y ~ 1, d, "y"),
                  error = identity)
  expect_match(conditionMessage(err), "count ~ 0 \\+ y")

  d <- data.frame(trait = factor("a"), check.names = FALSE)
  d[["count per site"]] <- 1
  err <- tryCatch(.gllvmTMB_abort_all_response_rows_missing(0 + trait ~ 1, d),
                  error = identity)
  expect_match(conditionMessage(err), "`count per site` ~ 0 \\+ trait")
})
