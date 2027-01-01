## Issue #1397: an ordinal trait with an empty intermediate category used to
## fit silently (boundary cutpoint, SE ~ 9546, check_gllvmTMB() all PASS).
## The fit must now warn at fit time and name the empty category.

.fit_ordinal_1397 <- function(empty = 3L, family = ordinal_probit()) {
  set.seed(8)
  n <- 60
  d <- expand.grid(trait = factor("a"), unit = factor(sprintf("u%02d", 1:n)))
  lat <- rnorm(n)
  y <- as.integer(cut(lat + rnorm(n, sd = 0.7), c(-Inf, -1, -0.3, 0.4, 1.2, Inf)))
  for (k in empty) y[y == k] <- k + 1L
  d$value <- y
  gllvmTMB(value ~ 1, data = d, unit = "unit", trait = "trait", family = family,
           control = gllvmTMBcontrol(n_init = 1, se = FALSE))
}

test_that("ordinal_probit: empty intermediate category warns and names the code (#1397)", {
  skip_on_cran()
  expect_warning(
    suppressMessages(.fit_ordinal_1397(3L, ordinal_probit())),
    "has no observations in category 3 of 1..5", fixed = TRUE
  )
})

test_that("ordinal_logit: empty intermediate category warns too (#1397)", {
  skip_on_cran()
  expect_warning(
    suppressMessages(.fit_ordinal_1397(3L, ordinal_logit())),
    "has no observations in category 3 of 1..5", fixed = TRUE
  )
})

test_that("two empty categories: the plural counts the categories, not the trait (#1397)", {
  skip_on_cran()
  expect_warning(
    suppressMessages(.fit_ordinal_1397(c(2L, 4L), ordinal_probit())),
    "has no observations in categories 2 and 4 of 1..5", fixed = TRUE
  )
})

test_that("ordinal_probit: all categories observed gives no empty-category warning (#1397)", {
  skip_on_cran()
  w <- character()
  withCallingHandlers(
    suppressMessages(.fit_ordinal_1397(integer(), ordinal_probit())),
    warning = function(cnd) {
      w <<- c(w, conditionMessage(cnd))
      invokeRestart("muffleWarning")
    }
  )
  expect_false(any(grepl("no observations in categor", w)))
})

## Unused TOP level (refs #1397): an ordered factor with levels 1:5 and no 5
## fitted K = 4 without a warning and with every check_gllvmTMB() row PASS.
.data_ordinal_top_1397 <- function() {
  set.seed(8)
  n <- 60
  d <- expand.grid(trait = factor("a"), unit = factor(sprintf("u%02d", 1:n)))
  lat <- rnorm(n)
  y <- as.integer(cut(lat + rnorm(n, sd = 0.7), c(-Inf, -1, -0.3, 0.4, 1.2, Inf)))
  y[y == 5L] <- 4L
  d$y_int <- y
  d$value <- factor(y, levels = 1:5, ordered = TRUE)
  d
}

.fit_ordinal_top_1397 <- function(formula = value ~ 1, family = ordinal_probit(),
                                  data = .data_ordinal_top_1397()) {
  gllvmTMB(formula, data = data, unit = "unit", trait = "trait", family = family,
           control = gllvmTMBcontrol(n_init = 1, se = FALSE))
}

test_that("an unused top level of a factor response warns and names the level (#1397)", {
  skip_on_cran()
  for (fam in list(ordinal_probit(), ordinal_logit())) {
    w <- NULL
    fit <- withCallingHandlers(
      suppressMessages(.fit_ordinal_top_1397(family = fam)),
      gllvmTMB_ordinal_unused_top_level = function(cnd) {
        w <<- conditionMessage(cnd)
        invokeRestart("muffleWarning")
      }
    )
    expect_match(w, "trait 1 (a) has no observations in the top level", fixed = TRUE)
    expect_match(w, "\"5\"", fixed = TRUE)
    expect_match(w, "K = 4", fixed = TRUE)
    expect_match(w, "droplevels", fixed = TRUE)
    ## The fit itself is the K = 4 fit: two free increments.
    expect_length(fit$opt$par[names(fit$opt$par) == "ordinal_log_increments"], 2L)
    expect_identical(fit$ordinal_unused_top$unused, "5")

    chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
    row <- chk[chk$component == "ordinal_unused_top_level_a", ]
    expect_identical(row$status, "WARN")
    expect_match(row$value, "unused: 5; fitted K = 4", fixed = TRUE)
    expect_match(row$action, "droplevels()", fixed = TRUE)
  }
})

test_that("two unused top levels are both named (#1397)", {
  skip_on_cran()
  d <- .data_ordinal_top_1397()
  d$value <- factor(d$y_int, levels = 1:6, ordered = TRUE)
  expect_warning(
    suppressMessages(.fit_ordinal_top_1397(data = d)),
    "top levels \"5\" and \"6\"", fixed = TRUE
  )
})

test_that("no unused-level warning or row when every level is used, or for integer codes (#1397)", {
  skip_on_cran()
  d <- .data_ordinal_top_1397()
  d$value <- droplevels(d$value)
  for (f in list(value ~ 1, y_int ~ 1)) {
    fit <- expect_no_warning(
      suppressMessages(.fit_ordinal_top_1397(formula = f, data = d)),
      class = "gllvmTMB_ordinal_unused_top_level"
    )
    expect_null(fit$ordinal_unused_top)
    chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
    expect_false(any(startsWith(chk$component, "ordinal_unused_top_level_")))
  }
})

test_that("an empty middle level and an unused top level each get their own warning (#1397)", {
  skip_on_cran()
  d <- .data_ordinal_top_1397()
  y <- d$y_int
  y[y == 2L] <- 3L
  d$value <- factor(y, levels = 1:5, ordered = TRUE)
  msgs <- character()
  withCallingHandlers(
    suppressMessages(.fit_ordinal_top_1397(data = d)),
    warning = function(cnd) {
      msgs <<- c(msgs, conditionMessage(cnd))
      invokeRestart("muffleWarning")
    }
  )
  expect_true(any(grepl("has no observations in category 2 of 1..4", msgs, fixed = TRUE)))
  expect_true(any(grepl("top level \"5\"", msgs, fixed = TRUE)))
})

## Wide traits() input stacks the response columns into one factor with the
## union of their levels. Each trait is judged on its own column's levels.
.unused_top_messages_1397 <- function(formula, data, family = ordinal_probit()) {
  msgs <- character()
  fit <- withCallingHandlers(
    suppressMessages(gllvmTMB(
      formula, data = data, unit = "unit", family = family,
      control = gllvmTMBcontrol(n_init = 1, se = FALSE)
    )),
    warning = function(cnd) {
      if (inherits(cnd, "gllvmTMB_ordinal_unused_top_level"))
        msgs <<- c(msgs, conditionMessage(cnd))
      invokeRestart("muffleWarning")
    }
  )
  list(fit = fit, msgs = msgs)
}

.wide_codes_1397 <- function(k, seed) {
  set.seed(seed)
  sample(rep_len(seq_len(k), 60L))
}

test_that("wide input: columns with fewer levels, all used, give no unused-level warning (#1397)", {
  skip_on_cran()
  w <- data.frame(unit = factor(seq_len(60)))
  w$a <- factor(.wide_codes_1397(3L, 1), levels = 1:3)
  w$b <- factor(.wide_codes_1397(5L, 2), levels = 1:5)
  for (fam in list(ordinal_probit(), ordinal_logit())) {
    out <- .unused_top_messages_1397(traits(a, b) ~ 1, w, fam)
    expect_length(out$msgs, 0L)
    expect_null(out$fit$ordinal_unused_top)
    chk <- check_gllvmTMB(out$fit, laplace_accuracy = FALSE)
    expect_false(any(startsWith(chk$component, "ordinal_unused_top_level_")))
  }
})

test_that("wide input: another column's labels are not a trait's unused levels (#1397)", {
  skip_on_cran()
  w <- data.frame(unit = factor(seq_len(60)))
  w$b <- factor(.wide_codes_1397(5L, 2), levels = 1:5)
  w$lab <- factor(c("no", "some", "much")[.wide_codes_1397(3L, 3)],
                  levels = c("no", "some", "much"))
  out <- .unused_top_messages_1397(traits(b, lab) ~ 1, w)
  expect_length(out$msgs, 0L)
  expect_null(out$fit$ordinal_unused_top)
})

test_that("wide input: only a trait's own unused top level is named, also in a refit (#1397)", {
  skip_on_cran()
  w <- data.frame(unit = factor(seq_len(60)))
  w$a <- factor(.wide_codes_1397(3L, 1), levels = 1:4)
  w$b <- factor(.wide_codes_1397(6L, 2), levels = 1:6)
  out <- .unused_top_messages_1397(traits(a, b) ~ 1, w)
  expect_length(out$msgs, 1L)
  expect_match(out$msgs, "trait 1 (a) has no observations in the top level", fixed = TRUE)
  expect_no_match(out$msgs, "\"5\"", fixed = TRUE)
  expect_identical(out$fit$ordinal_unused_top$unused, "4")
  expect_identical(out$fit$ordinal_unused_top$K, 3L)
  ## droplevels() cannot help a long-data trait that shares its levels, and
  ## the message must not promise that it does.
  expect_match(gsub("\\s+", " ", out$msgs), "only if no other trait uses", fixed = TRUE)
  chk <- check_gllvmTMB(out$fit, laplace_accuracy = FALSE)
  row <- chk[chk$component == "ordinal_unused_top_level_a", ]
  expect_match(row$action, "no other trait uses", fixed = TRUE)
  ## The stacked data of the fit keep the levels of each column.
  again <- .unused_top_messages_1397(
    .y_wide_ ~ 0 + trait, out$fit$data
  )
  expect_identical(again$fit$ordinal_unused_top$unused, "4")
})
