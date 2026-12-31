## #750: unconditional redraw of the SPDE spatial tiers in simulate().
##
## `spatial_indep()` / `spatial_scalar()` (one GMRF field per trait) and
## `spatial_latent()` (K shared fields mapped through Lambda_spde, optionally
## plus a per-trait unique field) used to fall back to CONDITIONAL simulation:
## the fitted field was reused, so simulate-based intervals collapsed.
## Oracle: the marginal variance of a redrawn response is
##   Var(y_o) = sum_k L(t,k)^2 * (A Q^-1 A')_oo [+ tau_t^-2 (A Q^-1 A')_oo]
##              + sigma_eps^2,
## with Q = kappa^4 M0 + 2 kappa^2 M1 + M2, which a conditional draw cannot hit.

skip_on_cran()

.spde750_fixture <- function(n_site = 40L, n_trait = 3L) {
  set.seed(750)
  lon <- stats::runif(n_site)
  lat <- stats::runif(n_site)
  df <- expand.grid(site = seq_len(n_site), trait_id = seq_len(n_trait),
                    KEEP.OUT.ATTRS = FALSE)
  df$trait <- factor(paste0("t", df$trait_id))
  df$lon <- lon[df$site]
  df$lat <- lat[df$site]
  df$value <- 0.5 * df$trait_id +
    0.7 * (sin(3 * df$lon + df$trait_id) + cos(2 * df$lat)) +
    stats::rnorm(nrow(df), sd = 0.3)
  list(data = df, mesh = make_mesh(df, c("lon", "lat"), cutoff = 0.15))
}

.spde750_fit <- function(fx, term) {
  suppressMessages(suppressWarnings(gllvmTMB(
    stats::as.formula(paste("value ~ 0 + trait +", term)),
    data = fx$data, mesh = fx$mesh, silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  )))
}

## Mean over rows of the oracle marginal variance of y.
.spde750_oracle_var <- function(fit) {
  td <- fit$tmb_data
  kappa <- as.numeric(fit$report$kappa)
  Q <- kappa^4 * as.matrix(td$spde_M0) + 2 * kappa^2 * as.matrix(td$spde_M1) +
    as.matrix(td$spde_M2)
  A <- as.matrix(td$A_proj)
  base <- rowSums((A %*% solve(Q)) * A)        # (A Q^-1 A')_oo
  trait <- td$trait_id + 1L
  v <- numeric(length(base))
  if (as.integer(td$spde_lv_k) >= 1L) {
    L <- fit$report$Lambda_spde
    v <- v + rowSums(L[trait, , drop = FALSE]^2) * base
  }
  if (as.integer(td$spde_lv_k) == 0L || as.integer(td$spde_lv_unique) == 1L) {
    tau <- exp(as.numeric(fit$tmb_obj$env$parList(fit$opt$par)$log_tau_spde))
    v <- v + base / tau[trait]^2
  }
  mean(v) + gllvmTMB:::.gllvmTMB_sigma_eps(fit)^2
}

.spde750_check <- function(term, nsim = 1500L) {
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")
  fit <- .spde750_fit(.spde750_fixture(), term)
  expect_true(gllvmTMB:::.check_simulate_unconditional(fit)$can_redraw)
  ## No fallback warning: the tier is redrawn, not reused.
  expect_no_warning(y <- simulate(fit, nsim = nsim, seed = 1L))
  expect_equal(dim(y), c(nrow(fit$data), nsim))
  oracle <- .spde750_oracle_var(fit)
  emp <- mean(apply(y, 1L, stats::var))
  expect_equal(emp, oracle, tolerance = 0.1)
  ## A conditional draw only carries the residual noise, far below the oracle.
  y_cond <- simulate(fit, nsim = 200L, seed = 1L, condition_on_RE = TRUE)
  expect_lt(mean(apply(y_cond, 1L, stats::var)), 0.8 * oracle)
  invisible(fit)
}

test_that("simulate() redraws the per-trait SPDE field of spatial_indep() (#750)", {
  .spde750_check("spatial_indep(0 + trait | coords)")
})

test_that("simulate() redraws the shared SPDE field of spatial_scalar() (#750)", {
  .spde750_check("spatial_scalar(0 + trait | coords)")
})

test_that("simulate() redraws the low-rank SPDE fields of spatial_latent() (#750)", {
  .spde750_check("spatial_latent(0 + trait | coords, d = 1)")
})

## Slope-augmented blocks. With a_o = (A Q^-1 A')_oo' and field design z_o,
##   dep / indep / unique: Cov(y_o, y_o') = a_oo' * z_o' Sigma_field z_o'
##   spatial_latent:       Cov = a_oo' * sum_k z_ok z_o'k sum_f L[t,f,k] L[t',f,k]
##   spatial_slope:        the first form, with a_oo' rescaled to unit diagonal
## plus sigma_eps^2 on the diagonal. Comparing whole matrices also checks the
## sign and placement of the cross-field correlations.
.spde750_slope_oracle <- function(fit) {
  td <- fit$tmb_data
  kappa <- exp(fit$tmb_obj$env$parList(fit$opt$par)$log_kappa_spde)
  Q <- kappa^4 * as.matrix(td$spde_M0) + 2 * kappa^2 * as.matrix(td$spde_M1) +
    as.matrix(td$spde_M2)
  A <- as.matrix(td$A_proj)
  base <- A %*% solve(Q, t(A))
  trait <- td$trait_id + 1L
  ## The two slope blocks are independent, so their covariances add.
  cov_y <- 0
  if (as.integer(td$use_spde_latent_slope) == 1L) {
    L <- array(as.numeric(fit$report$Lambda_spde_slope),
      c(td$n_traits, td$d_spde_slope, 2L))
    Z <- td$Z_spde_lat
    for (k in 1:2) {
      Lk <- matrix(L[, , k], nrow = td$n_traits)
      cov_y <- cov_y + base * tcrossprod(Z[, k]) * tcrossprod(Lk)[trait, trait]
    }
  }
  if (as.integer(td$use_spde_slope) == 1L) {
    S <- if (as.integer(td$use_spde_dep_slope) == 1L) {
      fit$report$Sigma_field
    } else {
      sd <- as.numeric(fit$report$sd_spde_b)
      r <- as.numeric(fit$report$cor_spde_b)
      tcrossprod(sd) * matrix(c(1, r, r, 1), 2L)
    }
    if (as.integer(td$use_spatial_column_slope) == 1L) {
      inv_sd <- 1 / sqrt(diag(base))
      base <- base * tcrossprod(inv_sd)
    }
    cov_y <- cov_y + base * (td$Z_spde_aug %*% S %*% t(td$Z_spde_aug))
  }
  cov_y + diag(gllvmTMB:::.gllvmTMB_sigma_eps(fit)^2, length(trait))
}

.spde750_slope_check <- function(fit, nsim = 2000L) {
  expect_true(gllvmTMB:::.check_simulate_unconditional(fit)$can_redraw)
  expect_no_warning(y <- simulate(fit, nsim = nsim, seed = 1L))
  emp <- stats::cov(t(y))
  oracle <- .spde750_slope_oracle(fit)
  expect_equal(mean(diag(emp)), mean(diag(oracle)), tolerance = 0.1)
  expect_equal(sum(emp * oracle) / sum(oracle^2), 1, tolerance = 0.1)
  expect_gt(stats::cor(as.numeric(emp), as.numeric(oracle)), 0.9)
}

for (.term in c("spatial_unique", "spatial_indep", "spatial_dep",
                "spatial_latent")) {
  local({
    term <- .term
    test_that(paste0("simulate() redraws the ", term,
                     "(1 + x) SPDE fields (#750)"), {
      skip_if_not_installed("TMB")
      skip_if_not_installed("fmesher")
      fx <- .spde750_fixture()
      fx$data$x <- stats::rnorm(nrow(fx$data))
      extra <- if (term == "spatial_latent") ", d = 1" else ""
      .spde750_slope_check(.spde750_fit(
        fx, paste0(term, "(1 + x | coords", extra, ")")
      ))
    })
  })
}

for (.term in c(
  "spatial_latent(1 + x | coords, d = 1, unique = TRUE)",
  "spatial_latent(1 + x | coords, d = 1) + spatial_unique(1 + x | coords)"
)) {
  local({
    term <- .term
    test_that(paste0("simulate() adds both slope blocks of ", term,
                     " (#750)"), {
      skip_if_not_installed("TMB")
      skip_if_not_installed("fmesher")
      fx <- .spde750_fixture()
      fx$data$x <- stats::rnorm(nrow(fx$data))
      fit <- .spde750_fit(fx, term)
      expect_identical(as.integer(fit$tmb_data$use_spde_slope), 1L)
      expect_identical(as.integer(fit$tmb_data$use_spde_latent_slope), 1L)
      .spde750_slope_check(fit)
      ## The fitted unique part is small here. Enlarge it, so that dropping
      ## either block moves the covariance by more than the tolerance.
      fit$report$sd_spde_b <- rep(sqrt(mean(diag(
        .spde750_slope_oracle(fit)
      )) / 2), 2L)
      .spde750_slope_check(fit)
    })
  })
}

test_that("simulate() redraws the spatial_slope() response-column field (#750)", {
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")
  set.seed(750)
  locations <- expand.grid(east = 0:2, north = 0:1)
  locations$trait <- paste0("t", seq_len(nrow(locations)))
  column_mesh <- make_mesh(locations, c("east", "north"), cutoff = 0.15,
                           id_col = "trait")
  df <- expand.grid(unit = factor(paste0("u", 1:20)),
                    trait = factor(locations$trait, levels = locations$trait))
  df$x <- stats::rnorm(nrow(df))
  j <- as.integer(df$trait)
  df$value <- 0.1 * j + df$x * 0.3 * (locations$east[j] - 1) +
    stats::rnorm(nrow(df), sd = 0.3)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + spatial_slope(x | trait, mesh = column_mesh),
    data = df, trait = "trait", unit = "unit",
    control = gllvmTMBcontrol(se = FALSE)
  )))
  expect_identical(as.integer(fit$tmb_data$use_spatial_column_slope), 1L)
  .spde750_slope_check(fit)
})

test_that("bootstrap_Sigma() runs end to end on a spatial fit (#750)", {
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")
  fx <- .spde750_fixture(n_site = 60L)
  fx$data$site <- factor(fx$data$site)
  fit <- .spde750_fit(
    fx, "latent(0 + trait | site, d = 1) + spatial_indep(0 + trait | coords)"
  )
  warned <- character()
  boot <- withCallingHandlers(
    bootstrap_Sigma(fit, n_boot = 20L, level = "unit", what = "Sigma",
                    seed = 1L, progress = FALSE),
    warning = function(w) {
      warned <<- c(warned, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  expect_false(any(grepl("redraw", warned)))
  expect_identical(boot$n_failed, 0L)
  width <- diag(boot$ci_upper$Sigma_B) - diag(boot$ci_lower$Sigma_B)
  expect_true(all(is.finite(width) & width > 0))
})
