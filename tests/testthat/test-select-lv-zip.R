test_that("structured zero-inflated Poisson rank selection keeps the native model", {
  set.seed(121479)
  groups <- 1:24
  labels <- as.character(groups)
  index <- rep(groups, each = 6L)
  group <- factor(labels[index], levels = labels)
  K <- 0.48^abs(outer(groups, groups, "-"))
  dimnames(K) <- list(labels, labels)
  draw <- function(root, loading, sd) {
    outer(drop(root %*% rnorm(length(groups))), loading) +
      sweep(root %*% matrix(rnorm(3L * length(groups)), length(groups)), 2L, sd, "*")
  }
  phy <- draw(t(chol(K)), c(0.34, -0.30, 0.26), c(0.23, 0.19, 0.22))
  tip <- draw(diag(length(groups)), c(0.34, 0.37, -0.28), c(0.24, 0.24, 0.24))
  mean <- exp(sweep((phy + tip)[index, , drop = FALSE], 2L, log(c(2.1, 4.2, 3.0)), "+"))
  counts <- matrix(rpois(length(mean), mean), nrow(mean))
  zeros <- matrix(runif(length(mean)), nrow(mean)) < rep(c(0.24, 0.36, 0.44), each = nrow(mean))
  counts[zeros] <- 0L
  data <- data.frame(group, t1 = counts[, 1L], t2 = counts[, 2L], t3 = counts[, 3L])
  model <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  select <- function(data, criterion = "bic") suppressMessages(select_lv(
    model, data, unit = "group", cluster = "group", ranks = ranks,
    criterion = criterion, family = zi_poisson(), control = control
  ))
  selected <- select(data)
  expect_true(selected$complete, info = selected$table$message)
  fit <- selected$selected_fit
  expect_equal(fit$tmb_data$family_id_vec, rep.int(17L, length(counts)))
  expect_equal(selected$table$nobs, length(counts))
  expect_equal(selected$table$npar, 12L)
  expect_equal(selected$table$bic, -2 * selected$table$loglik + log(length(counts)) * 12)
  expect_true(all(fit$report$zi > 0 & fit$report$zi < 1))
  shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
    family = zi_poisson(), control = control, rank_candidates = ranks, rank_criterion = "bic"))
  expect_identical(selected$table, shortcut$select_lv$table)
  expect_identical(fit$opt$par, shortcut$opt$par)
  expect_error(select(data, "blocked_cv"), "Blocked CV is unavailable")
  expect_error(select(transform(data, t1 = t1 + 1L)), "requires zeros and positive counts")
  data$t1[1L] <- NA_integer_
  expect_error(select(data), "requires complete counts")
  expect_match(.lv_zip_rank_diagnostic(NULL, NULL, 0.1), "nonpositive joint log mass")
})
