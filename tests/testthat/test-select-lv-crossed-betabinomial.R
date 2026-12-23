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

test_that("crossed count and beta-binomial kernels refuse unsupported layouts", {
  skip_on_cran()
  asset <- function(name) system.file("extdata", name, package = "gllvmTMB")
  data <- read.csv(asset("rank-crossed-betabinomial.csv"))
  data$left <- factor(data$left)
  data$right <- factor(data$right)
  data$third <- factor((as.integer(data$left) + as.integer(data$right)) %% 5L + 1L)
  read_kernel <- function(file, groups) {
    K <- as.matrix(read.csv(asset(file), header = FALSE))
    dimnames(K) <- list(levels(groups), levels(groups))
    K
  }
  K_left <- read_kernel("rank-crossed-left.csv", data$left)
  K_right <- read_kernel("rank-crossed-right.csv", data$right)
  K_third <- diag(nlevels(data$third))
  dimnames(K_third) <- list(levels(data$third), levels(data$third))
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  sources <- quote(1 +
    kernel_latent(left, K = K_left, name = "left", d = "auto", unique = TRUE) +
    kernel_latent(right, K = K_right, name = "right", d = "auto", unique = TRUE))
  counts <- eval(bquote(traits(t1, t2, t3, t4, t5) ~ .(sources)))
  binomial_cells <- eval(bquote(
    traits(t1 = cbind(t1, 24L - t1), t2 = cbind(t2, 24L - t2),
           t3 = cbind(t3, 24L - t3), t4 = cbind(t4, 24L - t4),
           t5 = cbind(t5, 24L - t5)) ~ .(sources)))
  choose <- function(model, family, data, ...) {
    select_lv(model, data, unit = "measurement", family = family,
              ranks = list(left = 0L, right = 0:1), control = control, ...)
  }

  incomplete <- data
  incomplete$t1[1L] <- NA
  for (family in list(nbinom1(), nbinom2())) {
    expect_error(choose(counts, family, incomplete, criterion = "bic"),
                 "requires complete responses", fixed = TRUE)
  }
  expect_error(choose(binomial_cells, betabinomial(), incomplete, criterion = "bic"),
               "complete responses")
  expect_error(choose(counts, nbinom1(), data, criterion = "bic_sites"),
               "Crossed kernels have no shared site count", fixed = TRUE)
  expect_error(choose(counts, nbinom1(), data, criterion = "blocked_cv",
                      folds = seq_len(nrow(data))),
               "Crossed-kernel blocked CV must hold out whole groups", fixed = TRUE)

  long <- reshape(data, varying = paste0("t", 1:5), v.names = "value",
                  timevar = "trait", times = paste0("t", 1:5),
                  idvar = "measurement", direction = "long")
  long$trait <- factor(long$trait)
  two <- value ~ 0 + trait + kernel_indep(left, K = K_left, name = "left") +
    kernel_indep(right, K = K_right, name = "right")
  three <- update(two, . ~ . + kernel_indep(third, K = K_third, name = "third"))
  fit <- function(model, ...) {
    gllvmTMB(model, long, trait = "trait", unit = "measurement", control = control, ...)
  }
  expect_error(fit(three, family = nbinom1()), class = "gllvmTMB_crossed_kernel_unsupported")
  expect_error(fit(two, family = poisson(), known_sigma_eps = 0.2), "known_sigma_eps")
  long$nested <- long$left
  nested <- value ~ 0 + trait + kernel_indep(left, K = K_left, name = "left") +
    kernel_indep(nested, K = K_left, name = "nested")
  expect_error(fit(nested, family = poisson()), class = "gllvmTMB_crossed_kernel_grouping")
  long$n <- 24L
  long$n[1L] <- 1L
  long$value[1L] <- 1L
  one_trial <- expect_error(
    fit(update(two, cbind(value, n - value) ~ .), family = betabinomial()),
    "at least two trials per observed cell", fixed = TRUE,
    class = "gllvmTMB_response_support")
  expect_match(conditionMessage(one_trial), "Check the success and failure counts",
               fixed = TRUE)
})

test_that("the crossed beta-binomial retry is recorded and explicit optimizers are kept", {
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
  original <- gllvmTMB
  run <- function(control) {
    optimizers <- character()
    first <- TRUE
    # Report the first fit as singular so the retry decision is deterministic.
    # The selector checks argument names, so the wrapper keeps the formals.
    wrapper <- function() {
      call <- match.call()
      optimizers <<- c(optimizers, call$control$optimizer)
      call[[1L]] <- original
      fit <- eval(call, parent.frame())
      if (first) {
        first <<- FALSE
        fit$opt$convergence <- 1L
        fit$opt$message <- "singular convergence (7)"
      }
      fit
    }
    formals(wrapper) <- formals(original)
    local_mocked_bindings(gllvmTMB = wrapper)
    result <- select_lv(model, data, unit = "measurement", family = betabinomial(),
                        ranks = list(left = 0L, right = 0L), criterion = "bic",
                        control = control)
    list(result = result, optimizers = optimizers)
  }
  default <- run(gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L))
  expect_true("optim" %in% default$optimizers)
  expect_true(default$result$complete)
  expect_identical(default$result$selected_fit$betabinomial_rank_restart$message,
                   "singular convergence (7)")

  expect_warning(
    explicit <- run(gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L,
                                    optimizer = "nlminb")),
    class = "gllvmTMB_select_lv_none_compared"
  )
  expect_false("optim" %in% explicit$optimizers)
  expect_false(explicit$result$complete)
})
