## Direct helper tests: no model fitting or TMB compilation required.

.odg_fit <- function(expr = NULL) {
  list(offset_expr = expr, formula = y ~ 1)
}

.odg_prepare <- function(expr, data, family_id = 2L, link_id = 0L,
                         family_name = "poisson", trait = NULL) {
  n <- nrow(data)
  gllvmTMB:::gll_prepare_offset(
    offset_expr = expr, data = data, formula_env = environment(),
    family_id_vec = rep_len(family_id, n),
    link_id_vec = rep_len(link_id, n),
    family_per_row = lapply(rep_len(family_name, n), function(x) list(family = x)),
    trait_vec = trait
  )
}

.odg_zi <- function(y, fid, trials = NULL) {
  gllvmTMB:::zi_logit_start(
    y, rep(0L, length(y)), rep(fid, length(y)), trials, 1L
  )
}

test_that("prediction rejects every kind of non-finite offset", {
  predict_offset <- gllvmTMB:::.gllvmTMB_offset_newdata
  fit <- .odg_fit(quote(off))
  for (bad in c(NA_real_, NaN, Inf, -Inf)) {
    data <- data.frame(off = c(0, bad, 2))
    expect_error(predict_offset(fit, data), "non-finite")
    expect_error(predict_offset(fit, data), "First at row 2")
    expect_error(.odg_prepare(quote(off), data), "non-finite")
  }
  data <- data.frame(effort = c(1, 0, 2, 0))
  expect_error(predict_offset(.odg_fit(quote(log(effort))), data),
               "2 non-finite")
  expect_error(predict_offset(.odg_fit(quote(Inf)), data), "4 non-finite")
})

test_that("prediction preserves valid offsets, scalar expansion and empty rows", {
  predict_offset <- gllvmTMB:::.gllvmTMB_offset_newdata
  data <- data.frame(effort = c(1, 2, 4))
  expect_identical(predict_offset(.odg_fit(), data), numeric(3))
  expect_identical(predict_offset(.odg_fit(quote(2L)), data), rep(2, 3))
  expect_equal(predict_offset(.odg_fit(quote(log(effort))), data),
               log(data$effort))
  expect_identical(.odg_prepare(quote(2L), data), rep(2, 3))
  expect_identical(.odg_prepare(NULL, data), numeric(3))

  empty <- data[FALSE, , drop = FALSE]
  expect_identical(predict_offset(.odg_fit(), empty), numeric())
  expect_identical(predict_offset(.odg_fit(quote(2)), empty), numeric())
  expect_identical(predict_offset(.odg_fit(quote(log(effort))), empty), numeric())
  expect_identical(.odg_prepare(quote(2), empty), numeric())
  expect_identical(.odg_prepare(quote(log(effort)), empty), numeric())
})

test_that("prediction requires a data frame even when no offset was fitted", {
  predict_offset <- gllvmTMB:::.gllvmTMB_offset_newdata
  for (bad in list(NULL, list(off = 1), 1:3, matrix(1:3, ncol = 1))) {
    expect_error(predict_offset(.odg_fit(), bad), "data frame")
    expect_error(predict_offset(.odg_fit(quote(off)), bad), "data frame")
  }
})

test_that("offset diagnostics retain missing-column, type and length guards", {
  predict_offset <- gllvmTMB:::.gllvmTMB_offset_newdata
  data <- data.frame(x = 1:3)
  expect_error(predict_offset(.odg_fit(quote(log(effort))), data),
               "missing the offset variable")
  expect_error(predict_offset(.odg_fit(quote(.offset_wide_)), data),
               "per-trait wide form")
  expect_error(predict_offset(.odg_fit(quote(as.character(x))), data),
               "not numeric")
  expect_error(predict_offset(.odg_fit(quote(c(1, 2))), data), "length 2")
  expect_error(.odg_prepare(quote(as.character(x)), data), "must be numeric")
  expect_error(.odg_prepare(quote(c(1, 2)), data), "length 2")
  expect_error(predict_offset(.odg_fit(quote(numeric(0))), data), "length 0")
})

test_that("long and brace-containing offset expressions produce useful errors", {
  predict_offset <- gllvmTMB:::.gllvmTMB_offset_newdata
  data <- data.frame(x = 1:3)
  long_expr <- Reduce(function(a, b) call("+", a, b), rep(list(quote(x)), 60L))
  expect_gt(length(deparse(long_expr)), 1L)
  expect_equal(predict_offset(.odg_fit(long_expr), data), 60 * data$x)
  expect_error(predict_offset(.odg_fit(long_expr), data.frame(z = 1:3)),
               "missing the offset variable")

  long_char <- call("as.character", long_expr)
  expect_error(predict_offset(.odg_fit(long_char), data), "not numeric")
  expect_error(.odg_prepare(long_char, data), "must be numeric")

  braced <- quote({ as.character(x) })
  expect_error(predict_offset(.odg_fit(braced), data), "not numeric")
  expect_error(.odg_prepare(braced, data), "must be numeric")
  expect_error(predict_offset(.odg_fit(quote({ log(missing_effort) })), data),
               "missing the offset variable")
  expect_error(predict_offset(.odg_fit(quote({ c(1, 2) })), data), "length 2")
  expect_error(predict_offset(.odg_fit(quote({ x / 0 })), data), "non-finite")

  ## The underlying condition is a separate source of literal cli braces.
  fails <- quote({ stop("bad exposure {unbound_name}") })
  expect_error(predict_offset(.odg_fit(fails), data), "Could not evaluate")
  expect_error(predict_offset(.odg_fit(fails), data), "bad exposure")
  expect_error(.odg_prepare(fails, data), "could not evaluate")
  expect_error(.odg_prepare(fails, data), "bad exposure")

  unmatched <- quote(stop("bad exposure {"))
  expect_error(predict_offset(.odg_fit(unmatched), data), "bad exposure")
  expect_error(.odg_prepare(unmatched, data), "bad exposure")
})

test_that("training offset family gates retain zero and cloglog exceptions", {
  data <- data.frame(off = c(0, 2))
  expect_equal(.odg_prepare(quote(off), data, c(0L, 2L),
                            family_name = c("gaussian", "poisson")), c(0, 2))
  expect_equal(.odg_prepare(quote(off), data, 1L, 2L, "binomial"), c(0, 2))
  expect_error(.odg_prepare(quote(off), data, 1L, 0L, "binomial"),
               "count families")
  expect_error(.odg_prepare(quote(off), data, 0L, 0L, "gaussian",
                            c("a", "trait{literal}")), "gaussian")
  expect_error(.odg_prepare(quote(off), data, 0L, 0L, "gaussian",
                            c("a", "trait{literal}")), "trait")
})

test_that("dispersion maps reject empty, non-logical and missing family masks", {
  map <- gllvmTMB:::dispersion_trait_map
  for (bad in list(NULL, logical(), 1L, c(1, 0), "TRUE", NA,
                   c(TRUE, NA), list(TRUE), matrix(TRUE, 1, 1))) {
    expect_error(map(bad), "family_mask")
  }
})

test_that("dispersion maps reject invalid user pins before recycling", {
  map <- gllvmTMB:::dispersion_trait_map
  family <- c(TRUE, FALSE, TRUE)
  for (bad in list(logical(), TRUE, c(TRUE, FALSE), rep(FALSE, 4),
                   c(1L, 0L, 1L), c(TRUE, NA, FALSE),
                   rep("FALSE", 3), matrix(FALSE, 3, 1))) {
    expect_error(map(family, bad), "user_pin_mask")
  }
  expect_error(map(family, FALSE), "same length")
  ## A missing pin on an already excluded trait is still malformed input.
  expect_error(map(c(TRUE, FALSE), c(FALSE, NA)), "user_pin_mask")
})

test_that("valid dispersion maps preserve identity, pinning and dense levels", {
  map <- gllvmTMB:::dispersion_trait_map
  expect_null(map(TRUE))
  expect_null(map(c(TRUE, TRUE), c(FALSE, FALSE)))
  expect_null(map(c(a = TRUE, b = TRUE)))

  mixed <- map(c(TRUE, FALSE, TRUE, TRUE), c(FALSE, FALSE, TRUE, FALSE))
  expect_true(is.factor(mixed))
  expect_identical(as.integer(mixed), c(1L, NA_integer_, NA_integer_, 2L))
  expect_identical(levels(mixed), c("1", "2"))
  expect_identical(map(c(TRUE, FALSE, TRUE)), factor(c(1L, NA_integer_, 2L)))
  expect_identical(map(c(TRUE, TRUE), c(TRUE, FALSE)),
                   factor(c(NA_integer_, 1L)))
  pinned <- map(c(FALSE, FALSE))
  expect_true(is.factor(pinned))
  expect_true(all(is.na(pinned)))
  expect_length(levels(pinned), 0L)
  expect_identical(map(c(TRUE, TRUE), c(TRUE, TRUE)), pinned)
})

test_that("trait family masks require aligned rows and a valid trait count", {
  mask <- gllvmTMB:::dispersion_trait_family_mask
  expect_error(mask(0:1, 5L, 5L, 2L), "same length")
  expect_error(mask(0L, c(5L, 2L), 5L, 2L), "same length")
  for (bad in list(NULL, numeric(), NA_integer_, NaN, Inf, -Inf, -1L,
                   1.5, c(1L, 2L), "2", TRUE, matrix(2L, 1, 1),
                   .Machine$integer.max + 1)) {
    expect_error(mask(0L, 5L, 5L, bad), "n_traits")
  }
  expect_identical(mask(integer(), integer(), 5L, 0L), logical())
  expect_identical(mask(integer(), integer(), 5L, 3L), rep(FALSE, 3))
  expect_identical(mask(0L, 5L, 5L, 2), c(TRUE, FALSE))
})

test_that("trait family masks accept integer and double whole-number IDs", {
  mask <- gllvmTMB:::dispersion_trait_family_mask
  trait <- c(0L, 1L, 1L, 2L, NA_integer_)
  family <- c(5L, 2L, 15L, 4L, 5L)
  expected <- c(TRUE, TRUE, FALSE)
  for (ids in list(trait, as.double(trait))) {
    expect_identical(mask(ids, family, c(5L, 15L), 3L), expected)
    expect_identical(mask(ids, as.double(family), c(5, 15), 3), expected)
  }
})

test_that("trait family masks reject malformed identifier vectors", {
  mask <- gllvmTMB:::dispersion_trait_family_mask
  for (bad in list(TRUE, FALSE, "0", 0.5, Inf, -Inf,
                   matrix(0L, 1, 1), list(0L), factor("0"))) {
    expect_error(mask(bad, 5L, 5L, 2L), "trait_id")
  }
  for (bad in list(TRUE, "5", 5.5, Inf, -Inf,
                   matrix(5L, 1, 1), list(5L), factor("5"))) {
    expect_error(mask(0L, bad, 5L, 2L), "family_id_vec")
    expect_error(mask(0L, 5L, bad, 2L), "fids")
  }
})

test_that("trait family masks ignore missing trait identifiers", {
  mask <- gllvmTMB:::dispersion_trait_family_mask
  trait <- c(0L, NA_integer_, 1L, 1L, 2L, NA_integer_)
  family <- c(2L, 5L, 5L, 2L, 15L, 15L)
  expect_identical(mask(trait, family, c(5L, 15L), 4L),
                   c(FALSE, TRUE, TRUE, FALSE))
  expect_identical(mask(trait, family, 5L, 4L),
                   c(FALSE, TRUE, FALSE, FALSE))
  expect_identical(mask(c(NA_integer_, NA_integer_), c(5L, 5L), 5L, 2L),
                   c(FALSE, FALSE))
  ## A missing trait must not inject a synthetic NA family into every subset.
  expect_identical(mask(c(0L, NA_integer_), c(2L, 5L), NA_integer_, 2L),
                   c(FALSE, FALSE))
})

test_that("missing family identifiers never activate dispersion parameters", {
  mask <- gllvmTMB:::dispersion_trait_family_mask
  expect_identical(mask(0:1, c(NA_integer_, 5L), NA_integer_, 2L),
                   c(FALSE, FALSE))
  expect_identical(mask(0:1, c(NA_integer_, 5L), c(NA_integer_, 5L), 2L),
                   c(FALSE, TRUE))
  expect_identical(mask(c(0, 1), c(NaN, 5), c(NaN, 5), 2),
                   c(FALSE, TRUE))
})

test_that("ZI count starts use only finite responses and preserve the estimator", {
  y <- c(0, 0, 3, 5)
  contaminated <- c(NA_real_, 0, NaN, 0, 3, Inf, 5, -Inf)
  for (fid in c(17L, 18L)) {
    pc <- if (fid == 17L) exp(-mean(y)) else
      stats::dnbinom(0, size = 1, mu = mean(y))
    expected <- stats::qlogis((mean(y == 0) - pc) / (1 - pc))
    expect_equal(.odg_zi(y, fid), expected)
    expect_equal(.odg_zi(contaminated, fid), expected)
    expect_equal(.odg_zi(c(NA_real_, NaN, Inf, -Inf), fid),
                 stats::qlogis(0.1))
  }
})

test_that("ZI binomial starts filter responses and trials together", {
  y <- c(0, 0, 3, 5)
  trials <- c(5, 6, 7, 8)
  pbar <- sum(y) / sum(trials)
  pc <- (1 - pbar)^mean(trials)
  expected <- stats::qlogis((mean(y == 0) - pc) / (1 - pc))
  expect_equal(.odg_zi(y, 19L, trials), expected)

  bad_y <- c(NA_real_, 0, NaN, 0, 3, Inf, 5, -Inf, 9, 8, 7, 6, 5)
  bad_n <- c(100, 5, 100, 6, 7, 100, 8, 100, NA_real_, NaN, Inf, 0, -1)
  expect_equal(.odg_zi(bad_y, 19L, bad_n), expected)
  expect_equal(.odg_zi(c(0, 1, 2, 3, 4), 19L, c(0, -1, NA, NaN, Inf)),
               stats::qlogis(0.1))
  expect_equal(.odg_zi(c(NA_real_, Inf), 19L, c(2, 2)), stats::qlogis(0.1))
})

test_that("masked ZI rows cannot select the observed family's estimator", {
  start <- gllvmTMB:::zi_logit_start
  y <- c(0, 0, 3, 5)
  trials <- c(5, 6, 7, 8)
  for (fid in c(17L, 18L, 19L)) {
    expected <- .odg_zi(y, fid, trials)
    for (masked_fid in setdiff(c(17L, 18L, 19L), fid)) {
      actual <- start(c(NA_real_, y), rep(0, 5),
                      c(masked_fid, rep(fid, 4)), c(100, trials), 1L)
      expect_equal(actual, expected)
    }
  }
  ## An unusable binomial row must not select the binomial estimator either.
  expect_equal(start(c(1, y), rep(0L, 5), c(19L, rep(17L, 4)),
                     c(0, rep(NA_real_, 4)), 1L), .odg_zi(y, 17L))
})

test_that("ZI invalid moments fall back safely and boundary starts remain bounded", {
  neutral <- stats::qlogis(0.1)
  lower <- stats::qlogis(0.02)
  upper <- stats::qlogis(0.8)
  for (fid in c(17L, 18L)) {
    expect_no_warning(value <- .odg_zi(c(-5, 0, 1), fid))
    expect_equal(value, neutral)
    expect_equal(.odg_zi(c(0, 0, 0), fid), lower)
    expect_equal(.odg_zi(c(1, 2, 3), fid), lower)
    expect_equal(.odg_zi(c(rep(0, 99), 10000), fid), upper)
  }
  expect_equal(.odg_zi(c(-3, 0), 19L, c(2, 2)), neutral)
  expect_equal(.odg_zi(c(4, 5), 19L, c(2, 2)), neutral)
  expect_equal(.odg_zi(c(1, 2), 19L, c(1, 2)), lower)
  expect_equal(.odg_zi(c(0, 0), 19L, c(1, 2)), lower)
  expect_equal(.odg_zi(c(1, 1), 19L, rep(.Machine$double.xmax, 2)), neutral)
  expect_equal(.odg_zi(rep(.Machine$double.xmax, 2), 19L, c(1, 1)), neutral)
})

test_that("ZI starts isolate masked, non-ZI and absent traits", {
  start <- gllvmTMB:::zi_logit_start
  y <- c(0, 0, 3, 5, NA_real_, Inf, 0, 3, 100, 100)
  trait <- c(0L, 0L, 0L, 0L, 1L, 1L, 2L, 2L, 3L, NA_integer_)
  family <- c(rep(17L, 4), 18L, 18L, 19L, 19L, 2L, 17L)
  trials <- c(rep(NA_real_, 6), 4, 4, NA_real_, NA_real_)
  actual <- start(y, trait, family, trials, 5L)
  expect_length(actual, 5L)
  expect_true(all(is.finite(actual)))
  expect_equal(actual[1], .odg_zi(c(0, 0, 3, 5), 17L))
  expect_equal(actual[3], .odg_zi(c(0, 3), 19L, c(4, 4)))
  expect_equal(actual[c(2, 4, 5)], rep(stats::qlogis(0.1), 3))
  expect_identical(start(numeric(), integer(), integer(), numeric(), 0L),
                   numeric())
  expect_equal(start(numeric(), integer(), integer(), numeric(), 2L),
               rep(stats::qlogis(0.1), 2))
})
