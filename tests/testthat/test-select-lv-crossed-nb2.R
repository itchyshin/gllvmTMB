test_that("crossed NB2 ranks qualify for BIC and blocked CV", {
  skip_on_cran()
  asset <- function(file) system.file("extdata", file, package = "gllvmTMB")
  data <- read.csv(asset("rank-crossed-nb2.csv"))
  data$left <- factor(data$left)
  data$right <- factor(data$right)
  read_kernel <- function(file, groups) {
    K <- as.matrix(read.csv(asset(file), header = FALSE))
    dimnames(K) <- list(levels(groups), levels(groups))
    K
  }
  K_left <- read_kernel("rank-crossed-left.csv", data$left)
  K_right <- read_kernel("rank-crossed-right.csv", data$right)
  model <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(left, K = K_left, name = "left", d = "auto", unique = TRUE) +
    kernel_latent(right, K = K_right, name = "right", d = "auto", unique = TRUE)
  candidates <- list(left = 0L, right = 0:1)
  folds <- as.integer(data$left)
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)

  bic <- select_lv(model, data, unit = "measurement", family = nbinom2(),
                   ranks = candidates, criterion = "bic", control = control)
  cv <- select_lv(model, data, unit = "measurement", family = nbinom2(),
                  ranks = candidates, criterion = "blocked_cv", folds = folds, control = control)
  fit <- gllvmTMB(model, data, unit = "measurement", family = nbinom2(),
                  rank_candidates = candidates, rank_criterion = "blocked_cv",
                  rank_folds = folds, control = control)
  expect_true(bic$complete)
  expect_true(cv$complete)
  expect_equal(unname(unlist(bic$selected_ranks)), c(0, 0))
  expect_equal(unname(unlist(cv$selected_ranks)), c(0, 0))
  expect_equal(bic$table$npar, c(20, 25))
  expect_equal(bic$table$nobs, c(100, 100))
  expect_equal(nrow(cv$folds), 10L)
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_identical(cv$table, fit$select_lv$table)
  expect_identical(cv$folds, fit$select_lv$folds)
})

test_that("crossed NB2 blocked CV scores every fold with three kernels", {
  skip_on_cran()
  asset <- function(file) system.file("extdata", file, package = "gllvmTMB")
  data <- read.csv(asset("rank-crossed-nb2.csv"))
  data$third <- factor((data$left + data$right - 2L) %% 5L + 1L)
  data$left <- factor(data$left)
  data$right <- factor(data$right)
  read_kernel <- function(file, groups) {
    K <- as.matrix(read.csv(asset(file), header = FALSE))
    dimnames(K) <- list(levels(groups), levels(groups))
    K
  }
  K_left <- read_kernel("rank-crossed-left.csv", data$left)
  K_right <- read_kernel("rank-crossed-right.csv", data$right)
  K_third <- 0.4 ^ abs(outer(1:5, 1:5, "-"))
  dimnames(K_third) <- list(levels(data$third), levels(data$third))
  model <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(left, K = K_left, name = "left", d = "auto", unique = TRUE) +
    kernel_latent(right, K = K_right, name = "right", d = "auto", unique = TRUE) +
    kernel_latent(third, K = K_third, name = "third", d = "auto", unique = TRUE)
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)

  cv <- select_lv(model, data, unit = "measurement", family = nbinom2(),
                  ranks = list(0L, 0L, 0:1), criterion = "blocked_cv",
                  folds = as.integer(data$left), control = control)

  # Two candidate rank sets times five held-out left groups.
  expect_true(cv$complete)
  expect_equal(nrow(cv$folds), 10L)
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_true(all(is.na(cv$folds$message)))
  expect_named(cv$selected_ranks, c("left", "right", "third"))
})
