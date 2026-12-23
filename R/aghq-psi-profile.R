#' Profile one unique variance in a rank-one Poisson AGHQ fit
#'
#' @description
#' Compare the fitted likelihood with the likelihood after fixing one
#' trait's unique variance at zero or at positive values. This experimental
#' diagnostic covers complete unpenalised rank-one Poisson log-link models
#' fitted by nested adaptive Gauss-Hermite quadrature (AGHQ). Its likelihood
#' profiles have been checked by direct integration on three simulated panels.
#' Confidence intervals and boundary tests require separate calibration.
#'
#' @param fit A converged nested Poisson AGHQ fit with `aghq_ridge = Inf`.
#' @param trait One trait name from the fitted data.
#' @param variance Numeric vector of finite, nonnegative values on the
#'   variance scale. The grid also includes zero and the fitted variance.
#'
#' @return A data frame ordered by `variance`, with columns `trait`,
#'   `variance`, `nll` (profile negative log-likelihood), `delta_nll`
#'   (increase relative to the unrestricted fit), and `status`. A failed
#'   refit has missing likelihood values and status `"failed"`. The
#'   `"better_than_fit"` status marks a constrained refit whose negative
#'   log-likelihood is more than 1e-6 below the unrestricted value.
#'   Review the unrestricted fit before interpreting that profile.
#'
#' @details
#' Every grid point holds the requested trait's variance fixed and
#' re-estimates the remaining parameters with the same AGHQ node count
#' as the original fit. A small increase at zero indicates that fixing
#' the variance there costs little likelihood on these data. The returned
#' likelihood differences are descriptive.
#'
#' @examplesIf interactive()
#' set.seed(8123)
#' n <- 55L
#' eta <- sweep(tcrossprod(rnorm(n), c(.65, -.45, .55)), 2L,
#'              c(.2, -.15, .45), "+")
#' y <- matrix(rpois(n * 3L, exp(eta + matrix(
#'   rnorm(n * 3L, sd = rep(c(.35, .50, .65), each = n)), n))), n)
#' wide <- data.frame(a = y[, 1], b = y[, 2], c = y[, 3],
#'                    site = factor(seq_len(n)))
#' ctl <- gllvmTMBcontrol(aghq = 15L, aghq_ridge = Inf, se = FALSE)
#' fit_wide <- gllvmTMB(traits(a, b, c) ~ 1 + latent(1 | site, d = 1),
#'                      wide, unit = "site", family = poisson(), control = ctl)
#' long <- stack(wide[c("a", "b", "c")])
#' names(long) <- c("count", "trait")
#' long$site <- rep(wide$site, 3L)
#' fit_long <- gllvmTMB(count ~ 0 + trait + latent(0 + trait | site, d = 1),
#'                      long, unit = "site", family = poisson(), control = ctl)
#' aghq_psi_profile(fit_wide, "a", c(0.02, 0.1))
#' @export
aghq_psi_profile <- function(fit, trait, variance) {
  if (inherits(fit, "gllvmTMB_multi") && isTRUE(fit$aghq$nested_general)) {
    cli::cli_abort(c(
      "This diagnostic is not available for the general nested AGHQ route.",
      "i" = "It profiles the rank-one Poisson route only.",
      ">" = "The estimates remain usable. For a profile, refit with {.code gllvmTMBcontrol(aghq = FALSE)}."
    ), class = "gllvmTMB_aghq_psi_profile_fit")
  }
  if (!inherits(fit, "gllvmTMB_multi") || !isTRUE(fit$aghq$nested_poisson) ||
      !isTRUE(fit$aghq$converged) || !identical(fit$aghq$ridge_tau, Inf)) {
    cli::cli_abort(c(
      "This diagnostic requires a converged nested rank-one Poisson AGHQ fit with unpenalised loadings.",
      ">" = "Fit the model with an explicit AGHQ node count and {.code aghq_ridge = Inf}."
    ), class = "gllvmTMB_aghq_psi_profile_fit")
  }
  trait_names <- levels(fit$data[[fit$trait_col]])
  if (!is.character(trait) || length(trait) != 1L ||
      is.na(trait) || !trait %in% trait_names) {
    cli::cli_abort(c(
      "{.arg trait} must name one fitted trait.",
      ">" = "Choose one of {.val {trait_names}}."
    ), class = "gllvmTMB_aghq_psi_profile_trait")
  }
  if (!is.numeric(variance) || !is.null(dim(variance)) || !length(variance) ||
      any(!is.finite(variance) | variance < 0)) {
    cli::cli_abort(c(
      "{.arg variance} must be a nonempty numeric vector of finite, nonnegative values.",
      ">" = "Supply a grid on the variance scale, for example {.code c(0, 0.02, 0.1)}."
    ), class = "gllvmTMB_aghq_psi_profile_grid")
  }

  par <- fit$opt$par
  diag <- which(names(par) == "theta_diag_B")
  target <- diag[match(trait, trait_names)]
  nuisance <- setdiff(seq_along(par), target)
  sd_index <- match(setdiff(diag, target), nuisance)
  floor_sd <- 1e-6
  fitted_sd <- exp(par[target])
  fitted_variance <- if (fitted_sd <= floor_sd * (1 + 1e-8)) 0 else fitted_sd^2
  grid <- sort(unique(c(0, fitted_variance, variance)))
  evaluate <- .aghq_poisson_unique_objective(
    fit$tmb_data, par, .gllvmTMB_aghq_grid(1L, fit$aghq$k))
  start <- par[nuisance]
  start[sd_index] <- pmax(exp(start[sd_index]), floor_sd)
  lower <- rep(-Inf, length(start))
  lower[sd_index] <- floor_sd
  nll <- rep(NA_real_, length(grid))
  status <- rep("failed", length(grid))
  solutions <- vector("list", length(grid))

  for (i in order(abs(grid - fitted_variance))) {
    fixed_log_sd <- if (grid[i] == 0) -Inf else log(grid[i]) / 2
    objective <- function(theta) {
      point <- par
      point[nuisance] <- theta
      point[nuisance[sd_index]] <- log(theta[sd_index])
      point[target] <- fixed_log_sd
      value <- evaluate(point)
      if (is.finite(value)) value else 1e100
    }
    completed <- which(is.finite(nll))
    starts <- list(start)
    if (length(completed)) {
      nearest <- completed[which.min(abs(grid[completed] - grid[i]))]
      starts <- list(solutions[[nearest]], start)
    }
    for (init in unique(starts)) {
      result <- tryCatch(.aghq_poisson_optim(init, objective, lower),
                         error = function(e) NULL)
      if (!is.null(result) && result$convergence == 0L && result$value < 1e100 &&
          (is.na(nll[i]) || result$value < nll[i])) {
        nll[i] <- result$value
        solutions[[i]] <- result$par
        status[i] <- "ok"
      }
    }
  }
  delta <- nll - fit$opt$objective
  status[which(delta < -1e-6)] <- "better_than_fit"
  data.frame(trait = trait, variance = grid, nll = nll, delta_nll = delta,
             status = status)
}
