test_that("the BFGS advice excludes zero-inflated families (#1808)", {
  rd <- test_path("..", "..", "man", "gllvmTMBcontrol.Rd")
  skip_if_not(file.exists(rd))
  help_text <- paste(readLines(rd), collapse = " ")
  expect_match(help_text, "does not help zero-inflated families", fixed = TRUE)
  expect_match(help_text, "min_random_curvature", fixed = TRUE)
})
