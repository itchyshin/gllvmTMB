test_that("extract_call_name() respects max_width including ellipsis (#1893)", {
  long <- paste(rep("a", 40L), collapse = "")
  out <- gllvmTMB:::extract_call_name(long, max_width = 20L)
  expect_lte(nchar(out), 20L)
  expect_equal(nchar(out), 20L)
  expect_identical(substr(out, 18L, 20L), "...")
})