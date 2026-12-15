test_that("structured ordinal selection preserves declared category order", {
  shape <- ordered(c("mild", "high", "low"), levels = c("low", "mild", "high"))
  expect_identical(.lv_ordinal_rank_codes(shape, "status"), c(2L, 3L, 1L))
  expect_identical(.lv_ordinal_rank_codes(c(2L, 1L), "status"), c(2L, 1L))
  expect_error(.lv_ordinal_rank_codes(shape[-1L], "status"), "every category observed")
  expect_error(.lv_ordinal_rank_codes(c(1, 3), "status"), "consecutive categories")
  expect_identical(.lv_ordinal_rank_codes(c(1L, 2L, NA_integer_), "status"), c(1L, 2L, NA_integer_))
  expect_identical(.lv_ordinal_rank_codes(replace(shape[c(1L, 2L, 3L, 1L)], 4L, NA), "status"),
                   c(2L, 3L, 1L, NA_integer_))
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
  run <- function(family, criterion = "bic", observations = data, folds = NULL) suppressMessages(select_lv(
    f, observations, unit = "species", cluster = "species", ranks = list(phy = 0L, tip = 0L),
    criterion = criterion, folds = folds, family = family, control = gllvmTMBcontrol(se = FALSE)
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
    expect_error(run(family, "blocked_cv"), "Supply one nonmissing fold label")
    masked <- data
    folds <- (group - 1L) %/% 3L + 1L
    for (fold in 1:4) {
      rows <- which(folds == fold)
      masked$low[rows[1L]] <- NA
      masked$high[rows[2L]] <- NA_integer_
    }
    masked_ic <- run(family, observations = masked)
    expect_true(masked_ic$complete, info = masked_ic$table$message)
    expect_equal(masked_ic$table$nobs, 136L)
    expect_equal(masked_ic$table$npar, 9L)
    masked_cv <- run(family, "blocked_cv", masked, folds)
    expect_true(masked_cv$complete, info = paste(masked_cv$folds$message, collapse = "\n"))
    expect_equal(masked_cv$folds$n_train, rep(102L, 4L))
    expect_equal(masked_cv$folds$n_held, rep(34L, 4L))
    shortcut <- suppressMessages(gllvmTMB(f, masked, unit = "species", cluster = "species",
      family = family, control = gllvmTMBcontrol(se = FALSE), rank_candidates = list(phy = 0L, tip = 0L),
      rank_criterion = "blocked_cv", rank_folds = folds))
    expect_identical(shortcut$select_lv$folds, masked_cv$folds)
    expect_identical(shortcut$opt$par, masked_cv$selected_fit$opt$par)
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

  folds <- ifelse(group <= n / 2, 1L, 2L)
  data$c <- ordered(ifelse(folds == 2L & data$c == 3L, 2L, data$c), levels = 1:3)
  blocked <- suppressMessages(select_lv(f, data, unit = "species", cluster = "species",
    ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = folds,
    family = ordinal_probit(), control = gllvmTMBcontrol(se = FALSE)))
  expect_false(blocked$complete)
  expect_null(blocked$selected_fit)
  missing <- blocked$folds$fold == 1L
  expect_true(all(is.na(blocked$folds$log_score[missing])))
  expect_match(blocked$folds$message[missing], "Ordinal training fold does not contain every required category for c")
  data$a[1L] <- NA_integer_
  masked_blocked <- suppressMessages(select_lv(f, data, unit = "species", cluster = "species",
    ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = folds,
    family = ordinal_probit(), control = gllvmTMBcontrol(se = FALSE)))
  expect_null(masked_blocked$selected_fit)
  expect_match(masked_blocked$folds$message[missing], "Ordinal training fold does not contain every required category for c")
  expect_equal(masked_blocked$folds$n_held[missing], 191L)
})

test_that("ordinal held scores use the signed joint and training Laplace modes", {
  beta <- 0.35
  cuts <- c(-Inf, 0, 0.9, Inf)
  values <- c(1L, 2L, 2L, 3L, 3L, 3L, 1L)
  group <- rep(1:2, c(4L, 3L))
  cross <- 0.55 * sqrt(0.78 * 1.05)
  covariance <- matrix(c(0.78, cross, cross, 1.05), 2L)[group, group]
  expected <- c(logit = -2.99950607126398, probit = -3.70228011086260)
  for (link in names(expected)) {
    density <- function(i) .lv_ordinal_laplace(
      rep(beta, length(i)), covariance[i, i, drop = FALSE],
      cuts[values[i]], cuts[values[i] + 1L], probit = link == "probit"
    )
    expect_equal(density(seq_along(values)) - density(1:4), expected[[link]], tolerance = 1e-9)
  }
})
