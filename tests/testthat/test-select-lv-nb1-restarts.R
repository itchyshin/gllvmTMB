test_that("NB1 restart option is limited to the verified blocked rank route", {
  expect_error(select_lv(NULL, NULL, nb1_restarts = NA), "TRUE or FALSE")
  expect_error(select_lv(NULL, NULL, nb1_restarts = TRUE),
               "^nb1_restarts requires candidate ranks")
  expect_error(
    select_lv(traits(x, y) ~ latent(group), data.frame(group = "a"), unit = "group",
              ranks = list(tip = 1L), criterion = "bic", nb1_restarts = TRUE),
    "log-link NB1 with blocked CV"
  )
})

test_that("NB1 attempt budgets divide existing limits among four calls", {
  expect_identical(.lv_nb1_restart_budget(NULL), list(iter.max = 375L, eval.max = 500L))
  limits <- gllvmTMBcontrol(se = FALSE, optArgs = list(control = list(iter.max = 41L, eval.max = 85L)))
  expect_identical(.lv_nb1_restart_budget(limits), list(iter.max = 10L, eval.max = 21L))
  expect_error(.lv_nb1_restart_budget(gllvmTMBcontrol(optimizer = "optim")), "default fit controls")
  expect_error(.lv_nb1_restart_budget(gllvmTMBcontrol(optArgs = list(control = list(iter.max = 3L)))),
               "at least four")
})

test_that("an empty training group by trait cell skips NB1 PCA", {
  fit <- list(data = data.frame(trait = factor("x", levels = c("x", "y"))), trait_col = "trait")
  response <- data.frame(x = c(0, 3, 4), y = c(NA, 2, 1))
  starts <- .lv_nb1_pca_starts(fit, response, c("a", "b", "c"), c("left", "right"))
  expect_match(starts$message, "Empty training group by trait")
  starts <- .lv_nb1_pca_starts(fit, response[2:3, ], c("b", "c"), c("left", "right"))
  expect_match(starts$message, "three training groups")
})

test_that("NB1 restart records retain failures and individually labelled skips", {
  budget <- list(iter.max = 11L, eval.max = 23L)
  native_calls <- 0L
  fail <- function(args) {
    native_calls <<- native_calls + 1L
    expect_false(args$control$.internal_continuation)
    expect_identical(args$control$n_init, 1L)
    expect_identical(args$control$optArgs$control[names(budget)], budget)
    stop("deliberate optimizer failure")
  }
  result <- .lv_fit_two_kernel_nb1_restarts(fail, list(), NULL, NULL, NULL, budget, c("a", "b"))
  expect_identical(native_calls, 1L)
  expect_null(result$fit)
  expect_null(result$chosen_start)
  expect_identical(vapply(result$attempts, "[[", logical(1L), "started"),
                   c(native = TRUE, PC12 = FALSE, PC21 = FALSE, variance_release = FALSE))
  expect_match(result$attempts$native$message, "deliberate optimizer failure")
})

test_that("opt-in reports a wider automatic grid without truncating it", {
  data <- data.frame(group = c("a", "a", "b", "b"), t1 = c(1, NA, 1, 2), t2 = 2L,
                     t3 = 3L, t4 = 4L, t5 = 5L)
  K <- diag(2L)
  dimnames(K) <- list(c("a","b"), c("a","b"))
  model <- traits(t1,t2,t3,t4,t5) ~ 1 +
    kernel_latent(group, K = K, d = "auto", name = "left", unique = TRUE) +
    kernel_latent(group, K = K, d = "auto", name = "right", unique = TRUE)
  expect_error(gllvmTMB(model, data, unit = "group", family = nbinom1(), nb1_restarts = TRUE,
                      rank_criterion = "blocked_cv", rank_folds = c(1L,1L,2L,2L)),
               "automatic rank grid includes a rank above one. With nb1_restarts")
  expect_error(gllvmTMB(model, data, unit = "group", family = nbinom1(), count_restarts = TRUE,
                        rank_criterion = "blocked_cv", rank_folds = c(1L,1L,2L,2L)),
               "automatic rank grid includes a rank above one. With count_restarts.*for NB1")
})

test_that("NB1 restarts require explicit per-trait intercepts", {
  implicit <- traits(t1,t2,t3,t4,t5) ~
    kernel_latent(group, K = K, d = "auto", name = "left", unique = TRUE) +
    kernel_latent(group, K = K, name = "right", unique = TRUE, d = "auto")
  data <- data.frame(group = c("a", "a", "b", "b"), t1 = c(1, NA, 1, 2), t2 = 2L,
                     t3 = 3L, t4 = 4L, t5 = 5L)
  K <- diag(2L)
  dimnames(K) <- list(c("a","b"), c("a","b"))
  for (form in list(implicit, update(implicit, . ~ . + 0), update(implicit, . ~ . - 1))) {
    expect_error(select_lv(form, data, unit = "group", family = nbinom1(),
                           ranks = list(left = 0:1, right = 0:1), nb1_restarts = TRUE,
                           criterion = "blocked_cv", folds = c(1L,1L,2L,2L),
                           missing = miss_control(response = "include")),
                 "Include an explicit 1")
  }
})
