## Missing trait cells: Poisson, two shared factors, free unique variances.
## An unobserved cell integrates to one, so it leaves the likelihood.

scattered <- function(n, p, rows) {
  gone <- matrix(FALSE, n, p)
  gone[rows] <- TRUE
  gone
}

test_that("the likelihood with missing cells agrees with fixed-grid integration", {
  skip_on_cran()
  panel <- nested_panel(201, 6L, 5L, 2L)
  shift <- matrix(seq(-0.5, 0.5, length.out = 30L), 6L)
  panel$data$offset_vec <- shift[cbind(panel$data$site_id, panel$data$trait_id) + 1L]
  # Site 4 is empty, site 5 has one trait.
  gone <- scattered(6L, 5L, c(1, 8, 15, 27, 4 + 6 * (0:4), 5 + 6 * (0:3)))
  some <- nested_without(panel, gone)
  value <- nested_problem(some, 15L)$evaluate(some$par)$value
  parts <- vapply(c(1:3, 5:6), function(i) nested_reference(some$Y[i, , drop = FALSE],
    some$beta + shift[i, ], some$Lam, some$sd), numeric(1))
  expect_lt(abs(value + sum(parts)), 1e-6)
})

test_that("the slopes with missing cells track central differences", {
  panel <- nested_without(nested_panel(202, 15L, 5L, 2L), scattered(15L, 5L, seq(2, 75, by = 5)))
  problem <- nested_problem(panel, 15L)
  expect_lt(max(abs(problem$evaluate(panel$par, TRUE)$gradient -
                      .aghq_nested_central(problem, panel$par))), 1e-4)
})

test_that("an unobserved row never reaches the likelihood, whatever it holds", {
  panel <- nested_panel(203, 12L, 5L, 2L)
  gone <- scattered(12L, 5L, c(3, 20, 41))
  deleted <- nested_without(panel, gone)
  masked <- panel
  hidden <- which(gone[cbind(panel$data$site_id, panel$data$trait_id) + 1L])
  masked$data$is_y_observed <- rep(1L, 60L)
  masked$data$is_y_observed[hidden] <- 0L
  masked$data$y[hidden] <- c(0, 1e6, NA)
  masked$data$X_fix[hidden, ] <- 1e4
  masked$data$offset_vec[hidden] <- c(900, -900, NA)
  expect_identical(nested_problem(masked, 9L)$evaluate(panel$par, TRUE)$value,
                   nested_problem(deleted, 9L)$evaluate(panel$par, TRUE)$value)
  # A second, unobserved row for an observed cell does not overwrite it.
  twice <- panel
  again <- c(seq_len(60L), 7L)
  for (name in c("site_id", "trait_id", "y", "n_trials", "offset_vec")) {
    twice$data[[name]] <- twice$data[[name]][again]
  }
  twice$data$X_fix <- twice$data$X_fix[again, ]
  twice$data$y[61L] <- 99
  twice$data$is_y_observed <- c(rep(1L, 60L), 0L)
  expect_identical(nested_problem(twice, 9L)$evaluate(panel$par)$value,
                   nested_problem(panel, 9L)$evaluate(panel$par)$value)
  # Large SDs at trial points of the optimiser.
  wide <- deleted$par
  wide[names(wide) == "theta_diag_B"] <- 200
  expect_true(is.finite(nested_problem(deleted, 9L)$evaluate(wide, TRUE)$value))
})

test_that("chunks and empty sites do not change the value", {
  panel <- nested_without(nested_panel(204, 400L, 5L, 2L), {
    withr::local_seed(1)
    gone <- matrix(stats::runif(2000) < 0.3, 400L)
    gone[7L, ] <- TRUE
    gone
  })
  # Nine nodes and five traits give 548 sites a chunk, 15 nodes 118.
  whole <- nested_problem(panel, 15L)$evaluate(panel$par, TRUE)
  keep <- function(sites) {
    part <- nested_without(panel, is.na(panel$Y) | !(seq_len(400L) %in% sites))
    nested_problem(part, 15L)$evaluate(part$par, TRUE)
  }
  one <- keep(1:200)
  two <- keep(201:400)
  expect_equal(whole$value, one$value + two$value, tolerance = 1e-12)
  expect_equal(whole$gradient, one$gradient + two$gradient, tolerance = 1e-9)
  empty <- nested_without(panel, matrix(TRUE, 400L, 5L))
  expect_lt(abs(nested_problem(empty, 9L)$evaluate(empty$par)$value), 1e-8)
})

test_that("a deleted row and a missing response give the same fit", {
  skip_on_cran()
  data <- nested_long(nested_panel(205, 60L, 5L, 2L))
  gone <- withr::with_seed(2, sample(300L, 45L))
  deleted <- nested_call(data[-gone, ], 2L)
  blank <- data
  blank$y[gone] <- NA
  dropped <- suppressWarnings(nested_call(blank, 2L))
  formula <- y ~ 0 + trait + latent(0 + trait | site, d = 2)
  included <- suppressWarnings(suppressMessages(gllvmTMB(formula, blank, unit = "site",
    family = stats::poisson(), missing = miss_control(response = "include"),
    control = gllvmTMBcontrol(aghq = 9L, se = FALSE))))
  for (fit in list(deleted, dropped, included)) {
    expect_true(fit$aghq$used)
    expect_true(fit$aghq$converged)
    expect_identical(fit$aghq$n_cells_missing, 45L)
    expect_equal(attr(logLik(fit), "nobs"), 255)
  }
  same <- function(fit) {
    expect_equal(as.numeric(logLik(fit)), as.numeric(logLik(deleted)), tolerance = 1e-7)
    expect_equal(unname(fit$opt$par[1:5]), unname(deleted$opt$par[1:5]), tolerance = 1e-3)
    expect_equal(tcrossprod(fit$report$Lambda_B), tcrossprod(deleted$report$Lambda_B),
                 tolerance = 5e-3, ignore_attr = TRUE)
  }
  same(dropped)
  same(included)
  # The reported log-likelihood is the integral at the reported estimates.
  Y <- matrix(blank$y, 60L)
  par <- deleted$opt$par
  truth <- nested_reference(Y, unname(par[names(par) == "b_fix"]), deleted$report$Lambda_B,
    exp(unname(par[names(par) == "theta_diag_B"])), n_z = 141L, n_u = 201L)
  expect_lt(abs(truth - as.numeric(logLik(deleted))), 2e-3)
})

test_that("missing cells are declined outside Poisson with two factors", {
  skip_on_cran()
  data <- nested_long(nested_panel(206, 30L, 6L, 1L))
  reason <- function(...) suppressWarnings(nested_call(...))$aghq
  for (rank in c(1L, 3L)) {
    out <- reason(data[-3L, ], rank)
    expect_false(out$used)
    expect_match(out$reason, "missing cells .* two factors")
  }
  counts <- transform(data, y = pmin(y, 5), size = 5)
  expect_match(reason(counts[-3L, ], 2L, stats::binomial())$reason, "missing cells .* two factors")
})

test_that("a pattern that cannot be estimated is declined and names the trait", {
  pattern <- function(gone, ...) .aghq_nested_pattern(!gone, 2L, letters[seq_len(ncol(gone))], ...)
  # Blocks of 20 sites; `blocks[[i]]` lists the traits seen in block i.
  blocked <- function(p, blocks) {
    gone <- matrix(TRUE, 20L * length(blocks), p)
    for (i in seq_along(blocks)) gone[20L * (i - 1L) + 1:20, blocks[[i]]] <- FALSE
    gone
  }
  expect_null(pattern(matrix(FALSE, 40L, 5L))$reason)
  # Five traits: one unseen pair can be estimated, two cannot.
  expect_null(pattern(blocked(5L, list(1:4, 2:5)))$reason)
  expect_match(pattern(blocked(5L, list(1:3, 2:5)))$reason, "pairs of traits")
  # A trait with one partner is named. A trait with no data is too.
  expect_match(pattern(blocked(6L, list(1:5, 5:6)))$reason, "trait f")
  expect_match(pattern(blocked(6L, list(1:5)))$reason, "trait f")
  # Two groups of three seen only across groups, plus two pairs: 11 pairs, every
  # trait has two partners or more, and the loadings are still not determined.
  cross <- c(unlist(lapply(1:3, function(i) lapply(4:6, function(j) c(i, j))), recursive = FALSE),
             list(1:2, 4:5))
  expect_match(pattern(blocked(6L, cross))$reason, "pairs of traits")
  # Pairs seen at too few sites do not count.
  thin <- blocked(5L, list(1:4, 2:5))
  expect_match(pattern(thin, min_shared = 21L)$reason, "trait a|pairs of traits")
  # Unseen pairs 12, 13, 24, 34: full rank, but two solutions exist.
  pairs <- utils::combn(6L, 2L, simplify = FALSE)
  unseen <- list(c(1, 2), c(1, 3), c(2, 4), c(3, 4))
  ring <- pattern(blocked(6L, Filter(function(q) !any(vapply(unseen, function(u) all(u == q), NA)), pairs)))
  expect_null(ring$reason)
  expect_match(ring$caution, "more than one")
  expect_null(pattern(blocked(6L, list(1:5, 2:6)))$caution)
  # The user's random stream is untouched.
  withr::local_seed(3)
  before <- .Random.seed
  pattern(blocked(5L, list(1:4, 2:5)))
  expect_identical(.Random.seed, before)
})

test_that("a declined pattern keeps the Laplace fit and says why", {
  skip_on_cran()
  data <- nested_long(nested_panel(207, 60L, 5L, 2L))
  row <- as.integer(data$site)
  # t5 is seen with t4 only.
  few <- data[!(row <= 30 & data$trait == "t5") & !(row > 30 & data$trait %in% c("t1", "t2", "t3")), ]
  fit <- suppressWarnings(nested_call(few, 2L))
  expect_false(fit$aghq$used)
  expect_match(fit$aghq$reason, "trait t5")
})
