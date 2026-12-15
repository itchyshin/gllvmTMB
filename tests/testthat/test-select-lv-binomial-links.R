test_that("structured binomial information criteria keep non-logit links and trial counts", {
  set.seed(121428)
  groups <- 1:24
  group <- rep(groups, each = 6L)
  labels <- as.character(groups)
  K <- 0.58^abs(outer(groups, groups, "-"))
  dimnames(K) <- list(labels, labels)
  unit <- factor(labels[group], levels = labels)
  f_single <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) + latent(0 + trait | unit, unique = TRUE)
  f_group <- traits(t1 = cbind(s1, f1), t2 = cbind(s2, f2), t3 = cbind(s3, f3)) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) + latent(0 + trait | unit, unique = TRUE)
  draw <- function(root, loading, sd) {
    outer(drop(root %*% rnorm(length(groups))), loading) +
      sweep(root %*% matrix(rnorm(3L * length(groups)), length(groups)), 2L, sd, "*")
  }
  phy <- draw(t(chol(K)), c(0.40, -0.35, 0.27), c(0.24, 0.26, 0.25))
  tip <- draw(diag(length(groups)), c(0.40, 0.45, -0.32), c(0.29, 0.31, 0.28))
  eta <- (phy + tip)[group, , drop = FALSE]
  n <- outer(seq_along(group), 1:3, function(i, j) 6L + (i + 3L * j) %% 7L)
  select <- function(f, data, family, criterion = "bic", folds = NULL) suppressMessages(select_lv(
    f, data, unit = "unit", cluster = "unit", ranks = list(phy = 0L, tip = 0L),
    criterion = criterion, folds = folds, family = family, control = gllvmTMBcontrol(se = FALSE)
  ))

  folds <- (group - 1L) %/% 6L + 1L
  for (link in c("probit", "cloglog")) {
    family <- binomial(link)
    intercepts <- if (link == "probit") c(-0.10, 0.12, -0.04) else c(-0.47, -0.25, -0.40)
    p <- family$linkinv(sweep(eta, 2L, intercepts, "+"))
    success <- matrix(rbinom(length(p), n, p), nrow(p), 3L)
    binary <- matrix(rbinom(length(p), 1L, p), nrow(p), 3L)
    fail <- n - success
    data <- data.frame(unit, s1 = success[, 1L], s2 = success[, 2L], s3 = success[, 3L],
                       f1 = fail[, 1L], f2 = fail[, 2L], f3 = fail[, 3L])
    grouped <- select(f_group, data, family)
    expect_true(grouped$complete, info = grouped$table$message)
    tmb <- grouped$selected_fit$tmb_data
    expect_equal(tmb$link_id_vec, rep.int(match(link, c("logit", "probit", "cloglog")) - 1L, length(n)))
    expect_equal(sum(tmb$n_trials), sum(n))
    expect_equal(grouped$table$nobs, length(n))
    expect_equal(grouped$table$npar, 9L)
    expect_equal(grouped$table$bic, -2 * grouped$table$loglik + log(length(n)) * grouped$table$npar)
    expect_error(select(f_group, data, family, "blocked_cv"), "Supply one nonmissing fold label")
    measured_data <- data
    for (fold in seq_len(4L)) {
      rows <- which(folds == fold)
      measured_data$s1[rows[1L]] <- NA_integer_
      measured_data$f3[rows[2L]] <- NA_integer_
    }
    mask <- !is.na(as.matrix(measured_data[c("s1", "s2", "s3")])) &
      !is.na(as.matrix(measured_data[c("f1", "f2", "f3")]))
    masked_grouped <- select(f_group, measured_data, family)
    expect_true(masked_grouped$complete, info = masked_grouped$table$message)
    expect_equal(masked_grouped$table$nobs, 424L)
    tmb <- masked_grouped$selected_fit$tmb_data
    expect_equal(sum(tmb$n_trials[tmb$is_y_observed == 1L]), sum(n[mask]))
    grouped_cv <- select(f_group, measured_data, family, "blocked_cv", folds)
    expect_true(grouped_cv$complete, info = paste(grouped_cv$folds$message, collapse = "; "))
    expect_equal(grouped_cv$folds$n_train, rep(318L, 4L))
    expect_equal(grouped_cv$folds$n_held, rep(106L, 4L))
    expect_equal(grouped_cv$folds$trials_held, vapply(seq_len(4L), function(fold) {
      sum(n[mask & folds == fold])
    }, integer(1L)))
    shortcut <- suppressMessages(gllvmTMB(f_group, measured_data, unit = "unit", cluster = "unit",
      family = family, control = gllvmTMBcontrol(se = FALSE), rank_candidates = list(phy = 0L, tip = 0L),
      rank_criterion = "blocked_cv", rank_folds = folds))
    expect_identical(shortcut$select_lv$folds, grouped_cv$folds)
    expect_identical(shortcut$opt$par, grouped_cv$selected_fit$opt$par)
    binary_data <- data.frame(unit, t1 = binary[, 1L], t2 = binary[, 2L], t3 = binary[, 3L])
    single <- select(f_single, binary_data, family)
    expect_true(single$complete, info = single$table$message)
    expect_equal(single$selected_fit$tmb_data$n_trials, rep.int(1, length(n)))
    expect_equal(single$table$npar, 9L)
    binary_data[!mask[, 1L], "t1"] <- NA_integer_
    binary_data[!mask[, 3L], "t3"] <- NA_integer_
    masked_single <- select(f_single, binary_data, family, "blocked_cv", folds)
    expect_true(masked_single$complete, info = paste(masked_single$folds$message, collapse = "; "))
    expect_equal(masked_single$folds$trials_held, rep(106L, 4L))
    expect_equal(nobs(masked_single$selected_fit), 424L)
    if (link == "probit") {
      binary_data$t1[folds != 1L & !is.na(binary_data$t1)] <- 0L
      incomplete <- suppressWarnings(select(f_single, binary_data, family, "blocked_cv", folds))
      held_first <- incomplete$folds[incomplete$folds$fold == 1L, ]
      expect_equal(nrow(incomplete$folds), 4L)
      expect_true(is.na(held_first$log_score))
      expect_match(held_first$message, "success|outcome")
      expect_false(incomplete$complete)
      expect_false(incomplete$provisional)
      expect_null(incomplete$selected_fit)
    }
  }
})

test_that("non-logit binomial block likelihood preserves held denominators", {
  groups <- rep(1:2, c(4L, 3L))
  means <- rep(0.22, length(groups))
  sd <- sqrt(c(0.58, 0.77))
  covariance <- ((sd %o% sd) * matrix(c(1, 0.45, 0.45, 1), 2L))[groups, groups]
  successes <- c(0L, 3L, 1L, 4L, 2L, 0L, 3L)
  trials <- c(2L, 4L, 3L, 6L, 5L, 3L, 4L)
  expected <- c(probit = -5.43185135565103, cloglog = -5.44499099375624)
  changed <- c(probit = -5.81251108991290, cloglog = -5.86735699150529)
  for (link in names(expected)) {
    density <- function(i, n = trials) .lv_binomial_link_laplace(
      successes[i], n[i], means[i], covariance[i, i, drop = FALSE], link
    )
    expect_equal(density(seq_along(trials)) - density(1:4), expected[[link]], tolerance = 1e-9)
    modified <- replace(trials, 5L, 7L)
    expect_identical(density(1:4), density(1:4, modified))
    expect_equal(density(seq_along(trials), modified) - density(1:4), changed[[link]], tolerance = 1e-9)
  }
})

test_that("diagonal binomial fits screen the joint link-scale SD", {
  fit <- list(tmb_data = list(Ainv_phy_rr = diag(c(1, 0.5))))
  phy_variance <- c(1e-12, 31)
  testthat::local_mocked_bindings(
    extract_Sigma = function(fit, level, ...) list(
      Sigma = diag(if (level == "phy") phy_variance else c(1, 2))
    ),
    .package = "gllvmTMB"
  )
  expect_match(.lv_binomial_diagonal_sd_diagnostic(fit), "link-scale SD reached 8")
  phy_variance[2L] <- 1
  expect_null(.lv_binomial_diagonal_sd_diagnostic(fit))
})
