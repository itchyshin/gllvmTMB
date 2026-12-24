delta_restart_fixture <- function(mask = c("original", "alternate")) {
  mask <- match.arg(mask)
  data <- read.csv(system.file("extdata", "structured-rank-delta-gamma.csv", package = "gllvmTMB"))
  K <- as.matrix(read.csv(system.file("extdata", "structured-rank-delta-kernel.csv", package = "gllvmTMB"),
                          row.names = 1, check.names = FALSE))
  shift <- if (mask == "alternate") 2L else 0L
  for (fold in sort(unique(data$fold))) {
    rows <- which(data$fold == fold)
    data$t1[rows[1L + shift]] <- NA_real_
    data$t3[rows[2L + shift]] <- NA_real_
  }
  formula <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  list(data = data, formula = formula, K = K)
}

delta_restart_select <- function(fixture, ..., ranks = list(phy = 0:1, tip = 0:1)) {
  select_lv(fixture$formula, fixture$data, unit = "group", cluster = "group",
            family = delta_gamma(), ranks = ranks, criterion = "blocked_cv",
            folds = fixture$data$fold, control = gllvmTMBcontrol(se = FALSE), ...)
}

test_that("delta restarts refuse bad values and unsupported settings", {
  expect_error(select_lv(NULL, NULL, delta_restarts = NA), "TRUE or FALSE")
  expect_error(select_lv(NULL, NULL, delta_restarts = "yes"), "TRUE or FALSE")
  expect_error(select_lv(NULL, NULL, delta_restarts = c(TRUE, TRUE)), "TRUE or FALSE")
  expect_error(gllvmTMB(NULL, NULL, delta_restarts = NA), "TRUE or FALSE")
  expect_error(select_lv(NULL, NULL, delta_restarts = TRUE), "requires candidate ranks")
  expect_error(select_lv(NULL, NULL, delta_restarts = TRUE, count_restarts = TRUE), "only one")
  expect_error(select_lv(NULL, NULL, delta_restarts = TRUE, nb1_restarts = TRUE), "only one")

  fixture <- delta_restart_fixture()
  expect_error(select_lv(fixture$formula, fixture$data, unit = "group", cluster = "group",
                         family = delta_lognormal(), ranks = list(phy = 0:1, tip = 0:1),
                         criterion = "blocked_cv", folds = fixture$data$fold,
                         delta_restarts = TRUE), "requires delta Gamma with blocked CV")
  expect_error(select_lv(fixture$formula, fixture$data, unit = "group", cluster = "group",
                         family = delta_gamma(), ranks = list(phy = 0:1, tip = 0:1),
                         criterion = "bic", delta_restarts = TRUE),
               "requires delta Gamma with blocked CV")
  expect_error(select_lv(fixture$formula, fixture$data, unit = "group", cluster = "group",
                         family = stats::gaussian(), ranks = list(phy = 0:1, tip = 0:1),
                         criterion = "blocked_cv", folds = fixture$data$fold,
                         delta_restarts = TRUE), "requires delta Gamma with blocked CV")
  complete <- fixture
  complete$data <- read.csv(system.file("extdata", "structured-rank-delta-gamma.csv", package = "gllvmTMB"))
  expect_error(delta_restart_select(complete, delta_restarts = TRUE), "at least one missing response cell")
  expect_error(delta_restart_select(fixture, delta_restarts = TRUE, ranks = list(phy = 0:2, tip = 0:1)),
               "ranks zero or one|free coordinates")
  expect_error(delta_restart_select(fixture, delta_restarts = TRUE, ranks = list(phy = 0:1)),
               "at least one missing response cell")
  expect_error(select_lv(fixture$formula, fixture$data, unit = "group", cluster = "group",
                         family = delta_gamma(), ranks = list(phy = 0:1, tip = 0:1),
                         criterion = "blocked_cv", folds = fixture$data$fold,
                         control = gllvmTMBcontrol(se = FALSE, optimizer = "optim"),
                         delta_restarts = TRUE),
               "requires the default nlminb optimizer")
  no_intercept <- fixture
  no_intercept$formula <- traits(t1, t2, t3) ~ 0 +
    phylo_latent(0 + trait | group, vcv = fixture$K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  expect_error(delta_restart_select(no_intercept, delta_restarts = TRUE), "trait intercepts")
  no_unique <- fixture
  no_unique$formula <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | group, vcv = fixture$K, unique = FALSE) +
    latent(0 + trait | group, unique = TRUE)
  expect_error(delta_restart_select(no_unique, delta_restarts = TRUE),
               "at least one missing response cell|Delta Gamma rank selection needs")
})

test_that("delta restarts off leaves the selector unchanged", {
  skip_on_cran()
  fixture <- delta_restart_fixture("original")
  grid <- list(phy = 1L, tip = 0L)
  default <- delta_restart_select(fixture, ranks = grid)
  explicit <- delta_restart_select(fixture, ranks = grid, delta_restarts = FALSE)
  expect_identical(explicit$table, default$table)
  expect_identical(explicit$folds, default$folds)
  expect_identical(explicit$selected_ranks, default$selected_ranks)
  expect_null(default$restart_attempts)
  expect_null(explicit$restart_attempts)
  # The comparison above runs one code path twice, so it cannot catch a changed default.
  # These numbers come from the selector before delta_restarts existed (R 4.6, default
  # optimizer), on the same fixture, first pattern of omitted cells and rank (1, 0) grid.
  expect_lt(abs(default$table$blocked_cv - 550.6469071222), 1e-6)
  fold4 <- default$folds[default$folds$fold == 4, ]
  expect_lt(abs(fold4$log_score - (-134.728182674384)), 1e-6)
})

test_that("delta restarts record every attempt for the rank (1, 0) training folds only", {
  skip_on_cran()
  fixture <- delta_restart_fixture("original")
  result <- delta_restart_select(fixture, delta_restarts = TRUE)
  attempts <- result$restart_attempts
  expect_length(attempts, 4L)
  expect_setequal(vapply(attempts, function(x) x$fold, numeric(1L)), 1:4)
  for (entry in attempts) {
    expect_identical(unlist(entry$ranks), c(phy = 1L, tip = 0L))
    expect_named(entry$attempts, c("native", "transferred_0.7", "transferred_1"))
    expect_true(entry$chosen_start %in% names(entry$attempts))
    expect_true(entry$attempts[[entry$chosen_start]]$eligible)
    # The kept fit never has a lower training likelihood than the native fit.
    logliks <- vapply(entry$attempts, function(x) x$loglik, numeric(1L))
    expect_gte(logliks[[entry$chosen_start]], logliks[["native"]] - 1e-8)
    expect_identical(entry$observations, 318L)
  }
})

test_that("the automatic fit route forwards delta_restarts", {
  skip_on_cran()
  fixture <- delta_restart_fixture("original")
  grid <- list(phy = 1L, tip = 0L)
  selected <- delta_restart_select(fixture, ranks = grid, delta_restarts = TRUE)
  fit <- gllvmTMB(fixture$formula, fixture$data, unit = "group", cluster = "group",
                  family = delta_gamma(), rank_candidates = grid, rank_criterion = "blocked_cv",
                  rank_folds = fixture$data$fold, control = gllvmTMBcontrol(se = FALSE),
                  delta_restarts = TRUE, silent = TRUE)
  expect_identical(fit$select_lv$table, selected$table)
  expect_identical(vapply(fit$select_lv$restart_attempts, function(x) x$chosen_start, character(1L)),
                   vapply(selected$restart_attempts, function(x) x$chosen_start, character(1L)))
  expect_error(gllvmTMB(fixture$formula, fixture$data, unit = "group", cluster = "group",
                        family = delta_gamma(), delta_restarts = TRUE),
               "requires candidate ranks with blocked CV")
})

test_that("delta restarts reach the better training optimum in the decisive fold", {
  skip_on_cran()
  result <- delta_restart_select(delta_restart_fixture("original"), ranks = list(phy = 1L, tip = 0L),
                                 delta_restarts = TRUE)
  fold4 <- Filter(function(x) x$fold == 4L, result$restart_attempts)[[1L]]
  expect_false(identical(fold4$chosen_start, "native"))
  expect_gt(fold4$attempts[[fold4$chosen_start]]$loglik - fold4$attempts$native$loglik, 1)
})

test_that("delta restarts agree with the recorded GLLVModels.jl selector on both masks", {
  skip_on_cran()
  # Blocked-CV scores from GLLVModels.jl with delta_restarts = true, on the same
  # fixture, folds and omitted cells. Rows are phy, tip = (0,0), (0,1), (1,0), (1,1).
  reference <- list(
    original = c(551.5364976437615, 555.5607191031761, 552.1083683382884, 551.8003914558989),
    alternate = c(550.9931899251993, 554.3731868704526, 552.0731085430422, 553.4513106745171)
  )
  for (mask in names(reference)) {
    result <- delta_restart_select(delta_restart_fixture(mask), delta_restarts = TRUE)
    expect_true(result$complete)
    table <- result$table[order(result$table$phy, result$table$tip), ]
    # The largest recorded gap is 0.047, one near-flat training fit in one fold.
    expect_lt(max(abs(table$blocked_cv - reference[[mask]])), 0.1)
    expect_identical(unlist(result$selected_ranks), c(phy = 0L, tip = 0L))
  }
})

test_that("the replacement rule and the fold 3 choices are pinned", {
  skip_on_cran()
  # The documented rule: an attempt replaces the kept fit only if it is eligible and its
  # training log likelihood is higher by more than 1e-8. Recomputed here from the recorded
  # attempts, so a changed threshold or a dropped eligibility check changes the choice.
  rule <- function(attempts) {
    chosen <- if (isTRUE(attempts$native$eligible)) "native"
    best <- if (isTRUE(attempts$native$eligible)) attempts$native$loglik else -Inf
    for (label in c("transferred_0.7", "transferred_1")) {
      a <- attempts[[label]]
      if (isTRUE(a$eligible) && is.finite(a$loglik) && a$loglik > best + 1e-8) {
        best <- a$loglik
        chosen <- label
      }
    }
    chosen
  }
  grid <- list(phy = 1L, tip = 0L)
  by_fold <- function(result, fold) Filter(function(x) x$fold == fold, result$restart_attempts)[[1L]]
  original <- delta_restart_select(delta_restart_fixture("original"), ranks = grid, delta_restarts = TRUE)
  alternate <- delta_restart_select(delta_restart_fixture("alternate"), ranks = grid, delta_restarts = TRUE)
  for (result in list(original, alternate)) {
    for (entry in result$restart_attempts) {
      expect_identical(entry$chosen_start, rule(entry$attempts))
    }
  }
  # Original mask, fold 3: no restart beats the native fit, so the native fit is kept.
  fold3 <- by_fold(original, 3L)
  expect_identical(fold3$chosen_start, "native")
  expect_lt(abs(fold3$attempts$native$loglik - (-405.61402)), 1e-4)
  # Alternate mask, fold 3: transferred_0.7 has a higher training likelihood than the
  # native fit by far more than 1e-8 (about 1.5e-6) but is not eligible, so it is not used.
  fold3 <- by_fold(alternate, 3L)
  expect_identical(fold3$chosen_start, "native")
  expect_false(fold3$attempts$transferred_0.7$eligible)
  expect_gt(fold3$attempts$transferred_0.7$loglik, fold3$attempts$native$loglik + 1e-8)
  expect_lt(abs(fold3$attempts$native$loglik - (-401.59674)), 1e-4)
  # The held score of the (1, 0) cell with the restart on. R values from this fixture; the
  # recorded Julia values are 552.10837 and 552.07311, and the cells differ in fold 3 only.
  cell <- function(result) result$table$blocked_cv[result$table$phy == 1L & result$table$tip == 0L]
  expect_lt(abs(cell(original) - 552.0614626), 1e-4)
  expect_lt(abs(cell(alternate) - 552.0733052), 1e-4)
})

test_that("delta restarts give the copied-row warning once for the whole selection", {
  skip_on_cran()
  fixture <- delta_restart_fixture("original")
  # Report a copied row in every check, so each fit that skips the once-only
  # wrapper adds a warning.
  local_mocked_bindings(.gllvmTMB_exact_copy_rows = function(...) 2L)
  n_warnings <- 0L
  selected <- withCallingHandlers(
    suppressMessages(delta_restart_select(fixture, delta_restarts = TRUE, ranks = list(phy = 1L, tip = 0L))),
    gllvmTMB_exact_copy_rows = function(w) {
      n_warnings <<- n_warnings + 1L
      invokeRestart("muffleWarning")
    }
  )
  expect_gt(length(selected$restart_attempts), 0L)
  expect_identical(n_warnings, 1L)
})
