## Issue #2293: default restarts can agree on an inferior Gaussian optimum
## when ordinary unique Psi sits next to a second covariance term. Extra
## starts recover the better optimum without changing n_init.

.issue_2293_data <- function(seed = 1L) {
  set.seed(seed)
  n1 <- 30L
  n2 <- 5L
  N <- n1 * n2
  A <- ape::vcv(ape::rcoal(n1), corr = TRUE)
  K <- exp(-3 * as.matrix(stats::dist(cbind(stats::runif(n1), stats::runif(n1)))))
  C <- t(chol(A))
  dd <- expand.grid(trait = 1:4, rep = seq_len(n2), sp = seq_len(n1))
  obs <- (dd$sp - 1L) * n2 + dd$rep
  x <- stats::rnorm(N)
  lon <- stats::runif(N)
  lat <- stats::runif(N)
  P <- C %*% stats::rnorm(n1) %*% t(c(.8, .5, -.4, .6)) +
    C %*% matrix(stats::rnorm(n1 * 4, sd = .4), n1)
  P2 <- t(chol(K)) %*% stats::rnorm(n1) %*% t(c(.4, -.5, .4, .6))
  S <- C %*% matrix(stats::rnorm(n1 * 4, sd = .5), n1)
  E <- stats::rnorm(N) %*% t(c(.5, .3, -.4, .5)) +
    matrix(stats::rnorm(N * 4, sd = .5), N)
  ix <- cbind(dd$sp, dd$trait)
  dd$value <- P[ix] + P2[ix] + S[ix] * x[obs] + E[cbind(obs, dd$trait)] +
    sin(5 * lon[obs]) * c(.6, -.4, .5, .3)[dd$trait]
  dd$species <- factor(rownames(A)[dd$sp], levels = rownames(A))
  dd$trait <- factor(paste0("t", dd$trait))
  dd$obs <- factor(obs)
  dd$x <- x[obs]
  rownames(A) <- colnames(A) <- levels(dd$species)
  rownames(K) <- colnames(K) <- levels(dd$species)
  list(data = dd, A = A, K = K)
}

.issue_2293_fit <- function(formula, dd, n_init = 3L, ...) {
  suppressMessages(suppressWarnings(gllvmTMB(
    formula, data = dd, trait = "trait", unit = "obs", cluster = "species",
    silent = TRUE, control = gllvmTMBcontrol(se = FALSE, n_init = n_init, ...)
  )))
}

.issue_2293_gated_data <- function(n_traits, seed = 1L, n_sp = 8L, n_rep = 2L) {
  set.seed(seed)
  A <- ape::vcv(ape::rcoal(n_sp), corr = TRUE)
  C <- t(chol(A))
  dd <- expand.grid(trait = seq_len(n_traits), rep = seq_len(n_rep), sp = seq_len(n_sp))
  obs <- (dd$sp - 1L) * n_rep + dd$rep
  N <- n_sp * n_rep
  lam <- seq(0.7, -0.4, length.out = n_traits)
  P <- C %*% stats::rnorm(n_sp) %*% t(lam) +
    C %*% matrix(stats::rnorm(n_sp * n_traits, sd = 0.4), n_sp)
  E <- stats::rnorm(N) %*% t(lam / 2) +
    matrix(stats::rnorm(N * n_traits, sd = 0.5), N)
  dd$value <- P[cbind(dd$sp, dd$trait)] + E[cbind(obs, dd$trait)]
  dd$species <- factor(rownames(A)[dd$sp], levels = rownames(A))
  dd$trait <- factor(paste0("t", dd$trait))
  dd$obs <- factor(obs)
  rownames(A) <- colnames(A) <- levels(dd$species)
  list(data = dd, A = A)
}

test_that("#2293 default n_init stays 3 and ordinary latent restarts are unchanged", {
  expect_equal(gllvmTMBcontrol()$n_init, 3L)
  sim <- simulate_site_trait(
    n_sites = 40, n_species = 10, n_traits = 3,
    mean_species_per_site = 4,
    Lambda_B = matrix(c(1.0, 0.7, -0.3, 0.3, -0.5, 0.8), nrow = 3, ncol = 2),
    psi_B = c(0.3, 0.3, 0.3),
    seed = 7
  )
  fit <- gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 2),
    data = sim$data, unit = "site",
    control = gllvmTMBcontrol(n_init = 3, init_jitter = 0.2, se = FALSE)
  )
  expect_equal(
    fit$restart_history$start_label,
    c("initial", "svd", "jitter", "jitter")
  )
})

test_that("#2293 extra starts recover the better phylo_latent optimum", {
  skip_on_cran()
  skip_if_not_installed("ape")
  fx <- .issue_2293_data(1L)
  fit <- .issue_2293_fit(
    value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
      latent(0 + trait | obs, d = 1),
    fx$data
  )
  expect_equal(fit$opt$convergence, 0L)
  expect_true(all(c("split_svd", "unique1", "unique2", "unique3", "unique4") %in%
                    fit$restart_history$start_label))
  expect_equal(sum(fit$restart_history$start_label == "jitter"), 2L)
  ## Issue default was 773.485; n_init = 20 found 764.549.
  expect_lt(fit$opt$objective, 770)
  expect_equal(fit$opt$objective, 764.548904, tolerance = 1e-3)
})

test_that("#2293 extra starts recover the phylo_latent slope optimum", {
  skip_on_cran()
  skip_if_not_installed("ape")
  fx <- .issue_2293_data(2L)
  fit <- .issue_2293_fit(
    value ~ 0 + trait + phylo_latent(1 + x | species, d = 1, vcv = fx$A) +
      latent(0 + trait | obs, d = 1),
    fx$data
  )
  expect_equal(fit$opt$convergence, 0L)
  ## Issue default was 773.104; n_init = 20 found 750.146.
  expect_lt(fit$opt$objective, 760)
  expect_equal(fit$opt$objective, 750.1462, tolerance = 1e-3)
})

test_that("#2300 small simple Gaussian fits still use ten default starts", {
  skip_on_cran()
  set.seed(1)
  p <- 4L
  n <- 25L
  y <- matrix(stats::rnorm(p * n), p)
  data <- data.frame(
    y = c(y),
    trait = factor(rep(seq_len(p), n)),
    unit = factor(rep(seq_len(n), each = p))
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = data, trait = "trait", unit = "unit",
    control = gllvmTMBcontrol(se = FALSE)
  )))
  labels <- fit$restart_history$start_label
  expect_identical(sum(labels != "svd"), 10L)
  expect_false(any(grepl("^unique[0-9]+$|^split_svd$", labels)))
})

test_that("#2293 extra starts are added once and capped at five unique starts", {
  skip_on_cran()
  skip_if_not_installed("ape")
  expected <- c(`4` = 4L, `10` = 5L, `20` = 5L)
  for (Tn in c(4L, 10L, 20L)) {
    fx <- .issue_2293_gated_data(Tn, seed = 1L)
    fit <- .issue_2293_fit(
      value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
        latent(0 + trait | obs, d = 1),
      fx$data
    )
    labels <- fit$restart_history$start_label
    n_unique <- sum(grepl("^unique[0-9]+$", labels))
    expect_identical(n_unique, unname(expected[[as.character(Tn)]]), info = paste("T", Tn))
    expect_true("split_svd" %in% labels, info = paste("T", Tn))
    expect_identical(sum(labels == "jitter"), 2L, info = paste("T", Tn))
    expect_identical(
      length(labels),
      1L + as.integer("svd" %in% labels) + 2L + 1L + n_unique,
      info = paste("T", Tn)
    )
  }
})

test_that("#2293 second_term_starts = FALSE matches the ordinary restart set", {
  skip_on_cran()
  skip_if_not_installed("ape")
  fx <- .issue_2293_data(1L)
  form <- value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
    latent(0 + trait | obs, d = 1)
  off <- .issue_2293_fit(form, fx$data, second_term_starts = FALSE)
  expect_false(any(grepl("^unique[0-9]+$|^split_svd$", off$restart_history$start_label)))
  expect_identical(
    off$restart_history$start_label,
    c("initial", "svd", "jitter", "jitter")
  )
  expect_identical(nrow(off$restart_history), 4L)
  ## Issue default on main was 773.485.
  expect_equal(off$opt$objective, 773.485, tolerance = 1e-2)
})

test_that("#2293 initial inner state is kept when n_init = 1 and it wins the basin", {
  skip_on_cran()
  skip_if_not_installed("ape")
  seed <- NA_integer_
  for (s in seq_len(100L)) {
    fx <- .issue_2293_gated_data(4L, seed = s)
    form <- value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
      latent(0 + trait | obs, d = 1)
    fit_try <- suppressMessages(suppressWarnings(gllvmTMB(
      form, data = fx$data, trait = "trait", unit = "obs", cluster = "species",
      silent = TRUE,
      control = gllvmTMBcontrol(
        se = FALSE, n_init = 1L, svd_start = FALSE, second_term_starts = TRUE
      )
    )))
    rh <- fit_try$restart_history
    sel <- which(rh$selected)[1L]
    labs <- rh$start_label
    if (identical(sel, 1L) && identical(labs[1L], "initial") &&
        any(grepl("^unique[0-9]+$|^split_svd$", labs))) {
      seed <- s
      break
    }
  }
  if (is.na(seed)) {
    skip("no seed in 1:100 where the initial start wins with second-term extras")
  }
  fx <- .issue_2293_gated_data(4L, seed = seed)
  form <- value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
    latent(0 + trait | obs, d = 1)
  ctrl <- function(...) gllvmTMBcontrol(
    se = FALSE, n_init = 1L, svd_start = FALSE, silent = TRUE, ...
  )
  .pkg_state <- function() get(".gllvmTMB_state", envir = asNamespace("gllvmTMB"))
  clear_snap <- function() {
    st <- .pkg_state()
    st$restart_loop_snapshot <- NULL
  }
  withr::local_options(gllvmTMB.test.restart_loop_snapshot = TRUE)
  clear_snap()
  fit_on <- suppressMessages(suppressWarnings(gllvmTMB(
    form, fx$data, trait = "trait", unit = "obs", cluster = "species",
    control = ctrl(second_term_starts = TRUE)
  )))
  snap <- .pkg_state()$restart_loop_snapshot
  clear_snap()
  fit_ref <- suppressMessages(suppressWarnings(gllvmTMB(
    form, fx$data, trait = "trait", unit = "obs", cluster = "species",
    control = ctrl(second_term_starts = FALSE)
  )))
  expect_identical(which(fit_on$restart_history$selected), 1L)
  expect_false(is.null(snap$best_state))
  expect_identical(snap$best_i, 1L)
  expect_equal(
    snap$best_state$last.par.best, fit_ref$tmb_obj$env$last.par.best,
    tolerance = 1e-6
  )
  modes_on <- fit_on$tmb_obj$env$parList(
    fit_on$opt$par, par = fit_on$tmb_obj$env$last.par.best
  )
  modes_ref <- fit_ref$tmb_obj$env$parList(
    fit_ref$opt$par, par = fit_ref$tmb_obj$env$last.par.best
  )
  expect_equal(modes_on$z_B, modes_ref$z_B, tolerance = 1e-6)
  expect_equal(
    as.numeric(logLik(fit_on)), as.numeric(logLik(fit_ref)), tolerance = 1e-6
  )
  expect_equal(fit_on$opt$objective, fit_ref$opt$objective, tolerance = 1e-6)
  pred_vec <- function(fit) {
    pred <- predict(fit, type = "link")
    if (is.list(pred) && !is.null(pred$est)) pred$est else pred
  }
  expect_equal(as.numeric(pred_vec(fit_on)), as.numeric(pred_vec(fit_ref)),
               tolerance = 1e-5)
  expect_equal(fit_on$report$eta, fit_ref$report$eta, tolerance = 1e-5)
})

test_that("#2293 unique starts stay scale-equivariant when one trait is multiplied by 1000", {
  skip_on_cran()
  skip_if_not_installed("ape")
  fx <- .issue_2293_data(1L)
  form <- value ~ 0 + trait + phylo_latent(species, d = 1, vcv = fx$A) +
    latent(0 + trait | obs, d = 1)
  base <- .issue_2293_fit(form, fx$data)
  scaled <- fx$data
  trait1 <- scaled$trait == levels(scaled$trait)[1L]
  scaled$value[trait1] <- scaled$value[trait1] * 1000
  fit <- .issue_2293_fit(form, scaled)
  n_trait <- sum(trait1)
  jacobian <- n_trait * log(1000)
  expect_equal(fit$opt$objective - jacobian, base$opt$objective, tolerance = 1e-2)
  expect_equal(fit$opt$convergence, 0L)
})

## Species `indep()` next to `latent(d = 1)`. On these seeds the ordinary
## starts converge, and an extra start reaches the same optimum (objective
## lower by about 3e-8) further along a species variance going to zero,
## where the Hessian is no longer positive definite.
.issue_2293_tie_data <- function(seed) {
  set.seed(seed)
  ns <- 20L
  nr <- 6L
  N <- ns * nr
  dd <- expand.grid(trait = 1:4, rep = seq_len(nr), sp = seq_len(ns))
  obs <- (dd$sp - 1L) * nr + dd$rep
  E <- stats::rnorm(N) %*% t(c(.9, .5, -.4, .5)) +
    matrix(stats::rnorm(N * 4), N) %*% diag(c(.5, .05, .5, .5))
  dd$value <- E[cbind(obs, dd$trait)]
  dd$species <- factor(dd$sp)
  dd$trait <- factor(paste0("t", dd$trait))
  dd$obs <- factor(obs)
  dd
}

.issue_2293_tie_fit <- function(dd, ...) {
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + indep(0 + trait | species) +
      latent(0 + trait | obs, d = 1),
    data = dd, trait = "trait", unit = "obs", cluster = "species",
    control = gllvmTMBcontrol(...)
  )))
}

test_that("#2293 a tie with an extra start keeps the ordinary fit and its health", {
  skip_on_cran()
  for (seed in c(105L, 106L, 109L, 110L)) {
    dd <- .issue_2293_tie_data(seed)
    off <- .issue_2293_tie_fit(dd, second_term_starts = FALSE)
    fit <- .issue_2293_tie_fit(dd)
    info <- paste("seed", seed)
    expect_identical(off$fit_health$convergence_status, "converged", info = info)
    expect_identical(fit$fit_health$convergence_status, "converged", info = info)
    expect_true(fit$fit_health$converged, info = info)
    expect_true(fit$fit_health$pd_hessian, info = info)
    expect_identical(fit$opt$par, off$opt$par, info = info)
    expect_identical(
      fit$restart_history$start_label[fit$restart_history$selected],
      off$restart_history$start_label[off$restart_history$selected],
      info = info
    )
  }
})

test_that("#2293 a winning unique start flags unit uniqueness only near zero", {
  skip_on_cran()
  fit <- .issue_2293_tie_fit(
    .issue_2293_tie_data(105L), second_term_starts = FALSE
  )
  ## Present the fit as one won by a unique start with a flat direction
  ## elsewhere; unit uniqueness of trait 1 is far from zero.
  fit$restart_history$start_label[fit$restart_history$selected] <- "unique1"
  fit$fit_health$pd_hessian <- FALSE
  out <- gllvmTMB:::.gllvmTMB_unique_start_boundary_check(fit)
  expect_identical(
    out$fit_health$boundary_params, fit$fit_health$boundary_params
  )
  expect_identical(
    out$fit_health$convergence_status, fit$fit_health$convergence_status
  )

  fit$report$sd_B[1L] <- 1e-6
  out <- gllvmTMB:::.gllvmTMB_unique_start_boundary_check(fit)
  expect_true("uniqueness_unit_t1" %in% out$fit_health$boundary_params$name)
  expect_identical(out$fit_health$convergence_status, "boundary")
  expect_false(out$fit_health$converged)
})
