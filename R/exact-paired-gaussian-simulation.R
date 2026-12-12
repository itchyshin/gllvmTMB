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
    stop("`tiers` must be a named list containing exactly two kernel tiers.",
         call. = FALSE)
  }
  if (!is.matrix(mean) || !is.numeric(mean) || any(!is.finite(mean))) {
    stop("`mean` must be a finite numeric unit-by-trait matrix.",
         call. = FALSE)
  }
  n_unit <- nrow(mean)
  n_trait <- ncol(mean)
  if (n_unit < 1L || n_trait < 1L || is.null(rownames(mean)) ||
      is.null(colnames(mean)) || anyDuplicated(rownames(mean)) ||
      anyDuplicated(colnames(mean))) {
    stop("`mean` must have nonempty, unique unit and trait names.",
         call. = FALSE)
  }
  if (!is.numeric(seed) || length(seed) != 1L || !is.finite(seed) ||
      seed < -.Machine$integer.max || seed > .Machine$integer.max ||
      seed != as.integer(seed)) {
    stop("`seed` must be one finite integer.", call. = FALSE)
  }
  if (!is.numeric(observed_unit_id) || !is.numeric(observed_trait_id) ||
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
    stop("Observed cell IDs must be matching, valid one-based integer vectors.",
         call. = FALSE)
  }
  cell_key <- (as.integer(observed_unit_id) - 1L) * n_trait +
    as.integer(observed_trait_id)
  if (anyDuplicated(cell_key)) {
    stop("Observed cells must be unique unit-trait pairs.", call. = FALSE)
  }

  factors <- vector("list", length(tiers))
  names(factors) <- names(tiers)
  for (tier_name in names(tiers)) {
    tier <- tiers[[tier_name]]
    if (!is.list(tier) || !all(c("kernel", "Lambda", "psi") %in% names(tier))) {
      stop("Each tier must provide `kernel`, `Lambda`, and `psi`.",
           call. = FALSE)
    }
    K <- tier$kernel
    Lambda <- tier$Lambda
    psi <- tier$psi
    if (!is.matrix(K) || !is.numeric(K) ||
        !identical(dim(K), c(n_unit, n_unit)) || any(!is.finite(K)) ||
        max(abs(K - t(K))) > 1e-10) {
      stop("Every raw kernel must be finite, symmetric, and match `mean`.",
           call. = FALSE)
    }
    if (!is.matrix(Lambda) || !is.numeric(Lambda) ||
        nrow(Lambda) != n_trait || ncol(Lambda) < 1L ||
        any(!is.finite(Lambda)) ||
        !identical(rownames(Lambda), colnames(mean))) {
      stop("Each `Lambda` must have one named row per trait and finite loadings.",
           call. = FALSE)
    }
    if (!is.numeric(psi) || length(psi) != n_trait || any(!is.finite(psi)) ||
        any(psi < 0)) {
      stop("Each `psi` must contain one finite nonnegative variance per trait.",
           call. = FALSE)
    }
    if (!is.null(names(psi)) && !identical(names(psi), colnames(mean))) {
      stop("Named `psi` values must follow the trait order in `mean`.",
           call. = FALSE)
    }
    R <- tryCatch(chol((K + t(K)) / 2), error = function(e) NULL)
    if (is.null(R)) {
      stop("Every raw kernel must be positive definite for exact simulation.",
           call. = FALSE)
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
  if (!inherits(object, "gllvmTMB_multi") ||
      !identical(object$estimator, "ML")) {
    stop("Exact paired-kernel simulation requires an ML `gllvmTMB_multi` fit.",
         call. = FALSE)
  }
  data <- object$tmb_data
  if (!is.list(data) || !identical(as.integer(data$use_exact_pair_marginal), 1L) ||
      !identical(as.integer(data$n_kernel_tiers), 2L) ||
      !identical(as.numeric(data$exact_sigma_eps), 0) ||
      !identical(as.integer(data$exact_has_known_V), 0L)) {
    stop("The fitted object is outside the exact-zero two-kernel simulation route.",
         call. = FALSE)
  }
  kernel_levels <- object$kernel_levels
  kernel_names <- if (is.data.frame(kernel_levels)) {
    as.character(kernel_levels$name)
  } else {
    character(0)
  }
  if (length(kernel_names) != 2L || anyNA(kernel_names) ||
      any(!nzchar(kernel_names)) || anyDuplicated(kernel_names) ||
      !identical(as.integer(kernel_levels$index), 1:2)) {
    stop("The fit must identify exactly two ordered named kernel tiers.",
         call. = FALSE)
  }
  matrices <- object$kernel_matrices
  if (!is.list(matrices) || is.null(names(matrices)) ||
      !identical(names(matrices), kernel_names)) {
    stop("The fit's named kernel matrices do not match its ordered kernel tiers.",
         call. = FALSE)
  }
  n_unit <- as.integer(data$n_kernel_levels)
  n_trait <- as.integer(data$n_traits)
  raw_kernels <- data$K_kernel_raw
  if (!is.array(raw_kernels) || length(dim(raw_kernels)) != 3L ||
      !identical(as.integer(dim(raw_kernels)), c(2L, n_unit, n_unit)) ||
      length(matrices) != 2L) {
    stop("The fit's raw TMB kernel array has invalid dimensions.", call. = FALSE)
  }
  for (r in seq_len(2L)) {
    K <- raw_kernels[r, , , drop = TRUE]
    source_K <- matrices[[r]]
    if (!is.matrix(source_K) || !identical(dim(source_K), c(n_unit, n_unit)) ||
        is.null(rownames(source_K)) || is.null(colnames(source_K)) ||
        !identical(rownames(source_K), rownames(matrices[[1L]])) ||
        !identical(colnames(source_K), colnames(matrices[[1L]])) ||
        any(!is.finite(source_K)) || any(!is.finite(K)) ||
        max(abs(unname(source_K) - unname(K))) >
          1e-12 * max(1, max(abs(K)))) {
      stop("The stored named kernel differs from the raw matrix passed to TMB.",
           call. = FALSE)
    }
  }
  trait_names <- if (!is.null(object$trait_col) &&
                     object$trait_col %in% names(object$data)) {
    levels(object$data[[object$trait_col]])
  } else {
    NULL
  }
  if (!is.character(trait_names) || length(trait_names) != n_trait ||
      anyNA(trait_names) || any(!nzchar(trait_names)) ||
      anyDuplicated(trait_names)) {
    stop("The fit does not retain a unique ordered trait factor.",
         call. = FALSE)
  }
  unit_col <- object$species_col
  if (!is.character(unit_col) || length(unit_col) != 1L ||
      is.na(unit_col) || !nzchar(unit_col) ||
      !unit_col %in% names(object$data)) {
    stop("The fit does not retain the named-kernel unit column.",
         call. = FALSE)
  }
  unit_factor <- object$data[[unit_col]]
  unit_names <- rownames(matrices[[1L]])
  if (!is.factor(unit_factor) || is.null(unit_names) ||
      !identical(levels(unit_factor), unit_names) ||
      nrow(object$data) != length(data$y)) {
    stop("Kernel unit labels do not match the fitted data rows.",
         call. = FALSE)
  }
  report <- object$report
  eta <- report$eta
  Lambda <- report$Lambda_kernel
  if (!is.numeric(eta) || any(!is.finite(eta)) ||
      !is.array(Lambda) || length(dim(Lambda)) != 3L ||
      dim(Lambda)[[1L]] != n_trait || dim(Lambda)[[3L]] != 2L ||
      any(!is.finite(Lambda))) {
    stop("The fit's reported eta or named-kernel loadings are unavailable.",
         call. = FALSE)
  }
  reported_traits <- dimnames(Lambda)[[1L]]
  if (!is.null(reported_traits) && !identical(reported_traits, trait_names)) {
    stop("The reported loading trait order differs from the fitted trait order.",
         call. = FALSE)
  }
  reported_kernels <- dimnames(Lambda)[[3L]]
  if (!is.null(reported_kernels) &&
      !identical(reported_kernels, kernel_names)) {
    stop("The reported loading tier order differs from the fitted kernel order.",
         call. = FALSE)
  }
  par <- object$opt$par
  expected_psi_names <- paste0("psi_kernel_variance", seq_len(2L * n_trait))
  labels <- names(par)
  psi_index <- which(labels == "psi_kernel_variance")
  if (is.numeric(par) && !anyDuplicated(labels) && all(expected_psi_names %in% labels)) {
    psi_values <- unname(par[expected_psi_names])
  } else if (is.numeric(par) && length(psi_index) == length(expected_psi_names) &&
             identical(labels, names(object$tmb_obj$par))) {
    psi_values <- unname(par[psi_index])
    extracted <- unlist(lapply(kernel_names, function(kernel) {
      values <- extract_Sigma(object, level = kernel, part = "unique")$s
      if (!identical(names(values), trait_names)) {
        stop("The extracted Psi trait order differs from the fitted trait order.", call. = FALSE)
      }
      unname(values)
    }), use.names = FALSE)
    if (!isTRUE(all.equal(psi_values, extracted, tolerance = 1e-12))) {
      stop("The fitted direct-Psi block differs from the named variance extractor.", call. = FALSE)
    }
  } else {
    stop("The fit does not retain the complete named direct-Psi parameter block.",
         call. = FALSE)
  }
  if (any(!is.finite(psi_values)) || any(psi_values < 0)) {
    stop("The fitted direct-Psi variances must be finite and nonnegative.",
         call. = FALSE)
  }
  X <- data$X_fix
  fitted_trait <- match(as.character(object$data[[object$trait_col]]), trait_names)
  intercept_only <- is.matrix(X) && nrow(X) == length(data$y) && all(is.finite(X)) &&
    (ncol(X) == 1L && all(X == 1) ||
       ncol(X) == n_trait && length(fitted_trait) == nrow(X) &&
       !anyNA(fitted_trait) && all(X == outer(fitted_trait, seq_len(n_trait), `==`)))
  if (isTRUE(object$likelihood_weights$active) || !intercept_only ||
      length(data$family_id_vec) != length(data$y) ||
      length(data$link_id_vec) != length(data$y) ||
      any(data$family_id_vec != 0L) || any(data$link_id_vec != 0L)) {
    stop("The fit is not the intercept-only Gaussian identity model.",
         call. = FALSE)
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
    stop("The TMB exact-cell map does not cover all observed responses or match their eta rows.",
         call. = FALSE)
  }
  mapped_unit_id <- match(as.character(unit_factor[eta_rows]), unit_names)
  mapped_trait_id <- match(
    as.character(object$data[[object$trait_col]][eta_rows]), trait_names
  )
  if (anyNA(mapped_unit_id) || anyNA(mapped_trait_id) ||
      !identical(as.integer(mapped_unit_id), unit_id) ||
      !identical(as.integer(mapped_trait_id), trait_id)) {
    stop("TMB exact-cell IDs do not match the fitted data coordinates.",
         call. = FALSE)
  }
  long_unit_id <- match(as.character(unit_factor), unit_names)
  long_trait_id <- match(
    as.character(object$data[[object$trait_col]]), trait_names
  )
  if (length(long_unit_id) != nrow(object$data) ||
      length(long_trait_id) != nrow(object$data) ||
      anyNA(long_unit_id) || anyNA(long_trait_id)) {
    stop("Fitted data rows cannot be mapped to the named-kernel simulation.",
         call. = FALSE)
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
      kernel = raw_kernels[r, , , drop = TRUE],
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
  nsim_value <- suppressWarnings(as.numeric(nsim))
  if (length(nsim) != 1L || length(nsim_value) != 1L ||
      is.na(nsim_value) || !is.finite(nsim_value) ||
      nsim_value < 1L || nsim_value != floor(nsim_value) ||
      nsim_value > .Machine$integer.max) {
    stop("`nsim` must be a single positive integer.", call. = FALSE)
  }
  nsim <- as.integer(nsim_value)

  ## Match simulate.gllvmTMB_multi(): a supplied seed defines a reproducible
  ## run while preserving the caller's RNG state. Each response replicate gets
  ## its own seed because the single-draw adapter deliberately restores RNG.
  .gllvmTMB_local_seed(seed)
  draw_seeds <- sample.int(.Machine$integer.max, nsim, replace = TRUE)
  out <- vapply(draw_seeds, function(draw_seed) {
    .gllvmTMB_simulate_exact_pair_from_fit(object, seed = draw_seed)$long_response
  }, numeric(nrow(object$data)))
  if (nsim == 1L) {
    out <- matrix(out, nrow = nrow(object$data), ncol = 1L)
  }
  dimnames(out) <- list(rownames(object$data), paste0("sim_", seq_len(nsim)))
  out
}
