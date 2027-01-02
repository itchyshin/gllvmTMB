# Internal check for #1739. The NB2 template integrates one standard normal
# per site. At each parameter vector compare the derivative on the final
# (fixed-node) tape with the derivative after adapting the rule again.
# Coordinates are b_fix, signed rank-one loadings, then log(size) in sorted
# group order. The native fit has one size per trait. The lower-level problem
# also accepts the grouped dispersion layout of GLLVModels.aghq_nb2_problem.
.aghq_nb2_problem <- function(data, group = seq_len(data$n_traits)) {
  invalid <- function(what) {
    cli::cli_abort(c(
      "Invalid rank-one NB2 quadrature input.",
      "x" = "{what}",
      ">" = "Supply the original count data, design, offsets and mask with one integer dispersion group per trait."
    ))
  }
  if (!is.list(data) || !.aghq_is_count(data$n_traits) ||
      !.aghq_is_count(data$n_sites)) invalid("Site and trait counts must be positive integers.")
  p <- data$n_traits
  vector_ok <- function(x, n) {
    is.numeric(x) && is.null(dim(x)) && length(x) == n && all(is.finite(x))
  }
  if (!vector_ok(group, p) || any(group != floor(group)))
    invalid("Each trait needs an integer dispersion group.")
  groups <- sort(unique(group))
  n <- length(data$y)
  mask <- data$is_y_observed
  id_ok <- function(x, size) {
    vector_ok(x, n) && all(x >= 0 & x < size & x == floor(x))
  }
  if (!id_ok(data$site_id, data$n_sites) || !id_ok(data$trait_id, p) ||
      !(is.logical(mask) || is.numeric(mask)) || !is.null(dim(mask)) ||
      length(mask) != n || !all(mask %in% 0:1) || !any(mask == 1) ||
      !is.numeric(data$y) || !is.null(dim(data$y)) ||
      !is.numeric(data$offset_vec) || length(data$offset_vec) != n ||
      !is.null(dim(data$offset_vec)) || length(dim(data$X_fix)) != 2L ||
      nrow(data$X_fix) != n) invalid("The long rows, indices, mask and design must agree.")
  use <- which(mask == 1)
  y <- as.numeric(data$y[use])
  off <- data$offset_vec[use]
  X <- as.matrix(data$X_fix[use, , drop = FALSE])
  if (!is.numeric(X) || any(!is.finite(X)) || any(!is.finite(off)) ||
      any(!is.finite(y) | y < 0 | y != floor(y) | y > 2^53))
    invalid("Observed counts must be nonnegative integers with finite predictors.")
  # Empty sites integrate to one. Compress the others in first-seen order,
  # so neither row sorting nor a complete rectangular panel is required.
  id <- data$site_id[use]
  site <- match(id, unique(id))
  trait <- data$trait_id[use] + 1L
  size_id <- match(group[trait], groups)
  by_site <- function(x) rowsum(x, site, reorder = FALSE)
  aggregate_score <- function(beta, lambda, gamma) {
    c(crossprod(X, beta), sum_index(lambda, trait, p),
      sum_index(gamma, size_id, length(groups)))
  }
  sum_index <- function(x, index, n) {
    out <- numeric(n)
    out[unique(index)] <- rowsum(x, index, reorder = FALSE)
    out
  }
  fail <- function() {
    cli::cli_abort(c(
      "The rank-one NB2 quadrature could not resolve the likelihood or its derivatives.",
      ">" = "Check the counts, offsets and parameter scales, then retry with a finite dispersion and moderate loadings."
    ))
  }

  function(par, k, fixed = NULL) {
    b <- ncol(X)
    if (!vector_ok(par, b + p + length(groups)) || !.aghq_is_count(k) || k > 40L)
      invalid("Supply finite coefficients, loadings and log sizes, and an order from 1 to 40.")
    if (!is.null(fixed) &&
        (!is.list(fixed) || !vector_ok(fixed$m, max(site)) ||
         !vector_ok(fixed$H, max(site)) || any(fixed$H <= 0)))
      invalid("The fixed rule needs a mode and positive curvature per observed site.")
    grid <- .gllvmTMB_aghq_grid(1L, k)
    base <- drop(X %*% par[seq_len(b)]) + off
    lambda <- par[b + trait]
    r <- exp(par[b + p + size_id])
    t0 <- base - par[b + p + size_id]
    if (any(!is.finite(t0) | !is.finite(r) | r <= 0)) fail()

    if (is.null(fixed)) {
      # J is the conditional log joint. J_z is strictly decreasing with slope
      # -H <= -1, so zero and J_z(0) bracket the root even at extreme offsets.
      m <- numeric(max(site))
      for (iter in seq_len(80L)) {
        t <- t0 + lambda * m[site]
        a <- stats::plogis(t)
        d <- stats::plogis(-t)
        s <- y * d - r * a
        w <- (y + r) * a * d
        g <- drop(by_site(lambda * s)) - m
        H <- 1 + drop(by_site(lambda^2 * w))
        if (any(!is.finite(g) | !is.finite(H))) fail()
        # At high counts the score can round above tolerance even when the
        # Newton displacement is below the resolution of the current mode.
        if (all(abs(g) < 1e-10 |
                abs(g / H) <= 8 * .Machine$double.eps * (1 + abs(m)))) break
        if (iter == 80L) fail()
        if (iter == 1L) {
          lo <- pmin(0, g)
          hi <- pmax(0, g)
        }
        lo[g > 0] <- m[g > 0]
        hi[g < 0] <- m[g < 0]
        step <- m + g / H
        outside <- step < lo | step > hi
        step[outside] <- (lo[outside] + hi[outside]) / 2
        m <- step
      }
    } else {
      m <- fixed$m
      H <- fixed$H
    }
    shift <- outer(1 / sqrt(H), grid$nodes[, 1])
    z <- m + shift
    t <- t0 + lambda * z[site, , drop = FALSE]
    a_z <- stats::plogis(t)
    d_z <- stats::plogis(-t)
    s_z <- y * d_z - r * a_z
    # log choose(y+r-1,y), and both log probabilities without forming exp(eta).
    soft <- log1p(exp(-abs(t)))
    q <- pmax(t, 0) + soft
    constant <- -lbeta(r, y + 1) - log(r + y)
    ll <- constant - y * (pmax(-t, 0) + soft) - r * q
    # Avoid cancelling log probabilities of order y against log choose
    # for large counts close to their means. Keep the log-scale tails above.
    large <- which(y > 1e5)
    if (length(large)) {
      eta <- base[large] + lambda[large] * z[site[large], , drop = FALSE]
      safe <- abs(eta) < 700
      block <- ll[large, , drop = FALSE]
      block[safe] <- stats::dnbinom(y[large][row(eta)[safe]], size = r[large][row(eta)[safe]],
                                    mu = exp(eta[safe]), log = TRUE)
      ll[large, ] <- block
    }
    log_mass <- by_site(ll) - z^2 / 2
    log_mass <- sweep(log_mass, 2L, grid$logw - log(2 * pi) / 2, "+")
    peak <- apply(log_mass, 1L, max)
    mass <- exp(log_mass - peak)
    norm <- rowSums(mass)
    value <- sum(log(H) / 2 - peak - log(norm))
    if (!is.finite(value)) fail()
    prob <- mass / norm
    weights <- prob[site, , drop = FALSE]

    # d log f / d log r = r * (digamma(r+y) - digamma(r) - q) - s_z.
    # For large sizes, split digamma(x) into log(x) and its remainder.
    # The two log terms combine to log1p(s_z / r). Evaluate log1p(x)-x
    # by series near zero to retain the O(1/r) score at the Poisson limit.
    gamma <- r * (digamma(r + y) - digamma(r) - q) - s_z
    big <- which(r >= 64)
    if (length(big)) {
      R <- r[big]
      frac <- y[big] / (R + y[big])
      # r times the difference of digamma remainders through x^-6.
      d2 <- frac * (2 - frac)
      ratio <- R / (R + y[big])
      remainder <- frac / 2 + d2 / (12 * R) -
        d2 * (1 + ratio^2) / (120 * R^3) +
        d2 * (1 + ratio^2 + ratio^4) / (252 * R^5)
      score <- s_z[big, , drop = FALSE]
      x <- score / R
      part <- log1p(y[big] / R) - q[big, , drop = FALSE]
      near <- abs(x) < 0.5
      part[near] <- log1p(x[near])
      part <- R * part - score
      tiny <- abs(x) < 1e-4
      u <- x[tiny]
      part[tiny] <- -score[tiny] * u * (1 / 2 - u / 3 + u^2 / 4)
      gamma[big, ] <- remainder + part
    }
    frozen <- aggregate_score(rowSums(weights * s_z),
                              rowSums(weights * s_z * z[site, , drop = FALSE]),
                              rowSums(weights * gamma))

    if (any(!is.finite(frozen))) fail()
    if (!is.null(fixed)) return(list(objective = value, gradient = -frozen))

    # z = m + u / sqrt(H). Implicitly dm = partial(J_z) / H.
    # The scale derivative includes the Jacobian, even for the one-node rule.
    Jz <- by_site(lambda * s_z) - z
    V <- w * (d - a)
    Hz <- drop(by_site(lambda^3 * V))
    B <- -rowSums(prob * (1 + shift * Jz)) / (2 * H)
    A <- ((rowSums(prob * Jz) + B * Hz) / H)[site]
    B <- B[site]
    dm_eta <- -A * lambda * w + B * lambda^2 * V
    correction <- aggregate_score(
      dm_eta, m[site] * dm_eta + A * s + 2 * B * lambda * w,
      A * lambda * a * s + B * lambda^2 * a * d * (y - 2 * s))
    if (any(!is.finite(correction))) fail()
    list(objective = value, gradient = -frozen - correction,
         frozen_gradient = -frozen, adaptation = list(m = m, H = H))
  }
}

# Difference the analytic score, re-solving the mode on both sides. Keep the
# asymmetry before averaging as a numerical check independent of node order.
.aghq_nb2_curvature <- function(evaluate, par, k) {
  h <- 1e-5 * pmax(1, abs(par))
  H <- vapply(seq_along(par), function(j) {
    delta <- numeric(length(par))
    delta[j] <- h[j]
    (evaluate(par + delta, k)$gradient - evaluate(par - delta, k)$gradient) /
      (2 * h[j])
  }, numeric(length(par)))
  list(information = (H + t(H)) / 2, asymmetry = max(abs(H - t(H))))
}

# Diagnostic only. A restart estimates a separate candidate, never overwrites
# fit, and uses the same quadrature order and penalties. Native warm starts can
# share a near-infinite size where the log-size score is numerically zero.
.aghq_nb2_information <- function(fit, restart = FALSE) {
  refuse <- function(detail) {
    cli::cli_abort(c(
      "Cannot check the rank-one NB2 information.",
      "x" = "{detail}",
      ">" = "Use an unmodified nbinom2() fit with latent(0 + trait | site, d = 1, unique = FALSE), unit weights and an explicit AGHQ order."
    ))
  }
  if (!is.logical(restart) || length(restart) != 1L || is.na(restart) ||
      !is.null(dim(restart))) refuse("Use restart = TRUE or FALSE.")
  if (!inherits(fit, "gllvmTMB_multi") || !is.list(fit$aghq) ||
      !identical(.aghq_route(fit), "template") ||
      !identical(fit$aghq$blocks, "z_B") || !isTRUE(fit$d_B == 1L) ||
      !is.list(fit$tmb_data) || !is.list(fit$opt))
    refuse("Only the single-axis AGHQ template with z_B alone is supported.")
  info <- fit$aghq
  data <- fit$tmb_data
  par <- fit$opt$par
  k <- info$k
  tau <- info$ridge_tau
  if (!.aghq_is_count(k, 2L) || k > 32L ||
      !is.numeric(tau) || !is.null(dim(tau)) || length(tau) != 1L ||
      !isTRUE(tau > 0) || !is.null(fit$fixed_effect_priors))
    refuse("Use 2 to 32 nodes, no fixed-effect priors and a positive loading prior scale or Inf.")
  n <- length(data$y)
  p <- data$n_traits
  if (!.aghq_is_count(p) || length(data$family_id_vec) != n ||
      length(data$link_id_vec) != n || length(data$weights_i) != n ||
      !isTRUE(all(data$family_id_vec == 5L & data$link_id_vec == 0L &
                  data$weights_i == 1)))
    refuse("All rows must have the NB2 log link and unit weights.")
  evaluate <- .aghq_nb2_problem(data)
  blocks <- c("b_fix", "theta_rr_B", "log_phi_nbinom2")
  if (!identical(names(par), rep(blocks, c(ncol(data$X_fix), p, p))) ||
      any(blocks %in% names(fit$tmb_map)))
    refuse("The design, signed loadings and per-trait log sizes must all be free.")
  loading <- which(names(par) == "theta_rr_B")
  dispersion <- which(names(par) == "log_phi_nbinom2")
  ridge <- is.finite(tau)
  # Rebuild both rules from saved numeric data. A serialised fit may retain
  # the TMB closures but lack the native pointers needed by obj$he().
  penalised <- function(x, order, fixed = NULL) {
    a <- evaluate(x, order, fixed)
    if (ridge) {
      a$objective <- a$objective + sum((x[loading] / tau)^2) / 2
      a$gradient[loading] <- a$gradient[loading] + x[loading] / tau^2
    }
    a
  }
  start <- penalised(par, k)
  expected <- fit$opt$objective
  if (!is.numeric(expected) || length(expected) != 1L ||
      !isTRUE(abs(start$objective - sum((par[loading] / tau)^2) / 2 - expected) < 1e-7))
    refuse("The reconstructed objective disagrees with the stored fit.")
  frozen <- function(x, order) penalised(x, order, start$adaptation)
  original <- list(parameters = par, objective = start$objective,
                   gradient = start$gradient, frozen_gradient = frozen(par, k)$gradient,
                   frozen_information = .aghq_nb2_curvature(frozen, par, k)$information)

  # Reset log sizes to zero (size = 1), never change the fitted design.
  # A lower objective alone cannot certify a stationary point.
  improved <- FALSE
  if (restart) {
    init <- par
    init[dispersion] <- 0
    candidate <- stats::optim(
      init, function(x) penalised(x, k)$objective,
      function(x) penalised(x, k)$gradient, method = "BFGS",
      control = list(reltol = 1e-14, maxit = 400L))
    improved <- candidate$convergence == 0L && candidate$value < start$objective - 1e-7
    if (improved) par <- candidate$par
  }
  centre <- if (improved) penalised(par, k) else start
  coarse <- .aghq_nb2_curvature(penalised, par, k)
  H <- coarse$information
  beta <- colnames(data$X_fix)
  if (is.null(beta) && ncol(data$X_fix)) beta <- paste0("beta.", seq_len(ncol(data$X_fix)))
  labels <- c(beta, paste0("lambda.", seq_len(p)),
              paste0("log_size.", seq_len(p)))
  dimnames(H) <- list(labels, labels)
  names(centre$gradient) <- labels
  traits <- if (!is.null(fit$trait_col)) levels(fit$data[[fit$trait_col]])
  if (length(traits) != p) traits <- as.character(seq_len(p))
  Sigma <- tcrossprod(par[loading])
  dimnames(Sigma) <- list(traits, traits)
  out <- list(original = original, restarted = improved, parameters = par,
              objective = centre$objective, gradient = centre$gradient,
              information = H, Sigma = Sigma,
              size = stats::setNames(exp(par[dispersion]), traits), calibrated = FALSE,
              target = if (ridge) "local_posterior" else "likelihood",
              vcov = NULL, se = NULL, size_se = NULL)
  decline <- function(reason) {
    out$status <- reason
    out
  }
  if (!isTRUE(info$converged)) return(decline("fit_not_converged"))
  stationary <- function(a) {
    g <- max(abs(a$gradient))
    isTRUE(g < info$grad_tol || g / max(1, abs(a$objective)) < info$grad_tol_rel)
  }
  if (!stationary(centre)) return(decline("nonstationary"))
  # An inverse near the Poisson limit can be enormous even with a small score.
  # Require positive curvature above the differencing noise and a stable
  # inverse when eight nodes are added. These checks do not measure coverage.
  eigenvalues <- eigen(H, symmetric = TRUE, only.values = TRUE)$values
  if (min(eigenvalues) <= max(coarse$asymmetry, max(eigenvalues) * 1e-8))
    return(decline("weak_curvature"))
  inv_root <- backsolve(chol(H), diag(length(par)))
  # Also bound the implied Newton displacement in standard-error units.
  displacement <- function(a) sqrt(sum(crossprod(inv_root, a$gradient)^2))
  if (displacement(centre) > 0.01) return(decline("nonstationary"))
  fine <- penalised(par, k + 8L)
  if (!stationary(fine) || displacement(fine) > 0.01 ||
      abs(fine$objective - centre$objective) > 1e-4)
    return(decline("unstable_quadrature"))
  refined <- .aghq_nb2_curvature(penalised, par, k + 8L)
  # Check all linear contrasts in units of the fitted information.
  change <- crossprod(inv_root, (refined$information - H) %*% inv_root)
  out$relative_change <- norm(change, "2")
  if (refined$asymmetry >= min(eigenvalues) || out$relative_change > 1e-3)
    return(decline("unstable_quadrature"))
  out$vcov <- tcrossprod(inv_root)
  dimnames(out$vcov) <- dimnames(H)
  out$se <- sqrt(diag(out$vcov))
  out$size_se <- out$size * out$se[dispersion]
  out$status <- "ok"
  out
}
