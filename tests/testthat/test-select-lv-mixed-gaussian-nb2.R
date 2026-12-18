test_that("Gaussian and NB2 named ranks use the same measured cells and folds", {
  asset <- function(name) system.file("extdata", name, package = "gllvmTMB")
  data <- read.csv(asset("structured-rank-mixed-gaussian-nb2.csv"))
  K <- as.matrix(read.csv(asset("structured-rank-mixed-gaussian-nb2-kernel.csv"),
                          header = FALSE))
  groups <- seq_len(nrow(K))
  dimnames(K) <- list(groups, groups)
  data$group <- factor(data$group, levels = groups)
  model <- traits(measurement, count_a, count_b) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  family <- list(measurement = gaussian(), count_a = nbinom2(), count_b = nbinom2())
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
  expect_equal(ic$table$npar, c(12L, 15L, 15L, 18L))
  expect_equal(ic$table$nobs, rep(468L, 4L))
  expect_equal(ic$table$bic, -2 * ic$table$loglik + log(468) * ic$table$npar)
  expect_equal(nrow(cv$folds), 16L)
  expect_equal(cv$folds$n_train, rep(351L, 16L))
  expect_equal(cv$folds$n_held, rep(117L, 16L))
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_identical(fit$select_lv$table, cv$table)
  expect_identical(fit$select_lv$folds, cv$folds)
  expect_identical(fit$opt$par, cv$selected_fit$opt$par)
  expect_named(.lv_mixed_nb2_sizes(cv$selected_fit), c("count_a", "count_b"))

  auto_model <- traits(measurement, count_a, count_b) ~ 1 +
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

  compare_zero <- function(input) {
    set.seed(5062)
    select_lv(model, input, unit = "group", cluster = "group", family = family,
              ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = data$fold,
              control = control, missing = missing)
  }
  discrete <- data
  discrete$measurement[data$fold == 1L] <- NA_real_
  discrete_cv <- compare_zero(discrete)
  expect_true(discrete_cv$complete)
  held <- subset(discrete_cv$folds, fold == 1L)
  expect_equal(held$n_held, 78L)
  expect_lte(held$log_score, 0)

  no_count <- data
  no_count$count_b[data$fold != 1L & !is.na(no_count$count_b)] <- 0L
  failed <- compare_zero(no_count)
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_true(is.na(failed$folds$log_score[1L]))
  expect_match(failed$folds$message[1L], "positive.*count")
})

test_that("the mixed normalized likelihood uses the correct NB2 size per observed cell", {
  y <- c(0, .2, 5, 1)
  eta <- c(.8, .19, 1.6, .4)
  gaussian <- c(FALSE, TRUE, FALSE, FALSE)
  size <- c(2, NA, 4, 2)
  expected <- dnorm(y[2], eta[2], .25, log = TRUE) +
    sum(dnbinom(y[!gaussian], size = size[!gaussian], mu = exp(eta[!gaussian]), log = TRUE))
  expect_equal(.lv_mixed_laplace(y, eta, matrix(0, 4, 4), gaussian,
                                 sigma = .25, nb2_size = size), expected)
})
