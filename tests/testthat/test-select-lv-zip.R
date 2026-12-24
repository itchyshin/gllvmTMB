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
  select <- function(data, criterion = "bic", folds = NULL) suppressMessages(select_lv(
    model, data, unit = "group", cluster = "group", ranks = ranks,
    criterion = criterion, folds = folds, family = zi_poisson(), control = control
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
  folds <- (index - 1L) %/% 6L + 1L
  training_parameters <- NULL
  original_score <- .lv_count_blocked_log_score
  local_mocked_bindings(.lv_count_blocked_log_score = function(result, responses, training,
                                                               groups, kernel, label, ...) {
    if (identical(label, "Zero-inflated Poisson") && identical(training, folds != 1L)) {
      training_parameters <<- result$fit$opt$par
    }
    original_score(result, responses, training, groups, kernel, label, ...)
  })
  blocked <- select(data, "blocked_cv", folds)
  first_fit <- training_parameters
  expect_true(blocked$complete, info = paste(blocked$folds$message, collapse = "\n"))
  expect_true(!is.null(first_fit) && all(is.finite(blocked$folds$log_score)))
  changed <- data
  changed$t1[1L] <- changed$t1[1L] + 5L
  shifted <- select(changed, "blocked_cv", folds)
  expect_identical(first_fit, training_parameters)
  expect_gt(abs(blocked$folds$log_score[1L] - shifted$folds$log_score[1L]), 1e-3)
  shortcut <- suppressMessages(gllvmTMB(model, data, unit = "group", cluster = "group",
    family = zi_poisson(), control = control, rank_candidates = ranks,
    rank_criterion = "blocked_cv", rank_folds = folds))
  expect_identical(blocked$folds, shortcut$select_lv$folds)
  expect_identical(blocked$selected_fit$opt$par, shortcut$opt$par)
  no_zero <- data
  no_zero$t1[folds != 1L] <- no_zero$t1[folds != 1L] + 1L
  failed <- select(no_zero, "blocked_cv", folds)
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_match(failed$folds$message[1L], "requires.*zeros and positive counts")
  expect_error(select(transform(data, t1 = t1 + 1L)), "requires zeros and positive counts")
  masked <- data
  masked$t1[36L * (0:3) + 1L] <- NA_integer_
  masked$t3[36L * (0:3) + 2L] <- NA_integer_
  observed <- select(masked)
  expect_true(observed$complete, info = observed$table$message)
  expect_equal(observed$table$nobs, 424L)
  expect_equal(observed$table$npar, 12L)
  expect_equal(observed$table$bic, -2 * observed$table$loglik + log(424) * 12)
  expect_equal(observed$table$bic_sites, -2 * observed$table$loglik + log(24) * 12)
  masked_fit <- observed$selected_fit
  native_rows <- masked_fit$traits_meta$source_row
  native_traits <- levels(masked_fit$data[[masked_fit$trait_col]])[masked_fit$tmb_data$trait_id + 1L]
  response_cols <- paste0("t", 1:3)
  native_cells <- cbind(native_rows, match(native_traits, response_cols))
  expect_equal(as.numeric(masked_fit$tmb_data$y), as.numeric(as.matrix(masked[response_cols])[native_cells]))
  masked_blocked <- select(masked, "blocked_cv", folds)
  expect_true(masked_blocked$complete, info = paste(masked_blocked$folds$message, collapse = "\n"))
  expect_equal(masked_blocked$folds$n_train, rep(318L, 4L))
  expect_equal(masked_blocked$folds$n_held, rep(106L, 4L))
  expect_equal(masked_blocked$folds$groups_train, rep(18L, 4L))
  expect_equal(masked_blocked$folds$groups_held, rep(6L, 4L))
  masked_shortcut <- suppressMessages(gllvmTMB(model, masked, unit = "group", cluster = "group",
    family = zi_poisson(), control = control, rank_candidates = ranks,
    rank_criterion = "blocked_cv", rank_folds = folds))
  expect_identical(masked_blocked$folds, masked_shortcut$select_lv$folds)
  expect_identical(masked_blocked$selected_fit$opt$par, masked_shortcut$opt$par)
  mask_without_zeros <- transform(masked, t1 = t1 + 1L)
  expect_error(select(mask_without_zeros), "requires zeros and positive counts")
  masked_failed <- select(mask_without_zeros, "blocked_cv", folds)
  expect_false(masked_failed$complete)
  expect_null(masked_failed$selected_fit)
  expect_true(all(is.na(masked_failed$folds$log_score)))
  expect_true(all(grepl("requires.*zeros and positive counts", masked_failed$folds$message)))
  expect_match(.lv_zip_rank_diagnostic(NULL, NULL, 0.1), "nonpositive joint log mass")
})

test_that("masked ZIP checks diagonal identifiability with either kernel argument", {
  groups <- letters[1:3]
  data <- data.frame(
    group = rep(groups, each = 3L), x = rep(-1:1, 3L),
    t1 = c(0L, 1L, 2L, 0L, 2L, 3L, NA_integer_, NA_integer_, NA_integer_),
    t2 = rep(c(0L, 1L, 3L), 3L), t3 = rep(c(0L, 2L, 5L), 3L)
  )
  K <- matrix(c(1, 0, 0.2, 0, 1, 0.2, 0.2, 0.2, 1), 3L, 3L,
              dimnames = list(groups, groups))
  formulas <- list(
    traits(t1, t2, t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
      latent(0 + trait | group, unique = TRUE),
    traits(t1, t2, t3) ~ 1 + phylo_latent(0 + trait | group, A = K, unique = TRUE) +
      latent(0 + trait | group, unique = TRUE),
    traits(t1, t2, t3) ~ 1 + x + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
      latent(0 + trait | group, unique = TRUE)
  )
  fitter <- gllvmTMB
  body(fitter) <- quote(stop("Entered the fitter before checking source diagonals"))
  local_mocked_bindings(gllvmTMB = fitter)
  for (formula in formulas) {
    expect_warning(result <- select_lv(formula, data, unit = "group", cluster = "group",
      ranks = list(phy = 0L, tip = 0L), criterion = "bic", family = zi_poisson()),
      class = "gllvmTMB_select_lv_none_compared")
    expect_null(result$selected_fit)
    expect_match(result$table$message, "distinct phylogenetic and ordinary kernels for trait t1")
  }
})

test_that("ZIP held scoring uses signed curvature and rejects invalid mass", {
  y <- c(0L, 1L, 3L, 0L, 4L, 0L, 2L, 3L, 0L)
  sd <- sqrt(c(0.24, 0.31))
  group <- rep(1:2, c(5L, 4L))
  covariance <- ((sd %o% sd) * matrix(c(1, 0.42, 0.42, 1), 2L))[group, group]
  mean <- rep(log(2.8), length(y))
  logit <- rep(qlogis(0.29), length(y))
  train <- seq_len(5L)
  trained <- .lv_zip_laplace(y[train], mean[train], covariance[train, train], logit[train])
  expect_equal(.lv_zip_laplace(y, mean, covariance, logit) - trained, -6.03764433106651,
               tolerance = 1e-9)
  expect_error(.lv_zip_laplace(0L, 1.6760678227196908, matrix(1.465765054378524), qlogis(0.25)),
               "conditional precision")
  expect_error(.lv_zip_laplace(0L, 1.5692632923285, matrix(3.3258555333285), 0),
               "log mass is positive")
})

test_that("ZIP rejects a positive held score when the joint mass is negative", {
  y <- c(0L, 4L, 0L)
  mean <- rep(1.5692632923285, 3L)
  groups <- c("training", "training", "held")
  train <- groups == "training"
  covariance <- matrix(c(0.24, 0.24, 0, 0.24, 0.24, 0, 0, 0, 3.3258555333285), 3)
  loglik <- .lv_zip_laplace(y[train], mean[train], covariance[train, train], c(0, 0))
  joint <- .lv_zip_laplace(y, mean, covariance, rep(0, 3))
  expect_lt(joint, 0)
  expect_gt(joint - loglik, 0.38)
  local_mocked_bindings(.lv_blocked_group_distribution = function(...) {
    list(y = y, mean = mean, covariance = covariance, train_cells = train, trait = rep(1L, 3L))
  })
  fit <- list(data = data.frame(group = factor(groups[train]), trait = factor("t1")),
              unit_col = "group", trait_col = "trait", traits_meta = list(source_row = 1:2),
              tmb_data = list(site_id = c(0L, 0L), family_id_vec = c(17L, 17L), link_id_vec = c(0L, 0L)),
              opt = list(par = c(logit_zi = 0)))
  expect_error(.lv_count_blocked_log_score(list(fit = fit, nobs = 2L, loglik = loglik),
    data.frame(t1 = y), train, groups, NULL, "Zero-inflated Poisson"),
    "held-group log probability is nonfinite or positive")
})
