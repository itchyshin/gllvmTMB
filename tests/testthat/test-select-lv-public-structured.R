test_that("public named rank selection requires an explicit criterion", {
  f <- traits(a, b) ~ latent(0 + trait | unit)
  d <- data.frame(unit = letters[1:4], a = c(0, 1, 2, 3), b = c(4, 0, 2, 1))
  expect_error(select_lv(f, d, unit = "unit", ranks = list(tip = 1L)),
               class = "gllvmTMB_select_lv_bad_args")
  expect_error(select_lv(f, d, unit = "unit", d_max = 1L, ranks = list(tip = 1L),
                         criterion = "bic"), class = "gllvmTMB_select_lv_bad_args")
  expect_error(select_lv(f, d[-1L], ranks = list(tip = 1L), criterion = "bic"),
               "nonmissing unit column")
})

test_that("public named rank selection reaches the structured likelihood", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  labels <- paste0("u", seq_len(n))
  K <- 0.65 ^ abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(n)), c(0.6, -0.45, 0.35, 0.25, -0.2)) +
    tcrossprod(rnorm(n), c(0.3, 0.4, -0.5, 0.2, -0.35))
  Y <- eta + matrix(rnorm(n * 5, sd = 0.1), nrow = n)
  colnames(Y) <- paste0("t", 1:5)
  d <- data.frame(unit = factor(labels, levels = labels), Y)
  f <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, d = 1L, unique = TRUE) +
    latent(0 + trait | unit, d = 1L, unique = TRUE)
  fit <- suppressMessages(select_lv(
    f, d, unit = "unit", cluster = "unit", ranks = list(phy = 0L, tip = 1L),
    criterion = "bic", known_sigma_eps = 0.1, control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_identical(fit$selected_ranks, list(phy = 0L, tip = 1L))
  expect_true(fit$complete)
  expect_equal(fit$table$nobs, n * 5)
  expect_equal(fit$table$bic, -2 * fit$table$loglik + log(n * 5) * fit$table$npar)
  expect_s3_class(fit$selected_fit, "gllvmTMB_multi")
})

test_that("the fit shortcut compares the same named grid and retains failures", {
  skip_if_not_installed("tidyr")
  y <- read.csv(system.file("extdata", "examples", "structured-rank-gaussian.csv", package = "gllvmTMB"))
  units <- paste0("u", seq_len(nrow(y)))
  d <- data.frame(unit = factor(units, levels = units), y)
  K <- 0.82 ^ abs(outer(seq_along(units), seq_along(units), "-"))
  dimnames(K) <- list(units, units)
  f <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, d = 1L, unique = TRUE) +
    latent(0 + trait | unit, d = 1L, unique = TRUE)
  f_auto <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, d = "auto", unique = TRUE) +
    latent(0 + trait | unit, d = "auto", unique = TRUE)
  ranks <- list(tip = 1:2, phy = 0:1)
  ctrl <- gllvmTMBcontrol(se = FALSE)
  set.seed(181L)
  expected <- suppressMessages(select_lv(f, d, unit = "unit", cluster = "unit", ranks = ranks,
                                         criterion = "bic", known_sigma_eps = 0.1,
                                         family = stats::gaussian, control = ctrl))
  expect_true(expected$complete)
  shortcut <- function(formula, control = ctrl) {
    set.seed(181L)
    suppressMessages(gllvmTMB(formula, d, unit = "unit", cluster = "unit", rank_candidates = ranks,
                               rank_criterion = "bic", known_sigma_eps = 0.1, control = control))
  }
  for (formula in list(f, f_auto)) {
    actual <- shortcut(formula)
    expect_s3_class(actual, "gllvmTMB_multi")
    expect_identical(actual$select_lv$table, expected$table)
    expect_identical(actual$select_lv$selected_ranks, expected$selected_ranks)
    expect_identical(actual$opt$par, expected$selected_fit$opt$par)
    expect_identical(as.numeric(stats::logLik(actual)), as.numeric(stats::logLik(expected$selected_fit)))
    expect_null(actual$select_lv$selected_fit)
  }
  numeric <- suppressMessages(gllvmTMB(f, d, unit = "unit", cluster = "unit", known_sigma_eps = 0.1,
                                        control = ctrl))
  expect_null(numeric$select_lv)

  limit <- gllvmTMBcontrol(se = FALSE, optimizer = "nlminb",
                           optArgs = list(control = list(iter.max = 1L, eval.max = 5L)))
  expect_warning(failed <- tryCatch(shortcut(f_auto, limit), error = identity),
                 class = "gllvmTMB_select_lv_none_compared")
  expect_s3_class(failed, "gllvmTMB_rank_selection_no_fit")
  expect_false(failed$rank_selection$complete)
  expect_null(failed$rank_selection$winner)
  expect_null(failed$rank_selection$selected_ranks)
  expect_equal(nrow(failed$rank_selection$table), 4L)
  expect_true(all(failed$rank_selection$table$status != "ok"))
})

test_that("the fit shortcut requires a criterion and candidates for automatic sources", {
  f <- traits(a, b) ~ latent(0 + trait | unit, d = "auto")
  data <- data.frame(unit = letters[1:4], a = c(1, 2, 3, 4), b = c(4, 1, 2, 1))
  expect_error(gllvmTMB(f, data, unit = "unit", rank_candidates = list(tip = 1L)),
               class = "gllvmTMB_rank_selection_bad_args")
  ordinary <- traits(a, b) ~ latent(0 + trait | unit, d = "auto", unique = FALSE)
  automatic <- gllvmTMB(ordinary, data, unit = "unit", rank_criterion = "bic",
                       known_sigma_eps = .5, control = gllvmTMBcontrol(se = FALSE))
  expect_identical(automatic$select_lv$criterion, "bic")
  fixed <- traits(a, b) ~ latent(0 + trait | unit)
  expect_error(gllvmTMB(fixed, data, unit = "unit", rank_criterion = "bic"),
               class = "gllvmTMB_rank_selection_bad_args")
  expect_error(gllvmTMB(f, data, unit = "unit", rank_candidates = list(tip = 1L),
                        rank_criterion = "blocked_cv"), class = "gllvmTMB_rank_selection_bad_args")
  expect_error(gllvmTMB(f, data, unit = "unit", rank_candidates = list(tip = 1L),
                        rank_criterion = "bic", rank_folds = c(1, 1, 2, 2)),
               class = "gllvmTMB_rank_selection_bad_args")
  expect_error(gllvmTMB(f, data, unit = "unit", rank_folds = c(1, 1, 2, 2)),
               class = "gllvmTMB_rank_selection_bad_args")

  K <- diag(4L)
  dimnames(K) <- list(data$unit, data$unit)
  mixed <- traits(a, b) ~ 1 + latent(0 + trait | unit, d = "auto") +
    phylo_latent(0 + trait | unit, vcv = K, d = 1L, unique = TRUE)
  expect_error(gllvmTMB(mixed, data, unit = "unit", rank_candidates = list(phy = 0L), rank_criterion = "bic"),
               "Supply candidate ranks for the d = 'auto' source tip")
})

test_that("the fit shortcut delegates blocked scores and failure diagnostics", {
  skip_if_not_installed("tidyr")
  y <- read.csv(system.file("extdata", "examples", "structured-rank-gaussian.csv", package = "gllvmTMB"))
  units <- paste0("u", seq_len(nrow(y)))
  d <- data.frame(unit = factor(units, levels = units), y)
  K <- 0.82 ^ abs(outer(seq_along(units), seq_along(units), "-"))
  dimnames(K) <- list(units, units)
  f <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, d = "auto", unique = TRUE) +
    latent(0 + trait | unit, d = 1L, unique = TRUE)
  ranks <- list(phy = 0:1)
  folds <- rep(1:3, each = 8L)
  fit <- function(control, shortcut = FALSE, data = d) {
    set.seed(181L)
    if (shortcut) {
      return(suppressMessages(gllvmTMB(f, data, unit = "unit", cluster = "unit",
        rank_candidates = ranks, rank_criterion = "blocked_cv", rank_folds = folds,
        known_sigma_eps = 0.1, control = control)))
    }
    suppressMessages(select_lv(f, data, unit = "unit", cluster = "unit", ranks = ranks,
      criterion = "blocked_cv", folds = folds, known_sigma_eps = 0.1, control = control))
  }
  direct <- fit(gllvmTMBcontrol(se = FALSE))
  expect_true(direct$complete)
  auto <- fit(gllvmTMBcontrol(se = FALSE), shortcut = TRUE)
  expect_identical(auto$select_lv$table, direct$table)
  expect_identical(auto$select_lv$folds, direct$folds)
  expect_identical(auto$select_lv$selected_ranks, direct$selected_ranks)
  expect_identical(auto$opt$par, direct$selected_fit$opt$par)

  limit <- gllvmTMBcontrol(se = FALSE, optimizer = "nlminb",
                           optArgs = list(control = list(iter.max = 1L, eval.max = 5L)))
  incomplete <- fit(limit)
  failed <- tryCatch(fit(limit, shortcut = TRUE), error = identity)
  expect_s3_class(failed, "gllvmTMB_rank_selection_no_fit")
  expect_false(failed$rank_selection$complete)
  expect_null(failed$rank_selection$winner)
  expect_identical(failed$rank_selection$table, incomplete$table)
  expect_identical(failed$rank_selection$folds, incomplete$folds)

  masked <- d
  masked$t4[9L] <- NA_real_
  masked_cv <- fit(gllvmTMBcontrol(se = FALSE), data = masked)
  expect_true(masked_cv$complete)
  expect_equal(masked_cv$folds$n_train, rep(c(79L, 80L, 79L), 2L))
  expect_equal(masked_cv$folds$n_held, rep(c(40L, 39L, 40L), 2L))
  expect_equal(nobs(masked_cv$selected_fit), 119L)

  without_held <- masked
  without_held[folds == 2L, names(y)] <- NA_real_
  unsupported <- fit(limit, data = without_held)
  expect_equal(unsupported$folds$n_held[unsupported$folds$fold == 2L], c(0L, 0L))
  expect_match(unsupported$folds$message[unsupported$folds$fold == 2L], "hold out observed responses", all = TRUE)
  expect_null(unsupported$selected_fit)
})

test_that("masked Lognormal folds report measured cells and whole-group support", {
  y <- read.csv(system.file("extdata", "examples", "structured-rank-lognormal.csv",
                            package = "gllvmTMB"))
  labels <- paste0("g", seq_len(16L))
  group <- rep(labels, each = 2L)
  folds <- rep(seq_len(4L), each = 8L)
  kernel <- 0.6 ^ abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(kernel) <- list(labels, labels)
  f <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = kernel, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  data <- data.frame(group = factor(group, levels = labels), y)
  run <- function(data, control) {
    suppressMessages(select_lv(
      f, data, unit = "group", cluster = "group", family = lognormal(link = "log"),
      ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = folds,
      missing = miss_control(response = "include"), control = control
    ))
  }
  fitted <- run(data, gllvmTMBcontrol(se = FALSE))
  expect_true(fitted$complete)
  expect_equal(nobs(fitted$selected_fit), 92L)
  expect_equal(fitted$folds$n_train, rep(69L, 4L))
  expect_equal(fitted$folds$n_held, rep(23L, 4L))
  expect_equal(fitted$folds$groups_train, rep(12L, 4L))
  expect_equal(fitted$folds$groups_held, rep(4L, 4L))

  data[!(data$group %in% labels[c(1L, 5L)]), names(y)] <- NA_real_
  incomplete <- run(data, gllvmTMBcontrol(se = FALSE))
  unsupported <- subset(incomplete$folds, fold <= 2L)
  expect_equal(unsupported$groups_train, c(1L, 1L))
  expect_match(unsupported$message, "at least two observed groups", all = TRUE)
  empty <- subset(incomplete$folds, fold > 2L)
  expect_equal(empty$n_held, c(0L, 0L))
  expect_equal(empty$groups_held, c(0L, 0L))
  expect_match(empty$message, "hold out observed responses", all = TRUE)
  expect_false(incomplete$complete)
  expect_null(incomplete$selected_fit)
})

test_that("the fit shortcut normalizes aliases and forwards supplied fit arguments", {
  f <- traits(a, b) ~ 1 + latent(0 + trait | unit)
  data <- data.frame(unit = letters[1:4], a = c(1, 2, 3, 4), b = c(4, 1, 2, 1))
  captured <- NULL
  spy <- function(formula, data, ..., ranks, criterion) {
    captured <<- c(list(ranks = ranks, criterion = criterion), list(...))
    list(selected_fit = structure(list(), class = "gllvmTMB_multi"))
  }
  local_mocked_bindings(select_lv = spy, .package = "gllvmTMB")
  ctrl <- gllvmTMBcontrol(se = FALSE)
  fit <- suppressMessages(gllvmTMB(f, data, site = "unit", species = "cluster",
                                   family = stats::poisson, control = ctrl, rank_candidates = list(tip = 1L),
                                   rank_criterion = "aic"))
  expect_identical(captured$unit, "unit")
  expect_false("site" %in% names(captured))
  expect_identical(captured$species, "cluster")
  expect_identical(captured$family$family, "poisson")
  expect_identical(captured$control, ctrl)
  expect_identical(captured$ranks, list(tip = 1L))
  expect_identical(captured$criterion, "aic")
  expect_s3_class(fit, "gllvmTMB_multi")
})
