## Rows that are exact copies of another row (same unit, trait, response and
## predictors) are fitted with one warning for the whole fit. Ordinary
## replicated data must not warn. This replaces the refusals proposed for
## #1907 and #1951.

.copy_rows <- function(formula, data, unit = "unit") {
  .gllvmTMB_exact_copy_rows(
    formula, data, trait = "trait", unit = unit,
    unit_obs = "site_species", cluster = "species"
  )
}

.copy_data <- function(n_unit = 25L, seed = 7L) {
  set.seed(seed)
  z <- rnorm(n_unit)
  data.frame(
    unit = factor(rep(seq_len(n_unit), each = 2L)),
    trait = factor(rep(c("a", "b"), times = n_unit)),
    x = rep(rnorm(n_unit), each = 2L),
    value = as.vector(rbind(0.8 * z, 0.6 * z)) + rnorm(2L * n_unit, sd = 0.5)
  )
}

test_that("exact copies of a row are found by their row number", {
  dat <- .copy_data()
  f <- value ~ 0 + trait + x + latent(0 + trait | unit, d = 1)
  expect_identical(.copy_rows(f, dat), integer(0))
  dup <- rbind(dat, dat[c(3L, 3L, 10L), ])
  expect_identical(.copy_rows(f, dup), nrow(dat) + 1:3)
  ## A copy that differs in a predictor the model uses is not a copy.
  dup2 <- rbind(dat, transform(dat[3L, ], x = x + 1))
  expect_identical(.copy_rows(f, dup2), integer(0))
  ## A column that tells the rows apart means they are not copies, even when
  ## the model does not use it. A column that agrees does not hide a copy.
  dup3 <- dup
  dup3$entry <- seq_len(nrow(dup3))
  expect_identical(.copy_rows(f, dup3), integer(0))
  dup4 <- dup
  dup4$batch <- "b1"
  expect_identical(.copy_rows(f, dup4), nrow(dat) + 1:3)
  ## A matrix column cannot be compared row by row here: nothing is reported.
  dup5 <- dup
  dup5$m <- matrix(0, nrow(dup5), 2L)
  expect_identical(.copy_rows(f, dup5), integer(0))
  ## Rows with a missing response are left out.
  na_rows <- rbind(dat, dat[1L, ], dat[1L, ])
  na_rows$value[c(1L, nrow(dat) + 1:2)] <- NA_real_
  expect_identical(.copy_rows(f, na_rows), integer(0))
})

test_that("ordinary replicated data hold no exact copies", {
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  set.seed(11L)
  ## Three measurements per unit and trait, rounded, so some agree by chance.
  rounded <- data.frame(
    unit = factor(rep(1:20, each = 6L)),
    trait = factor(rep(rep(c("a", "b"), each = 3L), times = 20L))
  )
  rounded$value <- round(rnorm(nrow(rounded), mean = 10, sd = 0.4), 1)
  expect_gt(anyDuplicated(rounded), 0L)
  expect_identical(.copy_rows(f, rounded), integer(0))

  ## Repeated binary trials with no column that tells them apart.
  binary <- rounded
  binary$value <- rbinom(nrow(binary), 1L, 0.5)
  expect_gt(anyDuplicated(binary), 0L)
  expect_identical(.copy_rows(f, binary), integer(0))

  ## Replicates told apart by a column the model does not use.
  visits <- rounded
  visits$visit <- rep(1:3, times = 40L)
  expect_identical(.copy_rows(f, visits), integer(0))

  ## A few repeat visits that all happen to agree (zero counts of a rare
  ## species), again told apart by a column the model does not use.
  sparse <- data.frame(
    unit = factor(rep(1:20, each = 2L)),
    trait = factor(rep(c("a", "b"), times = 20L)),
    visit = 1L,
    value = rep(c(0, 3), times = 20L)
  )
  revisit <- transform(sparse[c(1L, 5L, 9L), ], visit = 2L)
  expect_identical(.copy_rows(f, rbind(sparse, revisit)), integer(0))

  ## Several species at a site: one row per site, species and trait.
  community <- expand.grid(
    trait = factor(c("a", "b")), species = factor(1:4), unit = factor(1:10)
  )
  community$value <- rnorm(nrow(community))
  expect_identical(.copy_rows(f, community), integer(0))
  expect_identical(
    .copy_rows(f, rbind(community, community[5L, ])), nrow(community) + 1L
  )
})

.copy_fit <- function(dat, formula = value ~ 0 + trait + latent(0 + trait | unit, d = 1), ...) {
  suppressMessages(gllvmTMB(
    formula, data = dat, unit = "unit", silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), ...
  ))
}

.copy_warnings <- function(expr) {
  seen <- list()
  value <- withCallingHandlers(
    expr,
    warning = function(w) {
      if (inherits(w, "gllvmTMB_exact_copy_rows")) seen[[length(seen) + 1L]] <<- w
      invokeRestart("muffleWarning")
    }
  )
  list(value = value, warnings = seen)
}

test_that("gllvmTMB() warns once for exact copies and still fits (#1907, #1951)", {
  skip_on_cran()
  dat <- .copy_data()
  clean <- .copy_warnings(.copy_fit(dat))
  expect_length(clean$warnings, 0L)

  dup <- rbind(dat, dat[c(1L, 8L), ])
  res <- .copy_warnings(.copy_fit(dup))
  expect_length(res$warnings, 1L)
  msg <- conditionMessage(res$warnings[[1L]])
  expect_match(msg, "2 rows of", fixed = TRUE)
  expect_match(msg, "exact copies of another row", fixed = TRUE)
  expect_match(msg, paste("Rows", paste(nrow(dat) + 1:2, collapse = ", ")), fixed = TRUE)
  expect_s3_class(res$value, "gllvmTMB_multi")
  expect_identical(as.integer(stats::nobs(res$value)), nrow(dup))
})

test_that("replicated measurements fit without the copy warning", {
  skip_on_cran()
  set.seed(3L)
  z <- rep(rnorm(15L), each = 6L)
  dat <- data.frame(
    unit = factor(rep(1:15, each = 6L)),
    trait = factor(rep(rep(c("a", "b"), each = 3L), times = 15L))
  )
  dat$value <- round(z + rnorm(nrow(dat), sd = 0.3), 1)
  expect_gt(anyDuplicated(dat), 0L)
  res <- .copy_warnings(.copy_fit(dat, value ~ 0 + trait + indep(0 + trait | unit)))
  expect_length(res$warnings, 0L)
  expect_s3_class(res$value, "gllvmTMB_multi")
})

test_that("wide input names the copied wide row, once", {
  skip_on_cran()
  set.seed(9L)
  z <- rnorm(25L)
  wide <- data.frame(
    unit = factor(1:25),
    a = 0.8 * z + rnorm(25L, sd = 0.5),
    b = 0.6 * z + rnorm(25L, sd = 0.5)
  )
  wide_dup <- rbind(wide, wide[4L, ])
  res <- .copy_warnings(suppressMessages(gllvmTMB(
    traits(a, b) ~ 1 + latent(1 | unit, d = 1),
    data = wide_dup, unit = "unit", silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_length(res$warnings, 1L)
  msg <- conditionMessage(res$warnings[[1L]])
  expect_match(msg, "1 row of", fixed = TRUE)
  expect_match(msg, "Row 26", fixed = TRUE)
})

test_that("select_lv() gives the copy warning once for the whole sweep", {
  skip_on_cran()
  set.seed(21L)
  ## Three species at each site, so a unit and trait already holds several rows
  ## and the copied row does not upset the fit.
  dat <- expand.grid(
    trait = factor(c("a", "b", "c")), species = factor(1:3), unit = factor(1:30)
  )
  z <- rnorm(30L)[as.integer(dat$unit)]
  dat$value <- c(a = 0.8, b = 0.6, c = -0.5)[as.character(dat$trait)] * z +
    rnorm(nrow(dat), sd = 0.5)
  dup <- rbind(dat, dat[2L, ])
  res <- .copy_warnings(suppressMessages(select_lv(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = dup, unit = "unit", d_max = 2L, silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_length(res$warnings, 1L)
  expect_identical(nrow(res$value$table), 2L)
})

test_that("refits of the same data let the copy warning through once", {
  warn_copy <- function() {
    rlang::warn("copies", class = "gllvmTMB_exact_copy_rows")
    "fitted"
  }
  count <- function(state, times) {
    n <- 0L
    for (i in seq_len(times)) {
      withCallingHandlers(
        expect_identical(.gllvmTMB_copy_warning_once(warn_copy(), state), "fitted"),
        gllvmTMB_exact_copy_rows = function(w) {
          n <<- n + 1L
          invokeRestart("muffleWarning")
        }
      )
    }
    n
  }
  expect_identical(count(new.env(parent = emptyenv()), 3L), 1L)
  ## Cross-validation refits start with the warning already given.
  expect_identical(count(list2env(list(seen = TRUE), parent = emptyenv()), 3L), 0L)
  ## Any other warning passes untouched.
  expect_warning(
    .gllvmTMB_copy_warning_once(warning("other"), new.env(parent = emptyenv())),
    "other"
  )
})
