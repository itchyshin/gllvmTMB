test_that("all mixed-family entry points reject invalid family counts with guidance", {
  invalid <- list(
    NULL, NA, NA_integer_, NaN, Inf, -Inf, TRUE, "3", "5", factor("3"),
    list(3L), matrix(3L), 3 + 0i, numeric(), integer(), 3.5, 5.01,
    0L, -3L, 4L, 6L, c(5L, 3L), c(3L, 3L), c(3L, NA), c(3L, 5L, 3L),
    c(3, 5)
  )
  for (entry in list(.build_mixed_family_fixture, load_mixed_family_fixture,
                     fit_mixed_family_fixture)) {
    for (x in invalid) {
      err <- expect_error(entry(x), "n_families.*single integer")
      expect_match(conditionMessage(err), "Use .*n_families = 3L.*n_families = 5L")
    }
  }
})

test_that("invalid seeds fail before the builder changes the RNG", {
  set.seed(42)
  before <- .Random.seed
  for (x in list(NULL, NA, NA_real_, NaN, Inf, -Inf, FALSE, "42", factor("1"),
                 list(1L), matrix(1L), 1 + 0i, numeric(), 1:2, 0.5, -1.5,
                 2^31, -2^31)) {
    err <- expect_error(.build_mixed_family_fixture(seed = x),
                        "seed.*single finite integer")
    expect_match(conditionMessage(err), "Use .*seed = 20260517L")
  }
  expect_identical(.Random.seed, before)
})

test_that("only the exact default selects three families implicitly", {
  for (entry in list(.build_mixed_family_fixture, load_mixed_family_fixture)) {
    three <- entry(3L)
    expect_identical(entry()$data, three$data)
    expect_identical(entry(c(3L, 5L))$truth, three$truth)
    for (n in c(3L, 5L)) {
      fixture <- entry(n)
      fresh <- .build_mixed_family_fixture(n)
      expect_equal(fixture$data$value, fresh$data$value, tolerance = 1e-12)
      expect_identical(fixture$truth, fresh$truth)
      expect_identical(length(fixture$family_list), n)
      expect_identical(fixture$truth$seed, 20260517L)
      expect_identical(entry(as.double(n))$data, fixture$data)
      expect_identical(entry(as.double(n))$truth, fixture$truth)
      expect_identical(attr(fixture$family_list, "family_var"), "family")
    }
  }
})

test_that("whole numeric seeds reproduce integer draws and retain their type", {
  for (seed in c(-1, 0, 42, .Machine$integer.max)) {
    fixture <- .build_mixed_family_fixture(seed = seed)
    expect_identical(fixture$truth$seed, seed)
    expect_identical(fixture$data,
                     .build_mixed_family_fixture(seed = as.integer(seed))$data)
  }
  expect_false(identical(.build_mixed_family_fixture(seed = 1L)$data$value,
                         .build_mixed_family_fixture(seed = 2L)$data$value))
})

test_that("invalid fixture dimensions explain how to rebuild the cache", {
  testthat::local_mocked_bindings(
    load_mixed_family_fixture = function(...) list(truth = list(d_B = 3L)),
    .package = "gllvmTMB"
  )
  err <- expect_error(fit_mixed_family_fixture(), "Unsupported d_B")
  expect_match(conditionMessage(err), "Rebuild the fixture cache")
})

test_that("fit failures identify the selected fixture and suggest a diagnostic", {
  testthat::local_mocked_bindings(
    gllvmTMB = function(...) list(opt = list(convergence = 1L)),
    .package = "gllvmTMB"
  )
  err <- expect_error(fit_mixed_family_fixture(), "3-family.*failed to converge")
  expect_match(conditionMessage(err), "Refit with .*gllvmTMB")
  expect_error(fit_mixed_family_fixture(5), "5-family.*failed to converge")
})
