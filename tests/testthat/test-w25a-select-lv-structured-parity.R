test_that("structured controls fail before any candidate is evaluated", {
  grid <- data.frame(tip = 0:1)
  called <- FALSE
  fit <- function(...) {
    called <<- TRUE
    list(loglik = -1, npar = 1, nobs = 8, converged = TRUE)
  }
  select <- function(criterion = "bic", tol = 0, sites = 4) {
    .lv_select_rank_grid(grid, fit, 8, sites, criterion, tol)
  }
  for (tol in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, -1, TRUE,
                   "0", c(0, 1))) {
    expect_error(select(tol = tol), "tie_atol")
    expect_error(.lv_select_blocked_grid(grid, 1:2, matrix(TRUE, 2, 2),
                                         fit, fit, tol), "tie_atol")
  }
  for (criterion in list(NULL, NA_character_, 1, "", "aicc", "blocked_cv",
                         "status", c("bic", "aic"), matrix("bic"))) {
    expect_error(select(criterion), "criterion")
  }
  expect_error(select("bic_sites", sites = NA_integer_), "positive site count")
  expect_error(.lv_select_structured(NULL, NULL, list(), "unknown", NULL), "should be one of")
  expect_error(.lv_select_structured(NULL, NULL, list(), "blocked_cv", NULL,
                                     tie_atol = Inf), "absolute tolerance")
  expect_false(called)
  for (criterion in c("aic", "bic", "bic_sites")) {
    expect_identical(select(criterion)$winner, 1L)
  }
  expect_true(select("bic", sites = NA_integer_)$complete)
})

test_that("candidate limits apply to the product before expansion", {
  f <- traits(a, b, c) ~ phylo_latent(1 | site, vcv = K, unique = TRUE) +
    latent(1 | site, unique = TRUE)
  terms <- .lv_rank_terms(f, 3L)
  ranks <- list(tip = 1:0, phy = 1:0)
  build <- function(limit) .lv_rank_grid(ranks, terms, 3L, limit)
  for (limit in list(NULL, NA_real_, NaN, -Inf, 0, -1, "4", TRUE,
                     numeric(), 4:5)) {
    expect_error(build(limit), "at least 1, or Inf")
  }
  # A fractional limit of at least 1 is a working upper bound.
  expect_identical(build(4.5), build(Inf))
  expect_error(build(3), "exceeds max_candidates")
  expect_identical(build(4), build(Inf))
  expect_identical(build(4), .lv_rank_grid(list(0:1, 0:1), terms, 3L))
  expect_identical(names(build(4)), c("phy", "tip"))
  expect_identical(build(4)$phy, c(0L, 0L, 1L, 1L))
  expect_identical(build(4)$tip, c(0L, 1L, 0L, 1L))
  many <- rep(terms["tip"], 32L)
  names(many) <- paste0("source", seq_along(many))
  expect_error(.lv_rank_grid(rep(list(0:1), 32L), many, 3L), "integer indexing")
})

test_that("trait and rank bounds are checked before arithmetic and rewriting", {
  f <- traits(a, b, c) ~ latent(1 | site, d = "auto", unique = TRUE)
  terms <- .lv_rank_terms(f, 3L)
  for (n in list(NULL, NA_integer_, NaN, -1, 1.1, Inf, 2^31, TRUE, "3", 1:2, matrix(3))) {
    expect_error(.lv_rank_terms(f, n), "ntraits")
    expect_error(.lv_auto_rank_candidates(terms, f, n), "ntraits")
    expect_error(.lv_rank_grid(list(tip = 1), terms, n), "ntraits")
  }
  for (rank in list(NULL, integer(), NA_integer_, NaN, Inf, -1, 0.1, 4, TRUE,
                    "1", matrix(1), c(1, 1), c(0, NA))) {
    expect_error(.lv_rank_grid(list(tip = rank), terms, 3), "Invalid candidate")
    expect_error(.lv_rank_formula(f, terms, list(tip = rank)), "configuration")
  }
  for (ranks in list(list(), list(other = 1), list(tip = 1, tip = 0),
                     list(1, 2), stats::setNames(list(1), NA_character_))) {
    expect_error(.lv_rank_grid(ranks, terms, 3), "list|positional")
  }
  expect_error(.lv_rank_grid(list(tip = 2), terms, 3), "more free coordinates")
  expect_error(.lv_rank_formula(f, terms, list(other = 1)), "configuration")
  expect_identical(.lv_rank_formula(f, terms, list(tip = 0))[[3L]][[1L]], quote(indep))
  expect_identical(.lv_rank_formula(f, terms, list(tip = 1L))[[3L]]$d, 1L)
  expect_error(.lv_rank_terms(~ latent(1 | site), 3), "two-sided")
  expect_error(.lv_rank_terms(y ~ latent(1 | site) + latent(1 | group), 3), "unique")
})

test_that("automatic searches respect diagonal constraints and the five rank cap", {
  f <- traits(a, b, c) ~ phylo_latent(1 | site, vcv = K, d = "auto", unique = FALSE) +
    latent(1 | site, d = "auto", unique = TRUE)
  terms <- .lv_rank_terms(f, 3L)
  expect_identical(.lv_rank_groups(terms), c("site", "site"))
  expect_equal(.lv_auto_rank_candidates(terms, f, 3L), list(phy = 1:2, tip = 0:1))
  expect_error(.lv_rank_grid(list(phy = 0), terms, 3L), "trait-specific variances")
  large <- .lv_rank_terms(f, 100000L)
  expect_equal(.lv_auto_rank_candidates(large, f, 100000L), list(phy = 1:5, tip = 0:5))
  expect_identical(.lv_rank_grid(list(phy = 100000L), large, 100000L)$phy, 100000L)
})

test_that("both selectors reject malformed grids before scoring", {
  for (grid in list(NULL, list(tip = 1), data.frame(), data.frame(tip = integer()),
                    data.frame(tip = c(0, NA)), data.frame(tip = 1.5),
                    data.frame(tip = -1), data.frame(tip = TRUE), data.frame(tip = Inf),
                    data.frame(tip = c(1, 1)), data.frame(status = 1),
                    data.frame(a = 1, a = 2, check.names = FALSE))) {
    expect_error(.lv_select_rank_grid(grid, NULL, 4, 2, "bic", 0), "Invalid rank grid")
    expect_error(.lv_select_blocked_grid(grid, 1:2, matrix(TRUE, 2, 2),
                                         NULL, NULL, 0), "Invalid rank grid")
  }
})

test_that("ties prefer smaller totals then lexicographic ranks in source order", {
  grid <- data.frame(phy = c(1L, 1L, 0L), tip = c(1L, 0L, 1L))
  fit <- function(x) {
    list(loglik = -10 + x$phy / 4, npar = 2L, nobs = 8L, converged = TRUE, fit = x)
  }
  exact <- .lv_select_rank_grid(grid, fit, 8, 4, "aic", 0)
  expect_identical(exact$ties, 1:2)
  expect_identical(exact$winner, 2L)
  near <- .lv_select_rank_grid(grid, fit, 8, 4, "aic", 0.5)
  expect_identical(near$ties, 1:3)
  expect_identical(near$selected_ranks, list(phy = 0L, tip = 1L))
  cv <- .lv_select_blocked_grid(grid, 1:2, matrix(TRUE, 2, 2),
                                function(x, training) -1, fit, 0)
  expect_identical(cv$selected_ranks, near$selected_ranks)
})

test_that("a source named sep does not mask incomplete grid warnings", {
  fit <- function(x) {
    list(loglik = -10, npar = 2L, nobs = 8L, converged = x$sep == 0, fit = x)
  }
  expect_warning(out <- .lv_select_rank_grid(data.frame(sep = 0:1), fit, 8, 4, "bic", 0),
                 class = "gllvmTMB_select_lv_provisional")
  expect_true(out$provisional)
  expect_identical(out$selected_ranks, list(sep = 0L))
})
