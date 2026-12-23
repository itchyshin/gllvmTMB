test_that("rank-selection results saved before saturation was tracked still print", {
  fit <- structure(
    list(
      criterion = "BIC",
      selected_d = 1L,
      table = data.frame(
        d = 1:2, npar = c(5L, 7L), logLik = c(-10, -10),
        aic = c(30, 34), bic = c(32, 37), aicc = c(34, 42),
        converged = TRUE, pd_hessian = TRUE, error = NA_character_
      )
    ),
    class = "gllvmTMB_select_lv"
  )

  legacy_output <- paste(capture.output(print(fit)), collapse = "\n")
  expect_match(legacy_output, "selected d = 1", fixed = TRUE)
  expect_false(grepl("saturated", legacy_output, fixed = TRUE))

  fit$table$rank_saturated <- c(FALSE, TRUE)
  current_output <- paste(capture.output(print(fit)), collapse = "\n")
  expect_match(current_output, "pdHess saturated", fixed = TRUE)
  expect_match(current_output, "Rank-saturated (logLik tied to a smaller d): 2",
               fixed = TRUE)
})
