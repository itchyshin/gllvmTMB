# Deterministic validation tests: no TMB tape, optimizer or stochastic refit.
expect_wrl_guard <- function(expr, pattern) {
  err <- tryCatch(force(expr), error = identity)
  expect_s3_class(err, "rlang_error")
  if (!inherits(err, "error")) return(invisible(NULL))
  msg <- conditionMessage(err)
  expect_match(msg, pattern)
  expect_match(msg, ">", fixed = TRUE)
  invisible(err)
}

wrl_residual_args <- function() {
  list(resid = c(-2, -1, 0, 2, 2, -1),
       trait_id = rep(0:1, 3), group_id = rep(0:2, each = 2),
       n_traits = 2L, n_groups = 3L, rank = 1L)
}

wrl_fit <- function(source = list(b = c(3, 4))) {
  env <- new.env(parent = emptyenv())
  env$last.par.best <- c(3, 4)
  env$parList <- function(par, full) source
  structure(list(tmb_obj = list(env = env), opt = list(par = c(3, 4))),
            class = "gllvmTMB")
}

wrl_lv_args <- function() {
  dat <- data.frame(y = 1:6, trait = factor(rep(c("a", "b"), 3)),
                    site = factor(rep(c("u1", "u2", "u3"), each = 2)),
                    x = rep(c(-1, 0, 1), each = 2))
  cs <- list(kind = "rr", group = quote(site),
             extra = list(lhs_form = "intercept_only", d = 1L, lv = ~ x))
  list(parsed = list(covstructs = list(cs), fixed = y ~ 0 + trait),
       data = dat, trait = "trait", site = "site",
       family_id_vec = rep(0L, 6), link_id_vec = rep(0L, 6))
}

wrl_lv <- function(args) do.call(gll_prepare_lv_predictor_setup, args)

test_that("warm-up checks dimensions, row alignment and one-based trait IDs", {
  fam <- rep(list(list(family = "nbinom1")), 3)
  warm <- function(ids = rep(1L, 3), y = c(0, 0, 6), families = fam,
                   n = 1L, verbose = FALSE) {
    .gllvmTMB_single_trait_warmup(ids, y, families, n, verbose)
  }
  expect_equal(warm()$log_phi_nbinom1, log(5))
  expect_equal(warm(n = 2)$log_phi_nbinom1, c(log(5), 0))
  expect_equal(warm(y = c(NA_real_, 1, 2))$log_phi_nbinom1, 0)
  expect_equal(warm(families = rep(list(list(family = 1)), 3))$log_phi_nbinom1, 0)
  expect_equal(warm(families = rep(list(list(family = c("binomial", "nbinom1"))), 3))$log_phi_nbinom1, log(5))
  for (bad in list(0, -1, NA_real_, Inf, 1.5, c(1, 2), "1", matrix(1))) {
    expect_wrl_guard(warm(n = bad), "n_traits")
  }
  for (bad in list(integer(), 1:2, c(0, 1, 1), c(1, 2, 1), c(1, NA, 1),
                   c(1, 1.5, 1), matrix(1, 3), factor(rep(1, 3)))) {
    expect_wrl_guard(warm(ids = bad), "trait_vec")
  }
  expect_wrl_guard(warm(families = fam[1]), "one family")
  expect_wrl_guard(warm(families = rep("gamma", 3)), "one family")
  expect_wrl_guard(warm(y = matrix(1:3)), "response vector")
  expect_wrl_guard(warm(y = numeric(), ids = integer(), families = list()), "response vector")
  for (bad in list(NA, 1L, logical(), c(TRUE, FALSE))) {
    expect_wrl_guard(warm(verbose = bad), "verbose")
  }
  for (bad in list(NULL, NA_character_, " ", 1L, c("beta", "gamma"))) {
    expect_wrl_guard(.gllvm_univariate_phi(1:3, bad), "family_name")
  }
  expect_wrl_guard(.gllvm_univariate_phi(matrix(1:3), "beta"), "numeric vector")
  expect_null(.gllvm_univariate_phi(1, "beta"))
  expect_null(.gllvm_univariate_phi(c(1, Inf), "gamma"))
  expect_null(.gllvm_univariate_phi(1:3, "unknown"))
  expect_equal(.gllvm_univariate_phi(c(1, 2, 3), "Gamma")$log_phi, log(4))
})

test_that("residual matrices reject silent recycling, fractional IDs and invalid dimensions", {
  a <- wrl_residual_args()
  a$rank <- NULL
  grouped <- function(z) do.call(.gllvmTMB_group_trait_residual_matrix, z)
  good <- grouped(a)
  expect_equal(dim(good$resid), c(3L, 2L))
  expect_equal(colSums(good$resid), c(0, 0), tolerance = 1e-12)
  expect_equal(good$count, matrix(1L, 3, 2))
  z <- a
  z$resid[1] <- NA_real_
  expect_equal(grouped(z)$count[1, 1], 0L)
  expect_equal(grouped(z)$resid[1, 1], 0)
  for (field in c("trait_id", "group_id")) {
    for (bad in list(integer(), 0L, rep(NA_real_, 6), rep(Inf, 6), rep(-1, 6),
                     rep(0.5, 6), rep(3, 6), matrix(0, 6), rep("0", 6))) {
      z <- a
      z[[field]] <- bad
      expect_wrl_guard(grouped(z), field)
    }
  }
  for (bad in list(numeric(), matrix(1:6), letters[1:6])) {
    z <- a
    z$resid <- bad
    expect_wrl_guard(grouped(z), "resid")
  }
  for (field in c("n_traits", "n_groups")) {
    for (bad in list(NA_real_, -1, 1.5, Inf, 2^31, c(1, 2))) {
      z <- a
      z[[field]] <- bad
      expect_wrl_guard(grouped(z), field)
    }
  }
  empty <- .gllvmTMB_group_trait_residual_matrix(numeric(), integer(), integer(), 0, 2)
  expect_identical(dim(empty$count), c(2L, 0L))
  dup <- .gllvmTMB_group_trait_residual_matrix(c(1, 3, 6), c(0, 0, 0), c(0, 0, 1), 1, 2)
  expect_equal(as.numeric(dup$count), c(2, 1))
  expect_equal(as.numeric(dup$resid), c(-2, 2))
})

test_that("factor starts validate ranks, jitter and packed fallback shape", {
  a <- wrl_residual_args()
  start <- function(z) do.call(.gllvmTMB_residual_factor_start, z)
  good <- start(a)
  expect_true(good$usable)
  expect_identical(dim(good$z), c(1L, 3L))
  expect_length(good$theta_rr, 2L)
  expect_true(all(is.finite(good$theta_diag)))
  for (bad in list(-1, 0.1, NA_real_, Inf, c(1, 2), 3, "1")) {
    z <- a
    z$rank <- bad
    expect_wrl_guard(start(z), "rank")
  }
  for (bad in list(-1, NaN, Inf, numeric(), c(0, 1), TRUE, matrix(0))) {
    z <- a
    z$jitter.sd <- bad
    expect_wrl_guard(start(z), "jitter.sd")
  }
  for (bad in list(1, c(1, NA), c(1, Inf), matrix(1:2), c("1", "2"))) {
    z <- a
    z$default_theta <- bad
    expect_wrl_guard(start(z), "default_theta")
  }
  z <- a
  z$resid[] <- 0
  z$default_theta <- c(2, 3)
  expect_false(start(z)$usable)
  expect_equal(start(z)$theta_rr, c(2, 3))
  z$rank <- 0L
  expect_null(start(z)$theta_rr)
  expect_identical(dim(start(z)$z), c(1L, 3L))
  z$n_groups <- 0L
  expect_identical(start(z)$reason, "empty grouped residual matrix")
  single <- .gllvmTMB_residual_factor_start(2, 0, 0, 1, 1, 1)
  expect_false(single$usable)
  expect_match(single$reason, "no usable signal")
  expect_true(all(is.finite(single$theta_diag)))
})

test_that("loadings, scale floors and rotations enforce numeric matrix contracts", {
  for (bad in list(-1, NA_real_, NaN, Inf, numeric(), c(1, 2), "1", matrix(1))) {
    expect_wrl_guard(.gllvmTMB_default_rr_lambda(2, 1, bad), "scale")
    expect_wrl_guard(.gllvmTMB_loading_start_scale(1:3, bad), "floor")
  }
  expect_wrl_guard(.gllvmTMB_loading_start_scale("1"), "numeric")
  expect_equal(.gllvmTMB_loading_start_scale(numeric()), 1)
  expect_equal(.gllvmTMB_loading_start_scale(c(1, NA_real_)), 1)
  expect_equal(.gllvmTMB_loading_start_scale(c(1, 1), 0), 1)
  expect_equal(.gllvmTMB_loading_start_scale(1:3, 2), 2)
  expect_equal(.gllvmTMB_loading_start_scale(matrix(1:3), 0), 1)
  expect_equal(.gllvmTMB_default_rr_lambda(2, 2, 0), matrix(0, 2, 2))
  expect_equal(.gllvmTMB_default_rr_lambda(2, 2, 4), diag(2, 2))
  expect_identical(dim(.gllvmTMB_default_rr_lambda(0, 0)), c(0L, 0L))
  expect_wrl_guard(.gllvmTMB_default_rr_lambda(1, 2), "rank")
  expect_wrl_guard(.gllvmTMB_default_rr_lambda(1.2, 1), "p must")
  expect_wrl_guard(.gllvmTMB_default_rr_lambda(2, NA_real_), "rank")
  for (bad in list(1:2, matrix(1, 1, 2), matrix(NA_real_), matrix(Inf), matrix("x"))) {
    expect_wrl_guard(.gllvmTMB_pack_rr_theta(bad), "lambda")
    expect_wrl_guard(.gllvmTMB_lower_triangular_rotation(bad, matrix(1)), "loadings")
  }
  L <- matrix(c(1, 2, 3, 4, 5, 6), 3, 2)
  S <- matrix(c(2, 3, 1, 4), 2, 2)
  for (bad in list(1:2, matrix(1, 2, 1), matrix(NA_real_, 2, 2), matrix("x", 2, 2))) {
    expect_wrl_guard(.gllvmTMB_lower_triangular_rotation(L, bad), "scores")
  }
  rot <- .gllvmTMB_lower_triangular_rotation(L, S)
  expect_equal(rot$loadings %*% t(rot$scores), L %*% t(S), tolerance = 1e-10)
  expect_true(all(diag(rot$loadings) >= 0))
  expect_equal(.gllvmTMB_pack_rr_theta(L), c(1, 5, 2, 3, 6))
  empty <- matrix(0, 3, 0)
  expect_identical(.gllvmTMB_pack_rr_theta(empty), numeric())
  expect_identical(.gllvmTMB_lower_triangular_rotation(empty, empty)$scores, empty)
})

test_that("latent starts distinguish malformed input from degenerate SVD evidence", {
  a <- wrl_residual_args()
  for (fun in list(.gllvmTMB_latent_score_start, .gllvmTMB_svd_latent_start)) {
    for (field in c("rank", "n_groups", "n_traits")) {
      for (bad in list(-1, 0.5, NA_real_, Inf, "1", c(1, 2))) {
        z <- a
        z[[field]] <- bad
        expect_wrl_guard(do.call(fun, z), field)
      }
    }
    z <- a
    z$trait_id <- integer()
    expect_wrl_guard(do.call(fun, z), "trait_id")
    z <- a
    z$group_id <- 0L
    expect_wrl_guard(do.call(fun, z), "group_id")
    z <- a
    z$rank <- 0L
    expect_null(do.call(fun, z))
    z <- a
    z$n_groups <- 1L
    expect_null(do.call(fun, z))
    z <- a
    z$resid[] <- 1
    expect_null(do.call(fun, z))
  }
  scores <- do.call(.gllvmTMB_latent_score_start, a)
  sv <- do.call(.gllvmTMB_svd_latent_start, a)
  expect_identical(dim(scores), c(1L, 3L))
  expect_equal(stats::var(as.numeric(scores)), 1, tolerance = 1e-10)
  expect_length(sv$theta, 2)
  expect_identical(dim(sv$z), c(1L, 3L))
  a$rank <- 3L
  expect_null(do.call(.gllvmTMB_svd_latent_start, a))
})

test_that("start_from validates target and source structures without copying incompatible blocks", {
  target <- list(b = c(0, 0), other = matrix(0, 2, 1))
  apply_start <- function(fit, params = target, verbose = FALSE) {
    .gllvmTMB_apply_start_from(params, fit, verbose)
  }
  expect_identical(apply_start(NULL), list(params = target, copied = character()))
  expect_identical(apply_start(NULL, list())$params, list())
  for (bad in list(1, list(1), list(a = "bad"), data.frame(a = 1),
                   setNames(list(1), ""), setNames(list(1), NA_character_),
                   setNames(list(1, 2), c("b", "b")))) {
    expect_wrl_guard(apply_start(NULL, bad), "tmb_params")
  }
  expect_wrl_guard(apply_start(NULL, verbose = NA), "verbose")
  expect_wrl_guard(apply_start(list()), "fitted gllvmTMB")
  expect_wrl_guard(apply_start(structure(1, class = "gllvmTMB")), "fitted gllvmTMB")
  for (bad in list(list(), list(tmb_obj = 1, opt = list(par = 1)),
                   list(tmb_obj = list(env = 1), opt = list(par = 1)),
                   list(tmb_obj = list(env = list()), opt = 1),
                   list(tmb_obj = list(env = list()), opt = list(par = NA_real_)))) {
    expect_wrl_guard(apply_start(structure(bad, class = "gllvmTMB")), "TMB object")
  }
  for (bad in list(NULL, 1, list(), list(1), setNames(list(1, 2), c("b", "b")))) {
    expect_wrl_guard(apply_start(wrl_fit(bad)), "Could not extract")
  }
  fit <- wrl_fit()
  fit$tmb_obj$env$parList <- 1
  expect_wrl_guard(apply_start(fit), "Could not extract")
  fit <- wrl_fit()
  fit$tmb_obj$env$last.par.best <- NULL
  expect_wrl_guard(apply_start(fit), "Could not extract")
  fit$tmb_obj$fn <- function(par) sqrt("bad")
  expect_wrl_guard(apply_start(fit), "Could not extract")
  env <- fit$tmb_obj$env
  fit$tmb_obj$fn <- function(par) { env$last.par <- par; 0 }
  expect_equal(apply_start(fit)$params$b, c(3, 4))
  fit <- wrl_fit(list(b = c(1, 2), other = c(4, 5), unused = 8))
  out <- apply_start(fit)
  expect_identical(out$copied, "b")
  expect_equal(out$params$b, c(1, 2))
  expect_identical(out$params$other, target$other)
  expect_length(apply_start(wrl_fit(list(b = c(1, NA))))$copied, 0)
  expect_length(apply_start(wrl_fit(list(b = c("1", "2"))))$copied, 0)
  expect_output(apply_start(fit, verbose = TRUE), "copied: b")
  fit$integrated_gaussian_diag_B <- TRUE
  expect_wrl_guard(apply_start(fit), "report")
  fit$report <- list(s_B_conditional_mean = matrix(7, 2, 1))
  expect_equal(apply_start(fit, list(s_B = matrix(0, 2, 1)))$params$s_B, matrix(7, 2, 1))
  fit$standardized_column_coef <- TRUE
  fit$report$b_phy_aug_physical <- c(8, 9)
  expect_equal(apply_start(fit, list(b_phy_aug = c(0, 0)))$params$b_phy_aug, c(8, 9))
})

test_that("packed loading diagnostics preserve unavailable evidence and validate maps", {
  rel <- .gllvmTMB_theta_relative_loading
  expect_equal(rel(c(1, 1, 10), 3, 1), 10)
  expect_equal(rel(c(5, 5, 50), 3, 1), 10)
  for (bad in list(NULL, 1, c(1, NA, 3), c(1, Inf, 3), matrix(1:3), letters[1:3])) {
    expect_true(is.na(rel(bad, 3, 1)))
  }
  expect_true(is.na(rel(numeric(), 3, 0)))
  expect_true(is.na(rel(c(1, 2), 1, 2)))
  expect_true(is.na(rel(rep(0, 3), 3, 1)))
  expect_wrl_guard(rel(1, 1.5, 1), "n_traits")
  expect_wrl_guard(rel(1, 1, NA_real_), "rank")
  block <- function(t) .gllvmTMB_svd_runaway_blocked(c(1, 1, 10), rep(1, 3), 3, 1, t)
  for (bad in list(-1, NA_real_, Inf, NaN, c(1, 2), "2", matrix(2))) {
    expect_wrl_guard(block(bad), "thresh")
  }
  expect_true(block(10)$blocked)
  expect_false(block(11)$blocked)
  expect_false(block(0)$blocked)
  expect_false(.gllvmTMB_svd_runaway_blocked(1, rep(1, 3), 3, 1, 2)$blocked)
  unmap <- .gllvmTMB_theta_unmap
  expect_identical(unmap(1:2, NULL, NULL), 1:2)
  expect_equal(unmap(c(2, 3), factor(c(1, NA, 2, 1)), rep(9, 4)), c(2, 9, 3, 2))
  expect_equal(unmap(numeric(), rep(NA_integer_, 2), 1:2), 1:2)
  for (bad in list(c(0, 1), c(1, 3), c(-1, 1), c(1.2, 1), c(Inf, 1), c(NaN, 1))) {
    expect_wrl_guard(unmap(1:2, bad, 1:2), "indices")
  }
  for (bad in list(1, c("1", "2"), matrix(1:2))) {
    expect_wrl_guard(unmap(1:2, bad, 1:2), "align")
  }
  expect_wrl_guard(unmap(matrix(1:2), 1:2, 1:2), "align")
  expect_wrl_guard(unmap(1:2, 1:2, list(1, 2)), "align")
})

test_that("ridge grid and control preflight fail before any model fitting", {
  dat <- data.frame(y = 1:2, site = 1:2, trait = c("a", "b"))
  sweep <- function(tau = 1, control = list(), formula = y ~ trait,
                    data = dat, trait = "trait", unit = "site") {
    ridge_path(formula, data, family = stats::gaussian(), tau = tau,
               control = control, trait = trait, unit = unit)
  }
  for (bad in list(NULL, numeric(), 0, -1, -Inf, NA_real_, NaN, TRUE,
                   c(1, NA), matrix(1:2), "1")) {
    expect_wrl_guard(sweep(bad), "tau must")
  }
  for (bad in list(c(1, 1), c(Inf, 1, Inf))) {
    expect_wrl_guard(sweep(bad), "duplicate tau")
  }
  for (bad in list(NULL, 1, TRUE, list(1), data.frame(x = 1),
                   setNames(list(1, 2), c("a", "a")))) {
    expect_wrl_guard(sweep(control = bad), "control")
  }
  for (bad in list("y ~ trait", ~ trait, NULL, list())) {
    expect_wrl_guard(sweep(formula = bad), "two-sided")
  }
  for (bad in list(NA_character_, " ", 1, c("site", "trait"))) {
    expect_wrl_guard(sweep(trait = bad), "trait column")
    expect_wrl_guard(sweep(unit = bad), "unit must")
  }
  expect_wrl_guard(sweep(data = matrix(1:2)), "data frame")
  # A valid unsorted grid, including Inf, reaches the next preflight stage.
  expect_wrl_guard(sweep(c(Inf, 0.5, 2), control = 1), "control")
})

test_that("ridge verdicts validate vectors and both thresholds before classification", {
  v <- .ridge_path_verdict
  for (bad in list(-1, 0, -Inf, NaN, "1", TRUE, matrix(1:2))) {
    expect_wrl_guard(v(bad, rep(1, length(bad))), "tau must")
  }
  for (bad in list(1, c(-1, 2), c(Inf, 1), c(NaN, 1), c("1", "2"),
                   c(TRUE, FALSE), matrix(1:2))) {
    expect_wrl_guard(v(1:2, bad), "max_loading")
  }
  expect_wrl_guard(v(1:2, 1:2, 0), "one value per tau")
  for (bad in list(c(0, 1.5), c(0, Inf), c(0, NaN), c("0", "1"), matrix(0, 2))) {
    expect_wrl_guard(v(1:2, 1:2, bad), "integer optimizer")
  }
  for (bad in list(-1, NA_real_, NaN, Inf, numeric(), c(1, 2), "1", TRUE, matrix(1))) {
    expect_wrl_guard(v(1, 1, elasticity_thresh = bad), "elasticity_thresh")
    expect_wrl_guard(v(1, 1, boundary_rel_thresh = bad), "boundary_rel_thresh")
  }
  expect_identical(v(numeric(), numeric())$verdict, "insufficient")
  expect_identical(v(c(NA, 1), c(NA, 1))$verdict, "insufficient")
  expect_identical(v(1:2, c(NA, NA), c(NA, NA))$verdict, "insufficient")
  expect_identical(v(c(1, 1), c(1, 2))$verdict, "insufficient")
  expect_identical(v(c(1, Inf), c(0, 0), boundary_rel_thresh = 0)$verdict, "interior")
  expect_identical(v(c(1, Inf), c(0, .Machine$double.xmax))$verdict, "penalty-determined")
  expect_identical(v(c(Inf, 2, 1), c(5, 2, 1), c(0, 0, 0))$mode, "boundary")
  fallback <- v(c(Inf, 2, 1), c(5, 2, 1), c(NA, 0, 0))
  expect_true(fallback$inf_unconverged)
  expect_identical(fallback$mode, "elasticity")
  expect_equal(fallback$statistic, 1)
  expect_identical(v(1:2, c(1, 1), elasticity_thresh = 0)$verdict, "interior")
  expect_identical(v(1:2, c(2, 1))$verdict, "interior")
  expect_identical(v(1:2, c(1, 2), elasticity_thresh = 0)$verdict, "penalty-determined")
})

test_that("ridge print validates before emitting a partial table and accepts factor labels", {
  x <- data.frame(trait = factor(c("a", "a", "b", "b")),
                  tau = c(1, Inf, 1, Inf), max_loading = c(1, 2, 1, NA),
                  convergence = c(0, 0, 0, NA))
  show <- print.gllvmTMB_ridge_path
  for (bad in list(NULL, list(), x[0, ], x[, -1], x[, -2], x[, -3])) {
    expect_wrl_guard(show(bad), "nonempty data frame")
  }
  z <- x
  names(z)[4] <- "trait"
  expect_wrl_guard(show(z), "nonempty data frame")
  for (bad in list(c("a", "a", "", "b"), c("a", NA, "b", "b"), 1:4)) {
    z <- x
    z$trait <- bad
    expect_wrl_guard(show(z), "trait column")
  }
  z <- x
  z$max_loading[1] <- -1
  expect_wrl_guard(show(z), "max_loading")
  expect_wrl_guard(show(x, elasticity_thresh = NA_real_), "elasticity_thresh")
  expect_wrl_guard(show(x, boundary_rel_thresh = -1), "boundary_rel_thresh")
  text <- capture.output(result <- withVisible(show(x)))
  expect_false(result$visible)
  expect_identical(result$value, x)
  expect_true(any(grepl("a: penalty-determined", text, fixed = TRUE)))
  expect_true(any(grepl("b: insufficient", text, fixed = TRUE)))
  expect_output(show(x[, -4], elasticity_thresh = 0, boundary_rel_thresh = 0), "Per-trait")
})

test_that("lv covariance helpers reject malformed containers and preserve disabled routes", {
  expect_identical(gll_lv_covstruct_indices(NULL), integer())
  expect_identical(gll_lv_covstruct_indices(list()), integer())
  expect_identical(gll_lv_covstruct_indices(list(list(kind = "diag"))), integer())
  expect_identical(gll_prepare_lv_predictor_setup(list(covstructs = list())), list(enabled = FALSE))
  expect_wrl_guard(gll_prepare_lv_predictor_setup(1), "parsed")
  for (bad in list(1, matrix(1), data.frame(x = 1))) {
    expect_wrl_guard(gll_lv_covstruct_indices(bad), "covstructs")
  }
  for (bad in list(NULL, 1, list(), list(kind = NA_character_), list(kind = " "),
                   list(kind = c("rr", "diag")))) {
    expect_wrl_guard(gll_lv_covstruct_indices(list(bad)), "covariance structure")
    expect_wrl_guard(gll_lv_term_label(bad), "covariance structure")
    expect_wrl_guard(gll_lv_formula(bad), "covariance structure")
  }
  for (bad in list(1, "lv", list(1), data.frame(lv = 1),
                   setNames(list(1, 2), c("lv", "lv")))) {
    expect_wrl_guard(gll_lv_covstruct_indices(list(list(kind = "rr", extra = bad))), "extra metadata")
  }
  a <- wrl_lv_args()
  cs <- a$parsed$covstructs[[1]]
  expect_identical(gll_lv_covstruct_indices(list(list(kind = "diag"), cs)), 2L)
  expect_identical(gll_lv_term_label(cs), "latent()")
  cs$extra$.kernel_mode <- "latent"
  expect_identical(gll_lv_term_label(cs), "kernel_latent()")
  cs$kind <- "phylo_rr"
  cs$extra$.kernel_mode <- NULL
  expect_identical(gll_lv_term_label(cs), "phylo_latent()")
  cs$kind <- "spde"
  expect_identical(gll_lv_term_label(cs), "spatial_latent()")
  a$parsed$covstructs <- rep(a$parsed$covstructs, 2)
  expect_wrl_guard(wrl_lv(a), "Only one lv")
})

test_that("lv formulas must be genuine one-sided calls and retain their environment", {
  f <- ~ x + I(x^2)
  expect_true(all(c("x", "I", "^") %in% gll_lv_rhs_functions(f)))
  no_int <- gll_lv_no_intercept_formula(f)
  expect_identical(environment(no_int), environment(f))
  expect_identical(attr(stats::terms(no_int), "intercept"), 0L)
  fake <- structure(call("+", quote(x)), class = "formula", .Environment = environment())
  for (bad in list(NULL, "~ x", quote(x), y ~ x, fake, structure(list(1, 2), class = "formula"))) {
    expect_wrl_guard(gll_lv_rhs_functions(bad), "one-sided formula")
    expect_wrl_guard(gll_lv_no_intercept_formula(bad), "one-sided formula")
  }
  for (bad in list("x", y ~ x, fake)) {
    a <- wrl_lv_args()
    a$parsed$covstructs[[1]]$extra$lv <- bad
    expect_wrl_guard(wrl_lv(a), "one-sided formula")
  }
  a <- wrl_lv_args()
  a$parsed$fixed <- "y ~ trait"
  expect_wrl_guard(wrl_lv(a), "fixed-effect")
  a <- wrl_lv_args()
  a$parsed$covstructs[[1]]$group <- NULL
  expect_wrl_guard(wrl_lv(a), "grouping expression")
  a <- wrl_lv_args()
  a$parsed$covstructs[[1]]$extra$lhs_form <- NA_character_
  expect_wrl_guard(wrl_lv(a), "lhs_form")
  for (nm in c(".dep", ".latent_slope")) {
    a <- wrl_lv_args()
    a$parsed$covstructs[[1]]$extra[[nm]] <- NA
    expect_wrl_guard(wrl_lv(a), "modifier")
  }
})

test_that("lv setup checks identifiers, row counts, family codes and flags", {
  a <- wrl_lv_args()
  out <- wrl_lv(a)
  expect_true(out$enabled)
  expect_identical(out$unit_names, c("u1", "u2", "u3"))
  expect_identical(out$X_lv_B_names, "x")
  expect_equal(as.numeric(out$X_lv_B), c(-1, 0, 1))
  for (field in c("trait", "site")) {
    for (bad in list("", NA_character_, c("trait", "site"), 1)) {
      z <- a
      z[[field]] <- bad
      expect_wrl_guard(wrl_lv(z), "distinct nonempty")
    }
    for (bad in list(c("", rep("a", 5)), c(NA_character_, rep("a", 5)),
                     c(Inf, 1:5), I(matrix(1:6, 6)), I(as.list(1:6)))) {
      z <- a
      z$data[[field]] <- bad
      expect_wrl_guard(wrl_lv(z), "identifier column")
    }
    z <- a
    z$data[[field]] <- NULL
    expect_wrl_guard(wrl_lv(z), "align")
  }
  z <- a
  z$site <- "trait"
  expect_wrl_guard(wrl_lv(z), "distinct nonempty")
  z <- a
  z$data <- z$data[0, ]
  z$family_id_vec <- z$link_id_vec <- integer()
  expect_wrl_guard(wrl_lv(z), "align")
  z <- a
  z$link_id_vec <- 0L
  expect_wrl_guard(wrl_lv(z), "link_id_vec")
  z <- a
  z$link_id_vec <- z$family_id_vec <- 0L
  expect_wrl_guard(wrl_lv(z), "align")
  for (field in c("family_id_vec", "link_id_vec")) {
    for (bad in list(rep(NA_real_, 6), rep(Inf, 6), rep(-1, 6), rep(0.5, 6),
                     rep("0", 6), matrix(0, 6), rep(2^31, 6))) {
      z <- a
      z[[field]] <- bad
      expect_wrl_guard(wrl_lv(z), "Family and link IDs")
    }
  }
  for (bad in list(NA, 0, c(TRUE, FALSE), logical())) {
    z <- a
    z$REML <- bad
    expect_wrl_guard(wrl_lv(z), "REML must")
  }
  for (bad in list(NA_real_, Inf, -1, 0.5, c(1, 2), "1")) {
    z <- a
    z$n_missing_response <- bad
    expect_wrl_guard(wrl_lv(z), "n_missing_response")
  }
  for (bad in list(1, rep(-1, 6), rep(NA_real_, 6), rep(Inf, 6), matrix(1, 6), rep("1", 6))) {
    z <- a
    z$weights <- bad
    expect_wrl_guard(wrl_lv(z), "weights")
  }
  a$weights <- c(0, rep(1, 5))
  a$n_missing_response <- 0
  a$data$site <- as.character(a$data$site)
  expect_true(wrl_lv(a)$enabled)
})

test_that("lv rank, design and automatic Psi checks fail closed", {
  for (bad in list(NULL, 0, -1, 1.5, NA_real_, Inf, 3, c(1, 2), "1", matrix(1))) {
    a <- wrl_lv_args()
    a$parsed$covstructs[[1]]$extra$d <- bad
    expect_wrl_guard(wrl_lv(a), "rank cannot exceed")
  }
  a <- wrl_lv_args()
  a$parsed$covstructs[[1]]$extra$d <- 2
  expect_true(wrl_lv(a)$enabled)
  for (bad in list(NA_real_, Inf, -Inf)) {
    z <- a
    z$data$x[1] <- bad
    expect_wrl_guard(wrl_lv(z), "missing or non-finite")
  }
  a <- wrl_lv_args()
  diag_cs <- list(kind = "diag", group = quote(site),
                  extra = list(.auto_unique = TRUE, common = TRUE))
  a$parsed$covstructs[[2]] <- diag_cs
  expect_true(wrl_lv(a)$enabled)
  z <- a
  z$parsed$covstructs[[2]]$extra$common <- NA
  expect_wrl_guard(wrl_lv(z), "automatic Psi")
  z <- a
  z$parsed$covstructs[[3]] <- diag_cs
  expect_wrl_guard(wrl_lv(z), "automatic Psi")
  z <- a
  z$parsed$fixed <- cbind(a, b) ~ trait
  z$data$a <- rep("yes", 6)
  z$data$b <- rep("no", 6)
  expect_wrl_guard(wrl_lv(z), "two-column response")
  z <- a
  z$family_id_vec[] <- 1L
  z$weights <- rep(1, 6)
  expect_true(wrl_lv(z)$enabled)
})

test_that("lv programme metadata is checked before integer coercion or response indexing", {
  a <- wrl_lv_args()
  a$family_id_vec[] <- 16L
  a$data$.multinom_L_ <- rep(2L, 6)
  a$data$.multinom_group_ <- rep(0:2, each = 2)
  expect_true(wrl_lv(a)$enabled)
  for (field in c(".multinom_L_", ".multinom_group_")) {
    for (bad in list(NA_real_, NaN, Inf, -1, 1.5, 2^31)) {
      z <- a
      z$data[[field]][1] <- bad
      expect_wrl_guard(wrl_lv(z), "contrast groups are malformed")
    }
  }
  z <- a
  z$parsed$covstructs[[1]]$extra$d <- 2L
  expect_wrl_guard(wrl_lv(z), "logical responses")
  z <- a
  z$parsed$fixed <- absent_response ~ trait
  expect_wrl_guard(wrl_lv(z), "response columns")
})
