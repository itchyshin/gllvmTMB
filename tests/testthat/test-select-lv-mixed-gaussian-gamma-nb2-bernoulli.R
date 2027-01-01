test_that("Gaussian, Gamma, NB2 and Bernoulli ranks use the same measured cells and folds", {
  asset <- function(name) system.file("extdata", name, package = "gllvmTMB")
  data <- read.csv(asset("structured-rank-mixed-gaussian-gamma-nb2-bernoulli.csv"))
  K <- as.matrix(read.csv(asset("structured-rank-mixed-gaussian-nb2-kernel.csv"),
                          header = FALSE))
  groups <- seq_len(nrow(K))
  dimnames(K) <- list(groups, groups)
  data$group <- factor(data$group, levels = groups)
  model <- traits(measurement, count_a, amount, binary) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  family <- list(measurement = gaussian(), count_a = nbinom2(), amount = Gamma(link = "log"), binary = binomial())
  ranks <- list(phy = 0:1, tip = 0:1)
  control <- gllvmTMBcontrol(se = FALSE)
  missing <- miss_control(response = "include")

  set.seed(5062)
  ic <- select_lv(model, data, unit = "group", cluster = "group", family = family,
                  ranks = ranks, criterion = "bic", control = control, missing = missing)
  set.seed(5062)
  cv <- select_lv(model, data, unit = "group", cluster = "group", family = family,
                  ranks = ranks, criterion = "blocked_cv", folds = data$fold,
                  control = control, missing = missing)

  set.seed(5062)
  fit <- gllvmTMB(model, data, unit = "group", cluster = "group", family = family,
                  control = control, missing = missing, rank_candidates = ranks,
                  rank_criterion = "blocked_cv", rank_folds = data$fold)

  expect_true(ic$complete, info = paste(ic$table$message, collapse = "; "))
  expect_true(cv$complete, info = paste(cv$folds$message, collapse = "; "))
  expect_equal(ic$table$npar, c(15L, 19L, 19L, 23L))
  expect_equal(ic$table$nobs, rep(624L, 4L))
  expect_equal(ic$table$bic, -2 * ic$table$loglik + log(624) * ic$table$npar)
  expect_equal(nrow(cv$folds), 16L)
  expect_equal(cv$folds$n_train, rep(468L, 16L))
  expect_equal(cv$folds$n_held, rep(156L, 16L))
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_identical(fit$select_lv$table, cv$table)
  expect_identical(fit$select_lv$folds, cv$folds)
  expect_identical(fit$opt$par, cv$selected_fit$opt$par)
  expect_named(.lv_mixed_nb2_sizes(cv$selected_fit), "count_a")

  auto_model <- traits(measurement, count_a, amount, binary) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE, d = "auto") +
    latent(0 + trait | group, unique = TRUE, d = "auto")
  set.seed(5062)
  automatic <- gllvmTMB(auto_model, data, family = family, control = control, missing = missing)
  set.seed(5062)
  positional <- select_lv(model, data, family = family, ranks = unname(ranks),
                          criterion = "bic", control = control, missing = missing)
  expect_identical(automatic$select_lv$table, ic$table)
  expect_identical(positional$table, ic$table)
  expect_identical(positional$terms$term, c("phy", "tip"))
  expect_identical(automatic$opt$par, ic$selected_fit$opt$par)

  invalid <- data
  invalid$binary[data$fold != 1L & !is.na(data$binary)] <- 0
  failed <- select_lv(model, invalid, family = family, ranks = list(0L, 0L),
                      criterion = "blocked_cv", folds = data$fold, control = control,
                      missing = missing)
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_match(failed$folds$message[failed$folds$fold == 1L], "Bernoulli.*both outcomes")
})
