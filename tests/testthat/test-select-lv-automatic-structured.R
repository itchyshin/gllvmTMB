test_that("Gaussian BIC permits positional rank selection with three to five sources", {
  set.seed(44)
  n <- 18L
  data <- data.frame(g = factor(seq_len(n)), a = rnorm(n), b = rnorm(n),
                     c = rnorm(n), d = rnorm(n))
  kernels <- lapply(1:5, function(k) {
    contrast <- cos(pi * k * (seq_len(n) - .5) / n)
    K <- diag(n) * .1 + tcrossprod(contrast)
    dimnames(K) <- rep(list(levels(data$g)), 2L)
    K
  })
  for (k in 3:5) {
    rhs <- sprintf("kernel_latent(g, K = kernels[[%d]], unique = FALSE)", seq_len(k))
    model <- as.formula(paste("traits(a, b, c, d) ~ 1 +", paste(rhs, collapse = " + ")))
    result <- select_lv(model, data, ranks = c(list(1:2), rep(list(1L), k - 1L)),
                        criterion = "bic", known_sigma_eps = .5,
                        control = gllvmTMBcontrol(se = FALSE))
    expect_true(result$complete, info = paste(result$table$message, collapse = "; "))
    expect_equal(result$table$kernel, 1:2)
    expect_true(all(as.matrix(result$table[result$terms$term[-1L]]) == 1L))
    expect_identical(result$sample_size$bic_basis, "measured_cells")
    expect_equal(result$sample_size$measured_cells, 72)
    if (k == 3L) {
      automatic_rhs <- sub("unique = FALSE", 'unique = FALSE, d = "auto"', rhs[1L], fixed = TRUE)
      auto_model <- as.formula(paste("traits(a, b, c, d) ~ 1 +",
                                      paste(c(automatic_rhs, rhs[-1L]), collapse = " + ")))
      auto <- gllvmTMB(auto_model, data, rank_criterion = "aic", known_sigma_eps = .5,
                      control = gllvmTMBcontrol(se = FALSE))
      manual <- select_lv(model, data, ranks = list(1:3, 1L, 1L), criterion = "aic",
                          known_sigma_eps = .5, control = gllvmTMBcontrol(se = FALSE))
      expect_equal(auto$select_lv$table$kernel, 1:3)
      expect_equal(auto$select_lv$table, manual$table[c("kernel", "status", "message",
                                                       "loglik", "npar", "nobs", "aic", "bic",
                                                       "bic_sites")])
      expect_equal(auto$opt$par, manual$selected_fit$opt$par)
    }
  }
})

test_that("explicit Gaussian rank candidates can exceed two", {
  set.seed(103)
  n <- 35L
  data <- data.frame(g = factor(seq_len(n)), matrix(rnorm(n * 6), n, 6))
  K <- outer(seq_len(n), seq_len(n), function(i, j) .4^abs(i - j))
  dimnames(K) <- rep(list(levels(data$g)), 2L)
  model <- traits(X1, X2, X3, X4, X5, X6) ~ 1 + kernel_latent(g, K = K)
  result <- select_lv(model, data, ranks = list(3:5), criterion = "bic",
                      known_sigma_eps = .5, control = gllvmTMBcontrol(se = FALSE))
  expect_true(result$complete, info = paste(result$table$message, collapse = "; "))
  expect_equal(result$table$kernel, 3:5)
  expect_error(select_lv(model, data, ranks = list(3:5), criterion = "bic",
                         max_candidates = 2L), "exceeds max_candidates")
})
