test_that("nested AGHQ kernels have the right density and derivatives", {
  eta <- seq(-8, 8, by = 0.5)
  h <- 1e-4
  check <- function(kernel, y, size, density) {
    y <- rep(y, length(eta))
    size <- rep(size, length(eta))
    slope <- function(f) (f(y, eta + h, size) - f(y, eta - h, size)) / (2 * h)
    c(density = max(abs(kernel$base(y, size) + kernel$core(y, eta, size) - density)),
      d1 = max(abs(kernel$d1(y, eta, size) - slope(kernel$core))),
      d2 = max(abs(kernel$d2(y, eta, size) - slope(kernel$d1))),
      concave = max(0, kernel$d2(y, eta, size)))
  }
  k <- .aghq_nested_kernels
  for (y in c(0, 3, 40)) {
    expect_lt(max(check(k$poisson_log, y, 1, stats::dpois(y, exp(eta), log = TRUE))), 1e-4)
  }
  for (y in c(0, 4, 10)) {
    expect_lt(max(check(k$binomial_logit, y, 10,
      stats::dbinom(y, 10, stats::plogis(eta), log = TRUE))), 1e-6)
  }
  broken <- k$poisson_log
  broken$d1 <- function(y, eta, size) y + exp(eta)
  expect_gt(check(broken, 3, 1, stats::dpois(3, exp(eta), log = TRUE))[["d1"]], 1)
})

test_that("nested AGHQ agrees with the shipped rank-one Poisson objective", {
  panel <- nested_panel(1, 30L, 4L, 1L)
  shipped <- .aghq_poisson_unique_objective(panel$data, panel$par,
                                            .gllvmTMB_aghq_grid(1L, 15L))
  log_scale <- panel$par
  diagonal <- names(log_scale) == "theta_diag_B"
  log_scale[diagonal] <- log(log_scale[diagonal])
  expect_lt(abs(nested_problem(panel, 15L)$evaluate(panel$par)$value -
                  shipped(log_scale)), 1e-8)
})

test_that("nested AGHQ agrees with fixed-grid integration at ranks two and three", {
  skip_on_cran()
  gap <- function(panel, ...) {
    abs(nested_problem(panel, 15L)$evaluate(panel$par)$value +
          nested_reference(panel$Y, panel$beta, panel$Lam, panel$sd, panel$size,
                           panel$family, ...))
  }
  expect_lt(gap(nested_panel(11, 5L, 5L, 2L)), 1e-6)
  expect_lt(gap(nested_panel(12, 5L, 5L, 2L, "binomial")), 1e-6)
  expect_lt(gap(nested_panel(13, 5L, 5L, 2L, sd = c(0, 0.5, 0, 0.3, 0.6))), 1e-6)
  expect_lt(gap(nested_panel(21, 2L, 6L, 3L), n_z = 39L, n_u = 91L), 1e-5)
})

test_that("nested AGHQ respects its structural limits", {
  two <- nested_panel(31, 20L, 5L, 2L)
  Lam <- two$Lam
  Lam[, 2L] <- 0
  slot <- nested_problem(two, 9L)$slot
  par_two <- two$par
  par_two[names(par_two) == "theta_rr_B"] <- Lam[slot]
  one <- two
  one$Lam <- Lam[, 1L, drop = FALSE]
  one$par <- c(two$par[names(two$par) == "b_fix"],
               stats::setNames(Lam[, 1L], rep("theta_rr_B", 5L)),
               two$par[names(two$par) == "theta_diag_B"])
  expect_equal(nested_problem(two, 9L)$evaluate(par_two)$value,
               nested_problem(one, 9L)$evaluate(one$par)$value, tolerance = 1e-10)
  # A sign flip of one shared score leaves the likelihood alone.
  flipped <- two$par
  second <- which(names(flipped) == "theta_rr_B")[slot[, 2L] == 2L]
  flipped[second] <- -flipped[second]
  expect_equal(nested_problem(two, 9L)$evaluate(flipped)$value,
               nested_problem(two, 9L)$evaluate(two$par)$value, tolerance = 1e-10)
  # The value depends on the parameters only, not on earlier evaluations.
  problem <- nested_problem(two, 9L)
  before <- problem$evaluate(two$par)$value
  problem$evaluate(par_two)
  expect_identical(problem$evaluate(two$par)$value, before)
  # Large counts do not break the mode search.
  extreme <- nested_panel(32, 4L, 5L, 2L)
  extreme$data$y[1:3] <- c(0, 400, 3000)
  expect_true(is.finite(nested_problem(extreme, 9L)$evaluate(extreme$par)$value))
})

test_that("the moment gradient tracks central differences of the objective", {
  for (family in c("poisson", "binomial")) {
    panel <- nested_panel(41, 15L, 5L, 2L, family)
    problem <- nested_problem(panel, 15L)
    expect_lt(max(abs(problem$evaluate(panel$par, TRUE)$gradient -
                        .aghq_nested_central(problem, panel$par))), 1e-4)
  }
})

nested_long <- function(panel) {
  n <- nrow(panel$Y)
  p <- ncol(panel$Y)
  data.frame(y = as.vector(panel$Y), size = panel$size,
             trait = factor(rep(paste0("t", seq_len(p)), each = n)),
             site = factor(rep(seq_len(n), p)))
}
nested_call <- function(data, d, family = stats::poisson(), aghq = 9L, ...) {
  formula <- if (family$family == "poisson") {
    y ~ 0 + trait + latent(0 + trait | site, d = d)
  } else {
    cbind(y, size - y) ~ 0 + trait + latent(0 + trait | site, d = d)
  }
  environment(formula) <- environment()
  suppressMessages(gllvmTMB(formula, data, unit = "site", family = family,
    control = gllvmTMBcontrol(aghq = aghq, se = FALSE, ...)))
}

test_that("rank-two nested AGHQ fits certify their own optimum", {
  skip_on_cran()
  for (family in c("poisson", "binomial")) {
    panel <- nested_panel(51, 40L, 5L, 2L, family)
    fit <- nested_call(nested_long(panel), 2L,
                       if (family == "poisson") stats::poisson() else stats::binomial())
    expect_true(fit$aghq$used)
    expect_true(fit$aghq$nested_general)
    expect_identical(fit$aghq$kernel, paste0(family, if (family == "poisson") "_log" else "_logit"))
    expect_true(fit$aghq$converged)
    expect_lt(fit$aghq$grad_max, 1e-3)
    expect_false(fit$aghq$penalised)
    par <- fit$opt$par
    sd <- exp(unname(par[names(par) == "theta_diag_B"]))
    # The reported log-likelihood is the integral at the reported estimates.
    truth <- nested_reference(panel$Y, unname(par[names(par) == "b_fix"]),
      fit$report$Lambda_B, sd, panel$size, family, n_z = 141L, n_u = 201L)
    expect_lt(abs(truth - as.numeric(logLik(fit))), 2e-3)
    expect_equal(fit$tmb_obj$fn(par), -as.numeric(logLik(fit)), tolerance = 1e-9)
    expect_true(all(is.finite(predict(fit)$est)))
    expect_null(fit$sd_report)
    expect_error(confint(fit), class = "gllvmTMB_nested_poisson_inference_unsupported")
    # Profile functions must refuse as well: these are point estimates only.
    refused <- "gllvmTMB_nested_poisson_inference_unsupported"
    expect_error(profile_ci_correlation(fit, i = 1, j = 2), class = refused)
    expect_error(profile_ci_communality(fit), class = refused)
    expect_error(profile_correlation(fit, i = 1, j = 2), class = refused)
    expect_error(profile_communality(fit), class = refused)
    expect_lt(abs(fit$aghq$node_change), 0.01)
    expect_error(aghq_psi_profile(fit, "t1", 0.1),
                 class = "gllvmTMB_aghq_psi_profile_fit")
  }
})

test_that("the certificate reports failure when the optimiser is stopped early", {
  panel <- nested_panel(61, 15L, 5L, 2L)
  problem <- nested_problem(panel, 9L)
  away <- .aghq_nested_certify(problem, panel$par, 1e-6)
  expect_gt(away$grad_max, 1e-3)
  # At zero the slope in an SD vanishes although zero is far from optimal.
  zero <- panel$par
  zero[names(zero) == "theta_diag_B"] <- 1e-6
  zero[names(zero) == "theta_rr_B"] <- 0
  at_zero <- .aghq_nested_certify(problem, zero, 1e-6)
  expect_identical(at_zero$n_boundary, 5L)
  expect_gt(at_zero$boundary_drop, 0.1)
})

test_that("requests outside the nested route keep the Laplace fit and say why", {
  skip_on_cran()
  reason <- function(...) suppressWarnings(nested_call(...))$aghq
  poisson4 <- nested_long(nested_panel(71, 25L, 4L, 1L))
  few <- reason(poisson4, 2L)
  expect_false(few$used)
  expect_match(few$reason, "rank 2 .* at least 5 traits")
  poisson5 <- nested_long(nested_panel(72, 25L, 5L, 1L))
  low <- reason(poisson5, 2L, aghq = 5L)
  expect_false(low$used)
  expect_match(low$reason, "at least 9")
  expect_false(reason(poisson5, 2L, aghq = "auto")$used)
  one_trial <- poisson5
  one_trial$size <- rep(c(1, 10), length.out = nrow(one_trial))
  one_trial$y <- pmin(one_trial$y, one_trial$size)
  mixed <- reason(one_trial, 1L, stats::binomial())
  expect_false(mixed$used)
  expect_match(mixed$reason, "two trials")
  missing_cell <- reason(poisson5[-3L, ], 2L)
  expect_false(missing_cell$used)
  expect_match(missing_cell$reason, "every site and trait")
  probit <- reason(transform(poisson5, y = pmin(y, 10), size = 10), 1L, stats::binomial("probit"))
  expect_false(probit$used)
  expect_match(probit$reason, "logit")
  # The automatic refit passes a node count the user did not ask for.
  admit <- function(explicit) {
    problem <- nested_panel(72, 25L, 5L, 2L)
    tmb <- c(problem$data, list(is_y_observed = rep(1L, 125L), weights_i = rep(1, 125L),
      diag_B_skip = integer(5L), family_id_vec = rep(2L, 125L), link_id_vec = integer(125L)))
    .aghq_nested_admission(9L, explicit, 2L, tmb, list(), names(problem$par),
                           c("z_B", "s_B"), TRUE)
  }
  expect_null(admit(TRUE)$reason)
  expect_null(admit(FALSE))
})

test_that("a named loading ridge is honoured by Laplace, not dropped", {
  skip_on_cran()
  data <- nested_long(nested_panel(81, 30L, 5L, 1L, "binomial"))
  ridge <- suppressWarnings(nested_call(data, 1L, stats::binomial(), aghq_ridge = 0.3))
  expect_false(ridge$aghq$used)
  expect_match(ridge$aghq$reason, "no loading ridge")
  expect_true(ridge$aghq$penalised)
  expect_identical(ridge$aghq$ridge_tau, 0.3)
  free <- nested_call(data, 1L, stats::binomial(), aghq_ridge = Inf)
  expect_true(free$aghq$used)
})

test_that("an SD that is best just above zero is not left at zero", {
  # A stand-in objective: a quartic with its minimum at 0.04 in one SD. A
  # restart from 0.1 is not needed; the certificate must report the better value.
  value <- function(par) sum((par[1:2] - 1)^2) + 50 * par[3]^4 - 0.16 * par[3]^2
  problem <- list(diagonal = 3L, evaluate = function(par, gradient = FALSE)
    list(value = value(par), mode_residual = 0))
  check <- .aghq_nested_certify(problem, c(1, 1, 1e-6), 1e-6)
  expect_gt(check$boundary_drop, 1e-6)
  expect_identical(check$better[3], 0.05)
  # When zero is best, nothing better is offered.
  flat <- list(diagonal = 3L, evaluate = function(par, gradient = FALSE)
    list(value = sum((par[1:2] - 1)^2) + par[3]^2, mode_residual = 0))
  expect_identical(.aghq_nested_certify(flat, c(1, 1, 1e-6), 1e-6)$boundary_drop, 0)
})

test_that("too few nodes for a large variance is reported", {
  skip_on_cran()
  # Few sites and one start keep this quick; the unique SDs are large.
  withr::local_seed(91)
  n <- 15L
  eta <- outer(rnorm(n), c(1.5, -1.5, 1.5)) + matrix(rnorm(3L * n, sd = 4), n)
  data <- data.frame(size = 4,
    trait = factor(rep(paste0("t", 1:3), each = n)), site = factor(rep(seq_len(n), 3L)))
  data$y <- rbinom(3L * n, 4, plogis(as.vector(eta)))
  expect_warning(
    fit <- suppressWarnings(nested_call(data, 1L, stats::binomial(), aghq_multistart = FALSE),
      classes = "gllvmTMB_aghq_not_converged"),
    class = "gllvmTMB_aghq_too_few_nodes")
  # Only one start ran, so nothing is known about agreement.
  expect_identical(fit$aghq$n_starts, 1L)
  expect_true(is.na(fit$aghq$starts_agree))
  expect_gt(abs(fit$aghq$node_change), 0.01)
})

test_that("a fit that misses its tolerance says so everywhere", {
  skip_on_cran()
  data <- nested_long(nested_panel(95, 25L, 4L, 1L, "binomial"))
  expect_warning(
    fit <- nested_call(data, 1L, stats::binomial(), aghq_grad_tol = 1e-14),
    class = "gllvmTMB_aghq_not_converged")
  expect_false(fit$aghq$converged)
  expect_identical(fit$opt$convergence, 1L)
  expect_match(fit$aghq$stop_reason, "^not converged")
  expect_identical(fit$aghq$grad_tol, 1e-14)
})

test_that("an offset enters the integral", {
  panel <- nested_panel(96, 6L, 4L, 1L)
  shift <- matrix(seq(-0.6, 0.6, length.out = 24L), 6L)
  data <- panel$data
  data$offset_vec <- shift[cbind(data$site_id, data$trait_id) + 1L]
  value <- .aghq_nested_problem(data, names(panel$par), 1L, 15L,
    .aghq_nested_kernel_for(2L, 0L))$evaluate(panel$par)$value
  # Site by site, the offset is the same as moving that site's intercepts.
  parts <- vapply(1:6, function(i) nested_reference(panel$Y[i, , drop = FALSE],
    panel$beta + shift[i, ], panel$Lam, panel$sd, panel$size, "poisson"), numeric(1))
  expect_lt(abs(value + sum(parts)), 1e-6)
})

test_that("the cell search survives overflow at large counts and SDs", {
  kernel <- .aghq_nested_kernel_for(2L, 0L)
  rule <- .gllvmTMB_aghq_grid(1L, 9L)
  withr::local_seed(97)
  y <- c(5452970, round(10^stats::runif(4000, 0, 8)))
  eta <- c(-0.0705, stats::runif(4000, -3, 3))
  sigma <- c(10, stats::runif(4000, 0.5, 10))
  cell <- .aghq_nested_cell(y, eta, rep(1, 4001L), sigma, kernel,
                            drop(rule$nodes), rule$logw, moments = TRUE)
  expect_true(all(is.finite(cell$log_g)))
  expect_true(all(is.finite(cell$d1)))
  # A large count pins the linear predictor near log(y), so a fine trapezoid
  # there is an independent reference.
  big <- which(y > 1e4)
  direct <- vapply(big, function(i) {
    x <- log(y[i]) + seq(-14, 14, length.out = 4001L) / sqrt(y[i])
    f <- stats::dpois(y[i], exp(x), log = TRUE) + stats::dnorm(x, eta[i], sigma[i], log = TRUE)
    max(f) + log(sum(exp(f - max(f))) * (x[2] - x[1]))
  }, numeric(1))
  expect_lt(max(abs(cell$log_g[big] - direct)), 1e-6)
})

test_that("a non-finite objective is reported, not an R error", {
  panel <- nested_panel(1, 6L, 4L, 1L, "binomial")
  broken <- list(diagonal = 9:12, evaluate = function(par, gradient = FALSE)
    list(value = Inf, gradient = NULL, mode_residual = Inf))
  check <- .aghq_nested_certify(broken, panel$par, 1e-6)
  expect_false(is.finite(check$grad_max))
  data <- panel$data
  data$y[1] <- NaN
  start <- panel$par
  start[names(start) == "theta_diag_B"] <- log(start[names(start) == "theta_diag_B"])
  expect_null(.aghq_nested_fit(data, list(par = start), 1L, 9L,
    .aghq_nested_kernel_for(1L, 0L), list()))
})

test_that("a declined request says what to do about it", {
  skip_on_cran()
  data <- nested_long(nested_panel(98, 20L, 5L, 2L))
  withr::local_options(rlib_warning_verbosity = "verbose")
  advice <- function(data, ..., rank = 2L, family = stats::poisson()) {
    messages <- character()
    withCallingHandlers(nested_call(data, rank, family, ...), warning = function(w) {
      messages <<- c(messages, gsub("[[:space:]]+", " ", conditionMessage(w)))
      invokeRestart("muffleWarning")
    })
    grep("did not run", messages, value = TRUE)
  }
  few <- advice(data, aghq = 5L)
  expect_match(few, "aghq = 9")
  expect_match(advice(data[-3L, ]), "observed row for every trait")
  expect_match(advice(data, aghq_ridge = 2), "loading_ridge = Inf")
})

test_that("the site search stays exact and quick at large unique SDs", {
  # The search once compared the rule's value with its moments, which disagree
  # at large SDs: it crept and left the centres off by up to 0.01.
  panel <- nested_panel(99, 25L, 4L, 1L, "binomial", sd = rep(4, 4))
  ans <- nested_problem(panel, 9L)$evaluate(panel$par, gradient = TRUE)
  expect_lt(ans$mode_residual, 1e-8)
})

test_that("the start label says yes, no or not known, never yes without evidence", {
  agree <- .aghq_nested_starts_agree
  expect_true(agree(c(10, 10 + 5e-5, 10))$agree)
  expect_equal(agree(c(10, 10 + 5e-5, 10))$spread, 5e-5, tolerance = 1e-6)
  expect_false(agree(c(10, 10.001, 10))$agree)
  # A worse start counts, not only a better one, and also when another failed.
  expect_false(agree(c(10.2, 10, Inf))$agree)
  # One start, or a start that failed, is no evidence of agreement.
  expect_identical(agree(10), list(agree = NA, spread = NA_real_))
  expect_true(is.na(agree(c(10, 10, Inf))$agree))
  expect_identical(agree(c(10, Inf))$spread, NA_real_)
})

test_that("the starts are four fixed and three random ones, and repeatable", {
  problem <- list(n_traits = 5L, d = 2L, loading = 6:14, diagonal = 15:19,
                  slot = rbind(cbind(1:2, 1:2), which(row(diag(1, 5, 2)) > col(diag(1, 5, 2)), arr.ind = TRUE)))
  warm <- c(rep(0.3, 5L), rep(0.5, 9L), rep(0.4, 5L))
  withr::local_seed(42)
  before <- .Random.seed
  starts <- .aghq_nested_starts(problem, warm, TRUE)
  # The user's random stream is untouched, and does not matter.
  expect_identical(.Random.seed, before)
  withr::local_seed(7, .rng_kind = "Wichmann-Hill")
  before <- .Random.seed
  expect_identical(.aghq_nested_starts(problem, warm, TRUE), starts)
  expect_identical(.Random.seed, before)
  expect_identical(RNGkind()[1L], "Wichmann-Hill")
  # A session that has drawn nothing yet stays that way, and an old sampler is kept quietly.
  suppressWarnings(withr::local_seed(7, .rng_sample_kind = "Rounding"))
  expect_no_warning(.aghq_nested_starts(problem, warm, TRUE))
  expect_identical(RNGkind()[3L], "Rounding")
  rm(".Random.seed", envir = globalenv())
  .aghq_nested_starts(problem, warm, TRUE)
  expect_false(exists(".Random.seed", envir = globalenv(), inherits = FALSE))
  # The same with another generator, including one that R warns about.
  suppressWarnings(RNGkind("Marsaglia-Multicarry"))
  rm(".Random.seed", envir = globalenv())
  expect_no_warning(.aghq_nested_starts(problem, warm, TRUE))
  expect_false(exists(".Random.seed", envir = globalenv(), inherits = FALSE))
  expect_identical(RNGkind()[1L], "Marsaglia-Multicarry")
  expect_length(starts, 7L)
  extra <- starts[5:7]
  # Seed 1 was fixed before the retest. A new seed or spread needs a new retest.
  expected <- withr::with_seed(1, lapply(1:3, function(i) c(warm[1:5], rnorm(9, 0, 0.6), runif(5, 0.1, 0.8))),
    .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion")
  expect_equal(extra, expected, tolerance = 1e-14)
  expect_length(unique(lapply(extra, function(s) s[problem$loading])), 3L)
  for (s in extra) {
    expect_identical(s[1:5], warm[1:5])
    expect_true(all(s[problem$diagonal] >= 0.1 & s[problem$diagonal] <= 0.8))
  }
  expect_length(.aghq_nested_starts(problem, warm, FALSE), 1L)
})

test_that("a unique SD that stops just above zero is lifted and fitted again", {
  problem <- list(diagonal = 2:3)
  run <- function(first, second_value = 9) {
    tried <- list()
    local_mocked_bindings(.aghq_nested_optimise = function(problem, start, floor_sd, ...) {
      tried[[length(tried) + 1L]] <<- start
      if (length(tried) == 1L) list(par = c(1, first), value = 10) else list(par = start, value = second_value)
    })
    list(fit = .aghq_nested_from_start(problem, c(1, 0.5, 0.5), 1e-6), tried = tried)
  }
  # 0.000102 is where one restart in 1,350 stopped, 0.005 below the best log-likelihood.
  for (stuck in c(1e-6, 0.000102, 0.009)) {
    ans <- run(c(stuck, 0.4))
    expect_identical(ans$tried[[2L]], c(1, 0.15, 0.4))
    expect_identical(ans$fit$value, 9)
  }
  # The first end is kept when the lift does not help, and no lift is made for larger SDs.
  expect_identical(run(c(0.000102, 0.4), 11)$fit$value, 10)
  expect_length(run(c(0.02, 0.4))$tried, 1L)
  # A start that never reached a finite objective is a failed start.
  local_mocked_bindings(.aghq_nested_optimise = function(...) list(par = c(1, 0.4, 0.4), value = 1e100))
  expect_null(.aghq_nested_from_start(problem, c(1, 0.5, 0.5), 1e-6))
})
