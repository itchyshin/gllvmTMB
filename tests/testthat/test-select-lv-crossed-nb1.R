test_that("crossed NB1 ranks qualify under BIC and whole-group CV", {
  skip_on_cran()
  asset <- function(file) system.file("extdata", file, package = "gllvmTMB")
  data <- read.csv(asset("rank-crossed-nb1.csv"))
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
  candidates <- list(0L, 0:1)
  folds <- as.integer(data$left)
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  bic <- select_lv(model, data, unit = "measurement", family = nbinom1(),
                   ranks = candidates, criterion = "bic", control = control)
  cv <- select_lv(model, data, unit = "measurement", family = nbinom1(),
                  ranks = candidates, criterion = "blocked_cv", folds = folds,
                  control = control)
  auto <- gllvmTMB(model, data, unit = "measurement", family = nbinom1(),
                   rank_candidates = candidates, rank_criterion = "blocked_cv",
                   rank_folds = folds, control = control)

  expect_true(bic$complete)
  expect_equal(bic$selected_ranks, list(left = 0L, right = 0L))
  expect_equal(bic$table$npar, c(20, 25))
  expect_equal(bic$table$nobs, c(100, 100))
  expect_true(cv$complete)
  expect_equal(cv$selected_ranks, list(left = 0L, right = 1L))
  expect_equal(nrow(cv$folds), 10L)
  expect_true(all(cv$folds$n_train == 80 & cv$folds$n_held == 20))
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_identical(cv$table, auto$select_lv$table)
  expect_identical(cv$folds, auto$select_lv$folds)
  expect_identical(cv$selected_fit$opt$par, auto$opt$par)
})
