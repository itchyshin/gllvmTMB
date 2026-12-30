## #2132: an `est` column already in `newdata` shadowed the computed values.

test_that("forecast_temporal() replaces an incoming est column", {
  data <- expand.grid(
    series = c("s1", "s2"), occasion = 1:3, trait = c("t1", "t2", "t3"),
    KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE
  )
  data$value <- with(data, as.numeric(factor(trait)) / 4 +
    as.numeric(factor(series)) / 5 + occasion / 10 +
    c(0.03, -0.02, 0.01)[occasion])
  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = occasion),
    data = data, unit = "series", family = gaussian(), silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  ))
  future <- expand.grid(
    series = c("s1", "s2"), occasion = 4:5, trait = c("t1", "t2", "t3"),
    KEEP.OUT.ATTRS = FALSE, stringsAsFactors = FALSE
  )
  expect_no_message(
    ref <- forecast_temporal(fit, future, se.fit = TRUE),
    class = "gllvmTMB_newdata_est_replaced"
  )
  expect_message(
    out <- forecast_temporal(fit, cbind(est = 999, future), se.fit = TRUE),
    class = "gllvmTMB_newdata_est_replaced"
  )
  expect_identical(out, ref)
})

test_that("predict() replaces an incoming est column, so calls can be chained", {
  set.seed(2132)
  d <- expand.grid(site = factor(1:30), trait = factor(c("a", "b")))
  d$x <- stats::rnorm(30)[as.integer(d$site)]
  d$value <- stats::rpois(nrow(d), exp(0.3 + 0.4 * d$x))
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + (0 + trait):x, data = d, unit = "site",
    family = poisson(), silent = TRUE
  )))
  nd <- d[1:8, c("site", "trait", "x")]
  for (type in c("link", "response")) {
    ref <- suppressMessages(predict(fit, newdata = nd, type = type))
    expect_message(
      out <- predict(fit, newdata = cbind(est = 5, nd), type = type),
      class = "gllvmTMB_newdata_est_replaced"
    )
    expect_identical(out, ref)
    ## The output of one call is valid newdata for the next.
    expect_identical(
      suppressMessages(predict(fit, newdata = ref, type = type)), ref
    )
  }
  eta <- drop(stats::model.matrix(~ 0 + trait + trait:x, nd) %*%
    gllvmTMB:::.gllvmTMB_b_fix_values(fit))
  expect_equal(out$est, unname(exp(eta)), tolerance = 1e-8)
})
