## refs #2050: the fixed sigma_eps is 1/1000 of the smallest within-trait SD for
## Gaussian traits, with sqrt(machine epsilon) only when no trait has a usable
## SD. Lognormal traits, whose residual is on the log scale, use the SD of log(y)
## and keep a lower limit of 1e-6.

capture_note <- function(expr) {
  msgs <- character()
  withCallingHandlers(expr, message = function(m) {
    msgs <<- c(msgs, conditionMessage(m))
    invokeRestart("muffleMessage")
  })
  ## collapse whitespace: cli wraps long lines at the console width
  gsub("[[:space:]]+", " ", paste(msgs, collapse = "\n"))
}

test_that(".sigma_eps_autosuppress_pin scales with sd(y) (#2050)", {
  expect_equal(
    gllvmTMB:::.sigma_eps_autosuppress_pin(2),
    0.002
  )
  expect_equal(
    gllvmTMB:::.sigma_eps_autosuppress_pin(6.4e-7),
    6.4e-10
  )
  expect_equal(
    gllvmTMB:::.sigma_eps_autosuppress_pin(0),
    sqrt(.Machine$double.eps)
  )
})

test_that("auto-suppress note reports 1/1000 of sd(y) for the scaled pin (#2050)", {
  data_sd <- 6.4e-7
  pin <- gllvmTMB:::.sigma_eps_autosuppress_pin(data_sd)
  note <- capture_note(
    gllvmTMB:::.inform_sigma_eps_autosuppress("site", pin, data_sd)
  )
  expect_match(note, "(1/1000 of the smallest within-trait SD)", fixed = TRUE)
  expect_match(note, paste0("Fixed at ", format(signif(pin, 3))), fixed = TRUE)
  expect_false(grepl("absolute floor", note, fixed = TRUE))
})

test_that("auto-suppress note says 1/1000 of sd(y) at ordinary scale (#2050)", {
  note <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress("site", 0.002, 2))
  expect_match(note, "(1/1000 of the smallest within-trait SD)", fixed = TRUE)
  expect_false(grepl("floor", note, fixed = TRUE))
  note2 <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress("site", 0.01))
  expect_match(note2, "1/1000 of the smallest within-trait SD", fixed = TRUE)
})

test_that("auto-suppress note does not claim 1/1000 of sd(y) without a usable sd (#2050)", {
  for (data_sd in c(0, NA)) {
    pin <- gllvmTMB:::.sigma_eps_autosuppress_pin(data_sd)
    expect_equal(pin, sqrt(.Machine$double.eps))
    note <- capture_note(
      gllvmTMB:::.inform_sigma_eps_autosuppress("site", pin, data_sd)
    )
    expect_match(note, "a tiny number, because no trait has a usable SD", fixed = TRUE)
    expect_false(grepl("1/1000", note, fixed = TRUE))
  }
})

test_that("lognormal traits keep the lower limit and the note says so (#2050)", {
  pin <- gllvmTMB:::.sigma_eps_autosuppress_pin
  expect_equal(pin(6.4e-7, lognormal = TRUE), 1e-6)
  expect_equal(pin(2, lognormal = TRUE), 0.002)
  expect_equal(pin(6.4e-7, lognormal = c(FALSE, TRUE)), c(6.4e-10, 1e-6))
  note <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress(
    "site", pin(6.4e-7, lognormal = c(FALSE, TRUE)), 6.4e-7
  ))
  expect_match(
    note, paste("6.4e-10 (1/1000 of the smallest within-trait SD) and",
                "1e-06 (the lower limit for lognormal"),
    fixed = TRUE
  )
  ## Both slots hold the same value at ordinary scale, so it is named once.
  note <- capture_note(gllvmTMB:::.inform_sigma_eps_autosuppress(
    "site", pin(2, lognormal = c(FALSE, TRUE)), 2
  ))
  expect_match(note, "Fixed at 0.002 (1/1000 of the smallest within-trait SD) to keep", fixed = TRUE)
})

test_that("a lognormal fit in tiny units keeps its fixed residual SD (#2050)", {
  skip_on_cran()
  set.seed(1150L)
  n <- 40L
  log_y <- outer(stats::rnorm(n), c(0.9, -0.4, 0.6)) +
    matrix(stats::rnorm(n * 3L, sd = 0.35), n, 3L)
  fit_at <- function(unit) {
    dd <- data.frame(
      unit = factor(rep(seq_len(n), each = 3L)),
      trait = factor(rep(paste0("t", 1:3), n)),
      value = unit * exp(as.vector(t(log_y)))
    )
    suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = dd, trait = "trait", unit = "unit",
      family = gllvmTMB::lognormal(), silent = TRUE,
      control = gllvmTMB::gllvmTMBcontrol(se = FALSE)
    )))
  }
  sds <- function(fit) {
    sqrt(diag(suppressMessages(
      gllvmTMB::extract_Sigma(fit, level = "unit", part = "total")
    )$Sigma))
  }
  tiny <- fit_at(1e-6)
  ref <- fit_at(1)
  ## The pin comes from log(y), so the units of y do not enter it (#2323).
  expect_equal(as.numeric(tiny$report$sigma_eps),
               as.numeric(ref$report$sigma_eps))
  expect_equal(sds(tiny), sds(ref), tolerance = 0.01)
})

test_that("a failed fit of a tiny Gaussian response says to rescale it (#2050)", {
  history <- data.frame(
    restart = 1L, start_label = "initial", objective = NA_real_,
    convergence = NA_integer_, message = "NA/NaN gradient evaluation"
  )
  err <- function(...) conditionMessage(expect_error(
    gllvmTMB:::.gllvmTMB_abort_all_restarts_failed(history, ...),
    class = "gllvmTMB_all_restarts_failed"
  ))
  expect_match(gsub("[[:space:]]+", " ", err(data_sd = 6.4e-7)),
               "very small (SD 6.4e-07). Divide it by its standard deviation",
               fixed = TRUE)
  expect_false(grepl("Divide it", err(data_sd = 2), fixed = TRUE))
  expect_false(grepl("Divide it", err(), fixed = TRUE))
})

test_that("a tiny Gaussian response that did not converge is an error (#2050)", {
  check <- gllvmTMB:::.gllvmTMB_check_tiny_response_fit
  err <- expect_error(
    check(list(convergence = 1L), 1e-5),
    class = "gllvmTMB_tiny_response_not_converged"
  )
  expect_match(gsub("[[:space:]]+", " ", conditionMessage(err)),
               "very small (SD 1e-05). Divide it by its standard deviation",
               fixed = TRUE)
  expect_no_error(check(list(convergence = 0L), 1e-5))
  for (data_sd in c(1, 0, NA)) {
    expect_no_error(check(list(convergence = 1L), data_sd))
  }
})

test_that("the tiny-response error needs a fixed residual SD and tiny units (#2050)", {
  skip_on_cran()
  set.seed(1150L)
  n <- 30L
  Y <- outer(stats::rnorm(n), c(0.9, -0.4, 0.6)) +
    matrix(stats::rnorm(n * 3L, sd = 0.35), n, 3L)
  ## One optimiser step, so the fit never converges.
  one_step <- function(unit, unique) {
    dd <- data.frame(
      unit = factor(rep(seq_len(n), each = 3L)),
      trait = factor(rep(paste0("t", 1:3), n)),
      value = unit * as.vector(t(Y))
    )
    f <- if (unique) {
      value ~ 0 + trait + latent(0 + trait | unit, d = 1)
    } else {
      value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE)
    }
    suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
      f, data = dd, trait = "trait", unit = "unit", silent = TRUE,
      control = gllvmTMB::gllvmTMBcontrol(
        se = FALSE, optArgs = list(control = list(iter.max = 1L, eval.max = 2L))
      )
    )))
  }
  expect_error(one_step(1e-4, TRUE),
               class = "gllvmTMB_tiny_response_not_converged")
  expect_false(one_step(1, TRUE)$opt$convergence == 0L)
  expect_false(one_step(1e-4, FALSE)$opt$convergence == 0L)
})

test_that("a two-level latent() fit in tiny units is right or an error (#2050)", {
  skip_on_cran()
  two_level <- function(seed, unit) {
    set.seed(seed)
    n1 <- 30L
    n2 <- 5L
    dd <- expand.grid(trait = 1:4, rep = seq_len(n2), site = seq_len(n1))
    obs <- (dd$site - 1L) * n2 + dd$rep
    B <- stats::rnorm(n1) %*% t(c(.8, .5, -.4, .6)) +
      matrix(stats::rnorm(n1 * 4L, sd = .4), n1)
    W <- stats::rnorm(n1 * n2) %*% t(c(.5, .3, -.4, .5)) +
      matrix(stats::rnorm(n1 * n2 * 4L, sd = .5), ncol = 4L)
    dd$value <- unit * (B[cbind(dd$site, dd$trait)] + W[cbind(obs, dd$trait)])
    dd$trait <- factor(paste0("t", dd$trait))
    dd$site <- factor(dd$site)
    dd$obs <- factor(obs)
    fit <- suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | site, d = 1) +
        latent(0 + trait | obs, d = 1),
      data = dd, trait = "trait", unit = "site", unit_obs = "obs",
      silent = TRUE, control = gllvmTMB::gllvmTMBcontrol(se = FALSE)
    )))
    unlist(lapply(c("unit", "unit_obs"), function(level) {
      sqrt(diag(suppressMessages(
        gllvmTMB::extract_Sigma(fit, level = level, part = "total")
      )$Sigma))
    })) / unit
  }
  ## At 1e-5 most of these data sets used to return SDs 1e5 times too large.
  for (seed in 1:4) {
    sds <- tryCatch(
      two_level(seed, 1e-5),
      gllvmTMB_tiny_response_not_converged = function(e) NULL,
      gllvmTMB_all_restarts_failed = function(e) {
        expect_match(conditionMessage(e), "Divide it by", fixed = TRUE)
        NULL
      }
    )
    if (!is.null(sds)) expect_equal(sds, two_level(seed, 1), tolerance = 0.01)
  }
  expect_equal(two_level(1L, 1e-4), two_level(1L, 1), tolerance = 0.01)
})

test_that("the lowest possible Gaussian objective is right (#2050)", {
  bound <- gllvmTMB:::.gllvmTMB_gaussian_objective_bound
  w <- c(1, 0.5, 0, 2)
  sd <- 1e-8
  ## Reached when every row sits exactly on its mean.
  best <- -sum(w * stats::dnorm(0, 0, sd, log = TRUE))
  expect_lte(bound(log(sd), w), best)
  expect_equal(bound(log(sd), w), best, tolerance = 1e-5)
})

## Data set `seed` of a grid of spatial fits. With only restarts in the raw units
## of the response times 3e-5, those of seed 1 (unweighted) and seed 3 (weighted)
## stopped at different optima, or ran away to an impossible objective, and which
## one was returned depended on the BLAS.
fit_spatial_2050 <- function(seed, unit, weighted = FALSE,
                             control = gllvmTMB::gllvmTMBcontrol(se = FALSE)) {
  set.seed(seed)
  n_species <- 25L
  n_obs <- 125L
  tree <- ape::rcoal(n_species)
  invisible(stats::rnorm(n_species * 10L))
  obs_score <- stats::rnorm(n_obs)
  obs_noise <- matrix(stats::rnorm(n_obs * 3L, sd = 0.5), ncol = 3L)
  x <- stats::rnorm(n_obs)
  group_effect <- stats::rnorm(8L, sd = 0.5)
  lon <- stats::runif(n_obs)
  lat <- stats::runif(n_obs)
  dd <- expand.grid(trait = paste0("t", 1:3), rep = 1:5,
                    species = paste0("s", seq_len(n_species)))
  dd$obs <- factor(paste(dd$species, dd$rep))
  o <- as.integer(dd$obs)
  t <- as.integer(dd$trait)
  dd$lon <- lon[o]
  dd$lat <- lat[o]
  y <- (obs_score %*% t(c(0.5, 0.3, -0.4)) + obs_noise)[cbind(o, t)] +
    0.3 * x[o] + group_effect[as.integer(factor(o %% 8L))] +
    sin(4 * dd$lon) * c(0.6, -0.4, 0.5)[t]
  dd$value <- unit * y
  set.seed(99)
  w <- if (weighted) stats::runif(nrow(dd), 0.5, 2) else rep(1, nrow(dd))
  suppressWarnings(suppressMessages({
    mesh <- gllvmTMB::make_mesh(dd, c("lon", "lat"), cutoff = 0.12)
    gllvmTMB::gllvmTMB(
      value ~ 0 + trait + spatial_indep(0 + trait | coords, mesh = mesh) +
        latent(0 + trait | obs, d = 1),
      data = dd, trait = "trait", unit = "obs", weights = w, silent = TRUE,
      control = control
    )
  }))
}

test_that("a tiny spatial fit does not depend on the units (#2050)", {
  skip_on_cran()
  skip_if_not_installed("fmesher")
  sds <- function(fit) {
    sqrt(diag(suppressMessages(
      gllvmTMB::extract_Sigma(fit, level = "unit", part = "total")
    )$Sigma))
  }
  for (weighted in c(FALSE, TRUE)) {
    seed <- if (weighted) 3L else 1L
    tiny <- fit_spatial_2050(seed, 3e-5, weighted)
    expect_equal(sds(tiny) / 3e-5, sds(fit_spatial_2050(seed, 1, weighted)),
                 tolerance = 0.001)
    ## Every start in units of sd(y) reaches the same optimum, as at unit scale.
    history <- tiny$restart_history
    scaled <- history[grepl("(sd units)", history$start_label, fixed = TRUE), ]
    expect_identical(nrow(scaled), nrow(history) %/% 2L)
    expect_true(all(scaled$success))
    expect_equal(scaled$objective, rep(tiny$opt$objective, nrow(scaled)),
                 tolerance = 1e-6)
    ## A runaway restart in the raw units is not the one returned.
    expect_true(history$success[history$selected])
  }
})

## Four traits on 30 species with a tree and a second kernel, five observations
## per species, response SD near `unit`.
species_data_2050 <- function(seed) {
  set.seed(seed)
  n1 <- 30L
  n2 <- 5L
  N <- n1 * n2
  A <- ape::vcv(ape::rcoal(n1), corr = TRUE)
  K <- exp(-3 * as.matrix(stats::dist(cbind(stats::runif(n1), stats::runif(n1)))))
  dimnames(K) <- dimnames(A)
  C <- t(chol(A))
  dd <- expand.grid(trait = 1:4, rep = seq_len(n2), sp = seq_len(n1))
  obs <- (dd$sp - 1L) * n2 + dd$rep
  x <- stats::rnorm(N)
  lon <- stats::runif(N)
  invisible(stats::runif(N))
  P <- C %*% stats::rnorm(n1) %*% t(c(.8, .5, -.4, .6)) +
    C %*% matrix(stats::rnorm(n1 * 4L, sd = .4), n1)
  P2 <- t(chol(K)) %*% stats::rnorm(n1) %*% t(c(.4, -.5, .4, .6))
  S <- C %*% matrix(stats::rnorm(n1 * 4L, sd = .5), n1)
  W <- stats::rnorm(N) %*% t(c(.5, .3, -.4, .5)) +
    matrix(stats::rnorm(N * 4L, sd = .5), N)
  ix <- cbind(dd$sp, dd$trait)
  dd$value <- P[ix] + P2[ix] + S[ix] * x[obs] + W[cbind(obs, dd$trait)] +
    sin(5 * lon[obs]) * c(.6, -.4, .5, .3)[dd$trait]
  dd$species <- factor(rownames(A)[dd$sp], levels = rownames(A))
  dd$trait <- factor(paste0("t", dd$trait))
  dd$obs <- factor(obs)
  list(data = dd, A = A, K = K)
}

test_that("a tiny phylo or kernel fit is no worse than its raw-unit restarts (#2050)", {
  skip_on_cran()
  m <- species_data_2050(1L)
  A <- m$A
  K <- m$K
  unit <- 1e-4
  dd <- m$data
  dd$value <- unit * dd$value
  models <- list(
    phylo = value ~ 0 + trait + phylo_indep(0 + trait | species, vcv = A) +
      latent(0 + trait | obs, d = 1),
    kernel = value ~ 0 + trait +
      kernel_latent(species, K = A, d = 1, name = "k1") +
      kernel_latent(species, K = K, d = 1, name = "k2") +
      latent(0 + trait | obs, d = 1)
  )
  for (name in names(models)) {
    model <- models[[name]]
    fit <- suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
      model, data = dd, trait = "trait", unit = "obs", cluster = "species",
      silent = TRUE, control = gllvmTMB::gllvmTMBcontrol(se = FALSE)
    )))
    history <- fit$restart_history
    scaled <- grepl("(sd units)", history$start_label, fixed = TRUE)
    expect_identical(history$start_label[scaled],
                     paste(history$start_label[!scaled], "(sd units)"))
    usable <- history$success & history$convergence == 0L
    if (name == "phylo") {
      ## In this data set the raw-unit restarts reach the better optimum: with
      ## restarts in units of sd(y) alone the fit is several units worse.
      expect_gt(min(history$objective[scaled & usable]),
                min(history$objective[!scaled & usable]) + 2)
    } else {
      ## refs #2323: this no longer holds for the two-kernel model. With the
      ## fixed sigma_eps taken from the smallest within-trait SD, both sets of
      ## restarts stop at 755.70 (negative log-likelihood in unit-scale terms),
      ## which is also where the old rule stops at unit scale. The 750.72
      ## optimum still exists (n_init = 8 finds it at both scales); the two
      ## differ in which trait's unit-level Psi collapses. The old rule reached
      ## it at this scale through one jittered raw-unit start. Accepted with
      ## the new rule; the bound below catches anything worse than 755.70.
      expect_lt(fit$opt$objective - nrow(dd) * log(unit), 755.75)
    }
    expect_equal(fit$opt$objective, min(history$objective[usable]),
                 tolerance = 1e-8)
    expect_equal(as.numeric(fit$tmb_obj$fn(fit$opt$par)), fit$opt$objective,
                 tolerance = 1e-8)
  }
})

test_that("the optimiser changes units only where each block's units are known (#2050)", {
  units <- gllvmTMB:::.gllvmTMB_response_units
  blocks <- c("b_fix", "theta_rr_B", "theta_diag_B", "log_tau_spde",
              "log_kappa_spde")
  expect_null(units(blocks, 1, rep(1, 10), 1))
  expect_null(units(blocks, 0, rep(1, 10), 1))
  expect_null(units(c(blocks, "theta_dep_chol"), 1e-5, rep(1, 10), 1))
  u <- units(blocks, 1e-5, rep(1, 10), 0.01)
  expect_equal(u$mult, c(1e-5, 1e-5, 1, 1, 1))
  expect_equal(u$add, c(0, 0, log(1e-5), -log(1e-5), 0))
  expect_equal(u$start_mult, c(1, 0.01, 1, 1, 1))
  expect_equal(u$start_add, c(0, 0, log(0.01), -log(1e-5), 0))
  expect_equal(u$const, 10 * log(1e-5))
  args <- gllvmTMB:::.gllvmTMB_to_response_units(
    list(start = u$add + u$mult * 2, objective = function(p) sum(p),
         gradient = function(p) rep(1, length(p))),
    u
  )
  expect_equal(args$start, rep(2, 5))
  expect_equal(args$objective(args$start), sum(u$add + u$mult * 2) - u$const)
  expect_equal(args$gradient(args$start), u$mult)
})

test_that("a fit with only impossible restarts is an error (#2050)", {
  skip_on_cran()
  skip_if_not_installed("fmesher")
  testthat::local_mocked_bindings(
    .gllvmTMB_gaussian_objective_bound = function(log_sd, weights) Inf,
    .package = "gllvmTMB"
  )
  err <- expect_error(
    fit_spatial_2050(1L, 1e-4, control = gllvmTMB::gllvmTMBcontrol(
      se = FALSE, n_init = 1L, svd_start = FALSE
    )),
    class = "gllvmTMB_all_restarts_failed"
  )
  message <- gsub("[[:space:]]+", " ", conditionMessage(err))
  expect_match(message, "rejected: the objective", fixed = TRUE)
  expect_match(message, "Divide it by its standard deviation", fixed = TRUE)
})

fit_scale_issue_2050 <- function(Y, seed = 1150L) {
  set.seed(seed)
  n <- nrow(Y)
  p <- ncol(Y)
  dd <- data.frame(
    unit = factor(rep(seq_len(n), each = p)),
    trait = factor(rep(paste0("t", seq_len(p)), n)),
    value = as.vector(t(Y))
  )
  ctrl <- gllvmTMB::gllvmTMBcontrol(n_init = 1L, se = FALSE, init_jitter = 0)
  suppressWarnings(suppressMessages(
    gllvmTMB::gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = dd, trait = "trait", unit = "unit", family = gaussian(),
      silent = TRUE, control = ctrl
    )
  ))
}

test_that("an impossible restart is passed over for a valid one (#2050)", {
  skip_on_cran()
  set.seed(1150L)
  Y <- outer(stats::rnorm(30L), c(0.9, -0.4, 0.6)) +
    matrix(stats::rnorm(90L, sd = 0.35), 30L)
  valid <- fit_scale_issue_2050(1e-4 * Y)
  expect_true(all(valid$restart_history$success))
  reevaluate <- gllvmTMB:::.gllvmTMB_restart_reevaluate
  calls <- 0L
  testthat::local_mocked_bindings(
    .gllvmTMB_restart_reevaluate = function(...) {
      calls <<- calls + 1L
      if (calls %in% c(1L, 3L)) -1e6 else reevaluate(...)
    },
    .package = "gllvmTMB"
  )
  mixed <- fit_scale_issue_2050(1e-4 * Y)
  history <- mixed$restart_history
  rejected <- grepl("rejected: the objective", history$message, fixed = TRUE)
  expect_identical(which(rejected), c(1L, 3L))
  expect_identical(history$success, !rejected)
  expect_false(any(rejected & history$selected))
  expect_identical(sum(history$selected), 1L)
  expect_equal(mixed$opt$objective, valid$opt$objective, tolerance = 1e-6)
})

test_that("Gaussian latent() fits are scale-equivariant under sigma_eps pin (#2050)", {
  skip_on_cran()
  set.seed(1150L)
  n <- 30L
  z <- stats::rnorm(n)
  L <- c(0.9, -0.4, 0.6)
  Y0 <- outer(z, L) + matrix(stats::rnorm(n * 3L, sd = 0.35), n, 3L)

  ## The total covariance: with one factor the correlations of the loadings
  ## part alone are 1 or -1 whatever the fit.
  total <- function(fit) {
    suppressMessages(gllvmTMB::extract_Sigma(fit, level = "unit", part = "total"))$Sigma
  }

  f_ref <- fit_scale_issue_2050(Y0)
  expect_equal(f_ref$opt$convergence, 0L)
  S_ref <- total(f_ref)

  for (sc in c(1e3, 1e-3, 1e-4, 1e-5, 1e-6)) {
    f <- fit_scale_issue_2050(Y0 * sc)
    expect_equal(f$opt$convergence, 0L)
    S <- total(f)
    expect_equal(sqrt(diag(S)) / sc, sqrt(diag(S_ref)), tolerance = 1e-3)
    expect_equal(stats::cov2cor(S), stats::cov2cor(S_ref), tolerance = 1e-3)
  }
  ## Far above unit scale the optimiser stops at a slightly different solution,
  ## with or without the change to the fixed residual SD.
  f <- fit_scale_issue_2050(Y0 * 1e6)
  expect_equal(f$opt$convergence, 0L)
  expect_equal(
    sqrt(diag(total(f))) / 1e6, sqrt(diag(S_ref)), tolerance = 0.15
  )
})

test_that("a tiny-scale per-row fit reports its pin in the note (#2050)", {
  Tn <- 4L
  Lambda <- matrix(c(1, 0.5, -0.4, 0.3, 0, 0.8, 0.4, -0.2), Tn, 2)
  s <- gllvmTMB::simulate_site_trait(
    n_sites = 50, n_species = 1, n_traits = Tn, mean_species_per_site = 1,
    Lambda_B = Lambda, psi_B = c(0.20, 0.15, 0.10, 0.25),
    beta = matrix(0, Tn, 2), seed = 42
  )
  df <- s$data
  df$value <- df$value * 1e-6
  data_sd <- min(tapply(df$value, df$trait, stats::sd))
  pin <- gllvmTMB:::.sigma_eps_autosuppress_pin(data_sd)
  note <- capture_note(suppressWarnings(try(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 2) + unique(0 + trait | site),
    data = df
  ), silent = TRUE)))
  expect_match(note, "Auto-suppressing")
  expect_match(note, "(1/1000 of the smallest within-trait SD)", fixed = TRUE)
  expect_match(note, paste0("Fixed at ", format(signif(pin, 3))), fixed = TRUE)
  expect_false(grepl("absolute floor 1e-6", note, fixed = TRUE))
})
