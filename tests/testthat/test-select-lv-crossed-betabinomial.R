test_that("crossed beta-binomial ranks use labelled kernels and grouped trials", {
  skip_on_cran()
  asset <- function(name) system.file("extdata", name, package = "gllvmTMB")
  data <- read.csv(asset("rank-crossed-betabinomial.csv"))
  data$left <- factor(data$left)
  data$right <- factor(data$right)
  read_kernel <- function(file, groups) {
    K <- as.matrix(read.csv(asset(file), header = FALSE))
    dimnames(K) <- list(levels(groups), levels(groups))
    K
  }
  K_left <- read_kernel("rank-crossed-left.csv", data$left)
  K_right <- read_kernel("rank-crossed-right.csv", data$right)
  model <- traits(t1 = cbind(t1, 24L - t1), t2 = cbind(t2, 24L - t2),
                  t3 = cbind(t3, 24L - t3), t4 = cbind(t4, 24L - t4),
                  t5 = cbind(t5, 24L - t5)) ~ 1 +
    kernel_latent(left, K = K_left, name = "left", d = "auto", unique = TRUE) +
    kernel_latent(right, K = K_right, name = "right", d = "auto", unique = TRUE)
  candidates <- list(left = 0L, right = 0:1)
  folds <- as.integer(data$left)
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  bic <- select_lv(model, data, unit = "measurement", family = betabinomial(),
                   ranks = candidates, criterion = "bic", control = control)
  cv <- select_lv(model, data, unit = "measurement", family = betabinomial(),
                  ranks = candidates, criterion = "blocked_cv", folds = folds,
                  control = control)
  auto <- gllvmTMB(model, data, unit = "measurement", family = betabinomial(),
                   rank_candidates = candidates, rank_criterion = "blocked_cv",
                   rank_folds = folds, control = control)

  expect_true(bic$complete)
  expect_equal(unname(unlist(bic$selected_ranks)), c(0, 0))
  expect_equal(bic$table$npar, c(20, 25))
  expect_equal(bic$table$nobs, c(100, 100))
  expect_true(cv$complete)
  expect_equal(unname(unlist(cv$selected_ranks)), c(0, 0))
  expect_equal(nrow(cv$folds), 10L)
  expect_true(all(cv$folds$n_train == 80 & cv$folds$n_held == 20))
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_identical(cv$table, auto$select_lv$table)
  expect_identical(cv$folds, auto$select_lv$folds)
  expect_identical(cv$selected_fit$opt$par, auto$opt$par)
  right_folds <- as.integer(data$right)
  right_cv <- select_lv(model, data, unit = "measurement", family = betabinomial(),
                        ranks = candidates, criterion = "blocked_cv", folds = right_folds,
                        control = control)
  expect_true(right_cv$complete)
  expect_identical(right_cv$selected_ranks, list(left = 0L, right = 0L))
  expect_equal(nrow(right_cv$folds), 8L)
  expect_true(all(right_cv$folds$n_train == 75 & right_cv$folds$n_held == 25))
  expect_true(all(is.finite(right_cv$folds$log_score)))

  expect_error(select_lv(model, data, unit = "measurement", family = betabinomial(),
                         ranks = candidates, criterion = "blocked_cv",
                         folds = seq_len(nrow(data)), control = control),
               "whole groups of exactly one source", fixed = TRUE)
})
