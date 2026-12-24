## predict() on a family list that contains multinomial(): each trait gets the
## quantity of its own family. All rows of the other traits used to be pooled
## into one softmax, because they share the group id -1.

.mn_mixed_data <- function(n = 90L, seed = 3L) {
  set.seed(seed)
  u <- stats::rnorm(n)
  w <- data.frame(unit = factor(seq_len(n)), x = stats::rnorm(n))
  w$o <- as.integer(cut(0.8 * u + 0.4 * w$x + stats::rnorm(n), c(-Inf, -0.7, 0.6, Inf)))
  w$g <- u + stats::rnorm(n)
  w$p <- stats::rpois(n, exp(0.5 + 0.4 * u))
  w$b <- stats::rbinom(n, 1L, stats::plogis(u))
  w$m <- sample(rep_len(1:3, n))
  w
}

.mn_mixed_fit <- function(formula, data, family, ...) {
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  suppressWarnings(suppressMessages(gllvmTMB(
    formula, data = data, unit = "unit", family = family,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), ...
  )))
}

test_that("each trait of an ordinal + multinomial fit gets its own response prediction", {
  skip_on_cran()
  w <- .mn_mixed_data()
  for (ord in list(ordinal_probit(), ordinal_logit())) {
    fit <- .mn_mixed_fit(traits(o, m) ~ x + latent(1 | unit, d = 1, unique = FALSE),
                         w, list(o = ord, m = multinomial()))
    pr <- predict(fit, type = "response")
    n <- nrow(w)
    expect_identical(nrow(pr), n + 3L * n)

    ## By hand from the linear predictor and the cutpoints.
    eta <- as.numeric(fit$report$eta)
    tr <- as.character(fit$data$trait)
    cdf <- if (identical(ord$family, "ordinal_logit")) stats::plogis else stats::pnorm
    cuts <- c(-Inf, 0, fit$report$ordinal_cutpoints[[1L]], Inf)
    by_hand <- vapply(eta[tr == "o"], function(e) sum(1:3 * diff(cdf(cuts - e))), 0)
    o <- pr[pr$trait == "o", ]
    expect_equal(o$est, by_hand, tolerance = 1e-10)
    expect_true(all(is.na(o$category)))
    expect_identical(as.character(o$unit), as.character(w$unit))

    e2 <- eta[tr == "m:2"]
    e3 <- eta[tr == "m:3"]
    m <- pr[pr$trait == "m", ]
    expect_identical(m$category, rep(c("1", "2", "3"), n))
    expect_equal(m$est, as.vector(rbind(1, exp(e2), exp(e3))) /
                   rep(1 + exp(e2) + exp(e3), each = 3L), tolerance = 1e-10)
    expect_equal(fitted(fit), pr$est)

    lk <- predict(fit)
    expect_equal(lk$est, eta)
    expect_identical(lk$trait, sub(":.*", "", tr))
    expect_identical(is.na(lk$category), tr == "o")
  }
})

test_that("mixed predictions equal those of the single-family fits", {
  skip_on_cran()
  w <- .mn_mixed_data()
  ## No shared terms, so the joint fit is the product of the separate fits.
  fams <- list(o = ordinal_probit(), g = stats::gaussian(), p = stats::poisson(),
               b = stats::binomial(), m = multinomial())
  joint <- .mn_mixed_fit(traits(o, g, p, b, m) ~ x, w, fams)
  pr <- predict(joint, type = "response")
  for (v in names(fams)) {
    d <- data.frame(unit = w$unit, x = w$x, trait = factor(v), y = w[[v]])
    ## A second copy of the trait satisfies the two-level rule for `trait`.
    d <- rbind(d, transform(d, trait = "copy"))
    d$trait <- factor(d$trait, levels = c(v, "copy"))
    one <- predict(.mn_mixed_fit(y ~ 0 + trait + (0 + trait):x, d, fams[[v]]),
                   type = "response")
    expect_equal(pr$est[pr$trait == v], one$est[one$trait == v],
                 tolerance = 1e-4, label = v)
  }
})

test_that("re_form is honoured in a mixed fit with multinomial", {
  skip_on_cran()
  w <- .mn_mixed_data()
  fit <- .mn_mixed_fit(traits(g, m) ~ x + latent(1 | unit, d = 1, unique = FALSE),
                       w, list(g = stats::gaussian(), m = multinomial()))
  lk <- predict(fit, re_form = ~0)
  expect_equal(lk$est, as.numeric(fit$X_fix %*% fit$opt$par[names(fit$opt$par) == "b_fix"]))
  pr <- predict(fit, type = "response", re_form = ~0)
  expect_equal(pr$est[pr$trait == "g"], lk$est[lk$trait == "g"])
})

test_that("a single multinomial fit keeps its prediction layout", {
  skip_on_cran()
  w <- .mn_mixed_data()
  w$m2 <- rev(w$m)
  fit <- .mn_mixed_fit(traits(m, m2) ~ 1, w, multinomial())
  pr <- predict(fit, type = "response")
  expect_named(pr, c("unit", "trait", "category", "est"))
  expect_false(anyNA(pr$category))
  expect_equal(as.numeric(tapply(pr$est, list(pr$unit, pr$trait), sum)), rep(1, 180L))
})

test_that("predict_missing(type = 'response') stops clearly with multinomial", {
  skip_on_cran()
  w <- .mn_mixed_data()
  w$o[1:3] <- NA
  w$m[4:5] <- NA
  fit <- .mn_mixed_fit(traits(o, m) ~ x, w,
                       list(o = ordinal_probit(), m = multinomial()),
                       missing = miss_control(response = "include"))
  expect_error(predict_missing(fit, type = "response"),
               class = "gllvmTMB_predict_missing_multinomial_response")
  expect_identical(nrow(predict_missing(fit)), 3L + 2L * 2L)
  ## predict() gives the same cells: masked rows are kept there.
  pr <- predict(fit, type = "response")
  expect_identical(sum(pr$trait == "o"), nrow(w))
})

test_that("re_form is honoured when every trait is multinomial", {
  skip_on_cran()
  set.seed(6)
  n <- 150L
  u <- stats::rnorm(n)
  gumbel <- matrix(-log(-log(stats::runif(3L * n))), n)
  w <- data.frame(unit = factor(seq_len(n)), x = stats::rnorm(n))
  w$m <- max.col(cbind(0, 1.5 * u, -1.2 * u) + gumbel)
  w$m2 <- max.col(cbind(0, 1.2 * u, u) + matrix(-log(-log(stats::runif(3L * n))), n))
  fit <- .mn_mixed_fit(traits(m, m2) ~ x + latent(1 | unit, d = 1, unique = FALSE),
                     w, multinomial())
  eta0 <- as.numeric(fit$X_fix %*% fit$opt$par[names(fit$opt$par) == "b_fix"])
  lk <- predict(fit, re_form = ~0)
  expect_equal(lk$est, eta0)
  expect_gt(max(abs(eta0 - predict(fit)$est)), 0.1)
  expect_identical(predict(fit)$est, as.numeric(fit$report$eta))
  expect_identical(predict(fit, re_form = NA)$est, lk$est)
  expect_identical(predict(fit, re.form = ~0)$est, lk$est)
  expect_identical(fitted(fit, type = "link", re_form = ~0), lk$est)

  pr <- predict(fit, type = "response", re_form = ~0)
  e <- matrix(eta0, nrow = 2L)
  by_hand <- rbind(1, exp(e)) / rep(1 + colSums(exp(e)), each = 3L)
  expect_equal(pr$est, as.vector(by_hand))
  expect_identical(fitted(fit, re_form = ~0), pr$est)
})

test_that("predict_missing() gives the supplied row beside multinomial, wide and long", {
  skip_on_cran()
  w <- .mn_mixed_data()
  ## Units are not in row order, so a row number cannot pass as a unit.
  w$unit <- factor(rev(seq_len(nrow(w))))
  w$m2 <- rev(w$m)
  w$o[c(3L, 7L)] <- NA
  w$g[11L] <- NA
  w$m[c(5L, 7L)] <- NA
  keep <- miss_control(response = "include")
  check <- function(fit, data, traits, response = NULL) {
    pm <- predict_missing(fit)
    tr <- sub(":.*", "", as.character(pm$trait))
    expect_setequal(unique(tr), traits)
    expect_identical(as.character(pm$unit), as.character(data$unit[pm$original_row]))
    if (is.null(response)) {
      expect_true(all(is.na(data[cbind(pm$original_row, match(tr, names(data)))])))
    } else {
      expect_true(all(is.na(data[[response]][pm$original_row])))
      expect_identical(tr, as.character(data$trait[pm$original_row]))
    }
  }
  fams <- list(o = ordinal_probit(), m = multinomial(), g = stats::gaussian())
  check(.mn_mixed_fit(traits(o, m, g) ~ x, w, fams, missing = keep), w, names(fams))
  check(.mn_mixed_fit(traits(m, m2) ~ x, w, multinomial(), missing = keep), w, "m")

  long <- data.frame(
    unit = rep(w$unit, each = 3L), x = rep(w$x, each = 3L),
    trait = factor(rep(c("o", "m", "g"), nrow(w)), levels = c("o", "m", "g")),
    y = as.vector(t(as.matrix(w[c("o", "m", "g")])))
  )
  attr(fams, "family_var") <- "trait"
  check(.mn_mixed_fit(y ~ 0 + trait + (0 + trait):x, long, fams, missing = keep),
        long, names(fams), "y")
})
