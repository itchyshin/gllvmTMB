#' Extract latent random-effect scores
#'
#' Returns unit-tier (or within-unit) latent random-effect scores as an
#' n-by-K matrix. For a fitted object this is the posterior mode of the
#' `z_B` / `z_W` innovation block in native `rotate = "none"` orientation.
#' For output from [simulate_site_trait()], returns the generating draws stored
#' in `truth$z_B` / `truth$z_W`.
#'
#' Point estimates match [extract_ordination()] with
#' `component = "innovation"`, [getLV()] at `rotate = "none"`, and
#' [ordination_uncertainty()] `$scores` when that function succeeds.
#' Score uncertainty (`se`, `cov`) remains [ordination_uncertainty()] /
#' [getLV()] with `se = TRUE`.
#'
#' @param x A fitted `gllvmTMB_multi` / `gllvmTMB_va` object, or a
#'   `gllvmTMB_site_trait_sim` object from [simulate_site_trait()].
#' @param level `"unit"` (between-unit, `z_B`) or `"unit_obs"` (within-unit,
#'   `z_W`). Deprecated aliases `"B"` and `"W"` are accepted with a warning.
#' @return An n-by-K numeric matrix with unit row names and `"LV1"`,
#'   `"LV2"`, … column names; `NULL` when no reduced-rank term exists at the
#'   requested level. A fit whose only latent term is [spatial_latent()] is an
#'   error, as in [extract_ordination()].
#' @seealso [extract_ordination()], [ordination_uncertainty()], [getLV()],
#'   [simulate_site_trait()]
#' @export
#'
#' @examples
#' ## Simulate 4 traits recorded on a few species at each of 30 sites. The
#' ## between-site trait variation comes from one latent axis (one loading
#' ## per trait in Lambda_B) plus some trait-specific variation (psi_B).
#' ## beta = 0 turns off the simulator's environmental effects, which this
#' ## model does not include.
#' set.seed(1)
#' sim <- simulate_site_trait(
#'   n_sites = 30, n_species = 6, n_traits = 4,
#'   mean_species_per_site = 4,
#'   beta = matrix(0, 4, 2),
#'   Lambda_B = matrix(c(0.9, 0.6, -0.4, 0.5), nrow = 4, ncol = 1),
#'   psi_B = rep(0.2, 4)
#' )
#' ## The true site scores the simulation drew: one row per site, one
#' ## column per latent axis
#' u_true <- extract_latent_scores(sim, level = "unit")
#' head(u_true)
#' ## Fit one latent axis between sites; unique = TRUE also fits the
#' ## trait-specific variances, as in the simulated data
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = TRUE),
#'   data  = sim$data,
#'   trait = "trait",
#'   unit  = "site"
#' )
#' ## The estimated site scores (posterior modes), in the same layout
#' z_hat <- extract_latent_scores(fit, level = "unit")
#' head(z_hat)
#' ## The sign of a latent axis is arbitrary, so compare up to sign: the
#' ## estimated scores are strongly correlated with the true ones
#' abs(cor(z_hat[, "LV1"], u_true[, "LV1"]))
#' ## This model has no latent term within sites, so there are no
#' ## within-site scores to return
#' extract_latent_scores(fit, level = "unit_obs")
extract_latent_scores <- function(x, level = c("unit", "unit_obs")) {
  UseMethod("extract_latent_scores")
}

.latent_scores_level <- function(level) {
  if (identical(level, c("unit", "unit_obs")) || is.null(level)) {
    return("unit")
  }
  choices <- c("unit", "unit_obs", "B", "W")
  idx <- if (is.character(level) && length(level) == 1L && !is.na(level)) {
    pmatch(level, choices)
  } else {
    NA_integer_
  }
  if (is.na(idx)) {
    cli::cli_abort(c(
      "Invalid latent score {.arg level}.",
      ">" = "{.arg level} should be one of {.val unit} or {.val unit_obs}."
    ))
  }
  choices[[idx]]
}

.latent_scores_matrix <- function(z) {
  if (is.null(z)) {
    return(NULL)
  }
  checked <- if (inherits(z, "Matrix")) as.matrix(z) else z
  if (!is.matrix(checked) || !is.numeric(checked) || any(!is.finite(checked))) {
    cli::cli_abort(c(
      "Latent scores must be a finite numeric matrix.",
      ">" = "Supply the original fitted model or simulation with its intact latent score matrix."
    ))
  }
  for (nm in dimnames(z)) {
    if (!is.null(nm) && (anyNA(nm) || any(!nzchar(nm)) || anyDuplicated(nm))) {
      cli::cli_abort(c(
        "Latent score row or column names are missing or duplicated.",
        ">" = "Supply scores with unique, non-empty unit and latent-axis names."
      ))
    }
  }
  z
}

#' @export
extract_latent_scores.gllvmTMB_multi <- function(x, level = c("unit", "unit_obs")) {
  level <- .latent_scores_level(level)
  ord <- extract_ordination(x, level = level, component = "innovation")
  if (is.null(ord)) {
    return(NULL)
  }
  .latent_scores_matrix(ord[["scores"]])
}

#' @export
extract_latent_scores.gllvmTMB_va <- function(x, level = c("unit", "unit_obs")) {
  extract_latent_scores.gllvmTMB_multi(x, level = level)
}

#' @export
extract_latent_scores.gllvmTMB_site_trait_sim <- function(x, level = c("unit", "unit_obs")) {
  level <- .normalise_level(.latent_scores_level(level), arg_name = "level")
  truth <- if (is.list(x)) x[["truth"]] else NULL
  if (!is.list(truth)) {
    cli::cli_abort(c(
      "The simulation has no valid {.field truth} list.",
      ">" = "Supply an intact object returned by {.fn simulate_site_trait}."
    ))
  }
  z <- if (level == "B") truth[["z_B"]] else truth[["z_W"]]
  .latent_scores_matrix(z)
}

#' @export
extract_latent_scores.default <- function(x, level = c("unit", "unit_obs")) {
  cli::cli_abort(c(
    "No method for {.fn extract_latent_scores} for objects of class {.cls {class(x)[1]}}.",
    ">" = "Pass a fitted {.cls gllvmTMB_multi} or {.cls gllvmTMB_va} object, or a {.cls gllvmTMB_site_trait_sim} from {.fn simulate_site_trait}."
  ))
}
