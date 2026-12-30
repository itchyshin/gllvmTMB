## Pure-arithmetic CV scoring tests and argument-capture refit tests.
## No optimisation or compiled model is needed for these regressions.

.cv_nb1_fit <- function() {
  structure(list(), class = "gllvmTMB_multi")
}

.cv_nb1_rows <- function(y, mu, phi) {
  data.frame(
    trait = "linear",
    family_id = 15L,
    y_true = y,
    est = mu,
    n_trials = 1L,
    disp = phi,
    stringsAsFactors = FALSE
  )
}

## Independent reference using the closed-form probability of zero.
.cv_nb1_check_metrics <- function(row, y, mu, p0, logscore) {
  present <- y > 0
  probability <- 1 - p0
  positive <- probability[present]
  negative <- probability[!present]
  auc <- mean(outer(positive, negative, `>`)) +
    0.5 * mean(outer(positive, negative, `==`))
  rho <- stats::cor(y, mu, method = "spearman")
  conditional <- mu[present] / probability[present]

  expect_equal(row$n, length(y))
  expect_equal(row$RMSE, sqrt(mean((y - mu)^2)), tolerance = 1e-12)
  expect_equal(row$SpearmanR2, sign(rho) * rho^2, tolerance = 1e-12)
  expect_equal(row$O.AUC, auc, tolerance = 1e-12)
  expect_equal(
    row$O.TjurR2, mean(positive) - mean(negative), tolerance = 1e-12
  )
  expect_equal(
    row$C.RMSE,
    sqrt(mean((y[present] - conditional)^2)),
    tolerance = 1e-12
  )
  expect_equal(row$LogScore, sum(logscore), tolerance = 1e-12)
  expect_true(all(is.na(row[c("R2", "TjurR2", "AUC", "Brier")])))
}

test_that("nbinom1 CV uses linear variance for log and occurrence scores", {
  y <- c(0, 2, 0, 5, 1, 0, 3)
  mu <- c(0, 0.8, 2, 4, 1.5, 0.25, 3.2)
  phi <- c(0.7, 2, 0.4, 1.25, 3, 0.75, 0.8)
  joined <- .cv_nb1_rows(y, mu, phi)
  positive <- mu > 0
  expected <- numeric(length(y))
  expected[positive] <- stats::dnbinom(
    y[positive], size = mu[positive] / phi[positive],
    mu = mu[positive], log = TRUE
  )
  p0 <- (1 + phi)^(-mu / phi)

  expect_warning(
    joined$logscore <- gllvmTMB:::.cv_logscore(joined, .cv_nb1_fit()),
    NA
  )
  expect_equal(joined$logscore, expected, tolerance = 1e-12)
  expect_identical(joined$logscore[1L], 0)
  expect_identical(p0[1L], 1)

  scores <- gllvmTMB:::.cv_score(joined)
  expect_identical(scores$by_trait$family_id, 15L)
  expect_identical(scores$pooled$family_id, 15L)
  expect_identical(scores$pooled$label, "POOLED_family_15")
  .cv_nb1_check_metrics(scores$by_trait, y, mu, p0, expected)
  .cv_nb1_check_metrics(scores$pooled, y, mu, p0, expected)

  joined$logscore <- NULL
  without_log <- gllvmTMB:::.cv_score(joined)
  expect_true(is.na(without_log$by_trait$LogScore))
  expect_equal(without_log$pooled$C.RMSE, scores$pooled$C.RMSE)
})

test_that("nbinom1 zero means are point masses, including impossible counts", {
  joined <- .cv_nb1_rows(
    y = c(0, 3, 2, 0), mu = c(0, 0, 2, 1), phi = c(1, 2, 0.5, 1)
  )
  expect_warning(
    joined$logscore <- gllvmTMB:::.cv_logscore(joined, .cv_nb1_fit()),
    NA
  )
  expect_identical(joined$logscore[1:2], c(0, -Inf))
  expect_equal(
    joined$logscore[3:4],
    stats::dnbinom(c(2, 0), size = c(4, 1), mu = c(2, 1), log = TRUE)
  )
  expect_warning(scores <- gllvmTMB:::.cv_score(joined), NA)
  expect_identical(scores$pooled$LogScore, -Inf)
  ## The impossible presence has no finite conditional mean and must not
  ## contaminate the conditional RMSE for the remaining presence.
  p0 <- (1 + 0.5)^(-2 / 0.5)
  expect_equal(scores$by_trait$C.RMSE, abs(2 - 2 / (1 - p0)))
  expect_equal(
    scores$by_trait$O.TjurR2,
    mean(c(0, 1 - p0)) - mean(c(0, 0.5)),
    tolerance = 1e-12
  )
})

test_that("invalid nbinom1 parameters leave density-based scores missing", {
  joined <- .cv_nb1_rows(
    y = c(0, 1, 2, 0, 1, 0, 2, 1, 0, 1),
    mu = c(0, 0, 1, 2, 3, 4, -1, Inf, NA_real_, NaN),
    phi = c(0, -1, 0, -2, Inf, NA_real_, 1, 1, 1, 1)
  )
  expect_warning(
    ls <- gllvmTMB:::.cv_logscore(joined, .cv_nb1_fit()), NA
  )
  expect_identical(ls, rep(NA_real_, nrow(joined)))

  ## Dispersion is not needed for unconditional RMSE or rank correlation.
  bad_disp <- joined[1:6, , drop = FALSE]
  bad_disp$logscore <- ls[1:6]
  expect_warning(scores <- gllvmTMB:::.cv_score(bad_disp), NA)
  row <- scores$by_trait
  expect_equal(row$RMSE, sqrt(mean((bad_disp$y_true - bad_disp$est)^2)))
  expect_true(is.finite(row$SpearmanR2))
  expect_true(all(is.na(row[c("O.AUC", "O.TjurR2", "C.RMSE", "LogScore")])))

  ## Invalid rows must not suppress the valid densities in the same trait.
  mixed <- .cv_nb1_rows(
    y = c(0, 2, 0, 3, 1, 0), mu = c(1, 2, 2, 4, 3, 0),
    phi = c(0.5, 1.5, 0, -1, NA_real_, 0)
  )
  mixed$logscore <- gllvmTMB:::.cv_logscore(mixed, .cv_nb1_fit())
  expect_true(all(is.na(mixed$logscore[3:6])))
  valid <- gllvmTMB:::.cv_score(mixed[1:2, , drop = FALSE])$pooled
  all_rows <- gllvmTMB:::.cv_score(mixed)$pooled
  cols <- c("O.AUC", "O.TjurR2", "C.RMSE", "LogScore")
  expect_equal(all_rows[cols], valid[cols], tolerance = 1e-12)
})

test_that("mixed nbinom2 and nbinom1 CV keeps distinct size parameters", {
  joined <- data.frame(
    trait = rep(c("quadratic", "linear"), 4L),
    family_id = rep(c(5L, 15L), 4L),
    y_true = rep(c(0, 2, 4, 0), each = 2L),
    est = rep(c(0.6, 2, 3, 1.1), each = 2L),
    n_trials = 1L,
    disp = rep(c(1.5, 0.75, 2.5, 0.4), each = 2L),
    stringsAsFactors = FALSE
  )
  linear <- joined$family_id == 15L
  size <- ifelse(linear, joined$est / joined$disp, joined$disp)
  expected <- stats::dnbinom(
    joined$y_true, size = size, mu = joined$est, log = TRUE
  )
  p0 <- ifelse(
    linear,
    (1 + joined$disp)^(-joined$est / joined$disp),
    (1 + joined$est / joined$disp)^(-joined$disp)
  )
  joined$logscore <- gllvmTMB:::.cv_logscore(joined, .cv_nb1_fit())
  expect_equal(joined$logscore, expected, tolerance = 1e-12)
  scores <- gllvmTMB:::.cv_score(joined)
  expect_setequal(scores$pooled$family_id, c(5L, 15L))
  expect_equal(nrow(scores$by_trait), 2L)
  expect_equal(nrow(scores$pooled), 2L)
  for (fid in c(5L, 15L)) {
    take <- joined$family_id == fid
    for (table in scores) {
      row <- table[table$family_id == fid, , drop = FALSE]
      .cv_nb1_check_metrics(
        row, joined$y_true[take], joined$est[take], p0[take], expected[take]
      )
    }
  }
  expect_false(isTRUE(all.equal(
    scores$pooled$C.RMSE[1L], scores$pooled$C.RMSE[2L]
  )))
})

test_that("unsupported family IDs remain unscored alongside nbinom1", {
  joined <- .cv_nb1_rows(c(0, 2, 1, 0), c(1, 2, 3, 1), 0.8)
  joined$family_id[c(2L, 4L)] <- 99L
  joined$trait[c(2L, 4L)] <- "unsupported"
  joined$logscore <- gllvmTMB:::.cv_logscore(joined, .cv_nb1_fit())
  expect_identical(joined$logscore[c(2L, 4L)], c(NA_real_, NA_real_))
  expect_true(all(is.finite(joined$logscore[c(1L, 3L)])))
  scores <- gllvmTMB:::.cv_score(joined)
  for (table in scores) {
    metrics <- setdiff(names(table), c("label", "family_id", "n"))
    expect_true(all(is.na(table[table$family_id == 99L, metrics])))
  }
})

.cv_nb1_refit_fixture <- function() {
  data <- data.frame(
    value = c(0, 1, 2, 4),
    trait = factor(c("a", "b", "a", "b")),
    site = factor(c(1, 1, 2, 2)),
    x = c(0, 1, 2, 3),
    effort = c(1, 2, 3, 4)
  )
  structure(list(
    formula = value ~ 0 + trait + x,
    data = data,
    trait_col = "trait",
    unit_col = "site",
    unit_obs_col = "observation",
    cluster_col = "taxon",
    cluster2_col = "region",
    family_input = list(a = stats::poisson(), b = stats::poisson()),
    family = stats::gaussian(),
    known_sigma_eps = 0.25,
    weights = c(1, 2, 3, 4),
    REML = TRUE,
    control = list(
      se = FALSE, approx = "laplace", reml = TRUE,
      loading_ridge = 0.012, n_init = 2L, laplace_auto_refit = TRUE
    ),
    pedigree = data.frame(id = 1:2, parent = c(NA_integer_, 1L)),
    phylo_vcv = diag(2),
    phylo_tree = list(edge = matrix(c(1L, 2L), nrow = 1L)),
    phylo_prec = diag(c(2, 3)),
    kernel_vcv = list(K = diag(c(3, 4))),
    kernel_prec = list(P = diag(c(4, 5))),
    mesh = list(loc = matrix(1:4, ncol = 2L)),
    lambda_constraint = list(B = "diagonal", W = "free"),
    Xcoef_fixed = list(has_fixed = TRUE, terms = "x"),
    offset = log(data$effort)
  ), class = "gllvmTMB_multi")
}

test_that("CV refits recover auxiliary inputs and controls but nulls omit structures", {
  testthat::local_mocked_bindings(
    gllvmTMB = function(...) list(...),
    .bootstrap_response_setup = function(fit, ...) list(weights = fit$weights),
    .gllvmTMB_fixed_prior_inference = function(...) NULL,
    .package = "gllvmTMB"
  )
  fit <- .cv_nb1_refit_fixture()
  masked <- fit$data
  masked$value[2L] <- NA_real_
  null_formula <- value ~ 0 + trait
  full <- gllvmTMB:::.cv_do_refit(fit, fit$formula, masked)
  null <- gllvmTMB:::.cv_do_refit(
    fit, null_formula, masked, use_covstructs = FALSE
  )

  covstructs <- c(
    "pedigree", "phylo_vcv", "phylo_tree", "phylo_prec",
    "kernel_vcv", "kernel_prec", "mesh"
  )
  for (nm in covstructs) {
    expect_identical(full[[nm]], fit[[nm]], label = nm)
  }
  expect_identical(
    full$lambda_constraint, list(unit = "diagonal", unit_obs = "free")
  )
  expect_identical(full$Xcoef_fixed, c(x = 0))
  expect_length(
    intersect(c(covstructs, "lambda_constraint", "Xcoef_fixed"), names(null)),
    0L
  )
  expect_identical(full$formula[[3L]], fit$formula[[3L]])
  expect_identical(null$formula[[3L]], null_formula[[3L]])

  expected_control <- fit$control
  expected_control$se <- TRUE
  for (args in list(full, null)) {
    expect_identical(args$data, masked)
    expect_identical(args$trait, fit$trait_col)
    expect_identical(args$unit, fit$unit_col)
    expect_identical(args$unit_obs, fit$unit_obs_col)
    expect_identical(args$cluster, fit$cluster_col)
    expect_identical(args$cluster2, fit$cluster2_col)
    expect_identical(args$family, fit$family_input)
    expect_identical(args$known_sigma_eps, fit$known_sigma_eps)
    expect_identical(args$weights, fit$weights)
    expect_identical(args$offset, fit$offset)
    expect_identical(args$control, expected_control)
    expect_true(args$control$se)
    expect_true(args$REML)
    expect_true(args$silent)
    expect_equal(args$missing, gllvmTMB:::miss_control(response = "include"))
    expect_false(anyDuplicated(names(args)) > 0L)
  }
  expect_false(fit$control$se)
  expect_false(anyNA(fit$data$value))
})

test_that("CV preserves column offsets and never duplicates formula offsets", {
  testthat::local_mocked_bindings(
    gllvmTMB = function(...) list(...),
    .bootstrap_response_setup = function(fit, ...) list(weights = fit$weights),
    .gllvmTMB_fixed_prior_inference = function(...) NULL,
    .package = "gllvmTMB"
  )
  fit <- .cv_nb1_refit_fixture()
  fit$offset <- "effort"
  null_formula <- value ~ 0 + trait
  for (use_covstructs in c(TRUE, FALSE)) {
    args <- gllvmTMB:::.cv_do_refit(
      fit, null_formula, fit$data, use_covstructs = use_covstructs
    )
    expect_identical(args$offset, "effort")
  }

  fit$formula <- value ~ 0 + trait + x + offset(log(effort))
  fit$offset <- log(fit$data$effort)
  full <- gllvmTMB:::.cv_do_refit(fit, fit$formula, fit$data)
  null <- gllvmTMB:::.cv_do_refit(
    fit, null_formula, fit$data, use_covstructs = FALSE
  )
  for (args in list(full, null)) {
    expect_false("offset" %in% names(args))
    expect_equal(sum(all.names(args$formula) == "offset"), 1L)
    expect_identical(args$formula[[3L]][[3L]], quote(offset(log(effort))))
  }
  expect_identical(full$formula[[3L]], fit$formula[[3L]])
  expect_identical(null$formula[[3L]][[2L]], null_formula[[3L]])
  expect_false("offset" %in% all.names(null_formula))
})

test_that("formula-only refits retain stored offset vectors and columns", {
  testthat::local_mocked_bindings(
    gllvmTMB = function(formula, data) NULL,
    .package = "gllvmTMB"
  )
  fit <- .cv_nb1_refit_fixture()
  fit$data$.cv_offset <- rep(99, nrow(fit$data))
  args <- list(formula = value ~ 0 + trait, data = fit$data)
  vector_args <- gllvmTMB:::.cv_refit_offset(args, fit)
  term <- vector_args$formula[[3L]][[3L]]
  expect_identical(term[[1L]], quote(offset))
  column <- as.character(term[[2L]])
  expect_false(column %in% names(fit$data))
  expect_identical(vector_args$data[[column]], fit$offset)
  expect_identical(vector_args$data$.cv_offset, fit$data$.cv_offset)
  expect_false("offset" %in% names(vector_args))

  fit$offset <- "effort"
  column_args <- gllvmTMB:::.cv_refit_offset(args, fit)
  expect_identical(column_args$formula[[3L]][[3L]], quote(offset(effort)))
  expect_identical(column_args$data, fit$data)
  expect_false("offset" %in% names(column_args))
})
