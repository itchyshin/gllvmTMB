# One row per Bernoulli site. Trait 1 varies fastest in the pattern table.
w60_panel <- function() {
  counts <- c(
    9, 3, 4, 2, 2, 1, 2, 2, 18, 3, 14, 3, 3, 1, 6, 2,
    17, 10, 5, 3, 3, 4, 2, 3, 14, 4, 6, 2, 2, 2, 3, 2,
    6, 3, 6, 4, 3, 3, 6, 8, 14, 3, 23, 7, 5, 3, 22, 14,
    10, 9, 6, 6, 4, 8, 6, 13, 9, 4, 9, 5, 4, 4, 8, 10
  )
  patterns <- as.matrix(expand.grid(rep(list(0:1), 6L)))
  Y <- patterns[rep(seq_along(counts), counts), ]
  data.frame(y = as.vector(Y), site = factor(rep(seq_len(nrow(Y)), 6L)),
             trait = factor(rep(letters[1:6], each = nrow(Y))))
}

# Share one native fit. Negative controls modify R copies, never the TMB tape.
w60_fit <- local({
  fit <- NULL
  function() {
    if (is.null(fit)) {
      fit <<- suppressWarnings(gllvmTMB(
        y ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE),
        w60_panel(), unit = "site", trait = "trait", family = binomial(),
        control = gllvmTMBcontrol(aghq = 4L, loading_ridge = Inf, se = TRUE)
      ), classes = "gllvmTMB_aghq_frozen_se")
    }
    fit
  }
})

test_that("rank-two joint information agrees with the Julia fit (#1739)", {
  # gen-w60-aghq-rank2-information.jl, GLLVModels.jl 75a7a9e1.
  # Fitted signs may differ. Both SE and Lambda Lambda' are invariant.
  fit <- w60_fit()
  expect_identical(fit$aghq$route, "bernoulli_rank2")
  expect_true(fit$aghq$converged)
  expect_lt(abs(fit$opt$objective - 1566.9021801905515), 1e-7)
  before <- fit$sd_report$cov.fixed
  info <- .aghq_rank2_information(fit)
  expect_identical(info$status, "ok")
  expect_identical(info$target, "likelihood")
  expect_false(info$calibrated)
  expect_identical(fit$sd_report$cov.fixed, before)
  expect_identical(names(info$se)[1:6], paste0("trait", letters[1:6]))
  expect_identical(names(info$se)[7:9], c("Lambda[a,1]", "Lambda[b,2]", "Lambda[b,1]"))
  expect_identical(colnames(info$vcov), names(info$se))
  expect_lt(max(abs(info$gradient)), 5e-4)
  expect_gt(max(abs(info$frozen$gradient)), 0.1)
  expect_equal(unname(info$information %*% info$vcov), diag(17), tolerance = 1e-10)
  expect_gt(max(abs(info$vcov[1:6, 7:17])), 1e-3)

  se_fixed <- c(
    .160108156, .142996646, .161397999, .140553690, .130478240, .137057155,
    .361972942, .355213287, .256820243, .334747050, .290481215, .266077965,
    .235501801, .316917967, .293818088, .277291427, .245206062
  )
  se_moving <- c(
    .160699243, .143242208, .161780760, .140738902, .130585027, .137231769,
    .368891095, .362058004, .258748222, .339476511, .292715699, .267874062,
    .237510103, .320405572, .296976739, .279927923, .246689966
  )
  fixed <- solve(info$frozen$information)
  expect_equal(unname(fixed), unname(before), tolerance = 1e-5)
  expect_lt(max(abs(sqrt(diag(fixed)) - se_fixed)), 2e-5)
  expect_lt(max(abs(info$se - se_moving)), 2e-5)
  expect_gt(max(abs(info$se - sqrt(diag(fixed)))), 0.006)
  se_shared <- c(
    1.027570778, .374018511, .549659524, .493861291, .455116221, .392560515,
    1.098084134, .604116688, .450083632, .449907358, .507010322, 1.211562432,
    .353388242, .337552079, .551907663, .928777872, .512379438, .304778588,
    .799187969, .295427303, .611699034
  )
  expect_equal(info$Sigma_se, t(info$Sigma_se))
  expect_identical(colnames(info$Sigma_se), letters[1:6])
  expect_lt(max(abs(info$Sigma_se[lower.tri(info$Sigma_se, TRUE)] - se_shared)), 1e-4)
})

test_that("moving-node derivatives match Julia at identical signed parameters", {
  problem <- .aghq_rank2_problem(w60_fit())
  # Hold theta fixed to remove optimiser and loading-sign differences.
  theta <- c(
    -.6935816396585635, .183617738374059, -.5815332193731289,
    .37583986392501745, -.052255947205736605, .5670025493674664,
    1.3927833884223688, 1.4728435450057444, .33085570981163254,
    1.154686926776132, -.9258602450408618, .8081949230155991,
    .6680927466839751, 1.052284199545427, .95136893146563,
    -.9546981740462976, .9652900218320252
  )
  a <- problem$evaluate(theta)
  H <- .aghq_rank2_hessian(problem$evaluate, theta, a$mode)$information
  v <- sin(seq_along(theta))
  ref <- c(
    53.071532275, 45.482179350, -7.589380521, -63.099778145, -75.006069790,
    -28.120868391, 17.734402036, 6.452695758, 6.277088003, -21.501769453,
    -20.315001334, -15.217872216, 24.691540103, 29.938193010, 6.669764226,
    -16.643860018, -18.163297079
  )
  expect_lt(abs(a$value - 1566.9021801905515), 1e-8)
  expect_lt(abs(max(abs(a$gradient)) - 1.270044678e-5), 1e-8)
  expect_lt(max(abs(H %*% v - ref)), 1e-6)

  # Changing an axis sign must transform cross-blocks as well as diagonals.
  flip <- rep(1, length(theta))
  flip[c(8, 14:17)] <- -1
  b <- problem$evaluate(theta * flip)
  H2 <- .aghq_rank2_hessian(problem$evaluate, theta * flip, b$mode)$information
  expect_equal(b$value, a$value, tolerance = 1e-11)
  expect_equal(H2, H * tcrossprod(flip), tolerance = 1e-8)
  shared <- function(L, H) {
    V <- solve(H)[problem$loading, problem$loading]
    .aghq_rank2_sigma_se(L, problem$index, V)
  }
  expect_equal(shared(a$L, H), shared(b$L, H2), tolerance = 1e-8)
})

test_that("shuffled rows and a fixed zero preserve the design and covariance", {
  dat <- w60_panel()
  dat$x <- sin(seq_len(nrow(dat)))
  dat <- dat[order(dat$x), ]
  fit <- gllvmTMB(
    y ~ 0 + trait + x + latent(0 + trait | site, d = 2, unique = FALSE),
    dat, unit = "site", trait = "trait", family = binomial(),
    Xcoef_fixed = c(traitb = 0),
    control = gllvmTMBcontrol(aghq = 4L, loading_ridge = Inf, se = FALSE)
  )
  info <- .aghq_rank2_information(fit)
  expect_identical(info$status, "ok")
  expect_null(fit$sd_report)
  expect_identical(names(info$se)[1:6], c("traita", "traitc", "traitd", "traite", "traitf", "x"))
  expect_equal(unname(info$Sigma), unname(tcrossprod(fit$report$Lambda_B)))
  expect_lt(abs(info$objective - fit$opt$objective), 1e-7)

  # Rebuild the design in the original rectangular order, independently
  # of the stored TMB indices. The fixed coefficient has no Hessian row.
  dat <- w60_panel()
  par <- fit$opt$par
  b <- append(unname(par[1:5]), 0, after = 1L)
  base <- matrix(b[as.integer(dat$trait)] + sin(seq_len(nrow(dat))) * par[6], ncol = 6)
  a <- .aghq_binary_eval(matrix(dat$y, ncol = 6), base, fit$report$Lambda_B,
                         .aghq_grid(2, 4))
  expect_equal(a$value, info$objective, tolerance = 1e-10)
  expect_equal(sum(a$base * sin(seq_len(nrow(dat)))), info$gradient[["x"]],
               tolerance = 1e-8)
})

test_that("fixed and loading penalties enter the objective and both derivatives once", {
  dat <- w60_panel()
  dat <- droplevels(dat[as.integer(dat$site) %% 4L == 0L, ])
  prior <- data.frame(coefficient = "traitb", mean = .25, sd = .65)
  fit <- suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE),
    dat, unit = "site", trait = "trait", family = binomial(),
    control = gllvmTMBcontrol(aghq = 5L, loading_ridge = 1.2, fixed_effect_priors = prior,
                              se = FALSE, aghq_multistart = FALSE, n_init = 1L)
  ), classes = "gllvmTMB_fixed_prior_map")
  info <- .aghq_rank2_information(fit)
  expect_identical(info$target, "local_posterior")
  expect_false(info$calibrated)
  par <- fit$opt$par
  problem <- .aghq_rank2_problem(fit)
  a <- problem$evaluate(par)
  raw <- .aghq_rank2_hessian(problem$evaluate, par, a$mode)$information
  ridge <- sum((par[7:17] / 1.2)^2) / 2
  precision <- c(0, 1 / .65^2, rep(0, 4), rep(1 / 1.2^2, 11))
  prior_g <- precision * unname(par)
  prior_g[2] <- (par[2] - .25) / .65^2
  expect_equal(info$objective, a$value - dnorm(par[[2]], .25, .65, log = TRUE) + ridge)
  expect_equal(unname(info$gradient), a$gradient + prior_g, tolerance = 1e-9)
  expect_equal(unname(info$information), raw + diag(precision), tolerance = 1e-9)
  unpenalised <- fit$tmb_obj$fixed_effect_priors
  expect_equal(unname(info$frozen$information),
               unpenalised$likelihood_he(par) + diag(precision), tolerance = 1e-9)
  expect_equal(unname(info$frozen$gradient),
               as.numeric(unpenalised$likelihood_gr(par)) + prior_g, tolerance = 1e-9)
  expect_gt(max(abs(info$frozen$gradient)), 0.005)
  expect_identical(info$status, "ok")
  expect_lt(max(abs(info$gradient)), 4e-4)
})

test_that("a stationary frozen tape can conceal a moving-node slope", {
  dat <- w60_panel()
  dat <- droplevels(dat[as.integer(dat$site) %% 4L == 0L, ])
  fit <- gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE),
    dat, unit = "site", trait = "trait", family = binomial(),
    control = gllvmTMBcontrol(aghq = 5L, loading_ridge = 1.2, se = FALSE,
                              aghq_multistart = FALSE, n_init = 1L)
  )
  info <- .aghq_rank2_information(fit)
  expect_true(fit$aghq$converged)
  expect_identical(info$target, "local_posterior")
  expect_lt(max(abs(info$frozen$gradient)), 4e-4)
  expect_gt(max(abs(info$gradient)), 0.005)
  expect_identical(info$status, "nonstationary")
  expect_null(info$vcov)
  expect_null(info$se)
  # Confirm the offending direction on the re-adapted, penalised objective.
  par <- fit$opt$par
  problem <- .aghq_rank2_problem(fit)
  objective <- function(x) {
    problem$evaluate(x)$value + sum((x[problem$loading] / 1.2)^2) / 2
  }
  j <- which.max(abs(info$gradient))
  step <- numeric(length(par))
  step[j] <- 1e-5
  slope <- (objective(par + step) - objective(par - step)) / 2e-5
  expect_lt(abs(slope - info$gradient[j]), 1e-7)
})

test_that("the total Hessian agrees with direct bivariate integration", {
  # For a mixed direction v the exact curvature of -log I is
  # (I'/I)^2 - I''/I. Integrate the probability and its derivatives
  # against the original N(0,I) density, with no mode or quadrature grid.
  y <- c(1, 0, 1, 0)
  theta <- c(.3, -.7, .15, -.1, .6, .85, -.35, .4, -.65, .25, -.5)
  v <- sin(seq_along(theta))
  loading <- function(x) cbind(x[c(5, 7:9)], c(0, x[c(6, 10:11)]))
  L <- loading(theta)
  D <- loading(v)
  integral <- function(order) {
    outer_density <- function(z1) {
      inner <- function(z2) {
        z <- cbind(z1, z2)
        eta <- sweep(tcrossprod(z, L), 2, theta[1:4], "+")
        direction <- sweep(tcrossprod(z, D), 2, v[1:4], "+")
        pr <- plogis(eta)
        score <- rowSums((rep(y, each = length(z2)) - pr) * direction)
        w <- rowSums(pr * plogis(-eta) * direction^2)
        mass <- exp(rowSums(plogis(sweep(eta, 2, 2 * y - 1, "*"), log.p = TRUE)))
        mass * dnorm(z2) * switch(order + 1L, 1, score, score^2 - w)
      }
      dnorm(z1) * integrate(inner, -9, 9, rel.tol = 1e-10)$value
    }
    integrate(Vectorize(outer_density), -9, 9, rel.tol = 1e-10)$value
  }
  I <- vapply(0:2, integral, numeric(1))
  grid <- .aghq_grid(2L, 21L)
  evaluate <- function(x, mode = NULL) {
    a <- .aghq_binary_eval(rbind(y), rbind(x[1:4]), loading(x), grid, mode)
    a$gradient <- c(a$base, a$L[c(1, 6, 2:4, 7:8)])
    a
  }
  a <- evaluate(theta)
  H <- .aghq_rank2_hessian(evaluate, theta, a$mode)$information
  expect_equal(a$value, -log(I[1]), tolerance = 1e-9)
  expect_equal(sum(a$gradient * v), -I[2] / I[1], tolerance = 1e-8)
  expect_equal(sum(v * (H %*% v)), (I[2] / I[1])^2 - I[3] / I[1], tolerance = 1e-7)
  expect_gt(max(abs(H[1:4, 5:11])), 0.01)
})

test_that("positive quadrature curvature cannot identify eight parameters from seven probabilities", {
  dat <- w60_panel()
  dat <- droplevels(dat[dat$trait %in% letters[1:3], ])
  fit <- gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | site, d = 2, unique = FALSE),
    dat, unit = "site", trait = "trait", family = binomial(),
    control = gllvmTMBcontrol(aghq = 4L, loading_ridge = Inf, se = FALSE)
  )
  expect_length(fit$opt$par, 8)
  info <- .aghq_rank2_information(fit)
  expect_identical(info$status, "insufficient_patterns")
  expect_null(info$vcov)
  expect_null(info$se)
  expect_null(info$Sigma_se)
  # Two distinct site designs allow up to 14 probabilities. The dimension
  # check alone should no longer reject. Do not evaluate a modified fit.
  fit$tmb_data$X_fix[1, 1] <- 2
  expect_false(.aghq_rank2_problem(fit)$insufficient_patterns)
})

test_that("failed fits, nonstationary estimates and unsafe curvature have no SE", {
  fit <- w60_fit()
  failed <- fit
  failed$aghq$converged <- FALSE
  result <- .aghq_rank2_information(failed)
  expect_identical(result$status, "fit_not_converged")
  expect_null(result$se)
  expect_null(result$vcov)
  expect_null(result$Sigma_se)

  zero <- matrix(0, 2, 2)
  for (H in list(diag(c(0, 1)), matrix(c(1, 2, 2, 1), 2), matrix(1, 2, 2),
                 diag(c(1, Inf)), diag(c(1, 1e-320)), matrix(c(1, 1, 1, 1 + 1e-10), 2))) {
    bad <- .aghq_rank2_inverse(H, zero)
    expect_false(identical(bad$status, "ok"))
    expect_null(bad$vcov)
  }
  expect_identical(.aghq_rank2_inverse(diag(2), diag(2))$status, "unstable_information")
  expect_equal(.aghq_rank2_inverse(diag(c(1e-10, 1e10)), zero)$vcov, diag(c(1e10, 1e-10)))
  # A zero row has zero first derivative for its own shared variance.
  # First-order uncertainty for that entry is unavailable.
  L <- cbind(c(1, 0, 0), c(0, 2, 0))
  S <- .aghq_rank2_sigma_se(L, c(1, 5, 2, 3, 6), diag(5))
  expect_true(is.na(S[3, 3]))
  expect_equal(S[3, 1:2], c(1, 2))
})

test_that("unsupported fits and stale input are rejected with guidance", {
  fit <- w60_fit()
  reject <- function(object, next_step) {
    expect_error(.aghq_rank2_information(object), next_step, class = "rlang_error")
  }
  reject(list(), "Use latent")
  other <- fit
  other$aghq$used <- FALSE
  reject(other, "Use latent")
  other <- fit
  other$d_B <- 1L
  reject(other, "Use latent")
  for (field in c("n_trials", "weights_i", "family_id_vec", "link_id_vec",
                  "is_y_observed", "y")) {
    other <- fit
    other$tmb_data[[field]][1] <- 2
    reject(other, "Use one observed")
  }
  other <- fit
  other$tmb_data$site_id[1] <- other$tmb_data$site_id[2]
  reject(other, "Use one observed")
  other <- fit
  other$tmb_map$theta_rr_B <- factor(1:11)
  reject(other, "Use ordinary")
  other <- fit
  other$tmb_map$b_fix <- factor(c(1, 1, 2:5))
  reject(other, "Use ordinary")
  other <- fit
  other$aghq$k <- 9L
  reject(other, "Refit in this R session")
  other <- fit
  other$opt$objective <- other$opt$objective + 1
  reject(other, "Refit the original data")
})
