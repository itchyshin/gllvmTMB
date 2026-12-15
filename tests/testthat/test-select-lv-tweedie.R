test_that("structured Tweedie compares fixed and trait-specific free powers", {
  set.seed(935128L)
  groups <- 24L
  traits <- 3L
  unit <- rep(seq_len(groups), each = 6L)
  labels <- sprintf("g%02d", seq_len(groups))
  K <- 0.72^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(K) <- list(labels, labels)
  draw <- function(root, loading, sd) {
    shared <- drop(root %*% rnorm(groups))
    diagonal <- root %*% matrix(rnorm(groups * traits), groups, traits)
    tcrossprod(shared, loading) + sweep(diagonal, 2L, sd, "*")
  }
  phy <- draw(t(chol(K)), c(0.54, -0.43, 0.38), c(0.27, 0.31, 0.22))
  tip <- draw(diag(groups), c(0.35, 0.47, -0.33), c(0.29, 0.25, 0.37))
  mu <- exp(sweep((phy + tip)[unit, , drop = FALSE], 2L, c(-0.53, -0.22, 0.06), "+"))
  dispersion <- c(0.63, 0.86, 1.12)
  response <- vapply(seq_len(traits), function(trait) {
    count <- rpois(length(unit), 2 * sqrt(mu[, trait]) / dispersion[trait])
    rgamma(length(unit), count, scale = dispersion[trait] * sqrt(mu[, trait]) / 2)
  }, numeric(length(unit)))
  data <- data.frame(group = factor(labels[unit], levels = labels),
                     t1 = response[, 1L], t2 = response[, 2L], t3 = response[, 3L])
  model <- traits(t1, t2, t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  ranks <- list(phy = 0:1, tip = 0:1)
  control <- gllvmTMBcontrol(se = FALSE)
  compare <- function(data, family, criterion = "bic", folds = NULL) {
    suppressMessages(select_lv(model, data, ranks = ranks, criterion = criterion, folds = folds,
                               unit = "group", cluster = "group", family = family, control = control))
  }
  for (fixed in c(TRUE, FALSE)) {
    family <- if (fixed) tweedie(p = 1.5) else tweedie()
    selected <- compare(data, family)
    expect_true(selected$complete, info = paste(selected$table$message, collapse = "\n"))
    expect_equal(selected$table$npar, c(12, 15, 15, 18) + if (fixed) 0 else 3)
    expect_equal(selected$table$nobs, rep(432L, 4L))
    expect_equal(selected$table$bic, -2 * selected$table$loglik + log(432) * selected$table$npar)
    expect_equal(selected$table$bic_sites, -2 * selected$table$loglik + log(groups) * selected$table$npar)
    if (fixed) {
      expect_equal(selected$selected_fit$report$p_tweedie, rep(1.5, traits))
    } else {
      powers <- selected$selected_fit$report$p_tweedie
      expect_length(unique(round(powers, 5)), traits)
      expect_true(all(powers > 1 & powers < 2))
    }
    shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
      family = family, control = control, rank_candidates = ranks, rank_criterion = "bic"))
    expect_identical(shortcut$select_lv$table, selected$table)
    expect_identical(shortcut$opt$par, selected$selected_fit$opt$par)
  }

  bad <- data
  bad$t1[1L] <- -1
  expect_error(compare(bad, tweedie()), "nonnegative measured responses")
  expect_error(compare(transform(data, t2 = 1), tweedie()), "two distinct positive amounts")
  expect_error(compare(data, tweedie(p = 1.000001)), "inside the native power interval")
  expect_error(compare(data, tweedie(link = "identity")), "requires the log link")
  folds <- (unit - 1L) %% 4L + 1L
  blocked <- function(data, labels = folds, family = tweedie()) {
    suppressMessages(select_lv(model, data, ranks = list(phy = 0L, tip = 0L),
                               criterion = "blocked_cv", folds = labels, unit = "group",
                               cluster = "group", family = family, control = control))
  }
  trained <- NULL
  score_fold <- .lv_tweedie_blocked_log_score
  local_mocked_bindings(.lv_tweedie_blocked_log_score = function(result, responses, training, groups, kernel) {
    if (identical(training, folds != 1L)) {
      fit <- result$fit
      trained <<- list(par = fit$opt$par, power = fit$report$p_tweedie, phi = fit$report$phi_tweedie,
                       cells = result$nobs, likelihood = result$loglik)
    }
    score_fold(result, responses, training, groups, kernel)
  })
  baseline <- blocked(data)
  training <- trained
  expect_true(baseline$complete, info = paste(baseline$folds$message, collapse = "\n"))
  expect_equal(training$cells, 324L)
  expect_equal(nobs(baseline$selected_fit), 432L)

  changed <- data
  i <- which(folds == 1L)[1L]
  changed$t1[i] <- changed$t1[i] + 0.4
  perturbation <- blocked(changed)
  expect_identical(trained, training)
  expect_gt(abs(perturbation$folds$log_score[1L] - baseline$folds$log_score[1L]), 1e-3)

  insufficient <- data
  insufficient$t1[folds != 1L & insufficient$t1 > 0] <- 1
  incomplete <- blocked(insufficient)
  expect_false(incomplete$complete)
  expect_null(incomplete$selected_fit)
  expect_match(incomplete$folds$message[1L], "two distinct positive amounts")
  expect_error(blocked(data, replace(folds, 1L, 2L)), "same fold")

  measured <- data
  for (fold in seq_len(4L)) {
    rows <- which(folds == fold)
    measured$t1[rows[1L]] <- NA_real_
    measured$t3[rows[2L]] <- NA_real_
  }
  for (family in list(tweedie(p = 1.5), tweedie())) {
    observed <- blocked(measured, family = family)
    expect_true(observed$complete, info = paste(observed$folds$message, collapse = "\n"))
    expect_equal(observed$folds$n_train, rep(318L, 4L))
    expect_equal(observed$folds$n_held, rep(106L, 4L))
    held_zeros <- vapply(seq_len(4L), function(fold) {
      sum(measured[folds == fold, c("t1", "t2", "t3")] == 0, na.rm = TRUE)
    }, integer(1L))
    expect_equal(observed$folds$zeros_held, held_zeros)
    expect_equal(trained$cells, 318L)
    expect_equal(nobs(observed$selected_fit), 424L)
    shortcut <- suppressMessages(gllvmTMB(model, measured, unit = "group", cluster = "group",
      family = family, control = control, rank_candidates = list(phy = 0L, tip = 0L),
      rank_criterion = "blocked_cv", rank_folds = folds))
    expect_identical(shortcut$select_lv$folds, observed$folds)
    expect_identical(shortcut$opt$par, observed$selected_fit$opt$par)
  }
  baseline <- blocked(measured)
  training <- trained
  changed <- measured
  position <- which(folds == 1L & !is.na(changed$t1) & changed$t1 > 0)[1L]
  changed$t1[position] <- 3 * changed$t1[position]
  perturbation <- blocked(changed)
  expect_identical(trained, training)
  expect_gt(abs(perturbation$folds$log_score[1L] - baseline$folds$log_score[1L]), 1e-3)

  insufficient <- measured
  positive_training <- which(folds != 1L & !is.na(insufficient$t1) & insufficient$t1 > 0)
  insufficient$t1[positive_training[-1L]] <- NA_real_
  incomplete <- blocked(insufficient)
  expect_false(incomplete$complete)
  expect_null(incomplete$selected_fit)
  expect_match(incomplete$folds$message[1L], "two distinct positive amounts")
  expect_equal(incomplete$folds$n_held[1L], 106L)
})

test_that("Tweedie held score distinguishes mass from positive density", {
  beta <- rep(-2.2, 2L)
  covariance <- matrix(0.45 * 0.06^2, 2L, 2L)
  diag(covariance) <- 0.06^2 + 0.04^2
  phi <- 0.43
  p <- 1.5
  point <- function(y, C) {
    use <- seq_along(y)
    normalizer <- vapply(y, .lv_tweedie_log_normalizer, numeric(1L), phi = phi, power = p)
    .lv_tweedie_predictive_loglik(y, beta[use], C, rep(phi, length(y)), rep(p, length(y)), use, normalizer)
  }
  training <- point(0.07, covariance[1L, 1L, drop = FALSE])
  expect_lt(point(c(0.07, 0), covariance) - training, 0)
  expect_equal(point(c(0.07, 0.025), covariance) - training, 1.435873, tolerance = 1e-5)
})
