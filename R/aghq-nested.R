## Nested adaptive Gauss-Hermite quadrature for one site-level latent() block
## with free unique variances, d = 1 to 3 shared scores, at most one row per
## site and trait. A cell that was not observed integrates to one, so it is left
## out of the product; admitted for Poisson with d = 2 only.
##
##   L_i = integral phi_d(z) prod_j g(a_ij + lambda_j' z; y_ij, sigma_j) dz
##   g(eta; y, sigma) = integral f(y | eta + sigma u) phi(u) du
##
## Given z the unique effects are independent, so each cell needs a scalar
## rule and each site a d-dimensional rule: n * k^d * p * k evaluations.
## Both rules are centred and scaled at the integrand's mode at every call, so
## the objective depends on the parameters only, never on the call history.
##
## A family enters through its cell kernel alone. `base` holds the terms of
## log f that do not involve eta; `core`, `d1` and `d2` are the rest of log f
## and its first two derivatives in eta. Every kernel here is log-concave in
## eta. That makes g log-concave and gives each site one mode.
.aghq_nested_kernels <- list(
  poisson_log = list(
    family_id = 2L, link_id = 0L, min_size = 1,
    base = function(y, size) -lgamma(y + 1),
    core = function(y, eta, size) y * eta - exp(eta),
    d1 = function(y, eta, size) y - exp(eta),
    d2 = function(y, eta, size) -exp(eta)
  ),
  ## One trial per cell does not identify a cell-level variance: min_size = 2.
  binomial_logit = list(
    family_id = 1L, link_id = 0L, min_size = 2,
    base = function(y, size) lchoose(size, y),
    core = function(y, eta, size) y * eta - size * (pmax(eta, 0) + log1p(exp(-abs(eta)))),
    d1 = function(y, eta, size) y - size * stats::plogis(eta),
    d2 = function(y, eta, size) -size * stats::plogis(eta) * stats::plogis(-eta)
  )
)

.aghq_nested_vector <- function(x, n = length(x)) {
  is.numeric(x) && is.null(dim(x)) && length(x) > 0L &&
    length(x) == n && all(is.finite(x))
}

.aghq_nested_count <- function(x) {
  .aghq_nested_vector(x, 1L) && x >= 1 && x <= .Machine$integer.max && x == floor(x)
}

.aghq_nested_kernel_for <- function(family_id, link_id) {
  if (!.aghq_nested_vector(family_id) ||
      !.aghq_nested_vector(link_id, length(family_id))) return(NULL)
  for (name in names(.aghq_nested_kernels)) {
    kernel <- .aghq_nested_kernels[[name]]
    if (all(family_id == kernel$family_id & link_id == kernel$link_id)) {
      return(c(kernel, list(name = name)))
    }
  }
  NULL
}

## Decides whether a request belongs to this engine. Returns NULL when the
## model has another shape, a list with `kernel` when it is admitted, and a
## list with `reason` when only one of this engine's own limits stands in the
## way. `explicit` is FALSE for the automatic Laplace refit, which passes a
## numeric node count the user never asked for. `ridge` is TRUE when the user
## named a finite loading ridge, which this engine does not have.
.aghq_nested_admission <- function(k, explicit, d, data, map, par_names, random,
                                   structure_ok, ridge = FALSE, traits = NULL) {
  if (!isTRUE(structure_ok) || !isTRUE(explicit) || !is.character(random) ||
      anyNA(random) || !identical(sort(random), c("s_B", "z_B"))) return(NULL)
  if (!.aghq_nested_count(k) || !.aghq_nested_count(d)) {
    cli::cli_abort(c(
      "Nested AGHQ needs positive integer node and factor counts.",
      ">" = "Supply one positive integer each for {.arg k} and {.arg d}."
    ))
  }
  if (k == 1L) return(NULL)
  invalid <- list(reason = "nested quadrature needs consistent site and trait data",
                  action = "Check the row indices, observation flags and trial counts, or drop {.arg aghq}.")
  if (!is.list(data) || !(is.null(map) || is.list(map)) ||
      !is.character(par_names) || anyNA(par_names) ||
      !(isTRUE(ridge) || isFALSE(ridge))) return(invalid)
  p <- data$n_traits
  n <- data$n_sites
  observed <- data$is_y_observed
  nr <- length(observed)
  if (!.aghq_nested_count(p) || !.aghq_nested_count(n) ||
      !(is.logical(observed) || is.numeric(observed)) || !is.null(dim(observed)) ||
      !all(observed %in% 0:1) || !any(observed == 1L) ||
      !.aghq_nested_vector(data$diag_B_skip, p) ||
      length(dim(data$X_fix)) != 2L || nrow(data$X_fix) != nr ||
      length(data$family_id_vec) != nr || length(data$link_id_vec) != nr) return(invalid)
  ## Rows without a response do not enter the likelihood, so only the others count.
  rows <- which(observed == 1L)
  valid_rows <- function(x) {
    is.numeric(x) && is.null(dim(x)) && length(x) == nr && all(is.finite(x[rows]))
  }
  valid_id <- function(x, limit) {
    valid_rows(x) && all(x[rows] >= 0 & x[rows] < limit & x[rows] == floor(x[rows]))
  }
  if (!valid_id(data$site_id, n) || !valid_id(data$trait_id, p) ||
      !valid_rows(data$weights_i) || !valid_rows(data$n_trials) ||
      any(data$n_trials[rows] != floor(data$n_trials[rows]))) return(invalid)
  cell <- 1 + data$site_id[rows] + as.double(n) * data$trait_id[rows]
  single <- all(data$weights_i[rows] == 1) && all(data$diag_B_skip == 0L) &&
    !anyDuplicated(cell)
  complete <- length(cell) == as.double(n) * p
  n_loading <- as.double(d) * (p - (d - 1) / 2)
  free <- is.null(map[["b_fix"]]) && is.null(map[["theta_rr_B"]]) &&
    is.null(map[["theta_diag_B"]]) &&
    sum(par_names == "b_fix") == ncol(data$X_fix) &&
    sum(par_names == "theta_rr_B") == n_loading &&
    sum(par_names == "theta_diag_B") == p &&
    all(par_names %in% c("b_fix", "theta_rr_B", "theta_diag_B"))
  kernel <- .aghq_nested_kernel_for(data$family_id_vec, data$link_id_vec)
  ## Fewest traits for which p(p + 1)/2 covariances cover the parameters.
  fewest <- c(3L, 5L, 6L)
  few_trials <- !is.null(kernel) && any(data$n_trials[rows] < kernel$min_size)
  pattern <- NULL
  reason <- if (is.null(kernel)) {
    "nested quadrature with free unique variances covers Poisson (log) and binomial (logit) only"
  } else if (!single) {
    "nested quadrature needs at most one unweighted row for every site and trait"
  } else if (!complete && d <= 3L && !(kernel$name == "poisson_log" && d == 2L)) {
    "nested quadrature covers missing cells only for Poisson (log) with two factors"
  } else if (!free) {
    "nested quadrature does not support fixed or constrained coefficients, loadings or variances"
  } else if (ridge) {
    "nested quadrature with free unique variances has no loading ridge"
  } else if (d > 3L) {
    "nested quadrature with free unique variances covers ranks 1 to 3"
  } else if (p < fewest[d]) {
    sprintf("rank %d with free unique variances needs at least %d traits", d, fewest[d])
  } else if (few_trials) {
    "free unique variances need at least two trials in every cell"
  } else if (k < 9L) {
    "nested quadrature with free unique variances needs `aghq` of at least 9"
  } else if (!complete) {
    seen <- matrix(FALSE, n, p)
    seen[cell] <- TRUE
    pattern <- .aghq_nested_pattern(seen, d, traits %||% seq_len(p))
    pattern$reason
  }
  if (is.null(reason)) return(list(kernel = kernel, caution = pattern$caution))
  ## What the user can do about it, printed with the reason.
  action <- if (is.null(kernel)) {
    "Drop {.arg aghq} to keep the Laplace fit; it supports this family and link."
  } else if (!single) {
    "Keep one row for every site and trait, without weights, or drop {.arg aghq}."
  } else if (!is.null(pattern)) {
    "The same gaps limit what this Laplace fit can estimate. If you can, add sites where more of the traits were recorded together."
  } else if (!complete && d <= 3L && !(kernel$name == "poisson_log" && d == 2L)) {
    "Drop {.arg aghq} to keep the Laplace fit, which uses all your data. Only Poisson with {.code d = 2} accepts missing cells here."
  } else if (!free) {
    "Remove the constraint, or drop {.arg aghq}."
  } else if (ridge) {
    "Use {.code loading_ridge = Inf} with {.arg aghq} for an unpenalised AGHQ fit, or drop {.arg aghq} to keep the ridge."
  } else if (d <= 3L && p >= fewest[d] && !few_trials) {
    "Use {.code aghq = 9} or more, or drop {.arg aghq}."
  } else {
    "Drop {.arg aghq} to keep the Laplace fit."
  }
  list(reason = reason, action = action)
}

## Can the factors be estimated from the pairs of traits seen together? `seen`
## is sites by traits. The unique variances take up the diagonal of the
## covariance, so the loadings must come from the pairs. Returns `reason` when
## they cannot, and `caution` when they can but the answer needs care. The rank
## test uses fixed random loadings. It cannot tell how informative the data are.
.aghq_nested_pattern <- function(seen, d, traits, few_sites = 10L) {
  p <- ncol(seen)
  shared <- crossprod(seen)
  diag(shared) <- 0
  listed <- function(which) paste(traits[which], collapse = ", ")
  draws <- .aghq_nested_fixed_draws(lapply(1:3, function(i) matrix(stats::rnorm(p * d), p)))
  ## Rank of the derivatives of the linked pairs' covariances in the loadings.
  enough <- function(linked, use = rep(TRUE, p)) {
    pair <- which(linked & upper.tri(linked) & outer(use, use), arr.ind = TRUE)
    needed <- sum(use) * d - d * (d - 1) / 2
    if (nrow(pair) < needed) return(FALSE)
    row <- seq_len(nrow(pair))
    for (L in draws) {
      J <- matrix(0, nrow(pair), p * d)
      for (a in seq_len(d)) {
        J[cbind(row, pair[, 1L] + p * (a - 1L))] <- L[pair[, 2L], a]
        J[cbind(row, pair[, 2L] + p * (a - 1L))] <- L[pair[, 1L], a]
      }
      s <- svd(J, nu = 0L, nv = 0L)$d
      if (sum(s > 1e-8 * s[1L]) >= needed) return(TRUE)
    }
    FALSE
  }
  linked <- shared > 0
  short <- which(rowSums(linked) < d)
  if (length(short)) {
    return(list(reason = sprintf(
      "%d factors need every trait to be recorded together with at least %d others; too few for %s",
      d, d, listed(short))))
  }
  if (!enough(linked)) {
    unseen <- which(!linked & upper.tri(linked), arr.ind = TRUE)
    pairs <- paste(traits[unseen[, 1L]], traits[unseen[, 2L]], sep = " and ")
    more <- length(pairs) - 5L
    return(list(reason = sprintf(
      "too few pairs of traits were recorded together to estimate %d factors; never together: %s%s",
      d, paste(utils::head(pairs, 5L), collapse = "; "),
      if (more > 0L) sprintf("; and %d more", more) else "")))
  }
  caution <- if (!.aghq_nested_one_answer(linked, d)) {
    "Different loadings could fit these data equally well, because some pairs of traits were never recorded together. Do not interpret single loadings, or covariances of those pairs."
  } else if (!enough(shared >= few_sites)) {
    thin <- which(rowSums(shared >= few_sites) < d)
    sprintf("The factors rest on pairs of traits recorded together at fewer than %d sites%s.",
      few_sites, if (length(thin)) paste0("; too few for ", listed(thin)) else "")
  } else if (p > 2L * d + 1L) {
    ## With 2d + 1 traits every one is needed, on a complete panel too.
    alone <- which(!vapply(seq_len(p), function(j)
      .aghq_nested_one_answer(linked[-j, -j], d) || enough(linked, seq_len(p) != j), logical(1L)))
    if (length(alone)) sprintf(
      "The fit relies on %s. If one of these has loadings near zero, the factors cannot be estimated.",
      listed(alone))
  }
  list(reason = NULL, caution = caution)
}

## Enough, not necessary, for a single answer with d = 2: five traits with at
## most one unlinked pair, then traits joined one at a time by d links or more.
.aghq_nested_one_answer <- function(linked, d) {
  p <- ncol(linked)
  if (p < 5L) return(FALSE)
  for (first in seq_len(p)) {
    core <- first
    while (length(core) < 5L) {
      count <- rowSums(linked[, core, drop = FALSE])
      count[core] <- -1
      core <- c(core, which.max(count))
    }
    if (sum(linked[core, core]) / 2 < 9L) next
    repeat {
      more <- setdiff(which(rowSums(linked[, core, drop = FALSE]) >= d), core)
      if (!length(more)) break
      core <- c(core, more)
    }
    if (length(core) == p) return(TRUE)
  }
  FALSE
}

.aghq_nested_log_sum <- function(M) {
  top <- M[cbind(seq_len(nrow(M)), max.col(M, ties.method = "first"))]
  top + log(rowSums(exp(M - top)))
}

## Scalar rule, one per element of `eta`. Returns log g and, on request, the
## posterior moments that give its derivatives:
##   d log g / d eta = E[d1],  d2 log g / d eta2 = E[d2] + Var[d1],
##   d log g / d sigma = E[u d1].
.aghq_nested_cell <- function(y, eta, size, sigma, kernel, nodes, logw,
                              moments = FALSE) {
  ## The mode solves sigma * d1(eta + sigma u) = u. The left side minus u
  ## falls with slope at most -1, so the root lies between 0 and its value at
  ## 0. Newton steps that leave the bracket, or that are not at least halving,
  ## are replaced by bisection (large counts otherwise creep in from above).
  ## Far out, exp() overflows and the Newton step shrinks to nothing although
  ## the slope is still large; that is not convergence, so it bisects too.
  u <- numeric(length(eta))
  h <- sigma * kernel$d1(y, eta, size)
  lo <- pmin(h, 0)
  hi <- pmax(h, 0)
  last <- rep(Inf, length(eta))
  flat <- 1e-6 * (1 + abs(h))
  for (it in seq_len(200L)) {
    curvature <- 1 - sigma^2 * kernel$d2(y, eta + sigma * u, size)
    new <- u + h / curvature
    stuck <- !is.finite(curvature) | !is.finite(h) |
      (abs(new - u) < 1e-10 & abs(h) > flat)
    out <- stuck | !is.finite(new) | new < lo | new > hi | abs(new - u) > last / 2
    if (any(out)) new[out] <- (lo[out] + hi[out]) / 2
    done <- last < 1e-10 & !stuck
    new[done] <- u[done]
    last <- abs(new - u)
    moved <- max(last)
    u <- new
    if (!is.finite(moved)) return(NULL)
    if (moved < 1e-10) break
    h <- sigma * kernel$d1(y, eta + sigma * u, size) - u
    up <- h > 0
    lo[up] <- u[up]
    hi[!up] <- u[!up]
  }
  if (moved >= 1e-6) return(NULL)
  scale <- 1 / sqrt(1 - sigma^2 * kernel$d2(y, eta + sigma * u, size))
  k <- length(nodes)
  U <- u + outer(scale, nodes)
  E <- eta + sigma * U
  M <- kernel$core(y, E, size) - U^2 / 2 + rep(logw, each = length(eta))
  dim(M) <- dim(U)
  top <- M[cbind(seq_along(eta), max.col(M, ties.method = "first"))]
  P <- exp(M - top)
  total <- rowSums(P)
  log_g <- top + log(total) + log(scale) - log(2 * pi) / 2 + kernel$base(y, size)
  if (!moments) return(list(log_g = log_g))
  P <- P / total
  D1 <- kernel$d1(y, E, size)
  D2 <- kernel$d2(y, E, size)
  dim(D1) <- dim(D2) <- dim(U)
  first <- rowSums(P * D1)
  list(log_g = log_g, d1 = first,
       weight = -(rowSums(P * D2) + rowSums(P * D1^2) - first^2),
       d_sigma = rowSums(P * D1 * U))
}

## The scalar rule for whole matrices of cells. `seen` is NULL on a complete
## panel. Otherwise only the seen cells are evaluated and the rest contribute
## zero: their linear predictor may overflow, and one failed cell fails the call.
.aghq_nested_cells <- function(Y, eta, N, sd, seen, kernel, nodes, logw, moments) {
  sigma <- rep(sd, each = nrow(Y))
  if (is.null(seen)) {
    return(.aghq_nested_cell(as.vector(Y), as.vector(eta), as.vector(N), sigma,
                             kernel, nodes, logw, moments))
  }
  at <- which(seen)
  if (!length(at)) {
    zero <- numeric(length(seen))
    return(list(log_g = zero, d1 = zero, weight = zero, d_sigma = zero))
  }
  cell <- .aghq_nested_cell(Y[at], eta[at], N[at], sigma[at], kernel, nodes, logw, moments)
  if (is.null(cell)) return(NULL)
  lapply(cell, function(x) replace(numeric(length(seen)), at, x))
}

## Integral for a chunk of sites. Y, A (linear predictor without latent terms),
## N (binomial size) and `seen` are sites by traits; Lam is traits by d.
.aghq_nested_sites <- function(Y, A, N, Lam, sd, kernel, rule, grid, gradient,
                               seen = NULL) {
  n <- nrow(Y)
  p <- ncol(Y)
  d <- ncol(Lam)
  K <- nrow(grid$nodes)
  nodes <- drop(rule$nodes)
  ## Slope of each site's log integrand in its shared scores, and the weights of
  ## its curvature. Both are moments of the scalar rule.
  at <- function(Z, i) {
    m <- length(i)
    cell <- .aghq_nested_cells(Y[i, , drop = FALSE],
                               A[i, , drop = FALSE] + tcrossprod(Z, Lam),
                               N[i, , drop = FALSE], sd, seen[i, , drop = FALSE],
                               kernel, nodes, rule$logw, moments = TRUE)
    if (is.null(cell)) return(NULL)
    list(slope = matrix(cell$d1, m, p) %*% Lam - Z,
         ## Nonnegative in exact arithmetic by log-concavity of g.
         w = pmax(matrix(cell$weight, m, p), 0))
  }
  hessian <- function(w) diag(d) + crossprod(Lam, w * Lam)
  Z <- matrix(0, n, d)
  now <- at(Z, seq_len(n))
  if (is.null(now) || any(!is.finite(now$slope))) return(NULL)
  ## Newton steps, halved until the slope shrinks. The rule's value is not used:
  ## at large SDs it disagrees with the moments by the quadrature error, and a
  ## search on it creeps. Finished sites are left alone.
  live <- seq_len(n)
  for (it in seq_len(100L)) {
    size <- sqrt(rowSums(now$slope[live, , drop = FALSE]^2))
    live <- live[size > 1e-10]
    size <- size[size > 1e-10]
    if (!length(live)) break
    step <- t(vapply(live, function(i) solve(hessian(now$w[i, ]), now$slope[i, ]), numeric(d)))
    dim(step) <- c(length(live), d)
    fraction <- 1
    todo <- seq_along(live)
    for (half in seq_len(30L)) {
      i <- live[todo]
      moved <- Z[i, , drop = FALSE] + fraction * step[todo, , drop = FALSE]
      trial <- at(moved, i)
      good <- if (is.null(trial)) rep(FALSE, length(i)) else
        sqrt(rowSums(trial$slope^2)) < (1 - 1e-4 * fraction) * size[todo]
      good[is.na(good)] <- FALSE
      if (any(good)) {
        Z[i[good], ] <- moved[good, ]
        now$slope[i[good], ] <- trial$slope[good, ]
        now$w[i[good], ] <- trial$w[good, ]
      }
      todo <- todo[!good]
      if (!length(todo)) break
      fraction <- fraction / 2
    }
    ## A site that cannot improve has reached rounding; what is left is reported.
    if (length(todo)) live <- live[-todo]
  }
  mode_residual <- max(abs(now$slope))
  points <- array(0, c(n, K, d))
  log_det <- numeric(n)
  for (i in seq_len(n)) {
    R <- chol(hessian(now$w[i, ]))
    log_det[i] <- -sum(log(diag(R)))
    points[i, , ] <- rep(Z[i, ], each = K) + tcrossprod(grid$nodes, backsolve(R, diag(d)))
  }
  dim(points) <- c(n * K, d)
  row <- rep(seq_len(n), K)
  eta <- A[row, , drop = FALSE] + tcrossprod(points, Lam)
  cell <- .aghq_nested_cells(Y[row, , drop = FALSE], eta, N[row, , drop = FALSE],
                             sd, seen[row, , drop = FALSE],
                             kernel, nodes, rule$logw, moments = gradient)
  if (is.null(cell)) return(NULL)
  M <- matrix(rowSums(matrix(cell$log_g, n * K, p)) - rowSums(points^2) / 2, n, K) -
    d * log(2 * pi) / 2 + rep(grid$logw, each = n)
  log_site <- .aghq_nested_log_sum(M)
  out <- list(site = log_site + log_det, mode_residual = mode_residual)
  if (gradient) {
    ## Posterior mean of the complete-data score. It is the derivative of the
    ## integral, not of the finite rule (whose nodes move), so it drives the
    ## optimiser and never certifies the optimum.
    post <- as.vector(exp(M - log_site))
    D1 <- matrix(cell$d1, n * K, p) * post
    out$eta <- rowsum(D1, row, reorder = TRUE)
    out$loading <- crossprod(D1, points)
    out$sd <- colSums(matrix(cell$d_sigma, n * K, p) * post)
  }
  out
}

## Objective for a TMB data list and a parameter vector named b_fix,
## theta_rr_B, theta_diag_B. The diagonal is on the SD scale here; the fit
## object stores log SDs.
.aghq_nested_problem <- function(data, par_names, d, k, kernel) {
  n <- data$n_sites
  p <- data$n_traits
  ## Rows without a response are dropped before anything else reads them.
  rows <- if (is.null(data$is_y_observed)) seq_along(data$y) else
    which(data$is_y_observed == 1L)
  cell <- 1L + data$site_id[rows] + n * data$trait_id[rows]
  as_panel <- function(x) { out <- matrix(0, n, p); out[cell] <- x; out }
  Y <- as_panel(data$y[rows])
  N <- as_panel(data$n_trials[rows])
  seen <- if (length(cell) < n * p) as_panel(1) == 1
  offset <- data$offset_vec[rows]
  X <- as.matrix(data$X_fix)[rows, , drop = FALSE]
  fixed <- which(par_names == "b_fix")
  loading <- which(par_names == "theta_rr_B")
  diagonal <- which(par_names == "theta_diag_B")
  ## Same packing as gll_unpack_rr_loadings(): the diagonal, then the
  ## subdiagonal column by column.
  slot <- rbind(cbind(seq_len(d), seq_len(d)),
                which(row(diag(1, p, d)) > col(diag(1, p, d)), arr.ind = TRUE))
  rule <- .gllvmTMB_aghq_grid(1L, k)
  grid <- .gllvmTMB_aghq_grid(d, k)
  ## About 2 million kernel values are held at once.
  per_chunk <- max(1L, floor(2e6 / (nrow(grid$nodes) * p * k)))
  chunks <- split(seq_len(n), (seq_len(n) - 1L) %/% per_chunk)
  evaluate <- function(par, gradient = FALSE) {
    bad <- list(value = Inf, gradient = NULL, mode_residual = Inf)
    if (any(!is.finite(par))) return(bad)
    A <- as_panel(drop(X %*% par[fixed]) + offset)
    Lam <- matrix(0, p, d)
    Lam[slot] <- par[loading]
    ## The likelihood is even in each unique SD.
    sd <- abs(par[diagonal])
    parts <- lapply(chunks, function(i) .aghq_nested_sites(
      Y[i, , drop = FALSE], A[i, , drop = FALSE], N[i, , drop = FALSE],
      Lam, sd, kernel, rule, grid, gradient, seen[i, , drop = FALSE]))
    if (any(vapply(parts, is.null, logical(1L)))) return(bad)
    value <- -sum(vapply(parts, function(x) sum(x$site), numeric(1L)))
    if (!is.finite(value)) return(bad)
    out <- list(value = value,
                mode_residual = max(vapply(parts, `[[`, numeric(1L), "mode_residual")))
    if (gradient) {
      g <- numeric(length(par))
      by_eta <- do.call(rbind, lapply(parts, `[[`, "eta"))
      g[fixed] <- -drop(crossprod(X, by_eta[cell]))
      g[loading] <- -Reduce(`+`, lapply(parts, `[[`, "loading"))[slot]
      g[diagonal] <- -Reduce(`+`, lapply(parts, `[[`, "sd")) *
        ifelse(par[diagonal] < 0, -1, 1)
      out$gradient <- g
    }
    out
  }
  list(evaluate = evaluate, fixed = fixed, loading = loading,
       diagonal = diagonal, slot = slot, n_traits = p, d = d,
       ## A site with no record at all adds nothing, so it is not counted.
       n_missing = p * length(unique(data$site_id[rows])) - length(cell))
}

## Central differences of the reported objective, which re-solves every mode.
.aghq_nested_central <- function(problem, par, h = 1e-4) {
  vapply(seq_along(par), function(i) {
    up <- down <- par
    up[i] <- par[i] + h
    down[i] <- par[i] - h
    (problem$evaluate(up)$value - problem$evaluate(down)$value) / (2 * h)
  }, numeric(1L))
}

## Check the packed indices before R can extend a vector or recycle an update.
.aghq_nested_check_par <- function(problem, par, randomise = FALSE) {
  if (!is.list(problem) || !.aghq_nested_vector(par)) {
    cli::cli_abort(c(
      "Nested AGHQ needs a problem list and a finite parameter vector.",
      ">" = "Supply a nonempty numeric vector with one value per parameter."
    ))
  }
  valid <- function(i) {
    .aghq_nested_vector(i) && all(i == floor(i) & i >= 1 & i <= length(par)) &&
      !anyDuplicated(i)
  }
  if (!valid(problem$diagonal) ||
      (randomise && (!valid(problem$loading) ||
                     any(problem$loading %in% problem$diagonal)))) {
    cli::cli_abort(c(
      "Invalid nested AGHQ parameter indices.",
      ">" = "Use distinct positions within the parameter vector for loadings and unique SDs."
    ))
  }
  if (!randomise && !is.function(problem$evaluate)) {
    cli::cli_abort(c(
      "The nested AGHQ problem has no evaluator.",
      ">" = "Supply a function in {.code problem$evaluate}."
    ))
  }
}

.aghq_nested_check_floor <- function(floor_sd) {
  if (!.aghq_nested_vector(floor_sd, 1L) || floor_sd < 0) {
    cli::cli_abort(c(
      "Invalid nested AGHQ standard deviation floor.",
      ">" = "Set {.arg floor_sd} to one finite nonnegative number."
    ))
  }
}

## The certificate. A unique SD at zero has zero slope by symmetry whether or
## not zero is optimal, so those are judged by moving each one off zero.
.aghq_nested_certify <- function(problem, par, floor_sd, edge = 1e-4) {
  .aghq_nested_check_par(problem, par)
  .aghq_nested_check_floor(floor_sd)
  if (!.aghq_nested_vector(edge, 1L) || edge <= floor_sd) {
    cli::cli_abort(c(
      "Invalid nested AGHQ boundary threshold.",
      ">" = "Set {.arg edge} to one finite number above {.arg floor_sd}."
    ))
  }
  gradient <- .aghq_nested_central(problem, par)
  at_zero <- problem$diagonal[par[problem$diagonal] < edge]
  free <- setdiff(seq_along(par), at_zero)
  here <- problem$evaluate(par)
  ## `better` keeps, for each SD, the trial value that lowered the objective
  ## most. The best SD can sit just off zero, so small values are tried too.
  drop <- 0
  better <- par
  for (i in at_zero) {
    gain <- 0
    for (sd in c(0.005, 0.02, 0.05, 0.1, 0.2)) {
      moved <- par
      moved[i] <- sd
      now <- here$value - problem$evaluate(moved)$value
      if (is.finite(now) && now > gain) {
        gain <- now
        better[i] <- sd
      }
    }
    drop <- max(drop, gain)
  }
  grad_max <- if (!.aghq_nested_vector(here$value, 1L)) Inf else max(c(0, abs(gradient[free])))
  list(gradient = gradient, grad_max = grad_max,
       boundary_drop = drop, better = better, n_boundary = length(at_zero),
       mode_residual = here$mode_residual)
}

.aghq_nested_optimise <- function(problem, start, floor_sd, shift = 0,
                                  factr = 1e4, maxit = 500L) {
  .aghq_nested_check_par(problem, start)
  .aghq_nested_check_floor(floor_sd)
  if (!.aghq_nested_vector(shift) || !length(shift) %in% c(1L, length(start))) {
    cli::cli_abort(c(
      "Invalid nested AGHQ gradient shift.",
      ">" = "Supply one finite number or a finite vector the same length as {.arg start}."
    ))
  }
  if (!.aghq_nested_vector(factr, 1L) || factr <= 0 || !.aghq_nested_count(maxit)) {
    cli::cli_abort(c(
      "Invalid nested AGHQ optimiser controls.",
      ">" = "Use a positive finite {.arg factr} and a positive integer {.arg maxit}."
    ))
  }
  last <- new.env(parent = emptyenv())
  both <- function(par) {
    if (!identical(par, last$par)) {
      last$par <- par
      last$ans <- problem$evaluate(par, gradient = TRUE)
    }
    last$ans
  }
  lower <- rep(-Inf, length(start))
  lower[problem$diagonal] <- floor_sd
  tryCatch(stats::optim(
    start,
    function(par) { v <- both(par)$value; if (is.finite(v)) v else 1e100 },
    function(par) {
      g <- both(par)$gradient
      if (is.null(g) || any(!is.finite(g))) numeric(length(par)) else g + shift
    },
    method = "L-BFGS-B", lower = lower,
    control = list(factr = factr, pgtol = 0, maxit = maxit)
  ), error = function(e) NULL)
}

.aghq_nested_starts <- function(problem, warm, multistart) {
  p <- problem$n_traits
  d <- problem$d
  first <- warm
  first[problem$diagonal] <- pmax(first[problem$diagonal], 0.1)
  if (!multistart) return(list(first))
  ## Fixed alternatives: a sign-patterned loading block, a damped warm
  ## block with larger unique SDs, and an inflated one with small unique SDs.
  signs <- cbind(rep(1, p), outer(seq_len(p), 0:1, function(j, a)
    ifelse(((j - 1L) %/% 2^a) %% 2 == 1, -1, 1)))
  second <- third <- fourth <- first
  second[problem$loading] <- 0.4 * signs[problem$slot]
  second[problem$diagonal] <- 0.4
  third[problem$loading] <- 0.6 * first[problem$loading]
  third[problem$diagonal] <- pmax(first[problem$diagonal], 0.5)
  fourth[problem$loading] <- 1.2 * first[problem$loading] + 0.1 * signs[problem$slot]
  fourth[problem$diagonal] <- 0.15
  c(list(first, second, third, fourth), .aghq_nested_random_starts(problem, first))
}

## Three starts away from the Laplace fit. In 1 of 240 sparse two-factor
## datasets the four starts above all led to an optimum 0.38 below the best
## log-likelihood, which most random starts found. The draws are the same in
## every call and leave the user's random stream and generator alone.
.aghq_nested_random_starts <- function(problem, base, count = 3L) {
  .aghq_nested_check_par(problem, base, randomise = TRUE)
  if (!.aghq_nested_count(count)) {
    cli::cli_abort(c(
      "Invalid number of nested AGHQ random starts.",
      ">" = "Set {.arg count} to one positive integer."
    ))
  }
  .aghq_nested_fixed_draws(lapply(seq_len(count), function(i) {
    base[problem$loading] <- stats::rnorm(length(problem$loading), 0, 0.6)
    base[problem$diagonal] <- stats::runif(length(problem$diagonal), 0.1, 0.8)
    base
  }))
}

## Evaluates `draws` with a fixed seed, then puts back the user's random stream
## and generator.
.aghq_nested_fixed_draws <- function(draws) {
  kind <- RNGkind()[1:2]   # the sampler kind is not changed below
  seed <- get0(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  on.exit({
    suppressWarnings(do.call(RNGkind, as.list(kind)))   # some old generators warn
    if (is.null(seed)) rm(".Random.seed", envir = .GlobalEnv) else
      assign(".Random.seed", seed, envir = .GlobalEnv)
  })
  set.seed(1L, kind = "Mersenne-Twister", normal.kind = "Inversion")
  valid <- function(x) is.numeric(x) && length(x) > 0L && all(is.finite(x))
  batches <- if (missing(draws)) list() else if (is.list(draws)) draws else list(draws)
  if (!length(batches) || !all(vapply(batches, valid, logical(1L)))) {
    cli::cli_abort(c(
      "Invalid nested AGHQ draws.",
      ">" = "Generate nonempty finite numeric draws, individually or in a list."
    ))
  }
  draws
}

## One start. The slope in a unique SD is zero at zero and small just above it,
## so an SD that gets there may not leave. If any ends below `small`, raise the
## small ones, fit once more and keep the better end.
.aghq_nested_from_start <- function(problem, init, floor_sd, small = 0.01) {
  fit <- .aghq_nested_optimise(problem, init, floor_sd)
  if (is.null(fit) || fit$value >= 1e100) return(NULL)
  diagonal <- problem$diagonal
  if (any(fit$par[diagonal] < small)) {
    lifted <- fit$par
    lifted[diagonal] <- pmax(lifted[diagonal], 0.15)
    again <- .aghq_nested_optimise(problem, lifted, floor_sd)
    if (!is.null(again) && again$value < fit$value) fit <- again
  }
  fit
}

## Did the engine's own starts end at the same objective? `values` holds one
## final objective per start, Inf where a start failed. `agree` is NA when one
## start ran or, with no visible disagreement, when some failed: that is no
## evidence. TRUE does not show that no other optimum exists.
.aghq_nested_starts_agree <- function(values, tol = 1e-4) {
  if (!is.numeric(values) || !is.null(dim(values)) || !length(values) ||
      anyNA(values) || any(values == -Inf)) {
    cli::cli_abort(c(
      "Invalid nested AGHQ objective values.",
      ">" = "Supply one finite number per start, using {.code Inf} for a failed start."
    ))
  }
  if (!.aghq_nested_vector(tol, 1L) || tol < 0) {
    cli::cli_abort(c(
      "Invalid nested AGHQ agreement tolerance.",
      ">" = "Set {.arg tol} to one finite nonnegative number."
    ))
  }
  done <- values[is.finite(values)]
  if (length(done) < 2L) return(list(agree = NA, spread = NA_real_))
  spread <- as.double(max(done)) - min(done)
  agree <- if (spread > tol) FALSE else if (length(done) < length(values)) NA else TRUE
  list(agree = agree, spread = spread)
}

.aghq_nested_fit <- function(data, opt, d, k, kernel, control) {
  tol <- control$aghq_grad_tol %||% 1e-4
  start <- opt$par
  problem <- .aghq_nested_problem(data, names(start), d, k, kernel)
  diagonal <- problem$diagonal
  floor_sd <- 1e-6
  warm <- start
  warm[diagonal] <- exp(warm[diagonal])
  starts <- .aghq_nested_starts(problem, warm,
                                !identical(control$aghq_multistart, FALSE))
  fits <- lapply(starts, function(init) .aghq_nested_from_start(problem, init, floor_sd))
  values <- vapply(fits, function(x) if (is.null(x)) Inf else x$value, numeric(1L))
  if (all(!is.finite(values))) return(NULL)
  best <- which.min(values)
  par <- fits[[best]]$par
  value <- values[best]
  counts <- fits[[best]]$counts
  check <- .aghq_nested_certify(problem, par, floor_sd)
  ## The moment gradient differs from the objective's own by a nearly constant
  ## amount near the optimum. Adding that difference removes the bias.
  corrections <- 0L
  ## A non-finite check is a failed check, never an R error.
  passes <- function(check) isTRUE(check$grad_max <= tol) &&
    check$boundary_drop <= 1e-6 && isTRUE(check$mode_residual <= 1e-3)
  while (!passes(check) && is.finite(check$grad_max) && corrections < 6L) {
    corrections <- corrections + 1L
    ## Restart from the better point just found, not from a fixed lift: a
    ## larger lift can fall back to zero past an optimum close to it.
    init <- if (check$boundary_drop > 1e-6) check$better else par
    slope <- if (identical(init, par)) check$gradient else .aghq_nested_central(problem, init)
    moment <- problem$evaluate(init, gradient = TRUE)$gradient
    if (!.aghq_nested_vector(moment, length(init))) break
    shift <- slope - moment
    shift[diagonal[init[diagonal] < 1e-4]] <- 0
    if (any(!is.finite(shift))) break
    again <- .aghq_nested_optimise(problem, init, floor_sd, shift, factr = 10)
    if (is.null(again) || again$value > value + 1e-7) break
    if (max(abs(again$par - par)) == 0) break
    par <- again$par
    value <- again$value
    check <- .aghq_nested_certify(problem, par, floor_sd)
  }
  converged <- passes(check)
  stop_reason <- if (converged) {
    sprintf("converged: central-difference gradient %.2g; %d of %d unique SDs at zero",
            check$grad_max, check$n_boundary, length(diagonal))
  } else {
    sprintf("not converged: central-difference gradient %.2g, boundary drop %.2g, mode residual %.2g",
            check$grad_max, check$boundary_drop, check$mode_residual)
  }
  ## The certificate concerns the k-node objective only. A rule with six more
  ## nodes per dimension shows how far that objective is from the integral.
  finer <- .aghq_nested_problem(data, names(start), d, k + 6L, kernel)
  node_change <- value - finer$evaluate(par)$value
  stored <- par
  stored[diagonal] <- log(pmax(par[diagonal], floor_sd))
  names(stored) <- names(start)
  fn <- function(par) {
    par[diagonal] <- exp(par[diagonal])
    problem$evaluate(par)$value
  }
  opt$par <- stored
  opt$objective <- fn(stored)
  opt$convergence <- if (converged) 0L else 1L
  opt$message <- stop_reason
  opt$evaluations <- counts
  opt$iterations <- NULL
  opt$optimizer_used <- "L-BFGS-B"
  opt$pass_history <- NULL
  opt$passes_requested <- NULL
  opt$passes_accepted <- NULL
  starts_check <- .aghq_nested_starts_agree(values)
  list(opt = opt, fn = fn, info = list(
    used = TRUE, k = as.integer(k), blocks = c("z_B", "s_B"),
    ## Marks every nested route for the methods that read it. No ridge is
    ## applied, so `ridge_tau` is Inf like every other unpenalised fit;
    ## aghq_psi_profile() refuses this route by name.
    route = "nested",
    nested_poisson = TRUE, nested_general = TRUE, kernel = kernel$name, d = d,
    ridge_tau = Inf, penalised = FALSE, n_cells_missing = problem$n_missing,
    optimizer = "L-BFGS-B", converged = converged, stop_reason = stop_reason,
    grad_max = check$grad_max, grad_tol = tol,
    node_change = node_change,
    boundary_drop = check$boundary_drop, n_boundary = check$n_boundary,
    mode_residual = check$mode_residual, corrections = corrections,
    n_starts = length(starts), start_used = best,
    start_objectives = values,
    starts_agree = starts_check$agree, start_spread = starts_check$spread,
    par_shift = max(abs(stored - start)),
    reason = sprintf("nested quadrature: %s, d = %d, k = %d", kernel$name, d, k)))
}
