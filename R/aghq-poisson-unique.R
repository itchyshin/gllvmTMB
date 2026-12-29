# Shared validation for the nested Poisson objective, fit and profile.
.aghq_poisson_numeric <- function(x) {
  is.numeric(x) && !is.factor(x) && typeof(x) %in% c("integer", "double")
}

.aghq_poisson_vector <- function(x, matrix_ok = TRUE) {
  .aghq_poisson_numeric(x) &&
    (is.null(dim(x)) || (matrix_ok && is.matrix(x) && 1L %in% dim(x)))
}

.aghq_poisson_count <- function(x) {
  .aghq_poisson_vector(x, FALSE) && length(x) == 1L &&
    is.finite(x) && x >= 1 && x <= .Machine$integer.max && x == floor(x)
}

.aghq_poisson_check_k <- function(k) {
  if (!.aghq_poisson_count(k)) {
    cli::cli_abort(c(
      "Invalid AGHQ node count {.arg k}.",
      "x" = "The node count must be a single finite positive integer.",
      ">" = "Supply an explicit whole-number quadrature order, for example {.code k = 7L}."
    ))
  }
  invisible(NULL)
}

.aghq_poisson_check_data <- function(data) {
  required <- c("n_sites", "n_traits", "site_id", "trait_id", "y", "X_fix", "offset_vec")
  if (!is.list(data) || is.data.frame(data) ||
      !all(required %in% names(data)) || anyDuplicated(names(data)[names(data) %in% required])) {
    cli::cli_abort(c(
      "Invalid nested Poisson data list.",
      "x" = "The data must contain n_sites, n_traits, site_id, trait_id, y, X_fix and offset_vec exactly once.",
      ">" = "Supply the complete TMB data list for the rank-one Poisson model."
    ))
  }
  n <- data[["n_sites"]]
  p <- data[["n_traits"]]
  if (!.aghq_poisson_count(n) || !.aghq_poisson_count(p)) {
    cli::cli_abort(c(
      "Invalid Poisson n_sites or n_traits.",
      "x" = "Both dimensions must be single finite positive integers.",
      ">" = "Set n_sites and n_traits to the numbers of observed sites and traits."
    ))
  }
  size <- as.double(n) * as.double(p)
  if (!is.finite(size) || size > .Machine$integer.max) {
    cli::cli_abort(c(
      "The Poisson site-by-trait panel is too large.",
      "x" = "The product of n_sites and n_traits exceeds the supported indexing range.",
      ">" = "Check the panel dimensions or reduce the number of sites or traits."
    ))
  }
  site <- data[["site_id"]]
  trait <- data[["trait_id"]]
  valid_id <- function(x, upper) {
    .aghq_poisson_vector(x) && length(x) == size && all(is.finite(x)) &&
      all(x >= 0 & x < upper & x == floor(x))
  }
  if (!valid_id(site, n) || !valid_id(trait, p)) {
    cli::cli_abort(c(
      "Invalid Poisson site_id or trait_id.",
      "x" = "Each ID must be a finite zero-based integer within its dimension, with one entry per panel cell.",
      ">" = "Supply n_sites times n_traits IDs, numbered from zero for each dimension."
    ))
  }
  cell <- 1 + as.vector(site) + as.double(n) * as.vector(trait)
  if (anyDuplicated(cell)) {
    cli::cli_abort(c(
      "Incomplete or duplicated Poisson site-by-trait panel.",
      "x" = "The nested Poisson route requires exactly one observation per site and trait.",
      ">" = "Remove duplicate site_id and trait_id pairs and supply every missing pair."
    ))
  }
  y <- data[["y"]]
  if (!.aghq_poisson_vector(y) || length(y) != size || !all(is.finite(y)) ||
      any(y < 0 | y != floor(y))) {
    cli::cli_abort(c(
      "Invalid Poisson response {.arg y}.",
      "x" = "Responses must be finite nonnegative integer counts with one value per panel cell.",
      ">" = "Supply complete counts in the same observation order as site_id and trait_id."
    ))
  }
  X <- data[["X_fix"]]
  dense <- is.matrix(X) && .aghq_poisson_numeric(X)
  sparse <- inherits(X, "Matrix") && length(dim(X)) == 2L &&
    (inherits(X, "dMatrix") || inherits(X, "iMatrix"))
  if (!(dense || sparse) || nrow(X) != size ||
      anyNA(X) || any(is.infinite(X))) {
    cli::cli_abort(c(
      "Invalid Poisson fixed-effect design matrix X_fix.",
      "x" = "X_fix must be a finite numeric matrix with one row per observation.",
      ">" = "Supply a design matrix with n_sites times n_traits rows, retaining single-column dimensions."
    ))
  }
  offset <- data[["offset_vec"]]
  if (!.aghq_poisson_vector(offset) || !length(offset) ||
      !(length(offset) %in% c(1, size)) || !all(is.finite(offset))) {
    cli::cli_abort(c(
      "Invalid Poisson offset_vec.",
      "x" = "The offset must be finite and have length one or one entry per observation.",
      ">" = "Use zero for no offset or supply finite offsets in observation order."
    ))
  }
  list(n = as.integer(n), p = as.integer(p), cell = cell,
       n_fixed = ncol(X), size = size)
}

.aghq_poisson_check_par <- function(par, p, n_fixed, finite = FALSE) {
  if (!.aghq_poisson_vector(par, FALSE) || !length(par) ||
      is.null(names(par)) || anyNA(names(par)) || any(!nzchar(names(par)))) {
    cli::cli_abort(c(
      "Invalid nested Poisson parameter vector {.arg par}.",
      "x" = "Parameters must be a nonempty named numeric vector.",
      ">" = "Supply the fitted parameter vector with its original TMB parameter names."
    ))
  }
  labels <- as.vector(names(par), mode = "character")
  fixed <- which(labels == "b_fix")
  loading <- which(labels == "theta_rr_B")
  diagonal <- which(labels == "theta_diag_B")
  if (length(fixed) != n_fixed || length(loading) != p || length(diagonal) != p) {
    cli::cli_abort(c(
      "Invalid nested Poisson parameter layout.",
      "x" = "Expected {n_fixed} b_fix parameters and {p} each of theta_rr_B and theta_diag_B.",
      ">" = "Match b_fix to the columns of X_fix and supply one loading and one log-SD per trait."
    ))
  }
  if (finite && any(!is.finite(par))) {
    cli::cli_abort(c(
      "Invalid nested Poisson starting parameters.",
      "x" = "The fitted or starting parameter vector contains non-finite values.",
      ">" = "Supply finite coefficients, loadings and log-standard deviations before fitting or profiling."
    ))
  }
  list(fixed = fixed, loading = loading, diagonal = diagonal)
}

.aghq_poisson_check_grid <- function(grid) {
  if (!is.list(grid) || is.data.frame(grid) ||
      is.null(grid[["nodes"]]) || is.null(grid[["logw"]])) {
    cli::cli_abort(c(
      "Invalid nested Poisson quadrature {.arg grid}.",
      "x" = "The grid must contain nodes and logw components.",
      ">" = "Build a one-dimensional rule with {.code .gllvmTMB_aghq_grid(1L, k)}."
    ))
  }
  nodes <- grid[["nodes"]]
  logw <- grid[["logw"]]
  if (!.aghq_poisson_vector(nodes) || !length(nodes) || !all(is.finite(nodes))) {
    cli::cli_abort(c(
      "Invalid nested Poisson quadrature nodes.",
      "x" = "The nodes must be a nonempty finite numeric vector or a one-dimensional matrix rule.",
      ">" = "Supply one-dimensional nodes as a vector or a single-row or single-column matrix."
    ))
  }
  if (!.aghq_poisson_vector(logw) || length(logw) != length(nodes) ||
      !all(is.finite(logw))) {
    cli::cli_abort(c(
      "Invalid nested Poisson quadrature logw.",
      "x" = "The log weights must be finite numeric values with one entry per node.",
      ">" = "Supply matching one-dimensional nodes and log weights from the same quadrature rule."
    ))
  }
  list(nodes = as.vector(nodes), logw = as.vector(logw))
}

# One observation per site and trait. The unique normals separate conditional
# on the shared score, so the integration uses p*k^2 evaluations per site.
.aghq_poisson_unique_objective <- function(data, par, grid) {
  .aghq_poisson_unique_integrator(data, par, grid, holdout = NULL)
}

# NULL requests only the scalar objective. A logical holdout vector requests
# conditional moments at fixed parameters, using exactly the same adaptation.
.aghq_poisson_unique_integrator <- function(data, par, grid, holdout) {
  panel <- .aghq_poisson_check_data(data)
  layout <- .aghq_poisson_check_par(par, panel$p, panel$n_fixed)
  grid <- .aghq_poisson_check_grid(grid)
  n <- panel$n
  p <- panel$p
  cell <- panel$cell
  Y <- numeric(panel$size)
  Y[cell] <- as.vector(data$y)
  moments <- !is.null(holdout)
  hidden <- if (moments) cell[holdout] else integer()
  Y[hidden] <- 0
  fixed <- layout$fixed
  loading <- layout$loading
  diagonal <- layout$diagonal
  n_par <- length(par)
  par_names <- as.vector(names(par), mode = "character")
  offset <- as.vector(data$offset_vec)
  normal_constant <- log(2 * pi) / 2
  log_factorial <- lgamma(Y + 1)
  if (any(!is.finite(log_factorial))) {
    cli::cli_abort(c(
      "Invalid Poisson response scale.",
      "x" = "The log factorial of at least one response is not finite.",
      ">" = "Check the count units and supply counts within the representable likelihood range."
    ))
  }
  nodes <- grid$nodes
  k <- length(nodes)
  # Standard-normal quadrature weights include the change of measure.
  log_sum <- function(values) {
    shift <- do.call(pmax, unname(values))
    # An all-minus-infinity row has zero mass, not an undefined shift.
    safe_shift <- shift
    safe_shift[!is.finite(safe_shift)] <- 0
    safe_shift + log(Reduce(`+`, lapply(values, function(value) exp(value - safe_shift))))
  }
  function(par) {
    if (!.aghq_poisson_vector(par, FALSE) || length(par) != n_par ||
        (!is.null(names(par)) &&
         !identical(as.vector(names(par), mode = "character"), par_names))) {
      cli::cli_abort(c(
        "Invalid nested Poisson objective parameter vector.",
        "x" = "The evaluation vector must have the original length and parameter order.",
        ">" = "Pass the original numeric parameter layout or an unnamed vector in that same order."
      ))
    }
    # Optimisers can propose non-finite values. A log-SD of -Inf is the
    # exact zero-variance boundary used by the profile diagnostic.
    if (any(!is.finite(par[-diagonal])) || anyNA(par[diagonal]) ||
        any(par[diagonal] == Inf)) return(Inf)
    base <- numeric(panel$size)
    base[cell] <- as.numeric(data$X_fix %*% par[fixed]) + offset
    lambda <- par[loading]
    sd <- exp(par[diagonal])
    if (any(!is.finite(c(base, lambda, sd)))) return(Inf)

    sigma <- rep(sd, each = n)
    sigma[hidden] <- 0
    active <- sigma > 0
    outer_density <- function(shared, collect = FALSE) {
      eta <- base + rep(lambda, each = n) * rep(shared, p)
      if (any(!is.finite(eta))) return(rep(-Inf, n))
      if (collect) predictor <- eta
      eta[hidden] <- 0
      # Solve v + sigma*exp(eta + sigma*v) = sigma*y. The
      # zero-Psi limit avoids solving a disappearing random effect.
      z <- numeric(length(Y))
      if (any(active)) {
        # Start from an upper bound on the root, so Newton steps
        # decrease monotonically for this convex score equation.
        z[active] <- pmin(sigma[active] * Y[active],
          pmax(0, (log(pmax(Y[active], 1)) - eta[active]) / sigma[active]))
        # At a large positive predictor, starting at zero can cost one
        # iteration per log unit. A tighter upper bound follows from
        # exp(eta + sigma*z) = y - z/sigma: when log rate >= 0 its
        # RHS is at most y + eta/sigma^2. Otherwise zero bounds log rate.
        # Retain the objective's rejection of overflow-scale trial means.
        high <- active & eta > 0 & eta <= log(.Machine$double.xmax)
        if (any(high)) {
          bound <- log(pmax(1, Y[high] + eta[high] / sigma[high]^2))
          z[high] <- pmin(z[high], (bound - eta[high]) / sigma[high])
        }
      }
      for (i in seq_len(60L)) {
        mean <- exp(eta + sigma * z)
        step <- (sigma * (Y - mean) - z) / (1 + sigma^2 * mean)
        if (any(!is.finite(step))) return(rep(-Inf, n))
        z <- z + step
        if (max(abs(step)) < 1e-9) break
      }
      if (max(abs(step)) >= 1e-9) return(rep(-Inf, n))
      scale <- 1 / sqrt(1 + sigma^2 * exp(eta + sigma * z))
      if (any(!is.finite(scale) | scale <= 0)) return(rep(-Inf, n))
      terms <- lapply(seq_len(k), function(j) {
        u <- z + scale * nodes[j]
        log_mean <- eta + sigma * u
        Y * log_mean - exp(log_mean) - log_factorial -
          u^2 / 2 - normal_constant + grid$logw[j]
      })
      col_total <- log_sum(terms) + log(scale)
      col_total[hidden] <- 0
      density <- rowSums(matrix(col_total, n, p)) + stats::dnorm(shared, log = TRUE)
      if (!collect) return(density)
      .aghq_poisson_inner_moments(density, shared, predictor, sigma,
                                  z, scale, nodes, terms)
    }
    # Golden-section searches share the density evaluations across sites.
    lo <- rep(-12, n)
    hi <- rep(12, n)
    ratio <- (sqrt(5) - 1) / 2
    left_point <- hi - ratio * (hi - lo)
    right_point <- lo + ratio * (hi - lo)
    left_value <- outer_density(left_point)
    right_value <- outer_density(right_point)
    for (i in seq_len(38L)) {
      if (any(!is.finite(left_value) | !is.finite(right_value))) return(Inf)
      keep_left <- left_value >= right_value
      hi <- ifelse(keep_left, right_point, hi)
      lo <- ifelse(keep_left, lo, left_point)
      candidate <- ifelse(keep_left, hi - ratio * (hi - lo),
                          lo + ratio * (hi - lo))
      value <- outer_density(candidate)
      old_left_point <- left_point
      left_point <- ifelse(keep_left, candidate, right_point)
      right_point <- ifelse(keep_left, old_left_point, candidate)
      old_left <- left_value
      left_value <- ifelse(keep_left, value, right_value)
      right_value <- ifelse(keep_left, old_left, value)
    }
    mode <- (lo + hi) / 2
    step <- 0.002
    peak <- outer_density(mode)
    curvature <- (2 * peak - outer_density(mode + step) -
                    outer_density(mode - step)) / step^2
    if (any(!is.finite(curvature) | curvature <= 0 | abs(mode) > 11.9)) return(Inf)
    scale <- 1 / sqrt(curvature)
    if (moments) {
      rows <- lapply(nodes, function(node) {
        outer_density(mode + scale * node, collect = TRUE)
      })
      if (!all(vapply(rows, is.list, logical(1)))) return(Inf)
      return(.aghq_poisson_outer_moments(rows, grid$logw, scale, hidden,
                                         matrix(base, n, p), lambda, sd))
    }
    terms <- lapply(seq_len(k), function(j) {
      outer_density(mode + scale * nodes[j]) + grid$logw[j]
    })
    ans <- -sum(log_sum(terms) + log(scale))
    if (is.finite(ans)) ans else Inf
  }
}

.aghq_poisson_unique_fit <- function(data, opt, k, control) {
  .aghq_poisson_check_k(k)
  if (!is.list(opt) || is.data.frame(opt) || is.null(opt[["par"]])) {
    cli::cli_abort(c(
      "Invalid nested Poisson optimiser result {.arg opt}.",
      "x" = "The starting optimisation result must contain a parameter vector named par.",
      ">" = "Supply the original optimiser result with its named fitted parameters."
    ))
  }
  if (!is.null(control) && (!is.list(control) || is.data.frame(control))) {
    cli::cli_abort(c(
      "Invalid Poisson AGHQ {.arg control}.",
      "x" = "The control settings must be a list or NULL.",
      ">" = "Use {.code gllvmTMBcontrol()} or a list of AGHQ settings."
    ))
  }
  start <- opt[["par"]]
  panel <- .aghq_poisson_check_data(data)
  layout <- .aghq_poisson_check_par(start, panel$p, panel$n_fixed, finite = TRUE)
  diagonal <- layout$diagonal
  loading <- layout$loading
  ridge <- control[["aghq_ridge"]] %||% 2
  if (!.aghq_poisson_vector(ridge, FALSE) || length(ridge) != 1L ||
      is.na(ridge) || ridge <= 0) {
    cli::cli_abort(c(
      "Invalid Poisson aghq_ridge.",
      "x" = "The ridge scale must be a single positive number or positive infinity.",
      ">" = "Use a positive penalty scale or {.code aghq_ridge = Inf} for unpenalised loadings."
    ))
  }
  multistart <- control[["aghq_multistart"]]
  if (!is.null(multistart) && (!is.logical(multistart) ||
      !is.null(dim(multistart)) || length(multistart) != 1L || is.na(multistart))) {
    cli::cli_abort(c(
      "Invalid Poisson aghq_multistart.",
      "x" = "The multistart setting must be one non-missing logical value or NULL.",
      ">" = "Set {.code aghq_multistart = TRUE} or {.code aghq_multistart = FALSE}."
    ))
  }
  if (any(!is.finite(exp(start[diagonal])))) {
    cli::cli_abort(c(
      "Invalid nested Poisson starting log-SDs.",
      "x" = "Exponentiating the starting theta_diag_B values overflows.",
      ">" = "Supply log-standard deviations whose standard deviations are finite."
    ))
  }
  fn <- .aghq_poisson_unique_objective(data, start, .gllvmTMB_aghq_grid(1L, k))
  # Optimise SDs with a small positive floor for TMB's log-SD report.
  floor_sd <- 1e-6
  convert <- function(par) {
    par[diagonal] <- log(pmax(par[diagonal], floor_sd))
    par
  }
  criterion <- function(par) {
    value <- fn(convert(par))
    if (!is.finite(value)) return(1e100)
    penalty <- if (is.finite(ridge)) sum((par[loading] / ridge)^2) / 2 else 0
    score <- value + penalty
    if (is.finite(score)) score else 1e100
  }
  warm <- start
  warm[diagonal] <- pmax(exp(warm[diagonal]), 0.03)
  starts <- list(warm)
  if (is.null(multistart) || multistart) {
    alternate <- warm
    alternate[diagonal] <- 0.4
    alternate[loading] <- ifelse(warm[loading] < 0, -0.4, 0.4)
    starts[[2L]] <- alternate
  }
  lower <- rep(-Inf, length(start))
  lower[diagonal] <- floor_sd
  fits <- lapply(starts, function(init) tryCatch(
    .aghq_poisson_optim(init, criterion, lower),
    error = function(e) NULL
  ))
  scores <- vapply(fits, function(fit) {
    if (is.null(fit) || !isTRUE(fit$convergence == 0L) ||
        !.aghq_poisson_vector(fit$value, FALSE) || length(fit$value) != 1L ||
        !is.finite(fit$value) || !.aghq_poisson_vector(fit$par, FALSE) ||
        length(fit$par) != length(start) || any(!is.finite(fit$par))) Inf else fit$value
  }, numeric(1))
  if (all(!is.finite(scores)) || min(scores) >= 1e100) return(NULL)
  best <- which.min(scores)
  fit <- fits[[best]]
  opt$par <- convert(fit$par)
  opt$objective <- fn(opt$par)
  if (!is.finite(opt$objective)) return(NULL)
  opt$convergence <- fit$convergence
  opt$message <- fit$message
  opt$evaluations <- fit$counts
  opt$iterations <- NULL
  opt$optimizer_used <- "L-BFGS-B"
  opt$pass_history <- NULL
  opt$passes_requested <- NULL
  opt$passes_accepted <- NULL
  list(opt = opt, fn = fn, info = list(
    used = TRUE, k = as.integer(k), route = "poisson_rank1",
    blocks = c("z_B", "s_B"),
    nested_poisson = TRUE, ridge_tau = ridge, penalised = is.finite(ridge),
    optimizer = "L-BFGS-B", converged = TRUE, n_starts = length(starts),
    start_used = best, par_shift = max(abs(opt$par - start)),
    reason = "nested quadrature for rank-one Poisson shared and unique effects",
    ## `converged` is TRUE by construction here: the route does not measure it.
    stop_reason = paste0(fit$message, " (converged is TRUE by construction, not measured)")))
}

.aghq_poisson_report_backend <- function(obj, fn, par) {
  if (!(is.list(obj) || is.environment(obj)) || !is.function(obj[["fn"]])) {
    cli::cli_abort(c(
      "Invalid Poisson report backend {.arg obj}.",
      "x" = "The original backend must contain a callable fn component.",
      ">" = "Supply the original TMB objective object before replacing its evaluation functions."
    ))
  }
  if (!is.function(fn)) {
    cli::cli_abort(c(
      "Invalid Poisson report objective {.arg fn}.",
      "x" = "The replacement objective is not a function.",
      ">" = "Supply the callable nested AGHQ objective returned by the fit."
    ))
  }
  if (!.aghq_poisson_vector(par, FALSE) || !length(par) || any(!is.finite(par))) {
    cli::cli_abort(c(
      "Invalid Poisson report parameters {.arg par}.",
      "x" = "The report parameters must be a nonempty finite numeric vector.",
      ">" = "Supply the fitted parameter vector in the original backend order."
    ))
  }
  n_par <- length(par)
  check_point <- function(point) {
    if (!.aghq_poisson_vector(point, FALSE) || length(point) != n_par ||
        any(!is.finite(point))) {
      cli::cli_abort(c(
        "Invalid Poisson derivative parameters.",
        "x" = "The derivative point must be a finite numeric vector of length {n_par}.",
        ">" = "Evaluate the gradient or Hessian at a finite point in the fitted parameter layout."
      ))
    }
    invisible(NULL)
  }
  force(fn)
  obj$fn(par)
  obj$fn <- fn
  obj$gr <- function(par) {
    check_point(par)
    point <- as.double(par)
    names(point) <- names(par)
    gradient <- stats::numericDeriv(quote(fn(point)), "point",
                                    rho = environment(), central = TRUE)
    as.numeric(attr(gradient, "gradient"))
  }
  obj$he <- function(par) {
    check_point(par)
    stats::optimHess(par, fn, obj$gr)
  }
  obj
}

.aghq_poisson_optim <- function(init, criterion, lower) {
  if (!.aghq_poisson_vector(init, FALSE) || !length(init) || any(!is.finite(init))) {
    cli::cli_abort(c(
      "Invalid Poisson optimiser starting vector {.arg init}.",
      "x" = "The initial parameters must be a nonempty finite numeric vector.",
      ">" = "Supply one finite starting value per parameter."
    ))
  }
  if (!is.function(criterion)) {
    cli::cli_abort(c(
      "Invalid Poisson optimiser {.arg criterion}.",
      "x" = "The optimisation criterion must be a function.",
      ">" = "Supply a function returning one finite objective value for a parameter vector."
    ))
  }
  if (!.aghq_poisson_vector(lower, FALSE) ||
      !(length(lower) %in% c(1L, length(init))) || anyNA(lower) ||
      any(lower == Inf)) {
    cli::cli_abort(c(
      "Invalid Poisson optimiser lower bounds.",
      "x" = "The lower bounds must be finite or negative infinity, with length one or the length of init.",
      ">" = "Use {.code -Inf} for unconstrained parameters and a finite lower bound for each constrained parameter."
    ))
  }
  stats::optim(init, criterion, method = "L-BFGS-B", lower = lower,
               control = list(factr = 1e5, pgtol = 1e-5, maxit = 200,
                              ndeps = rep(1e-5, length(init))))
}
