test_that("crossed Poisson ranks score all folds with BFGS", {
  skip_on_cran()
  asset <- function(file) system.file("extdata", file, package = "gllvmTMB")
  data <- read.csv(asset("rank-crossed-poisson.csv"))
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
  candidates <- list(0L, 0L, 0:1)
  folds <- as.integer(data$left)
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L,
                             optimizer = "optim", optArgs = list(method = "BFGS"))

  bic <- select_lv(model, data, unit = "measurement", family = poisson(),
                   ranks = candidates, criterion = "bic", control = control)
  cv <- select_lv(model, data, unit = "measurement", family = poisson(),
                  ranks = candidates, criterion = "blocked_cv", folds = folds,
                  control = control)
  fit <- gllvmTMB(model, data, unit = "measurement", family = poisson(),
                  rank_candidates = candidates, rank_criterion = "blocked_cv",
                  rank_folds = folds, control = control)
  expect_true(bic$complete)
  expect_true(cv$complete)
  expect_equal(unname(unlist(bic$selected_ranks)), c(0, 0, 0))
  expect_equal(unname(unlist(cv$selected_ranks)), c(0, 0, 1))
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_equal(nrow(cv$folds), 10L)
  expect_identical(cv$table, fit$select_lv$table)
  expect_identical(cv$folds, fit$select_lv$folds)

  masked <- data
  masked[1L, paste0("t", 1:5)] <- NA
  # A label unique to an entirely unmeasured row must not increase BIC's N.
  sites <- as.character(masked$right)
  sites[1L] <- "unmeasured"
  fixed_grid <- list(0L, 0L, 0L)
  site_bic <- select_lv(model, masked, unit = "measurement", family = poisson(),
                        ranks = fixed_grid, criterion = "bic_sites",
                        site_groups = sites, control = control)
  site_fit <- gllvmTMB(model, masked, unit = "measurement", family = poisson(),
                       rank_candidates = fixed_grid, rank_criterion = "bic_sites",
                       site_groups = sites, control = control)
  expect_true(site_bic$complete)
  expect_equal(site_bic$sample_size$observed_groups, length(unique(sites[-1L])))
  expect_equal(site_bic$table$bic_sites,
               -2 * site_bic$table$loglik +
                 log(length(unique(sites[-1L]))) * site_bic$table$npar)
  expect_identical(site_bic$table, site_fit$select_lv$table)
  expect_error(select_lv(model, data, unit = "measurement", family = poisson(),
                         ranks = fixed_grid, criterion = "bic_sites"),
               "Supply site_groups", fixed = TRUE)
  expect_error(select_lv(model, data, unit = "measurement", family = poisson(),
                         ranks = fixed_grid, criterion = "bic_sites", site_groups = sites[-1L]),
               "one valid group label", fixed = TRUE)
  missing_level <- sites
  missing_level[1L] <- NA_character_
  missing_level <- factor(missing_level, exclude = NULL)
  expect_error(select_lv(model, data, unit = "measurement", family = poisson(),
                         ranks = fixed_grid, criterion = "bic_sites", site_groups = missing_level),
               "one valid group label", fixed = TRUE)
  expect_error(select_lv(model, data, unit = "measurement", family = poisson(),
                         ranks = fixed_grid, criterion = "bic", site_groups = sites),
               "requires crossed kernels with criterion", fixed = TRUE)
})
