# refs #2051. Long-format miss_control(response = "include") keeps
# NA-response rows. A non-finite weight that sits only on those rows is
# not an observed cell: drop mode never validates it, and the wide include
# path writes 0 on masked cells before the finite check. An NA weight on
# an observed response still aborts.

.na_weight_long_df <- function() {
  set.seed(1)
  df <- data.frame(
    site = factor(rep(seq_len(30), each = 2)),
    trait = factor(rep(c("a", "b"), 30)),
    value = stats::rnorm(60)
  )
  df$value[c(1, 2)] <- NA_real_
  df
}

.na_weight_long_ctrl <- function() {
  gllvmTMBcontrol(n_init = 1L, se = FALSE, init_jitter = 0)
}

.na_weight_long_fit <- function(data, weights, missing = NULL) {
  args <- list(
    formula = value ~ 0 + trait,
    data = data,
    weights = weights,
    trait = "trait",
    unit = "site",
    family = gaussian(),
    silent = TRUE,
    control = .na_weight_long_ctrl()
  )
  if (!is.null(missing)) args$missing <- missing
  suppressMessages(do.call(gllvmTMB, args))
}

test_that("include mode zeros non-finite weights that sit only on NA responses", {
  df <- .na_weight_long_df()
  w <- rep(1, nrow(df))
  w[1] <- NA_real_
  w[2] <- Inf
  out <- suppressMessages(gllvmTMB:::drop_missing_response_rows(
    value ~ 0 + trait,
    data = df,
    weights = w,
    missing = miss_control(response = "include")
  ))
  expect_equal(out$weights[c(1, 2)], c(0, 0))
  expect_equal(out$weights[-(1:2)], rep(1, 58))
  expect_equal(out$is_y_observed[c(1, 2)], c(0L, 0L))
  expect_equal(
    gllvmTMB:::normalise_weights(out$weights, "long", nrow(out$data)),
    out$weights
  )

  ## A finite weight on an NA-response row is not rewritten.
  w_finite <- rep(1, nrow(df))
  w_finite[1] <- 3
  out_finite <- suppressMessages(gllvmTMB:::drop_missing_response_rows(
    value ~ 0 + trait,
    data = df,
    weights = w_finite,
    missing = miss_control(response = "include")
  ))
  expect_equal(out_finite$weights[1], 3)

  ## Drop mode still removes the NA-response rows and their weights.
  out_drop <- suppressMessages(gllvmTMB:::drop_missing_response_rows(
    value ~ 0 + trait,
    data = df,
    weights = w
  ))
  expect_equal(length(out_drop$weights), 58L)
  expect_true(all(is.finite(out_drop$weights)))
  expect_equal(out_drop$n_dropped, 2L)
})

test_that("include mode still aborts when an NA weight sits on an observed response", {
  df <- .na_weight_long_df()
  w <- rep(1, nrow(df))
  w[1] <- NA_real_
  w[3] <- NA_real_
  out <- suppressMessages(gllvmTMB:::drop_missing_response_rows(
    value ~ 0 + trait,
    data = df,
    weights = w,
    missing = miss_control(response = "include")
  ))
  expect_equal(out$weights[1], 0)
  expect_true(is.na(out$weights[3]))
  expect_error(
    gllvmTMB:::normalise_weights(out$weights, "long", nrow(out$data)),
    regexp = "finite at observed cells"
  )
  expect_error(
    .na_weight_long_fit(
      df, w, missing = miss_control(response = "include")
    ),
    regexp = "finite at observed cells"
  )
})

test_that("include mode with NA weights only on NA responses matches drop mode", {
  df <- .na_weight_long_df()
  w <- rep(1, nrow(df))
  w[c(1, 2)] <- NA_real_
  fit_drop <- .na_weight_long_fit(df, w)
  fit_inc <- .na_weight_long_fit(
    df, w, missing = miss_control(response = "include")
  )
  df_cc <- df[-(1:2), , drop = FALSE]
  fit_cc <- .na_weight_long_fit(df_cc, rep(1, nrow(df_cc)))

  expect_equal(fit_inc$tmb_data$weights_i[c(1, 2)], c(0, 0))
  expect_equal(fit_inc$tmb_data$is_y_observed[c(1, 2)], c(0L, 0L))
  expect_equal(fit_inc$tmb_data$weights_i[-(1:2)], rep(1, 58))
  expect_equal(
    as.numeric(stats::logLik(fit_inc)),
    as.numeric(stats::logLik(fit_drop)),
    tolerance = 1e-8
  )
  expect_equal(
    as.numeric(stats::logLik(fit_inc)),
    as.numeric(stats::logLik(fit_cc)),
    tolerance = 1e-8
  )
  expect_equal(
    unname(fit_inc$opt$par),
    unname(fit_cc$opt$par),
    tolerance = 1e-5
  )
})
