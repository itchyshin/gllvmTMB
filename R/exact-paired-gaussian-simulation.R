.exact_pair_abort <- function(message, hint = "Pass an intact exact-zero, two-kernel Gaussian ML fit.") {
  cli::cli_abort(c(message, ">" = hint), .envir = parent.frame())
}

.exact_pair_integer <- function(x, lower = -.Machine$integer.max) {
  is.numeric(x) && is.null(dim(x)) && length(x) == 1L && is.finite(x) &&
    x >= lower && x <= .Machine$integer.max && x == trunc(x)
}

.exact_pair_check_seed <- function(seed) {
  if (!.exact_pair_integer(seed)) {
    .exact_pair_abort("`seed` must be one finite integer.", "Pass a seed such as 42L.")
  }
}

# Draw one response from the exact paired-kernel Gaussian model.
#
# This internal primitive is intended for parametric-bootstrap work. It samples
# each tier's shared loading process and trait-specific Psi process from the
# same raw unit kernel, then returns values in the caller's observed-cell order.
# It does not fit a model or decide which fitted object fields define a tier.
.gllvmTMB_simulate_exact_pair_gaussian <- function(
  tiers,
  mean,
  observed_unit_id,
  observed_trait_id,
  seed
) {
  if (!is.list(tiers) || length(tiers) != 2L ||
      is.null(names(tiers)) || anyNA(names(tiers)) ||
      any(!nzchar(names(tiers))) || anyDuplicated(names(tiers))) {
    .exact_pair_abort("`tiers` must be a named list containing exactly two kernel tiers.",
                      "Give each of the two tiers a distinct nonempty name.")
  }
  if (!is.matrix(mean) || !is.numeric(mean) || any(!is.finite(mean))) {
    .exact_pair_abort("`mean` must be a finite numeric unit-by-trait matrix.",
                      "Supply numeric fitted means with units in rows and traits in columns.")
  }
  n_unit <- nrow(mean)
  n_trait <- ncol(mean)
  if (n_unit < 1L || n_trait < 1L || is.null(rownames(mean)) ||
      is.null(colnames(mean)) || anyDuplicated(rownames(mean)) ||
      anyDuplicated(colnames(mean)) || anyNA(rownames(mean)) ||
      anyNA(colnames(mean)) || any(!nzchar(rownames(mean))) ||
      any(!nzchar(colnames(mean)))) {
    .exact_pair_abort("`mean` must have nonempty, unique unit and trait names.",
                      "Name every row and column and include at least one of each.")
  }
  .exact_pair_check_seed(seed)
  if (!is.numeric(observed_unit_id) || !is.numeric(observed_trait_id) ||
      !is.null(dim(observed_unit_id)) || !is.null(dim(observed_trait_id)) ||
      length(observed_unit_id) < 1L ||
      length(observed_unit_id) != length(observed_trait_id) ||
      any(!is.finite(observed_unit_id)) ||
      any(!is.finite(observed_trait_id)) ||
      any(abs(observed_unit_id) > .Machine$integer.max) ||
      any(abs(observed_trait_id) > .Machine$integer.max) ||
      any(observed_unit_id != as.integer(observed_unit_id)) ||
      any(observed_trait_id != as.integer(observed_trait_id)) ||
      any(observed_unit_id < 1L | observed_unit_id > n_unit) ||
      any(observed_trait_id < 1L | observed_trait_id > n_trait)) {
    .exact_pair_abort("Observed cell IDs must be matching, valid one-based integer vectors.",
                      "Use equal-length row and column indices within the mean matrix.")
  }
  cell_key <- (as.double(observed_unit_id) - 1) * n_trait +
    as.integer(observed_trait_id)
  if (anyDuplicated(cell_key)) {
    .exact_pair_abort("Observed cells must be unique unit-trait pairs.",
                      "Remove repeated unit-trait coordinates.")
  }

  factors <- vector("list", length(tiers))
  names(factors) <- names(tiers)
  for (tier_name in names(tiers)) {
    tier <- tiers[[tier_name]]
    if (!is.list(tier) || !all(c("kernel", "Lambda", "psi") %in% names(tier))) {
      .exact_pair_abort("Each tier must provide `kernel`, `Lambda`, and `psi`.",
                        "Supply all three named fields in each tier list.")
    }
    K <- tier$kernel
    Lambda <- tier$Lambda
    psi <- tier$psi
    if (!is.matrix(K) || !is.numeric(K) ||
        !identical(dim(K), c(n_unit, n_unit)) || any(!is.finite(K)) ||
        max(abs(K - t(K))) > 1e-10) {
      .exact_pair_abort("Every raw kernel must be finite, symmetric, and match `mean`.",
                        "Use a symmetric square matrix with one row per unit.")
    }
    if (!is.matrix(Lambda) || !is.numeric(Lambda) ||
        nrow(Lambda) != n_trait || ncol(Lambda) < 1L ||
        any(!is.finite(Lambda)) ||
        !identical(rownames(Lambda), colnames(mean))) {
      .exact_pair_abort("Each `Lambda` must have one named row per trait and finite loadings.",
                        "Order loading rows like the columns of the mean matrix.")
    }
    if (!is.numeric(psi) || !is.null(dim(psi)) || length(psi) != n_trait || any(!is.finite(psi)) ||
        any(psi < 0)) {
      .exact_pair_abort("Each `psi` must contain one finite nonnegative variance per trait.",
                        "Pass a variance vector in fitted trait order.")
    }
    if (!is.null(names(psi)) && !identical(names(psi), colnames(mean))) {
      .exact_pair_abort("Named `psi` values must follow the trait order in `mean`.",
                        "Reorder the variance vector to match the mean columns.")
    }
    R <- tryCatch(chol((K + t(K)) / 2), error = function(e) NULL)
    if (is.null(R) || any(!is.finite(R))) {
      .exact_pair_abort("Every raw kernel must be positive definite for exact simulation.",
                        "Check the kernel eigenvalues and remove singular or indefinite kernels.")
    }
    factors[[tier_name]] <- list(L = t(R), Lambda = Lambda, psi = psi)
  }

  old_kind <- RNGkind()
  had_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  if (had_seed) old_seed <- get(".Random.seed", envir = .GlobalEnv)
  on.exit({
    do.call(RNGkind, as.list(old_kind))
    if (had_seed) {
      assign(".Random.seed", old_seed, envir = .GlobalEnv)
    } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
      rm(".Random.seed", envir = .GlobalEnv)
    }
  }, add = TRUE)
  set.seed(as.integer(seed))

  response <- mean
  for (tier in factors) {
    shared <- matrix(
      stats::rnorm(n_unit * ncol(tier$Lambda)),
      nrow = n_unit, ncol = ncol(tier$Lambda)
    )
    unique <- matrix(stats::rnorm(n_unit * n_trait), nrow = n_unit)
    response <- response + tier$L %*% shared %*% t(tier$Lambda) +
      sweep(tier$L %*% unique, 2L, sqrt(tier$psi), `*`)
  }

  list(
    response = response,
    observed = response[cbind(as.integer(observed_unit_id),
                              as.integer(observed_trait_id))],
    observed_unit_id = as.integer(observed_unit_id),
    observed_trait_id = as.integer(observed_trait_id),
    seed = as.integer(seed)
  )
}

# Adapt a returned fit to the low-level sampler without changing the public
# simulate() method. The checks bind all sampler inputs to the actual TMB data
# and report stored on the fitted object.
.gllvmTMB_simulate_exact_pair_from_fit <- function(object, seed) {
  if (!inherits(object, "gllvmTMB_multi") || !is.list(object) ||
      !identical(object$estimator, "ML")) {
    .exact_pair_abort("Exact paired-kernel simulation requires an ML `gllvmTMB_multi` fit.")
  }
  .exact_pair_check_seed(seed)
  data <- object$tmb_data
  if (!is.list(data) || !isTRUE(data$use_exact_pair_marginal == 1L) ||
      !.exact_pair_integer(data$n_kernel_tiers, 1L) || data$n_kernel_tiers != 2L ||
      !is.numeric(data$exact_sigma_eps) || !isTRUE(data$exact_sigma_eps == 0) ||
      !isTRUE(data$exact_has_known_V == 0L)) {
    .exact_pair_abort("The fitted object is outside the exact-zero two-kernel simulation route.")
  }
  if (!.exact_pair_integer(data$n_kernel_levels, 1L) ||
      !.exact_pair_integer(data$n_traits, 1L)) {
    .exact_pair_abort("The fit must retain positive integer kernel-level and trait counts.")
  }
  kernel_levels <- object$kernel_levels
  kernel_names <- if (is.data.frame(kernel_levels)) {
    as.character(kernel_levels$name)
  } else {
    character(0)
  }
  if (length(kernel_names) != 2L || anyNA(kernel_names) ||
      any(!nzchar(kernel_names)) || anyDuplicated(kernel_names) ||
      !is.numeric(kernel_levels$index) || !identical(as.numeric(kernel_levels$index), c(1, 2))) {
    .exact_pair_abort("The fit must identify exactly two ordered named kernel tiers.")
  }
  matrices <- object$kernel_matrices
  if (!is.list(matrices) || is.null(names(matrices)) ||
      !identical(names(matrices), kernel_names)) {
    .exact_pair_abort("The fit's named kernel matrices do not match its ordered kernel tiers.")
  }
  n_unit <- as.integer(data$n_kernel_levels)
  n_trait <- as.integer(data$n_traits)
  raw_kernels <- data$K_kernel_raw
  if (!is.array(raw_kernels) || !is.numeric(raw_kernels) || length(dim(raw_kernels)) != 3L ||
      !identical(as.integer(dim(raw_kernels)), c(2L, n_unit, n_unit)) ||
      length(matrices) != 2L) {
    .exact_pair_abort("The fit's raw TMB kernel array has invalid dimensions.")
  }
  for (r in seq_len(2L)) {
    K <- raw_kernels[r, , , drop = TRUE]
    source_K <- matrices[[r]]
    if (!is.matrix(source_K) || !is.numeric(source_K) ||
        !identical(dim(source_K), c(n_unit, n_unit)) ||
        is.null(rownames(source_K)) || is.null(colnames(source_K)) ||
        anyNA(rownames(source_K)) || any(!nzchar(rownames(source_K))) ||
        anyDuplicated(rownames(source_K)) ||
        !identical(rownames(source_K), colnames(source_K)) ||
        !identical(rownames(source_K), rownames(matrices[[1L]])) ||
        !identical(colnames(source_K), colnames(matrices[[1L]])) ||
        any(!is.finite(source_K)) || any(!is.finite(K)) ||
        max(abs(unname(source_K) - unname(K))) >
          1e-12 * max(1, max(abs(K)))) {
      .exact_pair_abort("The stored named kernel differs from the raw matrix passed to TMB.")
    }
  }
  trait_names <- if (is.data.frame(object$data) && is.character(object$trait_col) &&
                     length(object$trait_col) == 1L && !is.na(object$trait_col) &&
                     object$trait_col %in% names(object$data)) {
    levels(object$data[[object$trait_col]])
  } else {
    NULL
  }
  if (!is.character(trait_names) || length(trait_names) != n_trait ||
      anyNA(trait_names) || any(!nzchar(trait_names)) ||
      anyDuplicated(trait_names)) {
    .exact_pair_abort("The fit does not retain a unique ordered trait factor.")
  }
  unit_col <- object$species_col
  if (!is.character(unit_col) || length(unit_col) != 1L ||
      is.na(unit_col) || !nzchar(unit_col) ||
      !unit_col %in% names(object$data)) {
    .exact_pair_abort("The fit does not retain the named-kernel unit column.")
  }
  unit_factor <- object$data[[unit_col]]
  unit_names <- rownames(matrices[[1L]])
  if (!is.factor(unit_factor) || is.null(unit_names) ||
      !identical(levels(unit_factor), unit_names) ||
      nrow(object$data) != length(data$y)) {
    .exact_pair_abort("Kernel unit labels do not match the fitted data rows.")
  }
  report <- object$report
  eta <- if (is.list(report)) report$eta else NULL
  Lambda <- if (is.list(report)) report$Lambda_kernel else NULL
  if (!is.numeric(eta) || any(!is.finite(eta)) ||
      !is.array(Lambda) || !is.numeric(Lambda) || length(dim(Lambda)) != 3L ||
      dim(Lambda)[[1L]] != n_trait || dim(Lambda)[[2L]] < 1L || dim(Lambda)[[3L]] != 2L ||
      any(!is.finite(Lambda))) {
    .exact_pair_abort("The fit's reported eta or named-kernel loadings are unavailable.")
  }
  reported_traits <- dimnames(Lambda)[[1L]]
  if (!is.null(reported_traits) && !identical(reported_traits, trait_names)) {
    .exact_pair_abort("The reported loading trait order differs from the fitted trait order.")
  }
  reported_kernels <- dimnames(Lambda)[[3L]]
  if (!is.null(reported_kernels) &&
      !identical(reported_kernels, kernel_names)) {
    .exact_pair_abort("The reported loading tier order differs from the fitted kernel order.")
  }
  par <- if (is.list(object$opt)) object$opt$par else NULL
  expected_psi_names <- paste0("psi_kernel_variance", seq_len(2L * n_trait))
  labels <- names(par)
  psi_index <- which(labels == "psi_kernel_variance")
  if (is.numeric(par) && !anyDuplicated(labels) && all(expected_psi_names %in% labels)) {
    psi_values <- unname(par[expected_psi_names])
  } else if (is.numeric(par) && length(psi_index) == length(expected_psi_names) &&
             is.list(object$tmb_obj) && identical(labels, names(object$tmb_obj$par))) {
    psi_values <- unname(par[psi_index])
    extracted <- unlist(lapply(kernel_names, function(kernel) {
      values <- extract_Sigma(object, level = kernel, part = "unique")$s
      if (!identical(names(values), trait_names)) {
        .exact_pair_abort("The extracted Psi trait order differs from the fitted trait order.")
      }
      unname(values)
    }), use.names = FALSE)
    if (!isTRUE(all.equal(psi_values, extracted, tolerance = 1e-12))) {
      .exact_pair_abort("The fitted direct-Psi block differs from the named variance extractor.")
    }
  } else {
    .exact_pair_abort("The fit does not retain the complete named direct-Psi parameter block.")
  }
  if (any(!is.finite(psi_values)) || any(psi_values < 0)) {
    .exact_pair_abort("The fitted direct-Psi variances must be finite and nonnegative.")
  }
  X <- data$X_fix
  fitted_trait <- match(as.character(object$data[[object$trait_col]]), trait_names)
  intercept_only <- is.matrix(X) && (is.numeric(X) || is.logical(X)) && nrow(X) == length(data$y) && all(is.finite(X)) &&
    (ncol(X) == 1L && all(X == 1) ||
       ncol(X) == n_trait && length(fitted_trait) == nrow(X) &&
       !anyNA(fitted_trait) && all(X == outer(fitted_trait, seq_len(n_trait), `==`)))
  if (!is.list(object$likelihood_weights) && !is.null(object$likelihood_weights) ||
      isTRUE(object$likelihood_weights$active) || !intercept_only ||
      length(data$family_id_vec) != length(data$y) ||
      length(data$link_id_vec) != length(data$y) ||
      anyNA(data$family_id_vec) || anyNA(data$link_id_vec) ||
      any(data$family_id_vec != 0L) || any(data$link_id_vec != 0L)) {
    .exact_pair_abort("The fit is not the intercept-only Gaussian identity model.")
  }
  indices <- list(data$exact_unit_id, data$exact_trait_id, data$exact_eta_index)
  valid_index <- function(x) {
    is.numeric(x) && is.null(dim(x)) && all(is.finite(x)) &&
      all(x >= 0 & x < .Machine$integer.max) && all(x == trunc(x))
  }
  if (!all(vapply(indices, valid_index, logical(1))) ||
      !is.numeric(data$y) || !is.numeric(data$exact_y) ||
      any(!is.finite(data$exact_y)) || length(data$is_y_observed) != length(data$y)) {
    .exact_pair_abort("The TMB exact-cell map does not cover all observed responses or match their eta rows.")
  }
  unit_id <- as.integer(data$exact_unit_id) + 1L
  trait_id <- as.integer(data$exact_trait_id) + 1L
  eta_rows <- as.integer(data$exact_eta_index) + 1L
  n_observed <- length(unit_id)
  if (n_observed < 1L || length(trait_id) != n_observed ||
      length(eta_rows) != n_observed || anyNA(unit_id) || anyNA(trait_id) ||
      anyNA(eta_rows) || anyDuplicated(eta_rows) ||
      any(eta_rows < 1L | eta_rows > length(data$y)) ||
      anyNA(data$is_y_observed) ||
      sum(data$is_y_observed != 0L) != n_observed ||
      length(data$exact_y) != n_observed ||
      !identical(as.integer(data$is_y_observed[eta_rows]), rep(1L, n_observed)) ||
      !isTRUE(all.equal(as.numeric(data$exact_y),
                        as.numeric(data$y[eta_rows]), tolerance = 0)) ||
      any(eta_rows > length(eta))) {
    .exact_pair_abort("The TMB exact-cell map does not cover all observed responses or match their eta rows.")
  }
  mapped_unit_id <- match(as.character(unit_factor[eta_rows]), unit_names)
  mapped_trait_id <- match(
    as.character(object$data[[object$trait_col]][eta_rows]), trait_names
  )
  if (anyNA(mapped_unit_id) || anyNA(mapped_trait_id) ||
      !identical(as.integer(mapped_unit_id), unit_id) ||
      !identical(as.integer(mapped_trait_id), trait_id)) {
    .exact_pair_abort("TMB exact-cell IDs do not match the fitted data coordinates.")
  }
  long_unit_id <- match(as.character(unit_factor), unit_names)
  long_trait_id <- match(
    as.character(object$data[[object$trait_col]]), trait_names
  )
  if (length(long_unit_id) != nrow(object$data) ||
      length(long_trait_id) != nrow(object$data) ||
      anyNA(long_unit_id) || anyNA(long_trait_id)) {
    .exact_pair_abort("Fitted data rows cannot be mapped to the named-kernel simulation.")
  }
  mean <- matrix(
    0.0, nrow = n_unit, ncol = n_trait,
    dimnames = list(as.character(seq_len(n_unit)), trait_names)
  )
  mean[cbind(unit_id, trait_id)] <- eta[eta_rows]
  tiers <- lapply(seq_len(2L), function(r) {
    L <- matrix(Lambda[, , r, drop = FALSE], nrow = n_trait)
    dimnames(L) <- list(trait_names, NULL)
    list(
      kernel = matrix(raw_kernels[r, , , drop = FALSE], nrow = n_unit),
      Lambda = L,
      psi = psi_values[((r - 1L) * n_trait + 1L):(r * n_trait)]
    )
  })
  names(tiers) <- kernel_names
  out <- .gllvmTMB_simulate_exact_pair_gaussian(
    tiers = tiers,
    mean = mean,
    observed_unit_id = unit_id,
    observed_trait_id = trait_id,
    seed = seed
  )
  out$long_response <- unname(
    out$response[cbind(long_unit_id, long_trait_id)]
  )
  out$long_response[-eta_rows] <- NA_real_
  out
}

.gllvmTMB_simulate_exact_pair_nsim_from_fit <- function(
  object,
  nsim = 1L,
  seed = NULL
) {
  if (!.exact_pair_integer(nsim, 1L)) {
    .exact_pair_abort("`nsim` must be a single positive integer.", "Pass a replicate count such as 10L.")
  }
  if (!is.null(seed)) .exact_pair_check_seed(seed)
  if (!inherits(object, "gllvmTMB_multi") || !is.list(object) || !is.data.frame(object$data)) {
    .exact_pair_abort("Exact paired-kernel simulation requires an ML `gllvmTMB_multi` fit.")
  }
  nsim <- as.integer(nsim)

  ## Match simulate.gllvmTMB_multi(): a supplied seed defines a reproducible
  ## run while preserving the caller's RNG state. Each response replicate gets
  ## its own seed because the single-draw adapter deliberately restores RNG.
  .gllvmTMB_local_seed(seed)
  draw_seeds <- sample.int(.Machine$integer.max, nsim, replace = TRUE)
  out <- vapply(draw_seeds, function(draw_seed) {
    .gllvmTMB_simulate_exact_pair_from_fit(object, seed = draw_seed)$long_response
  }, numeric(nrow(object$data)))
  if (nsim == 1L || nrow(object$data) == 1L) {
    out <- matrix(out, nrow = nrow(object$data), ncol = nsim)
  }
  dimnames(out) <- list(rownames(object$data), paste0("sim_", seq_len(nsim)))
  out
}
