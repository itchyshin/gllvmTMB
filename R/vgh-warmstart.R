## Map a VGH variational solution onto the Laplace engine's start values.
## Lambda and amean must rotate together. The packed loading vector has
## diagonal entries first, followed by the strict lower triangle in column
## order; the template stores scores as a rank x units matrix.

.vgh_ws_abort <- function(message, guidance) {
  cli::cli_abort(c("{message}", ">" = "{guidance}"))
}

.vgh_ws_number <- function(x) {
  is.numeric(x) && !is.complex(x) && is.null(dim(x)) &&
    length(x) == 1L && is.finite(x)
}

.vgh_ws_integer <- function(x, minimum = 1) {
  .vgh_ws_number(x) && x >= minimum && x <= .Machine$integer.max &&
    x == floor(x)
}

.vgh_ws_vector <- function(x) {
  is.numeric(x) && !is.complex(x) && is.null(dim(x)) &&
    length(x) > 0L && all(is.finite(x))
}

.vgh_ws_matrix <- function(x) {
  is.matrix(x) && is.numeric(x) && !is.complex(x) &&
    all(dim(x) > 0L) && all(is.finite(x))
}

.vgh_ws_name <- function(x) {
  is.character(x) && is.null(dim(x)) && length(x) == 1L &&
    !is.na(x) && nzchar(trimws(x))
}

.vgh_to_laplace_start <- function(fit, tol = 1e-8) {
  if (!inherits(fit, "vgh_fit") || !is.list(fit) || is.data.frame(fit) ||
      !is.null(dim(fit))) {
    .vgh_ws_abort(
      "`fit` must be a <vgh_fit> object.",
      "Supply the complete result of .vgh_fit()."
    )
  }
  if (!.vgh_ws_number(tol) || tol < 0) {
    .vgh_ws_abort(
      "`tol` must be a finite non-negative numeric scalar.",
      "Supply a rotation tolerance such as 1e-8."
    )
  }

  lambda <- fit[["Lambda"]]
  amean <- fit[["amean"]]
  if (!is.matrix(lambda) || !is.matrix(amean)) {
    .vgh_ws_abort(
      "`fit$Lambda` and `fit$amean` must both be matrices.",
      "Supply trait-by-rank loadings and unit-by-rank variational means."
    )
  }
  if (!is.numeric(lambda) || is.complex(lambda) ||
      !is.numeric(amean) || is.complex(amean)) {
    .vgh_ws_abort(
      "`fit$Lambda` and `fit$amean` must both be numeric matrices.",
      "Refit VGH or supply real numeric loadings and scores."
    )
  }

  n_traits <- nrow(lambda)
  rank <- ncol(lambda)
  n_units <- nrow(amean)

  if (ncol(amean) != rank) {
    .vgh_ws_abort(
      sprintf("Rank mismatch: Lambda has %d columns but amean has %d.",
              rank, ncol(amean)),
      "Use loadings and variational means from the same VGH fit."
    )
  }
  if (rank > n_traits) {
    .vgh_ws_abort(
      sprintf("Rank %d exceeds the number of traits (%d).", rank, n_traits),
      "Refit with a rank no greater than the number of traits."
    )
  }
  if (rank < 1L || n_traits < 1L || n_units < 1L) {
    .vgh_ws_abort(
      "Lambda and amean must have positive dimensions.",
      "Supply at least one trait, one unit and one latent dimension."
    )
  }
  if (!all(is.finite(lambda)) || !all(is.finite(amean))) {
    .vgh_ws_abort(
      "VGH returned non-finite Lambda or amean; refusing to warm-start.",
      "Check the VGH fit for numerical problems and refit before packing."
    )
  }

  eta_before <- tcrossprod(amean, lambda)
  g_before <- tcrossprod(lambda)
  if (!all(is.finite(eta_before)) || !all(is.finite(g_before))) {
    .vgh_ws_abort(
      "The unrotated linear predictor or G is non-finite.",
      "Rescale the data and refit VGH before attempting a warm start."
    )
  }

  rot <- .gllvmTMB_lower_triangular_rotation(lambda, amean)
  if (!is.list(rot) || is.data.frame(rot) || !is.null(dim(rot)) ||
      !.vgh_ws_matrix(rot[["loadings"]]) ||
      !.vgh_ws_matrix(rot[["scores"]]) ||
      !identical(dim(rot[["loadings"]]), dim(lambda)) ||
      !identical(dim(rot[["scores"]]), dim(amean))) {
    .vgh_ws_abort(
      "Rotation returned invalid loadings or scores.",
      "Check that the rotation preserves both matrix shapes and finite values."
    )
  }

  ## A loading-only rotation would fail this check.
  eta_after <- tcrossprod(rot$scores, rot$loadings)
  eta_scale <- max(1, max(abs(eta_before)))
  eta_dev <- max(abs(eta_after - eta_before)) / eta_scale
  if (!is.finite(eta_dev) || eta_dev > tol) {
    .vgh_ws_abort(
      sprintf(
        paste0("Rotation changed the linear predictor (relative deviation %.3e ",
               "> tol %.3e). The loadings and scores must rotate together."),
        eta_dev, tol
      ),
      "Verify the joint rotation of the original loadings and variational means."
    )
  }

  ## G = Lambda Lambda' is rotation invariant.
  g_after <- tcrossprod(rot$loadings)
  g_scale <- max(1, max(abs(g_before)))
  g_dev <- max(abs(g_after - g_before)) / g_scale
  if (!is.finite(g_dev) || g_dev > tol) {
    .vgh_ws_abort(
      sprintf(
        "Rotation changed G = Lambda Lambda' (relative deviation %.3e > tol %.3e).",
        g_dev, tol
      ),
      "Check that the loading transformation is orthogonal."
    )
  }

  ## Packing silently discards the strict upper triangle.
  block <- rot$loadings[seq_len(rank), seq_len(rank), drop = FALSE]
  upper <- row(block) < col(block)
  upper_dev <- if (any(upper)) max(abs(block[upper])) else 0
  if (!is.finite(upper_dev) || upper_dev > tol) {
    .vgh_ws_abort(
      sprintf(
        paste0("Leading %dx%d block is not lower-triangular after rotation ",
               "(max strict-upper entry %.3e > tol %.3e); packing would drop it."),
        rank, rank, upper_dev, tol
      ),
      "Check the triangular rotation before packing the loading matrix."
    )
  }

  theta_rr <- .gllvmTMB_pack_rr_theta(rot$loadings)
  expected_len <- as.double(n_traits) * rank -
    as.double(rank) * (rank - 1L) / 2
  if (length(theta_rr) != expected_len) {
    .vgh_ws_abort(
      sprintf(
        "Packed theta_rr has length %.0f; expected %.0f for %d traits at rank %d.",
        as.double(length(theta_rr)), expected_len, n_traits, rank
      ),
      "Pack the diagonal and strict lower triangle using the template convention."
    )
  }
  if (!.vgh_ws_vector(theta_rr)) {
    .vgh_ws_abort(
      "Packed theta_rr must be a finite numeric vector.",
      "Check the loading matrix and the reduced-rank packing routine."
    )
  }

  z <- t(rot$scores)
  if (!identical(dim(z), c(rank, n_units))) {
    .vgh_ws_abort(
      sprintf(
        "z has dimensions %s; expected %d x %d (rank x units).",
        paste(dim(z), collapse = " x "), rank, n_units
      ),
      "Transpose the unit-by-rank score matrix before seeding TMB."
    )
  }

  list(
    theta_rr = theta_rr,
    z = z,
    loadings = rot$loadings,
    scores = rot$scores,
    diagnostics = list(
      eta_rel_dev = eta_dev,
      g_rel_dev = g_dev,
      upper_tri_max = upper_dev,
      n_traits = n_traits,
      rank = rank,
      n_units = n_units,
      packed_length = length(theta_rr)
    )
  )
}

## Confirm that the start reached the TMB parameter list. The copying
## routine skips unmatched parameter names and shapes silently.
.vgh_assert_start_landed <- function(tmb_params, start, name_theta, name_z) {
  if (!is.list(tmb_params) || is.data.frame(tmb_params) ||
      !is.null(dim(tmb_params)) || !is.list(start) ||
      is.data.frame(start) || !is.null(dim(start))) {
    .vgh_ws_abort(
      "`tmb_params` and `start` must be lists.",
      "Supply the TMB parameter list and the result of .vgh_to_laplace_start()."
    )
  }
  if (!.vgh_ws_name(name_theta) || !.vgh_ws_name(name_z) ||
      name_theta == name_z) {
    .vgh_ws_abort(
      "`name_theta` and `name_z` must be distinct non-empty character scalars.",
      "Specify the loading and score parameter names for the same tier."
    )
  }
  missing <- setdiff(c(name_theta, name_z), names(tmb_params))
  if (length(missing)) {
    .vgh_ws_abort(
      sprintf("TMB parameter list has no entry named %s.",
              paste(sQuote(missing), collapse = ", ")),
      "Check the TMB parameter names and the reduced-rank tier being seeded."
    )
  }
  if (anyDuplicated(names(tmb_params)[names(tmb_params) %in%
                                      c(name_theta, name_z)]) ||
      anyDuplicated(names(start)[names(start) %in% c("theta_rr", "z")])) {
    .vgh_ws_abort(
      "Warm-start parameter names must be unique.",
      "Remove duplicate loading or score entries before checking the start."
    )
  }

  theta <- start[["theta_rr"]]
  z <- start[["z"]]
  got_theta <- tmb_params[[name_theta]]
  if (!.vgh_ws_vector(theta) || !.vgh_ws_vector(got_theta) ||
      length(got_theta) != length(theta) ||
      !isTRUE(all.equal(as.numeric(got_theta), as.numeric(theta)))) {
    .vgh_ws_abort(
      sprintf(
        paste0("Warm start did not land in `%s`: it still holds the default ",
               "(length %.0f vs %.0f supplied). The shapes must match exactly or ",
               "the copy is skipped silently."),
        name_theta, as.double(length(got_theta)), as.double(length(theta))
      ),
      "Copy the finite packed theta_rr vector into the matching TMB parameter."
    )
  }

  got_z <- tmb_params[[name_z]]
  if (!.vgh_ws_matrix(z) || !.vgh_ws_matrix(got_z) ||
      !identical(dim(got_z), dim(z)) ||
      !isTRUE(all.equal(as.numeric(got_z), as.numeric(z)))) {
    .vgh_ws_abort(
      sprintf(
        "Warm start did not land in `%s`: dimensions %s vs %s supplied.",
        name_z, paste(dim(got_z), collapse = " x "),
        paste(dim(z), collapse = " x ")
      ),
      "Copy the finite rank-by-unit score matrix into the matching TMB parameter."
    )
  }

  invisible(TRUE)
}

## Eligibility is deliberately fail-closed: malformed or unsupported model
## data return a reason, not an error that interrupts an ordinary Laplace fit.
.vgh_warm_start_eligible <- function(tmb_data, family_name) {
  if (!is.list(tmb_data) || is.data.frame(tmb_data) ||
      !is.null(dim(tmb_data))) {
    return("tmb_data must be a model data list")
  }
  flag <- function(x) {
    (is.logical(x) || is.numeric(x)) && !is.complex(x) &&
      is.null(dim(x)) && length(x) == 1L && !is.na(x) &&
      x %in% c(0, 1)
  }

  rr <- tmb_data[["use_rr_B"]]
  if (!flag(rr) || rr != 1L) {
    return("no between-unit reduced-rank tier")
  }
  diag_b <- tmb_data[["use_diag_B"]] %||% 0L
  rr_w <- tmb_data[["use_rr_W"]] %||% 0L
  diag_w <- tmb_data[["use_diag_W"]] %||% 0L
  if (!flag(diag_b) || !flag(rr_w) || !flag(diag_w)) {
    return("invalid tier flags; expected scalar zero or one")
  }
  if (diag_b == 1L) {
    return("a free between-unit diagonal tier is present (Psi scope, see dev-log)")
  }
  if (rr_w == 1L || diag_w == 1L) {
    return("a within-unit tier is present; VGH covers the between-unit tier only")
  }
  if (!.vgh_ws_name(family_name)) {
    return("family_name must be a non-empty character scalar")
  }
  family_name <- unname(family_name)
  if (!family_name %in% c("gaussian", "binomial", "poisson")) {
    return(sprintf("family '%s' is not one VGH admits", family_name))
  }

  observed <- tmb_data[["is_y_observed"]]
  if (!(is.numeric(observed) || is.logical(observed)) ||
      is.complex(observed) || !is.null(dim(observed)) ||
      !length(observed) || anyNA(observed) || any(observed != 1L)) {
    return("missing responses; VGH requires a complete grid")
  }
  n_sites <- tmb_data[["n_sites"]]
  n_traits <- tmb_data[["n_traits"]]
  if (!.vgh_ws_integer(n_sites) || !.vgh_ws_integer(n_traits)) {
    return("n_sites and n_traits must be positive integer scalars")
  }
  n_expected <- as.double(n_sites) * n_traits
  y <- tmb_data[["y"]]
  if (length(y) != n_expected) {
    return("unbalanced unit x trait grid; VGH requires a complete rectangle")
  }
  if (length(observed) != n_expected) {
    return("missing responses; VGH requires a complete grid")
  }
  if (!.vgh_ws_vector(y)) {
    return("responses must be a finite numeric vector")
  }
  if (family_name != "gaussian" && any(y < 0 | y != floor(y))) {
    return("count responses must be non-negative integers")
  }

  ## Some callers use a minimal data list solely to query model scope.
  ## Validate additional fields when present; the builder requires indices
  ## and rank. Trial counts are meaningful only for binomial responses.
  rank <- tmb_data[["d_B"]]
  if (!is.null(rank) &&
      (!.vgh_ws_integer(rank) || rank > n_traits)) {
    return("d_B must be a positive integer no greater than n_traits")
  }
  trials <- tmb_data[["n_trials"]]
  if (family_name == "binomial" && !is.null(trials)) {
    if (!.vgh_ws_vector(trials) || length(trials) != n_expected ||
        any(trials != floor(trials) | trials < 0 |
            trials > .Machine$integer.max)) {
      return("n_trials must contain one non-negative integer per response")
    }
    if (any(y > trials)) {
      return("binomial responses cannot exceed n_trials")
    }
  }

  site <- tmb_data[["site_id"]]
  trait <- tmb_data[["trait_id"]]
  valid_index <- function(x, size) {
    if (!.vgh_ws_vector(x) || length(x) != n_expected ||
        any(x != floor(x))) return(FALSE)
    base <- if (min(x) == 0) 0 else 1
    all(x >= base & x < as.double(size) + base)
  }
  if ((!is.null(site) && !valid_index(site, n_sites)) ||
      (!is.null(trait) && !valid_index(trait, n_traits))) {
    return("site_id and trait_id must be in-range integer observation indices")
  }
  if (!is.null(site) && !is.null(trait)) {
    key <- (as.double(site) - min(site)) * n_traits +
      (as.double(trait) - min(trait))
    if (anyDuplicated(key)) {
      return("unbalanced unit x trait grid; VGH requires a complete rectangle")
    }
  }
  TRUE
}

.vgh_build_warm_start <- function(tmb_data, family_name, maxit = 50L,
                                  verbose = FALSE) {
  if (!is.logical(verbose) || !is.null(dim(verbose)) ||
      length(verbose) != 1L || is.na(verbose)) {
    .vgh_ws_abort(
      "`verbose` must be a non-missing logical scalar.",
      "Set verbose to TRUE or FALSE."
    )
  }
  if (!.vgh_ws_integer(maxit)) {
    .vgh_ws_abort(
      "`maxit` must be a positive integer scalar.",
      "Supply a finite iteration limit such as 50L."
    )
  }

  ok <- .vgh_warm_start_eligible(tmb_data, family_name)
  if (isTRUE(ok)) {
    family_name <- unname(family_name)
    required <- c("site_id", "trait_id", "d_B")
    if (family_name == "binomial") {
      required <- c(required, "n_trials")
    }
    absent <- required[vapply(required, function(nm) {
      is.null(tmb_data[[nm]])
    }, logical(1))]
    if (length(absent)) {
      ok <- paste("missing TMB data:", paste(absent, collapse = ", "))
    }
  }
  if (!isTRUE(ok)) {
    if (isTRUE(verbose)) message("VGH warm start declined: ", ok)
    return(NULL)
  }

  ## TMB indices are 0-based; VGH wants 1-based.
  bump <- function(ix) {
    ix <- as.integer(ix)
    if (length(ix) && min(ix) == 0L) ix + 1L else ix
  }

  n_units <- as.integer(tmb_data$n_sites)
  n_traits <- as.integer(tmb_data$n_traits)
  trials <- tmb_data[["n_trials"]]
  if (family_name != "binomial" &&
      (!.vgh_ws_vector(trials) || length(trials) != length(tmb_data$y) ||
       any(trials < 0 | trials != floor(trials) |
           trials > .Machine$integer.max))) {
    trials <- rep.int(1L, length(tmb_data$y))
  }

  ## Gaussian anchor fixes the residual sd. Use a pooled estimate after
  ## removing trait means; Laplace subsequently re-estimates dispersion.
  gaussian_sd <- 1
  if (identical(family_name, "gaussian")) {
    tid <- bump(tmb_data$trait_id)
    resid <- as.numeric(tmb_data$y) - stats::ave(as.numeric(tmb_data$y), tid)
    gaussian_sd <- stats::sd(resid)
    if (!is.finite(gaussian_sd) || gaussian_sd <= 0) gaussian_sd <- 1
  }

  fam <- if (identical(family_name, "gaussian")) "gaussian_anchor" else family_name
  link <- if (identical(family_name, "gaussian")) "identity" else
    if (identical(family_name, "binomial")) "logit" else "log"

  fit <- tryCatch(
    .vgh_fit(
      y = as.numeric(tmb_data$y),
      n_trials = as.integer(trials),
      X = matrix(1, length(tmb_data$y), 1),
      unit_id = bump(tmb_data$site_id),
      trait_id = bump(tmb_data$trait_id),
      N = n_units, T = n_traits, q = as.integer(tmb_data$d_B),
      family = fam, link = link, gaussian_sd = gaussian_sd,
      maxit = maxit
    ),
    error = function(e) {
      if (isTRUE(verbose)) message("VGH warm start failed: ", conditionMessage(e))
      NULL
    }
  )
  if (is.null(fit)) return(NULL)

  start <- tryCatch(.vgh_to_laplace_start(fit), error = function(e) {
    if (isTRUE(verbose)) message("VGH packing transform failed: ", conditionMessage(e))
    NULL
  })
  if (is.null(start)) return(NULL)

  if (!identical(dim(start$z), c(as.integer(tmb_data$d_B), n_units))) {
    .vgh_ws_abort(
      sprintf(
        "VGH warm start produced z of %s; template expects %d x %d.",
        paste(dim(start$z), collapse = " x "), as.integer(tmb_data$d_B), n_units
      ),
      "Check the VGH rank and unit count against the TMB template."
    )
  }
  if (nrow(start$loadings) != n_traits) {
    .vgh_ws_abort(
      "VGH warm start produced an incompatible number of traits.",
      "Check the VGH loading rows against the TMB trait count."
    )
  }
  start$vgh_seconds <- fit[["seconds"]]
  start$vgh_elbo <- fit[["elbo"]]

  ## The intercept-only design permits direct mapping only for a 1 x T Beta.
  if (.vgh_ws_matrix(fit[["Beta"]]) && nrow(fit$Beta) == 1L &&
      ncol(fit$Beta) == n_traits) {
    start$b_fix <- as.numeric(fit$Beta)
  }
  if (identical(family_name, "gaussian") && is.finite(gaussian_sd) &&
      gaussian_sd > 0) {
    start$log_sigma_eps <- log(gaussian_sd)
  }
  start
}
