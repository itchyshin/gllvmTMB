# Conditional moments of z_B given observed binomial rows, at fixed estimates.
# A loading penalty is constant in z and cancels when the weights are
# normalised. The public inference guard still excludes fixed-effect priors.
.aghq_ordination <- function(fit, ord, level) {
  a <- fit$aghq
  x <- fit$tmb_data
  d <- fit$d_B
  n <- fit$n_sites
  if (level != "B" || !is.list(a) || !isTRUE(a$used) ||
      !(identical(a$route, "template") || identical(a$route, "bernoulli_rank2")) ||
      !identical(a$blocks, "z_B") || !.aghq_is_count(d) || d > 2L ||
      !isTRUE(fit$use$rr_B) || isTRUE(fit$use$diag_B) ||
      isTRUE(fit$use$rr_B_slope) || isTRUE(fit$use$rr_B_slope_col) ||
      !is.list(x) || !length(x$family_id_vec) ||
      !isTRUE(all(x$family_id_vec == .valid_family[["binomial"]])) ||
      length(unique(x$link_id_vec)) != 1L ||
      !all(x$link_id_vec %in% .valid_link[c("logit", "probit")])) {
    cli::cli_abort(c(
      "Conditional score moments require a one- or two-axis binomial logit or probit AGHQ fit.",
      ">" = "Use a single unit-level {.code latent()} term with {.code unique = FALSE}, or use {.fn getLV} for point scores."
    ), class = "gllvmTMB_aghq_ordination_unsupported")
  }
  if (!isTRUE(a$converged) || !isTRUE(fit$opt$convergence == 0)) {
    cli::cli_abort(c(
      "Conditional score moments require a converged AGHQ fit.",
      ">" = "Inspect {.fn check_gllvmTMB} and refit before computing score uncertainty."
    ), class = "gllvmTMB_aghq_ordination_unconverged")
  }

  invalid <- function(detail) {
    cli::cli_abort(c(
      "The retained binomial AGHQ data and score estimates are inconsistent.",
      "x" = "{detail}",
      ">" = "Refit the model and pass the unchanged fit with its original data and scores."
    ), class = "gllvmTMB_aghq_ordination_invalid")
  }
  m <- length(x$y)
  fields <- c("y", "n_trials", "site_id", "trait_id", "is_y_observed",
              "family_id_vec", "link_id_vec", "weights_i", "offset_vec")
  row_vector <- function(v) is.numeric(v) && is.null(dim(v)) && length(v) == m
  valid_matrix <- function(A, nr, nc) {
    is.matrix(A) && is.numeric(A) && all(dim(A) == c(nr, nc)) && all(is.finite(A))
  }
  if (!m || !.aghq_is_count(n) || !.aghq_is_count(fit$n_traits) ||
      !all(vapply(x[fields], row_vector, logical(1))) ||
      !all(x$is_y_observed %in% 0:1) ||
      !valid_matrix(ord$scores, n, d) ||
      !valid_matrix(ord$loadings, fit$n_traits, d) ||
      !all(x$site_id %in% (seq_len(n) - 1L)) ||
      !all(x$trait_id %in% (seq_len(fit$n_traits) - 1L))) {
    invalid("Check the row indices, observation mask, scores and loadings.")
  }
  obs <- which(x$is_y_observed == 1)
  counts <- function(v) all(is.finite(v) & v >= 0 & v == floor(v))
  if (!length(obs) || !counts(x$y[obs]) || !counts(x$n_trials[obs]) ||
      any(x$y[obs] > x$n_trials[obs]) ||
      !isTRUE(all(x$weights_i[obs] == 1))) {
    invalid("Observed rows need valid success and trial counts and unit weights.")
  }
  # Rebuild only the fixed predictor. report$eta can already include the
  # conditional mode, which would add the same latent contribution twice.
  par <- fit$opt$par
  beta <- par[names(par) == "b_fix"]
  if (!is.numeric(beta) || !all(is.finite(beta)) ||
      !is.matrix(x$X_fix) || !is.numeric(x$X_fix) ||
      !all(dim(x$X_fix) == c(m, length(beta)))) {
    invalid("The fixed design and coefficient vector do not match.")
  }
  base <- as.numeric(x$X_fix %*% beta) + x$offset_vec
  if (any(!is.finite(base[obs]))) invalid("The fitted predictors must be finite.")

  scores <- se <- ord$scores
  V <- array(0, c(d, d, n), dimnames = list(colnames(scores), colnames(scores),
                                            rownames(scores)))
  groups <- split(obs, factor(x$site_id[obs] + 1L, levels = seq_len(n)))
  probit <- x$link_id_vec[1L] == .valid_link[["probit"]]
  # Reuse each rule across units. Only build higher orders if needed.
  orders <- c(9L, 17L, 25L, 33L, 49L, 65L, 97L, 129L)
  grids <- list()
  nodes <- integer(n)
  for (s in seq_len(n)) {
    ii <- groups[[s]]
    if (!length(ii)) {
      scores[s, ] <- 0
      se[s, ] <- 1
      V[, , s] <- diag(d)
      next
    }
    mode <- ord$scores[s, ]
    L <- ord$loadings[x$trait_id[ii] + 1L, , drop = FALSE]
    y <- x$y[ii]
    trials <- x$n_trials[ii]
    eta <- base[ii] + as.numeric(L %*% mode)
    # Observed negative Hessian in z is I + L' W L. For probit, each
    # success contributes r(t)(r(t)+t), r = normal density / normal CDF.
    if (probit) {
      mills <- function(t) exp(stats::dnorm(t, log = TRUE) - stats::pnorm(t, log.p = TRUE))
      r <- mills(eta)
      q <- mills(-eta)
      score <- y * r - (trials - y) * q
      weight <- y * r * (r + eta) + (trials - y) * q * (q - eta)
    } else {
      p <- stats::plogis(eta)
      score <- y - trials * p
      weight <- trials * p * stats::plogis(-eta)
    }
    H <- diag(d) + crossprod(L, L * weight)
    R <- tryCatch(chol(H), error = function(e) NULL)
    if (is.null(R) || any(!is.finite(R)) ||
        !isTRUE(max(abs(forwardsolve(t(R), crossprod(L, score) - mode))) < 1e-4)) {
      invalid(paste("The stored mode or curvature does not match unit", s))
    }
    previous <- NULL
    for (k in orders) {
      key <- as.character(k)
      if (is.null(grids[[key]])) grids[[key]] <- .aghq_grid(d, k)
      moment <- .aghq_score_moments(grids[[key]], R, mode, L, base[ii], y, trials, probit)
      if (!is.null(moment) && !is.null(previous) &&
          max(abs(moment$mean - previous$mean), abs(moment$cov - previous$cov)) < 1e-7) {
        nodes[s] <- k
        break
      }
      previous <- moment
    }
    if (!nodes[s]) {
      cli::cli_abort(c(
        "Conditional score moments did not stabilise for unit {s} by {max(orders)} nodes per axis.",
        ">" = "Check the loadings and fit diagnostics, or use {.fn getLV} for conditional modes only."
      ), class = "gllvmTMB_aghq_ordination_unstable")
    }
    scores[s, ] <- moment$mean
    V[, , s] <- moment$cov
    se[s, ] <- sqrt(diag(moment$cov))
  }
  structure(list(scores = scores, se = se, cov = V, level = "unit",
                 method = "aghq_conditional", nodes = nodes),
            class = "gllvmTMB_ordination_uncertainty")
}

.aghq_score_moments <- function(grid, R, mode, L, base, y, trials, probit) {
  # grid$logw includes the Hermite correction. The site Jacobian and
  # Gaussian normalising constant cancel in this ratio of integrals.
  z <- backsolve(R, t(grid$nodes)) + mode
  log_mass <- grid$logw - colSums(z^2) / 2
  inv <- if (probit) stats::pnorm else stats::plogis
  for (j in seq_along(y)) {
    eta <- base[j] + as.numeric(L[j, , drop = FALSE] %*% z)
    # The binomial coefficient cancels. Take both tails on the log scale
    # so a rare success or failure cannot round to zero before taking logs.
    ll <- 0
    if (y[j] > 0) ll <- y[j] * inv(eta, log.p = TRUE)
    if (trials[j] > y[j]) ll <- ll + (trials[j] - y[j]) * inv(-eta, log.p = TRUE)
    log_mass <- log_mass + (ll - max(ll))
  }
  if (!is.finite(max(log_mass))) return(NULL)
  w <- exp(log_mass - max(log_mass))
  w <- w / sum(w)
  mu <- as.numeric(z %*% w)
  centered <- z - mu
  V <- crossprod(t(centered) * sqrt(w))
  if (any(!is.finite(V)) || any(diag(V) <= 0) || det(V) <= 0) return(NULL)
  list(mean = mu, cov = V)
}
