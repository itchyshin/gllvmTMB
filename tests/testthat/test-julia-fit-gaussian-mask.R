## gllvm_julia_fit() must refuse a Gaussian fit with masked responses, as
## gllvmTMB(engine = "julia") does (#488). The Julia call is replaced by a
## recorder, so no Julia is started.

jl_mask_y <- function() {
  matrix(
    c(1, 3, 2, 4, 5, 2, 3, 6, 4, 7, 5, 8),
    nrow = 2L,
    dimnames = list(c("t1", "t2"), paste0("u", 1:6))
  )
}

## Runs the call; returns the arguments that reached Julia, or the error.
jl_mask_record <- function(...) {
  skip_if_not_installed("JuliaCall")
  seen <- NULL
  local_mocked_bindings(gllvm_julia_setup = function(...) invisible(TRUE))
  local_mocked_bindings(
    julia_call = function(...) {
      seen <<- list(...)
      stop("__reached_julia__")
    },
    .package = "JuliaCall"
  )
  err <- tryCatch(gllvm_julia_fit(...), error = identity)
  list(seen = seen, err = err)
}

test_that("a Gaussian mask with a FALSE cell is refused before Julia (#488)", {
  y <- jl_mask_y()
  mask <- matrix(TRUE, 2L, 6L)
  mask[1L, 2L] <- FALSE

  calls <- list(
    string = list(y, family = "gaussian", num.lv = 1L, mask = mask),
    object = list(y, family = gaussian(), num.lv = 1L, mask = mask),
    numeric = list(y, family = "gaussian", num.lv = 1L, mask = mask * 1),
    transposed = list(
      t(y), family = "gaussian", num.lv = 1L, mask = t(mask),
      units_are_rows = TRUE
    ),
    ci = list(
      y, family = "gaussian", num.lv = 1L, mask = mask, ci_method = "wald"
    ),
    X = list(
      y, family = "gaussian", num.lv = 1L, mask = mask,
      X = array(1, dim = c(2L, 6L, 1L))
    )
  )
  for (nm in names(calls)) {
    out <- do.call(jl_mask_record, calls[[nm]])
    expect_null(out$seen, info = nm)
    expect_true(inherits(out$err, "gllvmTMB_julia_gaussian_mask"), info = nm)
    expect_true(inherits(out$err, "gllvmTMB_julia_gate"), info = nm)
  }

  ## An NA response under a FALSE mask cell is the same masked fit.
  y_na <- y
  y_na[1L, 2L] <- NA_real_
  out <- jl_mask_record(y_na, family = "gaussian", num.lv = 1L, mask = mask)
  expect_null(out$seen)
  expect_s3_class(out$err, "gllvmTMB_julia_gaussian_mask")

  msg <- gsub("\\s+", " ", conditionMessage(out$err))
  expect_match(msg, "GJL-GATE-GAUSSIAN-MASK", fixed = TRUE)
  expect_match(msg, "jointly", fixed = TRUE)
  expect_match(msg, "engine = \"tmb\"", fixed = TRUE)
})

test_that("Gaussian fits without a masked cell still reach Julia", {
  y <- jl_mask_y()
  full <- matrix(TRUE, 2L, 6L)

  out <- jl_mask_record(y, family = "gaussian", num.lv = 1L)
  expect_match(conditionMessage(out$err), "__reached_julia__", fixed = TRUE)
  expect_null(out$seen$mask)
  expect_identical(out$seen$y, y)

  out <- jl_mask_record(y, family = "gaussian", num.lv = 1L, mask = full)
  expect_match(conditionMessage(out$err), "__reached_julia__", fixed = TRUE)
  expect_identical(out$seen$mask, full)

  ## NA cells in `y` are not turned into a mask by gllvm_julia_fit(): they are
  ## passed on unchanged, as before.
  y_na <- y
  y_na[1L, 2L] <- NA_real_
  out <- jl_mask_record(y_na, family = "gaussian", num.lv = 1L)
  expect_match(conditionMessage(out$err), "__reached_julia__", fixed = TRUE)
  expect_null(out$seen$mask)
  expect_identical(out$seen$y, y_na)
})

test_that("non-Gaussian masks still reach Julia unchanged", {
  y <- jl_mask_y()
  mask <- matrix(TRUE, 2L, 6L)
  mask[1L, 2L] <- FALSE
  for (fam in c("poisson", "negbinomial", "nb1", "ordinal")) {
    out <- jl_mask_record(y, family = fam, num.lv = 1L, mask = mask)
    expect_match(
      conditionMessage(out$err), "__reached_julia__", fixed = TRUE, info = fam
    )
    expect_identical(out$seen$mask, mask, info = fam)
  }
  ## Mixed-family vectors are left to the Julia side, which refuses masks.
  out <- jl_mask_record(
    y, family = list("gaussian", "poisson"), num.lv = 1L, mask = mask
  )
  expect_match(conditionMessage(out$err), "__reached_julia__", fixed = TRUE)
  expect_identical(out$seen$mask, mask)
})

test_that("the call named in the Gaussian mask refusal works", {
  skip_on_cran()
  set.seed(488)
  n <- 40L
  z <- stats::rnorm(n)
  df_long <- data.frame(
    unit = factor(rep(seq_len(n), 3L)),
    trait = factor(rep(c("t1", "t2", "t3"), each = n)),
    value = c(z, 0.8 * z, -0.6 * z) + stats::rnorm(3L * n, sd = 0.5)
  )
  df_long$value[c(2L, 50L)] <- NA_real_
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = df_long, trait = "trait", unit = "unit",
    family = gaussian(), engine = "tmb"
  ))
  expect_equal(fit$opt$convergence, 0L)
  expect_equal(stats::nobs(fit), 3L * n - 2L)
})
