## Defensive checks for the matrix wrapper, block covariance builder and
## fixed-effect accessors. No model fitting or TMB compilation is required.

.guard_error <- function(expr, keyword, class = NULL) {
  err <- tryCatch(force(expr), error = identity)
  expect_true(inherits(err, "error"), info = paste("Expected error:", keyword))
  if (!inherits(err, "error")) {
    return(invisible(NULL))
  }
  msg <- conditionMessage(err)
  expect_true(grepl(keyword, msg, fixed = TRUE), info = msg)
  ## cli may render the guidance bullet as an arrow depending on the console.
  expect_true(grepl(">|→|➜|›|❯|↳|➤", msg), info = msg)
  if (!is.null(class)) {
    expect_true(inherits(err, class), info = msg)
  }
  invisible(err)
}

.guard_wide_engine <- function(formula, data, unit, family, phylo_vcv,
                               weights, REML, ...) {
  list(formula = formula, data = data, unit = unit, family = family,
       phylo_vcv = phylo_vcv, weights = weights, REML = REML,
       dots = list(...))
}

.guard_local_wide <- function(env = parent.frame()) {
  withr::local_options(list(lifecycle_verbosity = "quiet"), .local_envir = env)
  testthat::local_mocked_bindings(
    gllvmTMB = .guard_wide_engine,
    .package = "gllvmTMB", .env = env
  )
}

.guard_fit <- function(nm = c("intercept", "slope"),
                       values = c(1.5, -0.25),
                       cv = matrix(c(4, 3, 3, 9), 2L),
                       status = rep("estimated", length(nm))) {
  if (!is.null(cv) && is.matrix(cv) && is.null(rownames(cv))) {
    dimnames(cv) <- list(rep("b_fix", nrow(cv)), rep("b_fix", ncol(cv)))
  }
  p <- if (is.null(cv)) 0L else nrow(cv)
  structure(list(
    X_fix_names = nm,
    guard_values = values,
    guard_status = status,
    sd_report = list(
      par.fixed = stats::setNames(rep(0, p), rep("b_fix", p)),
      cov.fixed = cv,
      pdHess = TRUE
    )
  ), class = "gllvmTMB_multi")
}

.guard_local_accessors <- function(env = parent.frame()) {
  ## Isolate the accessors from unrelated fitting and likelihood machinery.
  ## The shared gate is exercised separately below with a missing report.
  testthat::local_mocked_bindings(
    .gllvmTMB_b_fix_values = function(object) object[["guard_values"]],
    .gllvmTMB_xcoef_status = function(object) object[["guard_status"]],
    .gllvmTMB_mspl_assert_inference = function(...) invisible(NULL),
    .gllvmTMB_require_unweighted_inference = function(...) invisible(NULL),
    .confint_require_sdreport = function(...) invisible(NULL),
    .gllvmTMB_wald_unusable_reason = function(object) {
      if (identical(object$sd_report$pdHess, FALSE)) "non_pd_hessian" else NULL
    },
    .package = "gllvmTMB", .env = env
  )
}

test_that("wide rejects invalid response types and empty responses before fitting", {
  .guard_local_wide()
  .guard_error(gllvmTMB_wide(), "Y must be a matrix or data frame")
  for (y in list(NULL, 1:4, list(1, 2), array(1, c(2, 2, 2)))) {
    .guard_error(gllvmTMB_wide(y), "Y must be a matrix or data frame")
  }
  for (y in list(matrix(numeric(), 0, 2), matrix(numeric(), 2, 0),
                 data.frame(), data.frame(a = numeric()))) {
    .guard_error(gllvmTMB_wide(y), "at least one row")
  }
  for (y in list(matrix(letters[1:4], 2), matrix(1 + 1i, 2, 2),
                 data.frame(a = 1:2, b = factor(c("1", "2"))),
                 data.frame(a = I(list(1, 2))),
                 data.frame(a = I(matrix(1:4, 2))))) {
    .guard_error(gllvmTMB_wide(y), "numeric")
  }
  for (bad in c(Inf, -Inf, NaN)) {
    .guard_error(gllvmTMB_wide(matrix(c(1, bad), 2)), "finite")
  }
  .guard_error(gllvmTMB_wide(matrix(NA_real_, 2, 2)), "observed response")
})

test_that("wide rejects ambiguous row and column labels before factor construction", {
  .guard_local_wide()
  y <- matrix(1:4, 2)
  for (bad in list(c("a", "a"), c("a", ""), c(NA_character_, "b"),
                   c("a", "   "))) {
    z <- y
    colnames(z) <- bad
    .guard_error(gllvmTMB_wide(z), "Y column names")
    z <- y
    rownames(z) <- bad
    .guard_error(gllvmTMB_wide(z), "Y row names")
    x <- matrix(1:4, 2, dimnames = list(NULL, bad))
    .guard_error(gllvmTMB_wide(y, X = x), "X column names")
  }
  x <- data.frame(a = 1:2, b = 3:4)
  names(x) <- c("x", "x")
  .guard_error(gllvmTMB_wide(y, X = x), "X column names")
  .guard_error(gllvmTMB_wide(x), "Y column names")
})

test_that("wide validates predictor shape and all reserved pivot names", {
  .guard_local_wide()
  y <- matrix(1:6, 3)
  for (x in list(1:3, list(a = 1:3), array(1, c(3, 1, 1)))) {
    .guard_error(gllvmTMB_wide(y, X = x), "X must be a matrix or data frame")
  }
  for (x in list(data.frame(z = 1:2), matrix(1:4, 2))) {
    .guard_error(gllvmTMB_wide(y, X = x), "X must have nrow(X) == nrow(Y)")
  }
  for (reserved in c("site", "species", "value", "trait", "site_species",
                     ".gllvmTMB_w_long")) {
    x <- stats::setNames(data.frame(z = 1:3), reserved)
    .guard_error(gllvmTMB_wide(y, X = x), "reserved")
  }
})

test_that("wide guards rank, family, REML and formula inputs", {
  .guard_local_wide()
  y <- matrix(1:6, 3)
  bad_rank <- list(NULL, 0, -1, 1.5, NA_real_, NaN, Inf, -Inf, TRUE,
                   "2", 1:2, numeric(), matrix(1), list(1),
                   .Machine$integer.max + 1)
  for (z in bad_rank) {
    .guard_error(gllvmTMB_wide(y, d = z), "single positive integer")
    if (!is.null(z)) {
      .guard_error(gllvmTMB_wide(y, q = z), "single positive integer")
    }
  }
  for (z in list(NULL, 1, FALSE, NA_character_, "", "  ", list(),
                 list(1), data.frame(family = "gaussian"))) {
    .guard_error(gllvmTMB_wide(y, family = z), "family")
  }
  for (z in list(NULL, NA, 1, "TRUE", c(TRUE, FALSE), matrix(FALSE))) {
    .guard_error(gllvmTMB_wide(y, REML = z), "REML")
  }
  for (z in list("~ z", 1, value ~ z, list(~ z))) {
    .guard_error(gllvmTMB_wide(y, formula_extra = z), "formula_extra")
  }
})

test_that("wide checks explicit forwarded identifiers without consuming dots", {
  .guard_local_wide()
  y <- matrix(1:6, 3)
  for (z in list(c("a", "b"), c("a", "a", "c"), c("a", NA, "c"),
                 c("a", " ", "c"), c(1, Inf, 3), matrix(1:3), list(1, 2, 3))) {
    .guard_error(gllvmTMB_wide(y, site_id = z), "site_id")
  }
  for (arg in c("unit_col", "trait_col", "response_col")) {
    for (z in list(1, "", "  ", NA_character_, c("a", "b"), matrix("a"))) {
      args <- c(list(Y = y), stats::setNames(list(z), arg))
      .guard_error(do.call(gllvmTMB_wide, args), arg)
    }
  }
  .guard_error(gllvmTMB_wide(y, unit_col = "a", trait_col = "a"), "distinct")
  .guard_error(gllvmTMB_wide(y, unit = "other"), "reserved")
  .guard_error(gllvmTMB_wide(y, data = data.frame(a = 1)), "reserved")
  .guard_error(gllvmTMB_wide(y, custom = 1, custom = 2), "Duplicated")
  fit <- gllvmTMB_wide(y, d = 1, q = 1, site_id = letters[1:3],
                       unit_col = "site", trait_col = "trait",
                       response_col = "value", custom = list(a = 42))
  expect_identical(fit$dots$q, 1)
  expect_identical(fit$dots$site_id, letters[1:3])
  expect_identical(fit$dots$unit_col, "site")
  expect_identical(fit$dots$trait_col, "trait")
  expect_identical(fit$dots$response_col, "value")
  expect_identical(fit$dots$custom, list(a = 42))
})

test_that("wide offset and weights reject malformed shapes and values", {
  .guard_local_wide()
  y <- matrix(1:6, 3)
  for (z in list("1", TRUE, list(1), numeric(), 1:2, NA_real_, NaN, Inf,
                 matrix(1, 2, 3), array(1, c(3, 2, 1)))) {
    .guard_error(gllvmTMB_wide(y, offset = z), "offset")
  }
  for (z in list("1", TRUE, list(1), factor(1:3), array(1, c(3, 2, 1)))) {
    .guard_error(gllvmTMB_wide(y, weights = z), "weights")
  }
  for (z in list(1:2, c(1, -1, 1), c(1, Inf, 1), c(1, NA, 1),
                 matrix(1, 2, 3), matrix(c(1, 1, 1, 1, 1, NA), 3))) {
    .guard_error(gllvmTMB_wide(y, weights = z), "weights")
  }
  y[2, 1] <- NA_real_
  .guard_error(gllvmTMB_wide(y, weights = matrix(1, 3, 2)), "weights")
  for (z in list(NULL, 0, 1:3, 1:5, 1:6, matrix(1:6, 3))) {
    fit <- gllvmTMB_wide(y, offset = z)
    expect_identical(fit$dots$offset, z)
  }
})

test_that("wide pivot preserves response order, predictors, formula and family", {
  .guard_local_wide()
  y <- matrix(1:6, 3, dimnames = list(c("c", "a", "b"), c("z", "x")))
  x <- data.frame(temp = c(3, 1, 2), region = factor(c("A", "B", "A")))
  fam <- stats::gaussian()
  fit <- gllvmTMB_wide(y, X = x, d = 1L, family = fam,
                       formula_extra = ~ temp, REML = TRUE)
  expect_s3_class(fit$formula, "formula")
  expect_identical(fit$unit, "site")
  expect_identical(fit$family, fam)
  expect_true(fit$REML)
  expect_identical(fit$data$value, as.numeric(y))
  expect_identical(as.character(fit$data$site), rep(rownames(y), 2))
  expect_identical(levels(fit$data$site), rownames(y))
  expect_identical(levels(fit$data$trait), colnames(y))
  expect_identical(fit$data$species, fit$data$trait)
  expect_identical(fit$data$temp, rep(x$temp, 2))
  expect_identical(fit$data$region, rep(x$region, 2))
  expect_match(paste(deparse(fit$formula), collapse = " "), "temp")
  expect_match(paste(deparse(fit$formula), collapse = " "), "latent")
  expect_null(fit$phylo_vcv)
})

test_that("wide accepts unnamed, logical and data-frame responses and matrix X", {
  .guard_local_wide()
  y <- matrix(c(TRUE, FALSE, TRUE, FALSE), 2)
  fit <- gllvmTMB_wide(y, family = stats::binomial(), X = matrix(1:2, 2))
  expect_identical(fit$data$value, c(1, 0, 1, 0))
  expect_identical(levels(fit$data$site), c("site1", "site2"))
  expect_identical(levels(fit$data$trait), c("sp1", "sp2"))
  expect_identical(fit$data$V1, rep(1:2, 2))
  fit <- gllvmTMB_wide(data.frame(a = 1:2, b = c(TRUE, FALSE)),
                       X = NULL, weights = NULL, offset = NULL)
  expect_identical(fit$data$value, c(1, 2, 1, 0))
  expect_identical(levels(fit$data$trait), c("a", "b"))
  expect_null(fit$dots$offset)
  fit <- gllvmTMB_wide(matrix(1, 1, 1), d = 1, formula_extra = ~ 1)
  expect_equal(nrow(fit$data), 1L)
  expect_identical(fit$data$value, 1)
  empty_x <- data.frame(row.names = seq_len(2))
  fit <- gllvmTMB_wide(y, X = empty_x)
  expect_equal(ncol(fit$data), 5L)
})

test_that("wide normalises scalar, row and per-cell weights in column order", {
  .guard_local_wide()
  y <- matrix(1:4, 2)
  fit <- gllvmTMB_wide(y, weights = 2)
  expect_equal(as.numeric(fit$weights), rep(2, 4))
  fit <- gllvmTMB_wide(y, weights = c(2, 3))
  expect_equal(as.numeric(fit$weights), c(2, 3, 2, 3))
  w <- matrix(c(2, 3, 4, 5), 2)
  fit <- gllvmTMB_wide(y, weights = w)
  expect_equal(as.numeric(fit$weights), as.numeric(w))
  y[2, 1] <- NA_real_
  w[2, 1] <- NA_real_
  dropped <- gllvmTMB_wide(y, weights = w)
  expect_identical(dropped$data$value, c(1, 3, 4))
  expect_equal(as.numeric(dropped$weights), c(2, 4, 5))
  included <- gllvmTMB_wide(y, weights = w, missing = list(response = "include"))
  expect_identical(included$data$value, as.numeric(y))
  expect_length(included$weights, 4L)
  expect_true(all(is.finite(included$weights)))
  expect_equal(as.numeric(included$weights)[c(1, 3, 4)], c(2, 4, 5))
  expect_identical(included$dots$missing, list(response = "include"))
  named_mode <- list(response = c(mode = "include"))
  named <- gllvmTMB_wide(y, weights = w, missing = named_mode)
  expect_identical(named$data$value, included$data$value)
  expect_identical(named$weights, included$weights)
  expect_identical(named$dots$missing, named_mode)
  df_weights <- gllvmTMB_wide(y, weights = as.data.frame(w))
  expect_identical(df_weights$weights, dropped$weights)
  .guard_error(gllvmTMB_wide(y, weights = data.frame(a = 1:2, b = letters[1:2])),
               "weights")
  .guard_error(gllvmTMB_wide(y, weights = data.frame(a = I(matrix(1:4, 2)))),
               "weights")
})

test_that("wide accepts Matrix responses, predictors and per-cell weights", {
  skip_if_not_installed("Matrix")
  .guard_local_wide()
  y <- matrix(as.numeric(1:6), 3)
  x <- matrix(as.numeric(1:3), 3, dimnames = list(NULL, "temp"))
  w <- matrix(as.numeric(2:7), 3)
  base <- gllvmTMB_wide(y, X = x, weights = w, d = 1L)
  sparse <- gllvmTMB_wide(Matrix::Matrix(y, sparse = TRUE),
                          X = Matrix::Matrix(x, sparse = TRUE),
                          weights = Matrix::Matrix(w, sparse = TRUE),
                          d = c(rank = 1L))
  expect_identical(sparse$data, base$data)
  expect_identical(sparse$weights, base$weights)
})

test_that("wide retains all-missing unit metadata and phylogenetic arguments", {
  .guard_local_wide()
  y <- matrix(c(1, NA, 2, NA), 2,
              dimnames = list(c("a", "b"), c("x", "y")))
  phy <- diag(2)
  dimnames(phy) <- list(colnames(y), colnames(y))
  fit <- gllvmTMB_wide(y, phylo_vcv = phy, weights = c(2, 3))
  expect_identical(fit$phylo_vcv, phy)
  expect_match(paste(deparse(fit$formula), collapse = " "), "phylo_latent")
  expect_equal(as.numeric(fit$weights), c(2, 2))
  expect_identical(levels(fit$data$site), c("a", "b"))
  expect_true("b" %in% attr(fit$data, "gllvmTMB_all_na_units"))
})

test_that("block_V rejects missing, empty, dimensional and malformed study IDs", {
  .guard_error(block_V(sampling_var = 1), "study_id")
  dimensional_factor <- factor(c("a", "b"))
  dim(dimensional_factor) <- c(2L, 1L)
  for (id in list(NULL, character(), factor(), list("a", "b"),
                  data.frame(a = 1:2), matrix(1:2), dimensional_factor,
                  array(1:2, c(2, 1, 1)), c(1, Inf), c(1, -Inf),
                  c("a", ""), c("a", "  "), c("a", NA_character_),
                  c(1, NaN), factor(c("a", NA)), c(1i, 2i))) {
    .guard_error(block_V(id, c(1, 2)), "study_id")
  }
})

test_that("block_V validates sampling variance shape, length and values", {
  id <- c("a", "b")
  .guard_error(block_V(id), "sampling_var")
  for (v in list(NULL, numeric(), 1, 1:3, TRUE, c("1", "2"),
                 factor(1:2), list(1, 2), matrix(1:2), array(1:2, c(2, 1, 1)),
                 c(1, NA_real_), c(1, NaN), c(1, Inf), c(-Inf, 1), c(-1, 2))) {
    .guard_error(block_V(id, v), "sampling_var")
  }
  .guard_error(block_V(id, 1), "length(sampling_var) must equal length(study_id)")
  .guard_error(block_V(id, c(1, -1)), "non-negative")
  .guard_error(block_V(id, c(1, Inf)), "finite")
})

test_that("block_V rejects invalid correlation containers, ranges and names", {
  id <- c("a", "b")
  for (rho in list(NULL, numeric(), TRUE, "0.5", factor("0.5"), list(0.5),
                   matrix(0.5), array(0.5, c(1, 1, 1)), NA_real_, NaN,
                   Inf, -Inf, -1, 1, -1.1, 1.1, c(0.1, 0.2),
                   c(a = NA_real_, b = 0.2), c(a = 0.1, b = Inf),
                   c(a = 0.1, b = 1), c(a = 0.1, b = 0.2, unused = -1),
                   stats::setNames(c(0.1, 0.2), c("a", "a")),
                   stats::setNames(c(0.1, 0.2), c("a", "")),
                   stats::setNames(c(0.1, 0.2), c("a", " ")),
                   stats::setNames(c(0.1, 0.2), c("a", NA_character_)))) {
    .guard_error(block_V(id, c(1, 2), rho), "rho_within")
  }
  expect_identical(block_V(id, 1:2, c(a = 0.1)), block_V(id, 1:2, 0.1))
  repeated <- rep(id, each = 2L)
  expect_identical(block_V(repeated, 1:4, c(estimate = 0.25)),
                   block_V(repeated, 1:4, 0.25))
  .guard_error(block_V(id, 1:2, c(a = 0.1, c = 0.2)), "Missing rho_within entries")
  .guard_error(block_V(id, 1:2, c(0.1, 0.2)), "must be named")
  .guard_error(block_V(id, 1:2, c(a = 0.1, a = 0.2)), "unique")
})

test_that("block_V enforces the exact compound-symmetry lower bound", {
  for (m in 3:6) {
    id <- rep("study", m)
    lower <- -1 / (m - 1)
    .guard_error(block_V(id, rep(1, m), lower), "positive-definite")
    .guard_error(block_V(id, rep(1, m), lower - 0.01), "too negative")
    V <- block_V(id, rep(1, m), lower + 1e-6)
    expect_true(all(eigen(V, symmetric = TRUE, only.values = TRUE)$values > 0))
    expect_identical(V, t(V))
  }
  .guard_error(block_V(c("a", "a", "a", "b"), 1:4,
                       c(a = -0.5, b = 0.1)), "positive-definite")
})

test_that("block_V constructs the full interleaved named covariance matrix", {
  id <- factor(c("b", "a", "b", "c", "a", "b"),
               levels = c("c", "b", "a", "unused"))
  v <- c(1, 4, 9, 16, 25, 36)
  rho <- c(a = -0.5, c = 0.7, b = 0.25)
  V <- block_V(id, v, rho)
  expected <- matrix(c(
    1,    0, 0.75,  0,  0, 1.5,
    0,    4,    0,  0, -5,   0,
    0.75, 0,    9,  0,  0, 4.5,
    0,    0,    0, 16,  0,   0,
    0,   -5,    0,  0, 25,   0,
    1.5,  0,  4.5,  0,  0,  36
  ), 6, byrow = TRUE)
  expect_identical(V, expected)
  expect_identical(V, t(V))
  expect_identical(diag(V), v)
  expect_null(dimnames(V))
  expect_identical(class(V), c("matrix", "array"))
  expect_true(all(eigen(V, symmetric = TRUE, only.values = TRUE)$values > 0))
  expect_equal(block_V(as.character(id), v, rho), expected)
  expect_equal(block_V(id, v, c(rho, unused = 0.1)), expected)
})

test_that("block_V preserves independent, singleton, zero and finite boundaries", {
  v <- c(0.1, 0.2, 0.3, 0.4)
  id <- c(2, 1, 2, 1)
  expect_identical(block_V(id, v, 0), diag(v))
  expect_identical(block_V(1:4, v), diag(v))
  expect_identical(block_V("s", 3.25), matrix(3.25, 1, 1))
  expect_identical(block_V("s", 3.25, c(s = 0.25)), matrix(3.25, 1, 1))
  expect_identical(block_V(c("a", "a"), c(0, 4)), diag(c(0, 4)))
  expect_identical(block_V(c("a", "a"), c(0, 0)), matrix(0, 2, 2))
  expect_identical(block_V(c("a", "a"), c(1, 4)),
                   matrix(c(1, 1, 1, 4), 2))
  for (r in c(-0.999999, 0.999999)) {
    V <- block_V(c("a", "a"), c(1, 4), r)
    expect_equal(V, matrix(c(1, 2 * r, 2 * r, 4), 2))
    expect_true(all(eigen(V, symmetric = TRUE, only.values = TRUE)$values > 0))
  }
  V <- block_V(c("a", "a"), rep(.Machine$double.xmax, 2), 0.5)
  expect_true(all(is.finite(V)))
  expect_identical(V, t(V))
  expect_identical(diag(V), rep(.Machine$double.xmax, 2))
  ## rho * sqrt(1e-300) underflows, but the final covariance does not.
  extreme <- block_V(c("a", "a"), c(1e-300, 1e300), 1e-200)
  expect_equal(extreme[1, 2] / 1e-200, 1)
  expect_identical(extreme, t(extreme))
  expect_identical(extreme, block_V(c("a", "a"), c(1e300, 1e-300),
                                    1e-200)[2:1, 2:1])
})

test_that("multi accessors reject malformed objects and coefficient labels", {
  .guard_local_accessors()
  coef_method <- getS3method("coef", "gllvmTMB_multi")
  vcov_method <- getS3method("vcov", "gllvmTMB_multi")
  for (obj in list(NULL, 1, list(), structure(1, class = "gllvmTMB_multi"),
                   structure(matrix(1), class = "gllvmTMB_multi"))) {
    .guard_error(coef_method(obj), "object")
    .guard_error(vcov_method(obj), "object")
  }
  for (nm in list(1:2, factor(c("a", "b")), c("a", NA_character_),
                  c("a", ""), c("a", "  "), matrix(c("a", "b")))) {
    fit <- .guard_fit(nm = nm)
    .guard_error(stats::coef(fit), "X_fix_names")
    .guard_error(stats::vcov(fit), "X_fix_names")
  }
})

test_that("coef is named numeric and independent of sd_report", {
  .guard_local_accessors()
  fit <- .guard_fit()
  fit$sd_report <- NULL
  expected <- c(intercept = 1.5, slope = -0.25)
  expect_identical(stats::coef(fit), expected)
  fit$guard_values <- stats::setNames(1:2, c("old1", "old2"))
  expect_identical(stats::coef(fit), c(intercept = 1, slope = 2))
  fit$guard_values <- 1:2
  fit$sd_report <- "deliberately unavailable"
  expect_identical(stats::coef(fit), c(intercept = 1, slope = 2))
  expect_identical(stats::coef(fit, unused = TRUE), c(intercept = 1, slope = 2))
})

test_that("coef rejects missing, mismatched and non-finite extracted parameters", {
  .guard_local_accessors()
  for (values in list(NULL, numeric(), 1, 1:3, c("1", "2"), list(1, 2),
                      matrix(1:2), array(1:2, c(2, 1, 1)),
                      c(1, NA_real_), c(1, NaN), c(1, Inf), c(-Inf, 1))) {
    fit <- .guard_fit(values = values)
    .guard_error(stats::coef(fit), "parameters")
  }
  testthat::local_mocked_bindings(
    .gllvmTMB_b_fix_values = function(object) {
      cli::cli_abort(c(
        "Missing parameter block.",
        "x" = "The mock fit has no estimates.",
        ">" = "Restore the parameter vector."
      ))
    },
    .package = "gllvmTMB"
  )
  .guard_error(stats::coef(.guard_fit()), "Cannot extract")
})

test_that("empty fixed-effect fits retain exact historical return types", {
  .guard_local_accessors()
  for (nm in list(NULL, character(0))) {
    fit <- .guard_fit(nm = nm, values = numeric(), cv = matrix(numeric(), 0, 0))
    fit$sd_report <- NULL
    expect_identical(stats::coef(fit), stats::setNames(numeric(), character()))
    expect_identical(stats::vcov(fit), matrix(numeric(), 0, 0))
    expect_identical(stats::vcov(fit, corr = TRUE), matrix(numeric(), 0, 0))
  }
})

test_that("vcov corr requires a non-dimensional non-missing logical scalar", {
  .guard_local_accessors()
  for (z in list(NULL, NA, NA_integer_, 0, 1, "TRUE", logical(),
                 c(TRUE, FALSE), matrix(TRUE), array(FALSE, 1),
                 list(TRUE), factor("TRUE"))) {
    .guard_error(stats::vcov(.guard_fit(), corr = z), "corr")
    .guard_error(stats::vcov(.guard_fit(nm = character()), corr = z), "corr")
  }
  expect_identical(stats::vcov(.guard_fit(), corr = c(flag = TRUE)),
                   stats::vcov(.guard_fit(), corr = TRUE))
})

test_that("vcov preserves covariance, correlation, class and dimnames", {
  .guard_local_accessors()
  fit <- .guard_fit()
  nm <- fit$X_fix_names
  expected <- matrix(c(4, 3, 3, 9), 2, dimnames = list(nm, nm))
  expect_identical(stats::vcov(fit), expected)
  expect_identical(stats::vcov(fit, corr = FALSE, unused = 1), expected)
  expect_identical(stats::vcov(fit, corr = TRUE), stats::cov2cor(expected))
  expect_identical(class(stats::vcov(fit)), c("matrix", "array"))
  expect_identical(dimnames(stats::vcov(fit)), list(nm, nm))
  one <- .guard_fit(nm = "a", values = 2, cv = matrix(4))
  expect_identical(stats::vcov(one), matrix(4, 1, dimnames = list("a", "a")))
  expect_identical(stats::vcov(one, corr = TRUE),
                   matrix(1, 1, dimnames = list("a", "a")))
})

test_that("vcov selects b_fix rows among other parameter blocks", {
  .guard_local_accessors()
  cv <- diag(c(100, 4, 200, 9))
  cv[2, 4] <- cv[4, 2] <- 3
  labels <- c("sigma", "b_fix", "theta", "b_fix")
  dimnames(cv) <- list(labels, labels)
  fit <- .guard_fit(cv = cv)
  names(fit$sd_report$par.fixed) <- labels
  nm <- fit$X_fix_names
  expected <- matrix(c(4, 3, 3, 9), 2, dimnames = list(nm, nm))
  expect_identical(stats::vcov(fit), expected)
  expect_identical(stats::vcov(fit, corr = TRUE), stats::cov2cor(expected))
})

test_that("vcov preserves fixed rows and inference attributes in both modes", {
  .guard_local_accessors()
  nm <- c("a", "held", "b")
  fit <- .guard_fit(nm = nm, values = c(1, 0, 2),
                    status = c("estimated", "fixed", "estimated"))
  expected <- matrix(NA_real_, 3, 3, dimnames = list(nm, nm))
  expected[c(1, 3), c(1, 3)] <- matrix(c(4, 3, 3, 9), 2)
  expect_identical(stats::vcov(fit), expected)
  expected[c(1, 3), c(1, 3)] <- matrix(c(1, 0.5, 0.5, 1), 2)
  expect_equal(stats::vcov(fit, corr = TRUE), expected)
  for (prior in c("fixed_effect_priors", "kernel_psi_sd_prior")) {
    penalized <- fit
    penalized[[prior]] <- list(active = TRUE)
    for (corr in c(FALSE, TRUE)) {
      V <- stats::vcov(penalized, corr = corr)
      expect_identical(attr(V, "inference_status"),
                       "local_approximate_posterior_curvature")
      expect_identical(dimnames(V), list(nm, nm))
      expect_true(all(is.na(V[2, ])))
      expect_true(all(is.na(V[, 2])))
    }
  }
  full <- .guard_fit(nm = nm, values = c(1, 0, 2), cv = diag(c(4, 7, 9)),
                     status = c("estimated", "fixed", "estimated"))
  V <- stats::vcov(full)
  expect_true(all(is.na(V[2, ])))
  expect_true(all(is.na(V[, 2])))
  expect_equal(unname(diag(V)[c(1, 3)]), c(4, 9))
  held <- .guard_fit(status = c("fixed", "fixed"), cv = NULL)
  expect_true(all(is.na(stats::vcov(held))))
  expect_true(all(is.na(stats::vcov(held, corr = TRUE))))
})

test_that("vcov guards corrupted report containers and parameter vectors", {
  .guard_local_accessors()
  missing_class <- "gllvmTMB_confint_no_sdreport"
  bad_class <- "gllvmTMB_confint_nonfinite_se"
  for (sdr in list(NULL, "bad", 1, matrix(1), matrix(list(1)),
                   data.frame(a = 1))) {
    fit <- .guard_fit()
    fit$sd_report <- sdr
    .guard_error(stats::vcov(fit), "sd_report", missing_class)
  }
  for (par in list("bad", list(1, 2), matrix(1:2), c(1, NA_real_),
                   c(1, NaN), c(1, Inf), 1:3)) {
    fit <- .guard_fit()
    fit$sd_report$par.fixed <- par
    .guard_error(stats::vcov(fit), "par.fixed", bad_class)
  }
  ## Covariance extraction does not require an otherwise unused parameter
  ## vector when the shared Wald gate accepts the report.
  fit <- .guard_fit()
  fit$sd_report$par.fixed <- NULL
  expect_identical(stats::vcov(fit), stats::vcov(.guard_fit()))
})

test_that("vcov guards missing, malformed and unalignable covariance blocks", {
  .guard_local_accessors()
  bad_class <- "gllvmTMB_confint_nonfinite_se"
  for (cv in list(NULL, numeric(), 1:4, list(1, 2), matrix("x", 2, 2),
                  matrix(1:6, 2, 3), matrix(numeric(), 0, 0), diag(2))) {
    fit <- .guard_fit()
    fit$sd_report$cov.fixed <- cv
    .guard_error(stats::vcov(fit), "cov.fixed", bad_class)
  }
  fit <- .guard_fit()
  colnames(fit$sd_report$cov.fixed) <- c("b_fix", "other")
  .guard_error(stats::vcov(fit), "cov.fixed", bad_class)
  for (rn in list(c("theta", "theta"), c("b_fix", "other"),
                  c("b_fix", NA_character_), c("b_fix", ""))) {
    fit <- .guard_fit()
    dimnames(fit$sd_report$cov.fixed) <- list(rn, rn)
    .guard_error(stats::vcov(fit), "cov.fixed", bad_class)
  }
  .guard_error(stats::vcov(.guard_fit(cv = diag(3))), "b_fix", bad_class)
  fit <- .guard_fit()
  dimnames(fit$sd_report$cov.fixed) <- rep(list(c("b_fix", "  ")), 2)
  .guard_error(stats::vcov(fit), "cov.fixed", bad_class)
  for (status in list(NULL, "fixed", 1:2, c("fixed", NA_character_),
                      matrix(c("fixed", "estimated")))) {
    fit <- .guard_fit(status = status)
    .guard_error(stats::vcov(fit), "status")
  }
})

test_that("vcov rejects asymmetric blocks and tolerates numerical roundoff", {
  .guard_local_accessors()
  bad_class <- "gllvmTMB_confint_nonfinite_se"
  for (corr in c(FALSE, TRUE)) {
    fit <- .guard_fit(cv = matrix(c(4, 3, 2, 9), 2))
    .guard_error(stats::vcov(fit, corr = corr), "Asymmetric", bad_class)
    fit <- .guard_fit(cv = matrix(c(4, 3, 3 + 1e-14, 9), 2))
    V <- stats::vcov(fit, corr = corr)
    expect_identical(V, t(V))
    expect_equal(V, stats::vcov(.guard_fit(), corr = corr))
  }
  fit <- .guard_fit(cv = matrix(c(4, NA_real_, 3, 9), 2))
  .guard_error(stats::vcov(fit, corr = TRUE), "Asymmetric", bad_class)
})

test_that("vcov accepts numeric Matrix reports and returns base matrices", {
  skip_if_not_installed("Matrix")
  .guard_local_accessors()
  fit <- .guard_fit()
  fit$sd_report$cov.fixed <- Matrix::Matrix(fit$sd_report$cov.fixed,
                                            sparse = TRUE)
  for (corr in c(FALSE, TRUE)) {
    V <- stats::vcov(fit, corr = corr)
    expect_identical(V, stats::vcov(.guard_fit(), corr = corr))
    expect_identical(class(V), c("matrix", "array"))
  }
})

test_that("vcov handles invalid variance rows without cov2cor warnings", {
  .guard_local_accessors()
  for (bad in c(0, -1, NA_real_, NaN, Inf, -Inf)) {
    fit <- .guard_fit(cv = matrix(c(bad, 2, 2, 9), 2))
    C <- expect_no_warning(stats::vcov(fit, corr = TRUE))
    expect_true(all(is.na(C[1, ])))
    expect_true(all(is.na(C[, 1])))
    expect_identical(C[2, 2], 1)
    expect_identical(dimnames(C), rep(list(fit$X_fix_names), 2))
    if (!is.finite(bad)) {
      .guard_error(stats::vcov(fit), "Non-finite",
                   "gllvmTMB_confint_nonfinite_se")
    }
  }
  fit <- .guard_fit(cv = matrix(0, 2, 2))
  C <- expect_no_warning(stats::vcov(fit, corr = TRUE))
  expect_true(all(is.na(C)))
  expect_identical(stats::vcov(fit),
                   matrix(0, 2, 2, dimnames = rep(list(fit$X_fix_names), 2)))
  for (bad in c(NA_real_, NaN, Inf, -Inf)) {
    fit <- .guard_fit(cv = matrix(c(4, bad, bad, 9), 2))
    C <- expect_no_warning(stats::vcov(fit, corr = TRUE))
    expect_identical(unname(diag(C)), c(1, 1))
    expect_true(is.na(C[1, 2]))
    expect_true(is.na(C[2, 1]))
    .guard_error(stats::vcov(fit), "Non-finite",
                 "gllvmTMB_confint_nonfinite_se")
  }
})

test_that("vcov preserves the unusable-Hessian result and warning route", {
  .guard_local_accessors()
  warned <- FALSE
  testthat::local_mocked_bindings(
    .fixef_warn_nonpd_hessian = function(...) {
      warned <<- TRUE
      invisible(NULL)
    },
    .package = "gllvmTMB"
  )
  fit <- .guard_fit()
  fit$sd_report$pdHess <- FALSE
  for (corr in c(FALSE, TRUE)) {
    warned <- FALSE
    V <- stats::vcov(fit, corr = corr)
    expect_true(warned)
    expect_true(all(is.na(V)))
    expect_identical(dimnames(V), rep(list(fit$X_fix_names), 2))
    expect_identical(attr(V, "inference_status"), "non_pd_hessian")
  }
})

test_that("vcov delegates missing reports to the shared typed Wald gate", {
  testthat::local_mocked_bindings(
    .gllvmTMB_mspl_assert_inference = function(...) invisible(NULL),
    .gllvmTMB_require_unweighted_inference = function(...) invisible(NULL),
    .package = "gllvmTMB"
  )
  fit <- .guard_fit()
  fit$sd_report <- NULL
  err <- tryCatch(stats::vcov(fit), error = identity)
  expect_true(inherits(err, "gllvmTMB_confint_no_sdreport"))
  expect_match(conditionMessage(err), "standard_errors", fixed = TRUE)
})
