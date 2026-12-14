test_that("public named rank selection requires an explicit criterion", {
  f <- traits(a, b) ~ latent(0 + trait | unit)
  d <- data.frame(unit = letters[1:4], a = c(0, 1, 2, 3), b = c(4, 0, 2, 1))
  expect_error(select_lv(f, d, unit = "unit", ranks = list(tip = 1L)),
               class = "gllvmTMB_select_lv_bad_args")
  expect_error(select_lv(f, d, unit = "unit", d_max = 1L, ranks = list(tip = 1L),
                         criterion = "bic"), class = "gllvmTMB_select_lv_bad_args")
  expect_error(select_lv(f, d, ranks = list(tip = 1L), criterion = "bic"),
               class = "gllvmTMB_select_lv_bad_args")
})

test_that("public named rank selection reaches the structured likelihood", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  labels <- paste0("u", seq_len(n))
  K <- 0.65 ^ abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(n)), c(0.6, -0.45, 0.35, 0.25, -0.2)) +
    tcrossprod(rnorm(n), c(0.3, 0.4, -0.5, 0.2, -0.35))
  Y <- eta + matrix(rnorm(n * 5, sd = 0.1), nrow = n)
  colnames(Y) <- paste0("t", 1:5)
  d <- data.frame(unit = factor(labels, levels = labels), Y)
  f <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, d = 1L, unique = TRUE) +
    latent(0 + trait | unit, d = 1L, unique = TRUE)
  fit <- suppressMessages(select_lv(
    f, d, unit = "unit", cluster = "unit", ranks = list(phy = 0L, tip = 1L),
    criterion = "bic", known_sigma_eps = 0.1, control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_identical(fit$selected_ranks, list(phy = 0L, tip = 1L))
  expect_true(fit$complete)
  expect_equal(fit$table$nobs, n * 5)
  expect_equal(fit$table$bic, -2 * fit$table$loglik + log(n * 5) * fit$table$npar)
  expect_s3_class(fit$selected_fit, "gllvmTMB_multi")
})
