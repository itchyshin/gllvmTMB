test_that("ordinal likelihoods and scores match the Julia far-tail reference", {
  skip_on_cran()
  # GLLVModels.jl #1719, 48d72c38c675a078f6e2cb9a83d4a48521bc9310,
  # test/auto/test_ordinal_logscale_tail.jl. For the upper category, move
  # eta by one to account for the second cutoff at 1 in this test.
  data <- data.frame(
    site = factor(rep(seq_len(12L), each = 2L)),
    trait = factor(rep(c("a", "b"), 12L)),
    value = rep(rep(1:3, each = 2L), 4L)
  )
  for (link in c("probit", "logit")) {
    family <- if (link == "probit") ordinal_probit() else ordinal_logit()
    fit <- gllvmTMB(
      value ~ 0 + trait,
      data = data, trait = "trait", unit = "site", family = family,
      control = gllvmTMBcontrol(se = FALSE), silent = TRUE
    )
    extreme <- if (link == "probit") 10 else 29
    log_prob <- if (link == "probit") {
      stats::pnorm(-extreme, log.p = TRUE)
    } else {
      stats::plogis(-extreme, log.p = TRUE)
    }
    score_size <- if (link == "probit") {
      exp(stats::dnorm(-extreme, log = TRUE) - log_prob)
    } else {
      stats::plogis(extreme)
    }

    tmb_data <- fit$tmb_data
    tmb_data$is_y_observed[] <- 0L
    tmb_data$is_y_observed[1L] <- 1L
    pars <- fit$tmb_params
    pars$ordinal_log_increments[] <- 0

    for (category in c(1L, 3L)) {
      tmb_data$y[1L] <- category
      obj <- TMB::MakeADFun(
        tmb_data, pars, map = fit$tmb_map, random = NULL,
        DLL = "gllvmTMB", silent = TRUE
      )
      p <- obj$par
      intercept <- which(names(p) == "b_fix")[1L]
      p[intercept] <- if (category == 1L) extreme else 1 - extreme
      log_score <- if (category == 1L) -score_size else score_size
      expect_lt(abs(obj$fn(p) + log_prob), 1e-8)
      expect_lt(abs(obj$gr(p)[intercept] + log_score), 1e-5)
      expect_true(is.finite(obj$he(p)[intercept, intercept]))
    }
  }
})
