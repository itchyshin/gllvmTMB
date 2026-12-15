test_that("structured zero-inflated NB2 keeps a size and zero logit per trait", {
  set.seed(121479)
  groups <- 1:24
  labels <- as.character(groups)
  index <- rep(groups, each = 6L)
  K <- 0.48^abs(outer(groups, groups, "-"))
  dimnames(K) <- list(labels, labels)
  draw <- function(root, loading, sd) {
    outer(drop(root %*% rnorm(length(groups))), loading) +
      sweep(root %*% matrix(rnorm(3L * length(groups)), length(groups)), 2L, sd, "*")
  }
  phy <- draw(t(chol(K)), c(0.34, -0.30, 0.26), c(0.23, 0.19, 0.22))
  tip <- draw(diag(length(groups)), c(0.34, 0.37, -0.28), c(0.24, 0.24, 0.24))
  mean <- exp(sweep((phy + tip)[index, , drop = FALSE], 2L, log(c(4.5, 6.5, 9)), "+"))
  count <- matrix(rnbinom(length(mean), size = rep(c(2.5, 5, 8), each = nrow(mean)), mu = mean), nrow(mean))
  zero <- matrix(runif(length(mean)), nrow(mean)) < rep(c(0.24, 0.36, 0.44), each = nrow(mean))
  count[zero] <- 0L
  data <- data.frame(group = factor(labels[index], levels = labels),
                     t1 = count[, 1L], t2 = count[, 2L], t3 = count[, 3L])
  model <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  select <- function(data, criterion = "bic") suppressMessages(select_lv(
    model, data, unit = "group", cluster = "group", ranks = ranks,
    criterion = criterion, family = zi_nbinom2(), control = control
  ))
  result <- select(data)
  expect_true(result$complete, info = result$table$message)
  fit <- result$selected_fit
  expect_equal(result$table$nobs, length(count))
  expect_equal(result$table$npar, 15L)
  expect_equal(result$table$bic, -2 * result$table$loglik + log(length(count)) * 15)
  expect_equal(as.integer(fit$tmb_data$family_id_vec), rep.int(18L, length(count)))
  size <- fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"]
  expect_length(size, 3L)
  expect_equal(as.numeric(fit$report$phi_nbinom2), exp(unname(size)))
  expect_true(all(fit$report$zi > 0 & fit$report$zi < 1))
  shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
    family = zi_nbinom2(), control = control, rank_candidates = ranks, rank_criterion = "bic"))
  expect_identical(result$table, shortcut$select_lv$table)
  expect_identical(fit$opt$par, shortcut$opt$par)
  expect_error(select(data, "blocked_cv"), "Blocked CV is unavailable")
  expect_error(select(transform(data, t1 = t1 + 1L)), "requires zeros and positive counts")
  data$t1[1] <- NA_real_
  expect_error(select(data), "requires complete counts")

  expected <- list(traits = c("t1", "t2", "t3"), observed = rep(TRUE, length(count)))
  fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"][1L] <- log(1e5)
  fit$report$phi_nbinom2[1L] <- 1e5
  expect_match(.lv_zip_rank_diagnostic(fit, expected, result$table$loglik, nb2 = TRUE),
               "Poisson-limit diagnostic")
  fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"][1L] <- log(1e-7)
  fit$report$phi_nbinom2[1L] <- 1e-7
  expect_match(.lv_zip_rank_diagnostic(fit, expected, result$table$loglik, nb2 = TRUE),
               "heavy-tail boundary")
})
