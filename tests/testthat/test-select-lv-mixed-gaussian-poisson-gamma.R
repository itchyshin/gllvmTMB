test_that("public rank grids and shortcuts use Gaussian, Poisson and Gamma together", {
  asset <- function(name) system.file("extdata", name, package = "gllvmTMB")
  data <- read.csv(asset("structured-rank-mixed-gaussian-poisson-gamma.csv"))
  kernel <- as.matrix(read.csv(asset("structured-rank-mixed-poisson-gamma-kernel.csv"),
                               header = FALSE))
  groups <- as.character(seq_len(nrow(kernel)))
  dimnames(kernel) <- list(groups, groups)
  data$group <- factor(data$group, levels = groups)
  family <- list(t1 = gaussian(), t2 = Gamma(link = "log"), t3 = gaussian(),
                 t4 = poisson(), t5 = Gamma(link = "log"))
  model <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | group, vcv = kernel, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  ranks <- list(phy = 0:1, tip = 0:1)
  control <- gllvmTMBcontrol(se = FALSE)
  missing <- miss_control(response = "include")
  compare <- function(criterion, folds = NULL, input = data, candidates = ranks,
                      families = family) {
    set.seed(4115)
    suppressMessages(select_lv(
      model, input, unit = "group", cluster = "group", family = families,
      ranks = candidates, criterion = criterion, folds = folds, control = control,
      missing = missing
    ))
  }

  # Family-list order can differ from the order of response columns.
  shuffled <- family[c(4, 5, 1, 2, 3)]
  expect_identical(.lv_mixed_rank_families(shuffled, names(family)),
                   c(t1 = 0L, t2 = 4L, t3 = 0L, t4 = 2L, t5 = 4L))
  unsupported <- family
  unsupported$t4 <- binomial()
  expect_error(compare("bic", families = unsupported), "requires Gamma log paired with")

  ic <- compare("bic")
  expect_true(ic$complete, info = paste(ic$table$message, collapse = "; "))
  expect_equal(nrow(ic$table), 4L)
  expect_equal(ic$table$nobs, rep(392L, 4))
  expect_equal(ic$table$npar, c(18L, 23L, 23L, 28L))
  expect_equal(ic$table$bic, -2 * ic$table$loglik + log(392) * ic$table$npar)
  expect_equal(ic$table$bic_sites, -2 * ic$table$loglik + log(40) * ic$table$npar)

  cv <- compare("blocked_cv", data$fold)
  expect_true(cv$complete, info = paste(cv$folds$message, collapse = "; "))
  expect_equal(nrow(cv$folds), 16L)
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_equal(cv$folds$n_train, rep(294L, 16))
  expect_equal(cv$folds$n_held, rep(98L, 16))
  expect_equal(cv$selected_ranks, list(phy = 1L, tip = 1L))
  expect_equal(nobs(cv$selected_fit), 392L)
  fit <- cv$selected_fit
  tmb <- fit$tmb_data
  trait <- levels(fit$data[[fit$trait_col]])[tmb$trait_id + 1L]
  row <- fit$traits_meta$source_row
  observed <- as.matrix(data[names(family)])[cbind(row, match(trait, names(family)))]
  expect_identical(as.logical(tmb$is_y_observed), !is.na(observed))
  expect_identical(tmb$family_id_vec, unname(c(t1 = 0L, t2 = 4L, t3 = 0L, t4 = 2L, t5 = 4L)[trait]))
  expect_equal(tmb$y[tmb$is_y_observed == 1L], observed[!is.na(observed)])
  expect_named(.gllvmTMB_gamma_shapes(fit), c("t2", "t5"))

  set.seed(4115)
  shortcut <- suppressMessages(gllvmTMB(
    model, data, unit = "group", cluster = "group", family = family, control = control,
    missing = missing, rank_candidates = ranks, rank_criterion = "blocked_cv",
    rank_folds = data$fold
  ))
  expect_identical(shortcut$select_lv$table, cv$table)
  expect_identical(shortcut$select_lv$folds, cv$folds)
  expect_identical(shortcut$select_lv$selected_ranks, cv$selected_ranks)
  expect_identical(shortcut$opt$par, cv$selected_fit$opt$par)
  expect_identical(logLik(shortcut), logLik(cv$selected_fit))

  set.seed(4115)
  shortcut_ic <- suppressMessages(gllvmTMB(
    model, data, unit = "group", cluster = "group", family = family, control = control,
    missing = missing, rank_candidates = ranks, rank_criterion = "bic"
  ))
  expect_identical(shortcut_ic$select_lv$table, ic$table)
  expect_identical(shortcut_ic$select_lv$selected_ranks, ic$selected_ranks)
  expect_identical(shortcut_ic$opt$par, ic$selected_fit$opt$par)

  # One fold has only measured counts. Gaussian and Gamma still inform training.
  discrete_holdout <- data
  discrete_holdout[data$fold == 1L, c("t1", "t2", "t3", "t5")] <- NA_real_
  discrete_cv <- compare("blocked_cv", data$fold, discrete_holdout,
                         candidates = list(phy = 0L, tip = 0L))
  expect_true(discrete_cv$complete, info = paste(discrete_cv$folds$message, collapse = "; "))
  held <- subset(discrete_cv$folds, fold == 1L)
  expect_equal(held$n_held, sum(data$fold == 1L & !is.na(data$t4)))
  expect_lte(held$log_score, 0)

  zero_training_counts <- data
  zero_training_counts$t4[data$fold != 1L & !is.na(data$t4)] <- 0L
  failed <- compare("blocked_cv", data$fold, zero_training_counts,
                    candidates = list(phy = 0L, tip = 0L))
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_true(is.na(failed$folds$log_score[failed$folds$fold == 1L]))
  expect_match(failed$folds$message[failed$folds$fold == 1L], "positive.*count")
})

test_that("the mixed score checks log mass for measured discrete holdouts", {
  responses <- data.frame(measurement = c(.2, .4, NA_real_), count = c(1, 2, 1))
  training <- c(TRUE, TRUE, FALSE)
  fit <- list(family_input = list(measurement = gaussian(), count = poisson()),
              report = list(sigma_eps = .2))
  result <- list(fit = fit, nobs = 4L, loglik = -3)
  held_increment <- 1
  testthat::local_mocked_bindings(
    .lv_blocked_group_distribution = function(fit, responses, training, groups, kernel) {
      values <- as.matrix(responses)
      measured <- which(!is.na(values), arr.ind = TRUE)
      list(y = values[measured], mean = numeric(nrow(measured)), covariance = diag(nrow(measured)),
           trait = measured[, 2L], train_cells = training[measured[, 1L]])
    },
    .lv_mixed_laplace = function(y, ...) {
      result$loglik + if (length(y) > result$nobs) held_increment else 0
    },
    .package = "gllvmTMB"
  )
  score <- function(values) .lv_mixed_blocked_log_score(
    result, values, training, seq_len(nrow(values)), diag(nrow(values)), c(TRUE, FALSE)
  )

  expect_error(score(responses), "joint held log mass is positive")
  held_increment <- 0
  expect_equal(score(responses), 0)

  # With a measured Gaussian holdout, the joint score includes a density.
  held_increment <- 1
  responses$measurement[3L] <- .25
  expect_equal(score(responses), 1)
})
