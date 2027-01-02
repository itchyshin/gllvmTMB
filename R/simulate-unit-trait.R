#' Simulate a generic stacked-trait GLLVM dataset (units x observations x traits)
#'
#' Simulates a long-format dataset from the generic `(unit, observation,
#' trait)` stacked-trait GLLVM that the package supports. A `unit` is any
#' grouping over which a between-unit covariance structure applies
#' (individual, site, species, paper, ...) and each unit carries
#' `n_obs_per_unit` within-unit observations:
#' \deqn{y_{uot} = \alpha_t + b_{ut} + w_{uot} + e_{uot}}
#' where \eqn{b_{ut}} is the between-unit signal (reduced-rank
#' `Lambda_B` plus diagonal `psi_B`), \eqn{w_{uot}} the within-unit
#' observation-level signal (reduced-rank `Lambda_W` plus diagonal
#' `psi_W`), and \eqn{e_{uot}} a row-level residual.
#'
#' This is the generic sibling of [simulate_site_trait()]. Use this
#' function when the design is an abstract `(unit, observation, trait)`
#' layout with no phylogenetic or spatial structure. Use
#' [simulate_site_trait()] when you need the domain-specific
#' functional-biogeography `(site, species, trait)` cube with
#' phylogenetic species correlation and spatial site coordinates baked
#' into the DGP.
#'
#' Each component can be turned on or off via the corresponding variance /
#' loading argument. The all-`NULL` default settings produce a
#' fixed-effects-only dataset (trait intercepts plus row-level residual)
#' suitable for fast regression fixtures.
#'
#' @param n_units Integer; number of units \eqn{U}.
#' @param n_obs_per_unit Integer; number of within-unit observations \eqn{O}
#'   per unit.
#' @param n_traits Integer; number of traits \eqn{T}.
#' @param alpha Optional length-`n_traits` vector of trait intercepts; random
#'   if `NULL`.
#' @param Lambda_B Optional `n_traits` x `d_B` between-unit loading matrix for
#'   the reduced-rank between-unit component. Set to `NULL` (default) to omit.
#' @param Lambda_W Optional `n_traits` x `d_W` within-unit loading matrix for
#'   the reduced-rank observation-level component (matching a default
#'   `latent()` term, or an explicit `latent(unique = TRUE)` term, on the
#'   within-unit grouping). Set to `NULL` (default) to omit.
#' @param psi_B Optional scalar or length-`n_traits` vector of trait-specific
#'   between-unit variances. (Lowercase psi matches the factor-analysis
#'   convention -- `\boldsymbol\Psi_B = diag(psi_B)`; see `decisions.md`
#'   2026-05-14 notation reversal.)
#' @param psi_W Optional scalar or length-`n_traits` vector of trait-specific
#'   within-unit (observation-level) variances --
#'   `\boldsymbol\Psi_W = diag(psi_W)`.
#' @param sigma2_eps Row-level residual variance: one value for all traits, or
#'   one value per trait (length `n_traits`). Default 0.5.
#' @param seed Optional RNG seed. The caller's random-number state is restored on exit.
#' @param ... Reserved for future extensions; currently ignored. Only Gaussian
#'   responses are supported if `family` is explicitly supplied.
#'
#' @return A list with components:
#' \describe{
#'   \item{`data`}{Long-format data frame with one row per (unit,
#'     observation, trait): columns `unit`, `observation`, `trait`, `value`,
#'     and `unit_observation` -- the row id used for a per-observation
#'     diagonal within-unit grouping (one level per unit-observation cell).}
#'   \item{`truth`}{Named list of true parameter values: `alpha`, `Lambda_B`,
#'     `Lambda_W`, `psi_B`, `psi_W`, `sigma2_eps`.}
#' }
#'
#' @seealso [simulate_site_trait()] for the domain-specific
#'   `(site, species, trait)` functional-biogeography simulator with
#'   phylogenetic and spatial machinery.
#'
#' @export
#' @examples
#' set.seed(1)
#' ## Fixed-effects-only default (all structure NULL):
#' sim0 <- simulate_unit_trait(n_units = 20, n_obs_per_unit = 3, n_traits = 4)
#' head(sim0$data)
#' sim0$truth$alpha
#'
#' ## With a between-unit reduced-rank loading and diagonal within-unit term:
#' Lambda_B <- matrix(c(0.9, 0.7, -0.4, 0.2,
#'                      0.1, -0.2, 0.6, 0.8), nrow = 4, ncol = 2)
#' sim <- simulate_unit_trait(n_units = 40, n_obs_per_unit = 3, n_traits = 4,
#'                            Lambda_B = Lambda_B, psi_W = 0.3, seed = 1)
#' str(sim$truth)
simulate_unit_trait <- function(n_units        = 50L,
                                n_obs_per_unit = 3L,
                                n_traits       = 5L,
                                alpha          = NULL,
                                Lambda_B       = NULL,
                                Lambda_W       = NULL,
                                psi_B          = NULL,
                                psi_W          = NULL,
                                sigma2_eps     = 0.5,
                                seed           = NULL,
                                ...) {
  ## Seed before any other argument is read, and read each one only where it is
  ## first used: an argument such as `Lambda_B = matrix(rnorm(3), 3)` is then
  ## drawn from the seeded stream, in a fixed order. Keep each check at the
  ## point of first use; moving one earlier changes the simulated data.
  seed           <- .drop_scalar_dim(seed)
  .gllvmTMB_sim_check_seed(seed)
  .gllvmTMB_local_seed(seed)

  n_units        <- .gllvmTMB_sim_count(n_units)
  n_obs_per_unit <- .gllvmTMB_sim_count(n_obs_per_unit)
  n_traits       <- .gllvmTMB_sim_count(n_traits)
  .check_design_count(n_units, "n_units")
  .check_design_count(n_obs_per_unit, "n_obs_per_unit")
  .check_design_count(n_traits, "n_traits")
  n_units        <- as.integer(n_units)
  n_obs_per_unit <- as.integer(n_obs_per_unit)
  n_traits       <- as.integer(n_traits)
  .gllvmTMB_sim_check_size(c(n_units, n_obs_per_unit, n_traits),
                           "n_units, n_obs_per_unit and n_traits")

  .gllvmTMB_sim_check_vector(sigma2_eps, "sigma2_eps", n_traits, variance = TRUE)
  sd_eps <- rep_len(sqrt(sigma2_eps), n_traits)

  ## ---- Truth defaults ------------------------------------------------------
  if (is.null(alpha)) alpha <- stats::rnorm(n_traits, mean = 0, sd = 1)
  .gllvmTMB_sim_check_vector(alpha, "alpha", n_traits)

  ## ---- Between-unit b_{ut}: reduced-rank Lambda_B + diagonal psi_B ---------
  b_mat <- matrix(0, nrow = n_units, ncol = n_traits)
  B <- .gllvmTMB_sim_loading(Lambda_B, "Lambda_B", n_traits)
  if (!is.null(B)) {
    Z_B <- matrix(stats::rnorm(n_units * ncol(B)),
                  nrow = n_units, ncol = ncol(B))
    b_mat <- b_mat + Z_B %*% t(B)
  }
  if (!is.null(psi_B)) {
    .gllvmTMB_sim_check_vector(psi_B, "psi_B", n_traits, variance = TRUE, recycle = TRUE)
    psi_B <- rep_len(psi_B, n_traits)
    for (t in seq_len(n_traits))
      b_mat[, t] <- b_mat[, t] + stats::rnorm(n_units, sd = sqrt(psi_B[t]))
  }

  ## ---- Build long-format data ---------------------------------------------
  rows <- list()
  W <- .gllvmTMB_sim_loading(Lambda_W, "Lambda_W", n_traits)
  for (u in seq_len(n_units)) {
    for (o in seq_len(n_obs_per_unit)) {
      ## Within-unit observation-level w_{uot}: reduced-rank + diagonal.
      w_uot <- numeric(n_traits)
      if (!is.null(W)) {
        z_W   <- stats::rnorm(ncol(W))
        w_uot <- as.numeric(W %*% z_W)
      }
      if (!is.null(psi_W)) {
        if (length(rows) == 0L) {
          .gllvmTMB_sim_check_vector(psi_W, "psi_W", n_traits, variance = TRUE, recycle = TRUE)
          psi_W <- rep_len(psi_W, n_traits)
        }
        w_uot <- w_uot + stats::rnorm(n_traits, sd = sqrt(psi_W))
      }

      for (t in seq_len(n_traits)) {
        eta <- alpha[t] + b_mat[u, t] + w_uot[t]
        ## Gaussian response only at this stage.
        y <- eta + stats::rnorm(1, sd = sd_eps[t])
        rows[[length(rows) + 1L]] <- data.frame(
          unit             = u,
          observation      = o,
          unit_observation = paste(u, o, sep = "_"),
          trait            = paste0("trait_", t),
          value            = y,
          stringsAsFactors = FALSE
        )
      }
    }
  }
  dat <- do.call(rbind, rows)
  .gllvmTMB_sim_check_response(dat$value)

  # Do not force unrelated reserved arguments. In particular, do not silently
  # generate Gaussian data when a caller has requested another family. Read
  # after the last draw, because it was never read before.
  dot_names <- names(match.call(expand.dots = FALSE)$...)
  family_idx <- which(dot_names == "family")
  family <- if (length(family_idx)) ...elt(family_idx[[1L]])
  ## `family = NULL` is the same as leaving it out.
  if (!is.null(family) || length(family_idx) > 1L) {
    if (inherits(family, "family")) {
      family <- if (identical(family$link, "identity")) family$family else NULL
    } else if (identical(family, stats::gaussian)) {
      family <- "gaussian"
    }
    if (length(family_idx) != 1L || !is.character(family) ||
        length(family) != 1L || !is.null(dim(family)) || is.na(family) ||
        tolower(family) != "gaussian") {
      cli::cli_abort(c(
        "{.arg family} must specify a Gaussian response with identity link.",
        ">" = "Omit {.arg family} or use {.code family = 'gaussian'}."
      ))
    }
  }

  dat$unit             <- factor(dat$unit, levels = seq_len(n_units))
  dat$observation      <- factor(dat$observation, levels = seq_len(n_obs_per_unit))
  dat$unit_observation <- factor(dat$unit_observation)
  dat$trait            <- factor(dat$trait, levels = paste0("trait_", seq_len(n_traits)))
  ## Column order: ids first, then trait/value, then the unique() row id.
  dat <- dat[, c("unit", "observation", "trait", "value", "unit_observation")]

  ## psi recycling reflected in truth (matching simulate_site_trait()).
  truth <- list(
    alpha      = alpha,
    Lambda_B   = Lambda_B,
    Lambda_W   = Lambda_W,
    psi_B      = if (is.null(psi_B)) NULL else rep_len(psi_B, n_traits),
    psi_W      = if (is.null(psi_W)) NULL else rep_len(psi_W, n_traits),
    sigma2_eps = sigma2_eps
  )
  list(data  = dat,
       truth = truth)
}

## Refuse a simulation design that would have no rows (#2131), or would
## silently change size when converted to the integer dimensions used by R.
.check_design_count <- function(n, arg) {
  if (!.gllvmTMB_sim_real_vector(n) || length(n) != 1L || !is.finite(n) ||
      n < 1 || n > .Machine$integer.max || n != trunc(n)) {
    cli::cli_abort(c(
      "{.arg {arg}} must be at least 1 and a single finite whole number.",
      "x" = "Invalid counts can give a data set with no rows or overflow integer dimensions.",
      ">" = "Set {.arg {arg}} to a whole number of 1 or more, within the R integer range."
    ), call = rlang::caller_env())
  }
  invisible(NULL)
}

# A count may arrive as a 1 x 1 matrix or as text such as "4".
.gllvmTMB_sim_count <- function(x) {
  x <- .drop_scalar_dim(x)
  if (is.character(x) && length(x) == 1L) {
    value <- suppressWarnings(as.numeric(x))
    if (is.finite(value)) x <- value
  }
  x
}

.gllvmTMB_sim_real_vector <- function(x) {
  is.numeric(x) && typeof(x) %in% c("integer", "double") &&
    length(dim(x)) <= 1L  # tapply() returns a one-dimensional array
}

.gllvmTMB_sim_check_seed <- function(seed) {
  if (!is.null(seed) && (!.gllvmTMB_sim_real_vector(seed) ||
      length(seed) != 1L || !is.finite(seed) || seed != trunc(seed) ||
      abs(as.double(seed)) > .Machine$integer.max)) {
    cli::cli_abort(c(
      "{.arg seed} must be a single finite whole number in the R integer range or {.code NULL}.",
      ">" = "Use an integer seed such as {.code seed = 1L}, or omit it."
    ), call = rlang::caller_env())
  }
  invisible(NULL)
}

.gllvmTMB_sim_check_size <- function(dims, arg) {
  if (prod(as.double(dims)) > .Machine$integer.max) {
    cli::cli_abort(c(
      "The simulation dimensions ({arg}) exceed the integer size limit.",
      ">" = "Reduce the design counts before simulating."
    ), call = rlang::caller_env())
  }
  invisible(NULL)
}

.gllvmTMB_sim_check_vector <- function(x, arg, n_traits, variance = FALSE,
                                       recycle = FALSE) {
  expected <- if (variance) c(1L, n_traits) else n_traits
  # `recycle`: any non-empty length is accepted and later passed to rep_len().
  if (if (recycle) length(x) == 0L else !length(x) %in% expected) {
    if (variance) {
      cli::cli_abort(c(
        "{.arg {arg}} must have length 1 or {n_traits} (one value per trait).",
        "x" = "Got length {length(x)}.",
        ">" = "Pass one variance for all traits, or one per trait."
      ), call = rlang::caller_env())
    }
    cli::cli_abort(c(
      "{.arg {arg}} must have length {n_traits} (one value per trait).",
      ">" = "Supply one finite numeric value per trait."
    ), call = rlang::caller_env())
  }
  if (!.gllvmTMB_sim_real_vector(x) || any(!is.finite(x)) ||
      (variance && any(x < 0))) {
    requirement <- if (variance) "finite non-negative numeric" else "finite numeric"
    cli::cli_abort(c(
      "{.arg {arg}} must be a {requirement} vector.",
      ">" = "Supply a numeric vector without missing or infinite values; variances must be non-negative."
    ), call = rlang::caller_env())
  }
  invisible(NULL)
}

# Use ordinary numeric matrices for arithmetic, retaining the original
# matrix (including Matrix subclasses and dimnames) in the returned truth.
.gllvmTMB_sim_matrix <- function(x, arg, nr, nc) {
  if (is.data.frame(x)) x <- as.matrix(x)
  if (!(is.matrix(x) || inherits(x, "Matrix")) ||
      !identical(as.integer(dim(x)), as.integer(c(nr, nc)))) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a matrix with {nr} rows and {nc} columns.",
      ">" = "Check the matrix dimensions against the simulation design."
    ), call = rlang::caller_env())
  }
  if (!is.matrix(x)) x <- as.matrix(x)
  if (!is.numeric(x) || !typeof(x) %in% c("integer", "double") ||
      any(!is.finite(x))) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a finite numeric matrix.",
      ">" = "Replace missing, infinite or non-numeric entries with finite real numbers."
    ), call = rlang::caller_env())
  }
  x
}

.gllvmTMB_sim_loading <- function(x, arg, n_traits) {
  if (is.null(x)) return(NULL)
  if (is.data.frame(x)) x <- as.matrix(x)
  if (!(is.matrix(x) || inherits(x, "Matrix")) || nrow(x) != n_traits) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a loading matrix with {n_traits} rows.",
      ">" = "Use one row per trait and one column per latent dimension, or pass {.code NULL}."
    ), call = rlang::caller_env())
  }
  if (ncol(x) == 0L) return(matrix(numeric(), n_traits, 0L))
  .gllvmTMB_sim_matrix(x, arg, n_traits, ncol(x))
}

.gllvmTMB_sim_check_response <- function(x) {
  if (any(!is.finite(x))) {
    cli::cli_abort(c(
      "The simulated Gaussian response contains non-finite values.",
      ">" = "Reduce the magnitude of the intercepts, slopes, loadings or variances."
    ), call = rlang::caller_env())
  }
  invisible(NULL)
}
