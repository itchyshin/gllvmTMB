## Wide traits() input: each ordinal trait is coded by the levels of its own
## column, in their own order. The stacked factor has the union of the levels
## in order of first appearance, which used to be fitted instead (refs #1397).

.own_levels_data <- function(n = 120L, seed = 5L) {
  set.seed(seed)
  u <- stats::rnorm(n)
  cut_codes <- function(breaks) {
    as.integer(cut(0.8 * u + stats::rnorm(n), c(-Inf, breaks, Inf)))
  }
  w <- data.frame(unit = factor(seq_len(n)))
  w$ia <- cut_codes(0)
  w$ib <- cut_codes(c(-0.6, 0.6))
  w$ic <- cut_codes(c(-1, 0, 1))
  w$im <- sample(rep_len(1:3, n))
  w$a <- factor(c("low", "high")[w$ia], levels = c("low", "high"))
  w$b <- factor(c("low", "mid", "high")[w$ib], levels = c("low", "mid", "high"))
  w$c <- factor(w$ic, levels = 1:4)
  w$m <- factor(c("z", "y", "x")[w$im], levels = c("z", "y", "x"))
  w
}

.own_levels_fit <- function(formula, data, family = ordinal_probit(), ...) {
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  suppressMessages(gllvmTMB(
    formula, data = data, unit = "unit", family = family,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), ...
  ))
}

.expect_same_fit <- function(x, y) {
  expect_identical(x$tmb_data$y, y$tmb_data$y)
  expect_equal(x$opt$objective, y$opt$objective, tolerance = 1e-10)
  expect_equal(unname(x$opt$par), unname(y$opt$par), tolerance = 1e-8)
}

test_that("wide factor columns with different levels fit their own codes", {
  skip_on_cran()
  w <- .own_levels_data()
  for (fam in list(ordinal_probit(), ordinal_logit())) {
    fac <- expect_no_warning(.own_levels_fit(
      traits(a, b) ~ 1 + latent(1 | unit, d = 1, unique = FALSE), w, fam
    ))
    int <- .own_levels_fit(
      traits(ia, ib) ~ 1 + latent(1 | unit, d = 1, unique = FALSE), w, fam
    )
    .expect_same_fit(fac, int)
    ## The order of the traits must not matter.
    rev <- expect_no_warning(.own_levels_fit(
      traits(b, a) ~ 1 + latent(1 | unit, d = 1, unique = FALSE), w, fam
    ))
    expect_equal(rev$opt$objective, fac$opt$objective, tolerance = 1e-6)
  }
})

test_that("wide factor columns with unrelated labels have no shifted codes", {
  skip_on_cran()
  w <- .own_levels_data()
  fac <- expect_no_warning(.own_levels_fit(traits(c, b) ~ 1, w))
  .expect_same_fit(fac, .own_levels_fit(traits(ic, ib) ~ 1, w))
})

test_that("the same labels in a different order keep each column's order", {
  skip_on_cran()
  w <- .own_levels_data()
  w$r <- factor(as.character(w$b), levels = c("high", "mid", "low"))
  w$ir <- 4L - w$ib
  .expect_same_fit(
    .own_levels_fit(traits(b, r) ~ 1, w), .own_levels_fit(traits(ib, ir) ~ 1, w)
  )
})

test_that("wide ordered factors with different levels fit their own codes", {
  skip_on_cran()
  w <- .own_levels_data()
  int <- .own_levels_fit(traits(ia, ib) ~ 1, w)
  w$a <- factor(w$a, ordered = TRUE)
  .expect_same_fit(.own_levels_fit(traits(a, b) ~ 1, w), int)
  w$b <- factor(w$b, ordered = TRUE)
  .expect_same_fit(.own_levels_fit(traits(a, b) ~ 1, w), int)
})

test_that("columns that share one level set are stacked as before", {
  w <- .own_levels_data(20L)
  w$b2 <- rev(w$b)
  rw <- gllvmTMB:::rewrite_traits_lhs(traits(b, b2) ~ 1, w)
  expect_null(attr(rw$data_long, ".gllvmTMB_trait_levels"))
  d <- gllvmTMB:::.traits_ordinal_codes(rw, w, ordinal_probit())
  expect_identical(d, rw$data_long)
  expect_identical(levels(d$.y_wide_), c("low", "mid", "high"))
})

test_that("missing cells, refits and subsets of the fit's data keep the codes", {
  skip_on_cran()
  w <- .own_levels_data()
  w$a[1:9] <- NA
  w$ia[1:9] <- NA
  w$b[5:20] <- NA
  w$ib[5:20] <- NA
  drop <- .own_levels_fit(traits(a, b) ~ 1, w)
  .expect_same_fit(drop, .own_levels_fit(traits(ia, ib) ~ 1, w))
  keep <- miss_control(response = "include")
  inc <- .own_levels_fit(traits(a, b) ~ 1, w, missing = keep)
  .expect_same_fit(inc, .own_levels_fit(traits(ia, ib) ~ 1, w, missing = keep))
  expect_equal(inc$opt$objective, drop$opt$objective, tolerance = 1e-6)
  ## Subsetting drops attributes of the data frame, not the codes.
  d <- drop$data[seq_len(nrow(drop$data)), ]
  .expect_same_fit(.own_levels_fit(.y_wide_ ~ 0 + trait, d), drop)
})

test_that("an automatic latent rank uses each column's own codes", {
  skip_on_cran()
  w <- .own_levels_data()
  f <- traits(a, b, c) ~ 1 + latent(1 | unit, d = "auto", unique = FALSE)
  g <- traits(ia, ib, ic) ~ 1 + latent(1 | unit, d = "auto", unique = FALSE)
  fac <- suppressWarnings(.own_levels_fit(f, w))
  int <- suppressWarnings(.own_levels_fit(g, w))
  .expect_same_fit(fac, int)
})

test_that("a new response in the fit's data is not judged on the old levels", {
  skip_on_cran()
  w <- .own_levels_data()
  d <- .own_levels_fit(traits(a, b) ~ 1, w)$data
  d$new <- factor(rep_len(c("p", "q", "r", "s", "t"), nrow(d)))
  fit <- expect_no_warning(.own_levels_fit(new ~ 0 + trait, d))
  expect_null(fit$ordinal_unused_top)
})

test_that("a list of two ordinal families uses each column's own codes", {
  skip_on_cran()
  w <- .own_levels_data()
  .expect_same_fit(
    .own_levels_fit(traits(a, b) ~ 1, w,
                    list(a = ordinal_probit(), b = ordinal_logit())),
    .own_levels_fit(traits(ia, ib) ~ 1, w,
                    list(ia = ordinal_probit(), ib = ordinal_logit()))
  )
})

test_that("ordinal and multinomial factor responses fit together, wide and long", {
  skip_on_cran()
  w <- .own_levels_data()
  int <- .own_levels_fit(traits(ib, im) ~ 1, w,
                         list(ib = ordinal_probit(), im = multinomial()))
  fac <- .own_levels_fit(traits(b, m) ~ 1, w,
                         list(b = ordinal_probit(), m = multinomial()))
  .expect_same_fit(fac, int)
  ## The baseline is the first level of the column itself.
  expect_identical(levels(fac$data$trait), c("b", "m:y", "m:x"))
  ## Labels that look like the 0/1 indicator used to change the likelihood.
  w$b0 <- factor(w$ib - 1L)
  .expect_same_fit(
    .own_levels_fit(traits(b0, m) ~ 1, w,
                    list(b0 = ordinal_probit(), m = multinomial())),
    int
  )
  n <- nrow(w)
  long <- data.frame(
    unit = factor(rep(seq_len(n), 2)),
    trait = factor(rep(c("b", "m"), each = n)),
    y = factor(c(as.character(w$b), as.character(w$m)),
               levels = c("low", "mid", "high", "z", "y", "x"))
  )
  fam <- list(b = ordinal_probit(), m = multinomial())
  attr(fam, "family_var") <- "trait"
  got <- suppressWarnings(.own_levels_fit(y ~ 0 + trait, long, fam))
  expect_equal(got$opt$objective, int$opt$objective, tolerance = 1e-8)
})

test_that("a factor response beside another family still stops", {
  w <- .own_levels_data(30L)
  expect_error(
    .own_levels_fit(traits(a, b) ~ 1, w, list(a = ordinal_probit(), b = poisson())),
    class = "gllvmTMB_factor_response_unsupported"
  )
  expect_error(
    .own_levels_fit(traits(a, b) ~ 1, w, binomial()),
    class = "gllvmTMB_factor_response_unsupported"
  )
  expect_error(
    .own_levels_fit(traits(a, m) ~ 1, w, list(a = poisson(), m = multinomial())),
    class = "gllvmTMB_factor_response_unsupported"
  )
})

test_that("text categories stop with a message about their order", {
  w <- .own_levels_data(30L)
  w$a <- as.character(w$a)
  expect_error(.own_levels_fit(traits(a, b) ~ 1, w), "a",
               class = "gllvmTMB_ordinal_order_unknown")
  w$b <- as.character(w$b)
  expect_error(.own_levels_fit(traits(a, b) ~ 1, w), "levels in order",
               class = "gllvmTMB_ordinal_order_unknown")
})

test_that("multinomial columns with different categories stop", {
  skip_on_cran()
  w <- .own_levels_data()
  expect_error(.own_levels_fit(traits(b, m) ~ 1, w, multinomial()),
               class = "gllvmTMB_multinomial_trait_categories")
  ## The way round named in the message: the same levels, in the same order.
  w$m3 <- w$m
  w$m3[w$m3 == "x"] <- "y"
  own <- w
  own$m3 <- droplevels(own$m3)
  expect_error(.own_levels_fit(traits(m, m3) ~ 1, own, multinomial()),
               "levels", class = "gllvmTMB_multinomial_trait_categories")
  same <- suppressWarnings(.own_levels_fit(traits(m, m3) ~ 1, w, multinomial()))
  expect_identical(levels(same$data$trait), c("m:y", "m:x", "m3:y", "m3:x"))
  w$m2 <- factor(as.character(w$m), levels = c("x", "y", "z"))
  expect_s3_class(.own_levels_fit(traits(m, m2) ~ 1, w, multinomial()),
                  "gllvmTMB_multi")
})

test_that("a trait's own unused top level is named by its label", {
  skip_on_cran()
  w <- .own_levels_data()
  w$b <- factor(as.character(w$b), levels = c("low", "mid", "high", "top"))
  msg <- NULL
  fit <- withCallingHandlers(
    .own_levels_fit(traits(a, b) ~ 1, w),
    gllvmTMB_ordinal_unused_top_level = function(cnd) {
      msg <<- c(msg, conditionMessage(cnd))
      invokeRestart("muffleWarning")
    }
  )
  expect_length(msg, 1L)
  expect_match(msg, "\"top\"", fixed = TRUE)
  expect_identical(fit$ordinal_unused_top$trait, "b")
  expect_identical(fit$ordinal_unused_top$unused, "top")
})
