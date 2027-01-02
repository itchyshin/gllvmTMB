## Internal comparison for #2063. One normal score per site, count loadings
## only, and a separate Bernoulli intercept per trait. Keep the public
## truncated_nbinom2() model and the replicated hurdle rank fits unchanged.
##
## At the positive-count mode, m = E[Y | Y > 0] and a = r / (r + mu).
## The eta score is s = a (y - m). Differentiating m gives
## F = a m (1 - a m P[Y=0]), the conditional Fisher information.
## The observed information is F + mu/(r+mu) s. Each site has ONE scalar
## Hessian, including the unit prior precision, even with many positives.
.hurdle_nb_logdet <- function(y, eta, size, loading, site) {
  mu <- exp(eta)
  ratio <- mu / size
  u <- log1p(ratio)
  t <- size * u
  a <- 1 / (1 + ratio)
  v <- a * mu / (-expm1(-t))
  fisher <- v * (1 - v * exp(-t))
  difference <- ratio * a * (a * y - v)
  # At very small means, both factors in 1 - v exp(-t) round to
  # one. Its leading term is (u + t)/2 and v tends to one.
  small <- which(u < 1e-8 & t < 1e-8)
  if (length(small)) {
    fisher[small] <- (u[small] + t[small]) / 2
    difference[small] <- ratio[small] * (y[small] - 1)
  }
  sums <- rowsum(loading^2 * cbind(fisher, difference), site, reorder = FALSE)
  h <- 1 + sums[, 1L]
  delta <- sums[, 2L]
  if (any(!is.finite(h) | !is.finite(delta) | h <= 0 | h + delta <= 0)) {
    cli::cli_abort(c(
      "The hurdle NB2 comparison needs finite, positive site curvatures.",
      ">" = "Check the count means, size and loadings at the fitted modes."
    ))
  }
  # Replace -log(H_observed)/2 by -log(H_Fisher)/2. Using log1p
  # preserves the small correction as the NB2 tends to a Poisson.
  0.5 * sum(log1p(delta / h))
}

.hurdle_nb_parity <- function(y) {
  if (!is.matrix(y) || !is.numeric(y) || !nrow(y) || ncol(y) < 2L ||
      any(!is.finite(y) | y < 0 | y != floor(y))) {
    cli::cli_abort(c(
      "The hurdle NB2 comparison requires complete non-negative integer counts.",
      ">" = "Supply a numeric matrix with one row per site and at least two trait columns."
    ))
  }
  p <- ncol(y)
  traits <- colnames(y) %||% paste0("t", seq_len(p))
  if (anyNA(traits) || any(!nzchar(traits)) || anyDuplicated(traits)) {
    cli::cli_abort(c(
      "Trait names in the hurdle NB2 comparison must be distinct and non-empty.",
      ">" = "Give each column a unique name or remove the column names."
    ))
  }
  present <- y > 0
  prob <- colMeans(present)
  if (any(prob == 0 | prob == 1)) {
    cli::cli_abort(c(
      "Each trait needs both a zero and a positive count for a finite occurrence intercept.",
      ">" = "Check for traits that are absent or present at every site."
    ))
  }
  if (any(colSums(y > 1) == 0)) {
    cli::cli_abort(c(
      "Each trait needs at least one count greater than one.",
      ">" = "Use a binary model for traits whose positive counts are all one."
    ))
  }
  # Profile the independent logits exactly. All-zero sites contribute here
  # and integrate to one in the count part, so omit them from its design.
  occurrence <- stats::setNames(stats::qlogis(prob), traits)
  log_occ <- sum(stats::dbinom(present, 1, rep(prob, each = nrow(y)), log = TRUE))
  index <- which(present, arr.ind = TRUE)
  dat <- data.frame(
    count = y[index], site = factor(index[, 1L]),
    trait = factor(index[, 2L], levels = seq_len(p))
  )
  native <- gllvmTMB(
    count ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
    data = dat, trait = "trait", unit = "site", family = truncated_nbinom2(),
    control = gllvmTMBcontrol(se = FALSE, n_init = 1L, laplace_auto_refit = FALSE),
    silent = TRUE
  )
  shared <- .hurdle_nb_pair(native, log_occ, traits, shared = TRUE)
  per_trait <- .hurdle_nb_pair(native, log_occ, traits, shared = FALSE)
  list(occurrence = occurrence, shared = shared, per_trait = per_trait)
}

.hurdle_nb_pair <- function(native, log_occ, traits, shared) {
  # Reuse the native design and random-effect integration. Only the
  # shared model ties all log sizes to a single free parameter.
  data <- native$tmb_data
  map <- native$tmb_map
  if (shared) map$log_phi_truncnb2 <- factor(rep(1L, length(traits)))
  obj <- TMB::MakeADFun(
    data = data, parameters = native$tmb_params, map = map,
    random = native$random, DLL = "gllvmTMB", silent = TRUE,
    inner.control = list(tol = 1e-11)
  )
  start <- obj$par
  start[names(start) == "b_fix"] <- native$opt$par[names(native$opt$par) == "b_fix"]
  start[names(start) == "theta_rr_B"] <- native$report$Lambda_B[, 1L]
  # Start both fits at an interior size. An observed-curvature fit can
  # sit at the Poisson limit even when the Fisher optimum is well inside.
  start[names(start) == "log_phi_truncnb2"] <- log(10)

  evaluate <- function(par) {
    observed <- log_occ - as.numeric(obj$fn(par))
    # report() defaults to last.par.best, which need not be this trial.
    report <- obj$report(obj$env$last.par)
    correction <- .hurdle_nb_logdet(
      data$y, report$eta, report$phi_truncnb2[data$trait_id + 1L],
      report$Lambda_B[data$trait_id + 1L, 1L], data$site_id
    )
    list(observed_logLik = observed, fisher_logLik = observed + correction,
         report = report)
  }
  observed <- if (shared) {
    stats::nlminb(start, obj$fn, obj$gr, control = list(rel.tol = 1e-12))
  } else {
    native$opt
  }
  # The TMB gradient is for observed curvature only. Differentiate the
  # entire corrected criterion numerically, including the moving modes.
  # Scale by positives per trait and take larger steps on the flatter
  # log-size coordinates, especially near the Poisson limit.
  fisher <- stats::optim(
    start, function(par) -evaluate(par)$fisher_logLik, method = "BFGS",
    control = list(
      fnscale = length(data$y) / length(traits),
      parscale = ifelse(names(start) == "log_phi_truncnb2", 4, 1),
      ndeps = rep(1e-5, length(start)), reltol = 1e-15, maxit = 300L
    )
  )
  summarize_fit <- function(opt, criterion) {
    point <- evaluate(opt$par)
    sigma <- point$report$Sigma_B
    dimnames(sigma) <- list(traits, traits)
    size <- point$report$phi_truncnb2
    list(
      convergence = opt$convergence, logLik = point[[criterion]],
      observed_logLik = point$observed_logLik, fisher_logLik = point$fisher_logLik,
      count = stats::setNames(opt$par[names(opt$par) == "b_fix"], traits),
      size = if (shared) size[1L] else stats::setNames(size, traits),
      Sigma = sigma
    )
  }
  list(
    observed = summarize_fit(observed, "observed_logLik"),
    fisher = summarize_fit(fisher, "fisher_logLik")
  )
}
