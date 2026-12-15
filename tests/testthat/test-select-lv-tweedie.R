test_that("structured Tweedie compares fixed and trait-specific free powers", {
  set.seed(935128L)
  groups <- 24L
  traits <- 3L
  unit <- rep(seq_len(groups), each = 6L)
  labels <- sprintf("g%02d", seq_len(groups))
  K <- 0.72^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(K) <- list(labels, labels)
  draw <- function(root, loading, sd) {
    shared <- drop(root %*% rnorm(groups))
    diagonal <- root %*% matrix(rnorm(groups * traits), groups, traits)
    tcrossprod(shared, loading) + sweep(diagonal, 2L, sd, "*")
  }
  phy <- draw(t(chol(K)), c(0.54, -0.43, 0.38), c(0.27, 0.31, 0.22))
  tip <- draw(diag(groups), c(0.35, 0.47, -0.33), c(0.29, 0.25, 0.37))
  mu <- exp(sweep((phy + tip)[unit, , drop = FALSE], 2L, c(-0.53, -0.22, 0.06), "+"))
  dispersion <- c(0.63, 0.86, 1.12)
  response <- vapply(seq_len(traits), function(trait) {
    count <- rpois(length(unit), 2 * sqrt(mu[, trait]) / dispersion[trait])
    rgamma(length(unit), count, scale = dispersion[trait] * sqrt(mu[, trait]) / 2)
  }, numeric(length(unit)))
  data <- data.frame(group = factor(labels[unit], levels = labels),
                     t1 = response[, 1L], t2 = response[, 2L], t3 = response[, 3L])
  model <- traits(t1, t2, t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  ranks <- list(phy = 0:1, tip = 0:1)
  control <- gllvmTMBcontrol(se = FALSE)
  compare <- function(data, family, criterion = "bic", folds = NULL) {
    suppressMessages(select_lv(model, data, ranks = ranks, criterion = criterion, folds = folds,
                               unit = "group", cluster = "group", family = family, control = control))
  }
  for (fixed in c(TRUE, FALSE)) {
    family <- if (fixed) tweedie(p = 1.5) else tweedie()
    selected <- compare(data, family)
    expect_true(selected$complete, info = paste(selected$table$message, collapse = "\n"))
    expect_equal(selected$table$npar, c(12, 15, 15, 18) + if (fixed) 0 else 3)
    expect_equal(selected$table$nobs, rep(432L, 4L))
    expect_equal(selected$table$bic, -2 * selected$table$loglik + log(432) * selected$table$npar)
    expect_equal(selected$table$bic_sites, -2 * selected$table$loglik + log(groups) * selected$table$npar)
    if (fixed) {
      expect_equal(selected$selected_fit$report$p_tweedie, rep(1.5, traits))
    } else {
      powers <- selected$selected_fit$report$p_tweedie
      expect_length(unique(round(powers, 5)), traits)
      expect_true(all(powers > 1 & powers < 2))
    }
    shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
      family = family, control = control, rank_candidates = ranks, rank_criterion = "bic"))
    expect_identical(shortcut$select_lv$table, selected$table)
    expect_identical(shortcut$opt$par, selected$selected_fit$opt$par)
  }

  bad <- data
  bad$t1[1L] <- NA_real_
  expect_error(compare(bad, tweedie()), "complete nonnegative responses")
  expect_error(compare(transform(data, t2 = 1), tweedie()), "two distinct positive amounts")
  expect_error(compare(data, tweedie(p = 1.000001)), "inside the native power interval")
  expect_error(compare(data, tweedie(link = "identity")), "requires the log link")
  expect_error(compare(data, tweedie(), "blocked_cv", (unit - 1L) %% 4L + 1L), "Blocked CV is unavailable")
})
