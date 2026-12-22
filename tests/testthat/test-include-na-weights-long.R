# refs #2051. Long-format miss_control(response = "include") keeps
# NA-response rows. A non-finite weight that sits only on those rows is
# not an observed cell: drop mode never validates it. Include mode replaces it
# with 1, which is also a valid binomial trial count and keeps unit weights
# unit. An NA weight on an observed response still aborts.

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

test_that("include mode replaces non-finite weights that sit only on NA responses", {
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
  expect_equal(out$weights[c(1, 2)], c(1, 1))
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
  expect_equal(out$weights[1], 1)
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
  df_cc <- droplevels(df[-(1:2), , drop = FALSE])
  fit_cc <- .na_weight_long_fit(df_cc, rep(1, nrow(df_cc)))

  expect_equal(fit_inc$tmb_data$weights_i[c(1, 2)], c(1, 1))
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

test_that("binomial trial counts may be non-finite on NA responses, in every entry point", {
  set.seed(2051)
  n <- 30L
  trials <- matrix(sample(4:9, 2L * n, replace = TRUE), n, 2L)
  Y <- matrix(stats::rbinom(2L * n, trials, 0.4), n, 2L,
    dimnames = list(paste0("s", seq_len(n)), c("a", "b")))
  Y[1, ] <- NA
  include <- miss_control(response = "include")
  df <- data.frame(
    site = factor(rep(rownames(Y), 2L), levels = rownames(Y)),
    trait = factor(rep(c("a", "b"), each = n)),
    value = as.vector(Y)
  )
  fit <- function(w, data = df, formula = value ~ 0 + trait) {
    suppressMessages(gllvmTMB(
      formula, data = data, weights = w, unit = "site", family = binomial(),
      missing = include, silent = TRUE, control = .na_weight_long_ctrl()
    ))
  }
  w_one <- as.numeric(trials)
  w_one[is.na(df$value)] <- 1
  ref <- fit(w_one)
  w_bad <- as.numeric(trials)
  w_bad[is.na(df$value)] <- c(NA, Inf)
  expect_equal(fit(w_bad)$opt$objective, ref$opt$objective, tolerance = 1e-10)

  ## A bad trial count on an observed response is still refused.
  w_obs <- w_bad
  w_obs[2] <- NA
  expect_error(fit(w_obs), "finite at observed cells")
  w_obs[2] <- 0
  expect_error(fit(w_obs), "must be positive and finite")

  ## traits(): one weight per row of the wide data.
  wide <- data.frame(site = factor(rownames(Y), levels = rownames(Y)), Y)
  fit_traits <- function(w) fit(w, data = wide, formula = traits(a, b) ~ 1)
  w_row <- trials[, 1] + 9
  expect_equal(
    fit_traits(replace(w_row, 1L, NA))$opt$objective,
    fit_traits(replace(w_row, 1L, 1))$opt$objective,
    tolerance = 1e-10
  )
  expect_error(fit_traits(replace(w_row, 2L, NA)), "finite at observed cells")

  ## gllvmTMB_wide(): a matrix of trial counts, NA where Y is NA.
  w_mat <- trials
  w_mat[is.na(Y)] <- NA
  fit_mat <- function(...) {
    suppressMessages(suppressWarnings(gllvmTMB_wide(
      Y, weights = w_mat, family = binomial(), d = 1L, silent = TRUE,
      control = .na_weight_long_ctrl(), ...
    )))
  }
  expect_equal(
    fit_mat(missing = include)$opt$objective,
    fit_mat()$opt$objective,
    tolerance = 1e-6
  )
})
