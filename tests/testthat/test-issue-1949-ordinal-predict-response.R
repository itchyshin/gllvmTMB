test_that("predict(type = response) returns expected category for ordinal_logit (#1949)", {
  skip_on_cran()
  set.seed(5)
  o <- expand.grid(
    site = factor(1:18),
    trait = factor(c("a", "b")),
    KEEP.OUT.ATTRS = FALSE
  )
  o$value <- sample(1:4, nrow(o), replace = TRUE)

  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = o,
    unit = "site",
    family = ordinal_logit(),
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L)
  ))
  expect_equal(fit$opt$convergence, 0L)

  eta <- predict(fit, type = "link")$est[1]
  resp <- predict(fit, type = "response")$est[1]
  cuts <- extract_cutpoints(fit)
  bnds <- c(-Inf, 0, cuts$tau_estimate[1:2], Inf)
  probs <- diff(plogis(bnds - eta))
  ecat <- sum(seq_along(probs) * probs)

  expect_false(identical(resp, plogis(eta)))
  expect_gt(resp, 1)
  expect_lt(resp, 4)
  expect_equal(resp, ecat, tolerance = 1e-6)
  expect_equal(fitted(fit, type = "response")[1], resp)
})

test_that("ordinal expected category and its derivative match a hand-computed case (#1949)", {
  ## Trait 1: K = 4, cutpoints 0, 0.7, 1.4. Trait 2: K = 3, cutpoints 0, 0.5.
  obj <- list(
    tmb_data = list(
      n_ordinal_cuts_per_trait = c(2L, 1L),
      ordinal_offset_per_trait = c(0L, 2L)
    ),
    report = list(ordinal_cutpoints = c(0.7, 1.4, 0.5))
  )
  ## Row 1: logit, trait 1, eta = 0.3.
  ##   P(y <= 1) = plogis(-0.3) = 0.4255575, P(y <= 2) = plogis(0.4) =
  ##   0.5986877, P(y <= 3) = plogis(1.1) = 0.7502601, so
  ##   E[k] = 4 - (0.4255575 + 0.5986877 + 0.7502601) = 2.2254947.
  ## Row 2: probit, trait 2, eta = -0.2.
  ##   P(y <= 1) = pnorm(0.2) = 0.5792597, P(y <= 2) = pnorm(0.7) =
  ##   0.7580363, so E[k] = 3 - (0.5792597 + 0.7580363) = 1.6627040.
  ## Row 3: poisson, left as it came in. Row 4: ordinal, unknown trait.
  eta <- c(0.3, -0.2, 1, 0.3)
  fid <- c(20L, 14L, 2L, 20L)
  trait <- c(1L, 2L, 1L, NA)
  ecat <- function(e) {
    .gllvmTMB_ordinal_expected_category(obj, rep(-99, 4), e, fid, trait)
  }
  got <- ecat(eta)
  expect_equal(got[1:2], c(2.2254947, 1.6627040), tolerance = 1e-6)
  expect_equal(got[3], -99)
  expect_true(is.na(got[4]))
  p1 <- diff(stats::plogis(c(-Inf, 0, 0.7, 1.4, Inf) - 0.3))
  p2 <- diff(stats::pnorm(c(-Inf, 0, 0.5, Inf) + 0.2))
  expect_equal(got[1:2], c(sum(1:4 * p1), sum(1:3 * p2)), tolerance = 1e-12)

  d <- .gllvmTMB_ordinal_expected_category(
    obj, rep(-99, 4), eta, fid, trait, deriv = TRUE
  )
  h <- 1e-5
  fd <- (ecat(eta + h) - ecat(eta - h)) / (2 * h)
  expect_equal(d[1:2], fd[1:2], tolerance = 1e-7)
  expect_true(all(d[1:2] > 0))
  expect_equal(d[3], -99)
})

test_that("ordinal predict(type = response): newdata and se.fit, logit and probit (#1949)", {
  skip_on_cran()
  set.seed(42)
  n_ind <- 200L
  x <- stats::rnorm(n_ind)
  ystar_lg <- 0.2 + 0.5 * x + stats::rlogis(n_ind)
  ystar_pb <- -0.1 + 0.5 * x + stats::rnorm(n_ind)
  df <- data.frame(
    site = factor(rep(seq_len(n_ind), each = 2L)),
    trait = factor(rep(c("lg", "pb"), n_ind), levels = c("lg", "pb")),
    x = rep(x, each = 2L),
    value = NA_real_,
    fam_var = factor(rep(c("logit", "probit"), n_ind),
                     levels = c("logit", "probit"))
  )
  df$value[df$trait == "lg"] <-
    1L + (ystar_lg > 0) + (ystar_lg > 0.7) + (ystar_lg > 1.4)
  df$value[df$trait == "pb"] <- 1L + (ystar_pb > 0) + (ystar_pb > 0.5)
  fam_list <- list(logit = ordinal_logit(), probit = ordinal_probit())
  attr(fam_list, "family_var") <- "fam_var"

  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + x,
    data = df, unit = "site", family = fam_list
  )))
  expect_equal(fit$opt$convergence, 0L)

  cuts <- extract_cutpoints(fit)
  tau_lg <- c(0, cuts$tau_estimate[cuts$trait == "lg"])
  tau_pb <- c(0, cuts$tau_estimate[cuts$trait == "pb"])
  expect_length(tau_lg, 3L)
  expect_length(tau_pb, 2L)
  ## Expected category by hand, from eta and the fitted cutpoints.
  hand <- function(eta, trait) {
    vapply(seq_along(eta), function(i) {
      if (trait[i] == "lg") {
        p <- diff(stats::plogis(c(-Inf, tau_lg, Inf) - eta[i]))
      } else {
        p <- diff(stats::pnorm(c(-Inf, tau_pb, Inf) - eta[i]))
      }
      sum(seq_along(p) * p)
    }, numeric(1))
  }

  ## Training rows, with standard errors.
  lk <- predict(fit, type = "link", se.fit = TRUE)
  rs <- predict(fit, type = "response", se.fit = TRUE)
  tr <- as.character(df$trait)
  expect_equal(rs$est, hand(lk$est, tr), tolerance = 1e-8)
  expect_true(all(rs$est[tr == "lg"] > 1 & rs$est[tr == "lg"] < 4))
  expect_true(all(rs$est[tr == "pb"] > 1 & rs$est[tr == "pb"] < 3))
  expect_true(any(rs$est > 1.5))
  ## Delta method: se(response) = se(link) * |dE/deta|, by finite differences.
  h <- 1e-5
  fd <- (hand(lk$est + h, tr) - hand(lk$est - h, tr)) / (2 * h)
  expect_true(all(lk$se.fit > 0))
  expect_equal(rs$se.fit, lk$se.fit * abs(fd), tolerance = 1e-6)

  ## newdata that carries the family column (per-row family lookup).
  nd <- df[c(1:6, 399:400), c("site", "trait", "x", "fam_var")]
  nd$x <- nd$x + 0.3
  lk_nd <- suppressMessages(predict(fit, newdata = nd, type = "link",
                                    re_form = ~0))
  rs_nd <- suppressMessages(predict(fit, newdata = nd, type = "response",
                                    re_form = ~0))
  expect_equal(rs_nd$est, hand(lk_nd$est, as.character(nd$trait)),
               tolerance = 1e-8)
  ## newdata without it (per-trait fallback).
  nd2 <- nd[, c("site", "trait", "x")]
  rs_nd2 <- suppressMessages(predict(fit, newdata = nd2, type = "response",
                                     re_form = ~0))
  expect_equal(rs_nd2$est, rs_nd$est, tolerance = 1e-12)
})
