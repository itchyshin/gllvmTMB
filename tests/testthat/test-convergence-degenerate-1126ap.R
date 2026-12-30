## refs #1908, #1914, #1916, #1924: convergence status at a boundary or a
## degenerate objective, and the warnings that follow from it.

test_that("an objective that underflowed is degenerate, a negative one is not", {
  st <- function(obj_val, n_boundary = 0L) {
    gllvmTMB:::.gllvmTMB_convergence_status(
      optimizer_converged = TRUE, obj_val = obj_val, premature_termination = FALSE,
      relative_gradient = 0, n_boundary = n_boundary, pd_hessian = TRUE,
      se_nonfinite = FALSE
    )
  }
  expect_identical(st(50), "converged")
  expect_identical(st(-50), "converged")
  expect_identical(st(4e-309), "degenerate")
  expect_identical(st(-4e-309), "degenerate")
  expect_identical(st(4e-309, n_boundary = 1L), "boundary")
})

test_that("dispersion ceilings use the check_gllvmTMB() defaults", {
  ceilings <- c(phi_nbinom2 = 5L, phi_truncnb2 = 11L, phi_nbinom1 = 15L,
                df_student = 9L, phi_betabinom = 8L)
  for (nm in names(ceilings)) {
    limit <- eval(formals(check_gllvmTMB)[[paste0(nm, "_ceiling_thresh")]])
    at <- function(value, ...) {
      gllvmTMB:::.gllvmTMB_dispersion_ceiling_params(list(
        tmb_data = list(family_id_vec = ceilings[[nm]], trait_id = 0L),
        report = stats::setNames(list(value), nm), ...
      ))
    }
    expect_null(at(limit * 0.99), label = nm)
    expect_identical(at(limit)$kind, "dispersion", label = nm)
    expect_identical(nrow(at(NaN)), 1L, label = nm)
  }
  ## A df the user fixed is not a boundary estimate.
  fixed <- list(env = list(map = list(log_df_student = factor(NA))))
  expect_null(gllvmTMB:::.gllvmTMB_dispersion_ceiling_params(list(
    tmb_data = list(family_id_vec = 9L, trait_id = 0L),
    report = list(df_student = 5000), tmb_obj = fixed
  )))
})

test_that("#1914: all-zero nbinom2 is a boundary fit and logLik() warns", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  g <- expand.grid(
    unit = factor(seq_len(8L)),
    trait = factor(c("a", "b"), levels = c("a", "b"))
  )
  g <- g[order(g$unit, g$trait), ]
  g$value <- 0L
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait,
    data = g,
    unit = "unit",
    family = nbinom2(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  expect_false(isTRUE(fit$fit_health$converged))
  expect_identical(fit$fit_health$convergence_status, "boundary")
  expect_setequal(fit$fit_health$boundary_params$name, c("phi_nbinom2_a", "phi_nbinom2_b"))
  ## The restart gate reads `boundary_flags`, which must not change.
  expect_identical(fit$fit_health$boundary_flags, character(0))
  ## Test code runs inside the package namespace, where logLik() is silent, so
  ## call it as a user would, from the global environment.
  user_loglik <- function() eval(bquote(stats::logLik(.(fit))), globalenv())
  expect_warning(ll <- user_loglik(), class = "gllvmTMB_logLik_not_converged")
  expect_identical(as.numeric(ll), -fit$opt$objective)
  expect_true(attr(ll, "at_maximum"))
  expect_warning(aic <- AIC(fit), class = "gllvmTMB_logLik_not_converged")
  expect_equal(aic, 2 * fit$opt$objective + 2 * length(fit$opt$par))
  expect_warning(BIC(fit), class = "gllvmTMB_logLik_not_converged")
  expect_warning(deviance(fit), class = "gllvmTMB_logLik_not_converged")
  expect_no_warning(eval(quote(stats::logLik(fit)), list(fit = fit), asNamespace("gllvmTMB")))
  chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
  expect_identical(chk$status[chk$component == "convergence_status"], "WARN")
})

test_that("#1908: a latent unit term with one unit is never converged", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  ## No trait intercepts: the loadings absorb the single unit's means, so none
  ## is near zero and only the one-level rule catches the fit.
  set.seed(2)
  d <- expand.grid(species = factor(1:20), trait = factor(c("a", "b")))
  d$site <- factor(1)
  d$x <- stats::rnorm(nrow(d))
  d$value <- 3 + d$x + stats::rnorm(nrow(d))
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + x + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, unit = "site", family = gaussian()
  )))
  expect_false("near_zero_B_loading" %in% fit$fit_health$boundary_flags)
  expect_true("single_level" %in% fit$fit_health$boundary_params$kind)
  expect_false(fit$fit_health$converged)
})

test_that("a clean fit gives logLik(), AIC() and BIC() without a warning", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  set.seed(1)
  d <- expand.grid(unit = factor(1:40), trait = factor(c("a", "b")))
  d$value <- stats::rnorm(nrow(d), sd = 0.05)
  fit <- suppressMessages(gllvmTMB(value ~ 0 + trait, data = d, unit = "unit"))
  expect_lt(fit$opt$objective, 0)
  expect_identical(fit$fit_health$convergence_status, "converged")
  expect_no_warning({
    eval(bquote(stats::logLik(.(fit))), globalenv())
    AIC(fit)
    BIC(fit)
  })
})

test_that("#1916: confint warns on unbounded ordinal limits", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  set.seed(611L)
  g <- expand.grid(site = factor(seq_len(30L)), trait = factor(c("a", "b")))
  yst <- stats::rlogis(nrow(g))
  g$value <- 1L + (yst > 0) + (yst > 0.6) + (yst > 1.1)
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(1 | site, d = 1),
    data = g,
    unit = "site",
    family = ordinal_logit()
  ))
  expect_warning({
    ci <- confint(fit)
    expect_true(any(is.infinite(ci) | is.na(ci)))
  }, class = "gllvmTMB_confint_unbounded")
})
