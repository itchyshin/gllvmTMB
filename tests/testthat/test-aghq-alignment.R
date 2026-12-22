## The nested AGHQ engine lines up with Laplace and the other AGHQ routes.
## One test per agreed change; fits are shared and built once.

align_long <- function(panel) {
  n <- nrow(panel$Y)
  p <- ncol(panel$Y)
  data.frame(y = as.vector(panel$Y), size = panel$size,
             trait = factor(rep(paste0("t", seq_len(p)), each = n)),
             site = factor(rep(seq_len(n), p)))
}
align_fit <- function(data, d, family = "binomial", aghq = 9L, unique = TRUE, ...) {
  rhs <- sprintf("latent(0 + trait | site, d = %d%s)", d,
                 if (unique) "" else ", unique = FALSE")
  formula <- stats::as.formula(paste(
    if (family == "poisson") "y" else "cbind(y, size - y)", "~ 0 + trait +", rhs))
  environment(formula) <- environment()
  fam <- if (family == "poisson") stats::poisson() else stats::binomial()
  ## Conditions are collected, not shown, so the caller can inspect them.
  seen <- list()
  fit <- withCallingHandlers(
    gllvmTMB(formula, data, unit = "site", family = fam,
             control = gllvmTMBcontrol(aghq = aghq, ...)),
    warning = function(w) {
      seen[[length(seen) + 1L]] <<- w
      invokeRestart("muffleWarning")
    },
    message = function(m) invokeRestart("muffleMessage"))
  attr(fit, "conditions") <- seen
  fit
}

align_cache <- new.env()
align_get <- function(name) {
  if (is.null(align_cache[[name]])) {
    align_cache[[name]] <- switch(name,
      nested = align_fit(align_long(nested_panel(51, 40L, 5L, 1L, "binomial")),
                         1L, se = FALSE),
      poisson1 = align_fit(align_long(nested_panel(52, 40L, 4L, 1L, "poisson")),
                           1L, "poisson", se = FALSE),
      laplace = {
        panel <- nested_panel(53, 30L, 4L, 1L, "binomial")
        align_fit(align_long(panel), 1L, aghq = FALSE, se = FALSE)
      },
      template = {
        panel <- nested_panel(54, 30L, 4L, 1L, "binomial")
        align_fit(align_long(panel), 1L, aghq = 5L, unique = FALSE, se = FALSE)
      })
  }
  align_cache[[name]]
}

test_that("item 1: every route and the Laplace fit share one fit$aghq core", {
  skip_on_cran()
  core <- c("used", "k", "route", "blocks", "ridge_tau", "penalised", "optimizer",
            "converged", "stop_reason", "reason", "n_starts", "start_used")
  routes <- c(nested = "nested", poisson1 = "poisson_rank1",
              laplace = "none", template = "template")
  for (name in names(routes)) {
    fit <- align_get(name)
    expect_true(all(core %in% names(fit$aghq)), info = name)
    expect_identical(fit$aghq$route, routes[[name]], info = name)
  }
  expect_identical(align_get("laplace")$aghq$ridge_tau, Inf)
  expect_true(is.na(align_get("laplace")$aghq$converged))
  expect_identical(align_get("nested")$aghq$ridge_tau, Inf)
  expect_true(align_get("nested")$aghq$nested_poisson)
  expect_true(align_get("nested")$aghq$nested_general)
  one <- align_get("poisson1")$aghq
  expect_true(one$converged)
  expect_match(one$stop_reason, "by construction")
  expect_true(one$penalised)
  # The rank-two Bernoulli solver names itself when it runs.
  set.seed(2)
  n <- 30L
  z <- matrix(stats::rnorm(n * 2L), n)
  L <- matrix(c(1, -0.8, 0.6, 0.5, -0.4, 0.7, 0, 0.9, -0.5, 0.6, 0.8, -0.3), 6L)
  y <- stats::rbinom(n * 6L, 1L, stats::plogis(as.vector(z %*% t(L))))
  data <- data.frame(y = y, trait = factor(rep(paste0("t", 1:6), each = n)),
                     site = factor(rep(seq_len(n), 6L)))
  bern <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE), data,
    unit = "site", family = stats::binomial(),
    control = gllvmTMBcontrol(aghq = 5L, aghq_ridge = Inf, se = FALSE))))
  expect_identical(bern$aghq$route, "bernoulli_rank2")
  expect_true(all(core %in% names(bern$aghq)))
})

test_that("item 2: aghq_psi_profile() refuses the general nested route by name", {
  skip_on_cran()
  fit <- align_get("nested")
  expect_error(aghq_psi_profile(fit, "t1", c(0.1, 0.3)),
               "general nested AGHQ route", class = "gllvmTMB_aghq_psi_profile_fit")
})

test_that("item 3: no message sends the user to standard_errors() when it refuses", {
  skip_on_cran()
  fit <- align_get("nested")
  expect_error(standard_errors(fit), class = "gllvmTMB_aghq_inference_unsupported")
  shown <- paste(utils::capture.output(print(summary(fit))), collapse = "\n")
  expect_match(shown, "estimates remain usable")
  expect_no_match(shown, "standard_errors", fixed = TRUE)
  expect_no_match(shown, "Compute them without refitting", fixed = TRUE)
  expect_true(summary(fit)$se_status$refused)
  err <- tryCatch(.confint_require_sdreport(fit, "wald"), error = function(e) e)
  expect_s3_class(err, "gllvmTMB_confint_no_sdreport")
  expect_no_match(conditionMessage(err), "standard_errors", fixed = TRUE)
  # A Laplace fit without standard errors still gets the pointer.
  laplace <- align_get("laplace")
  expect_false(summary(laplace)$se_status$refused)
})

test_that("item 4: diagnose and check use the AGHQ record", {
  skip_on_cran()
  fit <- align_get("nested")
  shown <- paste(utils::capture.output(
    out <- gllvmTMB_diagnose(fit, verbose = TRUE), type = "message"), collapse = "\n")
  text <- paste(c(utils::capture.output(gllvmTMB_diagnose(fit), type = "output"),
                  shown, out$hints), collapse = "\n")
  expect_match(text, "Converged \\(AGHQ record\\)")
  expect_match(text, "converged: central-difference gradient")
  expect_match(text, "[0-9]+ of 5 unique SDs? (are )?at zero")
  expect_false(any(grepl("n_init|Hessian is not positive|Optimiser did NOT", out$hints)))
  expect_true(out$sanity$converged)
  chk <- check_gllvmTMB(fit)
  row <- function(name) chk[chk$component == name, ]
  expect_identical(row("optimizer_convergence")$status, "PASS")
  expect_match(row("optimizer_convergence")$message, "AGHQ record: converged")
  expect_identical(row("pd_hessian")$status, "INFO")
  expect_identical(row("sdreport")$status, "INFO")
  expect_match(row("aghq_unique_sd_at_zero")$value, "of 5$")
  # The rank-one Poisson route has no standard errors either, so it reads the same.
  chk1 <- check_gllvmTMB(align_get("poisson1"))
  expect_identical(unique(chk1$status[chk1$component %in%
    c("sdreport", "pd_hessian", "hessian_rank", "max_fixed_se")]), "INFO")
  # A record that says not converged is reported, with no advice to add starts.
  bad <- fit
  bad$aghq$converged <- FALSE
  bad$aghq$stop_reason <- "not converged: central-difference gradient 0.5"
  out_bad <- suppressMessages(gllvmTMB_diagnose(bad, verbose = FALSE))
  expect_true(any(grepl("AGHQ did not converge: not converged: central", out_bad$hints)))
  expect_false(any(grepl("n_init", out_bad$hints)))
  expect_identical(check_gllvmTMB(bad)$status[1], "FAIL")
  # Laplace output keeps its own rows.
  lap <- check_gllvmTMB(align_get("laplace"))
  expect_false("aghq_unique_sd_at_zero" %in% lap$component)
  expect_identical(lap$message[lap$component == "optimizer_convergence"],
                   "optimizer reported convergence")
})

test_that("item 5: fit_health does not report the Laplace restart as the AGHQ start", {
  skip_on_cran()
  fit <- align_get("nested")
  expect_gt(nrow(fit$restart_history), 0L)
  expect_true(is.na(fit$fit_health$selected_restart))
  # Several starts reach the same optimum, so rounding decides which is named.
  expect_true(fit$aghq$start_used %in% seq_len(fit$aghq$n_starts))
  rows <- check_gllvmTMB(fit)
  expect_false("selected_restart" %in% rows$component)
  expect_identical(rows$value[rows$component == "aghq_start"],
                   as.character(fit$aghq$start_used))
  # The row says whether the starts agreed, and does not claim a unique optimum.
  start_row <- function(agree, spread) {
    fit$aghq$starts_agree <- agree
    fit$aghq$start_spread <- spread
    out <- check_gllvmTMB(fit)
    out[out$component == "aghq_start", ]
  }
  expect_true(fit$aghq$starts_agree)
  expect_null(fit$aghq[["multimodal"]])
  yes <- start_row(TRUE, 1e-9)
  expect_identical(yes$status, "PASS")
  expect_match(yes$message, "all reached the same objective")
  no <- start_row(FALSE, 0.25)
  expect_identical(no$status, "INFO")
  expect_match(no$message, "0.25 worse")
  unknown <- start_row(NA, NA_real_)
  expect_identical(unknown$status, "INFO")
  expect_match(unknown$message, "not known")
  expect_match(start_row("?", NA_real_)$message, "not known")
  # A route that does not record agreement keeps its row and says nothing new.
  expect_identical(.aghq_starts_note(align_get("poisson1")$aghq), "")
  laplace <- align_get("laplace")
  expect_true(is.finite(laplace$fit_health$selected_restart))
})

test_that("item 6: refusals carry a route-neutral class in front", {
  skip_on_cran()
  fit <- align_get("nested")
  err <- tryCatch(standard_errors(fit), error = function(e) e)
  expect_identical(class(err)[1:2], c("gllvmTMB_aghq_inference_unsupported",
                                      "gllvmTMB_nested_poisson_inference_unsupported"))
  expect_error(vcov(fit), class = "gllvmTMB_aghq_inference_unsupported")
  expect_error(confint(fit), class = "gllvmTMB_aghq_inference_unsupported")
  expect_error(ordination_uncertainty(fit),
               class = "gllvmTMB_aghq_inference_unsupported")
})

test_that("item 7: the engine label shows the route and the ridge", {
  skip_on_cran()
  nested <- align_get("nested")
  expect_identical(.aghq_engine_label(nested), "AGHQ (k = 9, free unique variances)")
  expect_identical(attr(logLik(nested), "engine"), "AGHQ (k = 9, free unique variances)")
  expect_match(paste(utils::capture.output(print(nested)), collapse = "\n"),
               "engine = AGHQ (k = 9, free unique variances)", fixed = TRUE)
  expect_match(paste(utils::capture.output(print(summary(nested))), collapse = "\n"),
               "engine = AGHQ (k = 9, free unique variances)", fixed = TRUE)
  template <- align_get("template")
  expect_identical(.aghq_engine_label(template),
                   "AGHQ (k = 5, loadings only, ridge tau = 2)")
  free <- template
  free$aghq$ridge_tau <- Inf
  expect_identical(.aghq_engine_label(free), "AGHQ (k = 5, loadings only)")
  expect_identical(.aghq_engine_label(align_get("poisson1")),
                   "AGHQ (k = 9, free unique variances, ridge tau = 2)")
  expect_identical(.aghq_engine_label(align_get("laplace")), "Laplace")
  # anova() refuses to mix routes, and names them.
  err <- tryCatch(anova(nested, template), error = function(e) e)
  expect_s3_class(err, "gllvmTMB_anova_not_comparable")
  expect_match(conditionMessage(err), "free unique variances")
})

test_that("item 8: the no-standard-errors notice is given once per session", {
  skip_on_cran()
  rlang::reset_warning_verbosity("gllvmTMB-aghq-nested-no-se")
  panel <- nested_panel(55, 30L, 4L, 1L, "binomial")
  data <- align_long(panel)
  classed <- function(fit) {
    Filter(function(w) inherits(w, "gllvmTMB_aghq_no_standard_errors"),
           attr(fit, "conditions"))
  }
  first <- align_fit(data, 1L)
  notice <- classed(first)
  expect_length(notice, 1L)
  expect_match(conditionMessage(notice[[1L]]), "estimates, covariances, correlations and predictions remain usable")
  second <- align_fit(data, 1L)
  expect_length(classed(second), 0L)
  # se = FALSE never gives it.
  rlang::reset_warning_verbosity("gllvmTMB-aghq-nested-no-se")
  expect_length(classed(align_fit(data, 1L, se = FALSE)), 0L)
})

test_that("item 9: aghq = 'auto' on a nested-only model says to type a number", {
  skip_on_cran()
  rlang::reset_warning_verbosity("gllvmTMB-aghq-ineligible")
  rlang::reset_warning_verbosity("gllvmTMB-aghq-ineligible-by-number")
  rlang::reset_warning_verbosity(
    "gllvmTMB-aghq-ineligibleStage 1a requires z_B as the only random block (random = z_B, s_B)")
  data <- align_long(nested_panel(56, 30L, 4L, 1L, "binomial"))
  fit <- align_fit(data, 1L, aghq = "auto", se = FALSE)
  expect_false(fit$aghq$used)
  expect_identical(fit$aghq$route, "none")
  warned <- vapply(attr(fit, "conditions"), conditionMessage, character(1))
  said <- warned[grepl("AGHQ did not run", warned)]
  expect_length(said, 1L)
  expect_match(said, "aghq = 9", fixed = TRUE)
  expect_no_match(said, "unique = FALSE", fixed = TRUE)
})

test_that("item 10: the help documents the four routes", {
  path <- testthat::test_path("..", "..", "man", "gllvmTMBcontrol.Rd")
  skip_if_not(file.exists(path))
  rd <- paste(readLines(path, warn = FALSE), collapse = "\n")
  expect_match(rd, "\\tabular{llllllll}", fixed = TRUE)
  for (route in c("loadings only", "rank-two Bernoulli", "rank-one Poisson", "nested")) {
    expect_match(rd, route, fixed = TRUE)
  }
  flat <- gsub("\\s+", " ", rd)
  expect_match(flat, "conditional modes at the AGHQ estimates", fixed = TRUE)
  expect_match(flat, "not posterior means", fixed = TRUE)
  expect_match(rd, "\\donttest{", fixed = TRUE)
  expect_no_match(flat, "once enabled it uses the default", fixed = TRUE)
})

test_that("the advice after a refusal fits its cause", {
  expect_match(.gllvmTMB_no_standard_errors_advice(list(aghq = list(nested_poisson = TRUE))),
               "aghq = FALSE")
  weighted <- .gllvmTMB_no_standard_errors_advice(list(likelihood_weights = list(active = TRUE)))
  expect_match(weighted, "unit likelihood weights")
  expect_no_match(weighted, "aghq")
  expect_identical(.gllvmTMB_no_standard_errors_advice(list()), "")
})

test_that("a zero unique SD on an AGHQ fit is explained once", {
  skip_on_cran()
  fit <- align_get("nested")
  zero <- .aghq_unique_sd_at_zero(fit)
  skip_if(is.null(zero) || zero[["zero"]] == 0L, "no unique SD at zero in this fixture")
  hints <- paste(gllvmTMB_diagnose(fit, verbose = FALSE)$hints, collapse = " ")
  expect_match(hints, "boundary estimate, not a failed fit")
  expect_no_match(hints, "stronger starts|near_zero_sd_B")
})

test_that("a refusal names the call once, with or without arguments", {
  fit <- list(aghq = list(nested_poisson = TRUE, kernel = "binomial_logit"))
  expect_error(.gllvmTMB_refuse_nested_inference(fit, "predict(se.fit = TRUE)"),
               "`predict(se.fit = TRUE)` is unavailable", fixed = TRUE)
  expect_error(.gllvmTMB_refuse_nested_inference(fit, "confint"),
               "`confint()` is unavailable", fixed = TRUE)
})
