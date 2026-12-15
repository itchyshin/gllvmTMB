test_that("structured ordinal selection preserves declared category order", {
  shape <- ordered(c("mild", "high", "low"), levels = c("low", "mild", "high"))
  expect_identical(.lv_ordinal_rank_codes(shape, "status"), c(2L, 3L, 1L))
  expect_identical(.lv_ordinal_rank_codes(c(2L, 1L), "status"), c(2L, 1L))
  expect_error(.lv_ordinal_rank_codes(shape[-1L], "status"), "every category observed")
  expect_error(.lv_ordinal_rank_codes(c(1, 3), "status"), "consecutive categories")
  expect_error(.lv_ordinal_rank_codes(c(1, 2, NA), "status"), "complete numeric codes")
  expect_error(.lv_ordinal_rank_codes(factor(c("low", "high")), "status"), "ordered factor")
})

test_that("structured ordinal ranks use the native ordered threshold map", {
  set.seed(121420)
  n <- 12L
  group <- rep(seq_len(n), each = 6L)
  labels <- as.character(seq_len(n))
  K <- 0.6^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  locations <- matrix(rnorm(n * 2L, sd = 0.6), n, 2L)[group, ]
  response <- locations + matrix(rnorm(length(locations)), ncol = 2L)
  data <- data.frame(species = factor(labels[group], levels = labels),
                     low = ordered(findInterval(response[, 1L], c(0, 0.7)) + 1L),
                     high = findInterval(response[, 2L], c(0, 0.7, 1.4)) + 1L)
  f <- traits(low, high) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(family, criterion = "bic") suppressMessages(select_lv(
    f, data, unit = "species", cluster = "species", ranks = list(phy = 0L, tip = 0L),
    criterion = criterion, family = family, control = gllvmTMBcontrol(se = FALSE)
  ))
  for (family in list(ordinal_logit(), ordinal_probit())) {
    result <- run(family)
    expect_true(result$complete, info = result$table$message)
    expect_identical(result$selected_ranks, list(phy = 0L, tip = 0L))
    expect_equal(result$table$nobs, nrow(data) * 2L)
    expect_equal(result$table$npar, 9L)
    expect_equal(result$table$bic, -2 * result$table$loglik + log(nrow(data) * 2L) * result$table$npar)
    fit <- result$selected_fit
    expect_equal(sum(names(fit$opt$par) == "ordinal_log_increments"), 3L)
    cutpoints <- suppressMessages(extract_cutpoints(fit, quiet = TRUE))
    expect_equal(nrow(cutpoints), 3L)
    expect_true(all(cutpoints$tau_estimate > 0))
    expect_error(run(family, "blocked_cv"), "Ordinal.*Blocked CV is unavailable")
  }
})

test_that("structured ordinal ranks retain both requested covariance diagonals", {
  set.seed(12042)
  n <- 16L
  group <- rep(seq_len(n), each = 8L)
  labels <- as.character(seq_len(n))
  K <- 0.65^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  phy <- drop(t(chol(K)) %*% rnorm(n))
  tip <- rnorm(n)
  eta <- outer(phy, c(0.7, -0.8, 0.4)) + outer(tip, c(0.4, 0.8, -0.7)) +
    matrix(rnorm(n * 3L, sd = 0.45), n, 3L)
  response <- eta[group, ] + matrix(rnorm(length(group) * 3L), ncol = 3L)
  data <- data.frame(species = factor(labels[group], levels = labels),
                     a = findInterval(response[, 1L], c(0, 0.7)) + 1L,
                     b = findInterval(response[, 2L], c(0, 0.7, 1.4)) + 1L,
                     c = findInterval(response[, 3L], c(0, 0.7)) + 1L)
  f <- traits(a, b, c) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  result <- suppressMessages(select_lv(f, data, unit = "species", cluster = "species",
    ranks = list(phy = 0:1, tip = 0:1), criterion = "bic", family = ordinal_probit(),
    control = gllvmTMBcontrol(se = FALSE)))
  expect_equal(result$table$npar, c(13L, 16L, 16L, 19L))
  ordinary <- suppressMessages(gllvmTMB(f, data, unit = "species", cluster = "species",
    family = ordinal_probit(), control = gllvmTMBcontrol(se = FALSE)))
  expect_equal(attr(logLik(ordinary), "df"), 13L)
})
