# Internal diagnostic for #1739. Compare curvature at the same parameters.
# The final TMB tape treats the adaptation as data. The total gradient from
# .aghq_binary_eval also differentiates the mode, Cholesky root and Jacobian.
# Neither inverse information matrix establishes repeated-sampling coverage.
# A non-ok status retains the two derivatives for diagnosis but withholds
# the covariance of the estimates and all standard errors.
.aghq_rank2_information <- function(fit) {
  problem <- .aghq_rank2_problem(fit)
  par <- fit$opt$par
  obj <- fit$tmb_obj
  tau <- fit$aghq$ridge_tau
  prior <- obj$fixed_effect_priors
  ridge <- problem$ridge
  penalised <- ridge || !is.null(prior)
  centre <- problem$evaluate(par)

  # opt$objective includes the fixed prior, but excludes the loading ridge.
  value <- centre$value
  if (!is.null(prior)) value <- value + prior$penalty(par)
  if (!isTRUE(is.finite(value) && abs(value - fit$opt$objective) < 1e-7) ||
      !isTRUE(abs(value - obj$fn(par)) < 1e-7)) {
    cli::cli_abort(c(
      "The reconstructed rank-two likelihood disagrees with the fitted objective.",
      ">" = "Refit the original data and pass the unmodified fit."
    ))
  }
  if (ridge) value <- value + sum((par[problem$loading] / tau)^2) / 2

  frozen_g <- .gllvmTMB_penalised_gradient(obj, par, tau)
  frozen_H <- if (ridge) .gllvmTMB_loading_ridge_hessian(obj, par, tau) else obj$he(par)
  # Use the attached prior's derivatives, including any Student t curvature.
  # Only the likelihood needs re-adaptation. Add the penalty exactly once.
  g <- centre$gradient
  derivatives <- .aghq_rank2_hessian(problem$evaluate, par, centre$mode)
  H <- derivatives$information
  if (!is.null(prior)) {
    # The frozen derivatives already include both penalties. Subtract
    # the likelihood on that same tape, leaving just their contribution.
    g <- g + (frozen_g - as.numeric(prior$likelihood_gr(par)))
    H <- H + (frozen_H - prior$likelihood_he(par))
  } else if (ridge) {
    j <- problem$loading
    g[j] <- g[j] + par[j] / tau^2
    H[cbind(j, j)] <- H[cbind(j, j)] + 1 / tau^2
  }

  labels <- problem$labels
  names(g) <- names(frozen_g) <- labels
  dimnames(H) <- dimnames(frozen_H) <- list(labels, labels)
  out <- list(
    target = if (penalised) "local_posterior" else "likelihood",
    calibrated = FALSE, objective = value, gradient = g, information = H,
    frozen = list(gradient = frozen_g, information = frozen_H),
    Sigma = tcrossprod(centre$L), vcov = NULL, se = NULL, Sigma_se = NULL
  )

  # The optimiser's per-pass iteration code is not the AGHQ verdict. Check
  # the total score independently, even if the frozen score passed.
  gmax <- max(abs(g))
  if (problem$insufficient_patterns) {
    out$status <- "insufficient_patterns"
    return(out)
  }
  if (!isTRUE(fit$aghq$converged)) {
    out$status <- "fit_not_converged"
    return(out)
  }
  if (!is.finite(value) || !is.finite(gmax) ||
      !isTRUE(gmax < fit$aghq$grad_tol ||
              gmax / max(1, abs(value)) < fit$aghq$grad_tol_rel)) {
    out$status <- "nonstationary"
    return(out)
  }
  check <- .aghq_rank2_inverse(H, derivatives$error)
  out$status <- check$status
  if (is.null(check$vcov)) return(out)
  out$vcov <- check$vcov
  out$se <- sqrt(diag(out$vcov))
  out$Sigma_se <- .aghq_rank2_sigma_se(centre$L, problem$index,
                                      out$vcov[problem$loading, problem$loading])
  out
}

# Map the long data and the free coordinates in the order used by
# .aghq_binary_solve. In particular, do not assume a site-major row order
# or that the number of free b_fix entries equals the number of traits.
.aghq_rank2_problem <- function(fit) {
  if (!inherits(fit, "gllvmTMB_multi") ||
      !.aghq_route(fit) %in% c("template", "bernoulli_rank2") ||
      !isTRUE(fit$d_B == 2L) || !identical(fit$aghq$blocks, "z_B")) {
    cli::cli_abort(c(
      "Rank-two information requires a two-axis AGHQ fit.",
      ">" = "Use latent(0 + trait | site, d = 2, unique = FALSE) with aghq = 4."
    ))
  }
  d <- fit$tmb_data
  n <- d$n_sites
  p <- d$n_traits
  N <- n * p
  cell <- 1L + d$site_id + n * d$trait_id
  constant <- function(x, value) length(x) == N && isTRUE(all(x == value))
  if (!isTRUE(n > 0 && p >= 2 && length(d$y) == N && all(d$y %in% 0:1)) ||
      !constant(d$family_id_vec, 1L) || !constant(d$link_id_vec, 0L) ||
      !constant(d$n_trials, 1) || !constant(d$is_y_observed, 1L) ||
      !constant(d$weights_i, 1) || length(d$offset_vec) != N ||
      any(!is.finite(d$offset_vec)) || length(d$site_id) != N ||
      length(d$trait_id) != N || !all(d$site_id %in% (seq_len(n) - 1L)) ||
      !all(d$trait_id %in% (seq_len(p) - 1L)) || anyDuplicated(cell)) {
    cli::cli_abort(c(
      "This calculation requires complete, equally weighted Bernoulli logit data.",
      ">" = "Use one observed 0 or 1 with weight 1 per site and trait."
    ))
  }

  obj <- fit$tmb_obj
  tape <- obj$env$data
  grid <- list(nodes = tape$aghq_nodes, logw = tape$aghq_logw)
  if (!isTRUE(tape$use_aghq == 1 && tape$aghq_d == 2) ||
      !isTRUE(nrow(grid$nodes) == fit$aghq$k^2) ||
      !.gllvmTMB_aghq_grid_ok(grid, 2L) || length(obj$env$random) ||
      !is.function(obj$he) || !identical(is.null(fit$fixed_effect_priors),
                                         is.null(obj$fixed_effect_priors)) ||
      !is.numeric(fit$aghq$ridge_tau) || !isTRUE(fit$aghq$ridge_tau > 0)) {
    cli::cli_abort(c(
      "The fitted quadrature rule or prior information is unavailable.",
      ">" = "Refit in this R session and use the fit with its original TMB object."
    ))
  }
  b <- fit$tmb_params$b_fix
  map <- fit$tmb_map[["b_fix"]]
  free <- if (is.null(map)) seq_along(b) else which(!is.na(map))
  beta <- seq_along(free)
  loading <- length(free) + seq_len(2L * p - 1L)
  par <- fit$opt$par
  traits <- levels(fit$data[[fit$trait_col]])
  if (!is.matrix(d$X_fix) || !identical(dim(d$X_fix), c(N, length(b))) ||
      any(!is.finite(d$X_fix)) || any(!is.finite(b)) ||
      length(traits) != p || length(fit$X_fix_names) != length(b) ||
      !is.null(fit$lambda_constraint) || !is.null(fit$tmb_map[["theta_rr_B"]]) ||
      (!is.null(map) && (length(map) != length(b) ||
                         !identical(as.integer(map[free]), beta))) ||
      !identical(names(par), c(rep("b_fix", length(beta)),
                               rep("theta_rr_B", length(loading)))) ||
      !identical(names(obj$par), names(par)) || any(!is.finite(par))) {
    cli::cli_abort(c(
      "The design or free coefficient map does not match the two-axis model.",
      ">" = "Use ordinary unconstrained loadings and a fixed design with optional coefficient zeros."
    ))
  }

  # A site design has at most 2^p - 1 independent pattern probabilities.
  # A finite quadrature rule can have positive curvature even when the
  # exact likelihood cannot identify all unpenalised directions. Count
  # distinct designs (not observed outcomes) only if this bound can bind.
  ridge <- .gllvmTMB_loading_ridge_applies(fit$aghq$ridge_tau, names(par))
  degrees <- length(par) - length(obj$fixed_effect_priors$indices)
  if (ridge) degrees <- degrees - length(loading)
  bound <- 2^p - 1
  if (degrees > bound) {
    X <- cbind(d$X_fix[, free, drop = FALSE], d$offset_vec)
    designs <- matrix(X[order(cell), , drop = FALSE], nrow = n)
    bound <- bound * nrow(unique(designs))
  }

  Y <- matrix(0, n, p)
  Y[cell] <- d$y
  # Diagonal entries first, followed by each strict lower column.
  index <- c(1L, p + 2L, seq.int(2L, p), p + which(seq_len(p) > 2L))
  pos <- arrayInd(index, c(p, 2L))
  labels <- c(fit$X_fix_names[free],
              sprintf("Lambda[%s,%d]", traits[pos[, 1]], pos[, 2]))
  evaluate <- function(x, mode = NULL) {
    b[free] <- x[beta]
    base <- matrix(0, n, p)
    base[cell] <- as.numeric(d$X_fix %*% b) + d$offset_vec
    L <- matrix(0, p, 2L, dimnames = list(traits, NULL))
    L[index] <- x[loading]
    a <- tryCatch(.aghq_binary_eval(Y, base, L, grid, mode), error = function(e) {
      cli::cli_abort(c(
        "The latent modes could not be evaluated at the requested coefficients.",
        ">" = "Check the loading magnitudes and refit with a lower rank or a loading penalty."
      ), parent = e)
    })
    db <- as.numeric(crossprod(d$X_fix, a$base[cell]))
    list(value = a$value, gradient = c(db[free], a$L[index]), L = L, mode = a$mode)
  }
  list(evaluate = evaluate, labels = labels, loading = loading, index = index,
       ridge = ridge, insufficient_patterns = degrees > bound)
}

# Central differences of the analytic total gradient at two step sizes.
# Always start from the centre modes so column order cannot affect the solve.
.aghq_rank2_hessian <- function(evaluate, par, mode) {
  difference <- function(step) {
    vapply(seq_along(par), function(j) {
      delta <- numeric(length(par))
      delta[j] <- step[j]
      (evaluate(par + delta, mode)$gradient -
         evaluate(par - delta, mode)$gradient) / (2 * step[j])
    }, numeric(length(par)))
  }
  h <- .Machine$double.eps^(1/5) * pmax(1, abs(par))
  coarse <- difference(h)
  fine <- difference(h / 2)
  correction <- (fine - coarse) / 3
  H <- fine + correction
  list(information = (H + t(H)) / 2,
       error = abs(correction) + abs(H - t(H)) / 2)
}

# Scale to unit diagonal before testing conditioning. Refuse a weak direction
# that could be erased by the estimated differencing or symmetry error.
.aghq_rank2_inverse <- function(H, error) {
  if (any(!is.finite(H)) || any(!is.finite(error))) {
    return(list(status = "nonfinite_information"))
  }
  if (any(diag(H) <= 0)) return(list(status = "nonpositive_information"))
  scale <- sqrt(diag(H))
  units <- tcrossprod(scale)
  A <- H / units
  if (any(!is.finite(A))) return(list(status = "unstable_information"))
  ev <- eigen(A, symmetric = TRUE, only.values = TRUE)$values
  if (min(ev) <= 0) return(list(status = "nonpositive_information"))
  if (min(ev) <= max(ev) * sqrt(.Machine$double.eps) ||
      min(ev) <= norm(error / units, "F")) {
    return(list(status = "unstable_information"))
  }
  V <- chol2inv(chol(A)) / units
  if (any(!is.finite(V)) || any(diag(V) <= 0)) {
    return(list(status = "unstable_information"))
  }
  dimnames(V) <- dimnames(H)
  list(status = "ok", vcov = V)
}

# Delta method for Sigma = L L'. Each entry has two derivative terms:
# dL_i L_j' and L_i dL_j'. Contract their covariances by axis pair so
# storage stays quadratic in p. Slot 1 is the structural zero L[1,2].
.aghq_rank2_sigma_se <- function(L, index, V) {
  slot <- matrix(1L, nrow(L), 2L)
  slot[index] <- 1L + seq_along(index)
  V <- rbind(0, cbind(0, V))
  half <- matrix(0, nrow(L), nrow(L), dimnames = list(rownames(L), rownames(L)))
  for (a in 1:2) for (b in 1:2) {
    G <- V[slot[, a], slot[, b]]
    half <- half + tcrossprod(diag(G), L[, a] * L[, b]) +
      G * tcrossprod(L[, b], L[, a])
  }
  variance <- half + t(half)
  # A zero Jacobian (e.g. a zero row at its own variance) makes the
  # first-order approximation uninformative. Do not imply exact precision.
  variance[!is.finite(variance) | variance <= 0] <- NA_real_
  sqrt(variance)
}
