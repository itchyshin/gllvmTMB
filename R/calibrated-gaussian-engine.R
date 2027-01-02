# Internal reference for complete Gaussian ML with fixed ranks in two sources.
# Rows are units. Noise is a known response-specific observation variance.
# Apply the same relative singular-value screen as the Julia fitter.
.quartet_full_rank <- function(x) {
  scales <- sqrt(colSums(x^2))
  if (any(scales == 0) || any(!is.finite(scales))) return(FALSE)
  values <- svd(sweep(x, 2L, scales, "/"), nu = 0, nv = 0)$d
  raw <- svd(x, nu = 0, nv = 0)$d
  min(values) > 1e-7 * max(values) &&
    min(raw) > min(dim(x)) * .Machine$double.eps * max(raw)
}

.quartet_design <- function(Y, X, K, noise, j, ranks = c(1L, 1L)) {
  n <- nrow(Y)
  p <- ncol(Y)
  if (!all(vapply(list(Y, X, K), is.matrix, logical(1))) ||
      !all(vapply(list(Y, X, K, noise), function(x) {
        is.numeric(x) && all(is.finite(x))
      }, logical(1))) ||
      p < 4L || nrow(X) != n || ncol(X) < 1L || n - ncol(X) < p ||
      !identical(dim(K), c(n, n)) || any(K != t(K)) ||
      length(noise) != p || !is.null(dim(noise)) || any(noise < 0) ||
      !is.numeric(j) || length(j) != 1L || !is.finite(j) ||
      j != floor(j) || j < 1 || j > p) {
    stop("Check complete numeric Y, X, K, noise and the response index.")
  }
  if (!is.numeric(ranks) || !is.null(dim(ranks)) || length(ranks) != 2L ||
      any(!is.finite(ranks)) || any(ranks < 1 | ranks > .Machine$integer.max) ||
      any(ranks != floor(ranks))) {
    stop("Supply two positive integer ranks.")
  }
  ranks <- as.numeric(ranks)
  if (any(ranks >= p | p * ranks - choose(ranks, 2) > choose(p, 2))) {
    stop("Check phylogenetic and independent ranks against the response count.")
  }
  if (!.quartet_full_rank(X) || !.quartet_full_rank(qr.resid(qr(X), Y))) {
    stop("The design and residual responses must both have full column rank.")
  }
  if (anyDuplicated(rownames(Y)) || anyDuplicated(colnames(Y)) ||
      !identical(rownames(Y), rownames(X)) ||
      !identical(rownames(Y), rownames(K)) ||
      !identical(colnames(K), rownames(K)) ||
      (!is.null(names(noise)) && !identical(names(noise), colnames(Y)))) {
    stop("Align unit and response names before fitting.")
  }
  kernel <- eigen(K, symmetric = TRUE)
  scale <- max(abs(kernel$values))
  if (min(kernel$values) < -.Machine$double.eps * n * scale ||
      diff(range(kernel$values)) <= sqrt(.Machine$double.eps) * scale) {
    stop("K must be positive semidefinite and distinguishable from scaled identity.")
  }
  list(y = crossprod(kernel$vectors, Y), x = crossprod(kernel$vectors, X),
       e = pmax(kernel$values, 0), noise = noise, j = j, n = n, p = p,
       ranks = as.integer(ranks))
}

.quartet_blocks <- function(d, par) {
  list(P = tcrossprod(par$a) + diag(par$psi),
       Q = tcrossprod(par$b) + diag(par$phi + d$noise))
}

# Negative log likelihood and derivative in the unrestricted coordinates.
.quartet_eval <- function(d, par) {
  if (any(par$psi < 0) || any(par$phi < 0)) return(list(nll = Inf))
  blocks <- .quartet_blocks(d, par)
  residual <- d$y - d$x %*% par$beta
  score_P <- score_Q <- matrix(0, d$p, d$p)
  nll <- d$n * d$p * log(2 * pi) / 2
  for (i in seq_len(d$n)) {
    covariance <- d$e[i] * blocks$P + blocks$Q
    if (any(!is.finite(covariance))) return(list(nll = Inf))
    R <- tryCatch(chol(covariance), error = function(e) NULL)
    if (is.null(R)) return(list(nll = Inf))
    precision <- chol2inv(R)
    z <- as.vector(precision %*% residual[i, ])
    nll <- nll + sum(log(diag(R))) + sum(z * residual[i, ]) / 2
    score <- precision - tcrossprod(z)
    score_P <- score_P + d$e[i] * score
    score_Q <- score_Q + score
    residual[i, ] <- z
  }
  list(nll = nll,
       gradient = list(beta = -crossprod(d$x, residual),
                       a = as.vector(score_P %*% par$a), psi = diag(score_P) / 2,
                       b = as.vector(score_Q %*% par$b), phi = diag(score_Q) / 2))
}

.quartet_nll <- function(design, parameters) {
  .quartet_eval(design, parameters)$nll
}

# Preserve vectors for rank one. At higher ranks each column is a factor.
.quartet_loadings <- function(values, p) {
  if (length(values) == p) return(as.vector(values))
  matrix(values, nrow = p)
}

.quartet_shared <- function(a, j) sum(as.matrix(a)[j, ]^2)

# An orthogonal reflection aligns the focal row with the first axis.
# This preserves all covariance entries before imposing the constraint.
.quartet_orient <- function(a, j) {
  if (is.null(dim(a))) return(if (a[j] < 0) -a else a)
  v <- a[j, ]
  radius <- sqrt(sum(v^2))
  if (radius == 0) return(a)
  v[1] <- v[1] + if (v[1] < 0) -radius else radius
  v <- v / sqrt(sum(v^2))
  a <- a - 2 * tcrossprod(as.vector(a %*% v), v)
  if (a[j, 1] < 0) a[, 1] <- -a[, 1]
  a
}

# At h = 0 the focal coordinate is a variance. For h > 0 use a total
# standard deviation and orient the factor so the focal loading is positive.
.quartet_coordinates <- function(d, h) {
  j <- d$j
  p <- d$p
  m <- ncol(d$x) * p
  fixed <- !is.null(h)
  positive <- fixed && h > 0
  na <- p * d$ranks[1]
  nb <- p * d$ranks[2]
  focal <- seq.int(j, na, by = p)
  free <- if (fixed) seq_len(na)[-focal] else seq_len(na)
  pack <- function(par) {
    if (length(par$a) != na || length(par$b) != nb) {
      stop("Loading dimensions must match the requested ranks.")
    }
    if (fixed) {
      total <- sum(par$a[focal]^2) + par$psi[j]
      par$a <- .quartet_orient(par$a, j)
      par$psi[j] <- if (positive) sqrt(total) else total
    }
    c(par$beta, par$a[free], par$psi, par$b, par$phi)
  }
  ix <- m + length(free) + seq_len(p)
  ib <- m + length(free) + p + seq_len(nb)
  unpack <- function(theta) {
    a <- numeric(na)
    a[free] <- theta[m + seq_along(free)]
    psi <- theta[ix]
    if (positive) {
      a[j] <- sqrt(h) * psi[j]
      psi[j] <- (1 - h) * psi[j]^2
    }
    list(beta = matrix(theta[seq_len(m)], ncol = p),
         a = .quartet_loadings(a, p), psi = psi,
         b = .quartet_loadings(theta[ib], p), phi = theta[ix + p + nb])
  }
  gradient <- function(theta, g) {
    if (positive) {
      g$psi[j] <- sqrt(h) * g$a[j] + 2 * (1 - h) * theta[ix[j]] * g$psi[j]
    }
    c(g$beta, g$a[free], g$psi, g$b, g$phi)
  }
  lower <- c(rep(-Inf, m + length(free)), numeric(p), rep(-Inf, nb), numeric(p))
  list(pack = pack, unpack = unpack, gradient = gradient, lower = lower)
}

.quartet_starts <- function(d) {
  beta <- qr.solve(d$x, d$y)
  residual <- d$y - d$x %*% beta
  S <- crossprod(residual) / d$n
  directions <- eigen(S, symmetric = TRUE)$vectors
  s <- sqrt(diag(S) / 2)
  delta <- d$e - mean(d$e)
  A <- crossprod(residual, delta * residual) / sum(delta^2)
  B <- S - mean(d$e) * A - diag(d$noise)
  moment_start <- function(P, Q) {
    leading <- function(M, k) {
      eig <- eigen(M, symmetric = TRUE)
      idx <- seq_len(k)
      loadings <- sweep(eig$vectors[, idx, drop = FALSE], 2L,
                        sqrt(pmax(0, eig$values[idx])), "*")
      .quartet_loadings(loadings, d$p)
    }
    a <- leading(P, d$ranks[1])
    b <- leading(Q, d$ranks[2])
    list(beta = beta, a = a, b = b,
         psi = pmax(0.05 * diag(S) / mean(d$e), diag(P) - rowSums(as.matrix(a)^2)),
         phi = pmax(0.05 * diag(S), diag(Q) - rowSums(as.matrix(b)^2)))
  }
  pooled <- moment_start(S / (2 * mean(d$e)), S / 2)
  signs <- lapply(list(c(1, 1), c(1, 2), c(2, 1)), function(pair) {
    w <- pooled
    w$a[seq_len(d$p)] <- 0.7 * s * sign(directions[, pair[1]]) / sqrt(mean(d$e))
    w$b[seq_len(d$p)] <- 0.7 * s * sign(directions[, pair[2]])
    w$psi <- s^2 / (2 * mean(d$e))
    w$phi <- pmax(s^2 / 2 - d$noise, 0)
    w
  })
  perturbed <- lapply(c(-1, 1) * rep(seq_len(d$ranks[1]), each = 2), function(direction) {
    w <- pooled
    w$psi[d$j] <- S[d$j, d$j] / (4 * mean(d$e))
    indices <- d$j + (seq_len(d$ranks[1]) - 1L) * d$p
    w$a[indices] <- 0
    w$a[indices[abs(direction)]] <- sign(direction) * sqrt(w$psi[d$j])
    w
  })
  c(signs, list(moment_start(A, B), pooled), perturbed)
}

.quartet_primary <- function(theta, objective, derivative, lower) {
  tryCatch(
    stats::nlminb(theta, objective, gradient = derivative, lower = lower,
                  control = list(iter.max = 500L, eval.max = 1000L,
                                 rel.tol = 1e-15, sing.tol = 1e-16,
                                 x.tol = 1e-12)),
    quartet_singular = function(e) NULL
  )
}

.quartet_fit <- function(Y, X, K, noise, j, h = NULL, starts = list(),
                         ranks = c(1L, 1L), rescue_bound = NULL) {
  d <- .quartet_design(Y, X, K, noise, j, ranks)
  if (!is.null(h) && (!is.numeric(h) || length(h) != 1L ||
                      !is.finite(h) || h < 0 || h > 1)) {
    stop("Supply a scalar fraction between zero and one.")
  }
  coords <- .quartet_coordinates(d, h)
  objective <- function(theta) .quartet_nll(d, coords$unpack(theta))
  derivative <- function(theta) {
    result <- .quartet_eval(d, coords$unpack(theta))
    if (!is.finite(result$nll)) {
      stop(errorCondition("Singular covariance.", class = "quartet_singular"))
    }
    coords$gradient(theta, result$gradient)
  }
  best <- NULL
  initial <- c(starts, .quartet_starts(d))
  # If the primary optimizer qualifies no solution, try the same starts
  # with L-BFGS-B. An ordering rescue can also supply a feasible bound.
  # Both optimizers must pass the same projected-score check below.
  fallback <- if (!is.null(rescue_bound) && is.null(h)) starts[-1L] else initial
  candidates <- c(initial, fallback)
  for (i in seq_along(candidates)) {
    theta0 <- coords$pack(candidates[[i]])
    if (i <= length(initial)) {
      fit <- .quartet_primary(theta0, objective, derivative, coords$lower)
    } else {
      if (!is.null(best) && (is.null(rescue_bound) || best$nll <= rescue_bound)) break
      finite_objective <- function(theta) {
        value <- objective(theta)
        if (!is.finite(value)) stop(errorCondition("Singular covariance.", class = "quartet_singular"))
        value
      }
      fit <- tryCatch(
        stats::optim(theta0, finite_objective, derivative, method = "L-BFGS-B",
                     lower = coords$lower,
                     control = list(maxit = 1000L, factr = 1, pgtol = 1e-8, lmm = 20L)),
        quartet_singular = function(e) NULL
      )
      if (!is.null(fit)) fit$objective <- fit$value
    }
    if (is.null(fit) || fit$convergence != 0 || !is.finite(fit$objective)) next
    g <- derivative(fit$par)
    g[fit$par == coords$lower & g > 0] <- 0
    if (!all(is.finite(g)) || max(abs(g)) > 1e-5) next
    if (is.null(best) || fit$objective < best$nll - 1e-11 ||
        (abs(fit$objective - best$nll) <= 1e-11 && max(abs(g)) < best$score)) {
      best <- list(parameters = coords$unpack(fit$par), nll = fit$objective,
                   score = max(abs(g)))
    }
  }
  if (is.null(best)) return(list(status = "unresolved", nll = NA_real_, estimate = NA_real_))
  # Refine the selected interior optimum when objective rounding stops
  # nlminb before the score has settled. Never step across a bound.
  theta <- coords$pack(best$parameters)
  if (all(theta - coords$lower > 1e-4) && best$score > 1e-10) {
    step <- tryCatch({
      H <- stats::optimHess(theta, objective, derivative,
                            control = list(ndeps = rep(1e-5, length(theta))))
      R <- tryCatch(chol(H), error = function(e) NULL)
      if (!is.null(R)) backsolve(R, forwardsolve(t(R), derivative(theta)))
    }, quartet_singular = function(e) NULL)
    if (!is.null(step) && all(is.finite(step)) && all(theta - step > coords$lower)) {
      candidate <- theta - step
      value <- objective(candidate)
      if (is.finite(value) && value <= best$nll + 1e-11) {
        score <- max(abs(derivative(candidate)))
        if (is.finite(score) && score < best$score) {
          best <- list(parameters = coords$unpack(candidate), nll = value, score = score)
        }
      }
    }
  }
  blocks <- .quartet_blocks(d, best$parameters)
  total <- blocks$P[j, j]
  signal <- total * mean(d$e)
  weak <- signal <= sqrt(.Machine$double.eps) * (signal + blocks$Q[j, j])
  best$status <- if (weak) "undefined_or_weak_total" else "ok"
  best$estimate <- if (weak) NA_real_ else .quartet_shared(best$parameters$a, j) / total
  c(best, blocks)
}

# Internal development adapter. Preserve the package's Julia setup checks.
# Only an explicit checkout may provide the unregistered module. Never
# replace a running module or silently switch projects in the same process.
.quartet_session <- new.env(parent = emptyenv())

.quartet_setup <- function(jl_path) {
  .gllvmTMB_local_seed(1L)
  if (!is.character(jl_path) || length(jl_path) != 1L || is.na(jl_path) ||
      !nzchar(jl_path)) stop("Supply the GLLVModels.jl development checkout.")
  root <- normalizePath(jl_path, mustWork = TRUE)
  main <- file.path(root, "src", "GLLVModels.jl")
  module <- file.path(root, "src", "uncertainty_quartet.jl")
  if (!file.exists(main) || !file.exists(module)) {
    stop("This checkout lacks GLLVModels.jl or the Gaussian quartet module.")
  }
  if (!is.null(.quartet_session$root) && !identical(root, .quartet_session$root)) {
    stop("Restart R before switching Julia checkouts.")
  }
  gllvm_julia_setup(jl_path = root, julia_project = "")
  active <- JuliaCall::julia_eval("pathof(GLLVModels)")
  if (!identical(normalizePath(active, mustWork = TRUE), normalizePath(main, mustWork = TRUE))) {
    stop("Julia loaded a different GLLVModels.jl checkout. Restart R and select the intended checkout.")
  }
  if (isTRUE(JuliaCall::julia_eval("isdefined(GLLVModels, :GaussianQuartet)"))) {
    prefix <- "GLLVModels.GaussianQuartet"
  } else {
    prefix <- "GaussianQuartet"
    if (!isTRUE(JuliaCall::julia_eval("isdefined(Main, :GaussianQuartet)"))) {
      # Standalone module needs the checkout's direct dependencies during include.
      JuliaCall::julia_command(paste0(
        "let src = dirname(pathof(GLLVModels)); pushfirst!(LOAD_PATH, dirname(src)); ",
        'try Base.include(Main, joinpath(src, "uncertainty_quartet.jl")) ',
        "finally popfirst!(LOAD_PATH) end end"
      ))
    }
  }
  loaded <- JuliaCall::julia_eval(paste0(
    "let m = ", prefix, "; m isa Module && isdefined(m, :QUARTET_SOURCE) && ",
    "isdefined(m, :bridge_inference) && isdefined(m, :bridge) ? m.QUARTET_SOURCE : \"\" end"
  ))
  if (!nzchar(loaded) ||
      !identical(normalizePath(loaded, mustWork = TRUE), normalizePath(module, mustWork = TRUE))) {
    stop("A different GaussianQuartet module is loaded. Restart R with the intended checkout.")
  }
  .quartet_session$root <- root
  .quartet_session$prefix <- prefix
  invisible(TRUE)
}

.quartet_entry <- function(name) {
  prefix <- .quartet_session$prefix
  if (is.null(prefix)) stop("Call .quartet_setup(jl_path) before requesting the Julia engine.")
  paste0(prefix, ".", name)
}

.quartet_julia <- function(Y, X, K, noise, j, grid) {
  .quartet_design(Y, X, K, noise, j)
  if (!is.numeric(grid) || !length(grid) || any(!is.finite(grid)) ||
      any(grid < 0 | grid > 1)) stop("Check the candidate fractions.")
  .gllvmTMB_local_seed(1L)
  entry <- .quartet_entry("bridge")
  tab <- JuliaCall::julia_call(entry, unname(Y), unname(X),
                               unname(K), matrix(noise), as.integer(j), matrix(grid))
  if (!identical(dim(tab), c(length(grid), 7L))) stop("Unexpected Julia result.")
  colnames(tab) <- c("candidate", "estimate", "free_nll", "fixed_nll", "lr",
                     "logit", "logit_se")
  as.data.frame(tab)
}

# In a factor model, diagonal changes can also be made by changing unique
# variances. Test the off-diagonal Jacobian after allowing for rotations.
.quartet_local_rank <- function(a, variances) {
  scales <- sqrt(variances)
  scales[scales == 0] <- 1
  a <- as.matrix(a) / scales
  p <- nrow(a)
  k <- ncol(a)
  pairs <- which(lower.tri(matrix(0, p, p)), arr.ind = TRUE)
  J <- matrix(0, nrow(pairs), p * k)
  for (row in seq_len(nrow(pairs))) {
    i <- pairs[row, 1]
    j <- pairs[row, 2]
    J[row, seq.int(i, p * k, by = p)] <- a[j, ]
    J[row, seq.int(j, p * k, by = p)] <- a[i, ]
  }
  singular <- svd(J, nu = 0, nv = 0)$d
  sum(singular > max(singular) * sqrt(.Machine$double.eps)) == p * k - choose(k, 2)
}

# Recover focal sharing from the off-diagonal block between two disjoint
# groups of k nonfocal responses. This check is conditional on the source
# covariance. A failed search does not demonstrate nonidentifiability.
.quartet_advance_subset <- function(ids, n) {
  k <- length(ids)
  for (i in rev(seq_len(k))) {
    if (ids[i] < n - k + i) {
      ids[i:k] <- ids[i] + seq_len(k - i + 1L)
      return(ids)
    }
  }
  NULL
}

.quartet_fraction_check <- function(P, j, k, estimate) {
  scales <- sqrt(diag(P))
  others <- which(seq_along(scales) != j & scales > 0)
  none <- list(certified = FALSE, count = 0L, discrepancy = NA_real_)
  if (length(others) < 2*k || scales[j] == 0 || !is.finite(estimate)) return(none)
  scales[scales == 0] <- 1
  C <- P / tcrossprod(scales)
  probes <- valid <- 0L
  discrepancy <- 0
  left <- seq_len(k)
  while (length(left) && probes < 512L) {
    rows <- others[left]
    rest <- setdiff(others, rows)
    right <- seq_len(k)
    while (length(right) && probes < 512L) {
      cols <- rest[right]
      if (rows[1] < cols[1]) {
        probes <- probes + 1L
        block <- C[rows, cols, drop = FALSE]
        if (min(svd(block, nu = 0, nv = 0)$d) > sqrt(.Machine$double.eps)) {
          value <- sum(C[j, cols] * solve(block, C[rows, j]))
          discrepancy <- max(discrepancy, abs(value - estimate))
          valid <- valid + 1L
        }
      }
      right <- .quartet_advance_subset(right, length(rest))
    }
    left <- .quartet_advance_subset(left, length(others))
  }
  if (valid == 0L) return(none)
  list(certified = discrepancy <= sqrt(.Machine$double.eps),
       count = valid, discrepancy = discrepancy)
}

.quartet_identified <- function(fit, j, lr_refit = FALSE) {
  # A simulated LR can use the common zero-total limit of all null models.
  # A point estimate or generating fraction still needs a positive total.
  closure <- lr_refit && fit$status == "undefined_or_weak_total" && fit$P[j, j] == 0
  if (fit$status != "ok" && !closure) return(FALSE)
  weak <- sqrt(.Machine$double.eps)
  if (is.matrix(fit$parameters$a) || is.matrix(fit$parameters$b)) {
    return(.quartet_local_rank(fit$parameters$a, diag(fit$P)) &&
             .quartet_local_rank(fit$parameters$b, diag(fit$Q)))
  }
  linked <- abs(fit$parameters$a) > weak * sqrt(diag(fit$P))
  independent <- abs(fit$parameters$b) > weak * sqrt(diag(fit$Q))
  sum(linked[-j]) >= 3L && sum(independent) >= 3L
}

# Refit every candidate after improving the common unrestricted baseline.
# Use the same likelihood ordering and numerical zero rule on bootstrap data.
.quartet_compare <- function(Y, X, K, noise, j, grid, lr_refit = FALSE,
                             ranks = c(1L, 1L)) {
  tolerance <- 1e-8
  free <- .quartet_fit(Y, X, K, noise, j, ranks = ranks)
  initial_nll <- free$nll
  fixed <- previous <- list()
  for (attempt in 1:3) {
    if (free$status == "unresolved") {
      return(list(status = "free_failed", free = free, fixed = fixed, attempts = attempt))
    }
    if (!.quartet_identified(free, j, lr_refit)) {
      return(list(status = "weak_information", free = free, fixed = fixed, attempts = attempt))
    }
    near_face <- free$parameters
    near_face$psi <- near_face$psi / 2
    fixed <- lapply(seq_along(grid), function(i) {
      h <- grid[i]
      saved <- if (length(previous)) previous[[i]]
      seeds <- list(free$parameters, near_face)
      usable <- !is.null(saved) && is.finite(saved$nll)
      if (usable) seeds[[3L]] <- saved$parameters
      constrained <- .quartet_fit(Y, X, K, noise, j, h, starts = seeds, ranks = ranks)
      if (usable && (!is.finite(constrained$nll) || saved$nll < constrained$nll)) {
        constrained <- saved
      }
      # A qualified optimum is feasible under its own fraction. Verify both
      # contributions independently before reusing the likelihood.
      shared <- .quartet_shared(free$parameters$a, j)
      unique <- free$parameters$psi[j]
      total <- shared + unique
      original <- c(shared, unique)
      target <- c(h, 1 - h) * total
      feasible <- all(abs(original - target) <=
                        32 * .Machine$double.eps * pmax(original, target))
      if (feasible && (!is.finite(constrained$nll) ||
                       constrained$nll >= free$nll)) return(free)
      constrained
    })
    gaps <- vapply(fixed, function(fit) fit$nll - free$nll, numeric(1))
    if (attempt == 1L) initial_gaps <- gaps
    better <- which(is.finite(gaps) & gaps < -tolerance)
    if (!length(better)) {
      qualified <- vapply(fixed, .quartet_identified, logical(1), j = j, lr_refit = lr_refit)
      row_status <- rep("ok", length(grid))
      row_status[!qualified] <- "weak_information"
      row_status[!is.finite(gaps)] <- "fixed_failed"
      if (free$P[j, j] == 0) {
        row_status[which(qualified & gaps > tolerance)] <- "closure_failed"
      }
      gaps[row_status != "ok"] <- NA_real_
      gaps[which(abs(gaps) <= tolerance)] <- 0
      # Only certify the final baseline. A failed fraction check leaves the
      # likelihood comparison usable but withholds estimates and intervals.
      fraction_status <- if (lr_refit) "not_requested" else "ok"
      if (!lr_refit && ranks[1] > 1 &&
          !.quartet_fraction_check(free$P, j, ranks[1], free$estimate)$certified) {
        fraction_status <- "uncertified_fraction"
        free$estimate <- NA_real_
      }
      return(list(status = "ok", free = free, fixed = fixed, lr = 2 * gaps,
                  fraction_status = fraction_status,
                  row_status = row_status, attempts = attempt,
                  initial_nll = initial_nll, initial_gaps = initial_gaps))
    }
    if (attempt == 3L) {
      return(list(status = "ordering_failed", free = free, fixed = fixed, attempts = attempt))
    }
    starts <- c(list(free$parameters), lapply(fixed[better], "[[", "parameters"))
    bound <- min(vapply(fixed[better], function(x) x$nll, numeric(1)))
    retry <- .quartet_fit(Y, X, K, noise, j, starts = starts, ranks = ranks,
                          rescue_bound = bound + tolerance)
    if (retry$status == "unresolved") {
      return(list(status = "free_failed", free = free, fixed = fixed, attempts = attempt + 1L))
    }
    # Preserve the best known feasible objective across baseline changes.
    if (!is.finite(retry$nll) || retry$nll > bound + tolerance) {
      return(list(status = "ordering_failed", free = free, fixed = fixed, attempts = attempt + 1L,
                  retry_nll = retry$nll, bound = bound))
    }
    free <- retry
    # Recompute contrasts, keeping each known feasible constrained solution.
    previous <- fixed
    fixed <- list()
  }
}

# The Gaussian mean and covariance scores are orthogonal in expectation.
# Work with the covariance block in order a, psi, b, phi.
# Keep the estimates unchanged. Only the logit interval needs this guard.
.quartet_wald_boundary <- function(fit, j) {
  par <- fit$parameters
  tol <- sqrt(.Machine$double.eps)
  any(par$psi <= tol * diag(fit$P)) || any(par$phi <= tol * diag(fit$Q)) ||
    .quartet_shared(par$a, j) <= tol * fit$P[j,j]
}

.quartet_wald <- function(d, fit, level) {
  par <- fit$parameters
  p <- d$p
  j <- d$j
  unavailable <- rep(NA_real_, 2L)
  focal <- as.matrix(par$a)[j, ]
  shared_total <- sum(focal^2)
  if (.quartet_wald_boundary(fit, j)) return(unavailable)
  if (d$ranks[1] > 1 &&
      !.quartet_fraction_check(fit$P, j, d$ranks[1], shared_total / fit$P[j,j])$certified) {
    return(unavailable)
  }
  derivatives <- function(v) {
    identity <- diag(p)
    v <- as.matrix(v)
    shared <- lapply(seq_along(v), function(i) {
      axis <- (i - 1L) %/% p + 1L
      response <- (i - 1L) %% p + 1L
      product <- tcrossprod(v[, axis], identity[, response])
      product + t(product)
    })
    unique <- lapply(seq_len(p), function(i) tcrossprod(identity[, i]))
    c(shared, unique)
  }
  phy <- derivatives(par$a)
  independent <- derivatives(par$b)
  dim_info <- length(phy) + length(independent)
  information <- matrix(0, dim_info, dim_info)
  for (e in d$e) {
    inverse_root <- backsolve(chol(e * fit$P + fit$Q), diag(p))
    whiten <- function(M) as.vector(crossprod(inverse_root, M %*% inverse_root))
    J <- cbind(e * vapply(phy, whiten, numeric(p * p)),
               vapply(independent, whiten, numeric(p * p)))
    information <- information + crossprod(J) / 2
  }
  scale <- sqrt(diag(information))
  if (any(!is.finite(scale)) || any(scale <= 0)) return(unavailable)
  scaled <- information / tcrossprod(scale)
  decomposition <- eigen(scaled, symmetric = TRUE)
  values <- decomposition$values
  keep <- values > max(values) * 1e-10
  if (sum(!keep) != sum(choose(d$ranks, 2))) return(unavailable)
  gradient <- numeric(dim_info)
  gradient[seq.int(j, length(par$a), by = p)] <- 2 * focal / shared_total
  gradient[length(par$a) + j] <- -1 / par$psi[j]
  gradient <- gradient / scale
  projected <- as.vector(crossprod(decomposition$vectors, gradient))
  if (sum(projected[!keep]^2) > 1e-16 * sum(gradient^2)) return(unavailable)
  se <- sqrt(sum(projected[keep]^2 / values[keep]))
  logit <- log(shared_total) - log(par$psi[j])
  stats::plogis(logit + c(-1, 1) * stats::qnorm((1 - level) / 2, lower.tail = FALSE) * se)
}

.quartet_budget <- function(B, seed) {
  integer_scalar <- function(x) {
    is.numeric(x) && length(x) == 1L && is.finite(x) &&
      x >= 0 && x <= .Machine$integer.max && x == floor(x)
  }
  if (!integer_scalar(B) || B < 1 || !integer_scalar(seed)) {
    stop("Use a positive integer B and a nonnegative integer seed.")
  }
  invisible(TRUE)
}

# Generate on original unit and response axes for paired engine comparisons.
.quartet_draws <- function(observed, X, K, B, seed, common = TRUE) {
  .quartet_budget(B, seed)
  .gllvmTMB_local_seed(seed)
  fits <- c(list(observed$free), observed$fixed)
  valid <- c(!identical(observed$fraction_status, "uncertified_fraction"), is.finite(observed$lr))
  n <- nrow(X)
  p <- ncol(observed$free$P)
  # Use the same positive semidefinite kernel as the fitted likelihood.
  spectrum <- eigen(K, symmetric = TRUE)
  if (any(spectrum$values < 0)) {
    K <- tcrossprod(sweep(spectrum$vectors, 2L, sqrt(pmax(0, spectrum$values)), "*"))
  }
  # Reuse innovations across nulls, independently of the percentile panel.
  sample_normals <- function() matrix(stats::rnorm(n * p * B), n * p, B)
  percentile <- sample_normals()
  null <- if (common) sample_normals()
  lapply(seq_along(fits), function(i) {
    if (!valid[i]) return(matrix(NA_real_, n * p, B))
    fit <- fits[[i]]
    V <- kronecker(fit$P, K) + kronecker(fit$Q, diag(n))
    mean <- as.vector(X %*% fit$parameters$beta)
    innovations <- if (i == 1L) percentile else if (common) null else sample_normals()
    mean + crossprod(chol(V), innovations)
  })
}

.quartet_controls <- function(Y, grid, draws, level, B, seed) {
  if (!is.numeric(grid) || !is.null(dim(grid)) || !length(grid) ||
      any(!is.finite(grid)) || any(grid < 0 | grid > 1)) {
    stop("Use at least four responses and a vector of fractions in [0, 1].")
  }
  if (!is.numeric(level) || length(level) != 1L || !is.finite(level) ||
      level <= 0 || level >= 1) stop("Use a confidence level strictly between zero and one.")
  if (!is.null(draws)) {
    if (!is.list(draws) || length(draws) != length(grid) + 1L ||
        !all(vapply(draws, function(x) {
          is.matrix(x) && is.numeric(x) && nrow(x) == length(Y) && ncol(x) > 0
        }, logical(1))) || length(unique(vapply(draws, ncol, integer(1)))) != 1L) {
      stop("Supply one matrix of vectorised responses per fit, all with the same draw count.")
    }
    B <- ncol(draws[[1L]])
  }
  .quartet_budget(B, seed)
  as.integer(B)
}

# Compare complementary ratios using the integer counts at the cutoff.
.quartet_retain <- function(B, tail, failed, level) {
  if (failed / B > 0.05) return(NA)
  if ((B - tail - failed) / (B + 1) >= level) return(FALSE)
  if ((B - tail) / (B + 1) < level) return(TRUE)
  NA
}

.quartet_panel_counts <- function(statistics, status) {
  stopifnot(identical(dim(statistics), dim(status)))
  requested <- nrow(statistics)
  usable <- as.integer(colSums(is.finite(statistics)))
  skipped <- as.integer(colSums(status == "not_attempted"))
  data.frame(requested = requested, usable = usable,
             failed = requested - usable - skipped, skipped = skipped)
}

.quartet_inference <- function(Y, X, K, noise, j, grid, draws = NULL,
                               level = 0.95, B = 399L, seed = 1L,
                               ranks = c(1L, 1L)) {
  d <- .quartet_design(Y, X, K, noise, j, ranks)
  B <- .quartet_controls(Y, grid, draws, level, B, seed)
  observed <- .quartet_compare(Y, X, K, noise, j, grid, ranks = ranks)
  if (observed$status != "ok") stop("Unqualified baseline: ", observed$status)
  if (is.null(draws)) draws <- .quartet_draws(observed, X, K, B, seed)
  statistics <- matrix(NA_real_, B, length(draws))
  diagnostics <- list(status = matrix("not_attempted", B, length(draws)),
                      free_nll = statistics, fixed_nll = statistics,
                      free_total = statistics, fixed_total = statistics,
                      attempts = matrix(0, B, length(draws)),
                      retry_nll = statistics, bound = statistics)
  design_qr <- qr(X)
  for (i in seq_along(draws)) {
    if (i == 1L && observed$fraction_status != "ok") next
    if (i > 1L && !is.finite(observed$lr[i - 1L])) next
    candidate <- if (i == 1L) numeric() else grid[i - 1L]
    for (k in seq_len(B)) {
      response <- matrix(draws[[i]][, k], d$n, d$p, dimnames = dimnames(Y))
      if (any(!is.finite(response))) {
        diagnostics$status[k, i] <- "invalid_draw"
        next
      }
      if (!.quartet_full_rank(qr.resid(design_qr, response))) {
        diagnostics$status[k, i] <- "invalid_design"
        next
      }
      pair <- .quartet_compare(response, X, K, noise, j, candidate,
                               lr_refit = i > 1L, ranks = ranks)
      diagnostics$attempts[k, i] <- pair$attempts
      if (!is.null(pair$retry_nll)) {
        diagnostics$retry_nll[k, i] <- pair$retry_nll
        diagnostics$bound[k, i] <- pair$bound
      }
      diagnostics$free_nll[k, i] <- pair$free$nll
      if (!is.null(pair$free$P)) diagnostics$free_total[k, i] <- pair$free$P[j, j]
      if (length(pair$fixed)) {
        fixed <- pair$fixed[[1L]]
        diagnostics$fixed_nll[k, i] <- fixed$nll
        if (!is.null(fixed$P)) diagnostics$fixed_total[k, i] <- fixed$P[j, j]
      }
      diagnostics$status[k, i] <- pair$status
      if (pair$status != "ok") next
      if (i == 1L) {
        diagnostics$status[k, i] <- pair$fraction_status
        statistics[k, i] <- pair$free$estimate
      } else {
        diagnostics$status[k, i] <- pair$row_status
        statistics[k, i] <- pair$lr
      }
    }
  }
  alpha <- 1 - level
  panels <- .quartet_panel_counts(statistics, diagnostics$status)
  estimates <- statistics[, 1L]
  percentile <- rep(NA_real_, 2L)
  if (mean(!is.finite(estimates)) <= 0.05) {
    percentile <- stats::quantile(estimates, c(alpha / 2, 1 - alpha / 2),
                                  na.rm = TRUE, names = FALSE, type = 7)
  }
  lr <- observed$lr
  tests <- data.frame(candidate = grid, lr = lr,
                      ordinary = lr <= stats::qchisq(alpha, 1, lower.tail = FALSE),
                      lower = NA_real_, upper = NA_real_, retain = NA, failed = panels$failed[-1L], skipped = panels$skipped[-1L])
  for (i in seq_along(grid)) {
    if (!is.finite(lr[i])) next
    null <- statistics[, i + 1L]
    failed <- sum(!is.finite(null))
    # Treat LR differences within 1e-12 as numerical ties on the LR scale.
    tail <- sum(is.finite(null) & null >= 0 & (null >= lr[i] | abs(null - lr[i]) <= 1e-12))
    lower <- (1 + tail) / (B + 1)
    upper <- (1 + tail + failed) / (B + 1)
    tests$failed[i] <- failed
    tests$lower[i] <- lower
    tests$upper[i] <- upper
    tests$retain[i] <- .quartet_retain(B, tail, failed, level)
  }
  limits <- .quartet_wald(d, observed$free, level)
  wald_status <- if (observed$fraction_status != "ok") {
    observed$fraction_status
  } else if (all(is.finite(limits))) {
    "interior"
  } else if (.quartet_wald_boundary(observed$free, j)) {
    "boundary"
  } else {
    "weak_information"
  }
  audit <- list(fit_status = observed$row_status, free_nll = observed$free$nll,
                free_total = observed$free$P[j, j],
                initial_nll = observed$initial_nll, initial_gaps = observed$initial_gaps,
                fixed_nll = vapply(observed$fixed, function(x) x$nll, numeric(1)),
                attempts = observed$attempts)
  list(estimate = observed$free$estimate, fraction_status = observed$fraction_status, wald = limits,
       wald_status = wald_status, observed = audit,
       percentile = percentile, tests = tests, statistics = statistics,
       diagnostics = diagnostics, panels = panels)
}

.quartet_check_attempts <- function(observed, attempts, status) {
  skipped <- status %in% c("not_attempted", "invalid_draw", "invalid_design")
  if (!length(observed) || any(!observed %in% 1:3) || any(observed != observed[1L]) ||
      !is.matrix(attempts) || !identical(dim(attempts), dim(status)) ||
      any(!attempts %in% 0:3) || any((attempts == 0) != skipped) ||
      any(attempts[, 1L] > 1)) stop("Unexpected Julia fit attempts.")
}

.quartet_julia_inference <- function(Y, X, K, noise, j, grid, draws = NULL,
                                     level = 0.95, B = 399L, seed = 1L,
                                     ranks = c(1L, 1L)) {
  .quartet_design(Y, X, K, noise, j, ranks)
  B <- .quartet_controls(Y, grid, draws, level, B, seed)
  panels <- if (is.null(draws)) matrix(numeric(), 0, 0) else do.call(cbind, draws)
  # JuliaCall maps R NA to missing, which otherwise changes the type of
  # the entire array. NaN keeps the failed response in its original column.
  if (anyNA(panels)) panels[is.na(panels)] <- NaN
  .gllvmTMB_local_seed(seed)
  entry <- .quartet_entry("bridge_inference")
  result <- JuliaCall::julia_call(entry,
    unname(Y), unname(X), unname(K), matrix(noise), as.integer(j),
    matrix(grid), panels, level, as.integer(B), as.integer(seed), matrix(as.integer(ranks)))
  if (!is.matrix(result) || !is.numeric(result) ||
      nrow(result) != length(grid) + 1L || ncol(result) != 11 + 9 * B) {
    stop("Unexpected Julia quartet result.")
  }
  block <- function(index) {
    t(result[, 11 + (index - 1) * B + seq_len(B), drop = FALSE])
  }
  labels <- c("ok", "invalid_draw", "free_failed", "fixed_failed", "weak_information",
              "ordering_failed", "closure_failed", "not_attempted", "invalid_design", "uncertified_fraction")
  codes <- block(2)
  if (any(!codes %in% seq_along(labels))) stop("Unexpected Julia draw status.")
  diagnostics <- list(status = matrix(labels[codes], B, length(grid) + 1L),
                      free_nll = block(3), fixed_nll = block(4),
                      free_total = block(5), fixed_total = block(6), attempts = block(7),
                      retry_nll = block(8), bound = block(9))
  .quartet_check_attempts(result[, 11], diagnostics$attempts, diagnostics$status)
  tests <- as.data.frame(result[-1, 1:7, drop = FALSE])
  names(tests) <- c("candidate", "lr", "ordinary", "lower", "upper", "retain", "failed")
  tests$ordinary <- as.logical(tests$ordinary)
  tests$retain <- as.logical(tests$retain)
  panels <- .quartet_panel_counts(block(1), diagnostics$status)
  if (any(tests$failed != panels$failed[-1L])) stop("Inconsistent Julia panel counts.")
  tests$skipped <- panels$skipped[-1L]
  wald_labels <- c("interior", "boundary", "weak_information", "uncertified_fraction")
  if (!result[1, 6] %in% match(c("ok", "uncertified_fraction"), labels) ||
      !result[1, 8] %in% seq_along(wald_labels) ||
      any(!result[-1, 8] %in% seq_along(labels))) stop("Unexpected Julia fit status.")
  audit <- list(fit_status = labels[result[-1, 8]], free_nll = result[1, 9],
                initial_nll = result[1, 10], initial_gaps = result[-1, 10],
                fixed_nll = result[-1, 9], attempts = as.integer(result[1, 11]))
  list(estimate = result[1, 1], wald = result[1, 2:3], percentile = result[1, 4:5],
       fraction_status = labels[result[1, 6]],
       wald_status = wald_labels[result[1, 8]], observed = audit,
       tests = tests, statistics = block(1), diagnostics = diagnostics, panels = panels)
}

# Development entry point. Keep the engine explicit so that a missing Julia
# dependency can never silently change the optimizer or bootstrap stream.
.quartet_run <- function(Y, X, K, noise, j, grid, engine, draws = NULL,
                         level = 0.95, B = 399L, seed = 1L, ranks = c(1L, 1L)) {
  if (identical(engine, "julia")) {
    if (!requireNamespace("JuliaCall", quietly = TRUE)) {
      stop("Install JuliaCall and load the GaussianQuartet module first.")
    }
    run <- .quartet_julia_inference
  } else if (identical(engine, "R")) {
    run <- .quartet_inference
  } else {
    stop('Select engine = "R" or engine = "julia".')
  }
  run(Y, X, K, noise, j, grid, draws = draws, level = level, B = B,
      seed = seed, ranks = ranks)
}

# Preserve tested points, including isolated endpoints. Never fill the hull.
.quartet_grid_summary <- function(candidates, decisions, resolution) {
  if (!is.numeric(candidates) || !is.null(dim(candidates)) || !length(candidates) ||
      any(!is.finite(candidates)) || any(candidates < 0 | candidates > 1) ||
      anyDuplicated(candidates) || !is.logical(decisions) || !is.null(dim(decisions)) ||
      length(decisions) != length(candidates) || !is.numeric(resolution) ||
      length(resolution) != 1L || !is.finite(resolution) ||
      resolution <= 0 || resolution > 1) stop("Check fractions, decisions and resolution.")
  idx <- order(candidates)
  x <- candidates[idx]
  keep <- decisions[idx]
  n <- length(x)
  wide <- diff(x) > resolution + 4 * .Machine$double.eps
  retained <- !is.na(keep) & keep
  start <- retained & c(TRUE, wide | !retained[-n])
  groups <- unname(split(x[retained], cumsum(start)[retained]))
  change <- which(keep[-1L] != keep[-n])
  gaps <- which(wide)
  left <- if (x[1L] > 0) list(c(0, x[1L]))
  right <- if (x[n] < 1) list(c(x[n], 1))
  pairs <- function(i) lapply(i, function(k) x[c(k, k + 1L)])
  list(groups = groups, unresolved = x[is.na(keep)],
       gaps = c(left, pairs(gaps), right), transitions = pairs(change))
}

# Re-evaluate the entire grid so a baseline rescue invalidates earlier decisions.
.quartet_refine_grid <- function(evaluate, estimate, fine = FALSE) {
  if (!is.numeric(estimate) || length(estimate) != 1L || !is.null(dim(estimate)) ||
      !is.finite(estimate) || estimate < 0 || estimate > 1 ||
      !is.logical(fine) || length(fine) != 1L || is.na(fine) || !is.null(dim(fine))) {
    stop("Check fitted fraction and mesh.")
  }
  x <- sort(unique(c((0:32) / 32, estimate)))
  sweeps <- if (fine) 2L else 1L
  resolution <- 1 / 32
  history <- list()
  for (pass in seq_len(sweeps + 5L)) {
    states <- evaluate(x)
    summary <- .quartet_grid_summary(x, states, resolution)
    history[[pass]] <- list(grid = x, decisions = states, resolution = resolution)
    if (pass <= sweeps) {
      pairs <- lapply(seq_len(length(x) - 1L), function(i) x[c(i, i + 1L)])
      resolution <- resolution / 2
    } else {
      pairs <- Filter(function(z) diff(z) > 0.001, summary$transitions)
      if (!length(pairs) || pass == sweeps + 5L) {
        status <- if (length(pairs)) "refinement_limit" else if (length(summary$unresolved)) {
          "unresolved"
        } else "grid_only"
        return(list(status = status, history = history, summary = summary,
                    pending = pairs, resolution = resolution))
      }
    }
    mid <- vapply(pairs, function(z) z[1L] + diff(z) / 2, numeric(1))
    x <- sort(unique(c(x, mid)))
  }
}
