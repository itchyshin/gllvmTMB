# Fully constrained ordination (#1246). Internal matrix interface corresponding
# to GLLVModels.jl fit_rrr_gllvm. Y and N are responses by sites, X is sites by
# predictors. The K scores are deterministic X B, with no random effects.
# Example: fit_rrr_gllvm(rbind(c(1, 2, 4), c(4, 2, 1)), matrix(-1:1), K = 1)
#
# Only the product Lambda B' is identified. Internally, C denotes slopes
# in the scaled orthogonal basis Z = (X - centre) P. The returned slopes
# are C P' and the intercept subtracts C P' centre, both in input units.

.rrr_matrix <- function(x) {
  is.matrix(x) && is.numeric(x) && all(dim(x) > 0L) && all(is.finite(x))
}

.rrr_scalar <- function(x) {
  is.numeric(x) && is.null(dim(x)) && length(x) == 1L && is.finite(x)
}

.rrr_labels_differ <- function(a, b) {
  !is.null(a) && !is.null(b) && !identical(a, b)
}

.rrr_design <- function(X) {
  centre <- colMeans(X)
  Xc <- sweep(X, 2L, centre)
  scale <- sqrt(colMeans(Xc^2))
  if (any(!is.finite(scale) | scale == 0) || nrow(X) <= ncol(X)) {
    cli::cli_abort(c(
      "The site design cannot identify all slopes and intercepts.",
      ">" = "Drop constant predictors and use fewer predictors than sites."
    ))
  }
  s <- svd(sweep(Xc, 2L, scale, "/"))
  if (min(s$d) <= sqrt(.Machine$double.eps) * max(s$d)) {
    cli::cli_abort(c(
      "The centred site design has dependent columns.",
      ">" = "Remove redundant predictors from X."
    ))
  }
  list(Z = s$u * sqrt(nrow(X)), centre = centre,
       P = sweep(s$v / scale, 2L, sqrt(nrow(X)) / s$d, "*"))
}

# Match Julia's link guard for response predictions. The direct likelihood
# also bounds the mean away from the edge of its support. Clipped cells have
# zero derivative and cannot certify an interior maximum. The score here
# differentiates the negative log likelihood, so a Newton step subtracts it.
.rrr_mean <- function(eta, binomial) {
  eta <- pmin(pmax(eta, -30), 30)
  if (binomial) stats::plogis(eta) else exp(eta)
}

.rrr_likelihood <- function(eta, Y, N) {
  mu <- .rrr_mean(eta, !is.null(N))
  bounded <- pmax(mu, 1e-12)
  if (is.null(N)) {
    ll <- stats::dpois(Y, bounded, log = TRUE)
    score <- bounded - Y
    weight <- bounded
  } else {
    bounded <- pmin(bounded, 1 - 1e-12)
    ll <- stats::dbinom(Y, N, bounded, log = TRUE)
    score <- N * bounded - Y
    weight <- N * bounded * (1 - bounded)
  }
  clipped <- abs(eta) >= 30 | mu != bounded
  if (!is.null(N)) clipped <- clipped & N > 0
  score[clipped] <- 0
  weight[clipped] <- 0
  list(value = -sum(ll), score = score, weight = weight, clipped = any(clipped))
}

# Local coordinates for both Newton steps and observed information. With V
# the full right singular basis of C, write C = A [I, G] V' at G = 0.
# This removes the arbitrary changes of basis of the two free factors.
# At full rank use the unrestricted slope matrix; at rank zero only beta.
.rrr_chart <- function(C, Z, ll, r) {
  p <- nrow(C)
  q <- ncol(C)
  k <- if (r == min(p, q)) q else r
  V <- if (k && k < q) svd(C, nu = 0L, nv = q)$v else diag(q)
  A <- C %*% V[, seq_len(k), drop = FALSE]
  X <- cbind(1, Z %*% V)
  m <- p * (1L + k)
  df <- m + k * (q - k)
  # Jacobian from (beta, vec(A), vec(G)) to (beta, vec(C V)).
  J <- matrix(0, p * (q + 1L), df)
  J[cbind(seq_len(m), seq_len(m))] <- 1
  if (k && k < q) {
    J[-seq_len(m), -seq_len(m)] <- kronecker(diag(q - k), A)
  }
  info <- matrix(0, df, df)
  for (t in seq_len(p)) {
    idx <- t + p * (0:q)
    active <- c(t + p * (0:k), m + seq_len(df - m))
    D <- J[idx, active, drop = FALSE]
    info[active, active] <- info[active, active] +
      crossprod(D, crossprod(X, ll$weight[t, ] * X) %*% D)
  }
  deriv <- ll$score %*% X
  # For the observed Hessian add the mixed second derivative of A G.
  # The unconstrained slope score need not vanish at a rank-r optimum.
  H <- info
  if (k && k < q) {
    for (j in seq_len(k)) {
      ia <- j * p + seq_len(p)
      ig <- m + j + k * (0:(q - k - 1L))
      H[ia, ig] <- H[ia, ig] + deriv[, (k + 2L):(q + 1L), drop = FALSE]
      H[ig, ia] <- t(H[ia, ig, drop = FALSE])
    }
  }
  list(A = A, V = V, J = J, fisher = info, H = H,
       gradient = drop(crossprod(J, as.vector(deriv))))
}

.rrr_chol <- function(H) {
  tryCatch(chol(H), error = function(e) NULL)
}

# Initialise the slope space from one Fisher scoring step at the null.
# Recompute its basis at every iterate so no fixed choice of anchors can
# exclude the optimal subspace. Fall back to Fisher scoring away from a mode.
.rrr_optim <- function(Y, N, Z, beta, r, iterations, g_tol) {
  p <- nrow(Y)
  q <- ncol(Z)
  C <- matrix(0, p, q)
  ll <- .rrr_likelihood(matrix(beta, p, ncol(Y)), Y, N)
  if (r == 0 || ll$clipped) {
    return(list(beta = beta, C = C, iterations = 0L,
                converged = !ll$clipped, likelihood = ll))
  }
  start <- -(ll$score %*% Z) / rowSums(ll$weight)
  s <- svd(start, nu = r, nv = r)
  C <- tcrossprod(sweep(s$u, 2L, s$d[seq_len(r)], "*"), s$v)
  C <- C / max(1, abs(tcrossprod(C, Z)))
  ll <- .rrr_likelihood(beta + tcrossprod(C, Z), Y, N)
  converged <- FALSE
  step <- 0L
  repeat {
    chart <- .rrr_chart(C, Z, ll, r)
    grad <- chart$gradient
    R <- .rrr_chol(chart$H)
    observed <- !is.null(R)
    if (!observed) R <- .rrr_chol(chart$fisher)
    if (is.null(R)) break
    delta <- -backsolve(R, forwardsolve(t(R), grad))
    # Under separation the score approaches zero but the Newton step
    # stays large. Do not certify a point on that path as a finite MLE.
    if (any(!is.finite(delta))) break
    if (max(abs(grad)) <= g_tol && max(abs(delta)) <= sqrt(g_tol)) {
      converged <- observed && !ll$clipped
      break
    }
    if (step >= iterations) break
    k <- ncol(chart$A)
    m <- p * (k + 1L)
    rate <- 1
    repeat {
      b <- beta + rate * delta[seq_len(p)]
      A <- chart$A + rate * matrix(delta[p + seq_len(p * k)], p, k)
      G <- matrix(rate * delta[-seq_len(m)], k, q - k)
      candidate <- tcrossprod(cbind(A, A %*% G), chart$V)
      trial <- .rrr_likelihood(b + tcrossprod(candidate, Z), Y, N)
      if (is.finite(trial$value) &&
          trial$value <= ll$value + 1e-4 * rate * sum(grad * delta)) break
      rate <- rate / 2
      if (rate < .Machine$double.eps) break
    }
    if (rate < .Machine$double.eps) break
    C <- candidate
    beta <- b
    ll <- trial
    step <- step + 1L
  }
  list(beta = beta, C = C, iterations = step, converged = converged, likelihood = ll)
}

# Fit complete Poisson counts or binomial successes out of N trials.
# The log likelihood includes all normalising constants. Check converged
# before using the point estimates. A local optimum need not be global.
fit_rrr_gllvm <- function(Y, X, K, family = stats::poisson(), N = NULL,
                          mask = NULL, iterations = 500L, g_tol = 1e-5) {
  if (!is.null(mask) || !.rrr_matrix(Y) || any(Y < 0 | Y != floor(Y))) {
    cli::cli_abort(c(
      "Reduced-rank regression needs a complete response matrix.",
      ">" = "Pass non-negative whole counts in Y, one row per response, without a mask."
    ))
  }
  if (!.rrr_matrix(X) || nrow(X) != ncol(Y)) {
    cli::cli_abort(c(
      "X must be a finite numeric matrix with one row per site.",
      ">" = "Supply the rows of X in the same order as the columns of Y."
    ))
  }
  if (.rrr_labels_differ(rownames(X), colnames(Y))) {
    cli::cli_abort(c("Site labels in X and Y disagree.",
                     ">" = "Order the rows of X to match the columns of Y."))
  }
  p <- nrow(Y)
  q <- ncol(X)
  if (!.rrr_scalar(K) || K != floor(K) || K < 0 || K > p) {
    cli::cli_abort(c("K is outside the range of available axes.",
                     ">" = "Choose a whole number from 0 to {p}."))
  }
  if (!.rrr_scalar(iterations) || iterations < 1 || iterations != floor(iterations) ||
      iterations > .Machine$integer.max || !.rrr_scalar(g_tol) || g_tol <= 0) {
    cli::cli_abort(c("Invalid optimisation controls.",
                     ">" = "Use a positive integer for iterations and a positive finite g_tol."))
  }
  bin <- inherits(family, "family") && identical(family$family, "binomial") &&
    identical(family$link, "logit")
  if (!bin && !(inherits(family, "family") && identical(family$family, "poisson") &&
                identical(family$link, "log"))) {
    cli::cli_abort(c("Unsupported family or link for reduced-rank regression.",
                     ">" = "Use poisson() with a log link or binomial() with a logit link."))
  }
  if (bin && is.null(N)) N <- matrix(1, p, ncol(Y))
  if (!is.null(N) && (!bin || !.rrr_matrix(N) || !identical(dim(N), dim(Y)) ||
                      any(N != floor(N) | N < Y))) {
    cli::cli_abort(c(
      "N must give the binomial trial count for each response and site.",
      ">" = "Use whole numbers at least as large as Y in the same shape, or omit N for Poisson."
    ))
  }
  if (bin && (.rrr_labels_differ(rownames(N), rownames(Y)) ||
              .rrr_labels_differ(colnames(N), colnames(Y)) ||
              .rrr_labels_differ(colnames(N), rownames(X)))) {
    cli::cli_abort(c("Trial count labels disagree with the data.",
                     ">" = "Order N by the response and site labels in Y and X."))
  }
  if (any(rowSums(Y) == 0) || (bin && any(rowSums(N - Y) == 0))) {
    cli::cli_abort(c(
      "At least one response has no finite intercept estimate.",
      ">" = "Check for all-zero counts or binomial responses with no failures."
    ))
  }
  design <- if (K == 0) {
    list(Z = X, centre = numeric(q))
  } else {
    .rrr_design(X)
  }
  beta <- if (bin) log(rowSums(Y) / rowSums(N - Y)) else log(rowMeans(Y))
  r <- min(K, q)
  opt <- .rrr_optim(Y, N, design$Z, beta, r, iterations, g_tol)
  # Use a deterministic factorisation. As in Julia, K > q cannot increase
  # the rank or degrees of freedom. Pad the redundant axes with zeros.
  L <- matrix(0, p, K, dimnames = list(rownames(Y), NULL))
  B <- matrix(0, q, K, dimnames = list(colnames(X), NULL))
  if (r > 0L) {
    s <- svd(opt$C, nu = r, nv = r)
    L[, seq_len(r)] <- sweep(s$u, 2L, s$d[seq_len(r)], "*")
    B[, seq_len(r)] <- design$P %*% s$v
  }
  slopes <- tcrossprod(L, B)
  intercept <- opt$beta - drop(slopes %*% design$centre)
  names(intercept) <- rownames(Y)
  structure(list(
    beta = intercept, Lambda = L, B = B, slopes = slopes, family = family,
    loglik = -opt$likelihood$value, df = p + r * (p + q - r),
    converged = opt$converged, iterations = opt$iterations,
    design = design, C = opt$C, score = opt$likelihood$score, weight = opt$likelihood$weight
  ), class = "gllvmTMB_rrr")
}

# Return sites by axes for scores, responses by sites otherwise. As in
# Julia, the binomial mean is a probability even for grouped trials.
predict_rrr <- function(fit, X, type = "response") {
  if (!inherits(fit, "gllvmTMB_rrr") || !.rrr_matrix(X) ||
      ncol(X) != nrow(fit$B) || .rrr_labels_differ(colnames(X), rownames(fit$B))) {
    cli::cli_abort(c("The fit and prediction matrix do not match.",
                     ">" = "Pass a fit_rrr_gllvm() result and finite X in the fitted column order."))
  }
  if (!is.character(type) || length(type) != 1L ||
      !type %in% c("scores", "link", "response", "mean")) {
    cli::cli_abort(c("Unknown reduced-rank prediction type.",
                     ">" = "Choose 'scores', 'link', 'response' or 'mean'."))
  }
  scores <- X %*% fit$B
  if (type == "scores") return(scores)
  eta <- fit$beta + tcrossprod(fit$Lambda, scores)
  if (type == "link") return(eta)
  .rrr_mean(eta, fit$family$family == "binomial")
}

# Wald intervals for identifiable effects only. The intercept depends on
# the slopes after undoing centring, so transform the full joint covariance.
confint_rrr <- function(fit, level = 0.95) {
  if (!inherits(fit, "gllvmTMB_rrr") || !isTRUE(fit$converged)) {
    cli::cli_abort(c("Intervals need a converged reduced-rank fit.",
                     ">" = "Check the response range and try a smaller K in fit_rrr_gllvm()."))
  }
  if (!.rrr_scalar(level) || level <= 0 || level >= 1) {
    cli::cli_abort(c("Invalid confidence level.",
                     ">" = "Set level to a number between 0 and 1, such as 0.95."))
  }
  p <- nrow(fit$C)
  q <- ncol(fit$C)
  r <- min(ncol(fit$Lambda), q)
  estimate <- unname(fit$beta)
  terms <- "(Intercept)"
  if (r == 0) {
    se <- 1 / sqrt(rowSums(fit$weight))
  } else {
    chart <- .rrr_chart(fit$C, fit$design$Z, fit, r)
    R <- .rrr_chol(chart$H)
    if (is.null(R) || rcond(chart$H) <= sqrt(.Machine$double.eps)) {
      cli::cli_abort(c("The reduced-rank information matrix is singular or poorly conditioned.",
                       ">" = "Check for redundant predictors or try a smaller K."))
    }
    P <- fit$design$P %*% chart$V
    back <- rbind(c(1, -drop(fit$design$centre %*% P)), cbind(0, P))
    J <- kronecker(back, diag(p)) %*% chart$J
    se <- sqrt(colSums(forwardsolve(t(R), t(J))^2))
    estimate <- c(estimate, fit$slopes)
    terms <- c(terms, if (is.null(rownames(fit$B))) paste0("x", seq_len(q)) else rownames(fit$B))
  }
  half <- stats::qnorm((1 - level) / 2, lower.tail = FALSE) * se
  data.frame(
    response = rep(if (is.null(names(fit$beta))) seq_len(p) else names(fit$beta), length(terms)),
    term = rep(terms, each = p),
    estimate = estimate, std.error = se, conf.low = estimate - half, conf.high = estimate + half
  )
}
