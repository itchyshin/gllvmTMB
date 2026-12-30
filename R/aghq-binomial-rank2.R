# Conditional on one site's observed cells. For weights w proportional to
# exp(-loss), d E[t] = E[dt] - E[(t - E[t]) d loss]. The node transform's
# log determinant cancels in the ratio, but the nodes themselves still move.
.aghq_rank2_site_moments <- function(z, eta, weight, residual, targets, reverse) {
  e <- eta[, targets, drop = FALSE]
  success <- stats::plogis(e)
  failure <- stats::plogis(-e)
  variance <- success * failure
  # Centre on the smaller tail so a probability that rounds to one still
  # has the variance and derivative of its representable complement.
  upper <- as.vector(crossprod(weight, success)) > .5
  success[, upper] <- -failure[, upper, drop = FALSE]
  values <- cbind(z, success)
  mu <- as.vector(crossprod(weight, values))
  centred <- sweep(values, 2L, mu, "-")
  mu[2L + which(upper)] <- 1 + mu[2L + which(upper)]
  jac <- matrix(0, ncol(values), 3L * ncol(eta) - 1L)
  for (j in seq_len(ncol(values))) {
    adj <- -weight * centred[, j]
    de <- adj * residual
    dz <- adj * z
    if (j <= 2L) {
      dz[, j] <- dz[, j] + weight
    } else {
      t <- targets[j - 2L]
      de[, t] <- de[, t] + weight * variance[, j - 2L]
    }
    g <- reverse(de, dz, 0)
    # GLLVModels.pack_lambda orders both diagonals before the strict lower
    # entries, column by column. The intercept shifts the site's base.
    jac[j, ] <- c(g$base, diag(g$L), g$L[lower.tri(g$L)])
  }
  list(mean = mu, noise = as.vector(crossprod(weight, variance)),
       covariance = crossprod(centred, weight * centred), jacobian = jac)
}

# Internal #1739 diagnostic for rank-two logit models without unique effects.
# base = trait intercepts plus fixed offsets. Rows are sites. The mask selects
# observations, with a future trial count and a finite base at every held-out
# cell. The joint order is two scores per affected site, then probabilities
# in site/trait order. vcov, when supplied, is for the intercepts and packed
# loadings on their natural scale. This is first-order propagation of the
# conditional means only. No fitted-parameter covariance is inferred here.
.aghq_binomial_rank2_predict <- function(Y, base, L, grid, trials = NULL,
                                         mask = !is.na(Y), vcov = NULL) {
  matches <- function(x) is.matrix(x) && identical(dim(x), dim(Y))
  if (!is.matrix(Y) || !(is.numeric(Y) || is.logical(Y)) || is.factor(Y) ||
      nrow(Y) < 1L || ncol(Y) < 2L || !matches(mask) || !is.logical(mask) ||
      anyNA(mask) || all(mask)) {
    cli::cli_abort(c(
      "Binomial prediction needs at least one held-out cell.",
      ">" = "Supply a site-by-trait response matrix and a matching logical mask with FALSE for each prediction."
    ))
  }
  p <- ncol(Y)
  if (is.null(trials)) trials <- matrix(1, nrow(Y), p)
  if (!matches(trials) || !is.numeric(trials) || any(!is.finite(trials)) ||
      any(trials < 0 | trials != floor(trials) | trials > 2^53) ||
      any(trials[!mask] == 0) || any(!is.finite(Y[mask])) ||
      any(Y[mask] < 0 | Y[mask] > trials[mask] | Y[mask] != floor(Y[mask]))) {
    cli::cli_abort(c(
      "Invalid observed counts or future binomial trials.",
      ">" = "Supply whole successes between zero and trials, with a positive trial count for each held-out cell."
    ))
  }
  if (!matches(base) || !is.numeric(base) || any(!is.finite(base)) ||
      !is.matrix(L) || !is.numeric(L) || !identical(dim(L), c(p, 2L)) ||
      any(!is.finite(L)) || L[1L, 2L] != 0) {
    cli::cli_abort(c(
      "Invalid predictors or rank-two loadings.",
      ">" = "Supply finite base values for all cells and a two-column lower triangular loading matrix."
    ))
  }
  d <- 3L * p - 1L
  if (!is.null(vcov)) {
    if (!is.matrix(vcov) || !is.numeric(vcov) || !identical(dim(vcov), c(d, d)) ||
        any(!is.finite(vcov)) || !isSymmetric(unname(vcov)) ||
        min(eigen(vcov, symmetric = TRUE, only.values = TRUE)$values) <
          -100 * .Machine$double.eps * max(abs(vcov))) {
      cli::cli_abort(c(
        "Invalid parameter covariance for rank-two prediction.",
        ">" = "Supply a symmetric positive semidefinite {d} by {d} matrix in intercept, diagonal, then strict lower column order, or omit vcov."
      ))
    }
  }

  # Only the sites with predictions need evaluating. Independent site
  # posteriors become correlated through the same estimated parameters.
  where <- which(t(!mask), arr.ind = TRUE, useNames = FALSE)
  index <- data.frame(site = where[, 2L], trait = where[, 1L])
  sites <- unique(index$site)
  ns <- length(sites)
  nt <- nrow(index)
  size <- trials[cbind(index$site, index$trait)]
  trials[!mask] <- 0
  Y[!mask] <- 0
  scores <- matrix(0, ns, 2L)
  probability <- sampling <- numeric(nt)
  joint <- 2L * ns + nt
  conditional <- matrix(0, joint, joint)
  jacobian <- matrix(0, joint, d)
  for (i in seq_along(sites)) {
    s <- sites[i]
    j <- which(index$site == s)
    row <- c(2L * i - 1:0, 2L * ns + j)
    a <- .aghq_binary_eval(Y[s, , drop = FALSE], base[s, , drop = FALSE], L, grid,
                           trials = trials[s, , drop = FALSE], targets = index$trait[j])
    scores[i, ] <- a$mean[1:2]
    probability[j] <- a$mean[-(1:2)]
    sampling[j] <- size[j] * a$noise
    conditional[row, row] <- a$covariance
    jacobian[row, ] <- a$jacobian
  }
  parameter <- NULL
  total <- conditional
  if (!is.null(vcov)) {
    parameter <- tcrossprod(jacobian %*% vcov, jacobian)
    total <- total + parameter
  }
  # At fixed parameters Var(Y*) = diag(N E[p(1-p)]) + diag(N) Var(p) diag(N).
  # With vcov, count adds first-order error in the predicted mean, holding
  # the conditional variance fixed. This does not integrate over parameters.
  at <- 2L * ns + seq_len(nt)
  count <- outer(as.numeric(size), as.numeric(size)) * total[at, at, drop = FALSE]
  diag(count) <- diag(count) + sampling
  if (any(!is.finite(total)) || any(!is.finite(count))) {
    cli::cli_abort(c(
      "The propagated covariance is non-finite.",
      ">" = "Check the scale of the trial counts and parameter covariance."
    ))
  }
  list(sites = sites, score = scores, index = index, probability = probability,
       expected = size * probability, jacobian = jacobian, conditional = conditional,
       parameter = parameter, total = total, sampling = sampling, count = count)
}
