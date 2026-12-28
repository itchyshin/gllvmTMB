## Internal checks for small numerical fixtures. These do not change model
## fitting, public likelihood methods, or the admissible inference routes.

.w42_matrix <- function(x) {
  is.matrix(x) && is.numeric(x) && all(dim(x) > 0L) && all(is.finite(x))
}

.w42_chol <- function(x) {
  if (!.w42_matrix(x) || !isSymmetric(x, check.attributes = FALSE)) {
    cli::cli_abort(c(
      "The covariance or information matrix must be finite and symmetric.",
      ">" = "Check both triangles and the order of rows and columns."
    ))
  }
  tryCatch(chol(x), error = function(e) cli::cli_abort(c(
    "The covariance or information matrix is not positive definite.",
    ">" = "Check the variance and remove unidentified directions."
  )))
}

## #1792. Dense counterpart to GLLVModels.jl/src/reml.jl at one fixed V.
## Whiten with V = R'R and use QR to avoid forming the normal equations.
## A flat-prior integral adds q log(2*pi)/2 as well as the determinant
## correction. The separately maximised ML fit generally has a different V.
.w42_gaussian_reml <- function(y, X, V) {
  n <- length(y)
  if (!is.numeric(y) || !is.null(dim(y)) || any(!is.finite(y)) ||
      !.w42_matrix(X) || nrow(X) != n || ncol(X) >= n ||
      !is.matrix(V) || !all(dim(V) == n)) {
    cli::cli_abort(c(
      "Incompatible Gaussian response, design or covariance.",
      ">" = "Supply finite y of length n, n by q design X (0 < q < n) and n by n V."
    ))
  }
  R <- .w42_chol(V)
  z <- forwardsolve(t(R), y)
  design <- qr(forwardsolve(t(R), X))
  if (design$rank < ncol(X)) {
    cli::cli_abort(c(
      "The observed fixed-effect design is rank deficient.",
      ">" = "Remove redundant columns of X before comparing REML criteria."
    ))
  }
  profile <- -.5 * (n * log(2 * pi) + sum(qr.resid(design, z)^2)) - sum(log(diag(R)))
  correction <- -sum(log(abs(diag(qr.R(design)))))
  list(beta = qr.coef(design, z), profile_ml = profile, correction = correction,
       reml = profile + ncol(X) / 2 * log(2 * pi) + correction)
}

## Reconstruct the *Laplace* objective, not an exact non-Gaussian integral.
## At the joint mode z = Z' (y - mu) for standard normal scores and canonical
## links. The z normalising constant cancels. Only REML integrates beta too,
## so only that route includes X in the Hessian and retains q log(2*pi)/2.
.w42_count_laplace <- function(fit) {
  d <- fit$tmb_data
  eta <- as.numeric(fit$report$eta)
  if (d$family_id_vec[1L] == 1L) {
    mu <- d$n_trials * stats::plogis(eta)
    curvature <- mu * stats::plogis(-eta)
    ll <- lchoose(d$n_trials, d$y) + d$y * stats::plogis(eta, log.p = TRUE) +
      (d$n_trials - d$y) * stats::plogis(-eta, log.p = TRUE)
  } else {
    mu <- curvature <- exp(eta)
    ll <- d$y * eta - mu - lgamma(d$y + 1)
  }
  site <- outer(d$site_id, seq_len(d$n_sites) - 1L, "==")
  L <- fit$report$Lambda_B
  Z <- do.call(cbind, lapply(seq_len(ncol(L)), function(k) site * L[d$trait_id + 1L, k]))
  z <- crossprod(Z, d$y - mu)
  A <- if (fit$REML) cbind(Z, d$X_fix) else Z
  q <- ncol(A) - ncol(Z)
  H <- crossprod(A * sqrt(curvature))
  diag(H) <- diag(H) + c(rep(1, ncol(Z)), rep(0, q))
  sum(ll) - sum(z^2) / 2 + q / 2 * log(2 * pi) - sum(log(diag(.w42_chol(H))))
}

## Compare matched ordinary latent fits, in ML, REML, optional ridge-REML
## order. The loading prior acts on free theta_rr_B outside the integral.
## Priors on integrated fixed effects are currently refused by the fitter.
## Compare L L' to avoid choosing a sign or rotation. 'stable' tests numerical
## agreement and fit health only, with no implication about bias or coverage.
.w42_reml_audit <- function(ml, reml, prior_reml = NULL, tol = 1e-6) {
  fits <- list(ml, reml)
  if (!is.null(prior_reml)) fits[[3L]] <- prior_reml
  if (!is.numeric(tol) || length(tol) != 1L || !is.finite(tol) || tol <= 0 ||
      !all(vapply(fits, inherits, logical(1), "gllvmTMB_multi"))) {
    cli::cli_abort(c(
      "Invalid fits or numerical tolerance.",
      ">" = "Pass a matched ML and REML pair and a positive finite tolerance."
    ))
  }
  d <- ml$tmb_data
  id <- unique(d$family_id_vec)
  if (length(id) != 1L || !id %in% 0:2 || !all(d$link_id_vec == 0L) ||
      !all(d$is_y_observed == 1L & d$weights_i == 1) ||
      !isTRUE(d$use_rr_B == 1L) || isTRUE(d$use_diag_B == 1L)) {
    cli::cli_abort(c(
      "The audit requires an ordinary latent model with complete unweighted rows.",
      ">" = "Use latent(..., unique = FALSE) with Gaussian identity, binomial logit or Poisson log."
    ))
  }
  common <- setdiff(names(d), "REML")
  for (i in seq_along(fits)) {
    f <- fits[[i]]
    random <- if (i == 1L) "z_B" else c("b_fix", "z_B")
    if (!identical(f$REML, i > 1L) || !setequal(f$random, random) ||
        !identical(f$estimator_provenance$integration, "laplace") ||
        !identical(f$known_sigma_eps, ml$known_sigma_eps) ||
        !identical(f$lambda_constraint, ml$lambda_constraint) ||
        !identical(f$tmb_data[common], d[common])) {
      cli::cli_abort(c(
        "Incompatible integration blocks, data or model specification.",
        ">" = "Fit ML then REML by Laplace on the same data and design, with only site scores."
      ))
    }
    tau <- f$aghq$ridge_tau
    ridge <- is.numeric(tau) && length(tau) == 1L && is.finite(tau) && tau > 0
    if (!identical(f$estimator, c("ML", "REML", "MAP")[i]) ||
        ridge != (i == 3L) || isTRUE(f$aghq$penalised) != ridge) {
      cli::cli_abort(c(
        "Unexpected estimator or prior.",
        ">" = "Use unpenalised fits first and a finite loading ridge only on the third REML fit."
      ))
    }
  }
  ll <- vapply(fits, function(f) as.numeric(stats::logLik(f)), numeric(1))
  shared <- lapply(fits, function(f) tcrossprod(f$report$Lambda_B))
  variance <- do.call(cbind, lapply(shared, diag))
  residual <- rep(NA_real_, length(fits))
  gaussian <- NULL
  if (id == 0L) {
    residual <- vapply(fits, function(f) f$report$sigma_eps[1L]^2, numeric(1))
    same <- outer(d$site_id, d$site_id, "==")
    j <- d$trait_id + 1L
    dense <- lapply(seq_along(fits), function(i) {
      V <- same * shared[[i]][j, j]
      diag(V) <- diag(V) + residual[i]
      .w42_gaussian_reml(d$y - d$offset_vec, d$X_fix, V)
    })
    gaussian <- dense[[2L]]
    expected <- vapply(dense, function(x) x$reml, numeric(1))
    expected[1L] <- dense[[1L]]$profile_ml
  } else {
    expected <- vapply(fits, .w42_count_laplace, numeric(1))
  }
  penalty <- numeric(length(fits))
  if (!is.null(prior_reml)) {
    par <- prior_reml$opt$par
    penalty[3L] <- sum((par[names(par) == "theta_rr_B"] / prior_reml$aghq$ridge_tau)^2) / 2
  }
  objective <- vapply(fits, function(f) f$opt$objective, numeric(1))
  error <- cbind(logLik = ll - expected, objective = objective + expected - penalty)
  healthy <- vapply(fits, function(f) {
    isTRUE(f$opt$convergence == 0L) && identical(f$fit_health$convergence_status, "converged")
  }, logical(1))
  list(family = c("gaussian", "binomial", "poisson")[id + 1L],
       stable = all(healthy) && all(is.finite(error)) && all(abs(error) <= tol),
       healthy = healthy, logLik = ll, objective_error = error, gaussian = gaussian,
       prior_penalty = sum(penalty), shared_variance = variance,
       loading_norm = sqrt(colSums(variance)), residual_variance = residual,
       covariance_change = shared[[2L]] - shared[[1L]])
}

.w42_check_w <- function(w, single = FALSE) {
  if (!is.numeric(w) || !is.null(dim(w)) || !length(w) ||
      any(!is.finite(w) | w <= 0 | w >= 1) || anyDuplicated(w) ||
      (single && length(w) != 1L)) {
    cli::cli_abort(c(
      "Invalid source weight.",
      ">" = "Supply distinct finite weights strictly between 0 and 1, a single value for SEs."
    ))
  }
}

## #944, Fletcher et al. (2019), Eq. 10. Rows are additive log-likelihood
## contributions, columns are the same fixed parameter candidates in each
## source. A vector is one row of source totals. Never add two separately
## marginalised likelihoods if the sources share a latent random effect.
##
## The training profile is convex in w and can favour the extremes. For CV,
## supply two vectors of common spatial block labels. Refit on the remaining
## blocks at every w, then average the two held-out per-row means equally.
## This keeps the scoring target fixed across w. Ties take the first column
## or weight in input order. Weighting cannot identify confounded intercepts.
.w42_weight_grid <- function(loglik1, loglik2, w, blocks = NULL) {
  .w42_check_w(w)
  as_rows <- function(x) if (is.numeric(x) && is.null(dim(x))) rbind(x) else x
  a <- as_rows(loglik1)
  b <- as_rows(loglik2)
  if (!.w42_matrix(a) || !.w42_matrix(b) || ncol(a) != ncol(b) ||
      !identical(colnames(a), colnames(b))) {
    cli::cli_abort(c(
      "Incompatible source likelihoods.",
      ">" = "Supply finite log likelihoods with the same candidate columns in the same order."
    ))
  }
  joint <- function(x, y) {
    value <- outer(w, colSums(x)) + outer(1 - w, colSums(y))
    if (any(!is.finite(value))) {
      cli::cli_abort(c(
        "A weighted source total overflowed.",
        ">" = "Check the likelihood scale and reduce both sources by the same factor."
      ))
    }
    value
  }
  full <- joint(a, b)
  candidate <- max.col(full, ties.method = "first")
  profile <- full[cbind(seq_along(w), candidate)]
  out <- list(w = w, candidate = candidate, profile = profile,
              profile_w = w[which.max(profile)], cv = NULL, cv_w = NULL)
  if (is.null(blocks)) return(out)

  if (!is.list(blocks) || length(blocks) != 2L ||
      !all(lengths(blocks) == c(nrow(a), nrow(b))) ||
      any(vapply(blocks, function(x) !is.atomic(x) || !is.null(dim(x)) || anyNA(x),
                 logical(1)))) {
    cli::cli_abort(c(
      "Invalid cross-validation split.",
      ">" = "Supply a list of two vectors with one non-missing block label per source row."
    ))
  }
  ids <- lapply(blocks, as.character)
  folds <- unique(ids[[1L]])
  if (length(folds) < 2L || !setequal(folds, ids[[2L]])) {
    cli::cli_abort(c(
      "Cross-validation needs each source in every fold.",
      ">" = "Use the same blocks in both sources, with at least two distinct labels."
    ))
  }
  chosen <- matrix(NA_integer_, length(folds), length(w), dimnames = list(folds, NULL))
  cv <- numeric(length(w))
  for (k in seq_along(folds)) {
    i <- ids[[1L]] == folds[k]
    j <- ids[[2L]] == folds[k]
    train <- joint(a[!i, , drop = FALSE], b[!j, , drop = FALSE])
    idx <- max.col(train, ties.method = "first")
    chosen[k, ] <- idx
    cv <- cv + .5 * (colSums(a[i, idx, drop = FALSE]) / nrow(a) +
                     colSums(b[j, idx, drop = FALSE]) / nrow(b))
  }
  out$fold_candidate <- chosen
  out$cv <- cv
  out$cv_w <- w[which.max(cv)]
  out
}

## H1/H2 are unweighted total negative Hessians and S1/S2 have one score
## row per independent cluster, all at the same weighted estimate. For
## paired sources, align the clusters first to preserve cross terms.
## The sandwich conditions on w. It omits uncertainty from choosing w.
## Even at w = .5 the literal Eq. 10 Hessian is half the usual joint
## information. Its inverse is shown for comparison only. 'misweighted'
## records an external source-quality concern that scores cannot diagnose.
.w42_weight_se <- function(w, H1, H2, S1, S2, paired = FALSE, misweighted = FALSE) {
  .w42_check_w(w, single = TRUE)
  if ((!isTRUE(paired) && !isFALSE(paired)) || (!isTRUE(misweighted) && !isFALSE(misweighted)) ||
      !all(vapply(list(H1, H2, S1, S2), .w42_matrix, logical(1))) ||
      !isSymmetric(H1, check.attributes = FALSE) || !isSymmetric(H2, check.attributes = FALSE) ||
      ncol(H1) != ncol(H2) || ncol(S1) != ncol(H1) || ncol(S2) != ncol(H1)) {
    cli::cli_abort(c(
      "Incompatible information, scores or flags.",
      ">" = "Supply symmetric Hessians and finite score matrices in parameter order and logical flags."
    ))
  }
  labels <- Filter(Negate(is.null), list(rownames(H1), colnames(H1), rownames(H2),
                                        colnames(H2), colnames(S1), colnames(S2)))
  if (length(unique(labels)) > 1L) {
    cli::cli_abort(c(
      "The labelled parameters are inconsistent.",
      ">" = "Use the same parameter order for the Hessian axes and score columns."
    ))
  }
  if (paired && (nrow(S1) != nrow(S2) || !identical(rownames(S1), rownames(S2)))) {
    cli::cli_abort(c(
      "Paired scores must refer to the same clusters.",
      ">" = "Match and align the rows of the two score matrices."
    ))
  }
  bread <- w * H1 + (1 - w) * H2
  naive <- chol2inv(.w42_chol(bread))
  scores <- if (paired) w * S1 + (1 - w) * S2 else rbind(w * S1, (1 - w) * S2)
  sandwich <- crossprod(scores %*% naive)
  if (any(!is.finite(naive)) || any(!is.finite(sandwich))) {
    cli::cli_abort(c(
      "The variance calculation overflowed.",
      ">" = "Rescale the parameters and check for nearly singular information."
    ))
  }
  if (length(labels)) dimnames(naive) <- dimnames(sandwich) <- rep(labels[1L], 2L)
  list(naive = naive, sandwich = sandwich, naive_se = sqrt(diag(naive)),
       sandwich_se = sqrt(diag(sandwich)), weights_flagged = w != .5 || misweighted,
       naive_fenced = TRUE)
}

## #1907. Return row numbers after the first occurrence of each key. These
## are candidates for inspection, since repeated visits can be legitimate.
## Include species when present so different species at one site stay apart.
.w42_duplicate_keys <- function(
    data, keys = c("site", intersect(c("species", "trait"), names(data)))) {
  if (!is.data.frame(data) || !is.character(keys) || length(keys) < 2L ||
      anyNA(keys) || anyDuplicated(keys) || !all(keys %in% names(data)) ||
      anyDuplicated(names(data))) {
    cli::cli_abort(c(
      "Invalid long-format key.",
      ">" = "Supply distinct column names for site and species or trait, plus visit if needed."
    ))
  }
  key <- data[keys]
  if (!all(vapply(key, function(x) is.atomic(x) && is.null(dim(x)), logical(1))) ||
      anyNA(key)) {
    cli::cli_abort(c(
      "Each key must have one observed value per row.",
      ">" = "Resolve missing keys and use vector columns before looking for duplicates."
    ))
  }
  which(duplicated(key))
}

## #1905. Count rows rather than the sum of weights. Routed weights_i are
## likelihood multipliers even for binomial data (trials live in n_trials).
## Reuse the BIC convention after checking lengths to rule out recycling.
.w42_effective_nobs <- function(fit) {
  if (!inherits(fit, "gllvmTMB_multi") || !length(fit$tmb_data$y)) {
    cli::cli_abort(c(
      "No fitted response rows.",
      ">" = "Pass the fitted gllvmTMB model with its TMB data."
    ))
  }
  d <- fit$tmb_data
  w <- d$weights_i
  mask <- d$is_y_observed
  if (!is.numeric(w) || !is.null(dim(w)) || length(w) != length(d$y) ||
      any(!is.finite(w) | w < 0) || length(mask) != length(w) ||
      !(is.numeric(mask) || is.logical(mask)) || !is.null(dim(mask)) || !all(mask %in% 0:1)) {
    cli::cli_abort(c(
      "Invalid likelihood weights or response mask.",
      ">" = "Check for one weight (finite and non-negative) and one 0/1 observation flag per row."
    ))
  }
  .gllvmTMB_bic_n(fit)
}

## #2191. Ordinary d_max sweep. BIC can rise even as logLik improves.
## Compare each eligible likelihood to the best lower rank using the
## tolerance in GLLVModels.jl/src/model_selection.jl. Check the BIC penalty
## and minimiser separately. A partial grid cannot certify rank recovery.
.w42_rank_audit <- function(selection, true_d) {
  if (!inherits(selection, "gllvmTMB_select_lv") || !identical(selection$criterion, "bic") ||
      !is.data.frame(selection$table) || nrow(selection$table) < 2L ||
      !isTRUE(selection$d_max == nrow(selection$table)) ||
      !identical(selection$table$d, seq_len(nrow(selection$table))) ||
      !identical(names(selection$fits), as.character(selection$table$d)) ||
      !all(c("converged", "pd_hessian", "error", "npar", "logLik", "bic") %in%
           names(selection$table))) {
    cli::cli_abort(c(
      "Expected an ordinary BIC rank sweep.",
      ">" = "Run select_lv with criterion = 'bic' and d_max of at least two."
    ))
  }
  tab <- selection$table
  if (!is.numeric(true_d) || length(true_d) != 1L || !true_d %in% tab$d) {
    cli::cli_abort(c(
      "The generating rank must be in the sweep.",
      ">" = "Supply a positive integer rank between one and d_max."
    ))
  }
  eligible <- is.na(tab$error) & .select_lv_isTRUE_vec(tab$converged) &
    (is.na(tab$pd_hessian) | tab$pd_hessian) & is.finite(tab$logLik) &
    is.finite(tab$npar) & is.finite(tab$bic)
  if (!any(eligible)) {
    cli::cli_abort(c(
      "No eligible ranks with finite BIC.",
      ">" = "Inspect the fit errors and convergence flags before comparing ranks."
    ))
  }
  fits <- selection$fits[as.character(tab$d[eligible])]
  n <- vapply(fits, .w42_effective_nobs, numeric(1))
  rows <- c("y", "trait_id", "site_id", "is_y_observed", "family_id_vec", "link_id_vec",
            "n_trials", "X_fix", "offset_vec")
  common <- fits[[1L]]$tmb_data[rows]
  ordinary <- vapply(fits, function(f) {
    identical(f$estimator, "ML") && identical(f$tmb_data[rows], common) &&
      isTRUE(attr(stats::logLik(f), "at_maximum"))
  }, logical(1))
  if (any(n < 1) || length(unique(n)) != 1L || !all(ordinary)) {
    cli::cli_abort(c(
      "The eligible ranks do not share an ordinary ML comparison.",
      ">" = "Refit all ranks by unpenalised ML on the same observed rows."
    ))
  }
  ll <- tab$logLik[eligible]
  best <- cummax(ll)[-length(ll)]
  monotone <- all(ll[-1L] >= best - pmax(1e-3, 1e-6 * abs(best)))
  bic <- rep(NA_real_, nrow(tab))
  bic[eligible] <- -2 * ll + tab$npar[eligible] * log(n)
  bic_ok <- all(abs(bic[eligible] - tab$bic[eligible]) <= 1e-8)
  winner <- tab$d[which.min(bic)]
  selection_ok <- isTRUE(selection$selected_d == winner)
  list(eligible = eligible, complete = all(eligible), monotone = monotone,
       bic = bic, bic_ok = bic_ok, winner = winner, selection_ok = selection_ok,
       recovered = all(eligible) && monotone && bic_ok && selection_ok && winner == true_d)
}
