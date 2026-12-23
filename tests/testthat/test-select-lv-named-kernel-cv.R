test_that("Gaussian kernel restarts reject caller-supplied optimizer controls", {
  data <- data.frame(group = factor(letters[1:6]), t1 = seq_len(6), t2 = seq_len(6)^2)
  K <- diag(6)
  dimnames(K) <- rep(list(levels(data$group)), 2L)
  model <- traits(t1, t2) ~ 1 +
    kernel_latent(group, K = K, name = "left", unique = TRUE) +
    kernel_latent(group, K = K, name = "right", unique = TRUE)
  select <- function(control, gaussian_restarts = TRUE, family = gaussian()) {
    select_lv(model, data, unit = "group", ranks = list(left = 1L, right = 1L),
              criterion = "blocked_cv", folds = rep(1:2, each = 3), known_sigma_eps = .25,
              gaussian_restarts = gaussian_restarts, family = family, control = control)
  }
  expect_error(select(gllvmTMBcontrol(optimizer = "nlminb")), "default optimizer controls")
  expect_error(select(gllvmTMBcontrol(n_init = 2L)), "default optimizer controls")
  expect_error(select(gllvmTMBcontrol(), gaussian_restarts = NA), "TRUE or FALSE")
  expect_error(select(gllvmTMBcontrol(), family = poisson()), "identity-link Gaussian response")
})

test_that("Gaussian kernel restart records identify training folds and the refit", {
  asset <- function(name) system.file("extdata", paste0("structured-rank-two-kernel-", name, ".csv"),
                                      package = "gllvmTMB")
  data <- read.csv(asset("responses"))
  labels <- data$group
  data$group <- factor(labels, levels = labels)
  read_kernel <- function(name) {
    K <- as.matrix(read.csv(asset(name), header = FALSE))
    dimnames(K) <- list(labels, labels)
    K
  }
  left <- read_kernel("left")
  right <- read_kernel("right")
  model <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE) +
    kernel_latent(group, K = right, name = "right", unique = TRUE)
  selection <- select_lv(
    model, data, unit = "group", cluster = "group", ranks = list(left = 1L, right = 1L),
    criterion = "blocked_cv", folds = data$fold, known_sigma_eps = .25,
    missing = miss_control(response = "include"), control = gllvmTMBcontrol(se = FALSE),
    gaussian_restarts = TRUE, silent = TRUE
  )
  expect_true(selection$complete)
  expect_equal(nobs(selection$selected_fit), 98)
  automatic_formula <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE, d = "auto") +
    kernel_latent(group, K = right, name = "right", unique = TRUE, d = "auto")
  shortcut <- gllvmTMB(
    automatic_formula, data, unit = "group", cluster = "group",
    rank_candidates = list(left = 1L, right = 1L),
    rank_criterion = "blocked_cv", rank_folds = data$fold, known_sigma_eps = .25,
    missing = miss_control(response = "include"), control = gllvmTMBcontrol(se = FALSE),
    gaussian_restarts = TRUE, silent = TRUE
  )
  expect_identical(shortcut$select_lv$folds, selection$folds)
  expect_identical(shortcut$select_lv$selected_ranks, selection$selected_ranks)
  expect_identical(shortcut$select_lv$restart_attempts, selection$restart_attempts)
  expect_identical(shortcut$opt$par, selection$selected_fit$opt$par)
  unequal <- select_lv(
    model, data, unit = "group", cluster = "group", ranks = list(left = 1L, right = 2L),
    criterion = "blocked_cv", folds = data$fold, known_sigma_eps = .25,
    missing = miss_control(response = "include"), control = gllvmTMBcontrol(se = FALSE),
    gaussian_restarts = TRUE, silent = TRUE
  )
  fixed_companion <- traits(t1, t2, t3, t4, t5) ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE, d = 1L) +
    kernel_latent(group, K = right, name = "right", unique = TRUE, d = "auto")
  partial <- gllvmTMB(
    fixed_companion, data, unit = "group", cluster = "group",
    rank_candidates = list(right = 2L), rank_criterion = "blocked_cv",
    rank_folds = data$fold, known_sigma_eps = .25, gaussian_restarts = TRUE,
    missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE), silent = TRUE
  )
  expect_true(unequal$complete)
  expect_true(partial$select_lv$complete)
  expect_identical(partial$select_lv$selected_ranks, list(right = 2L))
  expect_identical(partial$select_lv$folds$log_score, unequal$folds$log_score)
  expect_identical(partial$opt$par, unequal$selected_fit$opt$par)
  overparameterized <- traits(t1, t2, t3) ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE, d = 2L) +
    kernel_latent(group, K = right, name = "right", unique = TRUE, d = "auto")
  expect_error(
    gllvmTMB(overparameterized, data, unit = "group", cluster = "group",
             rank_candidates = list(right = 1L), rank_criterion = "blocked_cv",
             rank_folds = data$fold, known_sigma_eps = .25, gaussian_restarts = TRUE,
             missing = miss_control(response = "include"),
             control = gllvmTMBcontrol(se = FALSE), silent = TRUE),
    "more free coordinates than covariance entries", fixed = TRUE
  )
  expect_error(gllvmTMB(model, data, unit = "group", gaussian_restarts = TRUE),
               "requires candidate ranks with blocked CV")
  expect_error(gllvmTMB(automatic_formula, data, unit = "group", gaussian_restarts = TRUE,
                        rank_criterion = "blocked_cv", rank_folds = data$fold,
                        known_sigma_eps = .25),
               "two positive-rank latent sources")
  records <- selection$restart_attempts
  expect_length(records, 5L)
  expect_equal(lapply(records, "[[", "fold"), c(as.list(unique(data$fold)), list(NULL)))
  expect_true(all(vapply(records, function(record) {
    sum(vapply(record$attempts, "[[", integer(1L), "budget")) == 500L
  }, logical(1L))))
})

test_that("Gaussian kernel restarts record skipped attempts when no template is available", {
  calls <- integer()
  fit <- function(args) {
    expect_false(args$control$.internal_continuation)
    expect_true(args$control$se)
    calls <<- c(calls, args$control$optArgs$control$iter.max)
    stop("test optimizer error")
  }
  restart <- gllvmTMB:::.lv_fit_two_kernel_gaussian_restarts
  result <- restart(fit, list(), data.frame(t1 = 1:3, t2 = 2:4),
                    list(left = 1L, right = 1L), refit = FALSE)
  expect_identical(calls, c(210L, 0L))
  expect_null(result$fit)
  expect_null(result$chosen_start)
  expect_identical(vapply(result$attempts, "[[", logical(1L), "started"),
                   c(primary = TRUE, first_source_smaller = FALSE, first_source_larger = FALSE))
  expect_true(all(vapply(result$attempts, function(attempt) {
    identical(attempt$message, "test optimizer error")
  }, logical(1L))))
})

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
