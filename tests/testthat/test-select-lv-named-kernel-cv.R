test_that("Gaussian blocked CV scores held cells for two named kernels", {
  set.seed(3215)
  n <- 20L
  traits <- paste0("t", 1:5)
  groups <- sprintf("g%02d", seq_len(n))
  fold <- rep(seq_len(4L), each = 5L)
  kernel <- function(x, decay) {
    K <- exp(-abs(outer(x, x, "-")) / decay)
    dimnames(K) <- list(groups, groups)
    K
  }
  left <- kernel(seq_len(n), 4)
  right <- kernel(c(seq(2, n, 2), seq(1, n, 2)), 2)
  draw <- function(K, loading) {
    B <- tcrossprod(loading) + diag(0.16, length(loading))
    t(chol(K)) %*% matrix(rnorm(n * length(loading)), n) %*% chol(B)
  }
  y <- draw(left, c(.9, .7, -.6, .45, .3)) + draw(right, c(.2, -.6, .5, .9, -.7)) +
    matrix(rnorm(n * length(traits), sd = .25), n)
  y[cbind(c(2L, 13L), c(1L, 4L))] <- NA_real_
  data <- data.frame(group = factor(groups, levels = rev(groups)), stats::setNames(as.data.frame(y), traits))
  formula <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE) +
    kernel_latent(group, K = right, name = "right", unique = TRUE)
  control <- gllvmTMBcontrol(se = FALSE)
  missing <- miss_control(response = "include")
  ranks <- list(right = 1L, left = 1L)
  select <- function(model = formula, candidates = ranks, response_data = data) {
    select_lv(model, response_data, unit = "group", cluster = "group",
              ranks = candidates, criterion = "blocked_cv", folds = fold,
              known_sigma_eps = .25, missing = missing, control = control, silent = TRUE)
  }
  set.seed(3215)
  result <- select()
  expect_true(result$complete, info = paste(result$folds$message, collapse = "\n"))
  expect_identical(result$selected_ranks, list(left = 1L, right = 1L))
  expect_equal(result$folds$n_train, c(74, 73, 74, 73))
  expect_equal(result$folds$n_held, c(24, 25, 24, 25))
  expect_equal(result$folds$groups_held, rep(5, 4))

  set.seed(3215)
  fit <- gllvmTMB(formula, data, unit = "group", cluster = "group",
                  rank_candidates = ranks, rank_criterion = "blocked_cv", rank_folds = fold,
                  known_sigma_eps = .25, missing = missing, control = control, silent = TRUE)
  expect_equal(fit$select_lv$folds, result$folds)

  set.seed(3215)
  train <- fold != 1L
  training_fit <- gllvmTMB(formula, droplevels(data[train, ]), unit = "group", cluster = "group",
                           known_sigma_eps = .25, missing = missing, control = control, silent = TRUE)
  covariance <- function(fit) {
    B <- function(name) extract_Sigma(fit, level = name, part = "total")$Sigma[traits, traits]
    kronecker(B("left"), left + diag(1e-8, n)) +
      kronecker(B("right"), right + diag(1e-8, n)) + diag(.25^2, length(y))
  }
  cells <- which(!is.na(y))
  t <- rep(train, length(traits))[cells]
  log_density <- function(fit, rows) {
    means <- fit$opt$par[names(fit$opt$par) == "b_fix"]
    centered <- (as.numeric(y) - rep(means, each = n))[rows]
    V <- covariance(fit)[rows, rows, drop = FALSE]
    -(length(rows) * log(2 * pi) + as.numeric(determinant(V, logarithm = TRUE)$modulus) +
        drop(crossprod(centered, solve(V, centered)))) / 2
  }
  expect_equal(log_density(training_fit, cells[t]), as.numeric(logLik(training_fit)), tolerance = 1e-7)
  held <- log_density(training_fit, cells) - log_density(training_fit, cells[t])
  expect_equal(result$folds$log_score[1], held, tolerance = 1e-7)
  full_fit_shortcut <- log_density(fit, cells) - log_density(fit, cells[t])
  expect_gt(abs(held - full_fit_shortcut), 1e-3)

  set.seed(3215)
  zero_grid <- select(candidates = list(left = 0L, right = 0:1))
  expect_true(zero_grid$complete, info = paste(zero_grid$folds$message, collapse = "\n"))
  expect_true(all(is.finite(zero_grid$folds$log_score)))
  expect_identical(nrow(zero_grid$folds), 8L)
  left_diagonal <- extract_Sigma(zero_grid$selected_fit, level = "left", part = "total")$Sigma
  expect_equal(unname(left_diagonal), diag(diag(left_diagonal)))
  zero_ic <- select_lv(formula, data, unit = "group", cluster = "group",
                       ranks = list(left = 0L, right = 0L), criterion = "bic",
                       known_sigma_eps = .25, missing = missing, control = control, silent = TRUE)
  expect_equal(zero_ic$table$npar, 15L)
  expect_equal(zero_ic$table$nobs, 98L)
  expect_identical(zero_ic$table$status, "ok")
  expect_error(select(update(formula, . ~ . + fold)), "trait intercepts")
  expect_error(select(response_data = rbind(data, data[1L, ])),
               "Supply one nonmissing fold label per data row")
  data$other <- data$group
  crossed <- update(formula, . ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE) +
    kernel_latent(other, K = right, name = "right", unique = TRUE))
  expect_error(select(crossed), "groupings must cross")
})
