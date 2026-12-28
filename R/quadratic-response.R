# Internal quadratic ordination for #1246. GLLVModels.jl 75a7a9e1,
# src/families/quadratic.jl defines the reference approximation. Matrices
# have responses in rows, sites in columns. Each site has z ~ N(0, I).
# This is a complete-data calculation, separate from the TMB formula path.

.quad_matrix <- function(x) {
  is.matrix(x) && is.numeric(x) && length(x) > 0L && all(is.finite(x))
}

.quad_positive <- function(x, integer = FALSE) {
  is.numeric(x) && is.null(dim(x)) && length(x) == 1L && is.finite(x) &&
    x > 0 && (!integer || (x == floor(x) && x <= .Machine$integer.max))
}

.quad_aligned <- function(a, b) is.null(a) || is.null(b) || identical(a, b)

.quad_data <- function(Y, family, N, newton_maxiter, newton_tol) {
  if (!.quad_matrix(Y)) {
    cli::cli_abort(c(
      "Quadratic ordination requires complete responses.",
      ">" = "Pass a nonempty numeric matrix Y with responses in rows and sites in columns."
    ))
  }
  if (!is.character(family) || length(family) != 1L ||
      !family %in% c("poisson", "binomial", "nbinom2", "gamma", "beta")) {
    cli::cli_abort(c(
      "Unsupported quadratic response family.",
      ">" = "Choose poisson, binomial, nbinom2, gamma or beta with its default link."
    ))
  }
  if (!.quad_positive(newton_maxiter, TRUE) || !.quad_positive(newton_tol)) {
    cli::cli_abort(c(
      "The mode search controls are invalid.",
      ">" = "Set newton_maxiter to a positive integer and newton_tol to a positive number."
    ))
  }
  if (!is.null(N) && (family != "binomial" || !.quad_matrix(N) ||
      !identical(dim(N), dim(Y)) || any(N < 0 | N != floor(N)) ||
      !.quad_aligned(rownames(Y), rownames(N)) ||
      !.quad_aligned(colnames(Y), colnames(N)))) {
    cli::cli_abort(c(
      "Trial counts N must match the binomial response matrix.",
      ">" = "Pass nonnegative whole counts in the same row and column order as Y. Omit N for other families."
    ))
  }
  trials <- if (is.null(N)) 1 else N
  valid <- switch(family,
    gamma = all(Y > 0),
    beta = all(Y > 0 & Y < 1),
    binomial = all(Y >= 0 & Y == floor(Y) & Y <= trials),
    all(Y >= 0 & Y == floor(Y))
  )
  if (!valid) {
    cli::cli_abort(c(
      "Y has values outside the support of the {family} distribution.",
      ">" = "Use nonnegative whole counts (at most N for binomial), positive Gamma values or beta values strictly between 0 and 1."
    ))
  }
  list(Y = Y, family = family, N = N, maxiter = newton_maxiter, tol = newton_tol)
}

# Conditional log density, score d log f/d eta and negative second
# derivative. The last differs from its expectation for noncanonical links.
.quad_cells <- function(y, n, eta, family, disp) {
  eta <- pmin.int(30, pmax.int(-30, eta))
  if (family %in% c("binomial", "beta")) {
    e <- exp(-abs(eta))
    me <- e / (1 + e)^2
    eps <- if (family == "beta") 1e-14 else 1e-12
    mu <- pmax.int(eps, pmin.int(1 - eps, stats::plogis(eta)))
  } else {
    me <- exp(eta)
    mu <- pmax.int(1e-12, me)
  }
  if (family == "poisson") {
    ll <- stats::dpois(y, mu, log = TRUE)
    s <- (y - mu) * (me / mu)
    observed <- fisher <- me^2 / mu
  } else if (family == "binomial") {
    ll <- stats::dbinom(y, n, mu, log = TRUE)
    s <- (y - n * mu) * me / (mu * (1 - mu))
    observed <- fisher <- n * me^2 / (mu * (1 - mu))
  } else if (family == "nbinom2") {
    ll <- stats::dnbinom(y, size = disp, mu = mu, log = TRUE)
    s <- (y - mu) * (me / mu) / (1 + mu / disp)
    fisher <- me^2 / mu / (1 + mu / disp)
    observed <- mu * (1 + y / disp) / (1 + mu / disp)^2
  } else if (family == "gamma") {
    ll <- stats::dgamma(y, shape = disp, scale = mu / disp, log = TRUE)
    s <- disp * (y / mu - 1) * (me / mu)
    fisher <- disp * (me / mu)^2
    observed <- disp * y / mu
  } else {
    y <- pmin.int(1 - 1e-12, pmax.int(1e-12, y))
    a <- mu * disp
    b <- (1 - mu) * disp
    ll <- stats::dbeta(y, a, b, log = TRUE)
    s <- disp * me * (stats::qlogis(y) - digamma(a) + digamma(b))
    fisher <- (disp * me)^2 * (trigamma(a) + trigamma(b))
    observed <- fisher - s * (1 - 2 * mu)
  }
  list(ll = sum(ll), s = s, observed = observed, fisher = fisher)
}

# For eta = beta + Lambda z + D (z^2), J is d eta/d z. The full
# negative Hessian C includes -2 diag(D' s). Julia uses C to locate
# the mode but uses I + J' W J alone in the Laplace determinant.
.quad_site <- function(y, n, Lambda, D, beta, family, disp, hessian, maxiter, tol) {
  K <- ncol(Lambda)
  I <- diag(K)
  state <- function(z) {
    eta <- beta + as.vector(Lambda %*% z + D %*% (z^2))
    a <- .quad_cells(y, n, eta, family, disp)
    a$q <- a$ll - sum(z^2) / 2
    a
  }
  jacobian <- function(z) Lambda + 2 * t(z * t(D))

  # Near saddles the positive Fisher step can crawl. Retry from zero
  # with steps scaled by absolute curvature in each eigendirection.
  search <- function(retry) {
    z <- numeric(K)
    a <- state(z)
    for (iter in seq_len(maxiter)) {
      if (!all(is.finite(c(a$q, a$s, a$observed, a$fisher)))) return(NULL)
      J <- jacobian(z)
      g <- as.vector(crossprod(J, a$s)) - z
      C <- I + crossprod(J, a$observed * J)
      diag(C) <- diag(C) - 2 * as.vector(crossprod(D, a$s))
      if (!all(is.finite(c(g, C)))) return(NULL)
      R <- tryCatch(chol(C), error = function(e) NULL)
      if (is.null(R) && retry) {
        eig <- eigen(C, symmetric = TRUE)
        step <- crossprod(eig$vectors, g) / pmax(abs(eig$values), .Machine$double.eps)
        step <- as.vector(eig$vectors %*% pmax(-1, pmin(1, step)))
      } else {
        U <- R
        if (is.null(U)) {
          U <- tryCatch(chol(I + crossprod(J, a$fisher * J)), error = function(e) NULL)
          if (is.null(U)) return(NULL)
        }
        step <- backsolve(U, forwardsolve(t(U), g))
      }
      if (!all(is.finite(step))) return(NULL)
      stationary <- max(abs(step)) < tol
      if (stationary && !is.null(R)) return(z + step)

      # A zero gradient at a local minimum is not a mode. Test both
      # signs of the least-curved direction for a gain above rounding.
      directions <- list(step)
      if (stationary) {
        v <- eigen(C, symmetric = TRUE)$vectors[, K]
        if (sum(v * g) < 0) v <- -v
        directions <- list(v, -v)
      }
      slack <- 1e-12 * (1 + abs(a$q))
      target <- a$q + if (stationary) slack else -slack
      accepted <- FALSE
      for (direction in directions) {
        for (half in 0:39) {
          trial <- z + direction * 2^(-half)
          b <- state(trial)
          if (is.finite(b$q) && b$q >= target) {
            z <- trial
            a <- b
            accepted <- TRUE
            break
          }
        }
        if (accepted) break
      }
      if (!accepted) return(if (stationary) z + step else NULL)
    }
    NULL
  }

  z <- search(FALSE)
  if (is.null(z)) z <- search(TRUE)
  failed <- list(z = rep(NA_real_, K), ll = -Inf)
  if (is.null(z)) return(failed)
  a <- state(z)
  J <- jacobian(z)
  A <- I + crossprod(J, a[[hessian]] * J)
  if (!all(is.finite(A))) return(failed)
  U <- tryCatch(chol(A), error = function(e) NULL)
  if (is.null(U)) return(failed)
  ll <- a$q - sum(log(diag(U)))
  if (!is.finite(ll)) return(failed)
  list(z = z, ll = ll)
}

.quad_eval <- function(data, Lambda, D, beta, dispersion, hessian = "observed",
                       objective_only = FALSE) {
  Y <- data$Y
  scores <- matrix(NA_real_, ncol(Y), ncol(Lambda),
                   dimnames = list(colnames(Y), colnames(Lambda)))
  site <- numeric(ncol(Y))
  for (i in seq_len(ncol(Y))) {
    n <- if (is.null(data$N)) 1 else data$N[, i]
    a <- .quad_site(Y[, i], n, Lambda, D, beta, data$family,
                    dispersion, hessian, data$maxiter, data$tol)
    if (objective_only && !is.finite(a$ll)) return(list(loglik = -Inf))
    scores[i, ] <- a$z
    site[i] <- a$ll
  }
  list(family = data$family, beta = beta, Lambda = Lambda, D = D,
       dispersion = dispersion, N = data$N, scores = scores,
       mode_ok = is.finite(site), site_loglik = site, loglik = sum(site),
       hessian = hessian, newton_maxiter = data$maxiter, newton_tol = data$tol)
}

# Fixed-parameter entry point. Dispersion is NB2 size, Gamma shape or
# beta precision, shared over responses. Lambda need not be triangular
# when evaluating supplied axes. D is always a full matrix.
.quadratic_response <- function(Y, Lambda, D, beta, family = "poisson", N = NULL,
                                dispersion = NULL, hessian = "observed",
                                newton_maxiter = 100L, newton_tol = 1e-9) {
  data <- .quad_data(Y, family, N, newton_maxiter, newton_tol)
  if (!.quad_matrix(Lambda) || nrow(Lambda) != nrow(Y) || ncol(Lambda) > nrow(Y) ||
      !.quad_matrix(D) || !identical(dim(D), dim(Lambda)) ||
      !is.numeric(beta) || !is.null(dim(beta)) || length(beta) != nrow(Y) ||
      !all(is.finite(beta)) ||
      !.quad_aligned(rownames(Y), rownames(Lambda)) ||
      !.quad_aligned(rownames(Y), rownames(D)) ||
      !.quad_aligned(rownames(Y), names(beta)) ||
      !.quad_aligned(colnames(Lambda), colnames(D))) {
    cli::cli_abort(c(
      "Quadratic response parameters do not match Y.",
      ">" = "Pass one finite beta per response and equal-sized finite Lambda and D in Y order. Use at most one axis per response and align the axes."
    ))
  }
  if (family %in% c("poisson", "binomial") && !is.null(dispersion)) {
    cli::cli_abort(c(
      "This family has no dispersion parameter.",
      ">" = "Omit dispersion for Poisson and binomial responses."
    ))
  }
  if (family %in% c("gamma", "beta", "nbinom2") && !.quad_positive(dispersion)) {
    cli::cli_abort(c(
      "A shared dispersion is required for {family}.",
      ">" = "Pass one positive NB2 size, Gamma shape or beta precision."
    ))
  }
  if (!is.character(hessian) || length(hessian) != 1L ||
      !hessian %in% c("observed", "fisher")) {
    cli::cli_abort(c(
      "Unknown curvature for the quadratic determinant.",
      ">" = "Choose hessian = 'observed' or 'fisher'."
    ))
  }
  .quad_eval(data, Lambda, D, beta, dispersion, hessian)
}

# A rotated score is useful for plotting, but a general rotation does not
# preserve a diagonal quadratic form. Predictions require the original axes.
.quadratic_get_lv <- function(fit, Y = NULL, rotate = TRUE, N = NULL) {
  if (!is.logical(rotate) || length(rotate) != 1L || is.na(rotate)) {
    cli::cli_abort(c(
      "The score rotation must be specified.",
      ">" = "Set rotate to TRUE for display or FALSE for the fitted axes."
    ))
  }
  if (is.null(Y) && !is.null(N)) {
    cli::cli_abort(c(
      "Changing trial counts requires the responses.",
      ">" = "Pass Y and its matching N together."
    ))
  }
  if (!is.null(Y)) {
    if (is.null(N)) N <- fit$N
    fit <- .quadratic_response(Y, fit$Lambda, fit$D, fit$beta, fit$family,
                               N, fit$dispersion, fit$hessian,
                               fit$newton_maxiter, fit$newton_tol)
  }
  if (!all(fit$mode_ok)) {
    cli::cli_abort(c(
      "At least one conditional mode failed.",
      ">" = "Check the affected sites in mode_ok and retry with a larger newton_maxiter."
    ))
  }
  if (!rotate) return(fit$scores)
  V <- svd(fit$Lambda, nu = 0)$v
  axes <- fit$Lambda %*% V
  for (j in seq_len(ncol(V))) {
    if (axes[which.max(abs(axes[, j])), j] < 0) V[, j] <- -V[, j]
  }
  fit$scores %*% V
}

.quadratic_predict <- function(fit, Y = NULL, type = "response", N = NULL) {
  if (!is.character(type) || length(type) != 1L || !type %in% c("link", "response")) {
    cli::cli_abort(c(
      "Unknown quadratic prediction type.",
      ">" = "Choose type = 'link' or 'response'."
    ))
  }
  Z <- .quadratic_get_lv(fit, Y, rotate = FALSE, N = N)
  eta <- fit$beta + tcrossprod(fit$Lambda, Z) + tcrossprod(fit$D, Z^2)
  if (type == "link") return(eta)
  eta <- pmin(pmax(eta, -30), 30)
  if (fit$family %in% c("binomial", "beta")) stats::plogis(eta) else exp(eta)
}

# Differentiate the fitted objective without solving for each site's mode
# again for every parameter. For A = I + J' W J the determinant contributes
# -W J A^-1 to the J derivative and -diag(J A^-1 J') / 2 to the W derivative.
# The mode solves J's - z = 0. One solve with its full curvature C gives
# the correction for the motion of z in all parameters at once.
.quad_gradient <- function(fit, Y) {
  K <- ncol(fit$Lambda)
  D <- fit$D
  disp <- fit$dispersion
  gb <- numeric(nrow(Y))
  gl <- gd <- matrix(0, nrow(Y), K)
  gp <- if (length(disp)) 0
  h <- 1e-5
  for (i in seq_len(ncol(Y))) {
    z <- fit$scores[i, ]
    J <- fit$Lambda + 2 * t(z * t(D))
    eta <- fit$beta + as.vector(fit$Lambda %*% z + D %*% (z^2))
    # At a clamp or a singular mode use differences of the entire objective.
    if (any(abs(eta) > 27)) return(NULL)
    y <- Y[, i]
    n <- if (is.null(fit$N)) 1 else fit$N[, i]
    cells <- function(e, d) .quad_cells(y, n, e, fit$family, d)
    a <- cells(eta, disp)
    w <- a$observed
    A <- diag(K) + crossprod(J, w * J)
    C <- A
    diag(C) <- diag(C) - 2 * as.vector(crossprod(D, a$s))
    U <- tryCatch(chol(C), error = function(e) NULL)
    if (is.null(U)) return(NULL)
    M <- J %*% chol2inv(chol(A))
    dJ <- -w * M
    dw <- -rowSums(M * J) / 2
    # The cells are conditionally independent. Perturbing all eta at once
    # gives each weight derivative with two evaluations at fixed scores.
    wp <- (cells(eta + h, disp)$observed - cells(eta - h, disp)$observed) / (2 * h)
    de <- a$s + dw * wp
    dz <- as.vector(crossprod(J, de)) - z + 2 * colSums(D * dJ)
    v <- backsolve(U, forwardsolve(t(U), dz))
    Jv <- as.vector(J %*% v)
    de <- de - w * Jv
    gb <- gb + de
    gl <- gl + dJ + outer(de, z) + outer(a$s, v)
    gd <- gd + 2 * t(z * t(dJ)) + outer(de, z^2) + 2 * outer(a$s, z * v)
    if (length(disp)) {
      hi <- cells(eta, disp * exp(h))
      lo <- cells(eta, disp * exp(-h))
      gp <- gp + (hi$ll - lo$ll + sum(dw * (hi$observed - lo$observed) +
                                       Jv * (hi$s - lo$s))) / (2 * h)
    }
  }
  list(beta = gb, Lambda = gl, D = gd, log_disp = gp)
}

.quad_converged <- function(code, loglik, nested, max_gradient, g_tol) {
  isTRUE(code == 0L) && is.finite(loglik) && is.finite(nested) &&
    is.finite(max_gradient) && max_gradient <= g_tol &&
    loglik >= nested - max(1e-6, 10 * g_tol)
}

# Fit the nested linear model and its quadratic extension from the same
# empirical-link SVD. Only Lambda has a strict upper triangle of zeros.
.fit_quadratic_gllvm <- function(Y, K, family = "poisson", N = NULL,
                                 iterations = 500L, g_tol = 1e-5,
                                 newton_maxiter = 100L, newton_tol = 1e-9) {
  data <- .quad_data(Y, family, N, newton_maxiter, newton_tol)
  p <- nrow(Y)
  if (!.quad_positive(K, TRUE) || K > p || K >= ncol(Y)) {
    cli::cli_abort(c(
      "The quadratic rank K is invalid for Y.",
      ">" = "Choose a positive integer no larger than the number of responses and smaller than the number of sites."
    ))
  }
  if (!.quad_positive(iterations, TRUE) || !.quad_positive(g_tol)) {
    cli::cli_abort(c(
      "The outer optimizer controls are invalid.",
      ">" = "Set iterations to a positive integer and g_tol to a positive number."
    ))
  }
  proxy <- switch(family,
    binomial = {
      trials <- if (is.null(N)) 1 else N
      stats::qlogis(pmin(pmax((Y + 0.5) / (trials + 1), 1e-4), 1 - 1e-4))
    },
    beta = stats::qlogis(pmin(pmax(Y, 1e-6), 1 - 1e-6)),
    gamma = log(pmax(Y, 1e-6)),
    log(Y + 0.5)
  )
  b <- rowMeans(proxy)
  F <- svd(proxy - b, nu = K, nv = 0)
  L <- sweep(F$u, 2L, F$d[seq_len(K)] / sqrt(ncol(Y)), "*")
  free <- lower.tri(L, diag = TRUE)
  indices <- p + seq_len(sum(free))
  full <- p + sum(free) + seq_len(p * K)
  log_disp <- switch(family, nbinom2 = log(10), gamma = log(2), beta = log(10), NULL)
  start <- c(b, L[free])

  optimize_model <- function(linear) {
    par <- c(start, if (!linear) numeric(p * K), log_disp)
    evaluate <- function(theta, objective_only = FALSE) {
      Lambda <- D <- matrix(0, p, K, dimnames = list(rownames(Y), NULL))
      Lambda[free] <- theta[indices]
      if (!linear) D[] <- theta[full]
      disp <- if (length(log_disp)) exp(theta[length(theta)])
      if (length(disp) && !.quad_positive(disp)) return(list(loglik = -Inf))
      .quad_eval(data, Lambda, D, theta[seq_len(p)], disp, objective_only = objective_only)
    }
    objective <- function(theta) -evaluate(theta, objective_only = TRUE)$loglik
    differences <- function(theta) {
      vapply(seq_along(theta), function(j) {
        step <- numeric(length(theta))
        step[j] <- 1e-5
        (objective(theta + step) - objective(theta - step)) / 2e-5
      }, numeric(1))
    }
    gradient <- function(theta) {
      g <- .quad_gradient(evaluate(theta), Y)
      if (!is.null(g)) {
        return(-c(g$beta, g$Lambda[free], if (!linear) g$D, g$log_disp))
      }
      differences(theta)
    }
    fit <- evaluate(par)
    if (!is.finite(fit$loglik)) {
      fit$npar <- length(par)
      fit$optimizer_code <- NA_integer_
      fit$converged <- FALSE
      fit$max_gradient <- Inf
      return(fit)
    }
    res <- stats::optim(par, objective, gradient, method = "BFGS",
                        control = list(maxit = iterations, reltol = 1e-15))
    fit <- evaluate(res$par)
    fit$npar <- length(par)
    fit$optimizer_code <- res$convergence
    # BFGS can stop on a small objective change alone. Independently
    # re-solve the modes at the neighbouring points before reporting success.
    slope <- differences(res$par)
    fit$max_gradient <- if (all(is.finite(slope))) max(abs(slope)) else Inf
    fit$converged <- res$convergence == 0L && is.finite(fit$loglik) &&
      fit$max_gradient <= g_tol
    fit
  }
  fit <- optimize_model(FALSE)
  linear <- optimize_model(TRUE)
  fit$linear_loglik <- linear$loglik
  fit$linear_converged <- linear$converged
  fit$converged <- .quad_converged(fit$optimizer_code, fit$loglik, fit$linear_loglik,
                                   fit$max_gradient, g_tol)
  fit
}
