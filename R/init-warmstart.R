## Single-trait warm-up initialisation
## ====================================
##
## Per Design 48 §2 Mitigation A (M3.4 boundary regimes): when the
## user sets `control$init_strategy = "single_trait_warmup"`, the
## multivariate optimiser is seeded with **per-trait** dispersion
## starts obtained from intercept-only univariate GLMs (one per
## trait, with that trait's family). This addresses the
## $(\psi_t, \phi_t)$ trade-off documented in the Noether nbinom2
## identifiability audit (2026-05-18) — fitting each trait alone
## gives near-unbiased phi estimates that the multivariate
## optimiser can then refine without first walking the flat
## (psi, phi) ridge.
##
## Scope (v0.2.0):
## - **Phi-bearing families only**: nbinom2 / nbinom1 / gamma /
##   tweedie / beta / beta-binomial / truncated_nbinom2 / gamma_delta. For
##   other families the warm-up is a no-op.
## - **Univariate fit is intercept-only** (`y_t ~ 1`). Per Design 48
##   §2: "the univariate ($\hat\alpha_t$, $\hat\psi_t$, $\hat\phi_t$)
##   are near-unbiased on a per-trait basis"; the intercept-only
##   form is sufficient for phi seeding because phi is decoupled
##   from the fixed effects at the univariate level (gllvm's same
##   pattern uses the simpler univariate fit before propagating).
## - **Not yet implemented**: per-trait `b_fix` warm-up + ordinal
##   cutpoints + delta-family secondary parameters. Deferred to a
##   follow-on slice once we see whether phi-only warm-up + clamp
##   closes the M3.3a coverage gap.
##
## Returns: a list of REPLACEMENT values for entries of `tmb_params`.
## Caller merges these onto the default-init `tmb_params` before
## invoking `TMB::MakeADFun()`.

## Validate before integer coercion: as.integer() silently truncates ranks
## and can turn large dimensions into NA before matrix allocation.
.gllvmTMB_start_count <- function(x, name, minimum = 0L) {
  if (!is.numeric(x) || !is.null(dim(x)) || length(x) != 1L ||
      !is.finite(x) || x != trunc(x) || x < minimum ||
      x > .Machine$integer.max) {
    rlang::abort(c(
      sprintf("%s must be a finite integer of at least %d.", name, minimum),
      ">" = "Supply one whole number within R's integer range."
    ))
  }
  as.integer(x)
}

.gllvmTMB_start_scale <- function(x, name) {
  if (!is.numeric(x) || !is.null(dim(x)) || length(x) != 1L ||
      !is.finite(x) || x < 0) {
    rlang::abort(c(
      sprintf("%s must be a finite non-negative number.", name),
      ">" = "Supply one numeric value greater than or equal to zero."
    ))
  }
  invisible(x)
}

.gllvmTMB_start_flag <- function(x) {
  if (!is.logical(x) || !is.null(dim(x)) || length(x) != 1L || is.na(x)) {
    rlang::abort(c(
      "verbose must be a single non-missing logical value.",
      ">" = "Set verbose to TRUE or FALSE."
    ))
  }
}

.gllvmTMB_start_ids <- function(x, n, size, name, origin = 0L) {
  if (!is.numeric(x) || !is.null(dim(x)) || length(x) != n ||
      any(!is.finite(x)) || any(x != trunc(x)) ||
      any(x < origin | x - origin >= size)) {
    rlang::abort(c(
      sprintf("%s must contain one in-range integer ID per observation.", name),
      ">" = sprintf("Use IDs starting at %d and check the declared dimension and row order.", origin)
    ))
  }
}

.gllvmTMB_start_loading_matrix <- function(x, name) {
  if (!is.matrix(x) || !is.numeric(x) || ncol(x) > nrow(x) ||
      any(!is.finite(x))) {
    rlang::abort(c(
      sprintf("%s must be a finite numeric matrix with rank no greater than its row count.", name),
      ">" = "Supply a trait-by-rank matrix with one row per trait."
    ))
  }
}

#' Single-trait warm-up: per-trait phi seeds for the multivariate fit
#'
#' Internal helper for `gllvmTMB_multi_fit()`. Given a long-format
#' data frame with a `trait` factor + a per-row family resolution
#' + the response vector, fits an intercept-only univariate GLM
#' per trait (with the right family) and returns warm-start values
#' for the corresponding `log_phi_*` entries of `tmb_params`.
#'
#' @param trait_vec Integer vector (length `n_obs`) of trait index.
#' @param y Numeric response vector (length `n_obs`).
#' @param family_per_row List (length `n_obs`) of per-row family
#'   objects. Each element is an R `family` object (or one of
#'   gllvmTMB's own family-like objects, e.g. `nbinom2()`).
#' @param n_traits Integer number of traits.
#' @param verbose Logical; print one line per trait warmup.
#' @return Named list of per-trait phi seeds:
#'   `log_phi_nbinom2`, `log_phi_nbinom1`, `log_phi_gamma`,
#'   `log_phi_tweedie`, `log_phi_beta`, `log_phi_betabinom`,
#'   `log_phi_truncnb2`, `log_phi_gamma_delta`
#'   — each a length-`n_traits` numeric vector. Entries are the
#'   default (0.0 or 1.0 per `tmb_params` defaults) for traits whose
#'   family doesn't carry that phi parameter; entries are the
#'   warm-started log-phi for traits whose family matches.
#' @keywords internal
#' @noRd
.gllvmTMB_single_trait_warmup <- function(trait_vec, y, family_per_row,
                                          n_traits, verbose = FALSE) {
  n_traits <- .gllvmTMB_start_count(n_traits, "n_traits", 1L)
  .gllvmTMB_start_flag(verbose)
  if (!is.numeric(y) || !is.null(dim(y)) || !length(y) ||
      !is.list(family_per_row) || is.data.frame(family_per_row) ||
      length(family_per_row) != length(y)) {
    rlang::abort(c(
      "Warm-up requires a nonempty numeric response vector and one family per row.",
      ">" = "Align y, trait_vec and the family_per_row list before warm-up."
    ))
  }
  .gllvmTMB_start_ids(trait_vec, length(y), n_traits, "trait_vec", 1L)
  ## Default values match the defaults in tmb_params (R/fit-multi.R
  ## line ~1243-1264). Caller pre-applies these; we only overwrite
  ## the entries we can warm-start for.
  out <- list(
    log_phi_nbinom2     = rep(0.0, n_traits),
    log_phi_nbinom1     = rep(0.0, n_traits),
    log_phi_gamma       = rep(0.0, n_traits),
    log_phi_tweedie     = rep(0.0, n_traits),
    log_phi_beta        = rep(1.0, n_traits),
    log_phi_betabinom   = rep(1.0, n_traits),
    log_phi_truncnb2    = rep(0.0, n_traits),
    log_phi_gamma_delta = rep(0.0, n_traits)
  )

  for (t in seq_len(n_traits)) {
    rows_t <- which(trait_vec == t)
    if (length(rows_t) < 3L) next   # too few observations to warmup
    fam_t  <- family_per_row[[rows_t[1L]]]
    fam_nm <- tryCatch(fam_t$family, error = function(e) NA_character_)
    ## Delta / mixture families carry a length-2 $family (presence +
    ## continuous component); phi seeding applies to the continuous part.
    ## Reducing to a scalar also avoids a length > 1 condition error below.
    if (length(fam_nm) > 1L) fam_nm <- fam_nm[[length(fam_nm)]]
    if (!is.character(fam_nm) || length(fam_nm) != 1L ||
        is.na(fam_nm) || !nzchar(fam_nm)) next
    y_t  <- y[rows_t]
    warm <- tryCatch(
      .gllvm_univariate_phi(y_t, fam_nm),
      error = function(e) NULL
    )
    if (is.null(warm) || !is.finite(warm$log_phi)) {
      if (verbose) cat(sprintf(
        "  warmup trait %d (%s): SKIP (univariate fit failed)\n",
        t, fam_nm))
      next
    }
    if (verbose) cat(sprintf(
      "  warmup trait %d (%s): log_phi = %.3f\n",
      t, fam_nm, warm$log_phi))
    slot <- switch(
      tolower(fam_nm),
      "nbinom2"            = "log_phi_nbinom2",
      "nbinom1"            = "log_phi_nbinom1",   # nbinom1 has its own phi slot
      "gamma"              = "log_phi_gamma",
      "tweedie"            = "log_phi_tweedie",
      "beta"               = "log_phi_beta",
      "betabinomial"       = "log_phi_betabinom",
      "truncated_nbinom2"  = "log_phi_truncnb2",
      ## No "gamma_delta" case: the name is never produced (a delta-gamma's
      ## continuous component reports "Gamma", indistinguishable from a plain
      ## Gamma), so seeding here would be unreachable or mis-target (#639).
      NA_character_
    )
    if (!is.na(slot)) out[[slot]][t] <- warm$log_phi
  }

  ## Apply the phi clamp [log(0.01), log(100)] per Design 48 §2-B
  ## — defensive: a univariate phi could land outside the range
  ## if the trait is near-Poisson or has near-zero variance.
  clamp <- function(x) pmax(pmin(x, log(100.0)), log(0.01))
  out$log_phi_nbinom2     <- clamp(out$log_phi_nbinom2)
  out$log_phi_nbinom1     <- clamp(out$log_phi_nbinom1)
  out$log_phi_gamma       <- clamp(out$log_phi_gamma)
  out$log_phi_tweedie     <- clamp(out$log_phi_tweedie)
  out$log_phi_beta        <- clamp(out$log_phi_beta)
  out$log_phi_betabinom   <- clamp(out$log_phi_betabinom)
  out$log_phi_truncnb2    <- clamp(out$log_phi_truncnb2)
  out$log_phi_gamma_delta <- clamp(out$log_phi_gamma_delta)
  out
}

## Univariate phi estimate for a single trait + family. Returns
## `list(log_phi = numeric)` or stops on unrecognised family.
## Intercept-only model — for phi seeding only (the fixed-effect
## warm-up is a follow-on slice).
.gllvm_univariate_phi <- function(y, family_name) {
  if (!is.character(family_name) || !is.null(dim(family_name)) ||
      length(family_name) != 1L || is.na(family_name) ||
      !nzchar(trimws(family_name))) {
    rlang::abort(c(
      "family_name must be one nonempty family name.",
      ">" = "Pass the scalar family name of the component being seeded."
    ))
  }
  if (!is.numeric(y) || !is.null(dim(y))) {
    rlang::abort(c(
      "The univariate warm-up response must be a numeric vector.",
      ">" = "Pass the response values for one trait."
    ))
  }
  ## Family names are compared case-insensitively: constructors use
  ## mixed case (e.g. Beta() sets family = "Beta") while the seeds
  ## below key on lowercase names.
  family_name <- tolower(family_name)
  ## NB2: MASS::glm.nb is the standard. gllvmTMB's nbinom2
  ## parameterisation Var = mu + mu^2/phi matches glm.nb's
  ## Var = mu + mu^2/theta exactly (phi_gllvmTMB == theta_glm).
  if (family_name == "nbinom2") {
    if (!requireNamespace("MASS", quietly = TRUE)) return(NULL)
    ## suppressWarnings: near-Poisson y can push theta.ml past its
    ## iteration limit; the clamp downstream still pins phi to
    ## [0.01, 100] so the warm-start is well-defined either way.
    fit <- suppressWarnings(MASS::glm.nb(y ~ 1))
    return(list(log_phi = log(fit$theta)))
  }
  ## NB1: gllvmTMB's nbinom1 parameterisation is Var = mu * (1 + phi)
  ## (linear in the mean), which is NOT what MASS::glm.nb fits (that is
  ## NB2's Var = mu + mu^2/theta). For an intercept-only seed use the
  ## moment estimator phi = Var/mu - 1 (since E[Var] = mu*(1+phi) gives
  ## Var/mu - 1 = phi). The clamp downstream pins phi to [0.01, 100], so
  ## a near-Poisson trait (Var ~ mu, phi ~ 0) lands at the lower bound.
  if (family_name == "nbinom1") {
    mu <- mean(y)
    vv <- stats::var(y)
    if (!is.finite(mu) || mu <= 0 || !is.finite(vv)) return(NULL)
    phi <- vv / mu - 1
    if (!is.finite(phi) || phi <= 0) return(NULL)
    return(list(log_phi = log(phi)))
  }
  ## Truncated NB2 — same parameterisation as NB2; use glm.nb on
  ## y_pos as a proxy seed (won't be exact but lands the optimiser
  ## near a reasonable phi).
  if (family_name == "truncated_nbinom2") {
    if (!requireNamespace("MASS", quietly = TRUE)) return(NULL)
    y_pos <- y[y > 0]
    if (length(y_pos) < 3L) return(NULL)
    fit <- suppressWarnings(MASS::glm.nb(y_pos ~ 1))
    return(list(log_phi = log(fit$theta)))
  }
  ## Beta: phi (precision) = mu(1-mu)/var - 1.  For intercept-only,
  ## use the moment estimator.
  if (family_name == "beta") {
    mu  <- mean(y)
    vv  <- stats::var(y)
    if (vv <= 0 || mu <= 0 || mu >= 1) return(NULL)
    phi <- mu * (1 - mu) / vv - 1
    if (phi <= 0) return(NULL)
    return(list(log_phi = log(phi)))
  }
  ## Beta-binomial: similar moment estimator on the success proportion.
  if (family_name == "betabinomial") {
    ## y here is succ-rate-like; assume y in [0, 1] (gllvmTMB feeds
    ## the model the success rate when family = betabinomial). The
    ## moment-of-method estimator is approximate; refine later.
    mu  <- mean(y)
    vv  <- stats::var(y)
    if (vv <= 0 || mu <= 0 || mu >= 1) return(NULL)
    phi <- mu * (1 - mu) / vv - 1
    if (phi <= 0) return(NULL)
    return(list(log_phi = log(phi)))
  }
  ## Tweedie: complex MLE; defer the warm-up (return NULL).
  if (family_name == "tweedie") return(NULL)
  ## Gamma: phi = shape parameter; coefficient of variation = 1/sqrt(phi).
  if (family_name == "gamma") {
    mu <- mean(y)
    vv <- stats::var(y)
    if (!is.finite(mu) || mu <= 0 || !is.finite(vv)) return(NULL)
    cv2 <- vv / mu^2
    if (!is.finite(cv2) || cv2 <= 0) return(NULL)
    phi <- 1 / cv2
    return(list(log_phi = log(phi)))
  }
  ## (The former "gamma_delta" moment-estimator branch was removed as dead
  ## code: no family carries that name, and the delta-gamma continuous
  ## component is indistinguishable from a plain Gamma, so it could not be
  ## safely wired to the log_phi_gamma_delta slot (#639).)
  ## Unrecognised — no warm-up.
  NULL
}

## Residual reduced-rank starts
## ============================
##
## glmmTMB's `start_method = list(method = "res")` fits the fixed-effects
## part first, computes residuals, and fits a reduced-rank Gaussian model to
## those residuals to seed the latent scores and loadings. gllvmTMB already
## computes a fixed-effects pseudo-response fit in R/fit-multi.R; this helper
## applies the same residual-factor idea to the grouped trait matrix used by
## the B/W-tier covariance blocks.

.gllvmTMB_residual_factor_start <- function(resid, trait_id, group_id,
                                            n_traits, n_groups, rank,
                                            jitter.sd = 0,
                                            default_theta = NULL) {
  if (is.numeric(rank) && length(rank) == 1L && is.finite(rank) && rank < 0) {
    rlang::abort(c(
      "Internal error: residual-factor rank must be non-negative.",
      ">" = "Use zero for a diagonal start or a positive rank up to n_traits."
    ))
  }
  rank <- .gllvmTMB_start_count(rank, "rank")
  n_traits <- .gllvmTMB_start_count(n_traits, "n_traits")
  n_groups <- .gllvmTMB_start_count(n_groups, "n_groups")
  .gllvmTMB_start_scale(jitter.sd, "jitter.sd")
  if (n_traits < 1L || n_groups < 1L) {
    return(list(usable = FALSE, reason = "empty grouped residual matrix"))
  }
  if (rank > n_traits) {
    rlang::abort(c(
      "Residual-factor rank cannot exceed n_traits.",
      ">" = "Reduce rank to the number of traits or fewer."
    ))
  }
  packed_size <- as.double(rank) * (n_traits - (rank - 1) / 2)
  if (rank > 0L && !is.null(default_theta) &&
      (!is.numeric(default_theta) || !is.null(dim(default_theta)) ||
       length(default_theta) != packed_size || any(!is.finite(default_theta)))) {
    rlang::abort(c(
      "default_theta must be a finite packed loading vector of the requested shape.",
      ">" = "Pack a trait-by-rank loading matrix or leave default_theta NULL."
    ))
  }

  mat <- .gllvmTMB_group_trait_residual_matrix(
    resid = resid, trait_id = trait_id, group_id = group_id,
    n_traits = n_traits, n_groups = n_groups
  )
  R <- mat$resid

  ## The starting Lambda for any column the SVD does NOT recover. It has to be
  ## on the residual's scale, because the columns the SVD DOES recover carry
  ## that scale, and the two sit in the same matrix: at `r_eff < rank` this
  ## packed a literal 0.5 next to siblings of 7726 and 3863 on a response
  ## scaled by 1e4. `theta_diag` below is data derived too, so this is the
  ## yardstick all three now share.
  lam_scale <- .gllvmTMB_loading_start_scale(resid)
  lambda <- if (rank > 0L) {
              .gllvmTMB_default_rr_lambda(n_traits, rank, scale = lam_scale)
            } else matrix(0.0, n_traits, 0L)
  z <- if (rank > 0L) matrix(0.0, n_groups, rank)
       else matrix(0.0, n_groups, 0L)
  theta_rr <- if (rank > 0L) {
    default_theta %||% .gllvmTMB_pack_rr_theta(lambda)
  } else NULL

  observed_traits <- rowSums(mat$count > 0L)
  enough_groups <- sum(observed_traits >= min(2L, n_traits)) >= max(2, rank + 1)
  has_signal <- length(R) > 1L && all(is.finite(R)) &&
    isTRUE(stats::var(as.numeric(R)) > 1e-12)

  can_factor <- rank > 0L && enough_groups && has_signal

  if (can_factor) {
    r_svd <- min(rank, nrow(R), ncol(R))
    sv <- tryCatch(svd(R, nu = r_svd, nv = r_svd),
                   error = function(e) NULL)
    can_factor <- FALSE
    if (!is.null(sv) && length(sv$d) >= r_svd && all(is.finite(sv$d))) {
      keep <- which(sv$d[seq_len(r_svd)] > sqrt(.Machine$double.eps))
      if (length(keep) > 0L) {
        can_factor <- TRUE
        r_eff <- min(rank, max(keep))
        scale_n <- sqrt(max(n_groups - 1L, 1L))
        scores <- sv$u[, seq_len(r_eff), drop = FALSE] * scale_n
        loadings <- sv$v[, seq_len(r_eff), drop = FALSE] %*%
          diag(sv$d[seq_len(r_eff)] / scale_n, nrow = r_eff)

        rotated <- .gllvmTMB_lower_triangular_rotation(loadings, scores)
        lambda[, seq_len(r_eff)] <- rotated$loadings
        z[, seq_len(r_eff)] <- rotated$scores
        theta_rr <- .gllvmTMB_pack_rr_theta(lambda)
      }
    }
  }

  fitted <- if (rank > 0L) z %*% t(lambda) else matrix(0.0, n_groups, n_traits)
  remainder <- R - fitted
  sd_rem <- apply(remainder, 2L, stats::sd)
  sd_rem[!is.finite(sd_rem)] <- 0
  theta_diag <- log(pmax(sd_rem, 1e-3))

  z_tmb <- if (rank > 0L) t(z) else matrix(0.0, 1L, n_groups)
  if (rank > 0L && jitter.sd > 0) {
    z_tmb <- z_tmb + stats::rnorm(length(z_tmb), sd = jitter.sd)
  }

  list(
    usable = can_factor,
    reason = if (can_factor) "ok"
             else if (!has_signal) "residual matrix has no usable signal"
             else if (rank > 0L && enough_groups) "residual decomposition failed"
             else "too few groups with multiple observed traits",
    theta_rr = theta_rr,
    z = z_tmb,
    theta_diag = theta_diag,
    s = t(remainder)
  )
}

.gllvmTMB_group_trait_residual_matrix <- function(resid, trait_id, group_id,
                                                  n_traits, n_groups) {
  n_traits <- .gllvmTMB_start_count(n_traits, "n_traits")
  n_groups <- .gllvmTMB_start_count(n_groups, "n_groups")
  if (!is.numeric(resid) || !is.null(dim(resid)) ||
      (!length(resid) && n_traits > 0L && n_groups > 0L)) {
    rlang::abort(c(
      "resid must be a numeric observation vector for the grouped residual matrix.",
      ">" = "Supply residuals and both zero-based ID vectors in the same row order."
    ))
  }
  .gllvmTMB_start_ids(trait_id, length(resid), n_traits, "trait_id")
  .gllvmTMB_start_ids(group_id, length(resid), n_groups, "group_id")
  sums <- matrix(0.0, nrow = n_groups, ncol = n_traits)
  count <- matrix(0L, nrow = n_groups, ncol = n_traits)
  for (i in seq_along(resid)) {
    g <- group_id[i] + 1L
    t <- trait_id[i] + 1L
    ## Missing working residuals are deliberately omitted, not missing IDs.
    if (!is.finite(resid[i])) next
    sums[g, t] <- sums[g, t] + resid[i]
    count[g, t] <- count[g, t] + 1L
  }

  out <- sums
  observed <- count > 0L
  out[observed] <- sums[observed] / count[observed]
  for (t in seq_len(n_traits)) {
    obs_t <- observed[, t]
    if (any(obs_t)) {
      mu_t <- mean(out[obs_t, t])
      out[obs_t, t] <- out[obs_t, t] - mu_t
    }
    out[!obs_t, t] <- 0.0
  }
  list(resid = out, count = count)
}

## `scale` exists for the same reason it exists on `init_rr_theta()` (issue
## #851): a bare 0.5 assumes the response has sd ~ 1. Here it must be passed,
## not defaulted away, because THIS function's companion Psi start is data
## derived unconditionally (`sd_rem`, below), so a scale-blind Lambda beside it
## is the Lambda-moves-without-Psi imbalance #851 measured as harmful -- and
## the mixture is visible WITHIN a single Lambda whenever the SVD recovers
## fewer directions than were asked for (see the caller).
.gllvmTMB_default_rr_lambda <- function(p, rank, scale = 1.0) {
  p <- .gllvmTMB_start_count(p, "p")
  rank <- .gllvmTMB_start_count(rank, "rank")
  .gllvmTMB_start_scale(scale, "scale")
  if (rank > p) {
    rlang::abort(c(
      "Loading rank cannot exceed p.",
      ">" = "Choose a rank between zero and the number of traits."
    ))
  }
  lambda <- matrix(0.0, nrow = p, ncol = rank)
  diag_idx <- seq_len(min(p, rank))
  if (length(diag_idx) > 0L) lambda[cbind(diag_idx, diag_idx)] <- 0.5 * scale
  lambda
}

.gllvmTMB_lower_triangular_rotation <- function(loadings, scores) {
  .gllvmTMB_start_loading_matrix(loadings, "loadings")
  rank <- ncol(loadings)
  if (!is.matrix(scores) || !is.numeric(scores) || ncol(scores) != rank ||
      any(!is.finite(scores))) {
    rlang::abort(c(
      "scores must be a finite numeric matrix with the same rank as loadings.",
      ">" = "Supply a group-by-rank score matrix with one column per loading column."
    ))
  }
  if (rank == 0L) return(list(loadings = loadings, scores = scores))
  block <- loadings[seq_len(rank), seq_len(rank), drop = FALSE]
  ## tol = 0 disables LINPACK column moves: the packer below assumes the
  ## rotated block is lower-triangular in the original trait order.
  qr_block <- qr(t(block), tol = 0)
  q <- qr.Q(qr_block, complete = TRUE)
  loadings <- loadings %*% q
  scores <- scores %*% q
  for (k in seq_len(rank)) {
    if (is.finite(loadings[k, k]) && loadings[k, k] < 0) {
      loadings[, k] <- -loadings[, k]
      scores[, k] <- -scores[, k]
    }
  }
  list(loadings = loadings, scores = scores)
}

.gllvmTMB_pack_rr_theta <- function(lambda) {
  .gllvmTMB_start_loading_matrix(lambda, "lambda")
  p <- nrow(lambda)
  rank <- ncol(lambda)
  if (rank == 0L) return(numeric(0))
  out <- diag(lambda[seq_len(rank), seq_len(rank), drop = FALSE])
  for (j in seq_len(rank)) {
    if (j < p) out <- c(out, lambda[(j + 1L):p, j])
  }
  unname(out)
}

## Copy estimated parameters from a simpler gllvmTMB fit into the current
## model's starting list. This intentionally copies only same-shaped entries:
## an independent diagonal fit can seed b_fix, theta_diag_*, and s_*; a
## one-tier latent fit can also seed the matching theta_rr_* and z_* block.
.gllvmTMB_apply_start_from <- function(tmb_params, start_from,
                                       verbose = FALSE) {
  .gllvmTMB_start_flag(verbose)
  named_params <- function(x) {
    is.list(x) && !is.data.frame(x) && is.null(dim(x)) &&
      (!length(x) || (!is.null(names(x)) && !anyNA(names(x)) &&
        all(nzchar(trimws(names(x)))) && !anyDuplicated(names(x))))
  }
  if (!named_params(tmb_params) ||
      !all(vapply(tmb_params, is.numeric, logical(1L)))) {
    rlang::abort(c(
      "tmb_params must be a uniquely named list of numeric parameters.",
      ">" = "Use the target model's TMB parameter list with one entry per parameter block."
    ))
  }
  if (is.null(start_from)) {
    return(list(params = tmb_params, copied = character(0)))
  }
  if (!inherits(start_from, "gllvmTMB") || !is.list(start_from)) {
    rlang::abort(c(
      "start_from must be a fitted gllvmTMB object.",
      ">" = "Supply a fitted gllvmTMB model or leave start_from NULL."
    ))
  }
  obj <- start_from[["tmb_obj"]]
  opt <- start_from[["opt"]]
  container <- function(x) is.environment(x) || (is.list(x) && !is.data.frame(x))
  finite_par <- function(x) is.numeric(x) && is.null(dim(x)) && all(is.finite(x))
  if (!container(obj) || !container(opt) || !container(obj[["env"]]) ||
      !finite_par(opt[["par"]])) {
    rlang::abort(c(
      "start_from does not contain the TMB object and optimizer result needed for warm starts.",
      ">" = "Use an intact fitted model with its TMB environment and finite optimizer parameters."
    ))
  }
  env <- obj[["env"]]
  source_params <- tryCatch({
    par_full <- env[["last.par.best"]]
    if (is.null(par_full) && is.function(obj[["fn"]])) {
      invisible(obj[["fn"]](opt[["par"]]))
      par_full <- env[["last.par"]]
    }
    if (finite_par(par_full) && is.function(env[["parList"]])) {
      env[["parList"]](opt[["par"]], par_full)
    } else NULL
  }, error = function(e) NULL)
  if (!named_params(source_params) || !length(source_params)) {
    rlang::abort(c(
      "Could not extract TMB parameters from start_from.",
      ">" = "Refit the source model with a working TMB tape and named parameter blocks."
    ))
  }
  report <- start_from[["report"]]
  if ((isTRUE(start_from[["integrated_gaussian_diag_B"]]) ||
       isTRUE(start_from[["standardized_column_coef"]])) && !container(report)) {
    rlang::abort(c(
      "start_from is missing the report required to reconstruct physical parameters.",
      ">" = "Use the complete fitted model including its TMB report."
    ))
  }
  if (isTRUE(start_from$integrated_gaussian_diag_B)) {
    ## Analytically integrated cell effects remain mapped placeholders on the
    ## source tape. Their reconstructed conditional means are the estimated
    ## effects that an independent-model warm start promises to copy.
    source_params[["s_B"]] <-
      start_from$report[["s_B_conditional_mean", exact = TRUE]]
  }
  if (isTRUE(start_from$standardized_column_coef)) {
    ## The source tape holds U, but target starts are still physical B at this
    ## stage. Its final covariance maps determine any later B-to-U transform.
    source_params[["b_phy_aug"]] <-
      start_from$report[["b_phy_aug_physical", exact = TRUE]]
  }

  copied <- character(0)
  for (nm in intersect(names(tmb_params), names(source_params))) {
    src <- source_params[[nm]]
    dst <- tmb_params[[nm]]
    same_shape <- identical(dim(src), dim(dst)) && length(src) == length(dst)
    if (!same_shape || !is.numeric(src) || any(!is.finite(src))) next
    tmb_params[[nm]] <- src
    copied <- c(copied, nm)
  }

  if (verbose && length(copied) > 0L) {
    cat(sprintf("  start_from copied: %s\n", paste(copied, collapse = ", ")))
  } else if (verbose) {
    cat("  start_from copied: none (no matching parameter shapes)\n")
  }
  list(params = tmb_params, copied = copied)
}

## ---------------------------------------------------------------------------
## Issue #851: a scale-aware DEFAULT start.
##
## The default start hardcoded `lam_diag = 0.5` and `z_B = 0`. The 0.5 silently
## assumed sd(y) ~ 1 -- standardising the latent scores to N(0, I) is exactly
## what pushes the response scale into Lambda -- so above a scale threshold the
## ordination collapses with every convergence signal green.
##
## A previous attempt scaled Lambda and Psi only and was WORSE than baseline
## above 5e4. The diagnosis: it left `z_B = 0`. That the `unique = FALSE` route,
## which has no Psi block at all, fails identically is the evidence that the
## Lambda/Psi balance is not the residual mechanism -- the all-zero latent-score
## start is.
##
## The two pieces below are deliberately separate, because they answer to
## different scales:
##
##   * the LOADINGS carry the response scale, so their start is multiplied by
##     the working residual sd;
##   * the SCORES are standardised N(0, I) BY CONSTRUCTION, so their start must
##     NOT be scaled. Seeding them is about DIRECTION, not magnitude -- giving
##     the inner problem a non-degenerate starting point that already reflects
##     the data's correlation structure. It is scale-FREE and therefore cannot
##     reintroduce a scale assumption of its own.
##
## This borrows the one mechanism from `start_method = "res"` that matters at
## scale (it seeds the scores from the data) without reviving a method retired
## on 89 fits of contrary evidence at sd(y) ~ 1.

.gllvmTMB_loading_start_scale <- function(resid, floor = 1e-3) {
  .gllvmTMB_start_scale(floor, "floor")
  if (!is.numeric(resid)) {
    rlang::abort(c(
      "Residuals for the loading scale must be numeric.",
      ">" = "Pass numeric working residuals, not factor codes or character values."
    ))
  }
  s <- suppressWarnings(stats::sd(as.numeric(resid)))
  if (!is.finite(s) || s <= 0) return(1.0)
  max(s, floor)
}

## Unit-variance latent scores from an SVD of the group x trait residual
## matrix. Returns NULL whenever it cannot do better than zeros, so every
## caller keeps the historical start on the degenerate paths.
.gllvmTMB_latent_score_start <- function(resid, trait_id, group_id,
                                         n_traits, n_groups, rank) {
  rank <- .gllvmTMB_start_count(rank, "rank")
  n_traits <- .gllvmTMB_start_count(n_traits, "n_traits")
  n_groups <- .gllvmTMB_start_count(n_groups, "n_groups")
  if (rank < 1L || n_groups < 2L || n_traits < 1L) return(NULL)
  ## Any failure here falls back to the default start, never stops the fit.
  mat <- tryCatch(
    .gllvmTMB_group_trait_residual_matrix(
      resid = resid, trait_id = trait_id, group_id = group_id,
      n_traits = n_traits, n_groups = n_groups
    ),
    error = function(e) NULL
  )
  if (is.null(mat)) return(NULL)
  R <- mat$resid
  R[!is.finite(R)] <- 0
  if (stats::var(as.numeric(R)) <= 1e-12) return(NULL)

  r_eff <- min(rank, nrow(R), ncol(R))
  if (r_eff < 1L) return(NULL)
  sv <- tryCatch(svd(R, nu = r_eff, nv = r_eff), error = function(e) NULL)
  if (is.null(sv) || length(sv$d) < 1L) return(NULL)
  keep <- which(sv$d[seq_len(r_eff)] > sqrt(.Machine$double.eps))
  if (length(keep) < 1L) return(NULL)
  r_use <- min(r_eff, max(keep))

  ## u has orthonormal columns, so multiplying by sqrt(n - 1) gives columns of
  ## unit VARIANCE -- the scale z is defined to have. Nothing here depends on
  ## sd(y).
  scores <- sv$u[, seq_len(r_use), drop = FALSE] * sqrt(max(n_groups - 1L, 1L))

  out <- matrix(0.0, nrow = rank, ncol = n_groups)
  out[seq_len(r_use), ] <- t(scores)
  out[!is.finite(out)] <- 0
  out
}

## #1331: an alternative, data-informed start for the B-tier loadings.
##
## The default start pairs SVD-seeded latent scores with a FIXED loading
## pattern (0.5 on the diagonal, 0 elsewhere), so the scores carry the
## residual correlation directions while the loadings do not. On the Wave 1
## Poisson cells that single start stopped at a lower local optimum in 3 of
## 100 replicates (logLik 0.13-0.32 below the optimum `n_init = 10` and the
## Julia twin reach) while every health check passed. Starting instead from
## loadings and scores taken from ONE rank-`rank` SVD of the group x trait
## residual matrix, rotated to the package's lower-triangular loading layout,
## reached the higher optimum in all 3. `gllvmTMB()` runs it as an extra
## restart (label "svd"), so the default start is still tried and the better
## objective is kept.
##
## Returns NULL whenever the decomposition is degenerate; otherwise
## `list(theta = <packed loadings>, z = <rank x n_groups scores>)`. The
## scores have unit variance, and Lambda %*% z reproduces the rank-`rank`
## SVD approximation of the residual matrix.
.gllvmTMB_svd_latent_start <- function(resid, trait_id, group_id,
                                       n_traits, n_groups, rank) {
  rank <- .gllvmTMB_start_count(rank, "rank")
  n_traits <- .gllvmTMB_start_count(n_traits, "n_traits")
  n_groups <- .gllvmTMB_start_count(n_groups, "n_groups")
  if (rank < 1L || n_groups < 2L || n_traits < rank || rank > n_groups) return(NULL)
  ## Any failure here falls back to the default start, never stops the fit.
  mat <- tryCatch(
    .gllvmTMB_group_trait_residual_matrix(
      resid = resid, trait_id = trait_id, group_id = group_id,
      n_traits = n_traits, n_groups = n_groups
    ),
    error = function(e) NULL
  )
  if (is.null(mat)) return(NULL)
  R <- mat$resid
  R[!is.finite(R)] <- 0
  if (stats::var(as.numeric(R)) <= 1e-12) return(NULL)
  sv <- tryCatch(svd(R, nu = rank, nv = rank), error = function(e) NULL)
  if (is.null(sv) || length(sv$d) < rank || any(!is.finite(sv$d)) ||
      any(sv$d[seq_len(rank)] <= sqrt(.Machine$double.eps))) {
    return(NULL)
  }
  s <- sqrt(max(n_groups - 1L, 1L))
  L <- sv$v[, seq_len(rank), drop = FALSE] %*%
    diag(sv$d[seq_len(rank)] / s, rank)
  Z <- sv$u[, seq_len(rank), drop = FALSE] * s
  ## Rotate so the top rank x rank block of Lambda is lower triangular with a
  ## positive diagonal (the packed layout of `gll_unpack_rr_loadings()`); the
  ## scores take the same orthogonal rotation, so Lambda %*% t(Z) is unchanged.
  ## tol = 0 disables LINPACK column moves, as in
  ## .gllvmTMB_lower_triangular_rotation(): the packing below needs trait order.
  Q <- qr.Q(qr(t(L[seq_len(rank), , drop = FALSE]), tol = 0))
  L <- L %*% Q
  Z <- Z %*% Q
  sgn <- sign(diag(L[seq_len(rank), , drop = FALSE]))
  sgn[sgn == 0] <- 1
  L <- L %*% diag(sgn, rank)
  Z <- Z %*% diag(sgn, rank)
  theta <- c(
    diag(L[seq_len(rank), , drop = FALSE]),
    unlist(lapply(seq_len(rank), function(k) {
      if (k < n_traits) L[(k + 1L):n_traits, k] else numeric(0)
    }))
  )
  if (any(!is.finite(theta)) || any(!is.finite(Z))) return(NULL)
  list(theta = unname(theta), z = t(Z))
}

## #1713: the svd restart's runaway cut-off is the `loading_runaway_thresh`
## default of `check_gllvmTMB()`, read from its formals so the two cannot drift.
.gllvmTMB_runaway_thresh_default <- function() {
  eval(formals(check_gllvmTMB)$loading_runaway_thresh)
}

## #1713: largest per-trait loading divided by the typical per-trait loading,
## read from a packed `theta_rr_B` (diagonal first, then the strict lower
## triangle column by column, the layout `.gllvmTMB_svd_latent_start()`
## writes). Same ratio and denominator as the `relative_loading` column of
## `.gllvmTMB_max_loading_by_trait()`, so it is scale-free under
## Lambda -> c * Lambda. NA when it cannot be formed.
.gllvmTMB_theta_relative_loading <- function(theta, n_traits, rank) {
  rank <- .gllvmTMB_start_count(rank, "rank")
  n_traits <- .gllvmTMB_start_count(n_traits, "n_traits")
  ## Unavailable loading evidence must never veto a restart. Check the
  ## packed length without allocating a potentially huge seq_len(rank).
  if (rank == 0L || rank > n_traits || !is.numeric(theta) ||
      !is.null(dim(theta)) ||
      length(theta) != as.double(rank) * (n_traits - (rank - 1) / 2) ||
      any(!is.finite(theta))) {
    return(NA_real_)
  }
  L <- matrix(0, n_traits, rank)
  L[cbind(seq_len(rank), seq_len(rank))] <- theta[seq_len(rank)]
  pos <- rank
  for (k in seq_len(rank)) {
    nk <- n_traits - k
    if (nk > 0L) {
      L[(k + 1L):n_traits, k] <- theta[pos + seq_len(nk)]
      pos <- pos + nk
    }
  }
  vals <- apply(abs(L), 1L, max)
  vals <- vals[vals > 0]
  if (!length(vals)) return(NA_real_)
  denom <- c(stats::median(vals),
             if (length(vals) > 1L) stats::mad(vals, constant = 1))
  denom <- max(denom[is.finite(denom) & denom > 0], -Inf)
  if (!is.finite(denom)) return(NA_real_)
  max(vals) / denom
}

## Full packed theta from the free (optimised) entries of a mapped parameter:
## mapped-off slots keep `theta_fixed`. Identity when there is no map.
.gllvmTMB_theta_unmap <- function(theta_free, map, theta_fixed) {
  if (is.null(map)) return(theta_free)
  ## rep(NA, n) is a valid all-fixed map even before factor coercion.
  if (is.logical(map) && is.null(dim(map)) && all(is.na(map))) {
    map <- as.integer(map)
  }
  if ((!is.factor(map) && !is.numeric(map)) || !is.null(dim(map)) ||
      !is.numeric(theta_fixed) || !is.null(dim(theta_fixed)) ||
      !is.numeric(theta_free) || !is.null(dim(theta_free)) ||
      length(map) != length(theta_fixed)) {
    rlang::abort(c(
      "The loading map must align with the full packed theta vector.",
      ">" = "Use a factor or integer-index vector, numeric theta vectors and one map entry per fixed slot."
    ))
  }
  lev <- if (is.factor(map)) as.integer(map) else map
  ok <- !is.na(lev)
  if (any(is.nan(lev)) || any(!is.finite(lev[ok])) ||
      any(lev[ok] != trunc(lev[ok])) ||
      any(lev[ok] < 1 | lev[ok] > length(theta_free))) {
    rlang::abort(c(
      "The loading map contains invalid free-parameter indices.",
      ">" = "Use NA for fixed slots and one-based indices into theta_free for estimated slots."
    ))
  }
  out <- theta_fixed
  out[ok] <- theta_free[lev[ok]]
  out
}

## #1713: should the svd restart be refused because its loading ran away and
## the earlier fit's did not? A relative loading that cannot be formed (NA,
## e.g. a `theta_rr_B` of the wrong length) never blocks, so a mismatch leaves
## the guard a silent no-op and the #1331 selection rule unchanged.
.gllvmTMB_svd_runaway_blocked <- function(theta_new, theta_old, n_traits, rank,
                                          thresh = .gllvmTMB_runaway_thresh_default()) {
  .gllvmTMB_start_scale(thresh, "thresh")
  rel_new <- .gllvmTMB_theta_relative_loading(theta_new, n_traits, rank)
  rel_old <- .gllvmTMB_theta_relative_loading(theta_old, n_traits, rank)
  list(blocked = isTRUE(rel_new >= thresh) && !isTRUE(rel_old >= thresh),
       rel_new = rel_new, rel_old = rel_old)
}
