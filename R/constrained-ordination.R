# Internal concurrent ordination (#1246). GLLVModels.jl 75a7a9e1 calls
# this model both "constrained" and "concurrent". Unlike deterministic
# reduced-rank regression, z_s = B' x_s + u_s has u_s ~ N(0, I).
# Y and N are response by site, X is site by predictor, B is q by K.
# The same p by K Lambda maps both parts of z_s to the response scale
# of the linear predictor. There is no additional diagonal variance.

.co_scalar <- function(x, integer = FALSE) {
  is.numeric(x) && is.null(dim(x)) && length(x) == 1L && is.finite(x) &&
    x > 0 && (!integer || (x == floor(x) && x <= .Machine$integer.max))
}

.co_matrix <- function(x) {
  is.matrix(x) && is.numeric(x) && length(x) > 0L && all(is.finite(x))
}

.co_data <- function(Y, X, family, K, N, newton_maxiter, newton_tol) {
  if (!.co_matrix(Y) || !.co_matrix(X) || nrow(X) != ncol(Y)) {
    cli::cli_abort(c(
      "Concurrent ordination needs complete numeric Y and X matrices.",
      ">" = "Pass responses by site in Y and one row per site in X."
    ))
  }
  if (!.co_scalar(K, TRUE) || K > nrow(Y) ||
      !.co_scalar(newton_maxiter, TRUE) || !.co_scalar(newton_tol)) {
    cli::cli_abort(c(
      "Invalid latent rank or site solver controls.",
      ">" = "Use integer K from 1 to nrow(Y), positive integer newton_maxiter and positive newton_tol."
    ))
  }
  if (!is.character(family) || length(family) != 1L || !is.null(dim(family)) ||
      !family %in% c("poisson", "binomial", "nbinom2", "gamma", "beta")) {
    cli::cli_abort(c(
      "Unsupported concurrent ordination family.",
      ">" = "Choose poisson, binomial, nbinom2, gamma or beta with its default link."
    ))
  }
  if (family == "binomial" && is.null(N)) N <- matrix(1, nrow(Y), ncol(Y))
  if (!is.null(N) && (family != "binomial" || !.co_matrix(N) ||
      !identical(dim(N), dim(Y)) || any(N < 1 | N != floor(N)))) {
    cli::cli_abort(c(
      "Trial counts do not match the response.",
      ">" = "Pass N only for binomial data as positive integers in the same layout as Y."
    ))
  }
  compatible <- function(a, b) is.null(a) || is.null(b) || identical(a, b)
  if (!compatible(colnames(Y), rownames(X)) ||
      !compatible(colnames(Y), colnames(N)) ||
      !compatible(rownames(Y), rownames(N)) ||
      !compatible(rownames(X), colnames(N))) {
    cli::cli_abort(c(
      "Response or site labels disagree.",
      ">" = "Reorder X and N to match the sites and responses in Y."
    ))
  }
  if (switch(family,
    gamma = any(Y <= 0),
    beta = any(Y <= 0 | Y >= 1),
    any(Y < 0 | Y != floor(Y)) || (family == "binomial" && any(Y > N))
  )) {
    cli::cli_abort(c(
      "Y contains values outside the {family} response range.",
      ">" = "Use nonnegative integer counts, successes up to N, positive Gamma values or beta values inside (0, 1)."
    ))
  }
  p <- nrow(Y)
  # Julia pack_lambda order: signed diagonal, then columns below it.
  index <- matrix(seq_len(p * K), p, K)
  free <- c(diag(index), index[lower.tri(index)])
  list(Y = unname(Y), X = unname(X), N = unname(N), family = family,
       K = K, p = p, q = ncol(X), free = free, responses = rownames(Y),
       sites = if (is.null(colnames(Y))) rownames(X) else colnames(Y),
       maxiter = newton_maxiter, tol = newton_tol,
       disp = switch(family, nbinom2 = 10, gamma = 2, beta = 10, NULL))
}

# Per-cell log density, score s and OBSERVED information w with respect
# to eta. At the mode also return w_eta, and the three partial derivatives
# of (log density, s, w) with respect to log dispersion. Dispersion is
# NB2 size, Gamma shape or beta precision, shared across responses.
.co_cells <- function(d, eta, dispersion, derivatives = FALSE) {
  y <- d$Y
  r <- dispersion
  # Match the bounds in Julia's offset kernel. Keep the derivative of
  # the inverse link separate from the bounded mean. Analytic outer
  # scores are valid only in the interior, never on a clipped plateau.
  if (derivatives && any(abs(eta) >= 30)) return(NULL)
  eta <- pmin(pmax(eta, -30), 30)
  if (d$family == "binomial") {
    prob <- stats::plogis(eta)
    mu <- pmin(pmax(prob, 1e-12), 1 - 1e-12)
    if (derivatives && any(prob != mu)) return(NULL)
    h <- prob * (1 - prob)
    ratio <- h / (mu * (1 - mu))
    w <- d$N * h * ratio
    return(list(ll = stats::dbinom(y, d$N, mu, log = TRUE),
                s = (y - d$N * mu) * ratio, w = w, w_eta = w * (1 - 2 * mu)))
  }
  if (d$family == "beta") {
    y <- pmin(pmax(y, 1e-12), 1 - 1e-12)
    prob <- stats::plogis(eta)
    mu <- pmin(pmax(prob, 1e-6), 1 - 1e-6)
    if (derivatives && any(prob != mu)) return(NULL)
    h <- prob * (1 - prob)
    g <- 1 - 2 * mu
    a <- r * mu
    b <- r * (1 - mu)
    da <- digamma(a)
    db <- digamma(b)
    ta <- trigamma(a)
    tb <- trigamma(b)
    s <- r * h * (stats::qlogis(y) - da + db)
    fisher <- (r * h)^2 * (ta + tb)
    w <- fisher - s * g
    cell <- list(ll = stats::dbeta(y, a, b, log = TRUE), s = s, w = w,
                 fisher = fisher)
    if (derivatives) {
      ua <- psigamma(a, 2)
      ub <- psigamma(b, 2)
      cell$w_eta <- (2 * fisher + w) * g + (r * h)^3 * (ua - ub) + 2 * h * s
      cell$ll_d <- a * (log(y) - da) + b * (log1p(-y) - db) + r * digamma(r)
      cell$s_d <- s - r * h * (a * ta - b * tb)
      cell$w_d <- 2 * fisher + (r * h)^2 * (a * ua + b * ub) - g * cell$s_d
    }
    return(cell)
  }
  me <- exp(eta)
  mu <- pmax(me, 1e-12)
  if (derivatives && any(me != mu)) return(NULL)
  ratio <- me / mu
  if (d$family == "poisson") {
    return(list(ll = stats::dpois(y, mu, log = TRUE), s = (y - mu) * ratio,
                w = me * ratio, w_eta = mu))
  }
  if (d$family == "gamma") {
    w <- r * y / mu
    s <- w - r
    cell <- list(ll = stats::dgamma(y, shape = r, rate = r / mu, log = TRUE),
                 s = s * ratio, w = w, w_eta = -w)
    if (derivatives) {
      cell$ll_d <- r * (log(r) - digamma(r) + log(y) - eta) - s
      cell$s_d <- s
      cell$w_d <- w
    }
    return(cell)
  }
  f <- mu / (r + mu)
  s <- (y - mu) / (1 + mu / r)
  w <- mu * (1 + y / r) / (1 + mu / r)^2
  cell <- list(ll = stats::dnbinom(y, size = r, mu = mu, log = TRUE),
               s = s * ratio, w = w, w_eta = w * (1 - 2 * f))
  if (derivatives) {
    cell$ll_d <- r * (digamma(y + r) - digamma(r) - log1p(mu / r)) - s
    cell$s_d <- s * f
    cell$w_d <- w * (2 * f - y / (r + y))
  }
  cell
}

# Solve H_s x_s = rhs_s for all sites, H_s = I + Lambda' W_s Lambda.
# The scalar case needs no per-site R loop. At the mode keep the factors
# for the determinant and its derivatives, including the mode's movement.
.co_solve <- function(L, w, rhs, final = FALSE) {
  K <- ncol(L)
  n <- ncol(w)
  if (K == 1L) {
    h <- 1 + crossprod(L^2, w)
    if (any(!is.finite(h) | h <= 0)) return(NULL)
    if (!final) return(rhs / h)
    return(list(logdet = sum(log(h)), leverage = L^2 %*% (1 / h),
                direct = matrix(rowSums(w * (L %*% (1 / h)))),
                solve = function(b) b / h))
  }
  out <- matrix(0, K, n)
  if (final) {
    Hinv <- vector("list", n)
    logdet <- 0
    leverage <- matrix(0, nrow(L), n)
    direct <- matrix(0, nrow(L), K)
  }
  for (i in seq_len(n)) {
    H <- diag(K) + crossprod(L, w[, i] * L)
    R <- tryCatch(chol(H), error = function(e) NULL)
    if (is.null(R) || any(!is.finite(R))) return(NULL)
    if (final) {
      logdet <- logdet + 2 * sum(log(diag(R)))
      Hinv[[i]] <- chol2inv(R)
      A <- L %*% Hinv[[i]]
      leverage[, i] <- rowSums(A * L)
      direct <- direct + w[, i] * A
    } else {
      out[, i] <- backsolve(R, forwardsolve(t(R), rhs[, i]))
    }
  }
  if (!final) return(out)
  list(logdet = logdet, leverage = leverage, direct = direct,
       solve = function(b) {
         for (i in seq_len(n)) out[, i] <- Hinv[[i]] %*% b[, i]
         out
       })
}

# Damped Newton updates are accepted separately at each site. The last
# *undamped* step must be small. An unfinished solve is never a likelihood.
.co_modes <- function(d, L, offset, dispersion) {
  u <- matrix(0, d$K, ncol(offset))
  for (iter in seq_len(d$maxiter)) {
    a <- .co_cells(d, offset + L %*% u, dispersion)
    if (!all(is.finite(a$ll)) || !all(is.finite(a$s)) ||
        !all(is.finite(a$w))) return(NULL)
    score <- crossprod(L, a$s) - u
    step <- .co_solve(L, a$w, score)
    if (is.null(step) && !is.null(a$fisher)) {
      step <- .co_solve(L, a$fisher, score)
    }
    if (is.null(step) || any(!is.finite(step))) return(NULL)
    if (max(abs(step)) < d$tol) return(u + step)
    # Near the solution the change in log density can round to zero.
    check <- colSums(step^2) > 1e-6 * (1 + colSums(u^2))
    if (any(check)) {
      old <- colSums(a$ll) - colSums(u^2) / 2
      for (half in 0:30) {
        trial <- u + step
        ll <- .co_cells(d, offset + L %*% trial, dispersion)$ll
        new <- colSums(ll) - colSums(trial^2) / 2
        check <- check & (!is.finite(new) | new < old)
        if (!any(check)) break
        if (half == 30L) return(NULL)
        step[, check] <- step[, check, drop = FALSE] / 2
      }
    }
    u <- u + step
  }
  NULL
}

.co_unpack <- function(d, par) {
  L <- matrix(0, d$p, d$K)
  L[d$free] <- par[d$p + seq_along(d$free)]
  j <- d$p + length(d$free)
  B <- matrix(par[j + seq_len(d$q * d$K)], d$q, d$K)
  list(beta = par[seq_len(d$p)], Lambda = L, B = B,
       dispersion = if (is.null(d$disp)) NaN else exp(par[length(par)]))
}

.co_eval <- function(d, par, gradient = TRUE) {
  if (any(!is.finite(par))) return(NULL)
  a <- .co_unpack(d, par)
  if (!is.null(d$disp) && !.co_scalar(a$dispersion)) return(NULL)
  L <- a$Lambda
  Z <- crossprod(a$B, t(d$X))
  offset <- a$beta + L %*% Z
  if (any(!is.finite(offset))) return(NULL)
  u <- .co_modes(d, L, offset, a$dispersion)
  if (is.null(u)) return(NULL)
  cell <- .co_cells(d, offset + L %*% u, a$dispersion, derivatives = gradient)
  if (is.null(cell)) return(NULL)
  H <- .co_solve(L, cell$w, NULL, final = TRUE)
  if (is.null(H)) return(NULL)
  ll <- sum(cell$ll) - (sum(u^2) + H$logdet) / 2
  if (!is.finite(ll)) return(NULL)
  if (!gradient) return(list(loglik = ll))

  # Implicit differentiation of Lambda' s - u = 0. With
  # t = diag(Lambda H^-1 Lambda') * dw/deta, c = H^-1 Lambda' t,
  # the log determinant corrects the fixed-offset score by
  # -(t - W Lambda c)/2. Lambda also enters H and the mode equation
  # directly. The prior and Gaussian integration constants cancel.
  t_eta <- H$leverage * cell$w_eta
  correction <- H$solve(crossprod(L, t_eta))
  lc <- L %*% correction
  v <- cell$s - (t_eta - cell$w * lc) / 2
  grad_L <- tcrossprod(v, Z + u) - H$direct - tcrossprod(cell$s, correction) / 2
  grad_B <- crossprod(d$X, crossprod(v, L))
  grad_d <- if (!is.null(d$disp)) {
    sum(cell$ll_d - (H$leverage * cell$w_d + cell$s_d * lc) / 2)
  }
  grad <- c(rowSums(v), grad_L[d$free], grad_B, grad_d)
  if (any(!is.finite(grad))) return(NULL)
  list(loglik = ll, gradient = grad, modes = u)
}

.co_checked <- function(result) {
  if (is.null(result)) {
    cli::cli_abort(c(
      "A site mode, its curvature or an interior score could not be resolved.",
      ">" = "Check response scales, reduce K or increase newton_maxiter before refitting."
    ))
  }
  result
}

# Evaluate a fixed parameter vector independently of initialisation and
# optimisation. Orthogonal changes of basis are allowed here.
constrained_marginal_loglik_laplace <- function(Y, X, beta, Lambda, B, family,
                                               N = NULL, dispersion = NULL,
                                               newton_maxiter = 100L, newton_tol = 1e-9) {
  if (!.co_matrix(Lambda) || !.co_matrix(B) || !is.numeric(beta) ||
      !is.null(dim(beta)) || !all(is.finite(beta))) {
    cli::cli_abort(c(
      "Invalid concurrent ordination coefficients.",
      ">" = "Supply a finite beta vector and finite numeric Lambda and B matrices."
    ))
  }
  d <- .co_data(Y, X, family, ncol(Lambda), N, newton_maxiter, newton_tol)
  if (length(beta) != d$p || nrow(Lambda) != d$p ||
      nrow(B) != d$q || ncol(B) != d$K ||
      (if (is.null(d$disp)) !is.null(dispersion) else !.co_scalar(dispersion))) {
    cli::cli_abort(c(
      "Coefficient dimensions or dispersion do not match the model.",
      ">" = "Use p intercepts, p by K loadings, q by K slopes and one positive dispersion only for NB2, Gamma or beta."
    ))
  }
  d$free <- seq_along(Lambda)
  par <- c(beta, Lambda, B, if (!is.null(d$disp)) log(dispersion))
  .co_checked(.co_eval(d, par, gradient = FALSE))$loglik
}

.co_start <- function(d) {
  z <- switch(d$family,
    binomial = stats::qlogis((d$Y + 0.5) / (d$N + 1)),
    beta = stats::qlogis(pmin(pmax(d$Y, 1e-6), 1 - 1e-6)),
    gamma = log(pmax(d$Y, 1e-6)),
    log(d$Y + 0.5)
  )
  beta <- rowMeans(z)
  f <- svd(z - beta, nu = d$K, nv = 0)
  if (f$d[d$K] <= max(1, f$d[1]) * .Machine$double.eps * max(dim(z))) {
    cli::cli_abort(c(
      "The centred response matrix has insufficient rank to initialise every latent axis.",
      ">" = "Reduce K or remove constant and redundant responses."
    ))
  }
  L <- sweep(f$u, 2L, f$d[seq_len(d$K)] / sqrt(ncol(z)), "*")
  # L' = Q R implies L L' = R' R. Rotate before packing so even an
  # axis concentrated above the diagonal retains its variance. No pivot
  # is allowed here because the columns of L' are the responses.
  if (d$K > 1) L <- t(qr.R(qr(t(L), tol = 0)))
  c(beta, L[d$free], numeric(d$q * d$K), if (!is.null(d$disp)) log(d$disp))
}

# The intercept shift involves BOTH Lambda and B. Transform the joint
# uncertainty the same way when computing intervals.
.co_original <- function(d, par) {
  a <- .co_unpack(d, par)
  B <- a$B / d$scale
  beta <- a$beta - drop(a$Lambda %*% crossprod(B, d$centre))
  c(beta, a$Lambda[d$free], B, if (!is.null(d$disp)) log(a$dispersion))
}

# Differentiate the analytic score, re-solving the modes on both sides.
# A vanishing loading paired with diverging B can give positive but
# numerically singular curvature, even on the standardised design.
.co_information <- function(d, par) {
  m <- length(par)
  H <- matrix(0, m, m)
  for (i in seq_len(m)) {
    delta <- numeric(m)
    delta[i] <- .Machine$double.eps^(1 / 3) * max(1, abs(par[i]))
    lo <- .co_eval(d, par - delta)
    hi <- .co_eval(d, par + delta)
    if (is.null(lo) || is.null(hi)) return(NULL)
    H[, i] <- (lo$gradient - hi$gradient) / (2 * delta[i])
  }
  H <- (H + t(H)) / 2
  if (!all(is.finite(H)) || rcond(H) < .Machine$double.eps^0.75) return(NULL)
  tryCatch(chol(H), error = function(e) NULL)
}

fit_constrained_gllvm <- function(Y, X, family, K, N = NULL,
                                  iterations = 500L, g_tol = 1e-5,
                                  newton_maxiter = 100L, newton_tol = 1e-9,
                                  mask = NULL) {
  if (!is.null(mask)) {
    cli::cli_abort(c(
      "Concurrent ordination does not support masked cells.",
      ">" = "Pass a complete response matrix and omit mask."
    ))
  }
  d <- .co_data(Y, X, family, K, N, newton_maxiter, newton_tol)
  if (!.co_scalar(iterations, TRUE) || !.co_scalar(g_tol)) {
    cli::cli_abort(c(
      "Invalid optimisation controls.",
      ">" = "Use positive integer iterations and a positive g_tol."
    ))
  }
  if (family %in% c("poisson", "nbinom2", "binomial") &&
      (any(rowSums(Y) == 0) || (family == "binomial" && any(rowSums(d$N - Y) == 0)))) {
    cli::cli_abort(c(
      "A response has no finite intercept.",
      ">" = "Remove all-zero responses and binomial responses with only successes."
    ))
  }
  d$centre <- colMeans(d$X)
  xc <- sweep(d$X, 2L, d$centre)
  d$scale <- sqrt(colMeans(xc^2))
  if (nrow(X) <= max(K, ncol(X)) || any(!is.finite(d$scale) | d$scale == 0) ||
      qr(sweep(xc, 2L, d$scale, "/"))$rank < d$q) {
    cli::cli_abort(c(
      "The site design or rank is not identifiable.",
      ">" = "Remove constant or dependent predictors and use more sites than predictors or latent axes."
    ))
  }
  d$X <- sweep(xc, 2L, d$scale, "/")
  start <- .co_start(d)
  # nlminb requests value and gradient separately. Share one mode solve
  # for each distinct trial vector, including failed line-search probes.
  last <- start
  result <- .co_checked(.co_eval(d, start))
  evaluate <- function(par) {
    if (!identical(last, par)) {
      last <<- par
      result <<- .co_eval(d, par)
    }
    result
  }
  objective <- function(par) {
    value <- evaluate(par)
    if (is.null(value)) Inf else -value$loglik
  }
  gradient <- function(par) -.co_checked(evaluate(par))$gradient
  opt <- stats::nlminb(start, objective, gradient,
                       control = list(iter.max = iterations, eval.max = 4 * iterations,
                                      rel.tol = 1e-14, sing.tol = 1e-14, x.tol = 1e-11))
  final <- .co_checked(evaluate(opt$par))
  # A small relative likelihood change can stop nlminb before the score
  # is small. Try one full Newton step within the iteration budget.
  if (opt$iterations < iterations && max(abs(final$gradient)) > g_tol) {
    R <- .co_information(d, opt$par)
    if (!is.null(R)) {
      candidate <- opt$par + drop(chol2inv(R) %*% final$gradient)
      trial <- .co_eval(d, candidate)
      if (!is.null(trial) && trial$loglik >= final$loglik &&
          max(abs(trial$gradient)) < max(abs(final$gradient))) {
        final <- trial
        opt$par <- candidate
        opt$iterations <- opt$iterations + 1L
      }
    }
  }
  a <- .co_unpack(d, .co_original(d, opt$par))
  maxgrad <- max(abs(final$gradient))
  ok <- opt$convergence == 0 && maxgrad <= g_tol && qr(a$Lambda)$rank == K
  structure(c(a, list(
    family = family, link = if (family %in% c("binomial", "beta")) "logit" else "log",
    loglik = final$loglik, nparams = length(start), converged = ok,
    iterations = opt$iterations, max_gradient = maxgrad,
    modes = final$modes, X = X, data = d, par = opt$par
  )), class = "gllvmTMB_constrained")
}

fit_concurrent_gllvm <- fit_constrained_gllvm

# Conditional scores include the environmental mean on the original
# scale. Order axes by loading singular value and orient their largest
# loading positively, matching Julia's getLV(rotate = true).
getLV_constrained <- function(fit, Y = NULL, X = NULL, rotate = TRUE, N = NULL) {
  if (!inherits(fit, "gllvmTMB_constrained") || !is.logical(rotate) ||
      length(rotate) != 1L || is.na(rotate) || !is.null(dim(rotate))) {
    cli::cli_abort(c(
      "Invalid concurrent ordination or rotation request.",
      ">" = "Pass a fit_constrained_gllvm() result and set rotate to TRUE or FALSE."
    ))
  }
  d <- fit$data
  if (is.null(Y) && is.null(X) && is.null(N)) {
    z <- fit$X %*% fit$B + t(fit$modes)
  } else {
    if (is.null(Y) || is.null(X)) {
      cli::cli_abort(c(
        "Conditional scores require Y and X together.",
        ">" = "Supply both matrices for the same sites or omit both to use the fitted data."
      ))
    }
    if (is.null(N) && any(d$N > 1)) {
      cli::cli_abort(c(
        "Missing trial counts for grouped binomial scores.",
        ">" = "Supply N in the same order as Y."
      ))
    }
    new <- .co_data(Y, X, d$family, d$K, N, d$maxiter, d$tol)
    if (new$p != d$p || new$q != d$q ||
        (!is.null(d$responses) && !identical(d$responses, new$responses)) ||
        (!is.null(colnames(fit$X)) && !identical(colnames(fit$X), colnames(X)))) {
      cli::cli_abort(c(
        "The responses or predictors differ from the fitted model.",
        ">" = "Match Y rows and X columns to the labels and order used for fitting."
      ))
    }
    d <- new
    z <- X %*% fit$B
    offset <- fit$beta + tcrossprod(fit$Lambda, z)
    u <- .co_checked(.co_modes(d, fit$Lambda, offset, fit$dispersion))
    z <- z + t(u)
  }
  rownames(z) <- d$sites
  if (!rotate) return(z)
  V <- svd(fit$Lambda, nu = 0)$v
  signs <- apply(fit$Lambda %*% V, 2L, function(x) if (x[which.max(abs(x))] < 0) -1 else 1)
  sweep(z %*% V, 2L, signs, "*")
}

predict_constrained <- function(fit, Y = NULL, X = NULL, type = "response", N = NULL) {
  if (!is.character(type) || length(type) != 1L ||
      !type %in% c("response", "mean", "link")) {
    cli::cli_abort(c(
      "Unknown concurrent prediction type.",
      ">" = "Choose response, mean or link for the observed sites."
    ))
  }
  z <- getLV_constrained(fit, Y, X, rotate = FALSE, N = N)
  eta <- fit$beta + tcrossprod(fit$Lambda, z)
  rownames(eta) <- fit$data$responses
  if (type == "link") return(eta)
  eta <- pmin(pmax(eta, -30), 30)
  if (fit$link == "logit") stats::plogis(eta) else exp(eta)
}

# Wald limits for raw-scale parameters. Dispersion uses a log-scale
# standard error and positive, back-transformed endpoints. These intervals
# describe local curvature only. Their coverage has not been calibrated.
confint_constrained <- function(fit, level = 0.95, parm = NULL) {
  if (!inherits(fit, "gllvmTMB_constrained") || !.co_scalar(level) || level >= 1) {
    cli::cli_abort(c(
      "Invalid fit or interval level.",
      ">" = "Pass a fit_constrained_gllvm() result and a level strictly between 0 and 1."
    ))
  }
  d <- fit$data
  ix <- arrayInd(d$free, c(d$p, d$K))
  terms <- c(sprintf("beta[%d]", seq_len(d$p)),
             sprintf("Lambda[%d,%d]", ix[, 1], ix[, 2]),
             sprintf("B[%d,%d]", rep(seq_len(d$q), d$K), rep(seq_len(d$K), each = d$q)),
             if (!is.null(d$disp)) "dispersion")
  if (is.null(parm)) parm <- terms
  if (!is.character(parm) || !length(parm) || anyNA(parm) ||
      !all(parm %in% c(terms, "beta", "Lambda", "B"))) {
    cli::cli_abort(c(
      "Unknown interval selector.",
      ">" = "Choose beta, Lambda, B or a term from confint_constrained(fit)$term."
    ))
  }
  take <- unique(unlist(lapply(parm, function(key) {
    if (key %in% terms) match(key, terms) else which(startsWith(terms, paste0(key, "[")))
  })))
  par <- fit$par
  est <- .co_original(d, par)
  se <- rep(NA_real_, length(par))
  R <- if (isTRUE(fit$converged)) .co_information(d, par)
  if (!is.null(R)) {
    # The back-transform is affine in each coordinate separately, so
    # a unit increment gives each Jacobian column exactly.
    J <- diag(length(par))
    for (i in seq_along(par)) J[, i] <- .co_original(d, par + J[, i]) - est
    se <- sqrt(diag(J %*% chol2inv(R) %*% t(J)))
  }
  half <- stats::qnorm((1 - level) / 2, lower.tail = FALSE) * se
  lower <- est - half
  upper <- est + half
  if (!is.null(d$disp)) {
    j <- length(par)
    est[j] <- exp(est[j])
    lower[j] <- exp(lower[j])
    upper[j] <- exp(upper[j])
  }
  list(term = terms[take], estimate = est[take], lower = lower[take],
       upper = upper[take], se = se[take], method = "wald", pd_hessian = !is.null(R))
}
