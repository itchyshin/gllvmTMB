test_that("structured binomial information criteria keep non-logit links and trial counts", {
  set.seed(121428)
  groups <- 1:24
  group <- rep(groups, each = 6L)
  labels <- as.character(groups)
  K <- 0.58^abs(outer(groups, groups, "-"))
  dimnames(K) <- list(labels, labels)
  unit <- factor(labels[group], levels = labels)
  f_single <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) + latent(0 + trait | unit, unique = TRUE)
  f_group <- traits(t1 = cbind(s1, f1), t2 = cbind(s2, f2), t3 = cbind(s3, f3)) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) + latent(0 + trait | unit, unique = TRUE)
  draw <- function(root, loading, sd) {
    outer(drop(root %*% rnorm(length(groups))), loading) +
      sweep(root %*% matrix(rnorm(3L * length(groups)), length(groups)), 2L, sd, "*")
  }
  phy <- draw(t(chol(K)), c(0.40, -0.35, 0.27), c(0.24, 0.26, 0.25))
  tip <- draw(diag(length(groups)), c(0.40, 0.45, -0.32), c(0.29, 0.31, 0.28))
  eta <- (phy + tip)[group, , drop = FALSE]
  n <- outer(seq_along(group), 1:3, function(i, j) 6L + (i + 3L * j) %% 7L)
  select <- function(f, data, family, criterion = "bic") suppressMessages(select_lv(
    f, data, unit = "unit", cluster = "unit", ranks = list(phy = 0L, tip = 0L),
    criterion = criterion, family = family, control = gllvmTMBcontrol(se = FALSE)
  ))

  for (link in c("probit", "cloglog")) {
    family <- binomial(link)
    intercepts <- if (link == "probit") c(-0.10, 0.12, -0.04) else c(-0.47, -0.25, -0.40)
    p <- family$linkinv(sweep(eta, 2L, intercepts, "+"))
    success <- matrix(rbinom(length(p), n, p), nrow(p), 3L)
    binary <- matrix(rbinom(length(p), 1L, p), nrow(p), 3L)
    fail <- n - success
    data <- data.frame(unit, s1 = success[, 1L], s2 = success[, 2L], s3 = success[, 3L],
                       f1 = fail[, 1L], f2 = fail[, 2L], f3 = fail[, 3L])
    grouped <- select(f_group, data, family)
    expect_true(grouped$complete, info = grouped$table$message)
    tmb <- grouped$selected_fit$tmb_data
    expect_equal(tmb$link_id_vec, rep.int(match(link, c("logit", "probit", "cloglog")) - 1L, length(n)))
    expect_equal(sum(tmb$n_trials), sum(n))
    expect_equal(grouped$table$nobs, length(n))
    expect_equal(grouped$table$npar, 9L)
    expect_equal(grouped$table$bic, -2 * grouped$table$loglik + log(length(n)) * grouped$table$npar)
    expect_error(select(f_group, data, family, "blocked_cv"), "Blocked CV is unavailable for these links")
    data$s1[1L] <- NA_integer_
    expect_error(select(f_group, data, family), "requires complete responses and trial counts")
    single <- select(f_single, data.frame(unit, t1 = binary[, 1L], t2 = binary[, 2L], t3 = binary[, 3L]), family)
    expect_true(single$complete, info = single$table$message)
    expect_equal(single$selected_fit$tmb_data$n_trials, rep.int(1, length(n)))
    expect_equal(single$table$npar, 9L)
  }
})
