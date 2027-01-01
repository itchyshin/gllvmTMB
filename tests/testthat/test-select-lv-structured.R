test_that("blocked rank selection prevents source names from replacing fold fields", {
  measured <- matrix(TRUE, 4L, 2L)
  folds <- rep(1:2, each = 2L)
  counts <- list(positive = measured)
  clean <- data.frame(left = 1:2)
  eligible <- function(ranks, train) -20 * ranks$left
  refit <- function(ranks) list(converged = TRUE, fit = ranks)
  run <- function(grid, score = eligible) {
    .lv_select_blocked_grid(grid, folds, measured, score, refit, 1e-8,
                            audit_support = TRUE, cell_counts = counts)
  }
  fit <- run(clean)
  expect_equal(fit$table$blocked_cv, c(40, 80))
  expect_identical(fit$selected_ranks, list(left = 1L))
  incomplete <- run(clean, function(...) stop("injected fold failure"))
  expect_false(incomplete$complete)
  expect_null(incomplete$winner)
  expect_true(all(is.na(incomplete$folds$log_score)))
  expect_true(all(incomplete$folds$message == "injected fold failure"))
  forbidden <- c("fold", "log_score", "message", "n_train", "n_held",
                 "groups_train", "groups_held", "positive_train", "positive_held")
  for (name in forbidden) {
    conflicting <- clean
    names(conflicting) <- name
    expect_error(run(conflicting, function(...) stop("score callback must stay unused")),
                 paste0("conflicts with a blocked CV fold field.*", name))
  }
})

test_that("structured rank candidates preserve environments and fixed terms", {
  K <- diag(4)
  f <- traits(y1, y2, y3, y4, y5) ~ size +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, d = 2, common = TRUE)
  terms <- .lv_rank_terms(f, 5L)
  grid <- .lv_rank_grid(list(tip = c(2L, 1L), phy = c(1L, 0L)), terms, 5L)
  expect_identical(names(grid), c("phy", "tip"))
  expect_identical(as.integer(grid$phy), c(0L, 0L, 1L, 1L))
  expect_identical(as.integer(grid$tip), c(1L, 2L, 1L, 2L))

  diagonal <- .lv_rank_formula(f, terms, list(phy = 0L))
  expect_identical(environment(diagonal), environment(f))
  expect_identical(diagonal[[3L]][[3L]], f[[3L]][[3L]])
  expect_identical(diagonal[[3L]][[2L]][[3L]],
                   quote(phylo_indep(formula = 0 + trait | species, vcv = K)))
  tip_diagonal <- .lv_rank_formula(f, terms, list(tip = 0L))
  expect_identical(tip_diagonal[[3L]][[3L]], quote(indep(formula = 0 + trait | species, common = TRUE)))
  expect_error(.lv_rank_grid(list(phy = c(1L, 1L)), terms, 5L), "Invalid candidate")
  expect_error(.lv_rank_grid(list(phy = 3L), terms, 5L), "more free coordinates")
  expect_error(.lv_rank_grid(list(unknown = 1L), terms, 5L), "named list")
})

test_that("structured rank audit retains failures and breaks ties deterministically", {
  grid <- data.frame(phy = c(0L, 0L, 1L, 1L), tip = c(1L, 2L, 1L, 2L))
  candidate <- function(ranks) {
    if (ranks$phy == 1L && ranks$tip == 2L) stop("injected failure")
    list(loglik = -20, npar = 4L, nobs = 12L, converged = TRUE, fit = ranks)
  }
  expect_warning(result <- .lv_select_rank_grid(grid, candidate, 12L, 4L, "bic", 1e-8),
                 class = "gllvmTMB_select_lv_provisional")
  expect_equal(result$table$bic[1L], 40 + 4 * log(12))
  expect_equal(result$table$bic_sites[1L], 40 + 4 * log(4))
  expect_identical(result$table$status, c("ok", "ok", "ok", "error"))
  expect_match(result$table$message[4L], "injected failure")
  expect_identical(result$ties, 1:3)
  expect_identical(result$selected_ranks, list(phy = 0L, tip = 1L))
  expect_false(result$complete)
  expect_true(result$provisional)

  wrong <- function(ranks) list(loglik = -20, npar = 4L, nobs = 11L, converged = TRUE, fit = ranks)
  expect_warning(rejected <- .lv_select_rank_grid(grid, wrong, 12L, 4L, "aic", 1e-8),
                 class = "gllvmTMB_select_lv_none_compared")
  expect_true(all(rejected$table$status == "incomparable"))
  expect_null(rejected$selected_fit)
  expect_false(rejected$complete)
  expect_false(rejected$provisional)

  tied <- grid[2:3, ]
  result <- .lv_select_rank_grid(tied, candidate, 12L, 4L, "aic", 1e-8)
  expect_equal(result$table$bic[result$winner], min(result$table$bic))
  expect_true(result$complete)

  flagged <- function(ranks) {
    row <- candidate(ranks)
    if (ranks$tip == 1L) row$diagnostic <- "Loading screen failed."
    row
  }
  expect_warning(result <- .lv_select_rank_grid(grid[1:2, ], flagged, 12L, 4L, "bic", 1e-8),
                 class = "gllvmTMB_select_lv_provisional")
  expect_identical(result$table$status, c("diagnostic_failure", "ok"))
  expect_identical(result$table$message[1L], "Loading screen failed.")
  expect_equal(result$table$loglik[1L], -20)
  expect_identical(result$winner, 2L)
  expect_true(result$provisional)
})

test_that("structured rank search refuses alternate likelihood routes before fitting", {
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  d <- data.frame(species = c("a", "b"), y1 = c(1, 2), y2 = c(3, 4))
  run <- function(...) .lv_select_structured(f, d, list(tip = 1L), "bic", "species", ...)
  expect_error(run(fam = stats::poisson()), "exact named fit arguments")
  expect_error(run(stats::poisson()), "exact named fit arguments")
  expect_error(run(control = list(prior_table = list(1))), "unpenalized fits")
  expect_error(run(control = list(residual_sd_prior = list(1))), "unpenalized fits")
  expect_error(run(control = list(integration = "va")), "Laplace integration")
  expect_error(run(control = list(aghq = TRUE)), "Laplace integration")
})

test_that("blocked selection accounts for all folds and withholds a partial-grid winner", {
  grid <- data.frame(phy = c(0L, 1L), tip = 1L)
  folds <- c("a", "a", "b", "b")
  observed <- matrix(TRUE, 4, 2)
  scored <- function(candidate, training) {
    expect_equal(sum(training), 2L)
    if (candidate$phy == 1L && training[1L]) stop("injected fold error")
    -10 - candidate$phy
  }
  refit <- function(candidate) list(converged = TRUE, fit = candidate)
  failed <- .lv_select_blocked_grid(grid, folds, observed, scored, refit, 1e-8)
  expect_false(failed$complete)
  expect_null(failed$winner)
  expect_null(failed$selected_fit)
  expect_equal(nrow(failed$folds), 4L)
  expect_equal(sum(is.na(failed$folds$log_score)), 1L)
  expect_match(tail(failed$folds$message, 1L), "injected fold error")
  done <- .lv_select_blocked_grid(grid, folds, observed,
                                 function(candidate, training) -10 - candidate$phy, refit, 1e-8)
  expect_true(done$complete)
  expect_identical(done$selected_fit, list(phy = 0L, tip = 1L))
  expect_equal(done$table$blocked_cv, c(20, 22))
  expect_error(.lv_select_blocked_grid(grid, rep("a", 4), observed, scored, refit, 1e-8),
               "at least two folds")
  observed[3:4, 1L] <- FALSE
  expect_error(.lv_select_blocked_grid(grid, folds, observed, scored, refit, 1e-8),
               "retain every training trait")
})

test_that("blocked selection refuses fit-derived starts", {
  f <- traits(y1, y2) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  dat <- data.frame(species = letters[1:4], y1 = 1:4, y2 = 4:1)
  expect_error(
    .lv_select_structured(
      f, dat, list(phy = 0L), "blocked_cv", "species", cluster = "species",
      known_sigma_eps = 0.1, control = list(start_from = list()), folds = c(1, 1, 2, 2)
    ),
    "cannot use start_from"
  )
})


test_that("structured Poisson admission requires counts and restricts blocked CV structure", {
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  d <- data.frame(species = c("a", "b"), y1 = c(1, 2.5), y2 = c(3, 4))
  expect_error(
    .lv_select_structured(f, d, list(tip = 1L), "bic", "species", family = stats::poisson()),
    "finite nonnegative counts"
  )
  expect_error(
    select_lv(f, transform(d, y1 = c(1, 2), y2 = c(0, NA_real_)), unit = "species",
              ranks = list(tip = 1L), criterion = "bic", family = stats::poisson()),
    "Every Poisson trait must have at least one observed positive count\\. Check y2"
  )
  expect_error(
    .lv_select_structured(f, transform(d, y1 = c(1, 2)), list(tip = 0L), "blocked_cv", "species",
                          family = stats::poisson()),
    "Poisson blocked CV requires one row per unit"
  )
  expect_error(
    .lv_select_structured(f, d, list(tip = 1L), "bic", "species", family = stats::binomial()),
    "Bernoulli responses must be numeric or logical values of zero or one"
  )
  expect_error(
    .lv_select_structured(f, d, list(tip = 1L), "bic", "species",
                          family = stats::poisson(link = "identity")),
    "Structured rank selection supports Gaussian identity, Poisson log"
  )
  expect_error(
    .lv_select_structured(f, d, list(tip = 1L), "bic", "species",
                          family = stats::poisson(), known_sigma_eps = 0.1),
    "cannot use known_sigma_eps"
  )
})

test_that("Poisson Laplace subtraction agrees with fixed-point and whole-block references", {
  expected <- c(-2.32087870571960, -2.45513200718987, -2.31906565056090,
                -2.45440603521998, -2.40681232646132, -2.40758150141884)
  parameters <- expand.grid(held = c(0L, 5L), rho = c(0, 0.35, 0.8))
  train <- .lv_poisson_laplace(3, log(3), matrix(0.42, 1L, 1L))
  expect_equal(train, -1.90360500986582, tolerance = 1e-10)
  for (i in seq_len(nrow(parameters))) {
    rho <- parameters$rho[i]
    covariance <- 0.42 * matrix(c(1, rho, rho, 1), 2L)
    full <- .lv_poisson_laplace(c(3, parameters$held[i]), rep(log(3), 2L), covariance)
    expect_equal(full - train, expected[i], tolerance = 1e-10)
  }

  y <- c(3, 0, 5)
  covariance <- 0.42 * 0.8 ^ abs(outer(1:3, 1:3, "-"))
  joint <- .lv_poisson_laplace(y, rep(log(3), 3L), covariance) - train
  marginal_sum <- sum(vapply(2:3, function(i) {
    pair <- c(1L, i)
    .lv_poisson_laplace(y[pair], rep(log(3), 2L), covariance[pair, pair]) - train
  }, numeric(1L)))
  expect_equal(joint, -5.37055329775468, tolerance = 1e-10)
  expect_equal(marginal_sum, -4.83709927437003, tolerance = 1e-10)
  expect_lt(abs(joint - (-5.3685091728092)), 0.003)
  expect_gt(abs(joint - marginal_sum), 0.5)
  expect_equal(.lv_poisson_laplace(y, rep(log(3), 3L), matrix(0, 3L, 3L)),
               sum(dpois(y, 3, log = TRUE)))
  expect_true(is.finite(.lv_poisson_laplace(y, rep(log(3), 3L), matrix(0.42, 3L, 3L))))
  expect_error(.lv_poisson_laplace(y, rep(log(3), 3L), -diag(3L)), "positive semidefinite")
})

test_that("Poisson blocked CV scores whole units and retains failures", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 40L
  labels <- paste0("u", seq_len(n))
  K <- 0.65 ^ abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(n)), c(0.6, -0.45, 0.35, 0.25, -0.2)) +
    tcrossprod(rnorm(n), c(0.3, 0.4, -0.5, 0.2, -0.35))
  counts <- matrix(rpois(length(eta), exp(1.7 + eta)), nrow = n)
  colnames(counts) <- paste0("t", 1:5)
  d <- data.frame(species = factor(labels, levels = labels), counts)
  f <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- rep(1:4, length.out = n)
  run <- function(data = d, fold_ids = folds, ranks = list(phy = 0L, tip = 1L)) {
    suppressMessages(select_lv(f, data, unit = "species", cluster = "species", ranks = ranks,
                               criterion = "blocked_cv", folds = fold_ids, family = stats::poisson(),
                               control = gllvmTMBcontrol(se = FALSE)))
  }
  expect_error(run(d[c(1, 1, 2:40), ], folds[c(1, 1, 2:40)]), "requires one row per unit")
  expect_error(run(fold_ids = folds[-1L]), "one nonmissing fold label per data row")
  result <- run()
  expect_true(result$complete, info = paste(result$folds$message, collapse = "; "))
  expect_identical(result$folds$fold, 1:4)
  expect_true(all(is.finite(result$folds$log_score)))
  expect_equal(result$table$blocked_cv, -sum(result$folds$log_score))
  expect_identical(result$selected_ranks, list(phy = 0L, tip = 1L))
  expect_s3_class(result$selected_fit, "gllvmTMB_multi")
  expect_false("n_held" %in% names(result$folds))

  masked <- d
  masked[1L, paste0("t", 1:5)] <- NA_integer_
  masked$t2[2L] <- NA_integer_
  trained <- NULL
  native_score <- .lv_count_blocked_log_score
  local_mocked_bindings(.lv_count_blocked_log_score = function(result, responses, training, groups, kernel,
                                                              label, trials = NULL, binomial_link = "logit") {
    if (identical(training, folds != 1L)) trained <<- result$fit$opt$par
    native_score(result, responses, training, groups, kernel, label, trials, binomial_link)
  })
  masked_cv <- run(masked)
  expect_true(masked_cv$complete, info = paste(masked_cv$folds$message, collapse = "; "))
  expect_equal(nobs(masked_cv$selected_fit), 194L)
  expect_equal(masked_cv$folds$n_train, c(149L, 145L, 144L, 144L))
  expect_equal(masked_cv$folds$n_held, c(45L, 49L, 50L, 50L))
  expect_equal(masked_cv$folds$groups_train, c(30L, 29L, 29L, 29L))
  expect_equal(masked_cv$folds$groups_held, c(9L, 10L, 10L, 10L))
  unaffected <- trained
  changed <- masked
  changed$t1[5L] <- changed$t1[5L] + 1L
  changed_cv <- run(changed)
  expect_identical(trained, unaffected)
  expect_false(isTRUE(all.equal(masked_cv$folds$log_score[1L], changed_cv$folds$log_score[1L])))

  no_held <- d
  no_held[folds == 1L, paste0("t", 1:5)] <- NA_integer_
  absent <- run(no_held, ifelse(folds == 1L, 1L, 2L))
  expect_equal(absent$folds$n_held, c(0L, 150L))
  expect_equal(absent$folds$groups_held, c(0L, 30L))
  expect_true(all(grepl("retain every training trait", absent$folds$message, fixed = TRUE)))
  expect_false(absent$complete)
  expect_null(absent$selected_fit)

  confounded <- d
  confounded$t1 <- NA_integer_
  confounded$t1[1:2] <- c(2L, 3L)
  separated <- run(confounded, ifelse(folds == 1L, 1L, 2L))
  expect_true(all(grepl("distinct phylogenetic and ordinary kernels for trait t1",
                       separated$folds$message, fixed = TRUE)))
  expect_false(separated$complete)
  expect_null(separated$selected_fit)

  confounded$t1[2L] <- NA_integer_
  expect_warning(ic <- suppressMessages(select_lv(f, confounded, unit = "species", cluster = "species",
    ranks = list(phy = 0L, tip = 0L), criterion = "bic", family = stats::poisson(),
    control = gllvmTMBcontrol(se = FALSE))), class = "gllvmTMB_select_lv_none_compared")
  expect_match(ic$table$message, "distinct phylogenetic and ordinary kernels for trait t1")
  expect_null(ic$selected_fit)

  zero_train <- transform(d, t1 = as.integer(folds == 1L), t2 = as.integer(folds != 1L))
  failed <- run(zero_train, ifelse(folds == 1L, 1L, 2L), ranks = list(phy = 0:1, tip = 1L))
  expect_equal(nrow(failed$folds), 4L)
  expect_true(all(is.na(failed$folds$log_score)))
  expect_true(all(grepl("positive count for every trait", failed$folds$message, fixed = TRUE)))
  expect_identical(failed$table$status, rep("incomplete", 2L))
  expect_false(failed$complete)
  expect_null(failed$winner)
  expect_null(failed$selected_fit)
})

test_that("right-censored Poisson rank selection checks the long response and scoring scope", {
  f <- cbind(y, censored) ~ 0 + trait + latent(0 + trait | species, unique = TRUE)
  d <- data.frame(species = rep(c("a", "b"), each = 2L), trait = rep(c("y1", "y2"), 2L),
                  y = c(0, 1, 3, 2), censored = c(0L, 0L, 1L, 0L))
  run <- function(data = d, formula = f, family = censored_poisson(), criterion = "bic", ...) {
    select_lv(formula, data, unit = "species", ranks = list(tip = 0L),
              family = family, criterion = criterion, ...)
  }
  expect_error(run(formula = traits(cbind(y, censored)) ~ 1), "long-format cbind")
  expect_error(run(formula = y ~ 1), "two response column names")
  expect_error(run(formula = cbind(y + 1, censored) ~ 1), "two response column names")
  expect_error(run(family = stats::poisson()), "wide traits")
  wrong_link <- censored_poisson()
  wrong_link$link <- "identity"
  expect_error(run(family = wrong_link), "censored Poisson log")
  expect_error(run(criterion = "blocked_cv"), "Censored Poisson blocked CV.*trait intercepts")
  expect_error(run(folds = 1:4), "Fold assignments require")
  expect_error(run(known_sigma_eps = 0.2), "Censored Poisson.*cannot use known_sigma_eps")
  expect_error(run(weights = rep(1, 4)), "unweighted TMB maximum likelihood")
  expect_error(run(missing = miss_control(predictor = "model")), "no predictor imputation")
  expect_error(run(transform(d, trait = replace(trait, 1L, NA))), "nonmissing trait labels")
  for (bad_limit in c(-1, 1.5, Inf, 2^54)) {
    expect_error(run(transform(d, y = replace(y, 3L, bad_limit))), "finite nonnegative integers")
  }
  expect_error(run(transform(d, y = replace(y, 3L, 0))), "limits must be positive integers")
  for (bad_flag in c(-1, 2, 1.5, Inf)) {
    expect_error(run(transform(d, censored = replace(censored, 3L, bad_flag))), "indicators must be 0")
  }
  expect_error(run(transform(d, y = ifelse(trait == "y1", NA, y))), "observed responses for every trait")
  expect_error(run(transform(d, y = replace(y, 1L, NA))), "All-censored traits")
  expect_error(run(transform(d, y = c(0, 1, 0, 2), censored = 0)), "positive count or censoring limit")
})

test_that("censored Poisson rank selection audits exact zeros, limits and missing cells", {
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  rates <- exp(1.7 + tcrossprod(rnorm(n), c(0.6, -0.45, 0.35))[group, ])
  y <- rpois(length(rates), as.vector(t(rates)))
  limit <- 7L + seq_along(y) %% 4L
  censored <- y >= limit
  d <- data.frame(species = factor(rep(group, each = ncol(rates))),
                  taxon = factor(rep(c("y1", "y2", "y3"), times = nrow(rates))),
                  y = pmin(y, limit), censored = censored)
  d$y[1L] <- 0L
  d$censored[1L] <- FALSE
  missed <- c(which(!d$censored)[2L], which(d$censored)[1L])
  d$y[missed[1L]] <- NA_integer_
  d$censored[missed[2L]] <- NA
  f <- cbind(y, censored) ~ 0 + taxon + latent(0 + taxon | species, unique = TRUE)
  ranks <- list(tip = 0L)
  control <- gllvmTMBcontrol(se = FALSE)
  dropped <- suppressMessages(select_lv(
    f, d, trait = "taxon", unit = "species", cluster = "species", ranks = ranks,
    criterion = "bic", family = censored_poisson(), control = control
  ))
  missing <- miss_control(response = "include")
  fit <- suppressMessages(gllvmTMB(
    f, d, trait = "taxon", unit = "species", cluster = "species", rank_candidates = ranks,
    rank_criterion = "bic_sites", family = censored_poisson(), missing = missing, control = control
  ))
  included <- fit$select_lv
  expect_true(dropped$complete)
  expect_true(included$complete)
  expect_equal(included$table$nobs, nrow(d) - 2L)
  expect_equal(included$table$nobs, dropped$table$nobs)
  expect_equal(included$table$npar, 6L)
  expect_equal(included$table$loglik, dropped$table$loglik, tolerance = 1e-6)
  expect_equal(included$table$bic, -2 * included$table$loglik + 6 * log(nrow(d) - 2L))
  expect_equal(included$table$bic_sites, -2 * included$table$loglik + 6 * log(n))
  expect_true(as.logical(fit$tmb_data$is_y_observed[1L]))
  expect_equal(fit$tmb_data$y[1L], 0)
  expect_equal(which(fit$tmb_data$is_y_observed == 0), sort(missed))
  expected <- .lv_censored_poisson_rank_data(f, d, "species", list(trait = "taxon", missing = missing))
  expect_null(.lv_check_rank_cells(fit, expected))
  fit$tmb_data$cens_limit[1L] <- 1
  expect_error(.lv_check_rank_cells(fit, expected), "expected right-censoring indicators and limits")
  fit$missing_data$original_row[1:2] <- rev(fit$missing_data$original_row[1:2])
  expect_error(.lv_check_rank_cells(fit, expected), "expected observations")

  audit <- .lv_check_rank_cells
  testthat::local_mocked_bindings(.lv_check_rank_cells = function(fit, expected) {
    if (fit$tmb_data$use_rr_B == 1L) {
      fit$tmb_data$cens_limit[1L] <- 1
    }
    audit(fit, expected)
  }, .package = "gllvmTMB")
  expect_warning(partial <- suppressMessages(select_lv(
    f, d, trait = "taxon", unit = "species", cluster = "species", ranks = list(tip = 0:1),
    criterion = "bic", family = censored_poisson(), missing = missing, control = control
  )), class = "gllvmTMB_select_lv_provisional")
  expect_identical(partial$table$status, c("ok", "error"))
  expect_match(partial$table$message[2L], "expected right-censoring indicators and limits")
  expect_true(is.na(partial$table$bic[2L]))
  expect_false(partial$complete)
  expect_true(partial$provisional)
  expect_identical(partial$selected_ranks, list(tip = 0L))
})

test_that("censored Poisson blocked CV keeps long rows in unit groups and audits fold support", {
  groups <- rep(letters[1:4], each = 6L)
  d <- data.frame(species = groups, trait = rep(letters[1:3], 8L),
                  y = rep(c(0, 2, 3, 5, 5, 5), 4L), censored = rep(c(0, 0, 0, 1, 1, 1), 4L))
  K <- 0.5^abs(outer(1:4, 1:4, "-"))
  dimnames(K) <- rep(list(unique(groups)), 2L)
  f <- cbind(y, censored) ~ 0 + trait +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- rep(1:2, each = 12L)
  run <- function(data = d, formula = f, labels = folds) {
    select_lv(formula, data, unit = "species", cluster = "species", ranks = list(phy = 0L, tip = 0:1),
              family = censored_poisson(), criterion = "blocked_cv", folds = labels)
  }
  expect_error(run(transform(d, y = replace(y, 4L, 0))), "limits must be positive integers")
  with_predictor <- with_intercept <- f
  with_predictor[[3L]] <- call("+", f[[3L]], quote(y))
  with_intercept[[3L]] <- call("+", f[[3L]], 1)
  expect_error(run(formula = with_predictor), "requires trait intercepts")
  expect_error(run(formula = with_intercept), "requires trait intercepts")
  expect_error(run(labels = rep(1:2, each = 4L)), "one nonmissing fold label per data row")
  expect_error(run(labels = replace(folds, 1L, 2L)), "same fold")

  # One trait has only censored observations everywhere. Every candidate has
  # one row per fold, with the training-specific reason for its failed score.
  degenerate <- transform(d, y = ifelse(trait == "a", pmax(y, 1L), y),
                          censored = ifelse(trait == "a", 1L, censored))
  bad <- run(degenerate)
  expect_false(bad$complete)
  expect_null(bad$winner)
  expect_null(bad$selected_fit)
  expect_identical(bad$folds$fold, rep(1:2, 2L))
  expect_true(all(is.na(bad$folds$log_score)))
  expect_true(all(grepl("requires an exact count", bad$folds$message)))
  expect_identical(bad$table$status, rep("incomplete", 2L))
  zero <- run(transform(d, y = ifelse(trait == "a", 0, y),
                        censored = ifelse(trait == "a", 0L, censored)))
  expect_true(all(grepl("positive count or censoring limit", zero$folds$message)))
  few <- run(degenerate, labels = ifelse(groups == "a", 1L, 2L))
  expect_true(all(grepl("at least two units", few$folds$message[few$folds$fold == 2L])))
  absent <- run(transform(degenerate, trait = ifelse(species %in% c("a", "b") & trait == "a", "d", trait)))
  expect_true(all(is.na(absent$folds$log_score)))
  expect_true(all(grepl("requires an exact count", absent$folds$message)))

  masked <- degenerate
  masked$y[2L] <- NA
  masked$censored[16L] <- NA
  masked_bad <- run(masked)
  expect_false(masked_bad$complete)
  expect_null(masked_bad$selected_fit)
  expect_true(all(grepl("requires an exact count", masked_bad$folds$message)))
  expect_equal(masked_bad$folds$n_train, rep(11L, 4L))
  expect_equal(masked_bad$folds$n_held, rep(11L, 4L))
})

test_that("censored Poisson tails use inclusive probabilities and observed derivatives", {
  limit <- c(1, 5, 13, 2, 20)
  eta <- log(c(0.05, 3, 0.035, 9, 20))
  tail <- function(at) .lv_censored_poisson_tail(limit, at, exp(at))
  value <- tail(eta)
  expect_equal(value$log_survival, ppois(limit - 1, exp(eta), lower.tail = FALSE, log.p = TRUE),
               tolerance = 1e-12)
  step <- 1e-5
  expect_equal(value$score, (tail(eta + step)$log_survival - tail(eta - step)$log_survival) / (2 * step),
               tolerance = 1e-8)
  expect_equal(value$curvature, (tail(eta - step)$score - tail(eta + step)$score) / (2 * step),
               tolerance = 1e-8)
  rare <- .lv_censored_poisson_tail(5, -1000, 0)
  expect_equal(rare, list(log_survival = -5000 - lgamma(6), score = 5, curvature = 0))
  expect_equal(.lv_censored_poisson_laplace(c(0, 5), c(0, 5), log(c(0.3, 3)), matrix(0, 2, 2)),
               -0.3 + ppois(4, 3, lower.tail = FALSE, log.p = TRUE), tolerance = 1e-12)
})

test_that("censored Poisson blocked scores retain joint dependence at the fitted point", {
  covariance <- 0.65 * (0.25 * diag(3) + 0.75 * 0.8^abs(outer(1:3, 1:3, "-")))
  score <- function(y, limits, rates) {
    training <- .lv_censored_poisson_laplace(y[1L], limits[1L], log(rates[1L]),
                                             covariance[1L, 1L, drop = FALSE])
    full <- .lv_censored_poisson_laplace(y, limits, log(rates), covariance)
    c(training = training, held = full - training)
  }
  base <- score(c(0, 4, 6), c(0, 0, 6), c(0.9, 2.2, 1.8))
  changed_limit <- score(c(0, 4, 9), c(0, 0, 9), c(0.9, 2.2, 1.8))
  train_tail <- score(c(5, 0, 2), c(5, 0, 0), c(1.1, 0.3, 2.5))
  rare_tail <- score(c(1, 13, 3), c(0, 13, 0), c(0.5, 0.035, 1.8))
  expect_equal(base, c(training = -0.892547333749146, held = -4.90035832316088), tolerance = 1e-10)
  expect_identical(base[["training"]], changed_limit[["training"]])
  expect_equal(changed_limit[["held"]], -6.15661822398936, tolerance = 1e-10)
  expect_equal(train_tail, c(training = -2.73562548836696, held = -2.67575697871908), tolerance = 1e-10)
  expect_equal(rare_tail, c(training = -1.30566045245174, held = -33.9281832561996), tolerance = 1e-10)
})

test_that("censored Poisson blocked CV matches the native long training model and refits", {
  set.seed(184L)
  n <- 20L
  index <- rep(seq_len(n), each = 2L)
  labels <- paste0("s", seq_len(n))
  traits <- c("b", "a", "c")
  rate <- exp(1.5 + tcrossprod(rnorm(n, sd = 0.55), c(1, -0.7, 0.5)))
  y <- rpois(length(index) * length(traits), as.vector(t(rate[index, ])))
  d <- data.frame(species = rep(labels[index], each = length(traits)),
                  taxon = rep(traits, length(index)),
                  y = pmin(y, 7L), censored = y >= 7L)
  d$species <- factor(d$species, levels = rev(labels))
  d$taxon <- factor(d$taxon, levels = sort(traits))
  d$y[1L] <- 0L
  d$censored[1L] <- FALSE
  folds <- rep(rep(1:2, each = length(index) / 2L), each = length(traits))
  K <- 0.5^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  f <- cbind(y, censored) ~ 0 + taxon +
    phylo_latent(0 + taxon | species, vcv = K, unique = TRUE) +
    latent(0 + taxon | species, unique = TRUE)
  control <- gllvmTMBcontrol(se = FALSE)
  cv <- suppressMessages(select_lv(
    f, d, unit = "species", cluster = "species", trait = "taxon",
    ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = folds,
    family = censored_poisson(), control = control
  ))
  expect_true(cv$complete, info = paste(cv$folds$message, collapse = " "))
  expect_identical(cv$winner, 1L)
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))
  fit <- cv$selected_fit
  expect_equal(nobs(fit), nrow(d))
  expect_equal(attr(logLik(fit), "df"), 9L)
  expect_equal(fit$tmb_data$cens_limit, ifelse(d$censored, d$y, 0))
  expect_equal(fit$tmb_data$y[1L], 0)
  expect_true(all(fit$tmb_data$is_y_observed == 1L))

  absent_count <- which(!d$censored & folds == 1L)[2L]
  absent_flag <- which(d$censored & folds == 2L)[1L]
  d$y[absent_count] <- NA
  d$censored[absent_flag] <- NA
  measured <- suppressMessages(select_lv(
    f, d, unit = "species", cluster = "species", trait = "taxon",
    ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = folds,
    family = censored_poisson(), control = control
  ))
  expect_true(measured$complete, info = paste(measured$folds$message, collapse = " "))
  expect_true(all(measured$folds$log_score <= 0))
  expect_equal(measured$folds$n_train, rep(59L, 2L))
  expect_equal(measured$folds$n_held, rep(59L, 2L))
  expect_equal(nobs(measured$selected_fit), nrow(d) - 2L)

  included <- suppressMessages(gllvmTMB(
    f, d, unit = "species", cluster = "species", trait = "taxon",
    rank_candidates = list(phy = 0L, tip = 0L), rank_criterion = "blocked_cv", rank_folds = folds,
    family = censored_poisson(), missing = miss_control(response = "include"), control = control
  ))
  expect_true(included$select_lv$complete)
  expect_equal(included$select_lv$folds, measured$folds, tolerance = 1e-6)
  expect_equal(which(included$tmb_data$is_y_observed == 0L), sort(c(absent_count, absent_flag)))
  expect_equal(included$tmb_data$y[1L], 0)
})

test_that("zero-truncated Poisson rank selection requires positive counts above the zero-rate limit", {
  f <- traits(y1, y2) ~ latent(0 + trait | species, unique = TRUE)
  d <- data.frame(species = c("a", "a", "b"), y1 = c(1, 2, 3), y2 = c(1, NA, 2))
  run <- function(data = d, family = truncated_poisson(), criterion = "bic", ...) {
    select_lv(f, data, unit = "species", ranks = list(tip = 0L),
              family = family, criterion = criterion, ...)
  }
  expect_error(run(transform(d, y1 = c(0, 2, 3))), "finite positive integer counts")
  expect_error(run(transform(d, y1 = c(1.5, 2, 3))), "finite positive integer counts")
  expect_error(run(transform(d, y1 = c(Inf, 2, 3))), "finite positive integer counts")
  expect_error(run(transform(d, y2 = c(1, NA, 1))), "zero-rate limit.*y2")
  expect_error(run(family = truncated_nbinom1()), "zero-truncated Poisson log")
  wrong_link <- truncated_poisson()
  wrong_link$link <- "identity"
  expect_error(run(family = wrong_link), "zero-truncated Poisson log")
  expect_error(run(criterion = "blocked_cv"), "Zero-truncated Poisson blocked CV.*trait intercepts")
  expect_error(run(known_sigma_eps = 0.1), "Zero-truncated Poisson rank selection cannot use known_sigma_eps")
})

test_that("truncated Poisson rates use observed cells and retain rejected scores", {
  check <- function(log_rates, parameters = "b_fix") {
    .lv_poisson_rate_rank_diagnostic(log_rates, c(TRUE, FALSE), parameters, "Zero-truncated Poisson")
  }
  expect_null(check(c(-700, -Inf)))
  expect_match(check(c(0, 1), "log_phi_truncnb2"), "without a fitted dispersion")
  expect_match(check(c(0, 1), "log_sigma_eps"), "without a fitted dispersion")
  expect_match(check(numeric()), "did not report")
  for (log_rate in c(-1000, 1000, NA_real_, Inf)) {
    expect_match(check(c(log_rate, 0)), "zero or nonfinite rate")
  }
  diagnostic <- check(c(-1000, 0))
  expect_warning(audit <- .lv_select_rank_grid(data.frame(tip = 0:1), function(ranks) {
    if (ranks$tip == 0L) {
      list(loglik = -5, npar = 3L, nobs = 6L, converged = TRUE, diagnostic = diagnostic)
    } else {
      list(loglik = -7, npar = 4L, nobs = 6L, converged = TRUE)
    }
  }, cells = 6L, sites = 3L, criterion = "bic", tie_atol = 0),
  class = "gllvmTMB_select_lv_provisional")
  expect_identical(audit$table$status, c("diagnostic_failure", "ok"))
  expect_lt(audit$table$bic[1L], audit$table$bic[2L])
  expect_identical(audit$selected_ranks, list(tip = 1L))
})

test_that("public truncated Poisson rank selection uses the exact mask without a dispersion", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  means <- tcrossprod(rnorm(n), c(0.6, -0.45, 0.35))
  rate <- exp(0.7 + means[group, ])
  counts <- matrix(qpois(exp(-rate) + runif(length(rate)) * (-expm1(-rate)), rate), ncol = 3L)
  colnames(counts) <- c("y1", "y2", "y3")
  d <- data.frame(species = factor(group), counts)
  d$y1[2L] <- d$y2[3L] <- NA_real_
  f <- traits(y1, y2, y3) ~ 1 + latent(0 + trait | species, unique = TRUE)
  ranks <- list(tip = 0L)
  dropped <- suppressMessages(select_lv(
    f, d, unit = "species", cluster = "species", ranks = ranks, criterion = "bic",
    family = truncated_poisson(), control = gllvmTMBcontrol(se = FALSE)
  ))
  fit <- suppressMessages(gllvmTMB(
    f, d, unit = "species", cluster = "species", rank_candidates = ranks, rank_criterion = "bic",
    family = truncated_poisson(), missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  included <- fit$select_lv
  expect_true(dropped$complete)
  expect_true(included$complete)
  expect_equal(dropped$table$nobs, length(counts) - 2L)
  expect_equal(included$table$nobs, dropped$table$nobs)
  expect_equal(included$table$loglik, dropped$table$loglik, tolerance = 1e-6)
  expect_equal(included$table$npar, 6L)
  expect_false(any(grepl("^log_phi_|^log_sigma_eps$", names(fit$opt$par))))
  rewrite <- suppressMessages(rewrite_traits_lhs(f, d, missing = miss_control(response = "include")))
  y <- rewrite$data_long$.y_wide_
  expected <- .lv_rank_cells(rewrite, !is.na(y), y)
  expected$family_id <- 10L
  expect_null(.lv_check_rank_cells(fit, expected))
  expect_null(.lv_poisson_rate_rank_diagnostic(
    fit$report$eta, expected$observed, names(fit$opt$par), "Zero-truncated Poisson"
  ))
  fit$tmb_data$family_id_vec[1L] <- 2L
  expect_error(.lv_check_rank_cells(fit, expected), "expected response family and link")
})

test_that("zero-truncated Poisson blocked CV validates support and retains invalid folds", {
  skip_if_not_installed("tidyr")
  labels <- letters[1:4]
  d <- data.frame(species = rep(labels, each = 2L), y1 = 1L, y2 = rep(1:2, 4L), y3 = 2L)
  K <- 0.5^abs(outer(1:4, 1:4, "-"))
  dimnames(K) <- list(labels, labels)
  f <- traits(y2, y1, y3) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data = d, folds = rep(1:2, each = 4L), formula = f, ...) {
    suppressMessages(select_lv(
      formula, data, unit = "species", cluster = "species", family = truncated_poisson(),
      ranks = list(phy = 0L, tip = 0:1), criterion = "blocked_cv", folds = folds, ...
    ))
  }
  for (bad in c(0, -1, 1.5, Inf)) {
    expect_error(run(transform(d, y1 = replace(y1, 1L, bad))), "finite positive integer counts")
  }
  expect_error(run(folds = rep(1:2, 4L)), "every row of a unit group")
  expect_error(run(control = list(start_from = list())), "cannot use start_from")
  expect_error(run(control = gllvmTMBcontrol(loading_ridge = 1)), "requires unpenalized fits")
  with_predictor <- f
  with_predictor[[3L]] <- call("+", f[[3L]], quote(y2))
  expect_error(run(formula = with_predictor), "Zero-truncated Poisson blocked CV.*trait intercepts")

  all_one <- run()
  masked_ones <- run(transform(d, y1 = replace(y1, 1L, NA_integer_)))
  expect_equal(masked_ones$folds$n_held, rep(c(11L, 12L), 2L))
  expect_equal(masked_ones$folds$n_train, rep(c(12L, 11L), 2L))
  # One retained unit fails even when every trait has counts above one.
  one_unit <- run(transform(d[1:4, ], y1 = y2), folds = rep(1:2, each = 2L))
  for (failed in list(all_one, masked_ones, one_unit)) {
    expect_identical(failed$folds$fold, rep(1:2, 2L))
    expect_identical(failed$table$status, rep("incomplete", 2L))
    expect_true(all(is.na(failed$folds$log_score)))
    expect_true(all(grepl("at least two units and a count above one", failed$folds$message)))
    expect_false(failed$complete)
    expect_false(failed$provisional)
    expect_null(failed$winner)
    expect_null(failed$selected_fit)
  }
})

test_that("zero-truncated Poisson blocked density is stable at the zero-rate limit", {
  density <- function(y, eta, covariance) .lv_count_laplace(y, eta, covariance, truncated = TRUE)
  counts <- c(1, 2, 6)
  rates <- c(0.2, 1.2, 5)
  expect_equal(density(counts, log(rates), matrix(0, 3L, 3L)),
               sum(dpois(counts, rates, log = TRUE) - log(-expm1(-rates))), tolerance = 1e-12)
  expect_equal(density(1, log(1e-9), matrix(0)) / 1e-9, -0.5000000000416667,
               tolerance = 1e-14)
  expect_equal(density(c(1, 2), c(-800, -800), diag(2L) * 0.65),
               -800 - log(2) + 0.65 / 2, tolerance = 1e-12)
  covariance <- 0.65 * (0.25 * diag(3L) + 0.75 * 0.8^abs(outer(1:3, 1:3, "-")))
  eta <- log(c(1.8, 2.2, 1.3))
  training <- density(2, eta[1L], covariance[1L, 1L, drop = FALSE])
  # Independent conditional modes and Hessians in the normalized count likelihood.
  expect_equal(training, -1.43789644242234, tolerance = 1e-11)
  expect_equal(density(c(2, 1, 4), eta, covariance) - training, -4.27983182835632,
               tolerance = 1e-11)
  expect_equal(density(c(2, 5, 4), eta, covariance) - training, -5.27109524664747,
               tolerance = 1e-11)
  expect_error(density(0, 0, matrix(0)), "Invalid counts or means")
})

test_that("zero-truncated Poisson blocked CV uses native rates and checks the full refit", {
  skip_if_not_installed("tidyr")
  set.seed(8402L)
  n <- 24L
  labels <- paste0("u", seq_len(n))
  groups <- rep(seq_len(n), each = 2L)
  K <- 0.65^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta_by_group <- 0.5 * t(chol(K)) %*% matrix(rnorm(2L * n), n, 2L) +
    0.45 * matrix(rnorm(2L * n), n, 2L)
  rate <- exp(0.7 + eta_by_group[groups, ])
  counts <- qpois(exp(-rate) + runif(length(rate)) * (-expm1(-rate)), rate)
  d <- data.frame(species = factor(labels[groups], levels = labels), y1 = counts[, 1L], y2 = counts[, 2L])
  f <- traits(y2, y1) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data = d, response = "drop") {
    set.seed(805L)
    suppressMessages(select_lv(
      f, data, ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv",
      folds = rep(1:2, each = n), family = truncated_poisson(), unit = "species", cluster = "species",
      missing = miss_control(response = response),
      control = gllvmTMBcontrol(se = FALSE)
    ))
  }
  cv <- run()
  expect_true(cv$complete, info = paste(cv$folds$message, collapse = " | "))
  expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))
  expect_s3_class(cv$selected_fit, "gllvmTMB_multi")
  fit <- cv$selected_fit
  expect_equal(nobs(fit), length(counts))
  expect_equal(attr(logLik(fit), "df"), 6L)
  expect_true(all(fit$tmb_data$family_id_vec == 10L & fit$tmb_data$link_id_vec == 0L))
  expect_false(any(grepl("^log_phi_|^log_sigma_eps$", names(fit$opt$par))))

  masked <- transform(d, y1 = replace(y1, 1L, NA_integer_),
                      y2 = replace(y2, nrow(d), NA_integer_))
  measured <- !is.na(as.matrix(masked[c("y2", "y1")]))
  kept_scores <- lapply(c("drop", "include"), function(response) {
    selected <- run(masked, response)
    expect_true(selected$complete, info = paste(selected$folds$message, collapse = " | "))
    expect_equal(selected$folds$n_train, rep(47L, 2L))
    expect_equal(selected$folds$n_held, rep(47L, 2L))
    expect_equal(selected$folds$groups_train, rep(12L, 2L))
    expect_equal(selected$folds$groups_held, rep(12L, 2L))
    expect_true(all(is.finite(selected$folds$log_score) & selected$folds$log_score <= 0))
    masked_fit <- selected$selected_fit
    expect_equal(nobs(masked_fit), sum(measured))
    observed <- as.logical(masked_fit$tmb_data$is_y_observed)
    expect_equal(masked_fit$tmb_data$y[observed], as.vector(t(as.matrix(masked[c("y2", "y1")])))[as.vector(t(measured))])
    selected$folds$log_score
  })
  expect_equal(kept_scores[[1L]], kept_scores[[2L]], tolerance = 1e-7)

  check_rate <- .lv_poisson_rate_rank_diagnostic
  testthat::local_mocked_bindings(.lv_poisson_rate_rank_diagnostic = function(log_rates, observed,
                                                                           parameter_names, label) {
    if (length(observed) == length(counts)) log_rates[1L] <- -Inf
    check_rate(log_rates, observed, parameter_names, label)
  }, .package = "gllvmTMB")
  failed <- run()
  expect_identical(failed$folds, cv$folds)
  expect_identical(failed$selected_ranks, cv$selected_ranks)
  expect_null(failed$selected_fit)
  expect_match(failed$refit_message, "zero or nonfinite rate")
})

test_that("zero-truncated NB2 rank selection checks support, rate and size limits", {
  f <- traits(y1, y2) ~ latent(0 + trait | species, unique = TRUE)
  d <- data.frame(species = c("a", "a", "b"), y1 = c(1, 2, 3), y2 = c(1, NA, 2))
  run <- function(data = d, family = truncated_nbinom2(), criterion = "bic", ...) {
    select_lv(f, data, unit = "species", ranks = list(tip = 0L),
              family = family, criterion = criterion, ...)
  }
  expect_error(run(transform(d, y1 = c(0, 2, 3))), "finite positive integer counts")
  expect_error(run(transform(d, y1 = c(1.5, 2, 3))), "finite positive integer counts")
  expect_error(run(transform(d, y2 = c(1, NA, 1))), "zero-truncated NB2 trait.*zero-rate limit.*y2")
  expect_error(run(criterion = "blocked_cv"), "Zero-truncated NB2 blocked CV.*trait intercepts")
  expect_error(run(known_sigma_eps = 0.1), "Zero-truncated NB2 rank selection cannot use known_sigma_eps")
  wrong_link <- truncated_nbinom2()
  wrong_link$link <- "identity"
  expect_error(run(family = wrong_link), "zero-truncated NB2 log")
  expect_match(.lv_truncated_rank_rate_diagnostic(-1000, TRUE, "Zero-truncated NB2"), "zero or nonfinite rate")
  expect_null(.lv_truncated_rank_rate_diagnostic(-700, TRUE, "Zero-truncated NB2"))
  check <- function(size, fitted = log(size)) .lv_truncnb2_size_diagnostic(size, fitted, c("y1", "y2"))
  expect_null(check(c(1.01e-6, 9999)))
  expect_match(check(c(0.5, 2), log(0.5)), "one estimated size")
  expect_match(check(c(0.5, Inf), log(c(0.5, 2))), "finite positive size matching")
  expect_match(check(c(0.5, 3), log(c(0.5, 2))), "finite positive size matching")
  diagnostic <- check(c(1e-6, 1e4))
  expect_match(diagnostic, "heavy-tail diagnostic.*y1")
  expect_match(diagnostic, "zero-truncated Poisson-limit diagnostic.*y2")
})

test_that("zero-truncated NB2 rank selection verifies a signed conditional Hessian", {
  make_fit <- function(curvature = 1, outer_gradient = 0, inner_gradient = 0, relative_gradient = 0) {
    list(
      opt = list(par = 0), fit_health = list(max_gradient = outer_gradient,
                                            relative_gradient = relative_gradient),
      tmb_obj = list(env = list(
        last.par.best = c(0, 0), random = 2L,
        f = function(...) c(0, inner_gradient),
        spHess = function(...) Matrix::sparseMatrix(i = 1L, j = 1L, x = curvature, symmetric = TRUE)
      ))
    )
  }
  check <- .lv_truncnb2_laplace_diagnostic
  expect_null(check(make_fit()))
  expect_match(check(make_fit(outer_gradient = NA_real_)), "finite outer gradient")
  expect_match(check(make_fit(relative_gradient = NA_real_)), "finite outer gradient")
  expect_match(check(make_fit(outer_gradient = 0.01)), "outer gradient reached")
  expect_match(check(make_fit(inner_gradient = 0.01)), "conditional gradient reached")
  expect_match(check(make_fit(inner_gradient = NA_real_)), "conditional gradient is unavailable")
  expect_match(check(make_fit(curvature = NA_real_)), "conditional Hessian is unavailable")
  stale <- make_fit()
  stale$opt$par <- 1
  expect_match(check(stale), "conditional mode at the selected parameters")

  diagnostic <- check(make_fit(curvature = -1))
  expect_match(diagnostic, "conditional Hessian is not positive-definite")
  expect_warning(audit <- .lv_select_rank_grid(data.frame(tip = 0:1), function(ranks) {
    if (ranks$tip == 0L) {
      list(loglik = -5, npar = 3L, nobs = 6L, converged = TRUE, diagnostic = diagnostic)
    } else {
      list(loglik = -7, npar = 4L, nobs = 6L, converged = TRUE)
    }
  }, cells = 6L, sites = 3L, criterion = "bic", tie_atol = 0),
  class = "gllvmTMB_select_lv_provisional")
  expect_identical(audit$table$status, c("diagnostic_failure", "ok"))
  expect_lt(audit$table$bic[1L], audit$table$bic[2L])
  expect_identical(audit$selected_ranks, list(tip = 1L))
})

test_that("public zero-truncated NB2 scores audit observed cells and estimated sizes", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  means <- tcrossprod(rnorm(n), c(0.6, -0.45, 0.35))
  rate <- as.numeric(exp(1.7 + means[group, ]))
  size <- rep(c(0.5, 0.8, 1.2), each = length(group))
  counts <- matrix(qnbinom(runif(length(rate), min = dnbinom(0, size = size, mu = rate)),
                           size = size, mu = rate), ncol = 3L)
  colnames(counts) <- c("y1", "y2", "y3")
  d <- data.frame(species = factor(group), counts)
  d$y1[2L] <- d$y2[3L] <- NA_real_
  f <- traits(y1, y2, y3) ~ 1 + latent(0 + trait | species, unique = TRUE)
  run <- function(response) suppressMessages(select_lv(
    f, d, unit = "species", cluster = "species", ranks = list(tip = 0L), criterion = "bic",
    family = truncated_nbinom2(), missing = miss_control(response = response),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  dropped <- run("drop")
  included <- run("include")
  expect_true(dropped$complete, info = dropped$table$message)
  expect_true(included$complete, info = included$table$message)
  expect_equal(dropped$table$nobs, length(counts) - 2L)
  expect_equal(included$table$nobs, dropped$table$nobs)
  expect_equal(included$table$loglik, dropped$table$loglik, tolerance = 1e-6)
  expect_equal(included$table$npar, 9L)
  fit <- included$selected_fit
  expect_length(fit$report$phi_truncnb2, 3L)
  expect_equal(sum(names(fit$opt$par) == "log_phi_truncnb2"), 3L)
  rewrite <- suppressMessages(rewrite_traits_lhs(f, d, missing = miss_control(response = "include")))
  y <- rewrite$data_long$.y_wide_
  expected <- .lv_rank_cells(rewrite, !is.na(y), y)
  expected$family_id <- 11L
  expect_null(.lv_check_rank_cells(fit, expected))
  expect_null(.lv_truncnb2_laplace_diagnostic(fit))
  fit$tmb_data$family_id_vec[1L] <- 10L
  expect_error(.lv_check_rank_cells(fit, expected), "expected response family and link")
})

test_that("zero-truncated NB2 held density keeps signed curvature and the unit-count limit", {
  density <- .lv_truncnb2_laplace
  y <- c(3, 1, 6)
  eta <- c(0.6, 1.4, 1)
  size <- c(0.8, 0.12, 1.5)
  covariance <- 0.35 * 0.65^abs(outer(1:3, 1:3, "-"))
  training <- density(y[1L], eta[1L], covariance[1L, 1L, drop = FALSE], size[1L])
  expect_equal(training, -2.04442401071073, tolerance = 1e-11)
  expect_equal(density(y, eta, covariance, size) - training, -4.51320160936996,
               tolerance = 1e-11)
  rate <- 1e-10
  expect_equal(density(1, log(rate), matrix(0), 0.2) / rate, -3, tolerance = 1e-8)
  expect_equal(density(1, -800, matrix(0), 0.2), 0)
  expect_equal(density(2, -800, matrix(0), 0.2), -800 + log(3), tolerance = 1e-12)
  expect_error(density(0, 0, matrix(0), 0.2), "Invalid counts")
})

test_that("zero-truncated NB2 withholds selection for unsupported training folds", {
  labels <- letters[1:4]
  data <- data.frame(species = rep(labels, each = 2L), y1 = 1L, y2 = rep(1:2, 4L), y3 = 2L)
  kernel <- 0.5^abs(outer(1:4, 1:4, "-"))
  dimnames(kernel) <- list(labels, labels)
  formula <- traits(y2, y1, y3) ~ 1 +
    phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  result <- select_lv(formula, data, unit = "species", cluster = "species", family = truncated_nbinom2(),
                      ranks = list(phy = 0L, tip = 0:1), criterion = "blocked_cv",
                      folds = rep(1:2, each = 4L))
  expect_false(result$complete)
  expect_null(result$winner)
  expect_null(result$selected_fit)
  expect_equal(nrow(result$folds), 4L)
  expect_true(all(is.na(result$folds$log_score)))
  expect_true(all(grepl("zero-truncated NB2 training fold.*count above one", result$folds$message)))

  data$y1[2:4] <- NA_integer_
  observed <- suppressMessages(select_lv(
    formula, data, unit = "species", cluster = "species", family = truncated_nbinom2(),
    ranks = list(phy = 0L, tip = 0:1), criterion = "blocked_cv", folds = rep(1:2, each = 4L)
  ))
  expect_equal(observed$folds$n_train, rep(c(12L, 9L), 2L))
  expect_equal(observed$folds$n_held, rep(c(9L, 12L), 2L))
  expect_match(observed$folds$message, "count above one for every trait", all = TRUE)
  expect_false(observed$complete)
  expect_null(observed$winner)
})

test_that("NB1 rank selection checks response support and both dispersion boundaries", {
  skip_if_not_installed("tidyr")
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  d <- data.frame(species = c("a", "b", "b"), y1 = c(1, 2, 0), y2 = c(3, 4, 0))
  run <- function(data = d, criterion = "bic", family = nbinom1(), ...) {
    select_lv(f, data, unit = "species", ranks = list(tip = 0L), criterion = criterion,
              family = family, ...)
  }
  wrong_link <- nbinom1()
  wrong_link$link <- "identity"
  expect_error(run(family = wrong_link), "NB1 log")
  expect_error(run(criterion = "blocked_cv"), "NB1 blocked CV currently requires trait intercepts")
  expect_error(run(known_sigma_eps = 0.1), "NB1 rank selection cannot use known_sigma_eps")
  expect_error(run(transform(d, y1 = y1 + 0.5)), "finite nonnegative counts")
  expect_error(run(transform(d, y1 = c(-1, 2, 0))), "finite nonnegative counts")
  expect_error(run(transform(d, y2 = 0)), "Every NB1 trait must have positive total count")

  check <- function(phi, fitted = log(phi)) .lv_nb1_rank_diagnostic(phi, fitted, c("y1", "y2"))
  expect_null(check(c(1.01e-6, 9999)))
  expect_match(check(c(0.4, 2), log(0.4)), "one estimated dispersion")
  for (phi in list(c(0.4, 0), c(0.4, Inf), c(0.4, NA), c(0.4, 3))) {
    expect_match(check(phi, log(c(0.4, 2))), "finite positive dispersion matching")
  }
  diagnostic <- check(c(1e-6, 1e4))
  expect_match(diagnostic, "Poisson-limit diagnostic.*y1")
  expect_match(diagnostic, "heavy-tail diagnostic.*y2")
  expect_warning(audit <- .lv_select_rank_grid(data.frame(tip = 0:1), function(ranks) {
    if (ranks$tip == 0L) {
      list(loglik = -5, npar = 3L, nobs = 6L, converged = TRUE, diagnostic = diagnostic)
    } else {
      list(loglik = -7, npar = 4L, nobs = 6L, converged = TRUE)
    }
  }, cells = 6L, sites = 3L, criterion = "bic", tie_atol = 0),
  class = "gllvmTMB_select_lv_provisional")
  expect_identical(audit$table$status, c("diagnostic_failure", "ok"))
  expect_lt(audit$table$bic[1L], audit$table$bic[2L])
  expect_identical(audit$selected_ranks, list(tip = 1L))
  expect_true(audit$provisional)
})

test_that("public NB1 rank scores audit the response mask, family, and fitted dispersions", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  eta <- tcrossprod(rnorm(n), c(0.6, -0.45, 0.35))
  mu <- exp(1.7 + eta[group, ])
  phi <- rep(c(0.9, 1.5, 1.8), each = length(group))
  counts <- matrix(rnbinom(length(mu), size = mu / phi, mu = mu), ncol = 3L)
  colnames(counts) <- c("y1", "y2", "y3")
  d <- data.frame(species = factor(group), counts)
  d$y1[2L] <- d$y2[3L] <- NA_real_
  f <- traits(y1, y2, y3) ~ 1 + latent(0 + trait | species, unique = TRUE)
  run <- function(response) suppressMessages(select_lv(
    f, d, unit = "species", cluster = "species", ranks = list(tip = 0L), criterion = "bic",
    family = nbinom1(), missing = miss_control(response = response),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  dropped <- run("drop")
  included <- run("include")
  expect_true(dropped$complete, info = dropped$table$message)
  expect_true(included$complete, info = included$table$message)
  expect_equal(dropped$table$nobs, length(counts) - 2L)
  expect_equal(included$table$nobs, dropped$table$nobs)
  expect_equal(included$table$loglik, dropped$table$loglik, tolerance = 1e-6)
  expect_equal(included$table$npar, 9L)
  fit <- included$selected_fit
  expect_length(fit$report$phi_nbinom1, 3L)
  expect_true(all(is.finite(fit$report$phi_nbinom1) & fit$report$phi_nbinom1 > 0))
  expect_equal(sum(names(fit$opt$par) == "log_phi_nbinom1"), 3L)
  rewrite <- suppressMessages(rewrite_traits_lhs(f, d, missing = miss_control(response = "include")))
  y <- rewrite$data_long$.y_wide_
  expected <- .lv_rank_cells(rewrite, !is.na(y), y)
  expected$family_id <- 15L
  expect_null(.lv_check_rank_cells(fit, expected))
  fit$tmb_data$family_id_vec[1L] <- 5L
  expect_error(.lv_check_rank_cells(fit, expected), "expected response family and link")
})

test_that("NB1 Laplace prediction uses signed conditional curvature", {
  y <- c(0L, 3L, 12L)
  eta <- log(c(0.8, 0.24, 4))
  dispersion <- c(0.7, 2, 1.8)
  covariance <- 0.25 * 0.7 ^ abs(outer(1:3, 1:3, "-"))
  training <- .lv_nb1_laplace(y[1L], eta[1L], covariance[1L, 1L, drop = FALSE], dispersion[1L])
  full <- .lv_nb1_laplace(y, eta, covariance, dispersion)
  # The independent observed-Hessian calculation has a negative cell weight.
  # Zeroing that weight at the same mode changes the result by 0.00049.
  expect_equal(training, -0.62861651222419, tolerance = 1e-10)
  expect_equal(full - training, -8.33007556228280, tolerance = 1e-10)
  expect_gt(full - (-8.95918693041811), 0.0004)
  expect_equal(.lv_nb1_laplace(y, eta, matrix(0, 3L, 3L), dispersion),
               sum(dnbinom(y, size = exp(eta) / dispersion, prob = 1 / (1 + dispersion), log = TRUE)))
  # The initial Hessian is indefinite. A scalar root of the score gives
  # the mode at eta = 2.31626660309 with a positive conditional Hessian.
  expect_equal(.lv_nb1_laplace(9L, log(0.15), matrix(30), 3.5),
               -5.246185517059686, tolerance = 1e-10)
  expect_error(.lv_nb1_laplace(y, eta, covariance, c(0, 1, 1)), "finite positive dispersion")
  expect_error(.lv_nb1_laplace(y, eta, -covariance, dispersion), "positive semidefinite")
  expect_error(.lv_joint_laplace(0, matrix(2), "NB1", function(eta) {
    list(loglik = eta^2 / 2, score = eta, curvature = -1)
  }, signed_curvature = TRUE), "conditional Hessian.*not positive definite")
})

test_that("NB1 blocked CV refuses split units and retains unsupported training folds", {
  skip_if_not_installed("tidyr")
  units <- letters[1:4]
  K <- 0.65 ^ abs(outer(1:4, 1:4, "-"))
  dimnames(K) <- list(units, units)
  f <- traits(y1, y2, y3) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- rep(1:2, each = 4L)
  d <- data.frame(species = rep(units, each = 2L), y1 = 2L * (folds == 1L),
                  y2 = 3L * (folds == 2L), y3 = 4L)
  run <- function(data = d, labels = folds) suppressMessages(select_lv(
    f, data, ranks = list(phy = 0:1, tip = 1L), criterion = "blocked_cv", folds = labels,
    family = nbinom1(), unit = "species", cluster = "species"
  ))
  expect_error(run(labels = NULL), "one nonmissing fold label per data row")
  expect_error(run(labels = replace(folds, 1L, 2L)), "every row of a unit group")
  masked <- run(transform(d, y1 = replace(y1, 1L, NA_integer_)))
  expect_equal(masked$folds$n_train, rep(c(12L, 11L), 2L))
  expect_equal(masked$folds$n_held, rep(c(11L, 12L), 2L))
  expect_true(all(grepl("positive count for every trait", masked$folds$message, fixed = TRUE)))
  expect_null(masked$selected_fit)
  expect_error(run(transform(d, y1 = I(cbind(y1, y1)))), "finite nonnegative counts")
  failed <- run()
  expect_equal(nrow(failed$folds), 4L)
  expect_true(all(is.na(failed$folds$log_score)))
  expect_true(all(grepl("positive count for every trait", failed$folds$message, fixed = TRUE)))
  expect_identical(failed$table$status, rep("incomplete", 2L))
  expect_false(failed$complete)
  expect_null(failed$winner)
  expect_null(failed$selected_fit)
  too_few_units <- run(transform(d[1:4, ], y1 = 2L, y2 = 3L), rep(1:2, each = 2L))
  expect_true(all(grepl("requires at least two units", too_few_units$folds$message, fixed = TRUE)))
})

test_that("NB2 rank selection checks support and reports the Poisson limit", {
  skip_if_not_installed("tidyr")
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  d <- data.frame(species = c("a", "b", "b"), y1 = c(1, 2, 0), y2 = c(3, 4, 0))
  run <- function(d, criterion = "bic", ...) {
    .lv_select_structured(f, d, list(tip = 0L), criterion, "species", family = nbinom2(), ...)
  }
  expect_error(run(d, "blocked_cv"), "NB2 blocked CV currently requires trait intercepts")
  expect_error(run(d, known_sigma_eps = 0.1), "cannot use known_sigma_eps")
  expect_error(run(transform(d, y1 = y1 + 0.5)), "finite nonnegative counts")
  expect_error(run(transform(d, y2 = 0)), "positive total count")
  expect_null(.lv_nb2_rank_diagnostic(c(1, 2), c("y1", "y2")))
  expect_match(.lv_nb2_rank_diagnostic(c(1, 1e4), c("y1", "y2")), "Poisson-limit.*y2")
  expect_match(.lv_nb2_rank_diagnostic(c(1, Inf), c("y1", "y2")), "finite positive size")
})

test_that("NB2 Laplace prediction uses observed curvature and joint held counts", {
  y <- c(3L, 0L, 5L)
  mean <- log(c(2.7, 1.9, 3.1))
  size <- c(1.8, 2.2, 1.4)
  covariance <- 0.42 * 0.8 ^ abs(outer(1:3, 1:3, "-"))
  log_density <- function(i) .lv_count_laplace(y[i], mean[i], covariance[i, i, drop = FALSE], size[i])
  train <- log_density(1L)
  joint <- log_density(1:3) - train
  marginal_sum <- log_density(1:2) + log_density(c(1L, 3L)) - 2 * train
  expect_equal(train, -2.2152784919883328, tolerance = 1e-10)
  expect_equal(joint, -4.2692626712396660, tolerance = 1e-10)
  expect_equal(marginal_sum, -4.1530641429099822, tolerance = 1e-10)
  expect_gt(abs(joint - marginal_sum), 0.1)
  expect_gt(abs(joint - (-4.2605538817112301)), 0.008)
  expect_equal(.lv_count_laplace(y, mean, matrix(0, 3L, 3L), size),
               sum(dnbinom(y, size = size, mu = exp(mean), log = TRUE)))
  expect_error(.lv_count_laplace(y, mean, covariance, c(0, 1, 1)), "finite positive size for every cell")
  expect_error(.lv_count_laplace(y, mean, -covariance, size), "positive semidefinite")

  trait_names <- c("y1", "y2")
  expect_null(.lv_nb2_blocked_size_diagnostic(c(1, 2), log(c(1, 2)), trait_names))
  expect_match(.lv_nb2_blocked_size_diagnostic(c(1, 2), 0, trait_names), "one estimated size per trait")
  expect_match(.lv_nb2_blocked_size_diagnostic(c(1, 2), log(c(1, 3)), trait_names), "matching the fitted value")
  expect_match(.lv_nb2_blocked_size_diagnostic(c(1, 1e-6), log(c(1, 1e-6)), trait_names), "heavy-tail boundary.*y2")
  expect_match(.lv_nb2_blocked_size_diagnostic(c(1, 1e4), log(c(1, 1e4)), trait_names), "Poisson-limit.*y2")
})

test_that("NB2 blocked CV uses only training data and holds out whole replicated groups", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 20L
  groups <- rep(seq_len(n), each = 2L)
  labels <- paste0("u", seq_len(n))
  K <- 0.65 ^ abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(n)), c(0.6, -0.45, 0.35)) +
    tcrossprod(rnorm(n), c(0.3, 0.4, -0.5))
  rates <- exp(1.5 + eta[groups, ])
  counts <- matrix(rnbinom(length(rates), size = rep(c(0.8, 0.6, 1.4), each = length(groups)),
                           mu = rates), ncol = 3L)
  colnames(counts) <- c("y1", "y2", "y3")
  d <- data.frame(species = factor(labels[groups], levels = labels), counts)
  f <- traits(y1, y2, y3) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- ifelse(groups <= 10L, 1L, 2L)
  run <- function(data = d, fold_labels = folds, ranks = list(phy = 0L, tip = 1L)) {
    set.seed(18101)
    suppressMessages(select_lv(f, data, unit = "species", cluster = "species", ranks = ranks,
                               criterion = "blocked_cv", folds = fold_labels, family = nbinom2(),
                               control = gllvmTMBcontrol(se = FALSE)))
  }
  expect_error(run(fold_labels = replace(folds, 1L, folds[1L] + 1L)), "every row of a unit group")

  training_fits <- list()
  native_score <- .lv_count_blocked_log_score
  testthat::local_mocked_bindings(.lv_count_blocked_log_score = function(result, responses, training,
                                                                      groups, kernel, label) {
    if (all(!training[folds == 1L])) {
      training_fits[[length(training_fits) + 1L]] <<- list(nobs = result$nobs, loglik = result$loglik,
                                                         coefficients = result$fit$opt$par)
    }
    native_score(result, responses, training, groups, kernel, label)
  }, .package = "gllvmTMB")

  result <- run()
  expect_true(result$complete, info = paste(result$folds$message, collapse = "; "))
  expect_true(all(is.finite(result$folds$log_score)))
  expect_equal(result$table$blocked_cv, -sum(result$folds$log_score))
  expect_identical(result$selected_ranks, list(phy = 0L, tip = 1L))
  expect_s3_class(result$selected_fit, "gllvmTMB_multi")

  altered <- run(transform(d, y1 = y1 + ifelse(folds == 1L, 2L, 0L)))
  expect_equal(training_fits[[1L]]$nobs, 60L)
  expect_identical(training_fits[[1L]], training_fits[[2L]])
  expect_gt(abs(result$folds$log_score[1L] - altered$folds$log_score[1L]), 0.01)

  masked <- transform(d, y1 = replace(y1, 1L, NA_integer_), y2 = replace(y2, 21L, NA_integer_))
  observed <- run(masked)
  changed <- masked
  changed$y1[2L] <- changed$y1[2L] + 2L
  altered_masked <- run(changed)
  expect_true(observed$complete, info = paste(observed$folds$message, collapse = "; "))
  expect_true(all(is.finite(observed$folds$log_score)))
  expect_equal(observed$folds$n_train, c(59L, 59L))
  expect_equal(observed$folds$n_held, c(59L, 59L))
  expect_equal(observed$folds$groups_held, c(10L, 10L))
  expect_equal(nobs(observed$selected_fit), 118L)
  expect_identical(training_fits[[3L]], training_fits[[4L]])
  expect_gt(abs(observed$folds$log_score[1L] - altered_masked$folds$log_score[1L]), 0.01)

  no_held <- masked
  no_held[folds == 1L, c("y1", "y2", "y3")] <- NA_integer_
  absent <- run(no_held)
  expect_equal(absent$folds$n_held, c(0L, 59L))
  expect_match(absent$folds$message[1L], "hold out observed responses")
  expect_null(absent$selected_fit)

  zero_train <- transform(d, y1 = as.integer(folds == 1L), y2 = as.integer(folds == 2L))
  failed <- run(zero_train, ranks = list(phy = 0:1, tip = 1L))
  expect_equal(nrow(failed$folds), 4L)
  expect_true(all(grepl("positive count for every trait", failed$folds$message, fixed = TRUE)))
  expect_identical(failed$table$status, rep("incomplete", 2L))
  expect_false(failed$complete)
  expect_null(failed$winner)
  expect_null(failed$selected_fit)
})

test_that("Gamma rank selection checks responses and shape boundaries", {
  skip_if_not_installed("tidyr")
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  d <- data.frame(species = c("a", "b", "b"), y1 = c(1.5, 2, NA), y2 = c(3, 4, 1))
  run <- function(data, criterion = "bic", family = stats::Gamma(link = "log"), ...) {
    select_lv(f, data, unit = "species", ranks = list(tip = 3L), criterion = criterion,
              family = family, ...)
  }
  for (bad in c(0, -1, Inf, -Inf)) {
    expect_error(run(transform(d, y2 = c(3, 4, bad))), "finite and strictly positive")
  }
  expect_error(run(d, family = stats::Gamma(link = "identity")), "Gamma log")
  expect_error(run(d, known_sigma_eps = 0.1), "Gamma rank selection cannot use known_sigma_eps")
  expect_error(run(d), "Invalid candidate rank vector")

  expect_null(.lv_gamma_rank_diagnostic(c(y1 = 3, y2 = 5), c("y1", "y2")))
  expect_match(.lv_gamma_rank_diagnostic(c(y1 = 1e-6, y2 = 5), c("y1", "y2")), "boundary.*y1")
  expect_match(.lv_gamma_rank_diagnostic(c(y1 = 3, y2 = 1e5), c("y1", "y2")), "boundary.*y2")
  expect_match(.lv_gamma_rank_diagnostic(c(y1 = 3, y2 = Inf), c("y1", "y2")), "finite positive shape")
  expect_match(.lv_gamma_rank_diagnostic(c(y1 = 3, other = 5), c("y1", "y2")), "for every trait")
})

test_that("Gamma blocked CV validates data, geometry, and fold accounting", {
  skip_if_not_installed("tidyr")
  groups <- c("a", "a", "b", "b")
  d <- data.frame(species = groups, y1 = c(1.5, 2, 5, 2.8), y2 = c(3, 4, 1, 3.2),
                  y3 = c(1.7, 3.1, 1.6, 4.2), x = 1:4)
  K <- matrix(c(1, 0.6, 0.6, 1), 2L, dimnames = list(c("a", "b"), c("a", "b")))
  f <- traits(y2, y1, y3) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data = d, folds = c(1L, 1L, 2L, 2L), formula = f, ...) {
    select_lv(formula, data, ranks = list(phy = 0:1, tip = 0L),
              criterion = "blocked_cv", folds = folds, family = stats::Gamma(link = "log"),
              unit = "species", cluster = "species", ...)
  }
  expect_error(run(folds = c(1L, 2L, 2L, 2L)), "every row of a unit group")
  expect_error(run(folds = c(1L, 1L)), "one nonmissing fold label per data row")
  for (handling in c("drop", "include")) {
    observed <- run(transform(d, y1 = replace(y1, 1L, NA_real_)),
                    missing = miss_control(response = handling))
    expect_equal(observed$folds$n_train, rep(c(6L, 5L), 2L))
    expect_equal(observed$folds$n_held, rep(c(5L, 6L), 2L))
    expect_match(observed$folds$message, "Gamma training fold requires at least two units", all = TRUE)
    expect_null(observed$selected_fit)
  }
  for (bad in c(0, -1, Inf, -Inf)) {
    expect_error(run(transform(d, y2 = replace(y2, 1L, bad))), "finite and strictly positive")
  }
  with_predictor <- f
  with_predictor[[3L]] <- call("+", f[[3L]], quote(x))
  expect_error(run(formula = with_predictor), "Gamma blocked CV.*trait intercepts")
  expect_error(run(control = gllvmTMBcontrol(loading_ridge = 1)), "requires unpenalized fits")
  expect_error(run(control = list(start_from = list())), "cannot use start_from")

  failed <- run()
  expect_identical(failed$folds$fold, rep(1:2, 2L))
  expect_identical(failed$table$status, rep("incomplete", 2L))
  expect_true(all(is.na(failed$folds$log_score)))
  expect_true(all(grepl("Gamma training fold requires at least two units", failed$folds$message)))
  expect_false(failed$complete)
  expect_false(failed$provisional)
  expect_null(failed$winner)
  expect_null(failed$selected_ranks)
  expect_null(failed$selected_fit)

  informative <- K
  K[] <- diag(nrow(K))
  run_ic <- function(formula = f, data = d, ...) {
    expect_warning(
      result <- select_lv(formula, data, ranks = list(phy = 1L, tip = 1L), criterion = "bic",
                          family = stats::Gamma(link = "log"), unit = "species", ...),
      class = "gllvmTMB_select_lv_none_compared"
    )
    result
  }
  alias_message <- "Gamma rank comparison needs distinct phylogenetic and ordinary kernels"
  expect_match(run_ic(cluster = "species")$table$message, alias_message)
  expect_match(run_ic()$table$message, alias_message)
  expect_match(run_ic(cluster = NULL)$table$message, alias_message)
  expect_match(run_ic(species = "species")$table$message, alias_message)
  expect_match(run_ic(with_predictor, cluster = "species")$table$message, alias_message)
  masked <- transform(d, y1 = replace(y1, 1L, NA_real_))
  expect_match(run_ic(data = masked)$table$message, alias_message)
  bare <- traits(y2, y1, y3) ~ 1 + phylo_latent(species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  matrix_alias <- traits(y2, y1, y3) ~ 1 + phylo_latent(0 + trait | species, A = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  explicit_rho <- traits(y2, y1, y3) ~ 1 + phylo_latent(0 + trait | species, vcv = K, rho = 1, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  for (equivalent in list(bare, matrix_alias, explicit_rho)) {
    expect_match(run_ic(equivalent)$table$message, alias_message)
    expect_match(run_ic(equivalent, data = masked)$table$message, alias_message)
  }

  K <- informative
  attenuated <- traits(y2, y1, y3) ~ 1 + phylo_latent(0 + trait | species, A = K, rho = 0, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  expect_match(run_ic(attenuated)$table$message, alias_message)
  before_fit <- gllvmTMB
  body(before_fit) <- quote(stop("Reached the optimizer"))
  local_mocked_bindings(gllvmTMB = before_fit, .package = "gllvmTMB")
  expect_match(run_ic(with_predictor)$table$message, "Reached the optimizer")
  expect_match(run_ic(matrix_alias)$table$message, "Reached the optimizer")
})

test_that("Gamma blocked CV checks the reported shape against the per-trait fit", {
  traits <- c("y2", "y1")
  shapes <- stats::setNames(c(3, 5), traits)
  check <- .lv_gamma_blocked_shape_diagnostic
  expect_null(check(shapes, log(shapes), traits))
  expect_match(check(shapes, log(3), traits), "one estimated shape per trait")
  expect_match(check(shapes, c(log(3), Inf), traits), "one estimated shape per trait")
  expect_match(check(shapes, log(c(3, 6)), traits), "matching the fitted value")
  expect_match(check(rev(shapes), log(rev(shapes)), traits), "shape for every trait")
  expect_match(check(replace(shapes, 1L, Inf), log(shapes), traits), "finite positive shape")
  for (boundary in c(1e-6, 1e5)) {
    at_boundary <- replace(shapes, 1L, boundary)
    expect_match(check(at_boundary, log(at_boundary), traits), "boundary.*y2")
  }
})

test_that("Gamma held score uses observed curvature and a separate full mode", {
  responses <- c(1.1, 2.6, 0.7)
  eta <- c(-0.25, 0.25, -0.1)
  shapes <- c(2.5, 4, 7)
  K <- 0.65 * 0.8^abs(outer(1:3, 1:3, "-"))
  train <- 1L
  zero <- matrix(0, 3L, 3L)
  expect_equal(.lv_gamma_laplace(responses, eta, zero, shapes),
               sum(dgamma(responses, shapes, scale = exp(eta) / shapes, log = TRUE)))
  training <- .lv_gamma_laplace(responses[train], eta[train], K[train, train, drop = FALSE],
                                shapes[train])
  # Reference values use a Cholesky factor of the group covariance and stats::dgamma().
  expect_equal(training, -1.16956114679355, tolerance = 1e-10)
  expect_equal(.lv_gamma_laplace(responses, eta, K, shapes) - training,
               -2.55451598015139, tolerance = 1e-10)
  held_changed <- replace(responses, 2L, 4.9)
  expect_equal(.lv_gamma_laplace(held_changed, eta, K, shapes) - training,
               -4.69121624019655, tolerance = 1e-10)
  expect_error(.lv_gamma_laplace(responses, eta, K, shapes[-1L]), "shape for every cell")
})

test_that("Gamma blocked CV fits native shapes and checks the full-data refit", {
  skip_if_not_installed("tidyr")
  set.seed(6651)
  n <- 24L
  groups <- rep(seq_len(n), each = 3L)
  labels <- paste0("u", seq_len(n))
  K <- 0.7^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta_by_group <- 0.7 * t(chol(K)) %*% matrix(rnorm(2L * n), n, 2L) +
    0.5 * matrix(rnorm(2L * n), n, 2L)
  d <- data.frame(species = factor(labels[groups], levels = labels),
                  y1 = rgamma(length(groups), 5, scale = exp(0.1 + eta_by_group[groups, 1L]) / 5),
                  y2 = rgamma(length(groups), 9, scale = exp(0.4 + eta_by_group[groups, 2L]) / 9))
  f <- traits(y2, y1) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- rep(1:2, each = length(groups) / 2L)
  run <- function(data = d) {
    set.seed(805L)
    suppressMessages(select_lv(
      f, data, ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv",
      folds = folds, family = stats::Gamma(link = "log"),
      unit = "species", cluster = "species", control = gllvmTMBcontrol(se = FALSE)
    ))
  }
  cv <- run()
  expect_true(cv$complete, info = paste(cv$folds$message, collapse = " | "))
  expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))
  expect_s3_class(cv$selected_fit, "gllvmTMB_multi")
  fit <- cv$selected_fit
  shapes <- .gllvmTMB_gamma_shapes(fit)
  expected_traits <- c("y2", "y1")
  expect_identical(names(shapes), expected_traits)
  expect_equal(unname(shapes), unname(exp(fit$opt$par[names(fit$opt$par) == "log_phi_gamma"])))
  expect_equal(nobs(fit), 2L * nrow(d))

  masked <- transform(d, y1 = replace(y1, 1L, NA_real_), y2 = replace(y2, nrow(d), NA_real_))
  observed <- run(masked)
  expect_true(observed$complete, info = paste(observed$folds$message, collapse = " | "))
  expect_equal(observed$folds$n_train, c(71L, 71L))
  expect_equal(observed$folds$n_held, c(71L, 71L))
  expect_equal(observed$folds$groups_train, c(12L, 12L))
  expect_equal(nobs(observed$selected_fit), 142L)

  masked[folds == 1L, c("y1", "y2")] <- NA_real_
  empty <- run(masked)
  expect_equal(empty$folds$n_held, c(0L, 71L))
  expect_match(empty$folds$message, "hold out observed responses", all = TRUE)
  expect_null(empty$selected_fit)

  report_shapes <- .gllvmTMB_gamma_shapes
  testthat::local_mocked_bindings(
    .gllvmTMB_gamma_shapes = function(fit) {
      shapes <- report_shapes(fit)
      if (nobs(fit) == 2L * nrow(d)) shapes[1L] <- Inf
      shapes
    }, .package = "gllvmTMB"
  )
  refit_failed <- run()
  expect_true(refit_failed$complete)
  expect_identical(refit_failed$folds, cv$folds)
  expect_identical(refit_failed$selected_ranks, cv$selected_ranks)
  expect_null(refit_failed$selected_fit)
  expect_match(refit_failed$refit_message, "finite positive shape")
})

test_that("Beta blocked CV checks measured interior responses and whole-unit folds", {
  skip_if_not_installed("tidyr")
  groups <- c("a", "a", "b", "b")
  d <- data.frame(species = groups, y1 = c(0.15, 0.22, 0.5, 0.28),
                  y2 = c(0.3, 0.4, 0.1, 0.32), y3 = c(0.17, 0.31, 0.16, 0.42), x = 1:4)
  K <- matrix(c(1, 0.6, 0.6, 1), 2L, dimnames = list(c("a", "b"), c("a", "b")))
  f <- traits(y2, y1, y3) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data = d, fold = c(1L, 1L, 2L, 2L), formula = f, family = Beta()) {
    select_lv(formula, data, ranks = list(phy = 0:1, tip = 0L),
              criterion = "blocked_cv", folds = fold, family = family,
              unit = "species", cluster = "species")
  }
  expect_error(run(fold = c(1L, 2L, 2L, 2L)), "every row of a unit group")
  expect_error(run(fold = 1:2), "one nonmissing fold label per data row")
  masked <- run(transform(d, y1 = replace(y1, 1L, NA_real_)))
  expect_equal(masked$folds$n_train, rep(c(6L, 5L), 2L))
  expect_equal(masked$folds$n_held, rep(c(5L, 6L), 2L))
  expect_equal(masked$folds$groups_train, rep(1L, 4L))
  expect_true(all(grepl("requires at least two units", masked$folds$message)))
  expect_null(masked$winner)
  for (bad in c(0, 1, -1, Inf)) {
    expect_error(run(transform(d, y2 = replace(y2, 1L, bad))), "strictly between zero and one")
  }
  for (bad in c(1e-13, 1 - 1e-13)) {
    expect_error(run(transform(d, y1 = replace(y1, 1L, NA_real_),
                               y2 = replace(y2, 1L, bad))), "inclusive")
  }
  expect_error(run(transform(d, y2 = I(matrix(y2)))), "Beta responses")
  with_predictor <- f
  with_predictor[[3L]] <- call("+", f[[3L]], quote(x))
  expect_error(run(formula = with_predictor), "Beta blocked CV.*trait intercepts")
  invalid_link <- Beta()
  invalid_link$link <- "probit"
  expect_error(run(family = invalid_link), "Beta logit")

  result <- run(transform(d, y2 = c(1e-12, 1 - 1e-12, 0.1, 0.32)))
  expect_identical(result$folds$fold, rep(1:2, 2L))
  expect_identical(result$table$status, rep("incomplete", 2L))
  expect_identical(result$folds$log_score, rep(NA_real_, 4L))
  expect_identical(result$folds$message, rep("Each Beta training fold requires at least two units.", 4L))
  expect_false(result$complete)
  expect_null(result$winner)
  expect_null(result$selected_ranks)
  expect_null(result$selected_fit)

  K[] <- diag(nrow(K))
  expect_warning(
    aliased <- select_lv(with_predictor, transform(d, y1 = replace(y1, 1L, NA_real_)),
                         ranks = list(phy = 0L, tip = 0L), criterion = "bic",
                         family = Beta(), unit = "species"),
    class = "gllvmTMB_select_lv_none_compared"
  )
  expect_match(aliased$table$message, "distinct phylogenetic and ordinary kernels")
  expect_null(aliased$selected_fit)
})

test_that("Beta joint Laplace scoring keeps signed observed curvature", {
  y <- c(0.58, 0.95, 0.35)
  eta <- c(-0.15, -3, 0.5)
  precision <- c(5, 5, 9)
  covariance <- 0.25 * 0.7^abs(outer(1:3, 1:3, "-"))
  expect_equal(.lv_beta_laplace(y, eta, matrix(0, 3L, 3L), precision),
               sum(dbeta(y, precision * plogis(eta), precision * plogis(-eta), log = TRUE)))
  train <- .lv_beta_laplace(y[1L], eta[1L], covariance[1L, 1L, drop = FALSE], precision[1L])
  # Independent fixed-point references have a negative weight at the joint mode.
  expect_equal(train, 0.287439183393076, tolerance = 1e-9)
  expect_equal(.lv_beta_laplace(y, eta, covariance, precision) - train,
               -12.3922789384326, tolerance = 1e-9)
  expect_error(.lv_beta_laplace(y, eta, covariance, precision[-1L]), "precision for every cell")

  # Four independent held cells add their exact log densities. The joint
  # mode keeps the negative weight from the correlated three-cell block.
  observed <- data.frame(t1 = c(y[1L], NA), t2 = c(NA, y[2L]), t3 = c(NA, y[3L]),
                         t4 = c(NA, 0.5), t5 = c(NA, 0.5), t6 = c(NA, 0.5), t7 = c(NA, 0.5))
  joint_covariance <- matrix(0, 7L, 7L)
  joint_covariance[1:3, 1:3] <- covariance
  testthat::local_mocked_bindings(
    .lv_blocked_group_geometry = function(fit, group, trait, trait_names, kernel) {
      expect_identical(group, c("a", rep("b", 6L)))
      expect_identical(trait, 1:7)
      list(mean = c(eta, rep(0, 4L)), covariance = joint_covariance)
    }, .package = "gllvmTMB"
  )
  fit <- list(tmb_data = list(is_y_observed = 1L, species_id = 0L),
              traits_meta = list(source_row = 1L), species_col = "group", trait_col = "trait",
              data = data.frame(group = factor("a"), trait = factor("t1", levels = names(observed))),
              report = list(phi_beta = c(precision, rep(1600, 4L))))
  held <- .lv_beta_blocked_log_score(list(fit = fit, loglik = train, nobs = 1L),
                                     observed, c(TRUE, FALSE), c("a", "b"), NULL)
  expect_equal(held, -12.3922789384326 + 4 * dbeta(0.5, 800, 800, log = TRUE),
               tolerance = 1e-9)
  expect_gt(held, 0)
})

test_that("Beta blocked CV fits native trait precisions and refits the chosen ranks", {
  skip_if_not_installed("tidyr")
  set.seed(6651L)
  n <- 24L
  groups <- rep(seq_len(n), each = 3L)
  labels <- paste0("u", seq_len(n))
  K <- 0.7^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- 0.7 * t(chol(K)) %*% matrix(rnorm(2L * n), n, 2L) +
    0.5 * matrix(rnorm(2L * n), n, 2L)
  mu <- plogis(eta[groups, ] + rep(c(0.1, -0.4), each = length(groups)))
  d <- data.frame(species = factor(labels[groups], levels = labels),
                  y1 = rbeta(length(groups), 9 * mu[, 1L], 9 * (1 - mu[, 1L])),
                  y2 = rbeta(length(groups), 14 * mu[, 2L], 14 * (1 - mu[, 2L])))
  f <- traits(y2, y1) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- rep(1:2, each = length(groups) / 2L)
  run <- function(data, ...) {
    suppressMessages(select_lv(
      f, data, ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv",
      folds = folds, family = Beta(), unit = "species", cluster = "species",
      control = gllvmTMBcontrol(se = FALSE), ...
    ))
  }
  result <- run(d)
  expect_identical(result$folds$message, rep(NA_character_, 2L))
  expect_true(result$complete)
  expect_equal(result$table$blocked_cv, -sum(result$folds$log_score))
  fit <- result$selected_fit
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_identical(levels(fit$data[[fit$trait_col]]), c("y2", "y1"))
  expect_equal(nobs(fit), 2L * nrow(d))
  expect_identical(fit$tmb_data$family_id_vec, rep(7L, nobs(fit)))
  expect_identical(fit$tmb_data$link_id_vec, rep(0L, nobs(fit)))
  fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_beta"]
  expect_length(fitted_log, 2L)
  expect_equal(fit$report$phi_beta, unname(exp(fitted_log)))

  masked <- transform(d, y1 = replace(y1, 1L, NA_real_),
                      y2 = replace(y2, nrow(d), NA_real_))
  for (missing in c("drop", "include")) {
    observed <- run(masked, missing = miss_control(response = missing))
    expect_true(observed$complete, info = paste(observed$folds$message, collapse = " | "))
    expect_equal(observed$folds$n_train, c(71L, 71L))
    expect_equal(observed$folds$n_held, c(71L, 71L))
    expect_equal(observed$folds$groups_train, c(12L, 12L))
    expect_equal(observed$folds$groups_held, c(12L, 12L))
    expect_true(all(observed$folds$log_score > 0))
    expect_equal(nobs(observed$selected_fit), 142L)
  }
  masked[folds == 1L, c("y1", "y2")] <- NA_real_
  empty <- run(masked)
  expect_equal(empty$folds$n_held, c(0L, 71L))
  expect_true(all(is.na(empty$folds$log_score)))
  expect_match(empty$folds$message[1L], "hold out observed responses")
  expect_null(empty$selected_fit)
})

test_that("Beta rank selection checks the response range and precision floor", {
  skip_if_not_installed("tidyr")
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  d <- data.frame(species = c("a", "b", "b"), y1 = c(0.15, 0.2, NA), y2 = c(0.3, 0.4, 0.1))
  run <- function(data, criterion = "bic", family = Beta(), ...) {
    select_lv(f, data, unit = "species", ranks = list(tip = 3L), criterion = criterion,
              family = family, ...)
  }
  for (bad in c(0, 1, -0.1, 1.1, Inf, -Inf)) {
    expect_error(run(transform(d, y2 = c(0.3, 0.4, bad))), "finite and strictly between zero and one")
  }
  expect_error(run(transform(d, y2 = as.character(y2))), "finite and strictly between zero and one")
  expect_error(run(d, family = Beta(link = "probit")), "Beta logit")
  expect_error(run(d, known_sigma_eps = 0.1), "Beta rank selection cannot use known_sigma_eps")
  expect_error(run(d), "Invalid candidate rank vector")
  lower_case <- Beta()
  lower_case$family <- "beta"
  expect_error(run(d, family = lower_case), "Invalid candidate rank vector")

  expect_null(.lv_beta_rank_diagnostic(c(2e-6, 1e9), c("y1", "y2")))
  expect_match(.lv_beta_rank_diagnostic(c(1e-6, 5), c("y1", "y2")), "boundary.*y1")
  expect_match(.lv_beta_rank_diagnostic(c(3, Inf), c("y1", "y2")), "finite positive precision")
  expect_match(.lv_beta_rank_diagnostic(c(3, 0), c("y1", "y2")), "finite positive precision")
  expect_match(.lv_beta_rank_diagnostic(3, c("y1", "y2")), "for every trait")
})

test_that("lognormal rank selection checks the response range and fitted residual SD", {
  skip_if_not_installed("tidyr")
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  d <- data.frame(species = c("a", "b", "b"), y1 = c(1.5, 2, NA), y2 = c(3, 4, 1))
  run <- function(data, criterion = "bic", family = lognormal(), ...) {
    select_lv(f, data, unit = "species", ranks = list(tip = 3L), criterion = criterion,
              family = family, ...)
  }
  for (bad in c(0, -1, Inf, -Inf)) {
    expect_error(run(transform(d, y2 = c(3, 4, bad))), "finite and strictly positive")
  }
  expect_error(run(d, family = lognormal(link = "identity")), "lognormal log")
  expect_error(run(d, family = delta_lognormal()), "nonnegative measured responses.*with zeros")
  expect_error(run(d, known_sigma_eps = 0.1), "Lognormal rank selection cannot use known_sigma_eps")
  expect_error(run(d), "Invalid candidate rank vector")

  check <- function(sd, fitted) .lv_residual_rank_diagnostic(sd, fitted, "Lognormal")
  expect_null(check(0.4, log(0.4)))
  expect_match(check(0.4, numeric()), "requires one estimated residual SD")
  expect_match(check(0.4, Inf), "requires one estimated residual SD")
  expect_match(check(c(0.4, 0.6), log(0.4)), "did not report")
  expect_match(check(NA_real_, log(0.4)), "did not report")
  expect_match(check(0, log(0.4)), "did not report")
  expect_match(check(0.6, log(0.4)), "matching the fitted value")
})

test_that("mixed rank selection requires Gaussian replication in observation space", {
  skip_if_not_installed("tidyr")
  d <- data.frame(unit = rep(letters[1:3], each = 2L), g = c(-1, 2, 0, 1, -1, 0),
                  p = c(0, 1, 2, 3, 1, 4), q = c(1, 2, 0, 1, 3, 1))
  K <- matrix(0.4, 3, 3, dimnames = list(letters[1:3], letters[1:3]))
  diag(K) <- 1
  f <- traits(g, p, q) ~ 1 + phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) +
    latent(0 + trait | unit, unique = TRUE)
  fam <- list(q = poisson(), g = gaussian(), p = poisson())
  attr(fam, "family_var") <- "trait"
  run <- function(data = d, formula = f, family = fam, criterion = "bic",
                  ranks = list(phy = 0L, tip = 1L), cluster = "unit", ...) {
    suppressMessages(select_lv(formula, data, unit = "unit", cluster = cluster, family = family,
                               criterion = criterion, ranks = ranks, ...))
  }
  expect_error(run(family = unname(fam)), "family list named by every response trait")
  non_trait <- fam
  attr(non_trait, "family_var") <- "law"
  expect_error(run(family = non_trait), "family_var must be 'trait'")
  removed_trait <- fam
  removed_trait$p <- NULL
  expect_error(run(family = removed_trait), "named by every response trait")
  wrong_link <- fam
  wrong_link$q <- poisson(link = "identity")
  expect_error(run(family = wrong_link), "Gaussian identity.*Poisson log")
  expect_error(run(family = list(g = gaussian(), p = gaussian(), q = gaussian())),
               "single Gaussian family")
  expect_error(run(known_sigma_eps = 0.1), "cannot use known_sigma_eps")
  expect_error(run(transform(d, g = Inf)), "finite observed values")
  expect_error(run(transform(d, p = p + 0.5)), "finite nonnegative counts")
  expect_error(run(transform(d, q = 0)), "positive count.*q")
  expect_error(run(formula = update(f, traits(continuous = g, p, q) ~ .)), "without renaming")
  gaussian_unreplicated <- transform(d, g = replace(g, c(2, 4, 6), NA_real_))
  expect_error(run(gaussian_unreplicated), "repeated observed responses for a Gaussian trait")
  expect_error(run(gaussian_unreplicated, missing = miss_control(response = "include")),
               "repeated observed responses for a Gaussian trait")
  expect_error(run(cluster = "different"), "same unit grouping")
  expect_error(run(formula = update(f, . ~ . + offset(p))), "same unit grouping")

  # Neither kernel is diagonal, yet they span observation identity at one row per unit.
  A <- 0.1 * (K - diag(3L))
  plus <- diag(3L) + A
  minus <- diag(3L) - A
  expect_equal(unname(plus + minus), 2 * diag(3L))
  aliased <- traits(g, p, q) ~ 1 + kernel_latent(unit, plus, name = "plus", unique = TRUE) +
    kernel_latent(unit, minus, name = "minus", unique = TRUE)
  expect_error(run(d[c(1, 3, 5), ], aliased, ranks = list(plus = 0L, minus = 0L)),
               "repeated observed responses for a Gaussian trait")

  check <- function(sd, fitted) .lv_residual_rank_diagnostic(sd, fitted, "Mixed Gaussian-Poisson")
  expect_null(check(0.4, log(0.4)))
  expect_match(check(0.4, numeric()), "one estimated Gaussian residual SD")
  expect_match(check(0, log(0.4)), "finite positive Gaussian residual SD")
  expect_match(check(0.7, log(0.4)), "matching the fitted value")
})

test_that("mixed blocked CV retains invalid training folds and audits measured responses", {
  skip_if_not_installed("tidyr")
  d <- data.frame(unit = c("a", "a", "b", "c"), g = c(-1, 2, 0, 1),
                  p = c(0, 1, 2, 3), q = c(1, 2, 0, 1))
  K <- 0.5 ^ abs(outer(1:3, 1:3, "-"))
  dimnames(K) <- list(letters[1:3], letters[1:3])
  f <- traits(g, p, q) ~ 1 + phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) +
    latent(0 + trait | unit, unique = TRUE)
  fam <- list(q = poisson(), g = gaussian(), p = poisson())
  folds <- c(1L, 1L, 2L, 2L)
  run <- function(data = d, labels = folds, ...) {
    select_lv(f, data, unit = "unit", cluster = "unit", family = fam,
              criterion = "blocked_cv", folds = labels, ranks = list(phy = 0L, tip = 1L), ...)
  }
  masked <- run(transform(d, g = replace(g, 1L, NA_real_), q = replace(q, 4L, NA_real_)),
                missing = miss_control(response = "include"))
  expect_equal(masked$folds$n_train, c(5L, 5L))
  expect_equal(masked$folds$n_held, c(5L, 5L))
  expect_equal(masked$folds$groups_train, c(2L, 1L))
  expect_equal(masked$folds$groups_held, c(1L, 2L))
  expect_match(masked$folds$message[1L], "positive count for every Poisson trait")
  expect_false(masked$complete)
  expect_null(masked$selected_fit)
  unreplicated <- run(transform(d, g = replace(g, 1L, NA_real_)))
  expect_match(unreplicated$folds$message[1L], "repeated observed responses for a Gaussian trait")
  empty_held <- d
  empty_held[folds == 1L, c("g", "p", "q")] <- NA_real_
  empty <- run(empty_held)
  expect_equal(empty$folds$n_held, c(0L, 6L))
  expect_equal(empty$folds$groups_held, c(0L, 2L))
  expect_match(empty$folds$message[1L], "hold out observed responses")
  expect_null(empty$selected_ranks)
  expect_error(run(labels = c(1L, 2L, 2L, 2L)), "same fold")
  cv <- run()
  expect_equal(cv$table$status, "incomplete")
  expect_false(cv$complete)
  expect_false(cv$provisional)
  expect_null(cv$selected_ranks)
  expect_null(cv$selected_fit)
  expect_identical(cv$folds$fold, 1:2)
  expect_true(all(is.na(cv$folds$log_score)))
  expect_match(cv$folds$message[1L], "repeated observed responses for a Gaussian trait")
  expect_match(cv$folds$message[2L], "at least two units")
  zero_count <- run(transform(d, q = c(1, 2, 0, 0)))
  expect_match(zero_count$folds$message[1L], "positive count for every Poisson trait")
})

test_that("mixed rank comparisons reject indistinguishable source variances", {
  skip_if_not_installed("tidyr")
  labels <- letters[1:6]
  d <- data.frame(unit = rep(labels, each = 2L), g = seq_len(12L),
                  p = rep(1:3, 4L), q = NA_real_)
  d$q[c(1L, 2L, 7L, 8L)] <- c(1, 2, 0, 3)
  kernel <- 0.5 ^ abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(kernel) <- list(labels, labels)
  make_formula <- function(K, common = FALSE) {
    traits(g, p, q) ~ 1 + phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) +
      latent(0 + trait | unit, unique = TRUE, common = common)
  }
  before_fit <- gllvmTMB
  body(before_fit) <- quote(stop("Reached the optimizer"))
  local_mocked_bindings(gllvmTMB = before_fit, .package = "gllvmTMB")
  run <- function(data = d, formula = make_formula(kernel), criterion = "bic") {
    folds <- if (criterion == "blocked_cv") rep(1:2, each = 6L) else NULL
    search <- quote(result <- select_lv(formula, data, unit = "unit", cluster = "unit",
                                        family = list(g = gaussian(), p = poisson(), q = poisson()),
                                        criterion = criterion, folds = folds, ranks = list(phy = 0L, tip = 0L)))
    if (criterion == "blocked_cv") eval(search) else {
      expect_warning(eval(search), class = "gllvmTMB_select_lv_none_compared")
    }
    result
  }
  validation <- "needs distinct phylogenetic and ordinary kernels for trait q"
  blocked <- run(criterion = "blocked_cv")
  expect_match(blocked$folds$message, validation, all = TRUE)
  expect_equal(blocked$folds$n_train, c(14L, 14L))
  expect_null(blocked$selected_ranks)
  sparse <- transform(d, q = replace(q, 7:8, NA_real_))
  expect_match(run(sparse)$table$message, validation)
  expect_match(run(sparse, make_formula(kernel, common = TRUE))$table$message,
               "Reached the optimizer")
  tied <- run(formula = make_formula(kernel, common = TRUE), criterion = "blocked_cv")
  expect_match(tied$folds$message, "Reached the optimizer", all = TRUE)

  proportional <- diag(length(labels))
  dimnames(proportional) <- dimnames(kernel)
  complete <- transform(d, q = p)
  expect_match(run(complete, make_formula(proportional))$table$message,
               "needs distinct phylogenetic and ordinary kernels")
  expect_match(run(complete, make_formula(proportional, common = TRUE))$table$message,
               "cannot distinguish the common ordinary variance")
})

test_that("mixed blocked prediction uses joint observed curvature at the fixed training point", {
  gaussian <- c(TRUE, FALSE, TRUE, FALSE)
  mu <- rep(c(-0.15, log(2.6)), 2L)
  covariance <- 0.55 * kronecker(matrix(c(1, 0.75, 0.75, 1), 2L),
                                 matrix(c(1, 0.55, 0.55, 1), 2L))
  observed <- c(0.3, 2, -0.65, 5)
  train <- 1:2
  density <- function(values, cells = seq_along(mu)) {
    .lv_mixed_laplace(values[cells], mu[cells], covariance[cells, cells, drop = FALSE],
                      gaussian[cells], 0.6)
  }
  training <- density(observed, train)
  # Direct latent-space integration with an independently optimized mode and Hessian.
  expect_equal(training, -2.75467616060213, tolerance = 1e-10)
  expect_equal(density(observed) - training, -3.87624951260333, tolerance = 1e-10)
  changed_gaussian <- replace(observed, 3L, 0.45)
  changed_poisson <- replace(observed, 4L, 8)
  expect_equal(density(changed_gaussian, train), training)
  expect_equal(density(changed_poisson, train), training)
  expect_equal(density(changed_gaussian) - training, -3.40404499078897, tolerance = 1e-10)
  expect_equal(density(changed_poisson) - training, -5.48624928235838, tolerance = 1e-10)
  expect_equal(.lv_mixed_laplace(observed, mu, matrix(0, 4L, 4L), gaussian, 0.6),
               sum(dnorm(observed[gaussian], mu[gaussian], 0.6, log = TRUE)) +
                 sum(dpois(observed[!gaussian], exp(mu[!gaussian]), log = TRUE)))
})

test_that("mixed public rank fits verify the observation mask, families and shared SD", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  labels <- paste0("u", seq_len(n))
  K <- 0.65 ^ abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(n)), c(0.6, -0.45, 0.35, 0.25, -0.2)) +
    tcrossprod(rnorm(n), c(0.3, 0.4, -0.5, 0.2, -0.35))
  eta <- eta[group, ]
  d <- data.frame(unit = factor(labels[group], levels = labels),
                  g1 = eta[, 1L] + rnorm(length(group), sd = 0.35),
                  g2 = eta[, 2L] + rnorm(length(group), sd = 0.35),
                  p1 = rpois(length(group), exp(1.4 + eta[, 3L])),
                  p2 = rpois(length(group), exp(1.4 + eta[, 4L])),
                  p3 = rpois(length(group), exp(1.4 + eta[, 5L])))
  complete_data <- d
  d$g1[2L] <- d$p3[3L] <- NA_real_
  f <- traits(g1, g2, p1, p2, p3) ~ 1 +
    phylo_latent(0 + trait | unit, vcv = K, unique = TRUE) + latent(0 + trait | unit, unique = TRUE)
  fam <- list(p2 = poisson(), g1 = gaussian(), p1 = poisson(), p3 = poisson(), g2 = gaussian())
  attr(fam, "family_var") <- "trait"
  ranks <- list(phy = 0L, tip = 1L)
  dropped <- suppressMessages(select_lv(
    f, d, unit = "unit", cluster = "unit", family = fam, ranks = ranks, criterion = "bic",
    control = gllvmTMBcontrol(se = FALSE)
  ))
  attr(fam, "family_var") <- NULL
  fit <- suppressMessages(gllvmTMB(
    f, d, unit = "unit", cluster = "unit", family = fam, rank_candidates = ranks,
    rank_criterion = "bic_sites", missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  included <- fit$select_lv
  expect_true(dropped$complete)
  expect_true(included$complete)
  expect_equal(dropped$table$nobs, 5L * length(group) - 2L)
  expect_equal(included$table$nobs, dropped$table$nobs)
  expect_equal(included$table$loglik, dropped$table$loglik, tolerance = 1e-6)
  expect_equal(included$table$npar, 21L)
  expect_equal(included$table$aic, -2 * included$table$loglik + 2 * included$table$npar)
  expect_equal(included$table$bic_sites, -2 * included$table$loglik + log(n) * included$table$npar)
  expect_true(is.finite(fit$report$sigma_eps) && fit$report$sigma_eps > 0)
  expect_equal(sum(names(fit$opt$par) == "log_sigma_eps"), 1L)
  tmb <- fit$tmb_data
  observed <- as.logical(tmb$is_y_observed)
  expect_equal(sum(tmb$family_id_vec[observed] == 0L), 2L * length(group) - 1L)
  expect_equal(sum(tmb$family_id_vec[observed] == 2L), 3L * length(group) - 1L)
  expected <- list(
    family_ids = unname(ifelse(fit$data$trait %in% c("g1", "g2"), 0L, 2L)),
    groups = as.character(d$unit[fit$traits_meta$source_row])
  )
  fit$tmb_data$family_id_vec[which(expected$family_ids == 0L)[1L]] <- 2L
  expect_error(.lv_check_mixed_rank_fit(fit, expected), "expected mixed Gaussian-Poisson")
  fit$tmb_data$family_id_vec <- tmb$family_id_vec
  fit$tmb_data$link_id_vec[1L] <- 1L
  expect_error(.lv_check_mixed_rank_fit(fit, expected), "expected mixed Gaussian-Poisson")
  fit$tmb_data$link_id_vec <- tmb$link_id_vec
  fit$tmb_data$site_id[1L] <- tmb$n_sites - 1L
  expect_error(.lv_check_mixed_rank_fit(fit, expected), "expected unit grouping")

  folds <- rep(1:3, each = length(group) / 3L)
  fit_cv <- suppressMessages(gllvmTMB(
    f, complete_data, unit = "unit", cluster = "unit", family = fam,
    rank_candidates = list(phy = 0L, tip = 0L), rank_criterion = "blocked_cv", rank_folds = folds,
    control = gllvmTMBcontrol(se = FALSE)
  ))
  cv <- fit_cv$select_lv
  expect_true(cv$complete)
  expect_identical(cv$folds$fold, 1:3)
  expect_true(all(is.finite(cv$folds$log_score)))
  expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))
  expect_equal(nobs(fit_cv), 5L * length(group))
  expect_equal(sum(names(fit_cv$opt$par) == "log_sigma_eps"), 1L)
})

test_that("lognormal blocked CV keeps repeated groups together and withholds an incomplete winner", {
  skip_if_not_installed("tidyr")
  set.seed(128)
  labels <- paste0("u", seq_len(24L))
  group <- rep(seq_along(labels), times = rep(c(2L, 1L), each = 12L))
  K <- 0.65 ^ abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  d <- data.frame(species = factor(labels[group], levels = labels),
                  y1 = exp(rnorm(24L, sd = 0.3)[group] + rnorm(length(group), sd = 0.4)),
                  y2 = exp(rnorm(24L, sd = 0.3)[group] + rnorm(length(group), sd = 0.4)))
  f <- traits(y1, y2) ~ 1 + phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- ifelse(group <= 12L, 1L, 2L)
  run <- function(fold_ids) {
    suppressMessages(select_lv(f, d, unit = "species", cluster = "species",
                               ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv",
                               folds = fold_ids, family = lognormal(),
                               control = gllvmTMBcontrol(se = FALSE)))
  }
  expect_error(run(folds[-1L]), "one nonmissing fold label per data row")
  expect_error(run(replace(folds, 2L, 2L)), "every row of a unit group to the same fold")
  result <- run(folds)
  expect_false(result$complete)
  expect_identical(result$table$status, "incomplete")
  expect_identical(result$folds$fold, 1:2)
  expect_true(is.na(result$folds$log_score[1L]))
  expect_match(result$folds$message[1L], "requires one estimated residual SD")
  expect_true(is.finite(result$folds$log_score[2L]))
  expect_null(result$winner)
  expect_null(result$selected_ranks)
  expect_null(result$selected_fit)
})

test_that("Bernoulli rank data retain one trial and both observed outcomes per trait", {
  skip_if_not_installed("tidyr")
  d <- data.frame(species = letters[1:4], y1 = c(0, 1, 0, 1), y2 = c(NA, TRUE, FALSE, TRUE))
  f <- traits(y1, y2) ~ latent(0 + trait | species, unique = TRUE)
  dropped <- suppressMessages(.lv_binomial_rank_data(f, d, NULL, NULL))
  kept <- suppressMessages(.lv_binomial_rank_data(f, d, NULL, miss_control(response = "include")))
  expect_identical(dropped$source_rows, c(1L, 2L, 2L, 3L, 3L, 4L, 4L))
  expect_equal(dropped$values, c(0, 1, 1, 0, 0, 1, 1))
  expect_identical(dropped$family_id, 1L)
  expect_identical(dropped$trials, rep(1, 7L))
  expect_identical(kept$observed, c(TRUE, FALSE, rep(TRUE, 6L)))
  expect_identical(kept$source_rows, dropped$source_rows)
  expect_identical(kept$values, dropped$values)
  expect_identical(kept$trials, dropped$trials)

  run <- function(data = d, formula = f, family = stats::binomial(), criterion = "bic", ...) {
    suppressMessages(select_lv(formula, data, unit = "species", ranks = list(tip = 0L),
                               family = family, criterion = criterion, ...))
  }
  for (bad in c(-1, 0.5, 2, Inf)) {
    expect_error(run(transform(d, y1 = replace(y1, 1L, bad))), "values of zero or one")
  }
  expect_error(run(transform(d, y2 = as.character(y2))), "numeric or logical values")
  expect_error(run(transform(d, y2 = c(NA, TRUE, TRUE, TRUE))), "both observed outcomes")
  expect_error(run(transform(d, y2 = c(NA, FALSE, FALSE, FALSE))), "both observed outcomes")
  expect_error(run(weights = rep(1, 4L)), "unweighted TMB maximum likelihood")
  expect_error(run(criterion = "blocked_cv", family = stats::binomial("probit")),
               "Binomial blocked CV currently requires trait intercepts")
  expect_error(run(family = stats::binomial(link = "cauchit")), "Bernoulli and multi-trial binomial")
  expect_error(run(family = betabinomial()), "requires cbind")
  expect_error(run(formula = traits(cbind(y1, 1 - y1), y2) ~ latent(0 + trait | species)),
               "requires cbind")
  paired <- traits(cbind(y1, 1 - y1), cbind(y2, 1 - y2)) ~ latent(0 + trait | species)
  expect_error(run(transform(d, y2 = as.numeric(y2)), paired), "at least two trials")
})

test_that("the public Bernoulli rank selector audits single trials and observation BIC", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  eta <- tcrossprod(rnorm(n), c(0.8, -0.7, 0.6))
  probability <- plogis(0.2 + eta[group, , drop = FALSE])
  response <- matrix(rbinom(length(probability), 1L, probability), ncol = 3L)
  colnames(response) <- c("y1", "y2", "y3")
  d <- data.frame(species = factor(group), response)
  d$y1[2L] <- NA_integer_
  d$y2[3L] <- NA_integer_
  d$y3 <- as.logical(d$y3)
  f <- traits(y1, y2, y3) ~ 1 + latent(0 + trait | species, unique = TRUE)
  ranks <- list(tip = 0L)
  dropped <- suppressMessages(select_lv(
    f, d, unit = "species", cluster = "species", ranks = ranks, criterion = "bic",
    family = stats::binomial(), control = gllvmTMBcontrol(se = FALSE)
  ))
  missing <- miss_control(response = "include")
  fit <- suppressMessages(gllvmTMB(
    f, d, unit = "species", cluster = "species", rank_candidates = ranks, rank_criterion = "bic",
    family = stats::binomial(), missing = missing, control = gllvmTMBcontrol(se = FALSE)
  ))
  included <- fit$select_lv
  expect_true(dropped$complete)
  expect_true(included$complete)
  expect_equal(dropped$table$nobs, length(response) - 2L)
  expect_equal(included$table$nobs, dropped$table$nobs)
  expect_equal(included$table$loglik, dropped$table$loglik, tolerance = 1e-6)
  expect_equal(included$table$npar, 6L)
  expect_equal(included$table$bic, -2 * included$table$loglik + log(length(response) - 2L) * 6)
  expect_equal(included$table$bic_sites, -2 * included$table$loglik + log(n) * 6)
  expect_identical(.gllvmTMB_binomial_prevalence_loading_row(fit)$status, "PASS")
  expected <- .lv_binomial_rank_data(f, d, NULL, missing)
  expect_null(.lv_check_rank_cells(fit, expected))
  fit$tmb_data$n_trials[which(expected$observed)[1L]] <- 2
  expect_error(.lv_check_rank_cells(fit, expected), "expected binomial trial counts")
})

test_that("Bernoulli blocked CV fits single trials on whole training groups", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  labels <- paste0("u", seq_len(40L))
  group <- rep(seq_along(labels), each = 2L)
  K <- 0.65^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(length(labels))), c(0.6, -0.45, 0.35, 0.25, -0.2)) +
    tcrossprod(rnorm(length(labels)), c(0.3, 0.4, -0.5, 0.2, -0.35))
  probability <- plogis(0.25 + eta[group, , drop = FALSE])
  response <- matrix(rbinom(length(probability), 1L, probability), ncol = 5L)
  colnames(response) <- paste0("t", seq_len(ncol(response)))
  data <- data.frame(species = factor(labels[group], levels = labels), response)
  data$t3 <- as.logical(data$t3)
  folds <- rep(1:4, each = 20L)
  formula <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data, fold_labels = folds) {
    set.seed(121401)
    suppressMessages(select_lv(formula, data, unit = "species", cluster = "species",
                               ranks = list(phy = 1L, tip = 2L), criterion = "blocked_cv",
                               folds = fold_labels, family = stats::binomial(),
                               control = gllvmTMBcontrol(se = FALSE)))
  }
  expect_error(run(data, replace(folds, 1L, 2L)), "every row of a unit group")
  halves <- ifelse(folds <= 2L, 1L, 2L)
  constant_training <- run(transform(data, t1 = as.integer(halves == 1L)), halves)
  expect_identical(constant_training$folds$fold, 1:2)
  expect_true(all(grepl("both observed outcomes", constant_training$folds$message)))
  expect_true(all(is.na(constant_training$folds$log_score)))
  expect_identical(constant_training$table$status, "incomplete")
  expect_false(constant_training$complete)
  expect_null(constant_training$winner)
  expect_null(constant_training$selected_fit)

  training_fits <- list()
  native_score <- .lv_count_blocked_log_score
  testthat::local_mocked_bindings(
    .lv_count_blocked_log_score = function(result, responses, training, groups, kernel, label, trials) {
      if (!training[1L]) {
        fit <- result$fit
        training_fits[[length(training_fits) + 1L]] <<- list(
          par = fit$opt$par, nobs = result$nobs, y = fit$tmb_data$y,
          trials = fit$tmb_data$n_trials
        )
      }
      native_score(result, responses, training, groups, kernel, label, trials)
    }, .package = "gllvmTMB"
  )
  result <- run(data)
  expect_true(result$complete, info = paste(result$folds$message, collapse = "; "))
  expect_equal(result$table$blocked_cv, -sum(result$folds$log_score))
  expect_s3_class(result$selected_fit, "gllvmTMB_multi")
  expect_identical(.gllvmTMB_binomial_prevalence_loading_row(result$selected_fit)$status, "PASS")
  expect_equal(training_fits[[1L]]$y, as.vector(t(response[folds != 1L, ])))
  expect_equal(training_fits[[1L]]$nobs, sum(folds != 1L) * ncol(response))
  expect_equal(training_fits[[1L]]$trials, rep(1, training_fits[[1L]]$nobs))

  altered <- run(transform(data, t1 = ifelse(folds == 1L, 1L - t1, t1)))
  expect_identical(training_fits[[1L]], training_fits[[2L]])
  expect_gt(abs(result$folds$log_score[1L] - altered$folds$log_score[1L]), 0.01)

  masked <- run(transform(data, t1 = replace(t1, 1L, NA_integer_)))
  expect_true(masked$complete, info = paste(masked$folds$message, collapse = "; "))
  expect_equal(nobs(masked$selected_fit), 399L)
  expect_equal(masked$folds$trials_train, masked$folds$n_train)
  expect_equal(masked$folds$trials_held, c(99, 100, 100, 100))
})

test_that("binomial rank data retain grouped counts and the correct observation mask", {
  skip_if_not_installed("tidyr")
  d <- data.frame(species = letters[1:4], y1 = c(2, 1, 0, 3), n1 = c(5, 5, 0, 5),
                  y2 = c(NA, 1, 3, 4), n2 = rep(6, 4))
  f <- traits(first = cbind(y1, n1 - y1), cbind(y2, n2 - y2)) ~ latent(0 + trait | species)
  checked <- suppressMessages(.lv_binomial_rank_data(f, d, NULL, NULL))
  expect_identical(checked$traits, c("first", "y2"))
  expect_identical(checked$source_rows, c(1L, 2L, 2L, 3L, 4L, 4L))
  expect_equal(checked$values, c(2, 1, 1, 3, 3, 4))
  expect_equal(checked$trials, c(5, 5, 6, 6, 5, 6))
  kept <- suppressMessages(.lv_binomial_rank_data(f, d, NULL, miss_control(response = "include")))
  expect_identical(kept$rows, rep(1:4, each = 2))
  expect_identical(kept$observed, c(TRUE, FALSE, TRUE, TRUE, FALSE, TRUE, TRUE, TRUE))
  expect_identical(kept$trait, rep(c("first", "y2"), 4))
  expect_identical(kept$source_rows, checked$source_rows)
  expect_equal(kept$trials, checked$trials)
  run <- function(data, criterion = "bic", ...) {
    .lv_select_structured(f, data, list(tip = 1L), criterion, "species",
                          family = stats::binomial(), ...)
  }
  blocked_cells <- suppressMessages(.lv_binomial_rank_data(f, d, NULL, miss_control(response = "include"),
                                                           blocked = TRUE, allow_missing = TRUE))
  expect_identical(blocked_cells$source_rows, checked$source_rows)
  expect_equal(blocked_cells$trials, checked$trials)
  expect_error(run(d, known_sigma_eps = 0.1), "cannot use known_sigma_eps")
  expect_error(suppressMessages(run(transform(d, n1 = c(5, 1, 0, 5)))),
               "at least two trials")
  expect_error(suppressMessages(run(transform(d, y1 = c(2, 1.5, 0, 3)))),
               "finite integer successes and failures")
  expect_error(suppressMessages(run(transform(d, y1 = n1))),
               "both successes and failures")
  excessive <- transform(d, y1 = c(2^53, 1, 0, 3), failures = c(1, 4, 0, 2))
  pair <- traits(cbind(y1, failures), cbind(y2, n2 - y2)) ~ latent(0 + trait | species)
  expect_error(suppressMessages(.lv_binomial_rank_data(pair, excessive, NULL, NULL)),
               "at most 2\\^53")
})

test_that("grouped binomial held log scores include denominators and joint curvature", {
  y <- c(4, 0, 8)
  trials <- c(11, 7, 8)
  mean <- c(-0.3, -0.1, 0.15)
  covariance <- 0.65 * (0.75 * 0.8^abs(outer(1:3, 1:3, "-")) + 0.25 * diag(3))
  score <- function(cells, y, trials, covariance) {
    .lv_count_laplace(y[cells], mean[cells], covariance[cells, cells, drop = FALSE],
                      trials = trials[cells])
  }
  held <- function(y, trials) score(1:3, y, trials, covariance) - score(1L, y, trials, covariance)
  # Independent predictor-space Laplace reference with unequal trial counts.
  expect_equal(held(y, trials), -7.85599141907772, tolerance = 1e-10)
  expect_equal(held(c(4, 3, 6), c(11, 7, 9)), -3.41774722880913, tolerance = 1e-10)
  expect_equal(held(c(4, 3, 6), c(11, 9, 10)), -3.68694726552522, tolerance = 1e-10)
  separate <- score(1:2, y, trials, covariance) + score(c(1, 3), y, trials, covariance) -
    2 * score(1L, y, trials, covariance)
  expect_gt(abs(separate - held(y, trials)), 0.1)
  expect_equal(score(1:3, y, trials, matrix(0, 3, 3)),
               sum(dbinom(y, size = trials, prob = plogis(mean), log = TRUE)))
  expect_error(held(y, c(11, 7, 7)), "valid success and trial counts")
})

test_that("binomial blocked folds preserve native training counts and hold out whole groups", {
  skip_if_not_installed("tidyr")
  set.seed(1214)
  labels <- paste0("u", seq_len(20L))
  groups <- rep(seq_along(labels), each = 2L)
  K <- 0.65^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  predictor <- tcrossprod(drop(t(chol(K)) %*% rnorm(length(labels))), c(0.6, -0.4, 0.5)) +
    tcrossprod(rnorm(length(labels)), c(0.3, 0.5, -0.4))
  trials <- matrix(sample(5:17, 3L * length(groups), replace = TRUE), ncol = 3L)
  successes <- matrix(rbinom(length(trials), trials, plogis(predictor[groups, ])), ncol = 3L)
  colnames(successes) <- c("y1", "y2", "y3")
  colnames(trials) <- c("n1", "n2", "n3")
  data <- data.frame(species = factor(labels[groups], levels = labels), successes, trials)
  folds <- ifelse(groups <= 10L, 1L, 2L)
  formula <- traits(first = cbind(y1, n1 - y1), second = cbind(y2, n2 - y2),
                    third = cbind(y3, n3 - y3)) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data, fold_labels = folds, model = formula, family = stats::binomial(),
                  missing = miss_control()) {
    set.seed(121401)
    suppressMessages(select_lv(model, data, unit = "species", cluster = "species",
                               ranks = list(phy = 0L, tip = 1L), criterion = "blocked_cv",
                               folds = fold_labels, family = family, missing = missing,
                               control = gllvmTMBcontrol(se = FALSE)))
  }
  expect_error(run(data, fold_labels = replace(folds, 1L, 2L)), "every row of a unit group")
  measured_probit <- run(transform(data, y1 = replace(y1, 1L, NA_integer_)),
                         family = stats::binomial("probit"))
  expect_true(measured_probit$complete, info = paste(measured_probit$folds$message, collapse = "; "))
  expect_equal(measured_probit$folds$n_train, c(60L, 59L))
  expect_equal(measured_probit$folds$n_held, c(59L, 60L))
  held_trials <- c(sum(trials[folds == 1L, ]) - trials[1L, 1L], sum(trials[folds == 2L, ]))
  expect_equal(as.numeric(measured_probit$folds$trials_held), as.numeric(held_trials))
  bernoulli <- formula
  bernoulli[[2L]] <- quote(traits(y1, y2, y3))
  expect_error(run(data, model = bernoulli), "values of zero or one")
  expect_error(run(data, family = stats::binomial("cauchit")), "Bernoulli and multi-trial binomial")

  training_fits <- list()
  native_score <- .lv_count_blocked_log_score
  testthat::local_mocked_bindings(
    .lv_count_blocked_log_score = function(result, responses, training, groups, kernel, label, trials) {
      if (!training[1L]) {
        native <- result$fit$tmb_data
        training_fits[[length(training_fits) + 1L]] <<- list(
          nobs = result$nobs, loglik = result$loglik, coefficients = result$fit$opt$par,
          y = native$y, trials = native$n_trials
        )
      }
      native_score(result, responses, training, groups, kernel, label, trials)
    }, .package = "gllvmTMB"
  )
  result <- run(data)
  expect_true(result$complete, info = paste(result$folds$message, collapse = "; "))
  expect_equal(result$table$blocked_cv, -sum(result$folds$log_score))
  expect_identical(result$selected_ranks, list(phy = 0L, tip = 1L))
  expect_s3_class(result$selected_fit, "gllvmTMB_multi")
  expect_equal(training_fits[[1L]]$nobs, sum(folds == 2L) * ncol(trials))
  expect_equal(training_fits[[1L]]$y, as.vector(t(successes[folds == 2L, ])))
  expect_equal(training_fits[[1L]]$trials, as.vector(t(trials[folds == 2L, ])))

  altered_successes <- run(transform(data, y1 = ifelse(folds == 1L, n1 - y1, y1)))
  altered_trials <- run(transform(data, n1 = n1 + ifelse(folds == 1L, 4L, 0L)))
  expect_identical(training_fits[[1L]], training_fits[[2L]])
  expect_identical(training_fits[[1L]], training_fits[[3L]])
  expect_gt(abs(result$folds$log_score[1L] - altered_successes$folds$log_score[1L]), 0.01)
  expect_gt(abs(result$folds$log_score[1L] - altered_trials$folds$log_score[1L]), 0.01)

  observed <- matrix(TRUE, nrow(data), ncol(trials))
  observed[1L, 1L] <- observed[21L, 2L] <- FALSE
  masked <- transform(data, y1 = replace(y1, 1L, NA_integer_), n2 = replace(n2, 21L, NA_integer_))
  before <- length(training_fits)
  drop_fit <- run(masked)
  held_changed <- run(transform(masked, n3 = n3 + ifelse(folds == 1L, 4L, 0L)))
  keep_fit <- run(masked, missing = miss_control(response = "include"))
  expect_true(drop_fit$complete, info = paste(drop_fit$folds$message, collapse = "; "))
  expect_true(keep_fit$complete, info = paste(keep_fit$folds$message, collapse = "; "))
  expect_identical(training_fits[[before + 1L]], training_fits[[before + 2L]])
  expect_gt(abs(drop_fit$folds$log_score[1L] - held_changed$folds$log_score[1L]), 0.01)
  expect_equal(drop_fit$folds$log_score, keep_fit$folds$log_score, tolerance = 1e-7)
  expect_equal(nobs(drop_fit$selected_fit), sum(observed))
  expect_equal(drop_fit$folds$n_train, c(59L, 59L))
  expect_equal(drop_fit$folds$n_held, c(59L, 59L))
  expect_equal(drop_fit$folds$groups_train, c(10L, 10L))
  expected_totals <- rowSums(trials * observed)
  expect_equal(drop_fit$folds$trials_held, unname(as.numeric(rowsum(expected_totals, folds))))
  expect_equal(drop_fit$folds$trials_train + drop_fit$folds$trials_held, rep(sum(expected_totals), 2L))
  expect_equal(drop_fit$folds$successes_held, unname(as.numeric(rowsum(rowSums(successes * observed), folds))))

  no_held <- data
  no_held[folds == 1L, c("y1", "y2", "y3")] <- NA_integer_
  failed <- run(no_held)
  expect_equal(failed$folds$trials_held, c(0, sum(trials[folds == 2L, ])))
  expect_match(failed$folds$message[1L], "hold out observed responses")
  expect_false(failed$complete)
  expect_null(failed$selected_fit)

  invalid <- run(transform(data, y1 = ifelse(folds == 2L, 0L, y1)))
  expect_identical(invalid$folds$fold, 1:2)
  expect_match(invalid$folds$message[1L], "both successes and failures")
  expect_true(is.finite(invalid$folds$log_score[2L]))
  expect_false(invalid$complete)
  expect_null(invalid$winner)
  expect_null(invalid$selected_fit)

  nonlocal_trials <- formula
  nonlocal_trials[[2L]][[2L]] <- quote(cbind(y1, n1 - y1 + length(y1)))
  inconsistent <- run(data, model = nonlocal_trials)
  expect_true(all(grepl("trial counts changed when subsetting", inconsistent$folds$message)))
  expect_null(inconsistent$winner)
})

test_that("beta-binomial rank selection validates trial pairs and precision", {
  skip_if_not_installed("tidyr")
  f <- traits(cbind(y1, f1), cbind(y2, f2)) ~ latent(0 + trait | species)
  d <- data.frame(species = letters[1:3], y1 = c(0, 2, 3), f1 = c(6, 4, 3),
                  y2 = c(2, 3, 4), f2 = c(4, 3, 2))
  run <- function(data = d, family = betabinomial(), criterion = "bic", formula = f,
                  ranks = list(tip = 1L), ...) {
    select_lv(formula, data, unit = "species", ranks = ranks,
              criterion = criterion, family = family, ...)
  }
  ## betabinomial() itself refuses cloglog (#2052); set the link afterwards so
  ## that select_lv()'s own check is reached.
  cloglog_family <- betabinomial()
  cloglog_family$link <- "cloglog"
  expect_error(run(family = cloglog_family), "beta-binomial logit")
  expect_error(run(criterion = "blocked_cv", ranks = list(tip = 0L)),
               "Beta-binomial blocked CV currently requires trait intercepts")
  expect_error(run(known_sigma_eps = 0.1), "Beta-binomial rank selection cannot use known_sigma_eps")
  expect_error(run(formula = traits(y1, y2) ~ latent(0 + trait | species)),
               "beta-binomial rank selection requires cbind")
  expect_error(run(transform(d, f1 = c(1, 4, 3))), "at least two trials")
  expect_error(run(transform(d, y1 = c(0, 1.5, 3))), "finite integer successes and failures")
  expect_error(run(transform(d, y1 = c(2^53, 2, 3), f1 = c(1, 4, 3))), "at most 2\\^53")
  expect_error(run(transform(d, y1 = 0)), "beta-binomial trait must have both successes and failures")

  check <- function(precision, fitted = log(precision)) {
    .lv_betabinomial_rank_diagnostic(precision, fitted, c("y1", "y2"))
  }
  expect_null(check(c(2, 9999)))
  expect_null(check(c(1e-8, 2)))
  expect_match(check(c(3, 4), log(3)), "one estimated precision")
  for (precision in list(c(3, 0), c(3, Inf), c(3, NA), c(3, 5))) {
    expect_match(check(precision, log(c(3, 4))), "finite positive precision matching")
  }
  diagnostic <- check(c(3, 1e4))
  expect_match(diagnostic, "binomial-limit diagnostic.*y2")
  expect_warning(scored <- .lv_select_rank_grid(data.frame(tip = 1L), function(ranks) {
    list(loglik = -10, npar = 3L, nobs = 6L, converged = TRUE, diagnostic = diagnostic)
  }, cells = 6L, sites = 3L, criterion = "bic", tie_atol = 0),
  class = "gllvmTMB_select_lv_none_compared")
  expect_identical(scored$table$status, "diagnostic_failure")
  expect_true(is.finite(scored$table$bic))
  expect_null(scored$winner)
})

test_that("public beta-binomial rank scores audit observed counts and denominators", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  means <- tcrossprod(rnorm(n), c(0.6, -0.45, 0.35))
  probability <- plogis(means[group, ])
  trials <- 10L + (row(probability) + col(probability)) %% 4L
  precision <- c(3, 4, 5)[col(probability)]
  counts <- matrix(rbinom(length(trials), trials,
                          rbeta(length(trials), precision * probability, precision * (1 - probability))),
                   ncol = 3L)
  failures <- trials - counts
  colnames(counts) <- c("y1", "y2", "y3")
  colnames(failures) <- c("f1", "f2", "f3")
  d <- data.frame(species = factor(group), counts, failures)
  d$y1[2L] <- NA_real_
  d$y2[3L] <- d$f2[3L] <- 0
  f <- traits(cbind(y1, f1), cbind(y2, f2), cbind(y3, f3)) ~ 1 +
    latent(0 + trait | species, unique = TRUE)
  run <- function(response, criterion) suppressMessages(select_lv(
    f, d, unit = "species", cluster = "species", ranks = list(tip = 0L), criterion = criterion,
    family = betabinomial(), missing = miss_control(response = response),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  dropped <- run("drop", "bic")
  included <- run("include", "bic_sites")
  expect_true(dropped$complete, info = dropped$table$message)
  expect_true(included$complete, info = included$table$message)
  expect_equal(dropped$table$nobs, length(trials) - 2L)
  expect_equal(included$table$nobs, dropped$table$nobs)
  expect_equal(included$table$loglik, dropped$table$loglik, tolerance = 1e-6)
  expect_equal(dropped$table$npar, 9)
  expect_equal(dropped$table$bic, -2 * dropped$table$loglik + log(length(trials) - 2L) * 9)
  expect_equal(included$table$bic_sites, -2 * included$table$loglik + log(n) * 9)
  fit <- included$selected_fit
  expect_length(fit$report$phi_betabinom, 3L)
  expect_true(all(is.finite(fit$report$phi_betabinom) & fit$report$phi_betabinom > 0))
  expected <- suppressMessages(.lv_binomial_rank_data(f, d, NULL, miss_control(response = "include")))
  fit$tmb_data$n_trials[which(expected$observed)[1L]] <- 2
  expect_error(.lv_check_rank_cells(fit, expected), "did not use the expected binomial trial counts")
})

test_that("beta-binomial blocked CV retains folds with invalid training counts", {
  skip_if_not_installed("tidyr")
  groups <- rep(letters[1:6], each = 2L)
  K <- 0.5^abs(outer(seq_len(6L), seq_len(6L), "-"))
  dimnames(K) <- list(letters[1:6], letters[1:6])
  d <- data.frame(species = groups, y1 = rep(1:3, 4L), y2 = rep(2:5, 3L),
                  y3 = rep(1:4, 3L), n1 = 8L, n2 = rep(7:9, each = 4L))
  folds <- rep(1:3, each = 4L)
  formula <- traits(cbind(y1, n1 - y1), cbind(y2, n2 - y2), cbind(y3, 9L - y3)) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data = d, model = formula, fold_labels = folds, family = betabinomial()) {
    suppressMessages(select_lv(model, data, unit = "species", cluster = "species",
                               ranks = list(phy = 0L, tip = 0:1), criterion = "blocked_cv",
                               folds = fold_labels, family = family))
  }
  expect_error(run(fold_labels = NULL), "one nonmissing fold label")
  expect_error(run(fold_labels = replace(folds, 1L, 2L)), "every row of a unit group")
  no_held <- d
  no_held[folds == 1L, c("y1", "n2", "y3")] <- NA_integer_
  empty <- run(no_held)
  expect_equal(empty$folds$n_held, rep(c(0L, 12L, 12L), 2L))
  expect_equal(empty$folds$trials_held[empty$folds$fold == 1L], c(0, 0))
  expect_match(empty$folds$message[empty$folds$fold == 1L], "hold out observed responses")
  expect_false(empty$complete)
  expect_null(empty$winner)
  expect_null(empty$selected_fit)
  expect_error(run(transform(d, y1 = replace(y1, 1L, 1L), n1 = replace(n1, 1L, 1L))),
               "at least two trials")
  cloglog_family <- betabinomial()
  cloglog_family$link <- "cloglog"
  expect_error(run(family = cloglog_family), "beta-binomial logit")
  plain <- formula
  plain[[2L]] <- quote(traits(y1, y2))
  expect_error(run(model = plain), "beta-binomial rank selection requires cbind")

  expect_failed <- function(result, message, fold_labels = rep(1:3, 2L)) {
    expect_identical(result$folds$fold, fold_labels)
    expect_true(all(is.na(result$folds$log_score)))
    expect_true(all(grepl(message, result$folds$message, fixed = TRUE)))
    expect_false(result$complete)
    expect_null(result$winner)
    expect_null(result$selected_fit)
  }
  expect_failed(run(transform(d, y1 = 0)), "both successes and failures")
  expect_failed(run(d[1:4, ], fold_labels = rep(1:2, each = 2L)),
                "training fold requires at least two units", rep(1:2, 2L))
  nonlocal <- formula
  nonlocal[[2L]][[2L]] <- quote(cbind(y1, n1 - y1 + length(y1)))
  expect_failed(run(model = nonlocal), "trial counts changed when subsetting")
  nonlocal[[2L]][[2L]] <- quote(cbind(y1 + length(y1), n1))
  expect_failed(run(model = nonlocal), "successes or trial counts changed when subsetting")
  nonlocal[[2L]][[2L]] <- quote(cbind(y1 + length(y1), 30L - y1 - length(y1)))
  expect_failed(run(model = nonlocal), "successes or trial counts changed when subsetting")
})

test_that("beta-binomial joint Laplace scores use signed curvature and heterogeneous trials", {
  y <- c(5, 0, 9)
  trials <- c(12, 12, 16)
  mean <- c(0.2, 2.5, 0.3)
  precision <- c(4, 4, 10)
  covariance <- 0.25 * 0.7^abs(outer(1:3, 1:3, "-"))
  training <- .lv_betabinomial_laplace(y[1L], trials[1L], mean[1L],
                                     covariance[1L, 1L, drop = FALSE], precision[1L])
  full <- .lv_betabinomial_laplace(y, trials, mean, covariance, precision)
  # The oracle uses a predictor-space mode and the signed Hessian. Flooring
  # the negative curvature gives -13.2182982766695 for the full-data density.
  expect_equal(full - training, -10.751714647207, tolerance = 1e-10)
  a <- precision * plogis(mean)
  b <- precision * plogis(-mean)
  expected <- sum(lchoose(trials, y) + lbeta(a + y, b + (trials - y)) - lbeta(a, b))
  expect_equal(.lv_betabinomial_laplace(y, trials, mean, matrix(0, 3L, 3L), precision), expected)
  expect_error(.lv_betabinomial_laplace(y, c(12, 12, 8), mean, covariance, precision),
               "valid success and trial counts")
  expect_error(.lv_betabinomial_laplace(y, trials, mean, covariance, c(1, 0, 2)),
               "finite positive precision")
  expect_true(is.finite(.lv_betabinomial_laplace(y, trials, mean, covariance, rep(1e-200, 3L))))
})

test_that("beta-binomial blocked CV checks native fits with whole-group heterogeneous trials", {
  skip_if_not_installed("tidyr")
  set.seed(121413L)
  n <- 28L
  labels <- paste0("u", seq_len(n))
  groups <- rep(seq_len(n), each = 2L)
  K <- 0.65^abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  phy <- t(chol(K)) %*% matrix(rnorm(n * 2L, sd = 0.7), ncol = 2L)
  tip <- matrix(rnorm(n * 2L, sd = 0.5), ncol = 2L)
  probability <- plogis((phy + tip)[groups, ])
  trials <- 10L + (row(probability) + col(probability)) %% 5L
  precision <- c(3, 5)[col(probability)]
  counts <- matrix(rbinom(length(trials), trials,
                          rbeta(length(trials), precision * probability, precision * (1 - probability))),
                   ncol = 2L)
  d <- data.frame(species = factor(labels[groups], levels = labels), y1 = counts[, 1L], y2 = counts[, 2L],
                  n1 = trials[, 1L], n2 = trials[, 2L])
  folds <- ifelse(groups <= n / 2, 1L, 2L)
  formula <- traits(first = cbind(y1, n1 - y1), second = cbind(y2, n2 - y2)) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE, d = "auto") +
    latent(0 + trait | species, unique = TRUE, d = "auto")
  result <- suppressMessages(select_lv(
    formula, d, unit = "species", cluster = "species", family = betabinomial(),
    ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = folds,
    control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_true(result$complete, info = paste(result$folds$message, collapse = "; "))
  expect_identical(result$folds$fold, 1:2)
  expect_equal(result$table$blocked_cv, -sum(result$folds$log_score))
  fit <- result$selected_fit
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_equal(nobs(fit), length(trials))
  expect_equal(attr(logLik(fit), "df"), 8L)
  expect_identical(fit$tmb_data$family_id_vec, rep(8L, length(trials)))
  expect_identical(fit$tmb_data$link_id_vec, rep(0L, length(trials)))
  expect_equal(fit$tmb_data$n_trials, as.vector(t(trials)))
  expect_equal(fit$tmb_data$y, as.vector(t(counts)))
  fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_betabinom"]
  expect_length(fitted_log, 2L)
  expect_equal(fit$report$phi_betabinom, unname(exp(fitted_log)))

  measured <- matrix(TRUE, nrow(trials), ncol(trials))
  measured[1L, 1L] <- measured[nrow(trials), 2L] <- FALSE
  masked <- transform(d, y1 = replace(y1, 1L, NA_integer_),
                      n2 = replace(n2, nrow(d), NA_integer_))
  masked_scores <- lapply(c("drop", "include"), function(response) {
    selected <- suppressMessages(select_lv(
      formula, masked, unit = "species", cluster = "species", family = betabinomial(),
      ranks = list(phy = 0L, tip = 0L), criterion = "blocked_cv", folds = folds,
      missing = miss_control(response = response), control = gllvmTMBcontrol(se = FALSE)
    ))
    expect_true(selected$complete, info = paste(selected$folds$message, collapse = " | "))
    expect_equal(selected$folds$n_train, rep(55L, 2L))
    expect_equal(selected$folds$n_held, rep(55L, 2L))
    expect_equal(selected$folds$groups_train, rep(14L, 2L))
    expect_equal(selected$folds$groups_held, rep(14L, 2L))
    expect_equal(selected$folds$trials_held, as.numeric(rowsum(rowSums(trials * measured), folds)))
    expect_equal(selected$folds$successes_held, as.numeric(rowsum(rowSums(counts * measured), folds)))
    expect_true(all(is.finite(selected$folds$log_score) & selected$folds$log_score < 0))
    fit <- selected$selected_fit
    expect_equal(nobs(fit), sum(measured))
    observed <- as.logical(fit$tmb_data$is_y_observed)
    expect_equal(fit$tmb_data$y[observed], as.vector(t(counts))[as.vector(t(measured))])
    expect_equal(fit$tmb_data$n_trials[observed], as.vector(t(trials))[as.vector(t(measured))])
    selected$folds$log_score
  })
  expect_equal(masked_scores[[1L]], masked_scores[[2L]], tolerance = 1e-7)
})

test_that("multi-trial binomial ranks use grouped cells under both missing-data modes", {
  skip_if_not_heavy()
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 40L
  labels <- paste0("u", seq_len(n))
  K <- 0.65 ^ abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(n)), c(0.6, -0.45, 0.35, 0.25, -0.2)) +
    tcrossprod(rnorm(n), c(0.3, 0.4, -0.5, 0.2, -0.35))
  trials <- matrix(12L + (row(eta) + col(eta)) %% 4L, nrow = n)
  counts <- matrix(rbinom(length(eta), trials, plogis(1.4 * eta)), nrow = n)
  colnames(counts) <- paste0("t", 1:5)
  failures <- trials - counts
  colnames(failures) <- paste0("f", 1:5)
  d <- data.frame(species = factor(labels, levels = labels), counts, failures)
  f <- traits(cbind(t1, f1), cbind(t2, f2), cbind(t3, f3), cbind(t4, f4), cbind(t5, f5)) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(d, ranks, response = "drop") suppressMessages(.lv_select_structured(
    f, d, ranks, "bic", "species", family = stats::binomial(), cluster = "species",
    control = gllvmTMBcontrol(se = FALSE), missing = miss_control(response = response)))
  complete <- run(d, list(phy = 0:2, tip = 1:2))
  expect_true(complete$complete, info = paste(complete$table$message, collapse = "; "))
  expect_equal(complete$table$nobs, rep(200, 6))
  expect_equal(complete$table$npar, c(20, 24, 25, 29, 29, 33))
  expect_identical(complete$selected_ranks, list(phy = 1L, tip = 1L))
  expect_equal(complete$table$bic, -2 * complete$table$loglik + log(200) * complete$table$npar)
  d$t1[2L] <- NA
  d$t2[3L] <- d$f2[3L] <- 0
  dropped <- run(d, list(phy = 1L, tip = 1L))
  included <- run(d, list(phy = 1L, tip = 1L), response = "include")
  expect_true(dropped$complete)
  expect_true(included$complete)
  expect_equal(dropped$table$nobs, 198)
  expect_equal(included$table$nobs, 198)
  expect_equal(included$table$loglik, dropped$table$loglik)
})

test_that("Poisson structured ranks compare the same observed cells", {
  skip_if_not_heavy()
  set.seed(181)
  n <- 40L
  p <- 5L
  labels <- paste0("u", seq_len(n))
  K <- 0.65 ^ abs(outer(seq_len(n), seq_len(n), "-"))
  dimnames(K) <- list(labels, labels)
  phy_loading <- c(0.6, -0.45, 0.35, 0.25, -0.2)
  tip_loading <- c(0.3, 0.4, -0.5, 0.2, -0.35)
  eta <- tcrossprod(drop(t(chol(K)) %*% rnorm(n)), phy_loading) +
    tcrossprod(rnorm(n), tip_loading)
  counts <- matrix(rpois(n * p, exp(1.7 + eta)), n, p,
                   dimnames = list(NULL, paste0("t", seq_len(p))))
  data <- data.frame(species = factor(labels, levels = labels), counts)
  formula <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | species, vcv = K, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  result <- suppressMessages(.lv_select_structured(
    formula, data, list(phy = 0:2, tip = 1:2), "bic", "species",
    cluster = "species", family = stats::poisson(), control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_true(result$complete)
  expect_equal(result$table$nobs, rep(n * p, 6L))
  expect_equal(result$table$npar, c(20, 24, 25, 29, 29, 33))
  expect_equal(result$table$bic, -2 * result$table$loglik + log(n*p) * result$table$npar)
  expect_equal(result$table$bic[result$winner], min(result$table$bic))
  expect_equal(BIC(result$selected_fit), result$table$bic[result$winner])
})

test_that("named count blocked kernels apply the ridge before expanding repeated rows", {
  groups <- c("g2", "g1", "g3")
  data <- data.frame(group = factor(rep(groups, each = 2L)),
                     t1 = 1:6, t2 = 2:7, t3 = 3:8)
  levels <- sort(groups)
  left <- matrix(c(1, .35, .12, .35, 1, .27, .12, .27, 1), 3L,
                 dimnames = list(levels, levels))
  right <- matrix(c(1, .11, .23, .11, 1, .31, .23, .31, 1), 3L,
                  dimnames = list(levels, levels))
  formula <- traits(t1, t2, t3) ~ 1 +
    kernel_latent(group, K = left, name = "left", unique = TRUE) +
    kernel_latent(group, K = right, name = "right", unique = TRUE)
  terms <- .lv_rank_terms(formula, 3L)
  grid <- list(left = 0:1, right = 0:1)
  kernels <- .lv_named_blocked_kernels(formula, terms, grid, data, "group",
                                       list(cluster = "group"), grouped_counts = TRUE)

  poisson <- .lv_named_blocked_kernels(formula, terms, grid, data, "group",
                                        list(cluster = "group"), poisson = TRUE, grouped_counts = TRUE)
  expect_identical(poisson, kernels)
  expect_identical(rownames(kernels$left), groups)
  expect_equal(kernels$left, left[groups, groups] + diag(1e-8, 3L), tolerance = 1e-14)
  expect_equal(kernels$right, right[groups, groups] + diag(1e-8, 3L), tolerance = 1e-14)
  expanded <- kernels$left[as.character(data$group), as.character(data$group)]
  expect_equal(expanded[1L, 2L], 1 + 1e-8, tolerance = 1e-14)
  expect_error(.lv_named_blocked_kernels(formula, terms, grid, data, "group",
                                         list(cluster = "group"), poisson = TRUE),
               "one row per unit")
  expect_error(.lv_named_blocked_kernels(formula, terms, list(left = 0:2, right = 0:1),
                                         data, "group", list(cluster = "group"), grouped_counts = TRUE),
               "ranks zero or one")
})
