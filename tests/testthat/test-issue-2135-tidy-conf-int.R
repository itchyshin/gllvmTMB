## #2135: tidy(conf.int = TRUE) dropped the interval request without a message
## for ordinal cutpoints and random-effect parameters.

test_that("tidy(conf.int = TRUE) gives NA limits and a warning beyond fixed effects", {
  skip_on_cran()
  set.seed(2025)
  n <- 300L
  tn <- c("a", "b")
  ys <- sapply(1:2, function(t) stats::rnorm(n, c(0.3, -0.1)[t]))
  y_a <- 1L + (ys[, 1] > 0) + (ys[, 1] > 0.7) + (ys[, 1] > 1.4)
  y_b <- 1L + (ys[, 2] > 0) + (ys[, 2] > 0.5)
  df <- data.frame(
    individual = factor(rep(seq_len(n), each = 2)),
    trait = factor(rep(tn, n), levels = tn),
    value = c(t(cbind(y_a, y_b)))
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + unique(0 + trait | individual), data = df,
    unit = "individual", family = ordinal_probit()
  )))
  for (eff in c("cutpoint", "ran_pars")) {
    expect_no_warning(
      ref <- tidy(fit, effects = eff),
      class = "gllvmTMB_tidy_interval_unavailable"
    )
    expect_named(ref, c("term", "estimate"))
    expect_gt(nrow(ref), 0L)
    expect_warning(
      out <- tidy(fit, effects = eff, conf.int = TRUE, conf.level = 0.9),
      class = "gllvmTMB_tidy_interval_unavailable"
    )
    expect_named(out, c("term", "estimate", "conf.low", "conf.high"))
    expect_equal(out[c("term", "estimate")], ref)
    expect_identical(out$conf.low, rep(NA_real_, nrow(ref)))
    expect_identical(out$conf.high, rep(NA_real_, nrow(ref)))
  }
  expect_no_warning(
    tidy(fit, effects = "fixed", conf.int = TRUE),
    class = "gllvmTMB_tidy_interval_unavailable"
  )
})

test_that("an empty tidy table keeps the interval columns without a warning", {
  empty <- data.frame(term = character(0), estimate = numeric(0))
  expect_no_warning(
    out <- gllvmTMB:::.gllvmTMB_tidy_na_interval(empty, TRUE, "cutpoint")
  )
  expect_named(out, c("term", "estimate", "conf.low", "conf.high"))
  expect_identical(
    gllvmTMB:::.gllvmTMB_tidy_na_interval(empty, FALSE, "cutpoint"), empty
  )
})
