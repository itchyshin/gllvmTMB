test_that("Gaussian–Gamma–NB2 animal CV uses whole groups and matches the fitting shortcut", {
  asset <- function(suffix) {
    system.file("extdata", paste0("structured-rank-mixed-gaussian", suffix),
                package = "gllvmTMB")
  }
  data <- read.csv(asset("-gamma-nb2.csv"))
  A <- as.matrix(read.csv(asset("-nb2-kernel.csv"), header = FALSE))
  labels <- seq_len(nrow(A))
  dimnames(A) <- list(labels, labels)
  data$group <- factor(data$group, levels = labels)
  model <- traits(measurement, count_a, amount) ~ 1 +
    animal_latent(0 + trait | group, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | group, d = "auto", unique = TRUE)
  family <- list(measurement = gaussian(), count_a = nbinom2(), amount = Gamma(link = "log"))
  control <- gllvmTMBcontrol(se = FALSE)
  missing <- miss_control(response = "include")
  set.seed(5062)
  cv <- select_lv(model, data, family = family, ranks = list(animal = 0:1, tip = 0:1),
                  criterion = "blocked_cv", folds = data$fold, missing = missing,
                  control = control, silent = TRUE)
  set.seed(5062)
  fit <- gllvmTMB(model, data, family = family, rank_criterion = "blocked_cv",
                   rank_folds = data$fold, missing = missing, control = control, silent = TRUE)
  expect_true(cv$complete)
  expect_equal(nrow(cv$folds), 16L)
  expect_true(all(cv$folds$n_train == 351L & cv$folds$n_held == 117L))
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_identical(fit$select_lv$folds, cv$folds)
  expect_identical(fit$select_lv$selected_ranks, cv$selected_ranks)
  expect_identical(cv$selected_ranks, list(animal = 1L, tip = 1L))

  invalid <- data
  invalid$count_a[invalid$fold != 1L & !is.na(invalid$count_a)] <- 0
  incomplete <- select_lv(model, invalid, family = family, ranks = list(animal = 0L, tip = 0L),
                          criterion = "blocked_cv", folds = invalid$fold, missing = missing,
                          control = control, silent = TRUE)
  expect_false(incomplete$complete)
  expect_null(incomplete$selected_ranks)
  expect_true(is.na(incomplete$folds$log_score[incomplete$folds$fold == 1L]))
})
