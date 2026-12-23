make_hurdle_rank_fixture <- function(strength = 0) {
  set.seed(2915L)
  labels <- sprintf("g%02d", 1:32)
  groups <- rep(seq_along(labels), each = 6L)
  K <- 0.75^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  phy <- t(chol(K)) %*% matrix(rnorm(96L), 32L)
  tip <- matrix(rnorm(96L), 32L)
  tip <- tip + strength * tcrossprod(tip[, 1L], c(0.6, -0.7, 0.65))
  eta <- sweep(0.40 * phy + 0.40 * tip, 2L, c(0.3, 0.6, 0.8), "+")
  rate <- exp(eta[groups, ])
  present <- matrix(runif(576L), ncol = 3L) < rep(c(0.57, 0.68, 0.61), each = length(groups))
  quantile <- exp(-rate) - expm1(-rate) * matrix(runif(576L), ncol = 3L)
  y <- qpois(quantile, rate)
  y[!present] <- 0
  y[cbind(c(2, 63, 141), 1:3)] <- NA_real_
  data <- data.frame(group = factor(labels[groups], levels = labels),
                     t1 = y[, 1L], t2 = y[, 2L], t3 = y[, 3L])
  formula <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  list(data = data, formula = formula, folds = (groups - 1L) %% 4L + 1L,
       responses = c("t1", "t2", "t3"))
}

test_that("hurdle rank fits count measured zeros in the likelihood and criterion", {
  fixture <- make_hurdle_rank_fixture()
  data <- fixture$data
  y <- as.matrix(data[fixture$responses])
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  run <- function(family, data = fixture$data, criterion = "bic") {
    set.seed(2915L)
    suppressMessages(select_lv(fixture$formula, data, unit = "group", cluster = "group",
      family = family, ranks = ranks, criterion = criterion, control = control))
  }
  result <- run(hurdle_poisson())
  expect_true(result$complete, info = result$table$message)
  fit <- result$selected_fit
  expect_s3_class(fit, "gllvmTMB_hurdle_poisson")
  expect_s3_class(fit$count_fit, "gllvmTMB_multi")
  expect_identical(family(fit)$family, "hurdle_poisson")
  expect_output(print(fit), "Hurdle Poisson")

  count_data <- data
  count_data[fixture$responses] <- replace(y, which(y == 0), NA_real_)
  count <- run(truncated_poisson(), count_data)
  expect_true(count$complete, info = count$table$message)
  probability <- colMeans(y > 0, na.rm = TRUE)
  occurrence_ll <- sum(stats::dbinom(y > 0, 1, rep(probability, each = nrow(y)), log = TRUE), na.rm = TRUE)
  expect_equal(fit$occurrence$probability, unname(probability))
  expect_equal(fit$occurrence$logit, unname(qlogis(probability)))
  expect_equal(fit$occurrence$measured, unname(colSums(!is.na(y))))
  expect_equal(fit$occurrence$positive, unname(colSums(y > 0, na.rm = TRUE)))
  expect_equal(as.numeric(logLik(fit$count_fit)), count$table$loglik, tolerance = 1e-9)
  expect_equal(as.numeric(logLik(fit)), count$table$loglik + occurrence_ll, tolerance = 1e-9)
  expect_equal(attr(logLik(fit), "df"), 12)
  expect_equal(nobs(fit), sum(!is.na(y)))
  expect_equal(nobs(fit$count_fit), sum(y > 0, na.rm = TRUE))
  expect_identical(fit$observed, !is.na(y))
  expect_identical(fit$count_observed, !is.na(y) & y > 0)
  expect_equal(BIC(fit), result$table$bic)
  expect_equal(result$table$bic_sites, -2 * as.numeric(logLik(fit)) + log(32) * 12)
  expect_equal(AIC(fit), result$table$aic)
  expect_true(isTRUE(fit$count_fit$use$phylo_indep))
  expect_true(isTRUE(fit$count_fit$use$indep_B))

  set.seed(2915L)
  shortcut <- suppressMessages(gllvmTMB(fixture$formula, data, unit = "group", cluster = "group",
    family = hurdle_poisson(), control = control, rank_candidates = ranks, rank_criterion = "bic"))
  expect_identical(shortcut$select_lv$table, result$table)
  expect_identical(shortcut$occurrence, fit$occurrence)
  expect_identical(shortcut$count_fit$opt$par, fit$count_fit$opt$par)
  expect_error(gllvmTMB(fixture$formula, data, unit = "group", cluster = "group",
                       family = hurdle_poisson()), "rank_candidates")
  invalid <- data
  invalid$t1[1L] <- -1
  expect_error(run(hurdle_poisson(), invalid), "nonnegative integer counts")
  expect_error(run(hurdle_poisson(), transform(data, t1 = abs(t1) + 1)), "zeros and positive")
})

test_that("using only positive counts in the BIC penalty reverses the winning rank", {
  fixture <- make_hurdle_rank_fixture(strength = 1.71)
  y <- as.matrix(fixture$data[fixture$responses])
  set.seed(2915L)
  result <- suppressMessages(select_lv(fixture$formula, fixture$data, unit = "group", cluster = "group",
    family = hurdle_poisson(), ranks = list(phy = 0L, tip = 0:1), criterion = "bic",
    control = gllvmTMBcontrol(se = FALSE)))
  table <- result$table
  expect_true(result$complete, info = paste(table$message, collapse = "\n"))
  expect_equal(table$npar, c(12L, 15L))
  expect_equal(table$nobs, rep(sum(!is.na(y)), 2L))
  expect_equal(table$bic, -2 * table$loglik + log(sum(!is.na(y))) * table$npar)
  count_bic <- -2 * table$loglik + log(sum(y > 0, na.rm = TRUE)) * table$npar
  expect_identical(table$tip[which.min(count_bic)], 1L)
  expect_identical(result$selected_ranks$tip, 0L)
  expect_equal(BIC(result$selected_fit), table$bic[result$winner])
})

test_that("hurdle held scoring uses training occurrence rates even for all-zero folds", {
  fixture <- make_hurdle_rank_fixture()
  data <- fixture$data
  folds <- fixture$folds
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  cv <- function(data, shortcut = FALSE) {
    set.seed(2915L)
    if (shortcut) {
      return(suppressMessages(gllvmTMB(fixture$formula, data, unit = "group", cluster = "group",
        family = hurdle_poisson(), control = control, rank_candidates = ranks,
        rank_criterion = "blocked_cv", rank_folds = folds)))
    }
    suppressMessages(select_lv(fixture$formula, data, unit = "group", cluster = "group",
      family = hurdle_poisson(), control = control, ranks = ranks, criterion = "blocked_cv", folds = folds))
  }
  first <- folds == 1L
  for (name in fixture$responses) data[[name]][first & !is.na(data[[name]])] <- 0
  y <- as.matrix(data[fixture$responses])
  training_point <- NULL
  held_score <- gllvmTMB:::.lv_hurdle_blocked_score
  local_mocked_bindings(
    .lv_hurdle_blocked_score = function(fit, responses, counts, training, groups, kernel) {
      if (identical(training, !first)) {
        training_point <<- list(occurrence = fit$occurrence, par = fit$count_fit$opt$par,
                                count_y = fit$count_fit$tmb_data$y, loglik = logLik(fit))
      }
      held_score(fit, responses, counts, training, groups, kernel)
    },
    .package = "gllvmTMB"
  )
  result <- cv(data)
  base_training <- training_point
  expect_true(result$complete, info = paste(result$folds$message, collapse = "\n"))
  expect_equal(result$folds$log_score[1L],
    sum(colSums(!is.na(y[first, , drop = FALSE])) * log1p(-colMeans(y[!first, , drop = FALSE] > 0, na.rm = TRUE))),
    tolerance = 1e-6)
  expect_equal(result$folds$positive_held[1L], 0)
  expect_equal(result$folds$n_held[1L], sum(!is.na(y[first, , drop = FALSE])))
  expect_equal(result$folds$groups_held, rep(8L, 4L))
  expect_equal(result$folds$missing_held[1L], sum(is.na(y[first, , drop = FALSE])))
  expect_equal(nobs(result$selected_fit), sum(!is.na(y)))
  expect_equal(result$selected_fit$n_groups, 32L)
  shortcut <- cv(data, shortcut = TRUE)
  expect_identical(shortcut$select_lv$folds, result$folds)
  expect_identical(shortcut$count_fit$opt$par, result$selected_fit$count_fit$opt$par)

  changed <- data
  held_row <- which(first & !is.na(changed$t1))[1L]
  changed$t1[held_row] <- 2
  positive_held <- cv(changed)
  expect_identical(training_point, base_training)
  expect_gt(abs(positive_held$folds$log_score[1L] - result$folds$log_score[1L]), 1e-3)
  changed$t1[held_row] <- 6
  count_changed <- cv(changed)
  expect_identical(training_point, base_training)
  expect_gt(abs(count_changed$folds$log_score[1L] - positive_held$folds$log_score[1L]), 1e-3)

  data$t1[which(!first & data$t1 > 0)] <- 1
  data$t1[held_row] <- 3
  failed <- cv(data)
  expect_false(failed$complete)
  expect_equal(nrow(failed$folds), 4L)
  expect_match(failed$folds$message[1L], "a count above one")
  expect_true(any(is.finite(failed$folds$log_score)))
  expect_null(failed$winner)
  expect_null(failed$selected_fit)
  err <- tryCatch(cv(data, shortcut = TRUE), gllvmTMB_rank_selection_no_fit = identity)
  expect_identical(err$rank_selection$folds, failed$folds)
})
