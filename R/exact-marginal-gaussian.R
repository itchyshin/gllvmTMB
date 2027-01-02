# Validate the record index used by the paired-kernel marginal likelihood.
.gllvmTMB_check_unique_marginal_cells <- function(unit_id, trait_id) {
  if (length(unit_id) != length(trait_id)) {
    stop("unit_id and trait_id must have equal length.", call. = FALSE)
  }
  valid_id <- function(x) {
    is.null(dim(x)) && (is.factor(x) || is.character(x) ||
      (is.numeric(x) && typeof(x) %in% c("integer", "double"))) &&
      !anyNA(x) && (!is.numeric(x) || all(is.finite(x))) &&
      (!is.factor(x) || !anyNA(as.character(x)))
  }
  if (!valid_id(unit_id) || !valid_id(trait_id)) {
    cli::cli_abort(c(
      "{.arg unit_id} and {.arg trait_id} must be aligned vectors without missing (NA) or non-finite IDs.",
      ">" = "Supply finite numeric, character or factor IDs for each observation."
    ))
  }

  # Names on index vectors are not row names. Keep the two columns separate
  # so that delimiters in user-provided labels cannot create false duplicates.
  cells <- data.frame(unit_id = unname(unit_id), trait_id = unname(trait_id),
                      stringsAsFactors = FALSE, row.names = NULL)
  if (anyDuplicated(cells)) {
    condition <- structure(
      list(
        message = "The exact marginal Gaussian route requires at most one observation per unit-trait cell.",
        call = NULL
      ),
      class = c("gllvmTMB_exact_gaussian_duplicate_cell", "error", "condition")
    )
    stop(condition)
  }

  invisible(NULL)
}

.gllvmTMB_exact_whole <- function(x, lower, upper = .Machine$integer.max) {
  is.numeric(x) && typeof(x) %in% c("integer", "double") && is.null(dim(x)) &&
    all(is.finite(x)) && all(x >= lower) && all(x <= upper) && all(x == trunc(x))
}

# Prepare a block-Woodbury representation for the exact two-kernel Gaussian
# route. This is deliberately an optional acceleration: unsupported kernel
# geometry and declared known covariance stay on the dense exact likelihood.
.gllvmTMB_exact_pair_woodbury_data <- function(
    kernel_matrices, unit_id, trait_id, n_traits, known_V = NULL,
    loading_ranks = rep(1L, length(kernel_matrices))) {
  # Construct a safe, nonempty placeholder even when an input has no usable
  # dimensions. Preserve the expected placeholder dimensions for valid calls.
  kernel_list <- is.list(kernel_matrices) && !is.data.frame(kernel_matrices)
  n_tier <- if (kernel_list) length(kernel_matrices) else 0L
  n_obs <- length(unit_id)
  valid_traits <- length(n_traits) == 1L && .gllvmTMB_exact_whole(n_traits, 1L)
  nt <- if (valid_traits) as.integer(n_traits) else 1L
  first <- if (n_tier) kernel_matrices[[1L]] else NULL
  matrix_like <- function(x) is.matrix(x) || inherits(x, "Matrix")
  n_unit <- if (matrix_like(first) && nrow(first) > 0L) nrow(first) else 1L
  # Unobserved traits cannot use the accelerator. Avoid allocating a huge
  # placeholder for an impossible count or a malformed oversized design.
  if (nt > max(1L, n_obs) && nt > 100000L) nt <- 1L
  if (as.double(max(1L, n_tier)) * nt * n_unit > .Machine$integer.max) {
    n_unit <- 1L
    nt <- 1L
  }
  disabled <- list(
    enabled = 0L,
    eigenmode = 0L,
    rotated_kernel_factor = array(
      0.0, dim = c(max(1L, n_tier), nt, 1L, n_unit)
    ),
    trait_count = rep(0L, nt),
    trait_rows = matrix(0L, nrow = nt, ncol = 1L),
    trait_eigenvalues = matrix(1.0, nrow = nt, ncol = 1L),
    trait_eigenvectors = array(0.0, dim = c(nt, 1L, 1L)),
    base_tier = 0L,
    identity_tier = if (n_tier > 1L) 1L else 0L
  )
  if (!valid_traits || nt != n_traits || n_tier != 2L || n_obs < 1L ||
      n_obs > .Machine$integer.max || length(trait_id) != n_obs ||
      n_traits > n_obs || !is.null(known_V) ||
      length(loading_ranks) != n_tier ||
      !.gllvmTMB_exact_whole(loading_ranks, 1L, n_traits) ||
      !.gllvmTMB_exact_whole(unit_id, 0L, n_unit - 1L) ||
      !.gllvmTMB_exact_whole(trait_id, 0L, n_traits - 1L)) {
    return(disabled)
  }
  n_traits <- nt
  # Check the factor budget in double precision before any expensive work.
  n_factor <- as.double(n_unit) * sum(as.double(loading_ranks))
  if (n_factor > n_obs || 2 * as.double(n_unit)^2 > .Machine$integer.max) {
    return(disabled)
  }
  # A duplicate record is never a valid Woodbury mask. The public record
  # validator retains its dedicated duplicate-cell condition; this optional
  # accelerator only signals that the dense path must be used.
  if (anyDuplicated(data.frame(unit_id = unname(unit_id),
                               trait_id = unname(trait_id), row.names = NULL))) {
    return(disabled)
  }

  # Validate every kernel before indexing any observed block. In particular,
  # chol() alone only inspects one triangle of an ordinary R matrix.
  for (r in seq_len(n_tier)) {
    K <- kernel_matrices[[r]]
    if (!matrix_like(K) || !identical(as.integer(dim(K)), c(n_unit, n_unit))) {
      return(disabled)
    }
    if (!is.matrix(K)) K <- as.matrix(K)
    if (!is.numeric(K) || !typeof(K) %in% c("integer", "double") ||
        any(!is.finite(K)) || any(diag(K) <= 0) ||
        max(abs(K - t(K))) > 1e-10) {
      return(disabled)
    }
    kernel_matrices[[r]] <- K
  }

  trait_rows <- lapply(seq_len(n_traits), function(t) which(trait_id == t - 1L))
  if (any(lengths(trait_rows) == 0L)) return(disabled)
  trait_units <- lapply(trait_rows, function(i) unname(as.integer(unit_id[i])) + 1L)
  max_n <- max(lengths(trait_rows))
  if (2 * as.double(n_traits) * max_n * n_unit > .Machine$integer.max) {
    return(disabled)
  }

  # One kernel must be exactly identity on each trait's observed unit set.
  # A tolerance here would substitute I for a distinct raw user kernel and
  # change the likelihood, so near-identity blocks stay on the dense route.
  is_identity_on_mask <- function(K) {
    all(vapply(seq_len(n_traits), function(t) {
      U <- trait_units[[t]]
      block <- K[U, U, drop = FALSE]
      isTRUE(all(block == diag(length(U))))
    }, logical(1L)))
  }
  identity_tier <- which(vapply(kernel_matrices, is_identity_on_mask, logical(1L)))
  if (!length(identity_tier)) return(disabled)
  identity_tier <- identity_tier[[1L]]
  base_tier <- setdiff(seq_len(n_tier), identity_tier)[[1L]]

  factors <- array(0.0, dim = c(n_tier, n_unit, n_unit))
  for (r in seq_len(n_tier)) {
    K <- kernel_matrices[[r]]
    R <- tryCatch(chol(K), error = function(e) NULL)
    if (is.null(R) || any(!is.finite(R)) || any(diag(R) <= 0)) return(disabled)
    L <- t(R)
    difference <- tcrossprod(L) - K
    if (any(!is.finite(difference)) ||
        max(abs(difference)) > 1e-10 * max(1, max(abs(K)))) {
      return(disabled)
    }
    factors[r, , ] <- L
  }

  eigenvalues <- matrix(1.0, nrow = n_traits, ncol = max_n)
  eigenvectors <- array(0.0, dim = c(n_traits, max_n, max_n))
  for (t in seq_len(n_traits)) {
    U <- trait_units[[t]]
    A <- kernel_matrices[[base_tier]][U, U, drop = FALSE]
    symmetric_A <- (A + t(A)) / 2
    if (any(!is.finite(symmetric_A))) return(disabled)
    ee <- tryCatch(eigen(symmetric_A, symmetric = TRUE),
                   error = function(e) NULL)
    if (is.null(ee) || any(!is.finite(ee$values)) ||
        any(!is.finite(ee$vectors)) || min(ee$values) <= 0) {
      return(disabled)
    }
    n_t <- length(U)
    eigenvalues[t, seq_len(n_t)] <- ee$values
    eigenvectors[t, seq_len(n_t), seq_len(n_t)] <- ee$vectors
  }

  # Rotate each fixed kernel factor once in R. The resulting Q_t' L_r[U_t, ]
  # is data, so TMB does not build a large AD expression for Q_t' F at every
  # objective evaluation. Loading coefficients remain parameter-dependent.
  rotated_factors <- array(
    0.0, dim = c(n_tier, n_traits, max_n, n_unit)
  )
  for (r in seq_len(n_tier)) {
    for (t in seq_len(n_traits)) {
      n_t <- length(trait_units[[t]])
      Q <- eigenvectors[t, seq_len(n_t), seq_len(n_t), drop = FALSE]
      Q <- matrix(Q, nrow = n_t, ncol = n_t)
      L_observed <- matrix(
        factors[r, trait_units[[t]], , drop = FALSE],
        nrow = n_t, ncol = n_unit
      )
      rotated <- crossprod(Q, L_observed)
      if (any(!is.finite(rotated))) return(disabled)
      for (j in seq_len(n_t)) rotated_factors[r, t, j, ] <- rotated[j, ]
    }
  }

  complete_shared_mask <- all(vapply(seq_len(n_traits), function(t) {
    identical(trait_units[[1L]], trait_units[[t]])
  }, logical(1L)))
  disabled$enabled <- 1L
  disabled$eigenmode <- as.integer(complete_shared_mask)
  disabled$rotated_kernel_factor <- rotated_factors
  disabled$trait_count <- as.integer(lengths(trait_rows))
  disabled$trait_rows <- matrix(0L, nrow = n_traits, ncol = max_n)
  for (t in seq_len(n_traits)) {
    rows <- trait_rows[[t]]
    disabled$trait_rows[t, seq_along(rows)] <- as.integer(rows - 1L)
  }
  disabled$trait_eigenvalues <- eigenvalues
  disabled$trait_eigenvectors <- eigenvectors
  disabled$base_tier <- as.integer(base_tier - 1L)
  disabled$identity_tier <- as.integer(identity_tier - 1L)
  disabled
}

.gllvmTMB_exact_check_objective <- function(obj, label) {
  if (!is.list(obj) || !is.function(obj[["fn"]]) || !is.function(obj[["gr"]]) ||
      (!is.null(obj[["env"]]) && !is.environment(obj[["env"]]) &&
       !is.list(obj[["env"]]))) {
    cli::cli_abort(c(
      "The exact paired-kernel {label} backend must provide callable fn and gr and a valid env.",
      ">" = "Rebuild the objective with a function, gradient and compatible backend state."
    ), call = rlang::caller_env())
  }
  invisible(NULL)
}

# Route objective and curvature evaluations through the regular Woodbury
# tape, constructing the exact dense tape lazily near a joint-zero Psi
# boundary. The wider near-boundary band keeps finite-difference Hessians and
# profile evaluations on one numerically stable likelihood route.
.gllvmTMB_route_exact_pair_objective <- function(
    fast_obj, make_dense_obj, n_traits, n_tiers,
    boundary_safe = FALSE) {
  .gllvmTMB_exact_check_objective(fast_obj, "fast_obj")
  if (!is.function(make_dense_obj)) {
    cli::cli_abort(c(
      "{.arg make_dense_obj} must be a function that constructs the dense backend.",
      ">" = "Pass a zero-argument objective factory, not an already evaluated objective."
    ))
  }
  if (length(n_traits) != 1L || !.gllvmTMB_exact_whole(n_traits, 1L) ||
      length(n_tiers) != 1L || !.gllvmTMB_exact_whole(n_tiers, 1L) ||
      as.double(n_traits) * n_tiers > .Machine$integer.max) {
    cli::cli_abort(c(
      "{.arg n_traits} and {.arg n_tiers} must be single finite positive whole numbers with a valid product.",
      ">" = "Match the trait and tier counts to the paired-kernel Psi parameter layout."
    ))
  }
  if (!is.logical(boundary_safe) || length(boundary_safe) != 1L ||
      !is.null(dim(boundary_safe)) || is.na(boundary_safe)) {
    cli::cli_abort(c(
      "{.arg boundary_safe} must be a single non-missing logical value.",
      ">" = "Use {.code TRUE} or {.code FALSE} for the boundary routing flag."
    ))
  }
  n_traits <- as.integer(n_traits)
  n_tiers <- as.integer(n_tiers)
  router <- new.env(parent = emptyenv())
  router$fast <- fast_obj
  router$dense <- NULL
  router$last_par <- fast_obj[["par"]]
  router$sync_state <- function(backend) {
    for (nm in c("last.par", "last.par.best")) {
      value <- backend[["env"]][[nm]]
      if (!is.null(value)) router$fast$env[[nm]] <- value
    }
    invisible(NULL)
  }
  router$backend <- function(par) {
    if (!is.numeric(par) || !typeof(par) %in% c("integer", "double") ||
        !is.null(dim(par))) {
      cli::cli_abort(c(
        "Exact paired-kernel optimizer parameters, including Psi, must be a numeric vector.",
        ">" = "Supply the named optimizer vector."
      ))
    }
    psi_idx <- grep("^psi_kernel_variance", names(par))
    if (length(psi_idx) != n_traits * n_tiers) {
      stop("Exact paired-kernel Psi parameters are missing from the optimizer vector.",
           call. = FALSE)
    }
    if (!is.null(fast_obj[["par"]]) && length(par) != length(fast_obj[["par"]])) {
      cli::cli_abort(c(
        "The exact paired-kernel optimizer vector has the wrong length for the fast backend.",
        ">" = "Use the complete optimizer vector from the fitted objective."
      ))
    }
    psi <- matrix(par[psi_idx], nrow = n_tiers, ncol = n_traits, byrow = TRUE)
    # Negative finite-difference probes must still be eligible for the dense
    # boundary route. Do not clip or otherwise change optimizer parameters.
    totals <- colSums(psi)
    # A non-finite optimizer probe goes to the backend, which returns NaN.
    if (all(is.finite(par)) && any(!is.finite(totals))) {
      cli::cli_abort(c(
        "Exact paired-kernel Psi sums must be finite.",
        ">" = "Rescale the variance parameters before evaluating the objective."
      ))
    }
    if (!isTRUE(boundary_safe) && isTRUE(any(totals <= 1e-3))) {
      if (is.null(router$dense)) {
        candidate <- make_dense_obj()
        .gllvmTMB_exact_check_objective(candidate, "dense")
        if (!is.null(candidate[["par"]]) && length(candidate[["par"]]) != length(par)) {
          cli::cli_abort(c(
            "The exact paired-kernel dense backend has an incompatible parameter length.",
            ">" = "Build both objectives with the same optimizer parameter layout."
          ))
        }
        router$dense <- candidate
      }
      router$dense
    } else {
      router$fast
    }
  }

  routed <- fast_obj
  routed$fn <- function(par) {
    backend <- router$backend(par)
    value <- backend$fn(par)
    router$sync_state(backend)
    router$last_par <- par
    value
  }
  routed$gr <- function(par) {
    backend <- router$backend(par)
    value <- backend$gr(par)
    router$sync_state(backend)
    router$last_par <- par
    value
  }
  if (is.function(fast_obj[["he"]])) {
    routed$he <- function(par) {
      backend <- router$backend(par)
      if (!is.function(backend[["he"]])) {
        stop("Exact paired-kernel backend does not provide curvature.",
             call. = FALSE)
      }
      value <- backend$he(par)
      router$sync_state(backend)
      router$last_par <- par
      value
    }
  }
  routed$report <- function(par = NULL) {
    p <- par %||% router$last_par
    backend <- router$backend(p)
    if (!is.function(backend[["report"]])) {
      cli::cli_abort(c(
        "The exact paired-kernel backend does not provide a report function.",
        ">" = "Rebuild the objective with reporting enabled."
      ))
    }
    if (!is.null(par)) {
      backend$fn(par)
      router$sync_state(backend)
    }
    backend$report()
  }
  attr(routed, "gllvmTMB_exact_pair_router") <- router
  routed
}

.gllvmTMB_exact_pair_backend <- function(obj, par) {
  router <- attr(obj, "gllvmTMB_exact_pair_router", exact = TRUE)
  if (is.null(router)) return(obj)
  if (!is.environment(router) || !is.function(router$backend) ||
      !is.list(obj) || !is.function(obj[["fn"]])) {
    cli::cli_abort(c(
      "Invalid exact paired-kernel router or backend objective state.",
      ">" = "Reconstruct the routed objective before synchronizing its backend."
    ))
  }
  obj$fn(par)
  obj
}
