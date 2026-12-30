## Standard errors for random-effect blocks that have a point estimate but
## no uncertainty accessor. Generalises the mechanism `getLV(se = TRUE)`
## already uses (R/output-methods.R): every quantity below is read from the
## SAME single TMB `sdreport()` call the fit already carries in
## `fit$sd_report` -- `sqrt(diag.cov.random[idx])` for the block's entries
## in `par.random` -- reshaped with the identical column-major
## `matrix(vec, nrow = <TMB-declared first dim>, ncol = <TMB-declared second
## dim>)` convention TMB itself uses to fill `PARAMETER_MATRIX()` slots
## (`src/gllvmTMB.cpp`). No refit and no extra `sdreport()` call are
## required; this is unlocking numbers TMB already computed at fit time. The
## one exception is the `diag_unit` block of a Gaussian fit whose cell effects
## were integrated out: `.gllvmTMB_cell_mean_sdreport()` computes it on request.

#' Standard errors of random-effect blocks without a scores accessor
#'
#' [getLV()] exposes standard errors for the ordinary latent-variable score
#' blocks (`z_B` / `z_W`). Several other random-effect families fitted by
#' [gllvmTMB()] share the same Wald / `sdreport()` machinery. For most
#' `block` choices below, each coordinate's marginal variance is already in
#' `fit$sd_report$diag.cov.random` from the single production
#' `sdreport()` run at fitting time when
#' `control = gllvmTMBcontrol(se = TRUE)` (the default); `getREsd()` only
#' reshapes those values and does not call `sdreport()` again. The exception
#' is `block = "diag_unit"` on eligible all-Gaussian fits whose ordinary
#' cell effects were integrated out (`fit$integrated_gaussian_diag_B`): the
#' fit leaves `report_cell_mean_se` off so those standard errors are **not**
#' stored at fit time; every `getREsd(fit, "diag_unit")` call runs an
#' auxiliary `sdreport()` (via an internal helper), because the result is not
#' saved in `fit`, and combines the propagated uncertainty of the
#' reconstructed conditional means with
#' `fit$report$s_B_conditional_variance`. If the Hessian is not
#' positive-definite, no auxiliary run happens and the values are `NA`.
#' Keep the returned matrix if you need it more than once. Nothing else in
#' the package exposed these blocks before; `getREsd()` closes that gap where
#' the point-estimate reshape convention is already established (see `block`
#' below).
#'
#' @param fit A fitted multivariate model returned by [gllvmTMB()].
#' @param block Which random-effect block to read. One of:
#'   \itemize{
#'     \item `"diag_unit"` -- the unit-level (site) diagonal random effect
#'       from an `indep(0 + trait | <unit>)` / `diag()` term (`s_B` in the
#'       TMB template). Returns an `n_traits x n_sites` matrix, matching the
#'       orientation [predict.gllvmTMB_multi()] already uses when it reads
#'       this block's point estimate.
#'     \item `"diag_unit_obs"` -- the within-unit diagonal random effect
#'       from an `indep(0 + trait | <unit_obs>)` term (`s_W`). Returns an
#'       `n_traits x n_site_species` matrix in the same orientation.
#'     \item `"diag_species"` -- the species-level diagonal random effect
#'       from an `indep(0 + trait | <species>)` term (`q_sp`). Returns an
#'       `n_traits x n_species` matrix.
#'     \item `"phylo"` -- the `propto()` per-species phylogenetic random
#'       effect (`p_phy`). Returns an `n_species x n_traits` matrix, matching
#'       the orientation [predict.gllvmTMB_multi()] already uses when it
#'       reads this block's point estimate.
#'     \item `"re_int"` -- the `(1 | group)` random intercept(s) (`u_re_int`).
#'       Returns a named list, one numeric vector per bar term (named by
#'       that term's grouping-column name), because multiple `(1 | group)`
#'       terms are packed into a single flat parameter vector.
#'     \item `"equalto"` -- the `equalto()` known-covariance random effect
#'       (`e_eq`). Returns a plain numeric vector, one entry per observation
#'       row (the block's native shape; there is no unit/trait grid to
#'       reshape into).
#'   }
#' @return As described per `block` above. Standard errors are always
#'   `NA` (with a warning) when the fit's Hessian is not positive-definite.
#'   For `block = "diag_unit"` / `"diag_unit_obs"`, a trait whose diagonal was
#'   not estimated (single-trial binomial, multinomial contrast, or
#'   single-observation ordinal trait) has an all-`NA` row.
#'
#' @section What this is, and is not:
#' Every number returned here is a **Wald / `sdreport()` marginal standard
#' error**, propagated through the delta method the same way [getLV()]'s
#' `se = TRUE` already is -- not a resampled, profiled, or simulation-based
#' quantity. Coverage of intervals built from it has not been measured for
#' these blocks; do not describe or advertise it as exact, and do not
#' construct a CI from it and call the CI "certified" without separately
#' measuring its coverage. `diag.cov.random` reflects fixed-effect-uncertainty
#' -propagated marginal variance for each coordinate individually; it does
#' NOT give cross-block or random-vs-fixed covariance (that needs
#' `sdreport(getJointPrecision = TRUE)`, which this fit's single production
#' `sdreport()` call does not request).
#' When `block = "diag_unit"` and `fit$integrated_gaussian_diag_B` is true, the
#' ordinary cell effects are integrated out analytically at fit time; their
#' standard errors combine the propagated uncertainty of the reconstructed
#' conditional means with `fit$report$s_B_conditional_variance`. That sum is
#' **not** part of the production `sdreport()` at fit time; each such
#' `getREsd()` call recomputes it with another `sdreport()`, so every call
#' can take several seconds for many traits and sites.
#' The integrated cell effects' removed coordinates are not present in the
#' reduced tape's raw joint precision; cross-covariances involving these cells
#' also require conditional reconstruction, rather than only `getJointPrecision = TRUE`.
#' All other supported blocks read only from the existing `fit$sd_report`.
#'
#' Because of that fixed-effect-uncertainty propagation, a near-saturated or
#' otherwise degenerate design (e.g. an `indep()` diagonal term at a grouping
#' where every group has one observation, with its residual variance driven
#' to the boundary) can return SEs one or more orders of magnitude larger
#' than the block's own conditional (GMRF) variance would suggest -- in that
#' regime the random effect deterministically tracks the fixed-effect
#' residual, so its delta-method SE inherits the fixed effect's own
#' uncertainty almost entirely. This is correct Wald behaviour, not a bug,
#' but it means the magnitude is not always "the block's own noise" in an
#' intuitive sense; treat a surprisingly large SE as a cue to check whether
#' the corresponding variance component sits at or near a boundary.
#'
#' Blocks not covered here (`s_B_slope`, `s_W_slope`, `r_c2` / diagonal
#' `cluster2`, `g_phy`, `g_phy_diag`, the SPDE spatial fields
#' `omega_spde*`, the dense-kernel blocks `g_kernel*`, every augmented
#' random-slope block, and the missing-predictor latent blocks `x_mis` /
#' `u_mi_group` / `g_x`) are, in principle, reachable the same way -- their
#' marginal variances are ordinarily already in the fit-time `sdreport()`
#' -- but either their point-estimate reshape convention is not yet
#' established anywhere else in the package (so getting the row/column
#' order right cannot be cross-checked against existing code), or their
#' dimensions are not carried as top-level fields on the fit object. Adding
#' them safely needs that groundwork first; this function raises a clear
#' error naming the block rather than silently mis-reshaping.
#'
#' @seealso [getLV()] for the ordinary latent-score standard errors this
#'   function generalises.
#' @keywords internal
#' @export
#' @examples
#' ## Thirty sites (the "unit" column), each visited twice, with three
#' ## traits measured at every visit. Sites differ in each trait
#' ## independently of the other traits (psi_B holds the per-trait
#' ## variances of these site effects).
#' set.seed(1)
#' sim <- simulate_unit_trait(
#'   n_units = 30, n_obs_per_unit = 2, n_traits = 3,
#'   psi_B = c(0.8, 0.5, 0.6), sigma2_eps = 0.2
#' )
#' dat <- sim$data
#' ## Each of the 60 visits (labelled in the unit_observation column) is
#' ## made by one of six observers, and each observer shifts all of their
#' ## readings by the same amount.
#' visit_observer <- sample(rep(1:6, 10))
#' dat$observer <- factor(visit_observer[as.integer(dat$unit_observation)])
#' observer_shift <- rnorm(6, sd = 0.7)
#' dat$value <- dat$value + observer_shift[as.integer(dat$observer)]
#'
#' ## indep(0 + trait | unit): one effect per site and trait (block
#' ## "diag_unit"); (1 | observer): one effect per observer, shared by
#' ## all traits (block "re_int").
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + indep(0 + trait | unit) + (1 | observer),
#'   data = dat, trait = "trait", unit = "unit"
#' )
#'
#' ## Wald (delta-method) standard errors of the estimated site and
#' ## observer effects. Intervals built from them have not been checked
#' ## for coverage.
#' ## "re_int" gives a list with one vector per (1 | group) term, named
#' ## by its grouping column: here 6 values, one per observer, in the
#' ## order of levels(dat$observer).
#' getREsd(fit, block = "re_int")
#' ## "diag_unit" gives a traits x sites matrix (here 3 x 30); rows and
#' ## columns follow levels(dat$trait) and levels(dat$unit).
#' se_site <- getREsd(fit, block = "diag_unit")
#' dim(se_site)
#' dimnames(se_site) <- list(levels(dat$trait), levels(dat$unit))
#' round(se_site[, 1:5], 2)
getREsd <- function(
  fit,
  block = c(
    "diag_unit", "diag_unit_obs", "diag_species",
    "phylo", "re_int", "equalto"
  )
) {
  block <- match.arg(block)
  if (!inherits(fit, "gllvmTMB_multi")) {
    cli::cli_abort(
      "{.arg fit} must be a {.cls gllvmTMB_multi} fit (as returned by {.fn gllvmTMB}).",
      class = "gllvmTMB_getREsd_bad_fit"
    )
  }
  .gllvmTMB_mspl_assert_inference(fit, "getREsd")
  .gllvmTMB_require_unweighted_inference(fit, "getREsd")
  sd_rep <- fit$sd_report
  if (is.null(sd_rep)) {
    cli::cli_abort(c(
      "{.fn getREsd} requires the fit's TMB {.fn sdreport}.",
      "i" = "This fit has no {.field sd_report} ({.code gllvmTMBcontrol(se = FALSE)}, or {.fn sdreport} failed at fitting time).",
      ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)} (the default)."
    ), class = "gllvmTMB_getREsd_no_sdreport")
  }

  spec <- switch(
    block,
    diag_unit = list(
      par_name = "s_B", active = isTRUE(fit$use$diag_B),
      nrow = fit$n_traits, ncol = fit$n_sites,
      absent_msg = "{.fn indep} / {.fn diag} on the unit ({.field {fit$unit_col}}) grouping"
    ),
    diag_unit_obs = list(
      par_name = "s_W", active = isTRUE(fit$use$diag_W),
      nrow = fit$n_traits, ncol = fit$n_site_species,
      absent_msg = "{.fn indep} / {.fn diag} on the within-unit ({.field {fit$unit_obs_col}}) grouping"
    ),
    diag_species = list(
      par_name = "q_sp", active = isTRUE(fit$use$diag_species),
      nrow = fit$n_traits, ncol = fit$n_species,
      absent_msg = "{.fn indep} / {.fn diag} on the species ({.field {fit$species_col}}) grouping"
    ),
    phylo = list(
      par_name = "p_phy", active = isTRUE(fit$use$propto),
      nrow = fit$n_species, ncol = fit$n_traits,
      absent_msg = "{.fn propto}"
    ),
    re_int = list(
      par_name = "u_re_int", active = isTRUE(fit$use$re_int),
      nrow = NULL, ncol = NULL,
      absent_msg = "a {.code (1 | group)} term"
    ),
    equalto = list(
      par_name = "e_eq", active = isTRUE(fit$use$equalto),
      nrow = NULL, ncol = NULL,
      absent_msg = "{.fn equalto}"
    )
  )

  if (!isTRUE(spec$active)) {
    cli::cli_abort(c(
      "This fit has no {.field {block}} random-effect block.",
      "i" = "{.code block = \"{block}\"} reads the {.field {spec$par_name}} TMB parameter, which this fit did not use.",
      ">" = "Refit with {spec$absent_msg} in the formula to get this block."
    ), class = "gllvmTMB_getREsd_block_absent")
  }

  integrated <- identical(block, "diag_unit") &&
    isTRUE(fit$integrated_gaussian_diag_B)
  par_names <- if (integrated) names(sd_rep$value) else names(sd_rep$par.random)
  idx <- which(par_names == if (integrated) "s_B_conditional_mean" else spec$par_name)
  if (length(idx) == 0L && integrated &&
      isTRUE(fit$tmb_data$report_cell_mean_se == 0)) {
    if (isTRUE(sd_rep$pdHess)) {
      sd_rep <- .gllvmTMB_cell_mean_sdreport(fit)
      idx <- which(names(sd_rep$value) == "s_B_conditional_mean")
    } else {
      idx <- seq_len(spec$nrow * spec$ncol) # every standard error is NA below
    }
  }
  if (length(idx) == 0L) {
    if (integrated) {
      cli::cli_abort("The sdreport lacks the reconstructed Gaussian cell means.")
    }
    cli::cli_abort(c(
      "Could not locate the {.field {spec$par_name}} random-effect block in {.code sd_report$par.random}.",
      "i" = "{.field fit$use${block}} is {.code TRUE} but the parameter is absent from the fit's {.field sd_report}.",
      "i" = "This usually means the fit's {.field sd_report} is stale relative to its {.field tmb_obj}; refit and retry."
    ), class = "gllvmTMB_getREsd_block_missing")
  }

  if (!isTRUE(sd_rep$pdHess)) {
    cli::cli_warn(c(
      "Fit's Hessian is not positive-definite at the optimum.",
      "i" = "Returning {.code NA} standard errors -- Wald inference is unavailable for this fit."
    ))
    se_vec <- rep(NA_real_, length(idx))
  } else {
    ## pmax(., 0) guards against floating-point noise producing a
    ## microscopically negative variance for an entry that is truly ~0
    ## (same guard `.getLV_se()` uses, R/output-methods.R).
    variance <- if (integrated) {
      conditional <- as.numeric(fit$report$s_B_conditional_variance)
      if (length(conditional) != length(idx) || any(!is.finite(conditional)) ||
          any(conditional < 0)) {
        cli::cli_abort("The reconstructed Gaussian cell variances are missing or invalid.")
      }
      as.numeric(sd_rep$sd[idx])^2 + conditional
    } else {
      sd_rep$diag.cov.random[idx]
    }
    se_vec <- sqrt(pmax(variance, 0))
  }

  if (block == "re_int") {
    info <- fit$re_int
    out <- vector("list", length(info$groups))
    names(out) <- info$groups
    for (k in seq_along(info$groups)) {
      rng <- (info$offsets[k] + 1L):(info$offsets[k] + info$n_groups[k])
      out[[k]] <- se_vec[rng]
    }
    return(out)
  }
  if (block == "equalto") {
    return(se_vec)
  }

  ## Traits whose diagonal was deliberately not estimated (single-trial
  ## Bernoulli, multinomial contrasts, single-observation ordinal cells) have
  ## their `s_B` / `s_W` rows mapped off at fit time, so `par.random` holds
  ## only the free rows. Report those traits as NA rather than mistaking the
  ## shorter vector for a stale sd_report.
  skip_mask <- switch(
    block,
    diag_unit = fit$tmb_data$diag_B_skip,
    diag_unit_obs = fit$tmb_data$diag_W_skip,
    NULL
  )
  skip_mask <- as.logical(skip_mask)
  if (!integrated && !is.null(spec$nrow) && length(skip_mask) == spec$nrow &&
      any(skip_mask) &&
      length(idx) == sum(!skip_mask) * spec$ncol) {
    out <- matrix(NA_real_, nrow = spec$nrow, ncol = spec$ncol)
    out[!skip_mask, ] <- matrix(se_vec, nrow = sum(!skip_mask), ncol = spec$ncol)
    return(out)
  }

  if (length(idx) != spec$nrow * spec$ncol) {
    cli::cli_abort(c(
      "Could not reshape the {.field {spec$par_name}} standard errors.",
      "i" = "Expected {spec$nrow * spec$ncol} entries ({spec$nrow} x {spec$ncol}); found {length(idx)}.",
      "i" = "This usually means the fit's {.field sd_report} is stale relative to its {.field tmb_obj}; refit and retry."
    ), class = "gllvmTMB_getREsd_block_mismatch")
  }
  matrix(se_vec, nrow = spec$nrow, ncol = spec$ncol)
}

## The fit leaves the standard errors of its reconstructed Gaussian cell means
## to this call. The fitted covariance is reused, and the TMB object is put
## back as it was.
.gllvmTMB_cell_mean_sdreport <- function(fit) {
  obj <- fit$tmb_obj
  covariance <- fit$sd_report$cov.fixed
  if (is.null(obj) || !all(is.finite(covariance))) {
    cli::cli_abort(c(
      "{.fn getREsd} cannot compute the standard errors of the cell effects.",
      "x" = if (is.null(obj)) "This fit has no {.field tmb_obj}." else
        "The covariance of this fit's parameters has missing values.",
      ">" = "Refit the model, then call {.fn getREsd} again."
    ), class = "gllvmTMB_getREsd_cell_failed")
  }
  env <- obj$env
  old <- list(data = env$data, last.par = env$last.par,
              last.par.best = env$last.par.best, value.best = env$value.best)
  on.exit(for (nm in names(old)) assign(nm, old[[nm]], envir = env))
  env$data$report_cell_mean_se <- 1L
  par <- fit$opt$par
  tryCatch(
    TMB::sdreport(obj, par.fixed = par,
                  hessian.fixed = .gllvmTMB_known_covariance(diag(length(par)), covariance),
                  getReportCovariance = FALSE),
    error = function(e) cli::cli_abort(c(
      "{.fn getREsd} could not compute the standard errors of the cell effects.",
      "x" = "TMB reported: {conditionMessage(e)}",
      ">" = "Refit the model in this session, then call {.fn getREsd} again."
    ), class = "gllvmTMB_getREsd_cell_failed")
  )
}
