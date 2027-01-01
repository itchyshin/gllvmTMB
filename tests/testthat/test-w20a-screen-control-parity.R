test_that("screen counts truncate non-negative fractions as in Julia", {
  for (arg in c("rare_warn_n", "rare_strong_n", "discordant_warn_n",
                "discordant_strong_n")) {
    control <- function(x) do.call(screen_control, setNames(list(x), arg))
    for (x in list(0, 2L, 10, .Machine$integer.max)) {
      expect_identical(control(x)[[arg]], as.integer(x))
    }
    expect_identical(control(2.9)[[arg]], 2L)
    expect_identical(control(2.5)[[arg]], 2L)
    expect_identical(control(0.01)[[arg]], 0L)
    for (x in list(-1, -0.1, Inf, NaN, NA_real_, .Machine$integer.max + 1,
                   NULL, numeric(), c(1, 2), "2", TRUE)) {
      expect_error(control(x), "Pass one finite count", class = "rlang_error")
    }
  }
})

test_that("screen choices accept NULL and the full default vector, as match.arg does", {
  expect_identical(screen_control()$module, "binomial")
  expect_identical(screen_control()$separation, "none")
  expect_identical(screen_control(module = "bin")$module, "binomial")
  expect_identical(screen_control(separation = "fix")$separation, "fixed")
  # Wrappers that forward the default, or NULL, keep working.
  expect_identical(screen_control(separation = c("none", "fixed"))$separation, "none")
  expect_identical(screen_control(module = NULL)$module, "binomial")
  expect_identical(screen_control(separation = NULL)$separation, "none")
  for (x in list(NA_character_, "", character(), 1L, TRUE, factor("none"),
                 c("fixed", "none"), c("binomial", "binomial"), "unknown")) {
    expect_error(screen_control(module = x), "Pass a single string", class = "rlang_error")
    expect_error(screen_control(separation = x), "Pass a single string", class = "rlang_error")
  }
})

test_that("probability bounds are inclusive and thresholds remain independent", {
  ctl <- screen_control(
    rare_warn_n = 0, rare_strong_n = 0, discordant_warn_n = 2,
    phi_warn = 1, phi_strong = 0, hamming_rate_warn = 0,
    prevalence_warn = c(0, 1), prevalence_strong = c(0.2, 0.8)
  )
  expect_identical(ctl$prevalence_warn, c(0, 1))
  expect_identical(ctl$phi_warn, 1)
  for (arg in c("phi_warn", "phi_strong", "hamming_rate_warn")) {
    for (x in list(-0.1, 1.1, NA_real_, Inf, c(0, 1), "0.5", NULL)) {
      expect_error(do.call(screen_control, setNames(list(x), arg)),
                   "Pass one finite probability")
    }
  }
  for (arg in c("prevalence_warn", "prevalence_strong")) {
    for (x in list(0, c(0, 0), c(1, 0), c(-1, 1), c(0, 2), c(0, NA),
                   c(0, Inf), c("0", "1"), c(0, 0.5, 1))) {
      expect_error(do.call(screen_control, setNames(list(x), arg)),
                   "Pass two probabilities")
    }
  }
  for (x in list(0, -1, NA_real_, Inf, "1", c(1, 2), NULL)) {
    expect_error(screen_control(separation_tolerance = x), "positive value")
  }
})

test_that("screen_table guides invalid requests and preserves table selection", {
  expect_error(screen_table(list()), "Pass the result of")
  tables <- c("summary", "traits", "pairs", "response_dependencies", "units",
              "design", "separation", "recommendations", "settings")
  x <- structure(setNames(lapply(tables, function(key) data.frame(key = key)), tables),
                 class = "gllvmTMB_screen")
  expect_identical(screen_table(x), x$summary)
  expect_identical(screen_table(x, "tra"), x$traits)
  for (key in tables) {
    expect_identical(screen_table(x, key), x[[key]])
  }
  expect_identical(screen_table(x, NULL), x$summary)
  expect_identical(screen_table(x, tables), x$summary)
  for (key in list(1, "", NA_character_, "s", "unknown", c("traits", "pairs"))) {
    expect_error(screen_table(x, key), "Pass a single string", class = "rlang_error")
  }
})

test_that("screen_gllvmTMB explains how to repair invalid inputs before screening", {
  df <- data.frame(value = 1, trait = "a")
  expect_error(screen_gllvmTMB("value", df, binomial()), "Pass a formula")
  expect_error(screen_gllvmTMB(value ~ 1, list(), binomial()), "Pass a data frame")
  expect_error(screen_gllvmTMB(value ~ 1, df, binomial(), control = list()),
               "Use .*screen_control")
  expect_error(screen_gllvmTMB(value ~ 1, df, binomial(), known_groups = list()),
               "Supply a named list")
})
