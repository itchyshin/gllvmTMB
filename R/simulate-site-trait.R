#' Simulate a functional-biogeography GLLVM dataset (sites × species × traits)
#'
#' Simulates a three-dimensional dataset from the Nakagawa et al. (in
#' prep) functional-biogeography model:
#' \deqn{y_{sit} = \alpha_t + x_s'\beta_t + r_{st} + u_{st} + e_{sit} + p_{it} + q_{it}}
#'
#' This simulator is domain-specific: it produces a `(site, species,
#' trait)` cube, which is the canonical functional-biogeography
#' layout. The package as a whole works for any `(unit, trait)`
#' stacked-trait GLLVM (`unit` may be site, individual, species,
#' paper, ...); this particular simulator targets the site × species
#' × trait special case used in the methods paper. For simulations
#' from a generic `(unit, observation, trait)` design without
#' phylogenetic or spatial structure, use [simulate_unit_trait()].
#'
#' Each component can be turned on or off via the corresponding variance /
#' loading argument. The default settings produce a fixed-effects-only dataset
#' suitable for Stage-1 regression tests.
#'
#' @param n_sites Integer; number of sites \eqn{S}.
#' @param n_species Integer; number of species \eqn{I} in the regional pool.
#' @param n_traits Integer; number of traits \eqn{T}.
#' @param mean_species_per_site Average number of species observed per site
#'   (Poisson with this mean, truncated at \eqn{n_{species}}). Default 5.
#' @param n_predictors Integer; number of site-level predictors. Default 2.
#'   Use `0` for a dataset with no `env_*` covariates.
#' @param alpha Optional length-`n_traits` vector of trait intercepts; random
#'   if `NULL`.
#' @param beta Optional `n_traits` x `n_predictors` matrix of trait-specific
#'   slopes; random if `NULL`.
#' @param sigma2_eps Residual variance (`psi_W` only term in fixed-effects-only
#'   simulator). Default 0.5. Supply one value or one per trait.
#' @param Lambda_B,Lambda_W Optional `n_traits` x `d_B` / `n_traits` x `d_W`
#'   loading matrices for between-site / within-site reduced-rank components.
#'   Set to `NULL` (default) to omit.
#' @param psi_B,psi_W Optional scalars or length-`n_traits` vectors of trait-specific
#'   variances at the global / local level. (Lowercase psi matches the
#'   factor-analysis convention -- `\boldsymbol\Psi_B = diag(psi_B)`,
#'   `\boldsymbol\Psi_W = diag(psi_W)`; see `decisions.md` 2026-05-14
#'   notation reversal.)
#' @param sigma2_phy,sigma2_sp Optional scalars or length-`n_traits` vectors of
#'   phylogenetic and non-phylogenetic species variance. `Cphy` is required
#'   if `sigma2_phy` is supplied.
#' @param Cphy Optional `n_species` x `n_species` phylogenetic correlation
#'   matrix. If supplied, used to draw `p_it`. Species `i` in the returned
#'   data is row `i` of `Cphy`, and its label is the integer `i`, not
#'   `rownames(Cphy)`. Before fitting with `Cphy`, set its row and column names
#'   to `as.character(seq_len(n_species))`; before fitting with the tree behind
#'   `Cphy = ape::vcv(tree)`, set `tree$tip.label` to the same labels.
#' @param spatial_range,sigma2_spa Optional spatial range and per-trait
#'   variance for an exponential spatial residual `r_st`. If both supplied
#'   and `coords` is `NULL`, sites are placed uniformly in `[0, 1]^2`.
#' @param coords Optional `n_sites` x 2 matrix of site coordinates, longitude
#'   then latitude; further columns are allowed (used when
#'   `spatial_range` is supplied).
#' @param seed Optional RNG seed. The caller's random-number state is restored on exit.
#'
#' @return A list with components:
#' \describe{
#'   \item{`data`}{Long-format data frame with one row per (site, species,
#'     trait) observation: columns `site`, `species`, `trait`, `value`,
#'     `site_species`, predictors `env_1`, …, `env_n_predictors`, plus `lon`
#'     and `lat` if coords were generated.}
#'   \item{`truth`}{Named list of true parameter values (alpha, beta,
#'     Lambda_B, Lambda_W, psi_B, psi_W, sigma2_phy, sigma2_sp, sigma2_spa,
#'     spatial_range, sigma2_eps, and when reduced-rank terms are used,
#'     `z_B` / `z_W` latent-score draws for [extract_latent_scores()].}
#'   \item{`Cphy`}{The phylogenetic correlation matrix used (or `NULL`).}
#'   \item{`coords`}{Site coordinates used (or `NULL`).}
#' }
#'
#' @seealso [simulate_unit_trait()] for the generic
#'   `(unit, observation, trait)` simulator without phylogenetic or
#'   spatial machinery.
#'
#' @export
#' @examples
#' set.seed(1)
#' sim <- simulate_site_trait(n_sites = 30, n_species = 8, n_traits = 3,
#'                            mean_species_per_site = 4)
#' head(sim$data)
#' sim$truth$alpha
simulate_site_trait <- function(n_sites = 50,
                                n_species = 20,
                                n_traits = 3,
                                mean_species_per_site = 5,
                                n_predictors = 2,
                                alpha = NULL,
                                beta = NULL,
                                sigma2_eps = 0.5,
                                Lambda_B = NULL,
                                Lambda_W = NULL,
                                psi_B = NULL,
                                psi_W = NULL,
                                sigma2_phy = NULL,
                                sigma2_sp = NULL,
                                Cphy = NULL,
                                spatial_range = NULL,
                                sigma2_spa = NULL,
                                coords = NULL,
                                seed = NULL) {
  ## Seed before any other argument is read, and read each one only where it is
  ## first used: an argument such as `alpha = rnorm(3)` is then drawn from the
  ## seeded stream, in a fixed order. Keep each check at the point of first
  ## use; moving one earlier changes the simulated data.
  ## 1 x 1 matrices are read as the single number they hold.
  seed <- .drop_scalar_dim(seed)
  .gllvmTMB_sim_check_seed(seed)
  .gllvmTMB_local_seed(seed)

  n_sites <- .drop_scalar_dim(n_sites)
  n_species <- .drop_scalar_dim(n_species)
  n_traits <- .drop_scalar_dim(n_traits)
  n_predictors <- .drop_scalar_dim(n_predictors)
  .check_design_count(n_sites, "n_sites")
  .check_design_count(n_species, "n_species")
  .check_design_count(n_traits, "n_traits")
  if (!.gllvmTMB_sim_real_vector(n_predictors) || length(n_predictors) != 1L ||
      !is.finite(n_predictors) || n_predictors < 0 ||
      n_predictors > .Machine$integer.max || n_predictors != trunc(n_predictors)) {
    cli::cli_abort(c(
      "{.arg n_predictors} must be a single non-negative whole number.",
      ">" = "Use {.code n_predictors = 0} for a covariate-free dataset."
    ))
  }
  n_sites <- as.integer(n_sites)
  n_species <- as.integer(n_species)
  n_traits <- as.integer(n_traits)
  n_predictors <- as.integer(n_predictors)
  .gllvmTMB_sim_check_size(c(n_sites, n_traits), "n_sites and n_traits")
  .gllvmTMB_sim_check_size(c(n_species, n_traits), "n_species and n_traits")
  .gllvmTMB_sim_check_size(c(n_sites, n_predictors), "n_sites and n_predictors")
  .gllvmTMB_sim_check_size(c(n_traits, n_predictors), "n_traits and n_predictors")

  ## ---- Truth defaults ------------------------------------------------------
  if (is.null(alpha)) alpha <- stats::rnorm(n_traits, mean = 0, sd = 1)
  .gllvmTMB_sim_check_vector(alpha, "alpha", n_traits)
  if (is.null(beta)) {
    beta <- matrix(stats::rnorm(n_traits * n_predictors, sd = 0.5),
                   nrow = n_traits, ncol = n_predictors)
  }
  beta_mat <- .gllvmTMB_sim_matrix(beta, "beta", n_traits, n_predictors)

  ## ---- Site-level predictors ----------------------------------------------
  X <- matrix(stats::rnorm(n_sites * n_predictors), nrow = n_sites, ncol = n_predictors,
              dimnames = list(NULL, if (n_predictors > 0) paste0("env_", seq_len(n_predictors))))

  ## ---- Spatial r_{st} (optional) ------------------------------------------
  ## Both spatial_range and sigma2_spa are required to draw r_st; otherwise no
  ## spatial signal is simulated yet truth would advertise variance that never
  ## entered the DGP (#1419; same pattern as sigma2_phy / Cphy in #655).
  if (!is.null(spatial_range) && is.null(sigma2_spa)) {
    cli::cli_abort(c(
      "{.arg spatial_range} was supplied but {.arg sigma2_spa} is {.code NULL}.",
      "x" = "No spatial signal can be simulated without the per-trait spatial variance.",
      ">" = "Pass {.arg sigma2_spa}, or omit {.arg spatial_range}."
    ))
  }
  if (!is.null(sigma2_spa) && is.null(spatial_range)) {
    cli::cli_abort(c(
      "{.arg sigma2_spa} was supplied but {.arg spatial_range} is {.code NULL}.",
      "x" = "No spatial signal can be simulated without the spatial range.",
      ">" = "Pass {.arg spatial_range}, or omit {.arg sigma2_spa}."
    ))
  }
  if (!is.null(spatial_range)) {
    .gllvmTMB_sim_check_vector(sigma2_spa, "sigma2_spa", n_traits, variance = TRUE)
    if (!.gllvmTMB_sim_real_vector(spatial_range) || length(spatial_range) != 1L ||
        !is.finite(spatial_range) || spatial_range <= 0) {
      cli::cli_abort(c(
        "{.arg spatial_range} must be a single finite positive number.",
        ">" = "Use a strictly positive spatial range in the same units as {.arg coords}."
      ))
    }
    .gllvmTMB_sim_check_size(c(n_sites, n_sites), "n_sites for spatial covariance")
  }
  r_mat <- matrix(0, nrow = n_sites, ncol = n_traits)
  if (!is.null(spatial_range) && !is.null(sigma2_spa)) {
    if (is.null(coords)) {
      coords <- cbind(lon = stats::runif(n_sites), lat = stats::runif(n_sites))
    }
    ## Extra columns are allowed. The distances use every column, so they must
    ## all be finite numbers. Numbers stored as text and logical values are read
    ## as numbers, as stats::dist() reads them; factors and other types are not.
    coords_mat <- coords
    plain <- !is.data.frame(coords) || all(vapply(coords, function(column) {
      is.numeric(column) || is.character(column) || is.logical(column)
    }, logical(1L)))
    if (plain && (is.data.frame(coords) || inherits(coords, "Matrix"))) {
      coords_mat <- as.matrix(coords)
    }
    if (plain && is.matrix(coords_mat) &&
        (is.character(coords_mat) || is.logical(coords_mat))) {
      suppressWarnings(storage.mode(coords_mat) <- "double")
    }
    coords_mat <- .gllvmTMB_sim_matrix(coords_mat, "coords", n_sites,
                                       max(2L, NCOL(coords)))
    D <- as.matrix(stats::dist(coords_mat))
    if (any(!is.finite(D))) {
      cli::cli_abort(c(
        "{.arg coords} produce non-finite spatial distances.",
        ">" = "Rescale the coordinates and {.arg spatial_range} to compatible finite units."
      ))
    }
    K <- exp(-D / spatial_range)
    sigma2_spa <- rep_len(sigma2_spa, n_traits)
    for (t in seq_len(n_traits)) {
      ## Draw first, so that a zero variance leaves the later draws unchanged.
      z <- stats::rnorm(n_sites)
      ## The jitter would add noise with SD 1e-4 to a zero-variance trait (#2129).
      if (sigma2_spa[t] == 0) next
      L <- .gllvmTMB_sim_chol(sigma2_spa[t] * K + 1e-8 * diag(n_sites), "sigma2_spa")
      r_mat[, t] <- as.numeric(t(L) %*% z)
    }
  }

  ## ---- Reduced-rank between-site u_{st} -----------------------------------
  u_mat <- matrix(0, nrow = n_sites, ncol = n_traits)
  Z_B <- NULL
  B <- .gllvmTMB_sim_loading(Lambda_B, "Lambda_B", n_traits)
  if (!is.null(B)) {
    Z_B <- matrix(stats::rnorm(n_sites * ncol(B)),
                  nrow = n_sites, ncol = ncol(B))
    rownames(Z_B) <- as.character(seq_len(n_sites))
    colnames(Z_B) <- sprintf("LV%d", seq_len(ncol(B)))
    u_mat <- u_mat + Z_B %*% t(B)
  }
  if (!is.null(psi_B)) {
    .gllvmTMB_sim_check_vector(psi_B, "psi_B", n_traits, variance = TRUE, recycle = TRUE)
    psi_B <- rep_len(psi_B, n_traits)
    for (t in seq_len(n_traits))
      u_mat[, t] <- u_mat[, t] + stats::rnorm(n_sites, sd = sqrt(psi_B[t]))
  }

  ## ---- Species-level p_{it} (phylo) and q_{it} (non-phylo) ----------------
  ## Cphy is required when sigma2_phy is supplied; otherwise no phylo signal is
  ## simulated yet truth$sigma2_phy would advertise variance that never entered
  ## the DGP (#655).
  if (!is.null(sigma2_phy) && is.null(Cphy)) {
    cli::cli_abort(c(
      "{.arg sigma2_phy} was supplied but {.arg Cphy} is {.code NULL}.",
      "x" = "No phylogenetic signal can be simulated without the phylogenetic correlation matrix.",
      ">" = "Pass {.arg Cphy}, or omit {.arg sigma2_phy}."
    ))
  }
  if (!is.null(Cphy)) {
    if (!is.null(sigma2_phy)) {
      .gllvmTMB_sim_check_vector(sigma2_phy, "sigma2_phy", n_traits, variance = TRUE)
    }
    .gllvmTMB_sim_check_size(c(n_species, n_species), "n_species for Cphy")
    C <- .gllvmTMB_sim_matrix(Cphy, "Cphy", n_species, n_species)
    if (max(abs(C - t(C))) > 1e-10 * max(1, max(abs(C))) || any(diag(C) <= 0)) {
      cli::cli_abort(c(
        "{.arg Cphy} must be symmetric and positive definite with positive diagonal entries.",
        ">" = "Supply a symmetric phylogenetic covariance or correlation matrix."
      ))
    }
    # Keep the original diagonal jitter, including for numerically singular
    # phylogenetic covariances. Never let chol silently ignore a bad triangle.
    Lphy <- .gllvmTMB_sim_chol(C + 1e-8 * diag(n_species), "Cphy")
  }
  p_mat <- matrix(0, nrow = n_species, ncol = n_traits)
  q_mat <- matrix(0, nrow = n_species, ncol = n_traits)
  if (!is.null(Cphy)) {
    sigma2_phy <- if (is.null(sigma2_phy)) rep(1, n_traits) else rep_len(sigma2_phy, n_traits)
    for (t in seq_len(n_traits)) {
      p_mat[, t] <- sqrt(sigma2_phy[t]) * as.numeric(t(Lphy) %*% stats::rnorm(n_species))
    }
  }
  if (!is.null(sigma2_sp)) {
    .gllvmTMB_sim_check_vector(sigma2_sp, "sigma2_sp", n_traits, variance = TRUE)
    sigma2_sp <- rep_len(sigma2_sp, n_traits)
    for (t in seq_len(n_traits))
      q_mat[, t] <- stats::rnorm(n_species, sd = sqrt(sigma2_sp[t]))
  }

  ## ---- Pick which species occur at which sites ----------------------------
  mean_species_per_site <- .drop_scalar_dim(mean_species_per_site)
  if (!.gllvmTMB_sim_real_vector(mean_species_per_site) ||
      length(mean_species_per_site) != 1L || !is.finite(mean_species_per_site) ||
      mean_species_per_site < 0) {
    cli::cli_abort(c(
      "{.arg mean_species_per_site} must be a single finite non-negative number.",
      ">" = "Supply a non-negative Poisson mean, for example {.code mean_species_per_site = 5}."
    ))
  }
  occur <- vector("list", n_sites)
  for (s in seq_len(n_sites)) {
    n_obs <- max(1L, min(n_species,
                         stats::rpois(1, mean_species_per_site)))
    occur[[s]] <- sort(sample.int(n_species, n_obs, replace = FALSE))
  }

  ## ---- Build long-format data --------------------------------------------
  ## Columns are preallocated and the data frame is built once: one
  ## data.frame() per row plus do.call(rbind, ...) took ~0.4 s for 1.5k rows
  ## (#1581). Draw order per (site, species) pair is unchanged: z_W, psi_W
  ## noise, then one residual draw per trait.
  n_pairs <- sum(lengths(occur))
  .gllvmTMB_sim_check_size(c(n_pairs, n_traits), "observed site-species pairs and n_traits")
  n_rows  <- n_pairs * n_traits
  site_v  <- integer(n_rows)
  sp_v    <- integer(n_rows)
  trait_v <- integer(n_rows)
  value_v <- numeric(n_rows)
  z_W_draws <- list()
  W <- .gllvmTMB_sim_loading(Lambda_W, "Lambda_W", n_traits)
  if (!is.null(psi_W)) {
    .gllvmTMB_sim_check_vector(psi_W, "psi_W", n_traits, variance = TRUE, recycle = TRUE)
    psi_W <- rep_len(psi_W, n_traits)
  }
  k <- 0L
  for (s in seq_len(n_sites)) {
    for (i in occur[[s]]) {
      ## Within-site reduced-rank e_{sit}
      e_sit <- numeric(n_traits)
      if (!is.null(W)) {
        z_W <- stats::rnorm(ncol(W))
        z_W_draws[[paste(s, i, sep = "_")]] <- z_W
        e_sit <- as.numeric(W %*% z_W)
      }
      if (!is.null(psi_W)) {
        e_sit <- e_sit + stats::rnorm(n_traits, sd = sqrt(psi_W))
      }
      ## Gaussian response only at this stage; non-Gaussian comes later
      if (k == 0L) {
        .gllvmTMB_sim_check_vector(sigma2_eps, "sigma2_eps", n_traits, variance = TRUE)
      }
      noise <- stats::rnorm(n_traits, sd = sqrt(sigma2_eps))

      for (t in seq_len(n_traits)) {
        eta_st <- alpha[t] + sum(X[s, ] * beta_mat[t, ])
        eta <- eta_st + r_mat[s, t] + u_mat[s, t] + e_sit[t] +
          p_mat[i, t] + q_mat[i, t]
        k <- k + 1L
        site_v[k]  <- s
        sp_v[k]    <- i
        trait_v[k] <- t
        value_v[k] <- eta + noise[t]
      }
    }
  }
  .gllvmTMB_sim_check_response(value_v)
  dat <- data.frame(
    site         = site_v,
    species      = sp_v,
    site_species = paste(site_v, sp_v, sep = "_"),
    trait        = paste0("trait_", trait_v),
    value        = value_v,
    stringsAsFactors = FALSE
  )
  ## Attach site predictors and (if used) coords
  for (k in seq_len(n_predictors)) dat[[paste0("env_", k)]] <- X[dat$site, k]
  if (!is.null(coords)) {
    ## Columns 1 and 2 are lon and lat.
    ## With a spatial range the shape was checked with the distances above.
    ## Without one the values do not enter the simulation.
    if (is.null(spatial_range) &&
        (length(dim(coords)) != 2L || nrow(coords) != n_sites ||
         ncol(coords) < 2L)) {
      cli::cli_abort(c(
        "{.arg coords} must be a matrix with {n_sites} rows and at least 2 columns.",
        ">" = "Supply one row per site, with longitude and latitude first."
      ))
    }
    ## Copied as given, whatever their type.
    dat$lon <- coords[dat$site, 1]
    dat$lat <- coords[dat$site, 2]
  }
  dat$site         <- factor(dat$site, levels = seq_len(n_sites))
  dat$species      <- factor(dat$species, levels = seq_len(n_species))
  dat$site_species <- factor(dat$site_species)
  dat$trait        <- factor(dat$trait, levels = paste0("trait_", seq_len(n_traits)))

  Z_W <- NULL
  if (!is.null(Lambda_W) && length(z_W_draws) > 0L) {
    ss_levels <- levels(dat$site_species)
    Z_W <- matrix(
      NA_real_,
      nrow = length(ss_levels),
      ncol = ncol(W),
      dimnames = list(
        ss_levels,
        sprintf("LV%d", seq_len(ncol(W)))
      )
    )
    for (nm in names(z_W_draws)) {
      Z_W[nm, ] <- z_W_draws[[nm]]
    }
  }

  truth <- list(
    alpha          = alpha,
    beta           = beta,
    sigma2_eps     = sigma2_eps,
    Lambda_B       = Lambda_B,
    Lambda_W       = Lambda_W,
    psi_B          = psi_B,
    psi_W          = psi_W,
    sigma2_phy     = sigma2_phy,
    sigma2_sp      = sigma2_sp,
    sigma2_spa     = sigma2_spa,
    spatial_range  = spatial_range,
    z_B            = Z_B,
    z_W            = Z_W
  )
  structure(
    list(data = dat, truth = truth, Cphy = Cphy, coords = coords),
    class = c("gllvmTMB_site_trait_sim", "list")
  )
}

.gllvmTMB_sim_chol <- function(x, arg) {
  R <- if (all(is.finite(x))) tryCatch(chol(x), error = function(e) NULL)
  if (is.null(R) || any(!is.finite(R)) || any(diag(R) <= 0)) {
    cli::cli_abort(c(
      "The covariance for {.arg {arg}} must be finite and positive definite after diagonal jitter.",
      ">" = "Check the covariance, variance scales and coordinates before simulating."
    ), call = rlang::caller_env())
  }
  R
}
