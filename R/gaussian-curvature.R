## Exact second derivatives for simple Gaussian fits.
##
## For a complete Gaussian response with one ordinary `latent()` term, each
## unit has covariance Sigma = L L' + diag(psi^2) + sigma^2 I, and the ML and
## REML objectives have closed-form second derivatives. Giving them to
## `nlminb()` replaces its quasi-Newton approximation, so the search needs far
## fewer steps. The search also uses the closed-form objective and gradient, and
## TMB confirms both at the optimum: this file changes how the optimum is
## searched for, not what is optimised.
##
## With P the REML projection, U = Sigma^-1 (Y - fitted) and G the derivative of
## the negative log-likelihood in Sigma, the observed information is
## 2 AI - E + T: AI is the average information, E the expected information, and
## T holds tr(G d2Sigma). Using all three is Newton's method, not AI-REML.
##
## Derivation checks and timings: dev/aireml-timing/.

## Collect what the curvature needs, or return NULL when the model is not one
## it covers. The names of the random and free parameter blocks decide this:
## any other model term adds a block of its own.
.gllvmTMB_gaussian_curvature_setup <- function(obj, data, map, parameters,
                                               random, REML, estimator,
                                               control) {
  if (isFALSE(control$gaussian_hessian) || !identical(estimator, "ml") ||
      !identical(control$optimizer %||% "nlminb", "nlminb") ||
      !identical(control$integration %||% "laplace", "laplace") ||
      !(is.null(control$aghq) || identical(control$aghq, FALSE)) ||
      any(c("lower", "upper", "scale") %in% names(control$optArgs)) ||
      !is.null(obj$fixed_effect_priors) || !is.null(obj$kernel_psi_sd_prior) ||
      !is.null(obj$residual_sd_prior)) return(NULL)
  blocks <- names(obj$par)
  if (!identical(data$use_rr_B, 1L) || !"theta_rr_B" %in% blocks ||
      !all(random %in% c("b_fix", "z_B", "s_B")) ||
      !all(blocks %in% c("b_fix", "theta_rr_B", "theta_diag_B",
                         "log_sigma_eps")) ||
      !is.null(map[["b_fix"]]) || !is.null(map[["theta_rr_B"]]) ||
      !identical(data$has_mi %||% 0L, 0L)) return(NULL)

  p <- data$n_traits
  n <- data$n_sites
  K <- data$d_B
  N <- length(data$y)
  q <- ncol(data$X_fix)
  has_psi <- "theta_diag_B" %in% blocks
  has_sigma <- "log_sigma_eps" %in% blocks
  if (N != p * n || q < 1L || q >= N ||
      !all(data$family_id_vec == 0L & data$link_id_vec == 0L &
             data$is_y_observed == 1L & data$weights_i == 1) ||
      anyDuplicated(data$trait_id + p * data$site_id) ||
      !all(is.finite(data$y)) ||
      sum(blocks == "theta_rr_B") != p * K - K * (K - 1) / 2 ||
      length(parameters$log_sigma_eps) != 1L ||
      (has_psi && (!is.null(map[["theta_diag_B"]]) ||
                     sum(blocks == "theta_diag_B") != p ||
                     !all(data$diag_B_skip == 0L))) ||
      (!has_psi && identical(data$use_diag_B, 1L))) return(NULL)
  n_var <- sum(blocks != "b_fix")
  ## Past these sizes the matrices below cost more than they save: REML forms
  ## the cross-product of a q^2 x n_var matrix at every step.
  if (as.numeric(p) * n * q > 2e7 || length(blocks) > 1000L ||
      (isTRUE(REML) && as.numeric(q)^2 * as.numeric(n_var)^2 > 4e9)) {
    return(NULL)
  }

  cell <- order(data$site_id, data$trait_id)
  Y <- matrix((data$y - data$offset_vec)[cell], p)
  X <- array(as.matrix(data$X_fix)[cell, ], c(p, n, q))
  ## Every quantity is a sum over units of quadratic terms, so an orthogonal
  ## rotation of the units changes nothing. Rotate the design into its first
  ## `r` coordinates; the other n - r enter only through one p x p matrix.
  Q <- .gllvmTMB_unit_basis(matrix(aperm(X, c(2L, 1L, 3L)), n))
  r <- ncol(Q)
  X <- vapply(seq_len(q), function(j) matrix(X[, , j], p) %*% Q, matrix(0, p, r))
  Y_in <- Y %*% Q
  idx <- rbind(
    cbind(seq_len(K), seq_len(K)),
    do.call(rbind, lapply(seq_len(K), function(k) {
      if (k < p) cbind(seq.int(k + 1L, p), k)
    }))
  )
  spec <- list(
    p = p, n = n, K = K, q = q, r = r, idx = idx, REML = isTRUE(REML),
    X = matrix(X, p * r, q), Y = Y_in,
    rest = tcrossprod(Y - tcrossprod(Y_in, Q)),
    b = which(blocks == "b_fix"), rr = which(blocks == "theta_rr_B"),
    psi = which(blocks == "theta_diag_B"), eps = which(blocks == "log_sigma_eps"),
    start = obj$par,
    sigma2_fixed = if (has_sigma) 0 else exp(2 * parameters$log_sigma_eps)
  )
  if (.gllvmTMB_gaussian_curvature_agrees(obj, spec)) spec else NULL
}

## Orthonormal basis for the columns of `M`. Terms shared by the traits give one
## copy of a column per trait; `qr()` can return NaN for those, so copies are
## dropped and a singular value decomposition is used.
.gllvmTMB_unit_basis <- function(M) {
  size <- sqrt(colSums(M^2))
  M <- M[, size > 0, drop = FALSE] / rep(size[size > 0], each = nrow(M))
  M <- M[, !duplicated(M, MARGIN = 2L), drop = FALSE]
  span <- svd(M, nv = 0L)
  keep <- span$d > max(dim(M)) * .Machine$double.eps * span$d[1L]
  span$u[, keep, drop = FALSE]
}

## Guard against a model that passes the list above but has a different
## likelihood: the same formulas must give TMB's gradient at a point near the
## start. TMB's warm-start state is put back, so a refusal does not change the
## fit.
.gllvmTMB_gaussian_curvature_agrees <- function(obj, spec) {
  keep <- c("last.par", "last.par.best", "value.best")
  state <- mget(keep, envir = obj$env, ifnotfound = list(NULL))
  on.exit(list2env(state, envir = obj$env))
  par <- obj$par + 0.05 * cos(seq_along(obj$par))
  tryCatch({
    tmb <- as.vector(obj$gr(par))
    own <- .gllvmTMB_gaussian_curvature(par, spec)$gradient
    isTRUE(max(abs(tmb - own)) <= 1e-5 * max(1, abs(tmb)))
  }, error = function(e) FALSE)
}

## Gradient and Hessian of the negative (restricted) log-likelihood.
.gllvmTMB_gaussian_curvature <- function(par, spec) {
  par <- unname(par)
  p <- spec$p; n <- spec$n; K <- spec$K; q <- spec$q; r <- spec$r
  a <- spec$idx[, 1L]; k <- spec$idx[, 2L]
  n_rr <- length(a); n_diag <- length(spec$psi) + length(spec$eps)
  rr <- seq_len(n_rr); dg <- n_rr + seq_len(n_diag)
  L <- matrix(0, p, K)
  L[spec$idx] <- par[spec$rr]
  psi2 <- exp(2 * par[spec$psi])
  sigma2 <- if (length(spec$eps)) exp(2 * par[spec$eps]) else spec$sigma2_fixed
  D <- (if (length(psi2)) psi2 else numeric(p)) + sigma2
  Li <- L / D
  S <- diag(1 / D, p) - Li %*% solve(diag(K) + crossprod(L, Li), t(Li))
  ## Column j of W holds dSigma/dtheta_j for a parameter on the diagonal.
  W <- cbind(if (length(psi2)) diag(2 * psi2, p),
             if (length(spec$eps)) rep(2 * sigma2, p))

  SX <- matrix(S %*% matrix(spec$X, p), p * r)
  M <- crossprod(spec$X, SX)
  M <- (M + t(M)) / 2
  if (spec$REML) {
    ## Coefficients in which X' Sigma^-1 X is the identity.
    Z <- SX %*% backsolve(chol(M), diag(q))
    resid <- matrix(spec$Y, p * r) - spec$X %*%
      chol2inv(chol(M)) %*% crossprod(SX, as.vector(spec$Y))
    H <- tcrossprod(matrix(Z, p))
  } else {
    Z <- SX
    resid <- as.vector(spec$Y) - spec$X %*% par[spec$b]
    H <- 0
  }
  resid <- matrix(resid, p)
  U <- S %*% resid
  UU <- S %*% (tcrossprod(resid) + spec$rest) %*% S
  G <- 0.5 * (n * S - H - UU)

  ## C[j, i] = sum over units of Z_j' dSigma_i U.
  Z_unit <- aperm(array(Z, c(p, r, q)), c(1L, 3L, 2L))       # p x q x r
  UL <- crossprod(U, L)                                      # r x K
  first <- array(matrix(Z_unit, p * q) %*% UL, c(p, q, K))
  LZ <- array(crossprod(L, matrix(Z, p)), c(K, r, q))
  second <- array(matrix(aperm(LZ, c(1L, 3L, 2L)), K * q) %*% t(U), c(K, q, p))
  ZU <- vapply(seq_len(q), function(j) {
    rowSums(matrix(Z[, j], p) * U)
  }, numeric(p))
  C <- matrix(0, q, n_rr + n_diag)
  for (j in rr) C[, j] <- first[a[j], , k[j]] + second[k[j], , a[j]]
  if (n_diag) C[, dg] <- crossprod(matrix(ZU, p), W)

  ## tr(dSigma_i S dSigma_j V) for every pair of parameters.
  SL <- S %*% L
  LSL <- crossprod(L, SL)
  pair_trace <- function(V) {
    VL <- V %*% L
    LVL <- crossprod(L, VL)
    VLt <- VL[a, , drop = FALSE][, k, drop = FALSE]
    SLt <- SL[a, , drop = FALSE][, k, drop = FALSE]
    A <- t(VLt) * SLt + LVL[k, k] * S[a, a] + V[a, a] * LSL[k, k] +
      VLt * t(SLt)
    if (!n_diag) return(A)
    B <- crossprod(W, S[, a] * VL[, k] + SL[, k] * V[, a])
    rbind(cbind(A, t(B)), cbind(B, crossprod(W, (V * S) %*% W)))
  }
  ## 2 AI - E; the REML parts involving C and M' are added below.
  hess <- pair_trace(UU - 0.5 * n * S + H)
  if (spec$REML) {
    ## M_i = sum over units of Z' dSigma_i Z, stored as columns.
    Z_trait <- lapply(seq_len(p), function(t) matrix(Z_unit[t, , ], q))
    LZ_axis <- lapply(seq_len(K), function(j) matrix(LZ[j, , ], r))
    Mi <- matrix(0, q * q, n_rr + n_diag)
    for (j in rr) {
      half <- Z_trait[[a[j]]] %*% LZ_axis[[k[j]]]
      Mi[, j] <- half + t(half)
    }
    if (n_diag) {
      Mi[, dg] <- vapply(Z_trait, tcrossprod, matrix(0, q, q)) |>
        matrix(q * q) %*% W
    }
    hess <- hess - crossprod(C) - 0.5 * crossprod(Mi)
  }
  curve <- 2 * G[a, a] * outer(k, k, "==")
  hess[rr, rr] <- hess[rr, rr] + curve
  if (n_diag) {
    diag(hess)[dg] <- diag(hess)[dg] + 2 * drop(crossprod(W, diag(G)))
  }

  pos <- c(spec$rr, spec$psi, spec$eps)
  gradient <- numeric(length(par))
  gradient[pos] <- c(2 * (G %*% L)[spec$idx],
                     if (n_diag) crossprod(W, diag(G)))
  out <- matrix(0, length(par), length(par))
  out[pos, pos] <- (hess + t(hess)) / 2
  if (!spec$REML) {
    gradient[spec$b] <- -crossprod(SX, as.vector(resid))
    out[spec$b, spec$b] <- M
    out[spec$b, pos] <- C
    out[pos, spec$b] <- t(C)
  }
  list(gradient = gradient, hessian = out)
}

## Reversing a latent axis changes neither the likelihood nor the fit, and which
## way the search ends can depend on rounding, as can which of several starts
## with the same optimum is kept. Point each axis the way of the fit's first start
## (by default a positive first loading), whichever start this search used.
.gllvmTMB_align_axes <- function(par, spec) {
  axis <- spec$idx[, 2L]
  along <- rowsum(par[spec$rr] * spec$start[spec$rr], axis)[, 1L]
  par[spec$rr] <- par[spec$rr] * ifelse(along < 0, -1, 1)[axis]
  par
}

## The objective in closed form, up to a constant. Same algebra as the curvature.
.gllvmTMB_gaussian_objective <- function(par, spec) {
  par <- unname(par)
  p <- spec$p
  L <- matrix(0, p, spec$K)
  L[spec$idx] <- par[spec$rr]
  sigma2 <- if (length(spec$eps)) exp(2 * par[spec$eps]) else spec$sigma2_fixed
  D <- (if (length(spec$psi)) exp(2 * par[spec$psi]) else numeric(p)) + sigma2
  ## Sigma^-1 = diag(1 / D) - B'B and |Sigma| = prod(D) |R|^2.
  R <- chol(diag(spec$K) + crossprod(L, L / D))
  B <- backsolve(R, t(L / D), transpose = TRUE)
  X <- matrix(spec$X, p)
  SX <- matrix(X / D - crossprod(B, B %*% X), p * spec$r)
  M <- crossprod(spec$X, SX)
  y <- as.vector(spec$Y)
  value <- spec$n * (sum(log(D)) + 2 * sum(log(diag(R))))
  if (spec$REML) {
    RM <- chol((M + t(M)) / 2)
    beta <- backsolve(RM, backsolve(RM, crossprod(SX, y), transpose = TRUE))
    value <- value + 2 * sum(log(diag(RM)))
  } else {
    beta <- par[spec$b]
  }
  A <- tcrossprod(matrix(y - spec$X %*% beta, p)) + spec$rest
  0.5 * (value + sum(diag(A) / D) - sum((B %*% A) * B))
}

## Search on the closed forms alone. NULL sends the search back to TMB's
## objective: when nlminb() does not converge, or when TMB does not confirm the
## value and the gradient at the point found.
.gllvmTMB_run_nlminb_closed <- function(args, spec) {
  tmb_objective <- args$objective
  tmb_gradient <- args$gradient
  tryCatch({
    constant <- as.numeric(tmb_objective(args$start)) -
      .gllvmTMB_gaussian_objective(args$start, spec)
    if (!is.finite(constant)) return(NULL)
    at <- NULL
    value <- NULL
    curvature <- function(par) {
      if (!identical(par, at)) {
        value <<- .gllvmTMB_gaussian_curvature(par, spec)
        at <<- par
      }
      if (!all(is.finite(value$hessian))) stop("non-finite Gaussian curvature")
      value
    }
    args$objective <- function(par) {
      tryCatch(constant + .gllvmTMB_gaussian_objective(par, spec),
               error = function(e) NaN)
    }
    args$gradient <- function(par) curvature(par)$gradient
    args$hessian <- function(par) curvature(par)$hessian
    raw <- .gllvmTMB_run_nlminb(args)
    own <- raw$objective
    raw$objective <- as.numeric(tmb_objective(raw$par))
    gradient <- as.vector(tmb_gradient(raw$par))
    confirmed <- identical(as.integer(raw$convergence), 0L) &&
      is.finite(own) && abs(raw$objective - own) <= 1e-7 * max(1, abs(own)) &&
      max(abs(gradient - curvature(raw$par)$gradient)) <=
        1e-5 * max(1, abs(gradient))
    if (isTRUE(confirmed)) raw else NULL
  }, error = function(e) NULL)
}

## Search with the exact Hessian. If that stops without converging, or the
## Hessian cannot be computed on the way, run the ordinary search from the same
## start and keep the better of the two.
.gllvmTMB_run_nlminb_curvature <- function(args, spec) {
  raw <- .gllvmTMB_run_nlminb_closed(args, spec)
  if (is.null(raw)) {
    with_hessian <- args
    with_hessian$hessian <- function(par) {
      H <- .gllvmTMB_gaussian_curvature(par, spec)$hessian
      if (!all(is.finite(H))) stop("non-finite Gaussian curvature")
      H
    }
    raw <- tryCatch(.gllvmTMB_run_nlminb(with_hessian), error = function(e) NULL)
  }
  if (!is.null(raw) && identical(as.integer(raw$convergence), 0L) &&
      is.finite(raw$objective)) {
    raw$par <- .gllvmTMB_align_axes(raw$par, spec)
    raw$gaussian_hessian <- "used"
    return(raw)
  }
  plain <- .gllvmTMB_run_nlminb(args)
  plain_ok <- identical(as.integer(plain$convergence), 0L)
  if (!plain_ok && !is.null(raw) &&
      isTRUE(raw$objective < plain$objective)) plain <- raw
  plain$gaussian_hessian <- "fallback"
  plain
}

## Small data sets often have several optima, and the exact search makes extra
## starts cheap. An `n_init` the user gave, or one set by an internal refit, is
## kept. Evidence for the limits: dev/aireml-timing/.
.gllvmTMB_small_data_starts <- function(control, n_traits, n_units) {
  untouched <- !isTRUE(control$n_init_explicit) && identical(control$n_init, 3L)
  if (untouched && n_traits * n_units <= 1000) 10L else control$n_init
}

## A Hessian that carries its own inverse. TMB::sdreport() inverts the Hessian
## it is given with solve(), which fails when one variance has collapsed and the
## rows differ hugely in size, and loses accuracy when the Hessian was itself
## made by inverting a covariance.
.gllvmTMB_known_covariance <- function(hessian, covariance) {
  structure(hessian, covariance = covariance, class = "gllvmTMB_known_covariance")
}

#' @exportS3Method base::solve
#' @noRd
solve.gllvmTMB_known_covariance <- function(a, b, ...) attr(a, "covariance")

## The same Hessian for the standard errors, inverted after scaling to a unit
## diagonal. NULL returns them to TMB's finite differences.
.gllvmTMB_exact_hessian <- function(par, spec) {
  H <- tryCatch(.gllvmTMB_gaussian_curvature(par, spec)$hessian,
                error = function(e) NULL)
  if (is.null(H) || !all(is.finite(H))) return(NULL)
  H <- (H + t(H)) / 2
  scale <- outer(sqrt(abs(diag(H))), sqrt(abs(diag(H))))
  covariance <- tryCatch(chol2inv(chol(H / scale)) / scale,
                         error = function(e) NULL)
  if (is.null(covariance) || !all(is.finite(covariance))) return(H)
  .gllvmTMB_known_covariance(H, covariance)
}

## For standard_errors(): the Hessian a fit made with `se = TRUE` would have used.
.gllvmTMB_fit_exact_hessian <- function(fit) {
  if (!identical(fit$opt$gaussian_hessian, "used")) return(NULL)
  env <- fit$tmb_obj$env
  spec <- tryCatch(.gllvmTMB_gaussian_curvature_setup(
    fit$tmb_obj, data = fit$tmb_data, map = fit$tmb_map,
    parameters = fit$tmb_params, random = unique(names(env$last.par)[env$random]),
    REML = isTRUE(fit$REML), estimator = "ml", control = fit$control
  ), error = function(e) NULL)
  if (is.null(spec)) NULL else .gllvmTMB_exact_hessian(fit$opt$par, spec)
}

## Starts a fit used, leaving out the extra SVD start.
.gllvmTMB_starts_used <- function(history) {
  sum(grepl("^(initial|jitter)", history$start_label) &
        !grepl("(sd units)", history$start_label, fixed = TRUE))
}

## A constrained refit is compared with the fit it came from, so it gets at
## least as many starts: too few could stop short and inflate the difference.
.gllvmTMB_match_starts <- function(control, fit) {
  if (!isTRUE(control$n_init_explicit)) {
    control$n_init <- max(control$n_init, .gllvmTMB_starts_used(fit$restart_history))
  }
  control
}

## The `n_init` to suggest to someone whose fit needs more starts.
.gllvmTMB_more_starts <- function(history) {
  if (.gllvmTMB_starts_used(history) < 5L) 5L else 20L
}
