## Conditional uncertainty for ordinal AGHQ (#1739). All model parameters
## stay fixed, including any fitted with a prior. The likelihood below is
## the observed-data contribution only. There is no interval calibration.
##
## Compute log{F(upper - eta) - F(lower - eta)} in the smaller tail.
## Subtracting two ordinary CDFs can turn a possible category into a zero.
.aghq_ordinal_logprob <- function(eta, lower, upper, family) {
  cdf <- if (family == 14L) stats::pnorm else stats::plogis
  if (lower == -Inf) return(cdf(upper - eta, log.p = TRUE))
  if (upper == Inf) return(cdf(eta - lower, log.p = TRUE))
  width <- upper - lower
  if (family == 20L) {
    # F(a) - F(b) = F(a) F(-b) (1 - exp(b-a)) for the logistic CDF.
    return(cdf(upper - eta, log.p = TRUE) + cdf(eta - lower, log.p = TRUE) +
             log(-expm1(-width)))
  }
  mid <- lower + width / 2 - eta
  if (width <= sqrt(.Machine$double.eps)) {
    # The two log CDFs can coincide. Midpoint error is O(width^2)
    # relative to the mass at representable normal tail probabilities.
    return(log(width) + stats::dnorm(mid, log = TRUE))
  }
  flip <- mid > 0
  hi <- cdf(ifelse(flip, eta - lower, upper - eta), log.p = TRUE)
  lo <- cdf(ifelse(flip, eta - upper, lower - eta), log.p = TRUE)
  out <- hi + log(-expm1(lo - hi))
  out[hi == -Inf] <- -Inf
  out
}

## One column per category of each missing row, in model-row order.
## Given z, different rows are independent. Within a row, the categories
## are mutually exclusive. Keeping the indicators avoids assuming that
## the distances between consecutive categories are equal.
.aghq_ordinal_missing <- function(rows, prob, weights, centered_scores) {
  sizes <- vapply(prob, ncol, integer(1))
  P <- do.call(cbind, prob)
  p <- colSums(weights * P)
  centered <- sweep(P, 2L, p)
  weighted <- weights * centered
  V <- crossprod(sqrt(weights) * centered)
  predictive <- V
  index <- rep(rows, sizes)
  for (i in rows) {
    j <- which(index == i)
    # diag(p) - p p'. Sum the other probabilities for the complement
    # so the variance survives even when the largest p rounds to one.
    block <- -tcrossprod(p[j])
    diag(block) <- 0
    diag(block) <- -rowSums(block)
    predictive[j, j] <- block
  }
  list(model_row = index, category = sequence(sizes), probability = p,
       probability_cov = V, predictive_cov = predictive,
       score_cov = crossprod(centered_scores, weighted))
}

## Shared checks for the stored fit. TMB packs each inverse Cholesky
## factor by row. fit$tmb_data has the original placeholder adaptation,
## so only read the final mode and factor from the quadrature tape.
.aghq_ordinal_inputs <- function(fit) {
  invalid <- function(detail) {
    cli::cli_abort(c(
      "Cannot compute conditional ordinal AGHQ moments.",
      "x" = "{detail}",
      ">" = "Refit an ordinal logit or probit model with one or two latent axes, unique = FALSE and explicit AGHQ nodes. Retain the fitted TMB object and check AGHQ convergence."
    ), class = "gllvmTMB_aghq_ordinal_fit")
  }
  if (!inherits(fit, "gllvmTMB_multi") || !is.list(fit) ||
      !is.list(fit$aghq) || !identical(.aghq_route(fit), "template") ||
      !identical(fit$aghq$blocks, "z_B") || !isTRUE(fit$aghq$converged)) {
    invalid("A converged loadings-only AGHQ fit is required.")
  }
  if (!is.list(fit$tmb_data) || !is.list(fit$report) || !is.list(fit$tmb_obj) ||
      !(is.environment(fit$tmb_obj$env) || is.list(fit$tmb_obj$env))) {
    invalid("The model data, report or quadrature tape is missing.")
  }
  data <- fit$tmb_data
  report <- fit$report
  tape <- fit$tmb_obj$env$data
  n <- data$n_sites
  d <- data$d_B
  p <- data$n_traits
  finite_matrix <- function(x, nr, nc) {
    is.matrix(x) && is.numeric(x) && nrow(x) == nr && ncol(x) == nc &&
      all(is.finite(x))
  }
  if (!is.list(tape) || !.aghq_is_count(n) || !.aghq_is_count(p) || !.aghq_is_count(d) ||
      d > 2L || d > p || !finite_matrix(report$Lambda_B, p, d) ||
      !finite_matrix(tape$aghq_mode, n, d) ||
      !finite_matrix(tape$aghq_Lt, n, d * d)) {
    invalid("The loadings, modes or quadrature factors are missing or incompatible.")
  }
  root <- tape$aghq_Lt
  if (any(root[, 1L] <= 0) ||
      (d == 2L && (any(root[, 3L] != 0) || any(root[, 4L] <= 0)))) {
    invalid("The inverse Cholesky factors must be upper triangular with positive diagonals.")
  }
  finite_vector <- function(x, size) {
    is.numeric(x) && is.null(dim(x)) && length(x) == size && all(is.finite(x))
  }
  logdet <- log(root[, 1L])
  if (d == 2L) logdet <- logdet + log(root[, 4L])
  mode <- fit$aghq[["z_B_mode"]]
  if (!finite_vector(tape$aghq_logdet, n) ||
      any(abs(logdet - tape$aghq_logdet) > 1e-10) ||
      (!is.null(mode) && (!finite_matrix(mode, d, n) ||
                         any(mode != t(tape$aghq_mode))))) {
    invalid("The stored modes or log determinants disagree with the quadrature tape.")
  }
  index <- function(x, size, limit) {
    finite_vector(x, size) && all(x == floor(x) & x >= 0 & x < limit)
  }
  N <- length(data$y)
  if (!N || !index(data$site_id, N, n) || !index(data$trait_id, N, p) ||
      !index(data$is_y_observed, N, 2) ||
      !finite_vector(data$family_id_vec, N) ||
      !all(data$family_id_vec %in% c(14L, 20L)) ||
      !finite_vector(report$eta, N) || !finite_vector(data$weights_i, N) ||
      any(data$weights_i < 0)) {
    invalid("Check the ordinal families, row indices, mask, weights and predictors.")
  }
  count <- data$n_ordinal_cuts_per_trait
  off <- data$ordinal_offset_per_trait
  cuts <- report$ordinal_cutpoints
  # When every trait is binary the template may report one inert slot.
  if (!index(count, p, length(cuts) + 1) || !finite_vector(off, p) ||
      !all(off == c(0, cumsum(count))[seq_len(p)]) ||
      !(finite_vector(cuts, sum(count)) ||
        (sum(count) == 0L && finite_vector(cuts, 1L)))) {
    invalid("The packed ordinal cutpoints do not match the trait counts.")
  }
  bounds <- lapply(seq_len(p), function(t) {
    b <- c(-Inf, 0, cuts[off[t] + seq_len(count[t])], Inf)
    if (any(diff(b) <= 0)) invalid("Each trait needs strictly increasing cutpoints.")
    b
  })
  observed <- data$is_y_observed == 1L
  y <- data$y[observed]
  trait <- data$trait_id + 1L
  if (!is.numeric(data$y) || !is.null(dim(data$y)) ||
      any(!is.finite(y) | y != floor(y) | y < 1 | y > count[trait[observed]] + 2)) {
    invalid("The observed ordinal responses must be integer levels within each trait's range.")
  }
  site <- data$site_id + 1L
  loading <- report$Lambda_B[trait, , drop = FALSE]
  eta <- report$eta
  if (isTRUE(fit$aghq$report_eta_includes_z_B)) {
    eta <- eta - rowSums(loading * tape$aghq_mode[site, , drop = FALSE])
  }
  list(mode = tape$aghq_mode, root = root, logdet = logdet, eta = eta, loading = loading,
       bounds = bounds, trait = trait, observed = observed,
       rows = split(seq_len(N), factor(site, levels = seq_len(n))))
}

## Evaluate at the fitted order or refine k without re-optimising. scores
## are posterior means (sites x axes), cov is axes x axes x sites and
## missing[[s]] is NULL if site s has no masked responses.
.aghq_ordinal_conditional <- function(fit, k = fit$aghq[["k"]]) {
  input <- .aghq_ordinal_inputs(fit)
  if (!.aghq_is_count(k, minimum = 2L)) {
    cli::cli_abort(c(
      "Ordinal score uncertainty requires at least two nodes per axis.",
      ">" = "Choose a whole node count such as {.code k = 9L}."
    ), class = "gllvmTMB_aghq_ordinal_nodes")
  }
  data <- fit$tmb_data
  n <- data$n_sites
  d <- data$d_B
  grid <- .aghq_grid(d, k)
  scores <- matrix(0, n, d)
  cov <- array(0, c(d, d, n))
  loglik <- numeric(n)
  missing <- vector("list", n)
  for (s in seq_len(n)) {
    root <- matrix(input$root[s, ], d, d, byrow = TRUE)
    z <- sweep(tcrossprod(grid$nodes, root), 2L, input$mode[s, ], "+")
    mass <- grid$logw - (rowSums(z^2) + d * log(2 * pi)) / 2
    rows <- input$rows[[s]]
    masked <- rows[!input$observed[rows]]
    prob <- vector("list", length(masked))
    for (i in rows) {
      b <- input$bounds[[input$trait[i]]]
      eta <- input$eta[i] + as.vector(z %*% input$loading[i, ])
      family <- data$family_id_vec[i]
      if (input$observed[i]) {
        y <- data$y[i]
        lp <- .aghq_ordinal_logprob(eta, b[y], b[y + 1L], family)
        # Match the native ordinal likelihood's underflow guard.
        mass <- mass + data$weights_i[i] * pmax(lp, log(1e-300))
      } else {
        prob[[match(i, masked)]] <- vapply(seq_len(length(b) - 1L), function(j) {
          exp(.aghq_ordinal_logprob(eta, b[j], b[j + 1L], family))
        }, numeric(nrow(z)))
      }
    }
    peak <- max(mass)
    if (!is.finite(peak) || any(!is.finite(z)) ||
        any(!vapply(prob, function(p) all(is.finite(p)), logical(1)))) {
      cli::cli_abort(c(
        "Ordinal quadrature failed at site {s}.",
        ">" = "Check the fitted loadings, cutpoints and quadrature factors before interpreting this site."
      ), class = "gllvmTMB_aghq_ordinal_numeric")
    }
    w <- exp(mass - peak)
    loglik[s] <- input$logdet[s] + peak + log(sum(w))
    w <- w / sum(w)
    scores[s, ] <- colSums(w * z)
    centered <- sweep(z, 2L, scores[s, ])
    cov[, , s] <- crossprod(sqrt(w) * centered)
    if (length(masked)) {
      missing[[s]] <- .aghq_ordinal_missing(masked, prob, w, centered)
    }
  }
  list(k = k, loglik = loglik, scores = scores, cov = cov, missing = missing)
}
