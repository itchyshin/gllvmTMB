## cursor-cloud-1128: focused coverage for R/utils.R,
## R/dispersion-trait-map.R, and R/two-stage.R (block_V validation).

test_that("safe_deparse returns one collapsed string for a call", {
  expr <- quote(latent(0 + trait | site, d = 2))
  out <- gllvmTMB:::safe_deparse(expr)
  expect_type(out, "character")
  expect_length(out, 1L)
  expect_equal(out, paste(deparse(expr, width.cutoff = 500L), collapse = " "))
})

test_that("extract_call_name truncates labels wider than max_width", {
  sym <- as.name(paste0("trait_", paste(rep("x", 120L), collapse = "")))
  out <- gllvmTMB:::extract_call_name(sym, max_width = 24L)
  expect_lte(nchar(out), 26L)
  expect_match(out, "\\.\\.\\.$")
})

test_that("extract_call_name deparses call objects", {
  call <- quote(foo(bar = 1))
  out <- gllvmTMB:::extract_call_name(call, max_width = 80L)
  expect_match(out, "foo")
  expect_match(out, "bar")
})

test_that("ggplot2_installed matches requireNamespace", {
  expect_identical(
    gllvmTMB:::ggplot2_installed(),
    requireNamespace("ggplot2", quietly = TRUE)
  )
})

test_that("dispersion_trait_map returns NULL when all traits are free and unpinned", {
  mask <- c(TRUE, TRUE, TRUE)
  expect_null(gllvmTMB:::dispersion_trait_map(mask))
})

test_that("dispersion_trait_map pins traits outside the family mask", {
  mask <- c(TRUE, FALSE, TRUE)
  m <- gllvmTMB:::dispersion_trait_map(mask)
  expect_s3_class(m, "factor")
  expect_equal(as.integer(m), c(1L, NA, 2L))
})

test_that("dispersion_trait_map combines family mask with user_pin_mask", {
  mask <- c(TRUE, TRUE)
  pin <- c(FALSE, TRUE)
  m <- gllvmTMB:::dispersion_trait_map(mask, user_pin_mask = pin)
  expect_equal(as.integer(m), c(1L, NA))
})

test_that("dispersion_trait_family_mask is TRUE only for traits with matching rows", {
  trait_id <- c(0L, 0L, 1L, 1L)
  family_id <- c(5L, 2L, 2L, 2L)
  mask <- gllvmTMB:::dispersion_trait_family_mask(
    trait_id, family_id, fids = 5L, n_traits = 2L
  )
  expect_equal(mask, c(TRUE, FALSE))
})

test_that("zi_logit_start uses method-of-moments per trait and clamps logit_zi", {
  y <- c(0, 1, 2, 0, 0, 3)
  trait_id <- c(0L, 0L, 0L, 1L, 1L, 1L)
  family_id <- c(17L, 17L, 17L, 18L, 18L, 18L)
  n_trials <- rep(1L, length(y))
  start <- gllvmTMB:::zi_logit_start(
    y, trait_id, family_id, n_trials, n_traits = 2L
  )
  expect_length(start, 2L)
  lo <- stats::qlogis(0.02)
  hi <- stats::qlogis(0.8)
  expect_true(all(start >= lo & start <= hi))
  expect_false(identical(start, rep(stats::qlogis(0.1), 2L)))
})

test_that("zi_logit_start handles zi_binomial rows with trial counts", {
  y <- c(0L, 2L, 0L, 5L)
  trait_id <- c(0L, 0L, 0L, 0L)
  family_id <- rep(19L, 4L)
  n_trials <- c(5L, 5L, 10L, 10L)
  start <- gllvmTMB:::zi_logit_start(
    y, trait_id, family_id, n_trials, n_traits = 1L
  )
  expect_length(start, 1L)
  expect_true(is.finite(start[[1L]]))
})

test_that("block_V refuses NA in study_id", {
  study <- factor(c("a", NA, "b"))
  expect_error(
    gllvmTMB::block_V(study, c(0.1, 0.2, 0.1)),
    "study_id"
  )
})

test_that("block_V refuses NA in sampling_var", {
  study <- factor(c("a", "b"))
  expect_error(
    gllvmTMB::block_V(study, c(0.1, NA_real_)),
    "sampling_var"
  )
})

test_that("block_V refuses NA in rho_within", {
  study <- factor(c("a", "a", "b", "b"))
  expect_error(
    gllvmTMB::block_V(study, rep(0.1, 4), rho_within = c(a = 0.5, b = NA_real_)),
    "rho_within"
  )
})

test_that("block_V refuses unnamed multi-study rho_within vector", {
  study <- factor(c("a", "a", "b", "b"))
  expect_error(
    gllvmTMB::block_V(study, rep(0.1, 4), rho_within = c(0.5, 0.3)),
    "named"
  )
})

test_that("block_V enforces compound-symmetric positive-definiteness per study", {
  study <- factor(rep("s1", 4L))
  var <- rep(0.05, 4L)
  expect_error(
    gllvmTMB::block_V(study, var, rho_within = -0.5),
    "too negative"
  )
})

test_that("block_V leaves a one-row study as a scalar variance block", {
  study <- factor(c("solo", "a", "a"))
  var <- c(0.07, 0.1, 0.12)
  V <- gllvmTMB::block_V(study, var, rho_within = 0.4)
  expect_equal(V[1, 1], 0.07, tolerance = 1e-12)
  expect_equal(V[1, 2], 0)
})