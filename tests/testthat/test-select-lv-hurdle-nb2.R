make_hurdle_nb2_rank_fixture <- function() {
  set.seed(3015L)
  labels <- sprintf("n%02d", 1:24)
  group <- rep(seq_along(labels), each = 4L)
  K <- 0.72^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  phy <- 0.38 * t(chol(K)) %*% matrix(rnorm(72L), ncol = 3L)
  tip <- 0.40 * matrix(rnorm(72L), ncol = 3L)
  eta <- sweep((phy + tip)[group, ], 2L, c(0.6, 1.1, 1.25), "+")
  size <- rep(c(0.80, 1.42, 2.34), each = length(group))
  rate <- exp(eta)
  p0 <- stats::dnbinom(0, mu = rate, size = size)
  counts <- stats::qnbinom(p0 + (1 - p0) * matrix(runif(length(rate)), ncol = 3L),
                          mu = rate, size = size)
  y <- matrix(0, 2L * nrow(rate), 3L, dimnames = list(NULL, c("t1", "t2", "t3")))
  y[seq.int(1L, nrow(y), by = 2L), ] <- counts
  y[cbind(c(30, 75, 119), 1:3)] <- NA_real_
  groups <- rep(group, each = 2L)
  data <- data.frame(group = factor(labels[groups], levels = labels), y)
  formula <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  list(data = data, formula = formula, responses = y, folds = (groups - 1L) %% 4L + 1L)
}

test_that("hurdle NB2 uses measured cells for BIC and fits a size for every count trait", {
  fixture <- make_hurdle_nb2_rank_fixture()
  y <- fixture$responses
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  run <- function(data, family) {
    set.seed(2915L)
    suppressMessages(select_lv(fixture$formula, data, unit = "group", cluster = "group",
      ranks = ranks, criterion = "bic", family = family, control = control))
  }
  selected <- run(fixture$data, hurdle_nbinom2())
  expect_true(selected$complete, info = selected$table$message)
  fit <- selected$selected_fit
  expect_identical(class(fit), "gllvmTMB_hurdle_nbinom2")
  expect_identical(family(fit)$family, "hurdle_nbinom2")
  expect_identical(family(fit)$link, c("logit", "log"))
  expect_output(print(fit), "Hurdle NB2")
  expect_identical(fit$observed, !is.na(y))
  expect_identical(fit$count_observed, !is.na(y) & y > 0)
  expect_equal(nobs(fit), sum(!is.na(y)))
  expect_equal(nobs(fit$count_fit), sum(y > 0, na.rm = TRUE))
  expect_equal(fit$count_fit$tmb_data$family_id_vec, rep(11L, nobs(fit$count_fit)))
  expect_length(fit$count_fit$report$phi_truncnb2, 3L)
  expect_true(all(fit$count_fit$report$phi_truncnb2 > 0 & fit$count_fit$report$phi_truncnb2 < 1e4))
  expect_equal(attr(logLik(fit), "df"), 15L)
  expect_equal(BIC(fit), selected$table$bic)
  expect_equal(selected$table$bic_sites, -2 * as.numeric(logLik(fit)) + 15L * log(24L))

  count_data <- fixture$data
  count_data[colnames(y)] <- replace(y, which(y == 0), NA_real_)
  positive <- run(count_data, truncated_nbinom2())
  expect_true(positive$complete, info = positive$table$message)
  expect_identical(fit$count_fit$opt$par, positive$selected_fit$opt$par)
  probability <- colMeans(y > 0, na.rm = TRUE)
  occurrence_ll <- sum(stats::dbinom(y > 0, 1, rep(probability, each = nrow(y)),
                                    log = TRUE), na.rm = TRUE)
  expect_equal(as.numeric(logLik(fit)), positive$table$loglik + occurrence_ll)
  expect_equal(fit$occurrence$probability, unname(probability))
  expect_identical(delta_truncated_nbinom2()$family, c("binomial", "truncated_nbinom2"))
  expect_error(run(fixture$data, delta_truncated_nbinom2()), "Structured rank selection supports")
  expect_error(gllvmTMB(fixture$formula, fixture$data, unit = "group", cluster = "group",
                       family = hurdle_nbinom2()), "rank_candidates")
})

test_that("hurdle NB2 scores an all-zero holdout and retains the original fold counts", {
  fixture <- make_hurdle_nb2_rank_fixture()
  cols <- colnames(fixture$responses)
  folds <- fixture$folds
  held <- folds == 1L
  data <- fixture$data
  for (name in cols) data[[name]][held & !is.na(data[[name]])] <- 0
  y <- as.matrix(data[cols])
  ranks <- list(phy = 0L, tip = 0L)
  set.seed(2915L)
  result <- suppressMessages(select_lv(fixture$formula, data, unit = "group", cluster = "group",
    ranks = ranks, criterion = "blocked_cv", folds = folds, family = hurdle_nbinom2(),
    control = gllvmTMBcontrol(se = FALSE)))
  expect_equal(nrow(result$folds), 4L)
  expect_equal(result$folds$n_held, as.integer(tapply(rowSums(!is.na(y)), folds, sum)))
  expect_equal(result$folds$groups_held, rep(6L, 4L))
  expect_equal(result$folds$positive_held[1L], 0L)
  expect_equal(result$folds$log_score[1L],
    sum(colSums(!is.na(y[held, , drop = FALSE])) * log1p(-colMeans(y[!held, , drop = FALSE] > 0, na.rm = TRUE))),
    tolerance = 1e-6)
})
