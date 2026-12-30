make_hurdle_beta_rank_fixture <- function() {
  set.seed(3115L)
  labels <- sprintf("b%02d", 1:24)
  groups <- rep(seq_along(labels), each = 4L)
  K <- 0.65^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  phy <- 0.15 * t(chol(K)) %*% matrix(rnorm(72L), ncol = 3L)
  tip <- 0.15 * matrix(rnorm(72L), ncol = 3L)
  mu <- plogis(sweep((phy + tip)[groups, ], 2L, c(-0.3, 0.2, 0.6), "+"))
  precision <- rep(c(300, 420, 500), each = length(groups))
  interior <- rbeta(length(mu), mu * precision, (1 - mu) * precision)
  y <- matrix(0, 2L * nrow(mu), ncol(mu), dimnames = list(NULL, c("t1", "t2", "t3")))
  y[seq.int(1L, nrow(y), by = 2L), ] <- matrix(interior, ncol = 3L)
  y[cbind(c(30, 75, 119), 1:3)] <- NA_real_
  groups <- rep(groups, each = 2L)
  data <- data.frame(group = factor(labels[groups], levels = labels), y)
  formula <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  list(data = data, formula = formula, responses = y, folds = (groups - 1L) %% 4L + 1L)
}

test_that("logit-logit delta Beta selects a factorized fit on measured cells", {
  fixture <- make_hurdle_beta_rank_fixture()
  y <- fixture$responses
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  run <- function(data = fixture$data, family = delta_beta()) {
    set.seed(121402L)
    suppressMessages(select_lv(fixture$formula, data, unit = "group", cluster = "group",
      ranks = ranks, criterion = "bic", family = family, control = control))
  }
  selected <- run()
  expect_true(selected$complete, info = selected$table$message)
  fit <- selected$selected_fit
  expect_identical(class(fit), "gllvmTMB_hurdle_beta")
  expect_identical(family(fit)$family, c("binomial", "Beta"))
  expect_identical(family(fit)$link, c("logit", "logit"))
  expect_output(print(fit), "Hurdle Beta")
  expect_identical(fit$observed, !is.na(y))
  expect_identical(fit$positive_observed, !is.na(y) & y > 0)
  expect_equal(nobs(fit), sum(!is.na(y)))
  expect_equal(nobs(fit$positive_fit), sum(y > 0, na.rm = TRUE))
  expect_equal(fit$positive_fit$tmb_data$family_id_vec, rep(7L, nobs(fit$positive_fit)))
  expect_length(fit$positive_fit$report$phi_beta, 3L)
  expect_true(all(is.finite(fit$positive_fit$report$phi_beta)))
  expect_equal(attr(logLik(fit), "df"), 15L)
  expect_equal(BIC(fit), selected$table$bic)
  expect_equal(selected$table$bic_sites, -2 * as.numeric(logLik(fit)) + 15L * log(24L))

  interior_data <- fixture$data
  interior_data[colnames(y)] <- replace(y, which(y == 0), NA_real_)
  interior <- run(interior_data, Beta())
  expect_true(interior$complete, info = interior$table$message)
  expect_identical(fit$positive_fit$opt$par, interior$selected_fit$opt$par)
  probability <- colMeans(y > 0, na.rm = TRUE)
  occurrence_ll <- sum(stats::dbinom(y > 0, 1, rep(probability, each = nrow(y)),
                                    log = TRUE), na.rm = TRUE)
  expect_equal(as.numeric(logLik(fit)), interior$table$loglik + occurrence_ll)
  expect_error(gllvmTMB(fixture$formula, fixture$data, unit = "group", cluster = "group",
                       family = delta_beta()), "Unsupported delta family")
  expect_error(run(family = delta_beta(link1 = "probit")), "logit.*occurrence.*logit")
  expect_error(run(transform(fixture$data, t1 = replace(t1, 1L, 1))), "supported interior")
  expect_error(run(transform(fixture$data, t1 = replace(t1, 1L, 1e-15))), "supported interior")
})

test_that("hurdle Beta admits positive held densities and scores a zero-only fold", {
  fixture <- make_hurdle_beta_rank_fixture()
  cols <- colnames(fixture$responses)
  folds <- fixture$folds
  held <- folds == 1L
  ranks <- list(phy = 0L, tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  cv <- function(data, shortcut = FALSE) {
    set.seed(121402L)
    if (shortcut) {
      return(suppressMessages(gllvmTMB(fixture$formula, data, unit = "group", cluster = "group",
        family = delta_beta(), control = control, rank_candidates = ranks,
        rank_criterion = "blocked_cv", rank_folds = folds)))
    }
    suppressMessages(select_lv(fixture$formula, data, unit = "group", cluster = "group",
      ranks = ranks, criterion = "blocked_cv", folds = folds, family = delta_beta(), control = control))
  }
  baseline <- cv(fixture$data)
  expect_true(baseline$complete, info = paste(baseline$folds$message, collapse = "\n"))
  expect_true(any(baseline$folds$log_score > 0))

  data <- fixture$data
  for (name in cols) data[[name]][held & !is.na(data[[name]])] <- 0
  y <- as.matrix(data[cols])
  result <- cv(data)
  expect_equal(nrow(result$folds), 4L)
  expect_equal(result$folds$n_held, as.integer(tapply(rowSums(!is.na(y)), folds, sum)))
  expect_equal(result$folds$groups_held, rep(6L, 4L))
  expect_equal(result$folds$positive_held[1L], 0L)
  expect_equal(result$folds$log_score[1L],
    sum(colSums(!is.na(y[held, , drop = FALSE])) * log1p(-colMeans(y[!held, , drop = FALSE] > 0, na.rm = TRUE))),
    tolerance = 1e-6)

  data$t1[!is.na(data$t1)] <- 0
  failed <- cv(data)
  expect_false(failed$complete)
  expect_equal(nrow(failed$folds), 4L)
  expect_true(all(grepl("zeros and positive", failed$folds$message)))
  expect_null(failed$winner)
  expect_null(failed$selected_fit)
  err <- tryCatch(cv(data, shortcut = TRUE), gllvmTMB_rank_selection_no_fit = identity)
  expect_identical(err$rank_selection$folds, failed$folds)
})
