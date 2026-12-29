## Unified covariance / correlation extractor for a fitted gllvmTMB model.
## Implements the decomposition Sigma = Lambda*Lambda^T + Psi
## for any chosen tier of the model
## (between-unit "B", within-unit "W", phylogenetic "phy"), and exposes
## three "parts": total / shared / unique.
##
## For OLRE (observation-level random effect) fits, i.e. fits with a
## per-row `indep(0 + trait | <obs-level>)` term (or legacy `unique()`
## spelling), see extract_residual_split() in R/extract-omega.R for the
## explicit sigma^2_d / sigma^2_e / sigma^2_total decomposition
## (Nakagawa & Schielzeth 2010; Nakagawa, Johnson & Schielzeth 2017).

.safe_cov2cor <- function(Sigma, names = rownames(Sigma)) {
  Sigma <- as.matrix(Sigma)
  D <- sqrt(diag(Sigma))
  ok <- is.finite(D) & D > 0
  R <- matrix(NA_real_, nrow = nrow(Sigma), ncol = ncol(Sigma))
  if (any(ok)) {
    R[ok, ok] <- Sigma[ok, ok, drop = FALSE] / outer(D[ok], D[ok])
  }
  if (!is.null(names)) {
    rownames(R) <- colnames(R) <- names
  } else {
    rownames(R) <- rownames(Sigma)
    colnames(R) <- colnames(Sigma)
  }
  R
}

## ---------------------------------------------------------------------------
## Per-trait link-implicit residual variance.
##
## For non-Gaussian responses each row carries an implicit observation-level
## residual on the latent (link) scale. Putting this on the diagonal of the
## per-trait Sigma is what makes cross-family Sigma comparable on the same
## (latent) scale -- otherwise binomial diagonals are too small relative to
## what they would be on a Gaussian latent of comparable variance.
##
## Per-family formulas:
##   * gaussian (identity)           : sigma2_d = 0
##   * binomial (logit)              : sigma2_d = pi^2 / 3   (~3.290)
##   * binomial (probit)             : sigma2_d = 1
##   * binomial (cloglog)            : sigma2_d = pi^2 / 6   (~1.645)
##   * poisson (log, lognormal-Pois) : sigma2_d = log(1 + 1 / mu_t)
##                                     using the per-trait fitted mean mu_t
##                                     (lognormal-Poisson approximation).
##   * lognormal (log link)          : sigma2_d = 0  (sigma_eps already
##                                     models the log-scale residual directly)
##   * Gamma (log link)              : sigma2_d = trigamma(phi_gamma_t) where
##                                     phi_gamma_t is the per-trait shape.
##   * nbinom2 (log link)            : sigma2_d = trigamma(phi_hat) where
##                                     phi_hat is the per-trait NB2 dispersion
##                                     (Var = mu + mu^2 / phi). Theoretical
##                                     latent-scale residual variance under
##                                     NB2; matches Nakagawa & Schielzeth 2010
##                                     Table 2 / Stoklosa et al. 2022 MEE.
##   * tweedie (log link)            : sigma2_d = log(1 + phi_hat * mu_t^(p_hat - 2))
##                                     -- delta-method approximation for
##                                     Var(log Y) = Var(Y)/E(Y)^2 with the
##                                     Tweedie variance function Var(Y) = phi*mu^p.
##                                     Tweedie 1984 (variance function) +
##                                     Nakagawa & Schielzeth 2010 (delta method).
##   * Beta (logit link)             : sigma2_d = trigamma(mu_t * phi)
##                                                + trigamma((1 - mu_t) * phi)
##                                     -- delta-method on logit(y) under the
##                                     mu-phi parameterisation, since
##                                     logit(y) = log(B(a)) - log(B(b)) with
##                                     a = mu*phi, b = (1-mu)*phi and
##                                     Var(log B(a)) = trigamma(a). Uses the
##                                     trait-mean of mu = invlogit(eta).
##                                     Smithson & Verkuilen 2006.
##   * beta-binomial (logit link)    : sigma2_d = trigamma(mu_t * phi)
##                                                + trigamma((1 - mu_t) * phi)
##                                                + pi^2 / 3
##                                     -- the Beta-on-logit residual plus the
##                                     binomial-logit baseline pi^2/3
##                                     (Nakagawa & Schielzeth 2010).
##   * delta_lognormal (logit/log)   : sigma2_d = sigma_lognormal_hat^2 + pi^2/3
##                                     -- two-component approximation via the
##                                     law of total variance: sigma^2 from the
##                                     log-positive part + pi^2/3 from the
##                                     logit-Bernoulli baseline. Heuristic;
##                                     treat as approximate.
##   * delta_gamma (logit/log)       : sigma2_d = trigamma(1/phi_gamma_hat^2)
##                                     + pi^2/3. Same construction as
##                                     delta_lognormal but with the Gamma
##                                     log-scale variance trigamma(shape) for
##                                     shape = 1/phi^2.
##
## References:
##   * Nakagawa, S. & Schielzeth, H. (2010) Repeatability for Gaussian and
##     non-Gaussian data: a practical guide for biologists. Biological Reviews
##     85, 935-956. doi:10.1111/j.1469-185X.2010.00141.x
##   * Nakagawa, S., Johnson, P. C. D., & Schielzeth, H. (2017) The coefficient
##     of determination R^2 and intra-class correlation coefficient from
##     generalized linear mixed-effects models revisited and expanded. Journal
##     of the Royal Society Interface 14(134), 20170213.
##     doi:10.1098/rsif.2017.0213
##   * Stoklosa, J., Blakey, R. V. & Hui, F. K. C. (2022) An overview of
##     modern applications of negative binomial modelling in ecology and
##     biodiversity. Methods in Ecology and Evolution 13, 1199-1212.
##     doi:10.1111/2041-210X.13851
##   * Tweedie, M. C. K. (1984) An index which distinguishes between some
##     important exponential families. In Statistics: Applications and New
##     Directions (eds J. K. Ghosh & J. Roy), pp. 579-604. Indian Statistical
##     Institute, Calcutta.
##   * Smithson, M. & Verkuilen, J. (2006) A better lemon squeezer?
##     Maximum-likelihood regression with beta-distributed dependent
##     variables. Psychological Methods 11, 54-71.
##     doi:10.1037/1082-989X.11.1.54
##
## Returns a numeric vector of length n_traits, one entry per trait. A trait
## with multiple families or links is not reduced to a modal shortcut: its
## residual variance is returned as NA with a warning.
.link_residual_unsupported_link <- function(trait, family_label, link_label) {
  cli::cli_abort(c(
    "{family_label} link-residual variance is not defined for link {.val {link_label}}.",
    "i" = "Trait {.val {trait}} uses this family/link pair.",
    ">" = "Use a supported link for link-residual summaries, or set {.code link_residual = \"none\"}."
  ), class = "gllvmTMB_link_residual_unsupported_link")
}

.link_residual_trait_link_name <- function(fid, lid) {
  lid <- as.integer(lid[[1L]])
  if (fid == 1L) {
    nm <- .gllvmTMB_mspl_link_name(lid)
    if (!is.na(nm)) {
      return(nm)
    }
  }
  if (fid %in% c(2L, 4L, 5L, 6L, 10L, 11L, 15L) && identical(lid, 0L)) {
    return("log")
  }
  if (fid %in% c(7L, 8L) && identical(lid, 0L)) {
    return("logit")
  }
  nm <- .gllvmTMB_mspl_link_name(lid)
  if (!is.na(nm)) {
    return(nm)
  }
  paste0("link_id ", lid)
}

.link_residual_assert_log_link <- function(trait, family_label, lids_rows) {
  lids_t <- unique(lids_rows)
  if (length(lids_t) == 1L && identical(as.integer(lids_t), 0L)) {
    return(invisible(NULL))
  }
  link_label <- if (length(lids_t) == 1L) {
    .link_residual_trait_link_name(2L, lids_t)
  } else {
    "multiple links"
  }
  .link_residual_unsupported_link(trait, family_label, link_label)
}

.link_residual_assert_logit_link <- function(trait, family_label, lids_rows) {
  lids_t <- unique(lids_rows)
  if (length(lids_t) == 1L && identical(as.integer(lids_t), 0L)) {
    return(invisible(NULL))
  }
  link_label <- if (length(lids_t) == 1L) {
    .link_residual_trait_link_name(7L, lids_t)
  } else {
    "multiple links"
  }
  .link_residual_unsupported_link(trait, family_label, link_label)
}

link_residual_per_trait <- function(fit) {
  trait_names <- levels(fit$data[[fit$trait_col]])
  Tn <- length(trait_names)
  fids <- fit$tmb_data$family_id_vec
  lids <- fit$tmb_data$link_id_vec
  ## trait_id stored on tmb_data is 0-based.
  tids_obs <- fit$tmb_data$trait_id + 1L
  ## Prediction-only rows retain their offsets and covariates. Including
  ## them in the fitted mean changes Sigma when only a missing row changes.
  ## Older fits without a response mask contain complete rows.
  observed <- fit$tmb_data[["is_y_observed"]]
  if (!is.null(observed) &&
      (!(is.numeric(observed) || is.logical(observed)) || !is.null(dim(observed)) ||
       length(observed) != length(tids_obs) || !all(observed %in% c(0L, 1L)))) {
    cli::cli_abort(c(
      "The response mask does not match the fitted rows.",
      ">" = "Refit with the original response data before extracting link-scale variance."
    ), class = "gllvmTMB_link_residual_bad_mask")
  }
  ## Reconstruct modes once and only when the variance depends on eta.
  all_eta <- fit$report$eta
  eta_ready <- !isTRUE(fit$aghq$used)
  trait_eta <- function(rows) {
    if (!is.null(observed)) rows <- rows[observed[rows] == 1L]
    if (!length(rows)) return(NULL)
    if (!eta_ready) {
      all_eta <<- .aghq_conditional_training_eta(fit)
      eta_ready <<- TRUE
    }
    if (length(all_eta) < max(rows)) return(NULL)
    all_eta[rows]
  }
  sigma_eps <- as.numeric(fit$report$sigma_eps %||% 1)
  phi_gamma <- as.numeric(fit$report$phi_gamma %||% rep(1, Tn))
  out <- numeric(Tn)
  names(out) <- trait_names
  for (t in seq_len(Tn)) {
    rows_t <- which(tids_obs == t)
    if (length(rows_t) == 0L) {
      out[t] <- NA_real_
      next
    }
    fams_t <- fids[rows_t]
    fids_uniq <- unique(fams_t)
    if (length(fids_uniq) > 1L) {
      warning(
        sprintf(
          "Trait '%s' has rows from multiple families (%s); no single link-residual variance is defined.",
          trait_names[t],
          paste(fids_uniq, collapse = ", ")
        ),
        call. = FALSE
      )
      out[t] <- NA_real_
      next
    } else {
      fid <- fids_uniq
    }
    if (fid == 0L) {
      # gaussian, identity
      out[t] <- 0
    } else if (fid == 1L) {
      # binomial
      lid_t <- unique(lids[rows_t])
      if (length(lid_t) > 1L) {
        warning(
          sprintf(
            "Trait '%s' has multiple binomial links; no single link-residual variance is defined.",
            trait_names[t]
          ),
          call. = FALSE
        )
        out[t] <- NA_real_
        next
      }
      if (lid_t == 0L) {
        out[t] <- pi^2 / 3 # logit
      } else if (lid_t == 1L) {
        out[t] <- 1 # probit
      } else if (lid_t == 2L) {
        out[t] <- pi^2 / 6 # cloglog
      } else {
        .link_residual_unsupported_link(
          trait_names[t],
          "Binomial",
          .link_residual_trait_link_name(1L, lid_t)
        )
      }
    } else if (fid == 2L) {
      # poisson, log link
      .link_residual_assert_log_link(trait_names[t], "Poisson", lids[rows_t])
      ## Lognormal-Poisson approximation: sigma2_d = log(1 + 1 / mu_t).
      ## Use exp(eta) averaged across observed rows as the per-trait
      ## fitted mean. (Nakagawa & Schielzeth 2010, Table 2.)
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(exp(eta))
        out[t] <- if (is.finite(mu_t) && mu_t > 0) log1p(1 / mu_t) else NA_real_
      }
    } else if (fid == 3L) {
      # lognormal, log link
      out[t] <- 0
    } else if (fid == 4L) {
      # Gamma, log link
      ## Nakagawa & Schielzeth 2010, Table 2: log-scale residual for a
      ## Gamma response is trigamma(nu) where nu is the shape. The engine
      ## estimates ordinary Gamma shape per trait.
      phi_t <- if (length(phi_gamma) >= t) phi_gamma[t] else phi_gamma[1]
      nu_hat <- max(phi_t, 1e-12)
      out[t] <- trigamma(nu_hat)
    } else if (fid == 5L) {
      # nbinom2, log link
      ## Theoretical latent-scale residual variance under NB2 with log link:
      ## sigma2_d = trigamma(phi). Matches Nakagawa & Schielzeth 2010 (Gamma
      ## limit) and Stoklosa et al. 2022 (NB2 in ecology). phi is per-trait.
      phi_vec <- as.numeric(fit$report$phi_nbinom2 %||% rep(1, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      out[t] <- trigamma(max(phi_t, 1e-12))
    } else if (fid == 6L) {
      # tweedie, log link
      ## Delta-method approximation for Var(log Y) under Tweedie:
      ## Var(Y) = phi * mu^p, so Var(log Y) ~ Var(Y)/E(Y)^2 = phi * mu^(p-2).
      ## Use log1p() form for stability when phi*mu^(p-2) is large.
      phi_vec <- as.numeric(fit$report$phi_tweedie %||% rep(1, Tn))
      p_vec <- as.numeric(fit$report$p_tweedie %||% rep(1.5, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      p_t <- if (length(p_vec) >= t) p_vec[t] else p_vec[1]
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(exp(eta))
        out[t] <- if (is.finite(mu_t) && mu_t > 0) {
          log1p(phi_t * mu_t^(p_t - 2))
        } else {
          NA_real_
        }
      }
    } else if (fid == 7L) {
      # Beta, logit link
      .link_residual_assert_logit_link(trait_names[t], "Beta", lids[rows_t])
      ## Delta-method residual variance for logit(Y) under a Beta(a, b)
      ## response with a = mu*phi, b = (1-mu)*phi: Var(logit Y) =
      ## trigamma(a) + trigamma(b). Smithson & Verkuilen 2006 Eq. 9.
      phi_vec <- as.numeric(fit$report$phi_beta %||% rep(1, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(stats::plogis(eta))
        ## Clamp mu_t away from 0 and 1 before forming a_t, b_t. Without
        ## this, a saturated Beta fit (eta -> +/-Inf, so plogis(eta) -> 0
        ## or 1) collapses one of (a_t, b_t) to the 1e-12 floor, making
        ## trigamma(1e-12) ~ 1e24 and crushing any reported correlation
        ## to zero. Clamping `mu_t` keeps `a_t` and `b_t` interpretable;
        ## the residual `max(.., 1e-12)` on `a_t, b_t` is now defence-in-
        ## depth for degenerate `phi_t` rather than the primary guard.
        ## Phase 1b mu_t clamp (Gauss persona consult 2026-05-14).
        mu_t <- pmin(pmax(mu_t, 1e-6), 1 - 1e-6)
        a_t <- max(mu_t * phi_t, 1e-12)
        b_t <- max((1 - mu_t) * phi_t, 1e-12)
        out[t] <- trigamma(a_t) + trigamma(b_t)
      }
    } else if (fid == 8L) {
      # beta-binomial, logit link
      .link_residual_assert_logit_link(
        trait_names[t], "Beta-binomial", lids[rows_t]
      )
      ## On the logit-link latent scale, beta-binomial decomposes into the
      ## binomial-logit baseline pi^2 / 3 (Nakagawa & Schielzeth 2010) plus
      ## the Beta(a, b) overdispersion residual trigamma(a) + trigamma(b)
      ## (Smithson & Verkuilen 2006). Sum gives the total logit-residual.
      phi_vec <- as.numeric(fit$report$phi_betabinom %||% rep(1, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(stats::plogis(eta))
        ## Same mu_t clamp as the Beta branch above; without it a
        ## saturated betabinomial fit yields a meaningless near-zero
        ## correlation via the trigamma(1e-12) blow-up. The pi^2/3
        ## baseline keeps the result finite without the clamp, but the
        ## Beta-overdispersion contribution still inflates spuriously.
        mu_t <- pmin(pmax(mu_t, 1e-6), 1 - 1e-6)
        a_t <- max(mu_t * phi_t, 1e-12)
        b_t <- max((1 - mu_t) * phi_t, 1e-12)
        out[t] <- pi^2 / 3 + trigamma(a_t) + trigamma(b_t)
      }
    } else if (fid == 9L) {
      # student-t, identity link
      ## Variance of a Student-t with scale sigma and df > 2 is
      ## sigma^2 * df / (df - 2). For df <= 2 the variance is undefined
      ## (Lange et al. 1989 JASA 84:881-896; Pinheiro et al. 2001 CSDA
      ## 38:367-386). Return NA rather than fabricating a finite variance.
      sigma_vec <- as.numeric(fit$report$sigma_student %||% rep(1, Tn))
      df_vec <- as.numeric(fit$report$df_student %||% rep(Inf, Tn))
      sigma_t <- if (length(sigma_vec) >= t) sigma_vec[t] else sigma_vec[1]
      df_t <- if (length(df_vec) >= t) df_vec[t] else df_vec[1]
      if (isTRUE(df_t == Inf)) {
        ## df = Inf is the Gaussian limit (report$df_student overflows to
        ## Inf past log_df ~ 709): the variance is sigma^2 (#1487).
        out[t] <- sigma_t^2
      } else if (is.finite(df_t) && df_t > 2) {
        out[t] <- sigma_t^2 * df_t / (df_t - 2)
      } else {
        warning(
          sprintf(
            "Student-t df = %.3g for trait '%s' is <= 2; variance is undefined, so link-scale covariance summaries return NA.",
            df_t,
            trait_names[t]
          ),
          call. = FALSE
        )
        out[t] <- NA_real_
      }
    } else if (fid == 10L) {
      # truncated_poisson, log link
      ## Untruncated lognormal-Poisson approximation: sigma2_d = log(1 + 1/mu_t).
      ## The truncation correction is small in regimes with mu_t >= 1
      ## (Cameron & Trivedi 2013, Regression Analysis of Count Data, ch. 4).
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(exp(eta))
        out[t] <- if (is.finite(mu_t) && mu_t > 0) log1p(1 / mu_t) else NA_real_
      }
    } else if (fid == 11L) {
      # truncated_nbinom2, log link
      ## Same theoretical latent-scale residual variance as NB2 with log
      ## link: sigma2_d = trigamma(phi). Truncation does not change the
      ## leading-order log-scale residual under the Cameron & Trivedi
      ## (2013, ch. 4) approximation. phi is per-trait via log_phi_truncnb2.
      phi_vec <- as.numeric(fit$report$phi_truncnb2 %||% rep(1, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      out[t] <- trigamma(max(phi_t, 1e-12))
    } else if (fid == 12L) {
      # delta_lognormal (logit/log)
      ## Approximate marginal latent-scale residual via law of total variance:
      ##   Var(eta-residual) ~ Var(log y | y > 0) + Var(presence-on-logit)
      ##                     = sigma_lognormal^2 + pi^2 / 3.
      sigma_vec <- as.numeric(fit$report$sigma_lognormal_delta %||% rep(1, Tn))
      sigma_t <- if (length(sigma_vec) >= t) sigma_vec[t] else sigma_vec[1]
      out[t] <- sigma_t^2 + pi^2 / 3
    } else if (fid == 13L) {
      # delta_gamma (logit/log)
      ## trigamma(1/phi^2) is the log-scale Gamma residual; pi^2/3 the
      ## logit-Bernoulli baseline.
      phi_vec <- as.numeric(fit$report$phi_gamma_delta %||% rep(1, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      shape_t <- 1 / max(phi_t^2, 1e-12)
      out[t] <- trigamma(shape_t) + pi^2 / 3
    } else if (fid == 14L) {
      # ordinal_probit
      ## Wright/Falconer/Hadfield threshold model: the latent residual is
      ## standard normal by construction (epsilon ~ N(0, 1)), so
      ## sigma_d^2 = 1 EXACTLY under the probit-liability convention -- no
      ## trigamma / delta-method approximation is needed. This defines the
      ## ordinal latent scale; it does not by itself make estimates directly
      ## comparable with an observed continuous response (Hadfield 2015 MEE
      ## 6:706-714; Felsenstein 2005,
      ## 2012; Dempster & Lerner 1950; Falconer & Mackay 1996).
      out[t] <- 1
    } else if (fid == 15L) {
      # nbinom1, log link
      ## NB1 has a LINEAR mean-variance, Var(Y) = mu * (1 + phi), so its
      ## log-scale residual is mu-DEPENDENT and the NB2 trigamma(phi)
      ## identity does NOT carry over. (NB2's gamma-frailty log-variance
      ## trigamma(phi) is mu-free because NB2 mixes Poisson over a
      ## Gamma(shape = phi) frailty; NB1's Poisson-Gamma representation has
      ## shape = mu/phi, which depends on mu, so no constant-trigamma form
      ## exists.) Use the delta-method / lognormal approximation instead --
      ## the same machinery used for the Poisson (fid 2) and Tweedie (fid 6)
      ## branches above: Var(log Y) ~ Var(Y) / E(Y)^2 = mu*(1+phi)/mu^2 =
      ## (1 + phi) / mu, in the stable log1p form. As phi -> 0 this reduces
      ## to the Poisson branch log1p(1 / mu_t). Per-trait phi via
      ## log_phi_nbinom1; mu_t = mean(exp(eta)) across observed rows.
      ## (Nakagawa & Schielzeth 2010 delta method; Hilbe 2011 NB1 variance.)
      phi_vec <- as.numeric(fit$report$phi_nbinom1 %||% rep(1, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(exp(eta))
        out[t] <- if (is.finite(mu_t) && mu_t > 0) {
          log1p((1 + phi_t) / mu_t)
        } else {
          NA_real_
        }
      }
    } else if (fid == 16L) {
      # multinomial (baseline-category logit), fid 16.
      ## DIAGONAL of the softmax observation-scale residual: each of the K-1
      ## baseline-category contrasts is itself a logit, so its per-contrast
      ## link-residual variance is pi^2/3 -- exactly binomial(link = "logit").
      ## The pi^2/6 OFF-diagonal coupling from the shared baseline category is a
      ## full (K-1)x(K-1) matrix, not a scalar, and is added by extract_Sigma()
      ## via .multinomial_link_residual_offdiag(); this scalar path carries the
      ## diagonal only (McFadden 1974; Nakagawa & Schielzeth 2010).
      out[t] <- pi^2 / 3
    } else if (fid == 17L) {
      # zi_poisson (fid 17), log link
      ## Review R2 (2026-09-02): the 14-slot registry contract names a
      ## link_residual_rule for every family; zi_poisson had none, so
      ## extract_Sigma(link_residual = "auto") silently returned NA here.
      ## Rule: the zi mixture's count-scale residual is the CONDITIONAL
      ## count family's rule (Decision 3, dev/gapclose/arcD/alignment-zi.md)
      ## -- i.e. exactly the fid == 2 (plain Poisson) branch above, applied
      ## to the same mu_t = mean(exp(eta)) across observed rows. This is
      ## deliberately the count-process residual, NOT a residual that also
      ## incorporates the extra between-observation variance the mixture
      ## itself contributes (Var(Y) = (1-zi)*mu*(1 + zi*mu), fitted_response
      ## _rule / variance_rule in alignment-zi.md) -- documented as a scope
      ## boundary, not silently narrowed.
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(exp(eta))
        out[t] <- if (is.finite(mu_t) && mu_t > 0) log1p(1 / mu_t) else NA_real_
      }
    } else if (fid == 18L) {
      # zi_nbinom2 (fid 18), log link
      ## Same "conditional count family's rule" choice as fid 17 above,
      ## applied to fid 5's NB2 trigamma(phi) form (log_phi_nbinom2 is
      ## REUSED for zi_nbinom2, per Decision 4 -- so the same dispersion
      ## vector and the same rule apply unchanged).
      phi_vec <- as.numeric(fit$report$phi_nbinom2 %||% rep(1, Tn))
      phi_t <- if (length(phi_vec) >= t) phi_vec[t] else phi_vec[1]
      out[t] <- trigamma(max(phi_t, 1e-12))
    } else if (fid == 19L) {
      # zi_binomial (fid 19), logit link only (R/families.R restricts it)
      ## Same "conditional count family's rule" choice as fid 17/18 above,
      ## applied to fid 1's logit-binomial constant pi^2/3 -- zi_binomial
      ## has no probit/cloglog route, so no link_id dispatch is needed here.
      out[t] <- pi^2 / 3
    } else if (fid == 20L) {
      # ordinal_logit
      ## The cumulative-logit analogue of fid 14 (ordinal_probit): the
      ## latent residual is standard LOGISTIC by construction (epsilon ~
      ## Logistic(0, 1), Var = pi^2/3), so sigma_d^2 = pi^2/3 EXACTLY under
      ## the logit-liability convention -- no trigamma / delta-method
      ## approximation is needed, same as the probit case's sigma_d^2 = 1.
      out[t] <- pi^2 / 3
    } else if (fid == 21L) {
      # censored_poisson (fid 21, Arc E #1244; renumbered 2026-09-03 from
      # 20 -- ordinal_logit, PR #1250, holds 20), log link.
      ## Reuses fid == 2's plain-Poisson rule unchanged, applied to the
      ## trait's mean UNDER THE UNDERLYING PROCESS (mean(exp(eta)) across
      ## observed rows, including censored counts) -- this is the
      ## count-process residual, not one that also incorporates the extra
      ## variance right-censoring itself contributes. Stated scope boundary,
      ## see dev/gapclose/arcE/alignment-censored-poisson.md.
      eta <- trait_eta(rows_t)
      if (is.null(eta)) {
        out[t] <- NA_real_
      } else {
        mu_t <- mean(exp(eta))
        out[t] <- if (is.finite(mu_t) && mu_t > 0) log1p(1 / mu_t) else NA_real_
      }
    } else {
      out[t] <- NA_real_
    }
  }
  if (anyNA(out)) {
    warning(
      sprintf(
        "Link-scale residual variance is unavailable for trait(s): %s. Returning NA rather than substituting a finite value.",
        paste(names(out)[is.na(out)], collapse = ", ")
      ),
      call. = FALSE
    )
  }
  out
}

## TRUE when the per-trait link residual changes diag(Sigma). NA counts: an
## unavailable residual makes that diagonal entry NA, also when no other trait
## has a non-zero residual (#2134).
.has_link_residual <- function(x) anyNA(x) || any(x != 0)

## Which pseudo-traits belong to one `multinomial()` trait, and what they are
## called. expand_multinomial_response() names them "<base>:<category>", and
## both parts may contain ":", so the label alone does not say where to cut.
## Pseudo-traits are one block when they share a `multinom_group_id`, that is an
## observation. The category is cut off with the labels the fit recorded
## (`categories`, baseline first). A fit to data that were already expanded has
## none; there the common part of the block's labels up to a colon is the base.
## Without a group id (or a common part) the cut is at the last colon.
## Returns vectors along `trait_names`; `block` is 0 for other traits.
.multinomial_blocks <- function(trait_names, tmb_data, categories = NULL) {
  K1 <- tmb_data$multinom_K_per_trait
  base <- sub(":[^:]*$", "", trait_names)
  category <- sub("^.*:", "", trait_names)
  block <- integer(length(trait_names))
  is_mn <- !is.na(K1) & K1 > 0L
  if (length(K1) != length(trait_names) || !any(is_mn)) {
    return(list(block = block, base = base, category = category))
  }
  block[is_mn] <- match(base[is_mn], unique(base[is_mn]))
  gid <- tmb_data$multinom_group_id
  tid <- tmb_data$trait_id
  if (is.null(gid) || length(gid) != length(tid)) {
    return(list(block = block, base = base, category = category))
  }
  by_group <- split(as.integer(tid) + 1L, ifelse(gid < 0L, NA, gid))
  members <- unique(lapply(unname(by_group), unique))
  members <- members[order(lengths(members))]   # a complete observation wins
  for (b in seq_along(members)) {
    idx <- members[[b]]                 # category order
    block[idx] <- b
    lab <- trait_names[idx]
    suffix <- paste0(":", categories[-1L])
    if (length(suffix) == length(idx) && all(endsWith(lab, suffix))) {
      base[idx] <- substr(lab, 1L, nchar(lab) - nchar(suffix))
      category[idx] <- categories[-1L]
    } else if (length(idx) > 1L) {
      cuts <- gregexpr(":", lab[1L], fixed = TRUE)[[1L]]
      common <- cuts[cuts > 0L & vapply(cuts, function(k) {
        all(startsWith(lab, substr(lab[1L], 1L, k)))
      }, logical(1))]
      if (length(common) > 0L) {
        base[idx] <- substr(lab[1L], 1L, max(common) - 1L)
        category[idx] <- substring(lab, max(common) + 1L)
      }
    }
  }
  list(block = block, base = base, category = category)
}

## Off-diagonal block of the multinomial softmax link residual.
##
## A `multinomial()` trait over K categories is fitted as K-1 baseline-category
## contrast pseudo-traits, named "<base>:<cat>" (see
## expand_multinomial_response()) and each carrying multinom_K_per_trait == K-1.
## The softmax observation-scale residual over those contrasts is the full
## matrix (pi^2/6)(I + J): pi^2/3 on the diagonal (handled per-trait by
## link_residual_per_trait(); each contrast is a logit) and pi^2/6 off-diagonal
## (the SHARED baseline category couples the contrasts; McFadden 1974 random-
## utility / Gumbel origin). This helper returns ONLY the off-diagonal part as a
## T x T matrix (pi^2/6 within each multinomial block, 0 everywhere else,
## including all diagonals), positionally aligned to `trait_names`. It is
## tier-agnostic -- extract_Sigma() adds it to whatever tier Sigma it builds --
## and multi-block safe (two multinomial traits couple only within their own
## block; a normal/Gaussian trait contributes nothing and receives no coupling).
## `block` comes from .multinomial_blocks(); by default it is read off the labels.
.multinomial_link_residual_offdiag <- function(
  trait_names, multinom_K_per_trait,
  block = .multinomial_blocks(
    trait_names, list(multinom_K_per_trait = multinom_K_per_trait)
  )$block
) {
  Tn <- length(trait_names)
  M <- matrix(0, Tn, Tn, dimnames = list(trait_names, trait_names))
  if (is.null(multinom_K_per_trait) || length(multinom_K_per_trait) != Tn ||
      !any(multinom_K_per_trait > 0L)) {
    return(M)
  }
  is_mn <- multinom_K_per_trait > 0L
  ## Each block is one multinomial trait; its members are its K-1 contrasts.
  for (b in unique(block[is_mn])) {
    idx <- which(is_mn & block == b)
    if (length(idx) < 2L) next          # K = 2 (single contrast) has no coupling
    M[idx, idx] <- pi^2 / 6
    M[cbind(idx, idx)] <- 0             # off-diagonal only; diagonal is pi^2/3 elsewhere
  }
  M
}

#' Extract the implied trait covariance / correlation at one tier
#'
#' Implements the decomposition
#' \deqn{\boldsymbol\Sigma_\text{tier} \;=\; \underbrace{\boldsymbol\Lambda_\text{tier}\boldsymbol\Lambda_\text{tier}^\top}_{\text{shared (latent)}} \;+\; \underbrace{\boldsymbol\Psi_\text{tier}}_{\text{unique}},}
#' where ordinary `latent()` now carries both \eqn{\boldsymbol\Lambda} and the
#' diagonal \eqn{\boldsymbol\Psi} companion by default. This is the same
#' decomposition the behavioural-syndromes / phenotypic-integration literature
#' uses (Bartholomew et al. 2011).
#'
#' ## Legacy covariance wrappers
#'
#' `extract_Sigma_B()` and `extract_Sigma_W()` are soft-deprecated
#' compatibility wrappers. They still return their historical `Sigma_B` /
#' `R_B` and `Sigma_W` / `R_W` field names, respectively, but new code should
#' call this function with `level = "unit"` or `level = "unit_obs"`.
#'
#' ## When a fit has no Psi component
#'
#' If the formula deliberately uses
#' `latent(0 + trait | unit, d = K, unique = FALSE)`, the engine fits only the
#' \eqn{\boldsymbol\Lambda \boldsymbol\Lambda^\top} component. Calling
#' `extract_Sigma(fit, level, part = "total")` then returns just the shared
#' component. This is useful for an intentionally loadings-only target. It should
#' not be described as a full liability-scale covariance (binomial, ordinal and
#' multinomial traits) unless the link residual is also included
#' (`link_residual = "auto"`). Without that addition,
#' `part = "total"` is the **latent-scale** fitted covariance
#' (\eqn{\boldsymbol\Lambda\boldsymbol\Lambda^\top + \boldsymbol\Psi} only).
#' Whether the diagonal is incomplete depends on the estimand and response
#' family.
#'
#' For Gaussian / lognormal / Gamma fits this function emits an advisory note
#' when a reduced-rank tier has no Psi component. Use the ordinary
#' `latent(..., unique = TRUE)` default for
#' \eqn{\boldsymbol\Lambda\boldsymbol\Lambda^\top + \boldsymbol\Psi}.
#'
#' For non-Gaussian families a family/link-implicit residual variance has a
#' closed form or an approximation that `link_residual = "auto"` adds to the
#' diagonal of \eqn{\boldsymbol\Sigma}. For binomial, ordinal and multinomial
#' traits this gives the **liability scale** of de Villemereuil, Schielzeth,
#' Nakagawa and Morrissey (2016, Eq. 24). For Poisson, negative binomial, Gamma,
#' Tweedie and Beta traits it adds a distribution-specific variance approximation
#' instead; see the `link_residual` argument below.
#'
#' ## The `part` argument
#'
#' \describe{
#'   \item{`"total"` (default)}{
#'     \eqn{\boldsymbol\Sigma_\text{tier} = \boldsymbol\Lambda \boldsymbol\Lambda^\top + \boldsymbol\Psi}
#'     -- the matrix users almost always want for reporting correlations.}
#'   \item{`"shared"`}{
#'     \eqn{\boldsymbol\Lambda \boldsymbol\Lambda^\top} only -- the
#'     reduced-rank, rotation-invariant component. Diagonals are
#'     \eqn{\sum_\ell \Lambda_{t\ell}^2}; these are *not* the trait
#'     variances, they are the *shared* part of the trait variances.}
#'   \item{`"unique"`}{
#'     \eqn{\boldsymbol\Psi_\text{tier}} only -- the trait-specific unique
#'     variances, returned as a length-`T` named numeric vector (the
#'     diagonal of \eqn{\boldsymbol\Psi}).}
#' }
#'
#' ## Caveat: `"shared"` vs `"unique"` partition is only weakly identified
#'
#' The total \eqn{\boldsymbol\Sigma_\text{tier} = \boldsymbol\Lambda \boldsymbol\Lambda^\top + \boldsymbol\Psi}
#' is rotation-invariant, so `part = "total"` avoids arbitrary loading rotation.
#' Rotation invariance does not guarantee that the data identify every covariance
#' entry; fit health, sample design, and uncertainty still matter. The *split*
#' between \eqn{\boldsymbol\Lambda \boldsymbol\Lambda^\top}
#' and \eqn{\boldsymbol\Psi} is only weakly identified -- different optimiser
#' starts can flow trait \eqn{t}'s variance more into the shared
#' (`"shared"`) or unique (`"unique"`) component, with the same total
#' likelihood. In a synthetic Poisson + OLRE recovery run with target
#' \eqn{\sigma^2_S = (0.5, 0.4, 0.3, 0.6)}, gllvmTMB returned
#' \eqn{(0, 0.67, 0, 0.57)} -- total trait variances correct, but the
#' partition arbitrary.
#'
#' This is the standard rotation-and-shift indeterminacy of factor models
#' (gllvm and Hmsc have it too); communality \eqn{c_t^2} computed from
#' a single fit therefore inherits the same indeterminacy. **For
#' interpretation, lean on `part = "total"` for correlations and use
#' `extract_communality()` only when paired with [bootstrap_Sigma()] or
#' the variance-decomposition consistency checks in
#' [gllvmTMB_diagnose()].**
#'
#' ## Family-aware link residuals
#'
#' For non-Gaussian responses `link_residual = "auto"` adds a per-trait variance
#' \eqn{\sigma^2_d} to the diagonal of \eqn{\boldsymbol\Sigma}. What the sum means
#' depends on the family. For binomial, ordinal and multinomial traits
#' \eqn{\sigma^2_d} is a constant fixed by the link, and the result is the
#' marginal **liability-scale** covariance (de Villemereuil et al. 2016, Eq. 24).
#' For Poisson, negative binomial, Gamma, Tweedie and Beta traits
#' \eqn{\sigma^2_d} is a distribution-specific variance approximation on the link
#' scale that depends on the fitted mean, the dispersion or both; the result is
#' not a liability scale. Beta-binomial and delta traits add both kinds of term.
#' `"none"` leaves the fitted **latent-scale** covariance
#' (\eqn{\boldsymbol\Lambda\boldsymbol\Lambda^\top + \boldsymbol\Psi} without
#' \eqn{\sigma^2_d}; their Eq. 4). Adding \eqn{\sigma^2_d} can make the
#' denominator explicit, but it does not make different response families
#' directly commensurate without additional scientific assumptions.
#'
#' Per-family formulas (Nakagawa & Schielzeth 2010; Nakagawa, Johnson &
#' Schielzeth 2017):
#'
#' \tabular{ll}{
#'   `gaussian` (identity)             \tab \eqn{\sigma^2_d = 0} \cr
#'   `binomial(link = "logit")`        \tab \eqn{\sigma^2_d = \pi^2/3 \approx 3.290} \cr
#'   `binomial(link = "probit")`       \tab \eqn{\sigma^2_d = 1} \cr
#'   `binomial(link = "cloglog")`      \tab \eqn{\sigma^2_d = \pi^2/6 \approx 1.645} \cr
#'   `poisson(link = "log")`           \tab \eqn{\sigma^2_d = \log(1 + 1/\hat\mu_t)} (lognormal-Poisson approx.) \cr
#'   `lognormal(link = "log")`         \tab \eqn{\sigma^2_d = 0} (sigma_eps already models the log-scale residual) \cr
#'   `Gamma(link = "log")`             \tab \eqn{\sigma^2_d = \psi'(\hat\nu)} where \eqn{\hat\nu = \hat\phi_{\gamma,t}} is the per-trait shape \cr
#'   `nbinom2(link = "log")`           \tab \eqn{\sigma^2_d = \psi'(\hat\phi)} where \eqn{\hat\phi} is the per-trait NB2 dispersion \cr
#'   `tweedie(link = "log")`           \tab \eqn{\sigma^2_d = \log(1 + \hat\phi \hat\mu_t^{\hat p - 2})} (delta method) \cr
#'   `Beta(link = "logit")`            \tab \eqn{\sigma^2_d = \psi'(\hat\mu_t \hat\phi) + \psi'((1 - \hat\mu_t)\hat\phi)} (Smithson & Verkuilen 2006) \cr
#'   `betabinomial(link = "logit")`    \tab \eqn{\sigma^2_d = \pi^2/3 + \psi'(\hat\mu_t \hat\phi) + \psi'((1 - \hat\mu_t)\hat\phi)}
#' }
#'
#' `multinomial()` is the exception to the scalar-per-trait table: its
#' distribution-specific residual is not a scalar but the \eqn{(K-1)\times(K-1)}
#' matrix \eqn{(\pi^2/6)(\mathbf{I} + \mathbf{J})} over the category-contrast
#' pseudo-traits -- \eqn{\pi^2/3} on the diagonal (each baseline contrast is a
#' logit, exactly as for `binomial(link = "logit")`) and \eqn{\pi^2/6}
#' off-diagonal (the shared baseline category couples the contrasts). This is the
#' residual covariance implied by the softmax's random-utility (Gumbel)
#' representation (McFadden 1974), and it reduces to the binomial \eqn{\pi^2/3} at
#' \eqn{K = 2}.
#' (It is distinct from MCMCglmm's *arbitrary* fixed identification residual
#' \eqn{(1/K)(\mathbf{I}+\mathbf{J})} and that package's MCMC-specific \eqn{c^2}
#' overdispersion correction, neither of which a direct softmax fit needs.)
#' `link_residual = "auto"` (the default) applies this full-matrix residual: the
#' \eqn{(\pi^2/6)(\mathbf{I}+\mathbf{J})} block is added to the multinomial
#' trait's \eqn{(K-1)}-contrast block of \eqn{\boldsymbol\Sigma} (the diagonal
#' \eqn{\pi^2/3} entry-by-entry with the other families, the \eqn{\pi^2/6}
#' off-diagonal as a block); `"none"` returns the latent-scale covariance
#' (\eqn{\boldsymbol\Lambda\boldsymbol\Lambda^\top + \boldsymbol\Psi}) without
#' link-implicit \eqn{\sigma^2_d}. The
#' addition is tier-agnostic -- it applies to whichever tier \eqn{\boldsymbol\Sigma}
#' is requested (`level = "phy"`, a spatial or kernel tier, or an ordinary latent
#' term) -- and it makes the categorical block commensurable with any single-scale
#' (e.g. Gaussian) trait sharing the fit. Relatedly, a *diagonal* among-category V
#' is not independence: the independence null for the contrasts is itself
#' \eqn{(\mathbf{I}+\mathbf{J})}-structured (equal diagonal, equal off-diagonal).
#'
#' For mixed-family fits the residual is computed *per trait* when that trait has
#' one unambiguous family/link, then added to the diagonal
#' of \eqn{\boldsymbol\Sigma} entry-by-entry. The default
#' `link_residual = "auto"` applies this; `"none"` returns the fitted model
#' covariance without link-residual additions
#' (\eqn{\boldsymbol\Lambda \boldsymbol\Lambda^\top + \boldsymbol\Psi} where a
#' latent decomposition is present). For continuous-only Gaussian or lognormal fits
#' `"auto"` is a no-op (their per-trait \eqn{\sigma^2_d} is zero).
#'
#' Citations: Nakagawa & Schielzeth (2010); Nakagawa, Johnson & Schielzeth
#' (2017); McFadden (1974) for the multinomial-logit random-utility residual —
#' see \strong{References} below.
#'
#' ## Future: 3+ latent tiers
#'
#' The engine currently supports two `latent()` tiers (`"unit"` and
#' `"unit_obs"`); legacy `level = "B"` and `"W"` aliases are still accepted
#' with a soft-deprecation message.
#' `level = "phy"` extracts the phylogenetic implied
#' \eqn{\boldsymbol\Sigma_\text{phy}} from `phylo_latent()`. If a future
#' release adds 3+ latent tiers, `level = "<colname>"` will dispatch to the
#' corresponding tier without API change. For now, a custom string that is
#' not the fitted `name` of a kernel tier (see the `level` argument) errors with a
#' clear unsupported-level message.
#'
#' @param fit A fit returned by [gllvmTMB()]. Admitted `engine = "julia"`
#'   bridge fits expose the ordinary unit tier only: `link_residual = "none"`
#'   reconstructs \eqn{\Lambda\Lambda^\top} from retained loadings, while
#'   `link_residual = "auto"` uses the retained GLLVModels.jl residual-augmented
#'   payload where available and keeps Gaussian / lognormal rows on the native
#'   no-op convention. `unit_obs`, structured tiers, and augmented-slope tiers
#'   remain gated for Julia bridge extractors.
#' @param level One of `"unit"` (between-unit), `"unit_obs"` (within-unit),
#'   `"phy"` (phylogenetic), `"column_coef"` (the response-column coefficient
#'   basis covariance), `"column_slope"` (the predictor-basis covariance
#'   from [slope()], [phylo_slope()], [animal_slope()], [kernel_slope()],
#'   [spatial_slope()], or the corresponding `*_indep()` / `*_dep()` canonical
#'   form), `"spatial"`,
#'   the fitted `name` of a named `kernel_*()` tier (for example
#'   `level = "cross"`), `"cluster"`, or `"cluster2"` (a
#'   second, independent diagonal grouping alongside `"cluster"` -- see the
#'   `cluster2` argument to [gllvmTMB()]). Legacy aliases
#'   `"B"`, `"W"`, and `"spde"` are accepted with a soft-deprecation
#'   message.
#' @param part One of `"total"` (default), `"shared"`, `"unique"`. `"psi"`
#'   is an alias for `"unique"` (the per-trait residual Psi diagonal, now
#'   folded into `latent()` by default).
#' @param link_residual For non-Gaussian fits. `"auto"` (default) adds a
#'   per-trait link-specific implicit residual variance \eqn{\sigma^2_d} to the
#'   diagonal of `Sigma`. For binomial, ordinal and multinomial traits this gives
#'   the marginal **liability-scale** interpretation (de Villemereuil et al. 2016,
#'   Eq. 24); for Poisson, negative binomial, Gamma, Tweedie and Beta traits it
#'   adds a distribution-specific variance approximation. In mixed-family fits each
#'   unambiguous trait gets the residual implied by its family/link (see
#'   "Family-aware link residuals" below for the full table). `"none"` returns
#'   the fitted model covariance on the **latent scale** without
#'   link-residual additions (\eqn{\boldsymbol\Lambda \boldsymbol\Lambda^\top +
#'   \boldsymbol\Psi} where a latent decomposition is present; Eq. 4). For
#'   Gaussian or lognormal-only fits this argument is effectively a no-op (their
#'   implied \eqn{\sigma^2_d = 0}). A trait whose rows come from more than one
#'   family, such as a count and a detection source in [isdm_sources()], has no
#'   single link residual: `"auto"` then gives `NA` for its variance and
#'   correlations, with a warning. Use `"none"` for such fits.
#' @param .skip_warn Internal flag (default `FALSE`). When `TRUE`,
#'   suppresses the once-per-session deprecation message that the
#'   internal `.normalise_level()` helper emits for legacy `level`
#'   aliases (`"B"`, `"W"`, `"spde"`, `"total"`). Used by internal
#'   callers (e.g. [extract_Omega()]) that have already issued the
#'   deprecation message themselves; not part of the public API.
#' @return For `part = "total"` or `"shared"`: a list with components
#'   `Sigma` (T x T matrix), `R` (T x T correlation matrix; only for
#'   `"total"`), `level`, `part`, and `note` (character vector of
#'   advisory messages, e.g. about a no-Psi `unique = FALSE` fit).
#'
#'   For `part = "unique"`: a list with `s` (length-T named numeric
#'   vector of unique variances), `level`, `part`, `note`.
#'
#'   A structured trait-intercept fit with fixed `rho < 1` or estimated
#'   `rho = NULL` also returns `source_strength` at `level = "phy"` (or its
#'   named kernel alias), or `level = "spatial"` for spatial terms. It contains `term`, `source`, `grouping`, `labels`,
#'   `resolved_scale`, `source_diagonal`, `value`, and `status` (fixed or
#'   estimated), plus mode and diagnostic metadata. Spatial metadata also
#'   reports `kappa`; its source diagonal is evaluated at that fitted inverse
#'   range, without normalization. `Sigma` remains the
#'   trait covariance; the covariance across source levels is
#'   \eqn{K_\rho = \rho K + (1-\rho)\mathrm{diag}(\mathrm{diag}(K))}.
#'   The source covariance is not materialized for extraction. Strength is
#'   distinct from a variance share; source-strength intervals are unavailable.
#'   Estimated fits report `nll_score_logit` and `nll_score_rho`, derivatives
#'   of the negative log likelihood on the fitted logit and physical strength
#'   scales. A small logit derivative alone is not evidence of an interior
#'   optimum near zero or one; an unrepresentable physical score is `NA`.
#'
#'   For `level = "column_slope"`: a list with the named `1 x 1` or `P x P`
#'   predictor covariance `Sigma`, its correlation matrix `R`, `level`,
#'   `part`, `predictors`, `column_labels`, `source`, and `note`. `source`
#'   contains `type` (`"ordinary"`, `"phylo"`, `"animal"`, `"kernel"`, or
#'   `"spatial"`),
#'   the response-column `grouping`, and its aligned `labels`; kernel sources
#'   additionally report `name` and `scale = "as_supplied"`. Spatial sources
#'   additionally report aligned coordinates, coordinate-column names and
#'   supplied units, `kappa`, practical range, projected-normalization method,
#'   and `K_column`. Use only `level = "column_slope"` for a
#'   [spatial_slope()] fit; `level = "spatial"` is reserved for the separate
#'   observation-space SPDE covariance and fails clearly for this model. The fitted
#'   coefficient contract is
#'   \eqn{\mathrm{Cov}(\mathrm{vec}(B^\mathsf{T})) = K_\mathrm{column}
#'   \otimes \Sigma}. For `P = 1`, full and diagonal bars are the same model
#'   and return the same object with canonical `part = "dep"`.
#'
#'   For `level = "column_coef"`: a list with coefficient-basis covariance
#'   `Sigma`, correlation `R`, ordered `basis`, aligned response-column
#'   `source`, `rho_status`, `rho`, and (for [phylo_coef()], [animal_coef()],
#'   [kernel_coef()], or [spatial_coef()] fits) the effective source covariance
#'   `K_rho`. Spatial sources additionally report the same aligned coordinates,
#'   range, normalization, and `K_column` metadata as [spatial_slope()]. IID
#'   [column_coef()] fits report `rho_status = "not_applicable"`, `rho = NULL`,
#'   and `K_rho = NULL`.
#'
#'   For a `phylo_dep(1 + x1 + ... + xs | species)` fit with one or more
#'   slopes, call with `level = "phy"`: the result is the single full
#'   unstructured `(1+s)T x (1+s)T` covariance over the trait-stacked
#'   (intercept, slope_1, ..., slope_s) random-effect columns -- a list with
#'   `Sigma` and `R` carrying INTERLEAVED dimnames (per trait:
#'   `intercept.<t>`, then `slope.<t>` for s == 1 or `slope.<x_j>.<t>` for
#'   s >= 2), `level = "phy_dep"`, `part = "dep"`, and a `note`. The `part` and
#'   `link_residual` arguments do not apply to this single unstructured
#'   block and are ignored. (The unit / unit_obs tiers return `NULL` for a
#'   dep-only fit, as it carries no between/within-unit covariance term.)
#'
#'   Current `phylo_indep(1 + x | species)` uses the same interleaved `2T`
#'   report channel with all cross-trait blocks fixed to zero. Its return has
#'   `level = "phy_indep_slope"` and `part = "indep"`; each trait retains its
#'   own intercept-slope block. This is distinct from the legacy shared `2 x 2`
#'   augmented `phylo_unique` channel.
#'
#'   For augmented spatial slopes, call with `level = "spatial"`.
#'   `spatial_unique(1 + x | coords)` retains the shared `2 x 2` field-scale
#'   channel and returns `level = "spde_base_slope"`. Current
#'   `spatial_indep(1 + x | coords)` returns the interleaved, cross-trait
#'   block-diagonal `2T x 2T` field covariance with
#'   `level = "spde_indep_slope"` and `part = "indep"`; `spatial_dep` returns
#'   the full unstructured block with `level = "spde_dep"` and `part = "dep"`.
#'   These SPDE matrices are on the fitted field-covariance scale; the returned
#'   note records the marginal-scale conversion.
#'
#'   Intercept-only `spatial_indep(0 + trait | coords)` at the default
#'   `rho = 1` fits independent per-trait SPDE fields without a cross-trait
#'   `Sigma` matrix; `extract_Sigma(level = "spatial")` refuses and names the
#'   fitted `spatial_indep()` term, pointing to `exp(-fit$report$log_tau_spde)`
#'   for the per-trait field scales (`log_tau_spde` is the log of a
#'   precision-type parameter, so larger values mean a smaller field) and
#'   `fit$report$kappa` for the inverse range (practical range is
#'   `sqrt(8) / kappa`). The marginal field SD is approximately
#'   `exp(-log_tau_spde) / (sqrt(4 * pi) * kappa)`. With a spatial source
#'   strength (fixed `rho < 1` or estimated `rho = NULL`), which needs a
#'   location column after the bar, as in
#'   `spatial_indep(0 + trait | location, rho = 0.5)`, `level = "spatial"`
#'   does return a diagonal `Sigma`, with `source_strength`.
#'
#'   For an ordinary individual-level random-regression fit with
#'   `latent(1 + x | unit, d = K)`, `indep(1 + x | unit)`, or their long-form
#'   equivalents, call with `level = "unit_slope"`: the result is the augmented
#'   `2T x 2T` covariance over trait-specific intercept and slope coefficients,
#'   with row names `intercept.<trait>` and `slope.<x>.<trait>`. As for
#'   `level = "unit"`, `part = "shared"` returns `Lambda_aug Lambda_aug^T`,
#'   `part = "unique"` returns the augmented diagonal, and `part = "total"`
#'   returns their sum.
#' @references
#' Nakagawa, S. & Schielzeth, H. (2010). Repeatability for Gaussian and
#'   non-Gaussian data: a practical guide for biologists. *Biological
#'   Reviews* 85, 935-956. \doi{10.1111/j.1469-185X.2010.00141.x}
#'
#' Nakagawa, S., Johnson, P. C. D., & Schielzeth, H. (2017). The coefficient
#'   of determination \eqn{R^2} and intra-class correlation coefficient from
#'   generalized linear mixed-effects models revisited and expanded.
#'   *Journal of the Royal Society Interface* 14(134), 20170213.
#'   \doi{10.1098/rsif.2017.0213}
#'
#' McFadden, D. (1974). Conditional logit analysis of qualitative choice
#'   behavior. In P. Zarembka (Ed.), *Frontiers in Econometrics* (pp. 105-142).
#'   Academic Press, New York. (Random-utility origin of the multinomial-logit
#'   \eqn{(\pi^2/6)(\mathbf{I}+\mathbf{J})} contrast residual.)
#' @seealso [extract_communality()] for the per-trait shared / unique
#'   variance share at one tier; [extract_proportions()] for the
#'   canonical per-trait variance decomposition across tiers;
#'   [extract_Omega()] for the multi-tier sum.
#'
#' @export
#' @examples
#' set.seed(1)
#' ## Five traits measured three times on each of 60 units. Between units,
#' ## the traits share two latent axes (Lambda) plus a trait-specific
#' ## unique variance (psi = 0.2 for every trait). Each measurement also
#' ## carries independent noise (variance 0.3).
#' Lambda <- matrix(c(0.9, 0.7, 0.5, -0.3, 0.2,
#'                    0.0, 0.4, -0.5, 0.6, 0.8), nrow = 5, ncol = 2)
#' sim <- simulate_unit_trait(
#'   n_units = 60, n_obs_per_unit = 3, n_traits = 5,
#'   Lambda_B = Lambda, psi_B = rep(0.2, 5), sigma2_eps = 0.3
#' )
#' ## latent(unique = TRUE) fits Sigma = Lambda Lambda^T + diag(psi)
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + latent(0 + trait | unit, d = 2, unique = TRUE),
#'   data  = sim$data,
#'   trait = "trait",
#'   unit  = "unit"
#' )
#' ## Total between-unit covariance, Lambda Lambda^T + diag(psi). The
#' ## measurement noise is not part of it.
#' tot <- extract_Sigma(fit, level = "unit", part = "total")
#' tot$Sigma
#' ## The same matrix as correlations
#' tot$R
#' ## Shared part, Lambda Lambda^T, carried by the two latent axes
#' shared <- extract_Sigma(fit, level = "unit", part = "shared")
#' shared$Sigma
#' ## Unique part: one variance per trait (the diagonal of Psi)
#' psi <- extract_Sigma(fit, level = "unit", part = "unique")$s
#' psi
#' ## The total is the sum of the two parts. How the total splits into
#' ## shared and unique parts is less certain than the total itself, so
#' ## base interpretation on the total.
#' all.equal(tot$Sigma, shared$Sigma + diag(psi))
extract_Sigma <- function(
  fit,
  level = c(
    "unit",
    "unit_slope",
    "unit_obs",
    "phy",
    "phy_slope",
    "column_coef",
    "column_slope",
    "spatial",
    "spde_slope",
    "cluster",
    "cluster2",
    ## legacy aliases (deprecated soft):
    "B",
    "B_slope",
    "W",
    "spde"
  ),
  part = c("total", "shared", "unique", "psi"),
  link_residual = c("auto", "none"),
  .skip_warn = FALSE
) {
  if (inherits(fit, "gllvmTMB_julia")) {
    if (length(level) > 1L) {
      level <- match.arg(level)
    }
    part <- match.arg(part)
    link_residual <- match.arg(link_residual)
    return(.gllvm_julia_extract_sigma(
      fit = fit,
      level = level,
      part = part,
      link_residual = link_residual,
      .skip_warn = .skip_warn
    ))
  }
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  ## Fixed-effect fence (Design 83 / FAM-20): fail loud on an unordered
  ## categorical fit with no admitted latent tier rather than returning a
  ## silent NULL. Such a fit carries no latent covariance Sigma; the later
  ## FAM-20A/FAM-20B routes below are the only current exceptions.
  ## Tier-2a (Design 84): a multinomial() fit WITH a phylo_latent term carries a
  ## genuine among-category covariance -- Sigma_phy = Lambda_phy Lambda_phy^T over
  ## the K-1 category-contrast pseudo-traits -- surfaced at level = "phy". Only a
  ## FIXED-EFFECTS-ONLY multinomial fit (no phylo factor) has no latent Sigma; keep
  ## the clear refusal for that case. Interpretation caveats (2026-07-17 after-task):
  ## the returned V is on the K-1 baseline-CONTRAST scale, so a diagonal V is NOT
  ## independence -- the null contrast covariance is (I+J)-structured (Hadfield
  ## MCMCglmm notes; the softmax link residual shares that shape at scale pi^2/6);
  ## and one-per-species recovery is high-variance (needs replication or large N).
  ## See the phylo-multinomial fence in fit-multi.R.
  ## A multinomial trait carries a latent-scale Sigma iff it has SOME latent
  ## tier: phylo_latent (Tier-2a, level = "phy") OR a shared ordinary latent
  ## ordination (Tier-2b item 2a-ii, level = "unit") that couples the K-1
  ## pseudo-traits with other-family traits, OR (Design 123 Slice 4,
  ## 2026-08-16) the non-phylogenetic cluster/cluster2 diagonal tier
  ## (`indep(0 + trait | g)` via `cluster =`/`cluster2 =`, level =
  ## "cluster"/"cluster2") -- a diagonal-only Sigma (no Lambda component,
  ## same shape as the generic cluster-tier branch below for every other
  ## family), but still a DEFINED one. Only a FIXED-EFFECTS-ONLY
  ## multinomial has no latent Sigma; keep the clear refusal for that case.
  ## (Design 123 Slice 3, 2026-08-16): `use$spde` is the master flag for ANY
  ## intercept-only spatial term (spatial_latent()/spatial_indep()/
  ## spatial_dep() all set it -- see R/fit-multi.R). Before this fix, a
  ## multinomial fit with ONLY a spatial term (no phylo/unit/cluster tier)
  ## incorrectly tripped the fixed-effects-only refusal below for EVERY
  ## level, not just an unsupported one -- the gate was blind to the newly
  ## admitted spatial mode axis.
  .mn_has_latent <- isTRUE(fit$use$phylo_rr) || isTRUE(fit$use$rr_B) ||
    isTRUE(fit$use$lv_B) || isTRUE(fit$use$diag_species) ||
    isTRUE(fit$use$diag_cluster2) || isTRUE(fit$use$spde)
  if (!is.null(fit$tmb_data$family_id_vec) &&
      any(fit$tmb_data$family_id_vec == 16L) &&
      !.mn_has_latent) {
    cli::cli_abort(c(
      "A latent-scale {.code Sigma} is not defined for a fixed-effects-only {.fn multinomial} trait.",
      "i" = "Add a {.code phylo_latent(species, d = K)} term (among-category phylogenetic surface, {.code level = \"phy\"}) or a shared {.code latent(0 + trait | unit, d = k)} term (cross-family correlations, {.code level = \"unit\"}).",
      ">" = "Otherwise read fixed-effect coefficients via {.fn summary} / {.fn tidy}."
    ), class = "gllvmTMB_multinomial_sigma_undefined")
  }
  ## Boundary translation (Design 02 Stage 2): canonical (unit /
  ## unit_obs / spatial / Omega) or legacy (B / W / spde / total) ->
  ## legacy / internal slot name; soft-deprecate legacy.
  ## `.skip_warn = TRUE` is set by internal callers that have already
  ## performed boundary normalisation (e.g. extract_communality).
  if (length(level) > 1L) {
    level <- match.arg(level)
  }
  kernel_level <- .kernel_level_alias(fit, level)
  if (!is.null(kernel_level)) {
    level <- kernel_level$internal_level
  } else {
    level <- .normalise_level(
      level,
      arg_name = "level",
      .skip_warn = .skip_warn
    )
  }
  part <- match.arg(part)
  ## `part = "psi"` is an alias for `part = "unique"`: it names the per-trait
  ## residual Psi diagonal regardless of how Psi was specified (now folded
  ## into `latent()` by default). Normalise to the canonical internal value
  ## so all downstream `part == "unique"` logic is unchanged.
  if (identical(part, "psi")) part <- "unique"
  link_residual <- match.arg(link_residual)

  trait_names <- levels(fit$data[[fit$trait_col]])
  T <- length(trait_names)

  ## ---- Ordinary B-tier augmented reaction-norm block -------------------
  ## latent(1 + x | unit, d = K) supplies Lambda_aug Lambda_aug^T over the
  ## 2T augmented coefficient vector; the default latent() Psi fold supplies
  ## the paired diagonal Psi_B,aug. Rows are interleaved by trait:
  ## (intercept.t1, slope.x.t1, intercept.t2, slope.x.t2, ...).
  if (identical(level, "B_slope")) {
    has_shared <- isTRUE(fit$use$rr_B_slope)
    has_unique <- isTRUE(fit$use$diag_B_slope)
    if (!has_shared && !has_unique) {
      cli::cli_abort(c(
        "Fit has no augmented ordinary random-regression term -- nothing to extract at level {.val unit_slope}.",
        "i" = "Use {.code level = \"unit\"} for an intercept-only {.fn latent} / {.fn indep} fit."
      ))
    }
    if (identical(part, "shared") && !has_shared) {
      cli::cli_abort(c(
        "Fit has no augmented ordinary {.fn latent} random-regression term for {.code part = \"shared\"}.",
        ">" = "Use {.code latent(1 + x | unit, d = K)} to estimate {.code Lambda_aug Lambda_aug^T}, or request {.code part = \"unique\"} for an augmented diagonal-only fit."
      ))
    }
    if (identical(part, "unique") && !has_unique) {
      cli::cli_abort(c(
        "Fit has no augmented ordinary diagonal Psi term for {.code part = \"unique\"}.",
        ">" = "Use the default {.code latent(1 + x | unit, d = K)} fit to estimate {.code Psi_B,aug}; only use {.code latent(..., unique = FALSE)} for the no-Psi subset."
      ))
    }
    slope_col <- fit$use$rr_B_slope_col %||%
      fit$use$diag_B_slope_col %||%
      "x"
    aug_names <- as.vector(rbind(
      paste0("intercept.", trait_names),
      paste0("slope.", slope_col, ".", trait_names)
    ))
    n_aug <- length(aug_names)
    Sigma_shared <- matrix(
      0.0,
      n_aug,
      n_aug,
      dimnames = list(aug_names, aug_names)
    )
    if (has_shared) {
      Sigma_shared <- fit$report$Sigma_B_slope
      if (is.null(Sigma_shared)) {
        cli::cli_abort(
          "Augmented ordinary latent random-regression fit has no reported {.code Sigma_B_slope}."
        )
      }
      Sigma_shared <- as.matrix(Sigma_shared)
      rownames(Sigma_shared) <- colnames(Sigma_shared) <- aug_names
    }
    S_unique <- rep(0.0, n_aug)
    names(S_unique) <- aug_names
    if (has_unique) {
      sd_unique <- fit$report$sd_B_slope
      if (is.null(sd_unique)) {
        cli::cli_abort(
          "Augmented ordinary diagonal-compatibility random-regression fit has no reported {.code sd_B_slope}."
        )
      }
      S_unique <- as.numeric(sd_unique)^2
      names(S_unique) <- aug_names
    }
    notes <- c(
      paste0(
        "unit_slope extracts the augmented 2T x 2T reaction-norm covariance ",
        "over trait-specific intercept and slope coefficients."
      )
    )
    if (has_shared && !has_unique && identical(part, "total")) {
      notes <- c(
        notes,
        "No augmented diagonal Psi term is present, so total equals the shared low-rank component."
      )
    }
    if (has_unique && !has_shared && identical(part, "total")) {
      notes <- c(
        notes,
        "No augmented latent() term is present, so total equals the unique diagonal component."
      )
    }
    if (identical(part, "unique")) {
      return(list(
        s = S_unique,
        level = "unit_slope",
        part = part,
        note = notes
      ))
    }
    Sigma <- if (identical(part, "shared")) {
      Sigma_shared
    } else {
      Sigma_shared + diag(S_unique, nrow = n_aug)
    }
    R <- .safe_cov2cor(Sigma, aug_names)
    return(list(
      Sigma = Sigma,
      R = R,
      level = "unit_slope",
      part = part,
      note = notes
    ))
  }

  ## ---- public response-column coefficient basis -------------------------
  if (isTRUE(fit$use$response_column_coef) && identical(level, "column_coef")) {
    source_type <- fit$use$response_column_coef_source %||%
      fit$use$phylo_column_slope_source %||% "iid"
    Sigma <- if (identical(source_type, "spatial")) {
      fit$report$Sigma_field
    } else {
      fit$report$Sigma_b_dep
    }
    if (is.null(Sigma)) {
      cli::cli_abort("Coefficient fit has no reported predictor covariance matrix.")
    }
    Sigma <- as.matrix(Sigma)
    basis <- fit$use$response_column_coef_basis
    if (is.null(basis) || length(basis) != nrow(Sigma)) {
      cli::cli_abort("Coefficient fit is missing its ordered basis metadata.")
    }
    rownames(Sigma) <- colnames(Sigma) <- basis
    rho_status <- fit$use$response_column_coef_rho_status %||%
      if (identical(source_type, "iid")) "not_applicable" else "fixed"
    rho <- if (identical(rho_status, "estimated")) {
      as.numeric(fit$report$column_coef_rho)
    } else if (identical(rho_status, "fixed")) {
      as.numeric(fit$use$response_column_coef_rho)
    } else NULL
    K_rho <- NULL
    if (source_type %in% c("phylo", "animal", "kernel")) {
      if (identical(rho_status, "estimated")) {
        U <- fit$tmb_data$column_coef_source_U
        lambda <- fit$tmb_data$column_coef_source_lambda
        d <- 1 / fit$tmb_data$column_coef_source_inv_d
        s <- (1 - rho) + rho * lambda
        K_rho <- diag(d) %*% U %*% diag(s) %*% t(U) %*% diag(d)
      } else {
        K_full <- solve(as.matrix(fit$tmb_data$Ainv_phy_slope))
        labels <- fit$use$phylo_column_slope_labels %||%
          levels(fit$data[[fit$trait_col]])
        trait_value <- as.character(fit$data[[fit$trait_col]])
        row_for_label <- match(labels, trait_value)
        source_index <- fit$tmb_data$phylo_slope_aug_id[row_for_label] + 1L
        K_rho <- K_full[source_index, source_index, drop = FALSE]
      }
      labels <- fit$use$phylo_column_slope_labels %||%
        levels(fit$data[[fit$trait_col]])
      dimnames(K_rho) <- list(labels, labels)
    } else if (identical(source_type, "spatial")) {
      K_rho <- fit$report$spatial_column_K
      labels <- fit$use$phylo_column_slope_labels %||%
        levels(fit$data[[fit$trait_col]])
      dimnames(K_rho) <- list(labels, labels)
    }
    source <- list(
      type = source_type,
      grouping = fit$trait_col,
      labels = fit$use$phylo_column_slope_labels %||%
        levels(fit$data[[fit$trait_col]])
    )
    if (identical(source_type, "kernel")) {
      source$name <- fit$use$phylo_column_slope_name %||% "kernel"
      source$scale <- "as_supplied"
    } else if (identical(source_type, "spatial")) {
      if (is.null(fit$mesh$row_labels) || is.null(fit$mesh$loc_xy)) {
        cli::cli_abort("Spatial coefficient fit is missing labelled mesh metadata.")
      }
      coordinate_order <- match(source$labels, fit$mesh$row_labels)
      coordinates <- fit$mesh$loc_xy[coordinate_order, , drop = FALSE]
      rownames(coordinates) <- source$labels
      colnames(coordinates) <- fit$mesh$xy_cols
      kappa <- as.numeric(fit$report$kappa_s %||% fit$report$kappa)
      source$coordinates <- coordinates
      source$coordinate_columns <- fit$mesh$xy_cols
      source$coordinate_units <- "as_supplied"
      source$kappa <- kappa
      source$practical_range <- sqrt(8) / kappa
      source$normalization <- "exact_projected_unit_diagonal"
      source$K_column <- fit$report$spatial_column_K
    }
    return(list(
      Sigma = Sigma,
      R = .safe_cov2cor(Sigma, basis),
      level = "column_coef",
      part = fit$use$phylo_column_slope_mode %||% "dep",
      basis = basis,
      source = source,
      rho = rho,
      rho_status = rho_status,
      K_rho = K_rho,
      note = "Response-column coefficient covariance; the response-column source supplies the other Kronecker factor."
    ))
  }
  if (isTRUE(fit$use$response_column_coef) &&
      identical(level, "column_slope")) {
    cli::cli_abort(c(
      "This fit contains a response-column coefficient basis, not a slope-only basis.",
      "i" = "Use {.code extract_Sigma(fit, level = \"column_coef\")} to retain intercept and slope labels."
    ))
  }
  if (!isTRUE(fit$use$response_column_coef) &&
      identical(level, "column_coef")) {
    cli::cli_abort(
      "The fitted model has no {.fn column_coef}, {.fn phylo_coef}, {.fn animal_coef}, {.fn kernel_coef}, or {.fn spatial_coef} term."
    )
  }

  ## ---- slope-only response-column coefficient basis --------------------
  if (isTRUE(fit$use$phylo_column_slope) &&
      !isTRUE(fit$use$response_column_coef) &&
      identical(level, "column_slope")) {
    source_type <- fit$use$phylo_column_slope_source %||% "phylo"
    Sigma <- if (identical(source_type, "spatial")) {
      fit$report$Sigma_field
    } else {
      fit$report$Sigma_b_dep
    }
    if (is.null(Sigma)) {
      cli::cli_abort(
        "Column-slope fit has no reported predictor covariance matrix."
      )
    }
    Sigma <- as.matrix(Sigma)
    slope_cols <- fit$use$phylo_dep_slope_cols
    if (is.null(slope_cols) || length(slope_cols) != nrow(Sigma)) {
      slope_cols <- paste0("slope", seq_len(nrow(Sigma)))
    }
    rownames(Sigma) <- colnames(Sigma) <- slope_cols
    column_labels <- fit$use$phylo_column_slope_labels
    if (is.null(column_labels) || !length(column_labels)) {
      column_labels <- levels(fit$data[[fit$trait_col]])
    }
    source <- list(
      type = source_type,
      grouping = fit$trait_col,
      labels = column_labels
    )
    if (identical(source_type, "kernel")) {
      source$name <- fit$use$phylo_column_slope_name %||% "kernel"
      source$scale <- "as_supplied"
    } else if (identical(source_type, "spatial")) {
      if (is.null(fit$mesh$row_labels) || is.null(fit$mesh$loc_xy)) {
        cli::cli_abort("Spatial column-slope fit is missing labelled mesh metadata.")
      }
      coordinate_order <- match(column_labels, fit$mesh$row_labels)
      coordinates <- fit$mesh$loc_xy[coordinate_order, , drop = FALSE]
      rownames(coordinates) <- column_labels
      colnames(coordinates) <- fit$mesh$xy_cols
      kappa <- as.numeric(fit$report$kappa_s %||% fit$report$kappa)
      source$coordinates <- coordinates
      source$coordinate_columns <- fit$mesh$xy_cols
      source$coordinate_units <- "as_supplied"
      source$kappa <- kappa
      source$practical_range <- sqrt(8) / kappa
      source$normalization <- "exact_projected_unit_diagonal"
      source$K_column <- fit$report$spatial_column_K
    }
    requested_mode <- fit$use$phylo_column_slope_mode %||% "indep"
    ## In one dimension full and diagonal are the same covariance model.  Use
    ## one canonical extractor label so `x | trait` and `x || trait` return
    ## byte-identical public objects as well as identical objectives.
    mode <- if (nrow(Sigma) == 1L) "dep" else requested_mode
    return(list(
      Sigma = Sigma,
      R = .safe_cov2cor(Sigma, slope_cols),
      level = "column_slope",
      part = mode,
      source = source,
      predictors = slope_cols,
      column_labels = column_labels,
      note = paste0(
        "Slope-only response-column coefficients from the ", source_type,
        " source with a ", if (identical(mode, "dep")) "full" else "diagonal",
        " predictor covariance. The response-column source covariance supplies ",
        "the other Kronecker factor; this is not a trait-level Sigma."
      )
    ))
  }

  ## ---- phylo dep/indep augmented-slope block ---------------------------
  ## phylo_dep(1 + x1 + ... + xs | species) fits a single FULL UNSTRUCTURED
  ## (1+s)T x (1+s)T covariance Sigma_b. Current Design 79/80
  ## phylo_indep() uses the same report channel with cross-trait Cholesky
  ## entries pinned, producing T independent within-trait blocks. Both use the
  ## trait-stacked
  ## (intercept, slope_1, ..., slope_s) random-effect columns (s >= 1). It is
  ## a PHYLOGENETIC random effect, so it is surfaced under `level = "phy"` (the
  ## phylogenetic tier). It is one unstructured block, not a shared/unique
  ## latent decomposition, so the `part` / `link_residual` arguments do not
  ## apply: we return the reported Sigma_b_dep directly with INTERLEAVED
  ## dimnames matching the engine column ordering (per trait:
  ## intercept.t, slope*.t, ...).
  ##
  ## The branch is keyed on `level == "phy"` (NOT fired for the unit /
  ## unit_obs tiers) so the backward-compat extract_Sigma_B() /
  ## extract_Sigma_W() wrappers -- and the print()/summary() path that
  ## calls them -- correctly see NO between/within-unit term for a
  ## dep-only fit (they return NULL) rather than this phylogenetic block.
  has_species_phy_sigma <- isTRUE(fit$use$phylo_rr) ||
    isTRUE(fit$use$phylo_diag)
  if (isTRUE(fit$use$phylo_column_slope) && identical(level, "phy") &&
      !has_species_phy_sigma) {
    cli::cli_abort(c(
      "This fit has a slope-only response-column covariance, not a phylogenetic trait-level {.code Sigma}.",
      "i" = "Use {.code extract_Sigma(fit, level = \"column_slope\")} for the covariance among predictor slopes.",
      "i" = "Its {.code column_labels} and {.code source} fields identify the response-column source axis."
    ))
  }

  if (isTRUE(fit$use$spatial_column_slope) && identical(level, "spde")) {
    cli::cli_abort(c(
      "This fit has a spatial response-column slope covariance, not an observation-space spatial covariance.",
      "i" = "Use {.code extract_Sigma(fit, level = \"column_slope\")} for the covariance among predictor slopes."
    ))
  }
  if (isTRUE(fit$use$phylo_dep_slope) && !isTRUE(fit$use$phylo_column_slope) &&
      identical(level, "phy")) {
    is_indep_slope <- isTRUE(fit$use$phylo_indep_slope)
    Sigma <- fit$report$Sigma_b_dep
    if (is.null(Sigma)) {
      cli::cli_abort(
        "Augmented phylogenetic dep/indep slope fit has no reported {.code Sigma_b_dep}."
      )
    }
    Sigma <- as.matrix(Sigma)
    ## RE-03 multi-slope: Sigma_b_dep is (1+s)T x (1+s)T with INTERLEAVED
    ## per-trait runs [intercept, slope_1, ..., slope_s]. Recover s from the
    ## dimension (== T*(1+s)), label the slope rows by the stored covariate
    ## names when present. For s == 1 the slope row keeps the bare `slope.<t>`
    ## name (back-compat with the Gaussian s == 1 extractor contract); for
    ## s >= 2 each slope is disambiguated as `slope.<x_j>.<t>`.
    s <- nrow(Sigma) / T - 1L
    slope_cols <- fit$use$phylo_dep_slope_cols
    slope_labels <- if (s == 1L) {
      "slope"
    } else if (!is.null(slope_cols) && length(slope_cols) == s) {
      paste0("slope.", slope_cols)
    } else {
      paste0("slope", seq_len(s))
    }
    row_block <- rbind(
      paste0("intercept.", trait_names),
      outer(slope_labels, trait_names, function(l, t) paste0(l, ".", t))
    )
    dep_names <- as.vector(row_block)
    rownames(Sigma) <- colnames(Sigma) <- dep_names
    R <- .safe_cov2cor(Sigma, dep_names)
    return(list(
      Sigma = Sigma,
      R = R,
      level = if (is_indep_slope) "phy_indep_slope" else "phy_dep",
      part = if (is_indep_slope) "indep" else "dep",
      note = paste0(
        "phylo_", if (is_indep_slope) "indep" else "dep",
        "(1 + x1 + ... + xs | species): the trait-stacked ",
        "(intercept, slope_1, ..., slope_s) covariance, (1+s)T x (1+s)T, ",
        "interleaved per trait. Structural zeros in the returned matrix reflect ",
        "the fitted mode: `dep |` is full unstructured; `indep` is ",
        "block-diagonal across traits (per-trait blocks, no cross-trait ",
        "covariance); `||` (uncorrelated) additionally sets the ",
        "intercept-slope covariance to zero, so `dep ||` is ",
        "Sigma_intercept (+) Sigma_slope. Read the matrix itself for the exact ",
        "pattern. The returned level distinguishes current block-diagonal ",
        "phylo_indep_slope from full-unstructured phy_dep. The part / ",
        "link_residual arguments do not apply to this block."
      )
    ))
  }

  ## ---- phylo_unique augmented-slope 2x2 block (#373) --------------------
  ## phylo_unique(1 + x | species) fits a single 2x2 (intercept, slope)
  ## covariance over the augmented random-effect columns via the closed-form
  ## scalar parameters log_sd_b (-> report$sd_b, length 2) and atanh_cor_b
  ## (-> report$cor_b, length 1). This is the phylogenetic analogue of the
  ## legacy/shared spatial_unique base-slope 2x2 block below, with A_phy as the
  ## column-covariance kernel. It is a PHYLOGENETIC random effect, so it is
  ## surfaced under `level = "phy"`, mirroring the phylo_dep block above; the
  ## 2x2 is NOT trait-stacked (no interleaving) because the closed-form path
  ## shares ONE 2x2 across all traits. Single unstructured block: the
  ## `part` / `link_residual` arguments do not apply.
  ##
  ## Discriminator: the closed-form augmented path is the ONLY one that
  ## REPORTs the scalar `cor_b` (the current dep/indep 2T engine REPORTs the matrix
  ## `cor_b_mat` + `Sigma_b_dep` instead; the n_lhs_cols == 1 intercept-only
  ## augmented path REPORTs no `cor_b`). Guarded by `!phylo_dep_slope` so the
  ## dep case is handled by its own block above. Honest scope (#373): this
  ## surfaces the FREE-correlation `unique` 2x2. Current Design 79/80
  ## phylo_indep fits are handled by the block-diagonal Sigma_b_dep branch
  ## above and cannot enter this route.
  if (
    identical(level, "phy") &&
      !isTRUE(fit$use$phylo_dep_slope) &&
      !is.null(fit$report$cor_b)
  ) {
    sd_b <- as.numeric(fit$report$sd_b)
    rho_v <- as.numeric(fit$report$cor_b)
    if (length(sd_b) != 2L) {
      cli::cli_abort(paste0(
        "The augmented correlated phylo slope fit has no reported {.code sd_b} ",
        "of length 2 (the 1 + x | species correlated intercept+slope path)."
      ))
    }
    rho <- if (length(rho_v) >= 1L) rho_v[1L] else 0
    Sigma <- matrix(
      c(
        sd_b[1L]^2,
        rho * sd_b[1L] * sd_b[2L],
        rho * sd_b[1L] * sd_b[2L],
        sd_b[2L]^2
      ),
      nrow = 2L,
      ncol = 2L
    )
    slope_names <- c("intercept", "slope")
    rownames(Sigma) <- colnames(Sigma) <- slope_names
    R <- .safe_cov2cor(Sigma, slope_names)
    rownames(R) <- colnames(R) <- slope_names
    return(list(
      Sigma = Sigma,
      R = R,
      level = "phy_unique_slope",
      part = "slope",
      note = paste0(
        "Augmented phylo slope (1 + x | species): 2x2 (intercept, slope) ",
        "covariance shared across traits, assembled from the closed-form ",
        "report$sd_b (D = diag(sd_b)) and report$cor_b ",
        "(R = [[1, cor_b], [cor_b, 1]]) as Sigma = D R D. The ",
        "part / link_residual arguments do not apply to this single ",
        "unstructured block."
      )
    ))
  }

  ## ---- spatial_unique base slope block (Design 60 sec.3.4) ---------------
  ## spatial_unique(1 + x | coords) activates
  ## the base SPDE slope engine (use_spde_slope) with n_lhs_cols_spde == 2.
  ## Unlike the dep block below (full unstructured 2T x 2T over traits), the
  ## base path fits a single 2x2 cross-field covariance Sigma_field over the
  ## (intercept, slope) fields, reported via the closed-form sd_spde_b
  ## (length 2) and cor_spde_b (length 1; the old compatibility indep marker
  ## pins this scalar to zero, but current Design 79/80 spatial_indep uses the
  ## separate 2T block-diagonal branch below).
  ## kappa_s is the shared SPDE range parameter. Surfaced under
  ## `level = "spatial"` (internal "spde"), the spatial analogue of phylo_dep
  ## but a 2x2 block (no trait stacking). Single unstructured block: `part` /
  ## `link_residual` do not apply.
  ##
  ## Guarded by `!isTRUE(fit$use$spde_dep_slope)`: the current dep/indep 2T
  ## engine nests under use_spde_slope, so this guard hands both current routes
  ## to the block below. Placed before that branch.
  ##
  ## Scale note: Sigma_field is on the SPDE parameterisation scale (tau
  ## absorbed; NOT a per-site marginal). To convert to the marginal field SD:
  ## sigma_marg = sd_spde_b / (sqrt(4*pi) * kappa_s).
  if (
    isTRUE(fit$use$spde_slope) &&
      !isTRUE(fit$use$spde_dep_slope) &&
      !isTRUE(fit$use$spde_latent_slope) &&
      identical(level, "spde")
  ) {
    sd_b <- as.numeric(fit$report$sd_spde_b)
    rho_v <- as.numeric(fit$report$cor_spde_b)
    kappa_s <- as.numeric(fit$report$kappa_s)
    if (length(sd_b) != 2L) {
      cli::cli_abort(paste0(
        "The augmented correlated spatial slope fit has no reported {.code sd_spde_b} ",
        "of length 2 (the 1 + x | coords correlated intercept+slope path)."
      ))
    }
    rho <- if (length(rho_v) >= 1L) rho_v[1L] else 0
    Sigma <- matrix(
      c(
        sd_b[1L]^2,
        rho * sd_b[1L] * sd_b[2L],
        rho * sd_b[1L] * sd_b[2L],
        sd_b[2L]^2
      ),
      nrow = 2L,
      ncol = 2L
    )
    field_names <- c("intercept", "slope")
    rownames(Sigma) <- colnames(Sigma) <- field_names
    R <- .safe_cov2cor(Sigma, field_names)
    rownames(R) <- colnames(R) <- field_names
    kappa_note <- if (length(kappa_s) >= 1L && is.finite(kappa_s[1L])) {
      sprintf(
        paste0(
          "kappa_s = %.4g; marginal field SD = sd_spde_b / ",
          "(sqrt(4*pi) * kappa_s): intercept %.4g, slope %.4g."
        ),
        kappa_s[1L],
        sd_b[1L] / (sqrt(4 * pi) * kappa_s[1L]),
        sd_b[2L] / (sqrt(4 * pi) * kappa_s[1L])
      )
    } else {
      "kappa_s not available; cannot compute marginal field SD."
    }
    return(list(
      Sigma = Sigma,
      R = R,
      kappa_s = if (length(kappa_s) >= 1L) kappa_s[1L] else NA_real_,
      level = "spde_base_slope",
      part = "slope",
      note = paste0(
        "Augmented spatial slope (1 + x | coords): 2x2 cross-field covariance ",
        "Sigma_field over the (intercept, slope) SPDE fields, on the SPDE ",
        "parameterisation scale (tau absorbed, NOT per-site marginal). ",
        kappa_note,
        " ",
        "The part / link_residual arguments do not apply to this single ",
        "unstructured block."
      )
    ))
  }

  ## ---- spatial dep/indep augmented-slope block -------------------------
  ## spatial_dep(1 + x | coords) fits a single FULL UNSTRUCTURED 2T x 2T field
  ## covariance Sigma_field. Current Design 79/80 spatial_indep() uses the
  ## same report channel with cross-trait Cholesky entries pinned, producing T
  ## independent within-trait field blocks. Both use trait-stacked
  ## (intercept, slope) spatial
  ## fields. It is a SPATIAL random effect, surfaced under `level = "spatial"`
  ## (internal "spde"), the spatial analogue of the phylo_dep block above with
  ## A_phy replaced by the SPDE field covariance. Single unstructured block:
  ## `part` / `link_residual` do not apply; returns the reported Sigma_field
  ## with INTERLEAVED dimnames. Plain list (no special print class, like phy_dep).
  if (isTRUE(fit$use$spde_dep_slope) && identical(level, "spde")) {
    is_indep_slope <- isTRUE(fit$use$spde_indep_slope)
    Sigma <- fit$report$Sigma_field
    if (is.null(Sigma)) {
      cli::cli_abort(
        "Augmented spatial dep/indep slope fit has no reported {.code Sigma_field}."
      )
    }
    Sigma <- as.matrix(Sigma)
    dep_names <- as.vector(rbind(
      paste0("intercept.", trait_names),
      paste0("slope.", trait_names)
    ))
    rownames(Sigma) <- colnames(Sigma) <- dep_names
    R <- .safe_cov2cor(Sigma, dep_names)
    return(list(
      Sigma = Sigma,
      R = R,
      level = if (is_indep_slope) "spde_indep_slope" else "spde_dep",
      part = if (is_indep_slope) "indep" else "dep",
      note = paste0(
        "spatial_", if (is_indep_slope) "indep" else "dep",
        "(1 + x | coords): ",
        if (is_indep_slope) {
          "block-diagonal 2T x 2T field covariance with one independent 2x2 block per trait over "
        } else {
          "full unstructured 2T x 2T field covariance over "
        },
        "trait-stacked (intercept, slope) SPDE fields ",
        "(interleaved). Sigma is on the SPDE field-covariance scale (the L L^T ",
        "Cholesky factor); per-field marginal variances divide by 4*pi*kappa^2. ",
        "The returned level distinguishes current block-diagonal ",
        "spde_indep_slope from full-unstructured spde_dep. The part / ",
        "link_residual arguments do not apply to this block."
      )
    ))
  }

  ## ---- Pull Lambda and S for the requested level -----------------------
  L <- NULL
  S <- NULL
  level_label <- if (!is.null(kernel_level)) {
    kernel_level$name
  } else {
    .canonical_level_name(level)
  }
  notes <- character(0)
  if (!is.null(kernel_level)) {
    notes <- c(
      notes,
      if (identical(kernel_level$internal_level, "kernel")) {
        sprintf(
          "Kernel tier '%s' uses the fixed dense multi-kernel engine path.",
          kernel_level$name
        )
      } else {
        sprintf(
          "Kernel tier '%s' is fitted with its dense kernel matrix.",
          kernel_level$name
        )
      }
    )
  }

  if (identical(level, "B")) {
    if (isTRUE(fit$use$rr_B)) {
      L <- fit$report$Lambda_B
    }
    if (isTRUE(fit$use$diag_B)) {
      S <- as.numeric(fit$report$sd_B)^2
    }
    if (is.null(L) && is.null(S)) return(NULL)
  } else if (identical(level, "W")) {
    if (isTRUE(fit$use$rr_W)) {
      L <- fit$report$Lambda_W
    }
    if (isTRUE(fit$use$diag_W)) {
      S <- as.numeric(fit$report$sd_W)^2
    }
    if (is.null(L) && is.null(S)) return(NULL)
  } else if (identical(level, "kernel")) {
    idx <- kernel_level$index
    if (is.null(idx) || length(idx) != 1L || is.na(idx)) {
      cli::cli_abort("Internal error: named kernel tier has no registry index.")
    }
    has_shared <- isTRUE(kernel_level$has_latent)
    has_unique <- isTRUE(kernel_level$has_psi)
    if (identical(part, "shared") && !has_shared) {
      cli::cli_abort(c(
        "Kernel tier {.val {kernel_level$name}} has no shared latent component.",
        ">" = "Refit with {.fn kernel_latent} for this tier before requesting {.code part = \"shared\"}."
      ))
    }
    if (identical(part, "unique") && !has_unique) {
      cli::cli_abort(c(
        "Kernel tier {.val {kernel_level$name}} has no {.field Psi} component.",
        "i" = "A named {.fn kernel_latent} tier carries {.field Psi} when {.code unique = TRUE} and the requested model is supported.",
        ">" = "Refit with {.code kernel_latent(..., unique = TRUE)} before requesting {.code part = \"unique\"}. Two named tiers additionally require Gaussian responses, a known observation SD, positive weights and separable observed kernel patterns."
      ))
    }
    if (has_shared) {
      Lambda_arr <- fit$report$Lambda_kernel
      if (is.null(Lambda_arr)) {
        cli::cli_abort(
          "Named multi-kernel fit has no reported {.code Lambda_kernel}."
        )
      }
      rank <- as.integer(kernel_level$rank)
      L <- matrix(
        Lambda_arr[, seq_len(rank), idx, drop = FALSE],
        nrow = T,
        ncol = rank
      )
    }
    if (has_unique) {
      sd_mat <- fit$report$sd_kernel_diag
      if (is.null(sd_mat)) {
        cli::cli_abort(
          "Named multi-kernel fit has no reported {.code sd_kernel_diag}."
        )
      }
      S <- as.numeric(sd_mat[, idx])^2
    }
  } else if (identical(level, "phy")) {
    has_phy_rr <- isTRUE(fit$use$phylo_rr)
    has_phy_diag <- isTRUE(fit$use$phylo_diag)
    has_rho_common <- !is.null(fit$source_strength) && isTRUE(fit$use$propto)
    if (!has_phy_rr && !has_phy_diag && !has_rho_common) {
      cli::cli_abort(
        "Fit has no {.code phylo_latent()} term -- nothing to extract at level {.val phy}."
      )
    }
    if (has_rho_common) L <- diag(sqrt(as.numeric(fit$report$lam_phy)),T)
    if (has_phy_rr) {
      L <- fit$report$Lambda_phy
    }
    ## Paired phylogenetic PGLLVM: when phylo_diag is fit (phylo_unique co-fit with
    ## phylo_latent), pull the per-trait phylogenetic SDs from the report
    ## and square them to get the diagonal psi_phy variances. When the
    ## legacy phylo_unique-alone path is used (rank-T diagonal Lambda),
    ## the unique variances are already encoded in Lambda_phy, so we
    ## leave S = NULL and only emit the legacy advisory.
    if (has_phy_diag) {
      S <- as.numeric(fit$report$sd_phy_diag)^2
    } else {
      S <- NULL
      if (
        !has_rho_common && !isTRUE(fit$use$phylo_unique) &&
          !isTRUE(fit$use$phylo_dep)
      ) {
        has_multinomial <- !is.null(fit$tmb_data$family_id_vec) &&
          any(fit$tmb_data$family_id_vec == 16L)
        latent_only_note <- if (has_multinomial) {
          paste(
            "Multinomial phylogenetic covariance is deliberately",
            "loadings-only (Lambda_phy Lambda_phy^T).",
            "Use `link_residual = \"auto\"` for the fixed softmax residual;",
            "a free phylogenetic Psi (`unique = TRUE`) is not admitted for this route."
          )
        } else if (!is.null(kernel_level)) {
          ## A single kernel_latent() tier is fitted on the phylo slot, but
          ## the advice must name the keyword the user wrote (#1580).
          paste0(
            "Kernel tier '", kernel_level$name, "' is currently latent-only ",
            "(Lambda Lambda^T). To add a diagonal Psi component, refit with ",
            "`kernel_latent(..., unique = TRUE)`."
          )
        } else {
          paste(
            "Phylogenetic tier is currently latent-only (Lambda_phy Lambda_phy^T).",
            "To add a diagonal Psi component, refit with",
            "`phylo_latent(species, d = K, unique = TRUE)`."
          )
        }
        notes <- c(
          notes,
          latent_only_note
        )
      }
    }
  } else if (identical(level, "phy_slope")) {
    ## Design 56 Sec. 9.5a: augmented phylo_latent(1 + x | sp, d = K) -- the
    ## block-diagonal reduced-rank random regression. Each LHS column has its
    ## OWN cross-trait covariance Sigma_k = Lambda_k Lambda_k^T; there is no
    ## intercept-slope correlation (the cross-column blocks are zero by the
    ## Sec. 5.3 latent semantics). Because there are TWO T x T matrices (one
    ## per LHS column), this level returns a structured list rather than the
    ## single-Sigma assembly the other levels use. Returned early.
    if (!isTRUE(fit$use$phylo_latent_slope)) {
      cli::cli_abort(c(
        "Fit has no augmented {.code phylo_latent(1 + x | species, d = K)} term -- nothing to extract at level {.val phy_slope}.",
        "i" = "Use {.code level = \"phy\"} for an intercept-only {.fn phylo_latent} fit."
      ))
    }
    Sigma_int <- fit$report$Sigma_phy_slope_intercept
    Sigma_slope <- fit$report$Sigma_phy_slope_slope
    Lam_arr <- fit$report$Lambda_phy_slope # T x K x n_lhs_cols
    rownames(Sigma_int) <- colnames(Sigma_int) <- trait_names
    rownames(Sigma_slope) <- colnames(Sigma_slope) <- trait_names
    return(structure(
      list(
        intercept = Sigma_int,
        slope = Sigma_slope,
        Lambda_intercept = Lam_arr[,, 1L, drop = TRUE],
        Lambda_slope = if (dim(Lam_arr)[3L] > 1L) {
          Lam_arr[,, 2L, drop = TRUE]
        } else {
          NULL
        },
        level = "phy_slope",
        part = part,
        header = "phylo_latent",
        notes = c(
          "phylo_latent random slope: block-diagonal across LHS columns.",
          "Sigma$intercept and Sigma$slope are the per-column cross-trait",
          "covariances (Lambda_k Lambda_k^T). No intercept-slope correlation",
          "is modelled."
        )
      ),
      class = "gllvmTMB_Sigma_phy_slope"
    ))
  } else if (identical(level, "spde_slope")) {
    ## Design 64 sec.3: augmented spatial_latent(1 + x | coords, d = K) -- the
    ## block-diagonal reduced-rank random regression on the SPDE field. Each LHS
    ## column has its OWN cross-trait covariance Sigma_k = Lambda_k Lambda_k^T;
    ## no intercept-slope correlation (cross-column blocks are zero, Design 64
    ## sec.3.1). Returns a per-column list (mirrors phy_slope). Returned early.
    if (!isTRUE(fit$use$spde_latent_slope)) {
      cli::cli_abort(c(
        "Fit has no augmented {.code spatial_latent(1 + x | coords, d = K)} term -- nothing to extract at level {.val spde_slope}.",
        "i" = "Use {.code level = \"spatial\"} for an intercept-only {.fn spatial_latent} fit."
      ))
    }
    Sigma_int <- fit$report$Sigma_spde_slope_intercept
    Sigma_slope <- fit$report$Sigma_spde_slope_slope
    Lam_arr <- fit$report$Lambda_spde_slope # T x K x n_lhs_cols
    rownames(Sigma_int) <- colnames(Sigma_int) <- trait_names
    rownames(Sigma_slope) <- colnames(Sigma_slope) <- trait_names
    return(structure(
      list(
        intercept = Sigma_int,
        slope = Sigma_slope,
        Lambda_intercept = Lam_arr[,, 1L, drop = TRUE],
        Lambda_slope = if (dim(Lam_arr)[3L] > 1L) {
          Lam_arr[,, 2L, drop = TRUE]
        } else {
          NULL
        },
        level = "spde_slope",
        part = part,
        header = "spatial_latent",
        notes = c(
          "spatial_latent random slope: block-diagonal across LHS columns.",
          "Sigma$intercept and Sigma$slope are the per-column cross-trait",
          "covariances (Lambda_k Lambda_k^T) on the SPDE field-covariance scale.",
          "No intercept-slope correlation is modelled."
        )
      ),
      class = "gllvmTMB_Sigma_phy_slope"
    ))
  } else if (identical(level, "spde")) {
    ## spatial_indep(), its `common = TRUE` form (also spatial_scalar()) and
    ## spatial_unique() are all per-trait fields with no loading matrix (#1934).
    spde_indep_intercept <- isTRUE(fit$use$spde) &&
      !isTRUE(fit$use$spatial_latent)
    rho_indep <- identical(fit$source_strength$source,"spatial") &&
      isTRUE(fit$tmb_data$spde_lv_k==0L)
    if (spde_indep_intercept && !rho_indep) {
      common <- isTRUE(fit$use$spatial_scalar)
      term <- if (common) {
        "{.code spatial_indep(common = TRUE)} (also written {.fn spatial_scalar})"
      } else if (isTRUE(fit$use$spatial_indep)) {
        "{.fn spatial_indep}"
      } else {
        "{.fn spatial_unique}"
      }
      cli::cli_abort(c(
        paste0("Fit has intercept-only ", term, " at {.code rho = 1} but not {.fn spatial_latent} -- nothing to extract at {.code level = \"spatial\"}."),
        "i" = paste0(
          "For this term, the per-trait field scale is {.code exp(-fit$report$log_tau_spde)} ",
          "(a larger {.code log_tau_spde} means a smaller field) and the inverse range is ",
          "{.code fit$report$kappa} (practical range is {.code sqrt(8) / fit$report$kappa}). ",
          "The marginal field SD is approximately ",
          "{.code exp(-fit$report$log_tau_spde) / (sqrt(4 * pi) * fit$report$kappa)}."
        ),
        if (common) {
          c("i" = "All traits share one field scale, so {.code fit$report$log_tau_spde} repeats one value for every trait.")
        },
        "i" = paste0(
          "For a {.code spatial_indep(1 + x | coords)} slope fit, ",
          "{.code extract_Sigma(fit, level = \"spatial\")} returns the slope covariance."
        )
      ))
    }
    if (!isTRUE(fit$use$spatial_latent) && !rho_indep) {
      cli::cli_abort(
        "Fit has no {.code spatial_latent()} term -- nothing to extract at level {.val spde}."
      )
    }
    L <- if (rho_indep) NULL else fit$report$Lambda_spde
    if (rho_indep) {
      pars <- fit$tmb_obj$env$parList(par=fit$tmb_obj$env$last.par.best)
      S <- exp(-2*pars$log_tau_spde)
      names(S) <- trait_names
      notes <- c(notes,"Spatial trait covariance is on the legacy SPDE parameter scale; multiply its diagonal by source_strength$source_diagonal for fitted location variances.")
    } else if (isTRUE(fit$use$spatial_latent_unique) &&
        !is.null(fit$report$sd_spde_unique)) {
      S <- as.numeric(fit$report$sd_spde_unique)^2
      names(S) <- trait_names
      notes <- c(
        notes,
        "spatial_latent tier includes a per-trait unique SPDE Psi companion; part = \"total\" uses Lambda_spde Lambda_spde^T + diag(Psi_spde)."
      )
    } else {
      S <- NULL
      notes <- c(
        notes,
        "spatial_latent tier has no unique component; part = \"total\" equals the shared low-rank Lambda_spde Lambda_spde^T."
      )
    }
  } else if (identical(level, "cluster")) {
    ## Cluster (third-slot) tier: extracts the diagonal of
    ## `unique(0 + trait | <cluster_col>)` (the engine-internal
    ## per-trait variance vector reported as `sd_q`). No latent (rr)
    ## component at this tier in the current engine, so L stays NULL.
    if (!isTRUE(fit$use$diag_species)) {
      cli::cli_abort(c(
        "Fit has no {.code indep(0 + trait | <cluster_col>)} term -- nothing to extract at level {.val cluster}.",
        "i" = "Add an {.code indep(0 + trait | {fit$cluster_col %||% 'species'})} term to the formula to use this tier."
      ))
    }
    L <- NULL
    S <- as.numeric(fit$report$sd_q)^2
    notes <- c(
      notes,
      "Cluster (third-slot) tier extracts the per-trait diagonal at the cluster level."
    )
  } else if (identical(level, "cluster2")) {
    ## cluster2 (second independent diagonal grouping) tier: extracts the
    ## diagonal of `unique(0 + trait | <cluster2_col>)` (the engine-
    ## internal per-trait variance vector reported as `sd_c2`). Diagonal-
    ## only at this tier (no latent / rr component), so L stays NULL.
    if (!isTRUE(fit$use$diag_cluster2)) {
      cli::cli_abort(c(
        "Fit has no {.code indep(0 + trait | <cluster2_col>)} term -- nothing to extract at level {.val cluster2}.",
        "i" = "Pass {.code cluster2 = \"<col>\"} to {.fn gllvmTMB} and add an {.code indep(0 + trait | {fit$cluster2_col %||% '<col>'})} term to use this tier."
      ))
    }
    L <- NULL
    S <- as.numeric(fit$report$sd_c2)^2
    notes <- c(
      notes,
      "cluster2 (second diagonal grouping) tier extracts the per-trait diagonal at the cluster2 level."
    )
  } else {
    cli::cli_abort(c(
      "Custom {.arg level = {.val {level}}} is not yet supported.",
      "i" = "The engine supports three {.code latent()/indep()} tiers ({.val B}, {.val W}, {.val cluster}) plus {.val cluster2}, {.val phy} and {.val spde} for keyword-driven covariance terms."
    ))
  }

  ## ---- Build LL^T (shared) and S (unique) on a T x T canvas -----------
  LLt <- if (!is.null(L)) L %*% t(L) else matrix(0, T, T)
  Sd <- if (!is.null(S)) S else rep(0, T)
  rownames(LLt) <- colnames(LLt) <- trait_names
  names(Sd) <- trait_names

  ## ---- The "Lambda-only" advisory for continuous families -------------
  ## `latent()` now folds in the per-trait residual Psi by default, so a
  ## Gaussian / lognormal / Gamma fit is latent-only ONLY when the user
  ## opted out with `latent(..., unique = FALSE)`. The advisory now points
  ## at that opt-out rather than the retired `+ unique(...)` term.
  if (level %in% c("B", "W")) {
    rr_used <- if (level == "B") isTRUE(fit$use$rr_B) else isTRUE(fit$use$rr_W)
    diag_used <- if (level == "B") {
      isTRUE(fit$use$diag_B)
    } else {
      isTRUE(fit$use$diag_W)
    }
    fids <- fit$tmb_data$family_id_vec
    has_continuous <- any(fids %in% c(0L, 3L, 4L)) # gaussian / lognormal / Gamma
    ## A full-rank loading block (d == n_traits) is already an unstructured
    ## covariance -- this is how `dep()` is carried -- so no Psi is missing.
    rank_deficient <- is.null(L) || ncol(as.matrix(L)) < T
    if (rr_used && !diag_used && has_continuous && rank_deficient &&
        part == "total") {
      notes <- c(
        notes,
        paste0(
          "Sigma_",
          level_label,
          " is latent-only (Lambda Lambda^T): this fit used `latent(..., unique = FALSE)`, ",
          "so trait-specific residual variance Psi is not modelled and correlations from ",
          "this matrix overstate cross-trait coupling. For the full decomposition ",
          "Sigma = Lambda Lambda^T + Psi, refit with `unique = TRUE`, the default ",
          "for `latent()`."
        )
      )
    }
  }

  ## ---- Per-trait link-residual handling ---------------------------------
  ## A length-T vector of implicit observation-level residual variances on
  ## the latent scale, one per trait, derived from each trait's family/link
  ## (see link_residual_per_trait()). Mixed-family fits get a per-trait
  ## diagonal additive correction; single-family fits behave as before.
  link_resid_per_trait <- rep(0, T)
  names(link_resid_per_trait) <- trait_names
  if (link_residual == "auto") {
    link_resid_per_trait <- link_residual_per_trait(fit)
    ## Only part = "total" adds this residual. part = "shared" / "unique"
    ## used to print the note anyway (#1580).
    if (identical(part, "total") && .has_link_residual(link_resid_per_trait)) {
      ## Map family_id back to a label for the report.
      fam_lookup <- function(fid) {
        switch(
          as.character(fid),
          "0" = "gaussian",
          "1" = "binomial",
          "2" = "poisson",
          "3" = "lognormal",
          "4" = "Gamma",
          "5" = "nbinom2",
          "6" = "tweedie",
          "7" = "Beta",
          "8" = "betabinomial",
          "9" = "student",
          "10" = "truncated_poisson",
          "11" = "truncated_nbinom2",
          "12" = "delta_lognormal",
          "13" = "delta_gamma",
          "14" = "ordinal_probit",
          "15" = "nbinom1",
          "16" = "multinomial",
          "20" = "ordinal_logit",
          sprintf("family_id %s", fid)
        )
      }
      fids_obs <- fit$tmb_data$family_id_vec
      tids_obs <- fit$tmb_data$trait_id + 1L
      labels <- vapply(
        seq_len(T),
        function(t) {
          rows_t <- which(tids_obs == t)
          if (length(rows_t) == 0L) {
            return("(no rows)")
          }
          ufid <- unique(fids_obs[rows_t])
          if (length(ufid) == 1L) {
            fam_lookup(ufid)
          } else {
            paste0(
              "mixed:",
              paste(vapply(ufid, fam_lookup, character(1)), collapse = "/")
            )
          }
        },
        character(1)
      )
      tbl <- paste0(
        "  - ",
        trait_names,
        " (",
        labels,
        "): ",
        formatC(link_resid_per_trait, digits = 3, format = "f"),
        collapse = "\n"
      )
      notes <- c(
        notes,
        paste0(
          "Added per-trait link-implicit residual variance to diag(Sigma):\n",
          tbl
        )
      )
    }
  }

  ## ---- Build the requested "part" --------------------------------------
  if (part == "shared") {
    ## Lambda Lambda^T only
    out <- list(
      Sigma = LLt,
      level = level_label,
      part = part,
      note = notes
    )
  } else if (part == "unique") {
    ## Diagonal of S as a named vector (cleaner than a matrix)
    out <- list(
      s = Sd,
      level = level_label,
      part = part,
      note = notes
    )
  } else {
    ## "total": LLt + diag(Psi) + (optional) per-trait link-implicit residual
    Sigma <- LLt + diag(Sd, nrow = T)
    if (.has_link_residual(link_resid_per_trait)) {
      diag(Sigma) <- diag(Sigma) + link_resid_per_trait
    }
    ## Multinomial off-diagonal coupling: the per-trait path above adds the
    ## pi^2/3 DIAGONAL for each contrast; a multinomial trait additionally
    ## carries pi^2/6 OFF-diagonal within its (K-1)-contrast block, so the full
    ## added residual is (pi^2/6)(I + J). Only under link_residual = "auto".
    if (link_residual == "auto") {
      mn_off <- .multinomial_link_residual_offdiag(
        trait_names, fit$tmb_data$multinom_K_per_trait,
        .multinomial_blocks(trait_names, fit$tmb_data)$block
      )
      if (any(mn_off != 0)) {
        Sigma <- Sigma + mn_off
        notes <- c(
          notes,
          paste0(
            "Added the multinomial softmax off-diagonal link residual ",
            "pi^2/6 ~= ", formatC(pi^2 / 6, digits = 3, format = "f"),
            " within each (K-1)-contrast block (with the pi^2/3 diagonal above, ",
            "the full block residual is (pi^2/6)(I + J); McFadden 1974)."
          )
        )
      }
    }
    R <- .safe_cov2cor(Sigma, trait_names)
    out <- list(
      Sigma = Sigma,
      R = R,
      level = level_label,
      part = part,
      note = notes
    )
  }

  if (!is.null(fit$source_strength) &&
      identical(level,if(identical(fit$source_strength$source,"spatial")) "spde" else "phy")) {
    out$source_strength <- .structured_rho_metadata(fit)
  }
  ## Surface notes via cli at most once
  for (msg in notes) {
    ## cli reflows newlines, so give it each list line as its own bullet
    lines <- strsplit(.gllvmTMB_cli_escape(msg), "\n", fixed = TRUE)[[1L]]
    items <- sub("^ *- ", "", lines[-1L])
    names(items) <- rep("*", length(items))
    cli::cli_inform(c(lines[1L], items))
  }

  out
}

#' Extract a cross-lineage Gamma block
#'
#' @description
#' `extract_Gamma()` slices the shared covariance matrix returned by
#' [extract_Sigma()] to give the row-lineage by column-lineage block
#' `Gamma_shape = Lambda_row Lambda_col^T`. In a fitted cross-lineage kernel
#' model, `level` is the named `kernel_*()` tier, `row_traits` are the host
#' traits, and `col_traits` are the partner traits. This
#' is a point-estimate extractor for the shared covariance block of a
#' fitted dense-kernel model, covered by the package's validation tests at the
#' fixed-rho scale: when the fitted kernel tier was built from [make_cross_kernel()],
#' `scale = "effect"` returns `Gamma_effect = rho * Gamma_shape` using the
#' fixed `rho` recorded on that kernel. Uncertainty for `Gamma` is not yet
#' reported by this helper; use bootstrap workflows when interval estimates
#' are required. Use [profile_cross_rho()] to compare a fixed `rho`
#' grid; in-engine estimation of this kernel `rho` and profile intervals remain
#' planned work. (This is a different quantity from the source-strength
#' `rho` that `kernel_latent(..., rho = NULL)` estimates.)
#'
#' @details
#' `rho` is part of the supplied `K` matrix, not a fitted parameter in the
#' current engine. To profile it, use [profile_cross_rho()] to rebuild
#' `K_star` over a small `rho` grid, refit the same formula, and compare
#' `logLik()` values. `scale = "effect"` is therefore a fixed-kernel
#' transformation, not an estimate of `rho`.
#' Treat `Gamma` from a single association matrix `W` as data-condition
#' sensitive: the package's recovery tests include a sparse-versus-dense `W`
#' check, and sparse or poorly replicated host-partner links should be reported as
#' weaker evidence rather than as a precise coevolution estimate.
#'
#' For fixed multi-kernel fits, `extract_Gamma()` also inspects the fitted
#' kernel-similarity diagnostics. If the requested component participates in a
#' high-overlap kernel pair, the returned block is still available, but a
#' warning reminds the caller that component-specific separation is weak
#' evidence.
#'
#' @param fit A fitted `gllvmTMB_multi` object.
#' @param level Character scalar naming the covariance tier. For
#'   `kernel_*()` fits this is the `name` argument supplied in the formula.
#' @param row_traits,col_traits Character vectors of trait names defining
#'   the rows and columns of the returned block.
#' @param scale Character scalar. `"shape"` (default) returns
#'   `Gamma_shape = Lambda_row Lambda_col^T`. `"effect"` returns
#'   `rho * Gamma_shape` for fixed cross-lineage kernels built by
#'   [make_cross_kernel()]. The current engine does not estimate `rho`.
#'
#' @return A numeric matrix with rows `row_traits` and columns `col_traits`.
#'
#' @examples
#' set.seed(1)
#' ## A small host-partner system: 12 host and 12 partner species. Each
#' ## lineage has its own similarity matrix. Here similarity decays with
#' ## distance along a species ordering, a stand-in for a phylogenetic
#' ## correlation matrix such as ape::vcv(tree, corr = TRUE).
#' host <- paste0("H", 1:12)
#' partner <- paste0("P", 1:12)
#' A_H <- 0.6^abs(outer(1:12, 1:12, "-"))
#' A_P <- A_H
#' dimnames(A_H) <- list(host, host)
#' dimnames(A_P) <- list(partner, partner)
#' ## W records which hosts interact with which partners: host i interacts
#' ## with partners i - 1, i and i + 1.
#' W <- 1 * (abs(outer(1:12, 1:12, "-")) <= 1)
#' dimnames(W) <- list(host, partner)
#' ## One kernel over all 24 species; the fixed rho sets how strongly
#' ## interacting hosts and partners are linked.
#' K <- make_cross_kernel(A_H, A_P, W, rho = 0.9)
#'
#' ## Simulate one latent axis shared by all four traits. Host traits are
#' ## measured on hosts only and partner traits on partners only: four
#' ## replicate measurements per species, each with noise (SD 0.3).
#' lambda <- c(h_size = 0.9, h_defence = 0.6, p_size = 0.8, p_attack = -0.5)
#' z <- drop(t(chol(K)) %*% rnorm(24))
#' names(z) <- rownames(K)
#' dat <- expand.grid(rep = 1:4, trait = names(lambda),
#'                    species = rownames(K), stringsAsFactors = FALSE)
#' dat <- dat[startsWith(dat$species, "H") == startsWith(dat$trait, "h_"), ]
#' dat$value <- lambda[dat$trait] * z[dat$species] +
#'   rnorm(nrow(dat), sd = 0.3)
#' dat$trait <- factor(dat$trait, levels = names(lambda))
#' dat$species <- factor(dat$species, levels = rownames(K))
#' ## Each record (one species, one replicate) is a sampling unit
#' dat$obs <- factor(paste(dat$species, dat$rep))
#'
#' ## One latent axis whose species scores are correlated as in K. The
#' ## term is named "cross"; the functions below refer to it by name.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + kernel_latent(species, K = K, d = 1, name = "cross"),
#'   data = dat, trait = "trait", unit = "obs", cluster = "species"
#' )
#' ## Gamma, the host-by-partner block of the fitted trait covariance: how
#' ## each host trait covaries with each partner trait. It is a point
#' ## estimate; this helper reports no uncertainty.
#' extract_Gamma(fit, level = "cross",
#'               row_traits = c("h_size", "h_defence"),
#'               col_traits = c("p_size", "p_attack"))
#' ## The simulated truth, for comparison
#' outer(lambda[1:2], lambda[3:4])
#' ## The same block multiplied by the kernel's fixed rho (0.9)
#' extract_Gamma(fit, level = "cross",
#'               row_traits = c("h_size", "h_defence"),
#'               col_traits = c("p_size", "p_attack"), scale = "effect")
#'
#' @export
extract_Gamma <- function(
  fit,
  level,
  row_traits,
  col_traits,
  scale = c("shape", "effect")
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  scale <- match.arg(scale)
  if (
    missing(level) ||
      !is.character(level) ||
      length(level) != 1L ||
      !nzchar(level) ||
      is.na(level)
  ) {
    cli::cli_abort(c(
      "{.arg level} must be one non-empty character string.",
      ">" = "Pass the name of one fitted covariance tier: the {.arg name} given to a {.fn kernel_*} term, {.code level = \"phy\"} for {.fn phylo_latent}, or {.code level = \"unit\"} for {.fn latent} on the {.arg unit} column."
    ))
  }
  row_traits <- .gamma_trait_arg(row_traits, "row_traits")
  col_traits <- .gamma_trait_arg(col_traits, "col_traits")

  shared <- suppressMessages(extract_Sigma(
    fit,
    level = level,
    part = "shared",
    link_residual = "none"
  ))
  Sigma <- shared$Sigma
  if (!is.matrix(Sigma)) {
    cli::cli_abort(c(
      "The requested level has no shared covariance matrix.",
      "i" = "Refit with a {.fn latent}, {.fn phylo_latent}, {.fn spatial_latent}, or {.fn kernel_latent} term before calling {.fn extract_Gamma}."
    ))
  }

  sigma_rows <- rownames(Sigma)
  sigma_cols <- colnames(Sigma)
  missing_rows <- setdiff(row_traits, sigma_rows)
  missing_cols <- setdiff(col_traits, sigma_cols)
  if (length(missing_rows) || length(missing_cols)) {
    bullets <- c("Trait block is not present in the shared covariance matrix.")
    if (length(missing_rows)) {
      bullets <- c(
        bullets,
        "x" = "{.arg row_traits} not found: {.val {missing_rows}}."
      )
    }
    if (length(missing_cols)) {
      bullets <- c(
        bullets,
        "x" = "{.arg col_traits} not found: {.val {missing_cols}}."
      )
    }
    bullets <- c(
      bullets,
      "i" = "Available traits are: {.val {sigma_rows}}."
    )
    cli::cli_abort(bullets)
  }

  .warn_high_overlap_gamma(fit, level)

  Gamma <- Sigma[row_traits, col_traits, drop = FALSE]
  if (identical(scale, "effect")) {
    rho <- .gamma_level_rho(fit, level)
    Gamma <- rho * Gamma
  }
  Gamma
}

#' Predict pair-specific cross-lineage covariance
#'
#' @description
#' `predict_cross_covariance()` combines a component-specific
#' `Gamma_shape` block from [extract_Gamma()] with entries of the fitted
#' dense kernel matrix. For a fixed cross-lineage kernel built with
#' [make_cross_kernel()], the off-diagonal `K` entries already include the
#' supplied fixed `rho`, so the pair-specific covariance is
#' `Gamma_shape * K[row_level, col_level]`. This helper therefore uses the
#' shape-scale `Gamma` and does not multiply by `extract_Gamma(scale =
#' "effect")`.
#'
#' Fixed dense `kernel_latent()` tiers, covered by the package's validation
#' tests, store their
#' aligned `K` matrices on the fit, and this helper returns point estimates for
#' named species/lineage pairs. It does not estimate `rho`, produce
#' intervals, calibrate null thresholds, or combine components into a universal
#' total `Gamma`.
#'
#' @param fit A fitted `gllvmTMB_multi` object.
#' @param level Character scalar naming the fitted `kernel_*()` tier.
#'   `level = "phy"` is accepted as an alias when exactly one fitted kernel
#'   tier uses the internal `"phy"` level, matching [extract_Gamma()].
#' @param row_levels,col_levels Character vectors naming row and column levels
#'   in the fitted kernel matrix. If both are omitted for a kernel built by
#'   [make_cross_kernel()], host and partner levels from the kernel metadata are
#'   used.
#' @param row_traits,col_traits Character vectors of trait names defining the
#'   rows and columns of the component-specific `Gamma_shape` block.
#'
#' @return A data frame with one row per level-pair and trait-pair. Columns
#'   include `component`, `row_level`, `col_level`, `row_trait`, `col_trait`,
#'   `kernel_value`, `gamma_shape`, `covariance`, `rho`, and
#'   `kernel_includes_rho`.
#'
#' @examples
#' set.seed(1)
#' ## A small host-partner system: 12 host and 12 partner species. Each
#' ## lineage has its own similarity matrix. Here similarity decays with
#' ## distance along a species ordering, a stand-in for a phylogenetic
#' ## correlation matrix such as ape::vcv(tree, corr = TRUE).
#' host <- paste0("H", 1:12)
#' partner <- paste0("P", 1:12)
#' A_H <- 0.6^abs(outer(1:12, 1:12, "-"))
#' A_P <- A_H
#' dimnames(A_H) <- list(host, host)
#' dimnames(A_P) <- list(partner, partner)
#' ## W records which hosts interact with which partners: host i interacts
#' ## with partners i - 1, i and i + 1.
#' W <- 1 * (abs(outer(1:12, 1:12, "-")) <= 1)
#' dimnames(W) <- list(host, partner)
#' ## One kernel over all 24 species; the fixed rho sets how strongly
#' ## interacting hosts and partners are linked.
#' K <- make_cross_kernel(A_H, A_P, W, rho = 0.9)
#'
#' ## Simulate one latent axis shared by all four traits. Host traits are
#' ## measured on hosts only and partner traits on partners only: four
#' ## replicate measurements per species, each with noise (SD 0.3).
#' lambda <- c(h_size = 0.9, h_defence = 0.6, p_size = 0.8, p_attack = -0.5)
#' z <- drop(t(chol(K)) %*% rnorm(24))
#' names(z) <- rownames(K)
#' dat <- expand.grid(rep = 1:4, trait = names(lambda),
#'                    species = rownames(K), stringsAsFactors = FALSE)
#' dat <- dat[startsWith(dat$species, "H") == startsWith(dat$trait, "h_"), ]
#' dat$value <- lambda[dat$trait] * z[dat$species] +
#'   rnorm(nrow(dat), sd = 0.3)
#' dat$trait <- factor(dat$trait, levels = names(lambda))
#' dat$species <- factor(dat$species, levels = rownames(K))
#' ## Each record (one species, one replicate) is a sampling unit
#' dat$obs <- factor(paste(dat$species, dat$rep))
#'
#' ## One latent axis whose species scores are correlated as in K. The
#' ## term is named "cross"; the functions below refer to it by name.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + kernel_latent(species, K = K, d = 1, name = "cross"),
#'   data = dat, trait = "trait", unit = "obs", cluster = "species"
#' )
#' ## Predicted covariance between host traits in hosts H1 and H2 and
#' ## partner traits in partners P1 and P12 (point estimates only). Each
#' ## covariance is the kernel entry for that host-partner pair times
#' ## the Gamma entry for that trait pair (kernel_value * gamma_shape).
#' ## Both hosts interact with P1 but not with the distant P12, so their
#' ## predicted covariances with P12 are close to zero.
#' predict_cross_covariance(
#'   fit,
#'   level = "cross",
#'   row_levels = c("H1", "H2"),
#'   col_levels = c("P1", "P12"),
#'   row_traits = c("h_size", "h_defence"),
#'   col_traits = c("p_size", "p_attack")
#' )
#'
#' @export
predict_cross_covariance <- function(
  fit,
  level,
  row_levels = NULL,
  col_levels = NULL,
  row_traits,
  col_traits
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  if (
    missing(level) ||
      !is.character(level) ||
      length(level) != 1L ||
      !nzchar(level) ||
      is.na(level)
  ) {
    cli::cli_abort(c(
      "{.arg level} must be one non-empty character string.",
      ">" = "Pass the name of one fitted {.fn kernel_*} tier, for example {.code level = \"cross\"}."
    ))
  }

  level <- .kernel_level_resolve_alias(fit, level)
  K <- .kernel_level_matrix(fit, level)
  meta <- .cross_kernel_metadata(K)
  if (is.null(row_levels)) {
    if (is.null(meta) || is.null(meta$host_levels)) {
      cli::cli_abort(c(
        "{.arg row_levels} must be supplied for generic kernels.",
        "i" = "Only kernels built by {.fn make_cross_kernel} carry default host-level metadata."
      ))
    }
    row_levels <- meta$host_levels
  }
  if (is.null(col_levels)) {
    if (is.null(meta) || is.null(meta$partner_levels)) {
      cli::cli_abort(c(
        "{.arg col_levels} must be supplied for generic kernels.",
        "i" = "Only kernels built by {.fn make_cross_kernel} carry default partner-level metadata."
      ))
    }
    col_levels <- meta$partner_levels
  }
  row_levels <- .cross_covariance_arg(row_levels, "row_levels")
  col_levels <- .cross_covariance_arg(col_levels, "col_levels")
  row_traits <- .gamma_trait_arg(row_traits, "row_traits")
  col_traits <- .gamma_trait_arg(col_traits, "col_traits")

  K_rows <- rownames(K)
  K_cols <- colnames(K)
  missing_rows <- setdiff(row_levels, K_rows)
  missing_cols <- setdiff(col_levels, K_cols)
  if (length(missing_rows) || length(missing_cols)) {
    bullets <- c("Requested level pair is not present in the fitted kernel.")
    if (length(missing_rows)) {
      bullets <- c(
        bullets,
        "x" = "{.arg row_levels} not found: {.val {missing_rows}}."
      )
    }
    if (length(missing_cols)) {
      bullets <- c(
        bullets,
        "x" = "{.arg col_levels} not found: {.val {missing_cols}}."
      )
    }
    bullets <- c(
      bullets,
      "i" = "Available kernel levels are: {.val {K_rows}}."
    )
    cli::cli_abort(bullets)
  }

  Gamma <- extract_Gamma(
    fit,
    level = level,
    row_traits = row_traits,
    col_traits = col_traits,
    scale = "shape"
  )
  grid <- expand.grid(
    row_level = row_levels,
    col_level = col_levels,
    row_trait = row_traits,
    col_trait = col_traits,
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  grid$component <- level
  grid$kernel_value <- K[cbind(
    match(grid$row_level, K_rows),
    match(grid$col_level, K_cols)
  )]
  grid$gamma_shape <- Gamma[cbind(
    match(grid$row_trait, rownames(Gamma)),
    match(grid$col_trait, colnames(Gamma))
  )]
  grid$covariance <- grid$kernel_value * grid$gamma_shape

  alias <- .kernel_level_alias(fit, level)
  rho <- alias$rho
  grid$rho <- if (
    !is.null(rho) &&
      length(rho) == 1L &&
      is.finite(rho)
  ) {
    as.numeric(rho)
  } else {
    NA_real_
  }
  grid$kernel_includes_rho <- !is.null(meta) && is.finite(.cross_kernel_rho(K))

  grid[, c(
    "component",
    "row_level",
    "col_level",
    "row_trait",
    "col_trait",
    "kernel_value",
    "gamma_shape",
    "covariance",
    "rho",
    "kernel_includes_rho"
  )]
}

## extract_Sigma() / extract_Gamma() read level = "phy" as the internal level
## of a kernel tier. Map that alias to the tier name when exactly one fitted
## kernel tier uses the internal "phy" slot, so predict_cross_covariance()
## accepts the same names (#1578). Anything else is returned unchanged.
.kernel_level_resolve_alias <- function(fit, level) {
  if (!is.null(.kernel_level_alias(fit, level)) || !identical(level, "phy")) {
    return(level)
  }
  kernel_levels <- fit$kernel_levels
  name <- kernel_levels$name
  if (!is.character(name) || !length(name)) {
    return(level)
  }
  internal <- kernel_levels$internal_level %||% rep("phy", length(name))
  idx <- which(internal == "phy")
  if (length(idx) == 1L) name[[idx]] else level
}

## TRUE when level = "phy" cannot be resolved because several kernel tiers
## share the internal "phy" slot (message text only; #1578).
.kernel_level_phy_ambiguous <- function(fit, level) {
  if (!identical(level, "phy")) return(FALSE)
  name <- fit$kernel_levels$name
  if (!is.character(name) || !length(name)) return(FALSE)
  internal <- fit$kernel_levels$internal_level %||% rep("phy", length(name))
  sum(internal == "phy") > 1L
}

.kernel_level_matrix <- function(fit, level) {
  alias <- .kernel_level_alias(fit, level)
  if (is.null(alias)) {
    cli::cli_abort(c(
      "{.arg level} must name a fitted {.fn kernel_*} tier.",
      "i" = "Available kernel tiers are: {.val {fit$kernel_levels$name %||% character(0)}}.",
      if (.kernel_level_phy_ambiguous(fit, level)) {
        c("i" = "{.code level = \"phy\"} is ambiguous: more than one kernel tier uses the internal {.val phy} level; name the tier instead.")
      }
    ))
  }

  mats <- fit$kernel_matrices
  K <- NULL
  if (is.list(mats)) {
    K <- mats[[level]]
    if (
      is.null(K) &&
        !is.null(alias$index) &&
        length(alias$index) == 1L &&
        is.finite(alias$index)
    ) {
      K <- mats[[as.integer(alias$index)]]
    }
  }
  if (is.null(K) && identical(alias$internal_level, "phy")) {
    K <- fit$phylo_vcv
  }
  if (is.null(K)) {
    cli::cli_abort(c(
      "The fitted object does not contain the dense {.arg K} matrix for level {.val {level}}.",
      "i" = "Refit with the current package version before calling {.fn predict_cross_covariance}."
    ))
  }
  if (!is.matrix(K)) {
    K <- as.matrix(K)
  }
  if (!is.matrix(K) || !is.numeric(K)) {
    cli::cli_abort(c(
      "The stored {.arg K} for level {.val {level}} is not a numeric matrix.",
      ">" = "Refit with {.arg K} supplied to {.fn kernel_*} as a numeric matrix."
    ))
  }
  if (is.null(rownames(K)) || is.null(colnames(K))) {
    cli::cli_abort(c(
      "The stored {.arg K} for level {.val {level}} must have row and column names.",
      ">" = "Refit with {.arg K} supplied to {.fn kernel_*} with {.code rownames(K)} and {.code colnames(K)} set to the group levels."
    ))
  }
  K
}

.cross_covariance_arg <- function(x, arg) {
  if (is.factor(x)) {
    x <- as.character(x)
  }
  if (!is.character(x) || length(x) == 0L || anyNA(x) || any(!nzchar(x))) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a non-empty character vector.",
      ">" = "Pass the level names as a character vector, for example {.code c(\"a\", \"b\")}."
    ))
  }
  if (anyDuplicated(x)) {
    cli::cli_abort(c(
      "{.arg {arg}} must not contain duplicate names.",
      ">" = "Pass each level name once, for example with {.fn unique}."
    ))
  }
  x
}

.gamma_level_rho <- function(fit, level) {
  alias <- .kernel_level_alias(fit, level)
  rho <- alias$rho
  if (
    is.null(alias) ||
      is.null(rho) ||
      length(rho) != 1L ||
      !is.finite(rho)
  ) {
    cli::cli_abort(c(
      "{.arg scale = \"effect\"} requires a fixed cross-lineage {.arg rho}.",
      "i" = "Build the kernel with {.fn make_cross_kernel} so the fitted tier records the supplied {.arg rho}.",
      ">" = "Use {.arg scale = \"shape\"} for generic kernels or source-specific covariance tiers."
    ))
  }
  as.numeric(rho)
}

.warn_high_overlap_gamma <- function(fit, level) {
  diagnostics <- fit$kernel_diagnostics
  if (is.null(diagnostics) || is.null(diagnostics$pairs)) {
    return(invisible(FALSE))
  }
  pairs <- diagnostics$pairs
  if (!NROW(pairs) || !"overlap_class" %in% names(pairs)) {
    return(invisible(FALSE))
  }
  high <- pairs[
    pairs$overlap_class == "high" &
      (pairs$level_1 == level | pairs$level_2 == level),
    ,
    drop = FALSE
  ]
  if (!NROW(high)) {
    return(invisible(FALSE))
  }
  other <- ifelse(high$level_1 == level, high$level_2, high$level_1)
  pair_text <- paste0(
    level,
    " / ",
    other,
    " (similarity ",
    formatC(high$similarity, digits = 3, format = "fg"),
    ")"
  )
  cli::cli_warn(c(
    "Extracted {.field Gamma_shape} from a high-overlap fixed kernel tier.",
    "i" = "High-overlap pair{?s}: {.val {pair_text}}.",
    ">" = "Treat {.fn extract_Gamma}(level = ...) as descriptive for this component; use lower-overlap kernels, null/sensitivity checks, or collapse the tiers before making separation claims."
  ))
  invisible(TRUE)
}

.gamma_trait_arg <- function(x, arg) {
  if (missing(x) || is.null(x)) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a non-empty character vector.",
      ">" = "Pass the trait names as a character vector, for example {.code levels(fit$data[[fit$trait_col]])[1:2]}."
    ))
  }
  if (is.factor(x)) {
    x <- as.character(x)
  }
  if (!is.character(x) || length(x) == 0L || anyNA(x) || any(!nzchar(x))) {
    cli::cli_abort(c(
      "{.arg {arg}} must be a non-empty character vector.",
      ">" = "Pass the trait names as a character vector, for example {.code levels(fit$data[[fit$trait_col]])[1:2]}."
    ))
  }
  if (anyDuplicated(x)) {
    cli::cli_abort(c(
      "{.arg {arg}} must not contain duplicate trait names.",
      ">" = "Pass each trait name once, for example with {.fn unique}."
    ))
  }
  x
}

.kernel_level_alias <- function(fit, level) {
  if (!is.character(level) || length(level) != 1L) {
    return(NULL)
  }
  kernel_levels <- fit$kernel_levels
  if (is.null(kernel_levels)) {
    return(NULL)
  }
  name <- kernel_levels$name
  if (!is.character(name) || !length(name)) {
    return(NULL)
  }
  idx <- match(level, name)
  if (is.na(idx)) {
    return(NULL)
  }
  get_field <- function(field, default = NULL) {
    val <- kernel_levels[[field]]
    if (is.null(val)) {
      return(default)
    }
    val[[idx]]
  }
  list(
    name = name[[idx]],
    internal_level = get_field("internal_level", "phy"),
    index = get_field("index", NA_integer_),
    rank = get_field("rank", NA_integer_),
    has_latent = isTRUE(get_field("has_latent", TRUE)),
    has_psi = isTRUE(get_field("has_psi", FALSE)),
    rho = get_field("rho", NA_real_)
  )
}

#' Print an augmented latent-slope Sigma extraction
#'
#' Shared by the augmented `phylo_latent` (`level = "phy_slope"`) and
#' augmented `spatial_latent` (`level = "spde_slope"`) per-LHS-column
#' cross-trait Sigma extractions; the object's `header` field selects the
#' printed keyword.
#'
#' @param x A `gllvmTMB_Sigma_phy_slope` object from
#'   [extract_Sigma()] with `level = "phy_slope"` or `level = "spde_slope"`.
#' @param digits Number of significant digits.
#' @param ... Ignored.
#' @return `x`, invisibly.
#' @export
print.gllvmTMB_Sigma_phy_slope <- function(x, digits = 3, ...) {
  hdr <- x$header %||% "phylo_latent"
  cat(sprintf("%s random slope -- per-LHS-column cross-trait Sigma\n", hdr))
  cat("(block-diagonal across LHS columns; no intercept-slope correlation)\n\n")
  cat("Sigma (intercept column):\n")
  print(round(x$intercept, digits))
  cat("\nSigma (slope column):\n")
  print(round(x$slope, digits))
  if (length(x$notes)) {
    cat("\n")
    for (n in x$notes) {
      cat(strwrap(n, prefix = "  "), sep = "\n")
    }
    cat("\n")
  }
  invisible(x)
}

#' Extract cross-lineage coevolutionary modules
#'
#' @description
#' `extract_coevolution_modules()` standardizes a component-specific
#' cross-lineage covariance block and decomposes it into coupled trait axes.
#' For a named coevolution kernel tier, the helper computes
#' `R = Sigma_row^{-1/2} Gamma Sigma_col^{-1/2}` from the covariance returned
#' by [extract_Sigma()], then applies a singular-value decomposition. `Gamma`
#' is the cross-lineage block of the shared covariance. `Sigma_row` and
#' `Sigma_col` are the within-lineage blocks of the TOTAL covariance
#' (`part = "total"`: shared `Lambda Lambda^T` plus the per-trait `Psi`
#' diagonal when the tier carries one). Standardising by the shared blocks
#' alone would give singular values of exactly 1 whenever `d` is at most the
#' number of traits per lineage, so they would carry no information.
#'
#' This is a point-estimate derived-output helper, covered by the package's
#' validation tests, for fitted
#' dense-kernel coevolution models whose component-specific `Gamma` blocks are
#' already extractable with [extract_Gamma()]. It does not report
#' uncertainty, choose the biological rank, estimate `rho`, or calibrate null
#' thresholds. Use simulation, bootstrap, and kernel-separability checks before
#' treating the returned axes as scientific evidence.
#'
#' @param fit A fitted `gllvmTMB_multi` object.
#' @param level Character scalar naming the fitted covariance tier.
#' @param row_traits,col_traits Character vectors naming the row-lineage and
#'   column-lineage traits.
#' @param scale Character scalar. `"shape"` (default) uses
#'   `Gamma_shape = Lambda_row Lambda_col^T`; `"effect"` uses the fixed-rho
#'   `Gamma_effect` available for kernels built by [make_cross_kernel()].
#' @param n_modules Optional positive integer limiting the number of returned
#'   singular axes. By default all axes are returned.
#' @param tol Numerical tolerance for the generalized inverse square roots of
#'   the within-lineage total covariance blocks.
#'
#' @return A list with `R`, `modules`, `row_axes`, and `col_axes`. `R` is the
#'   standardized cross-lineage correlation-like block. `modules` has one row
#'   per singular axis with its singular value and squared-value share. The
#'   singular values lie in `[0, 1]` and are informative only when the
#'   within-lineage total covariance is larger than the shared part, that is,
#'   when the tier has a `Psi` component estimated above zero (for example
#'   `kernel_latent(..., unique = TRUE)`). For a latent-only tier with `d` at
#'   most the traits per lineage they are 1 by construction, and the trait
#'   loadings are the informative output. `row_axes` and `col_axes` contain
#'   trait loadings for each coupled axis.
#'
#' @examples
#' set.seed(1)
#' ## A small host-partner system: 12 host and 12 partner species. Each
#' ## lineage has its own similarity matrix. Here similarity decays with
#' ## distance along a species ordering, a stand-in for a phylogenetic
#' ## correlation matrix such as ape::vcv(tree, corr = TRUE).
#' host <- paste0("H", 1:12)
#' partner <- paste0("P", 1:12)
#' A_H <- 0.6^abs(outer(1:12, 1:12, "-"))
#' A_P <- A_H
#' dimnames(A_H) <- list(host, host)
#' dimnames(A_P) <- list(partner, partner)
#' ## W records which hosts interact with which partners: host i interacts
#' ## with partners i - 1, i and i + 1.
#' W <- 1 * (abs(outer(1:12, 1:12, "-")) <= 1)
#' dimnames(W) <- list(host, partner)
#' ## One kernel over all 24 species; the fixed rho sets how strongly
#' ## interacting hosts and partners are linked.
#' K <- make_cross_kernel(A_H, A_P, W, rho = 0.9)
#'
#' ## Simulate one latent axis shared by all four traits. Host traits are
#' ## measured on hosts only and partner traits on partners only: four
#' ## replicate measurements per species, each with noise (SD 0.3).
#' lambda <- c(h_size = 0.9, h_defence = 0.6, p_size = 0.8, p_attack = -0.5)
#' z <- drop(t(chol(K)) %*% rnorm(24))
#' names(z) <- rownames(K)
#' dat <- expand.grid(rep = 1:4, trait = names(lambda),
#'                    species = rownames(K), stringsAsFactors = FALSE)
#' dat <- dat[startsWith(dat$species, "H") == startsWith(dat$trait, "h_"), ]
#' dat$value <- lambda[dat$trait] * z[dat$species] +
#'   rnorm(nrow(dat), sd = 0.3)
#' dat$trait <- factor(dat$trait, levels = names(lambda))
#' dat$species <- factor(dat$species, levels = rownames(K))
#' ## Each record (one species, one replicate) is a sampling unit
#' dat$obs <- factor(paste(dat$species, dat$rep))
#'
#' ## One latent axis whose species scores are correlated as in K. The
#' ## term is named "cross"; the functions below refer to it by name.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + kernel_latent(species, K = K, d = 1, name = "cross"),
#'   data = dat, trait = "trait", unit = "obs", cluster = "species"
#' )
#' ## Coupled host and partner trait axes (point estimates only). With
#' ## one latent axis (d = 1) there is a single module (n_modules = 1).
#' ## This fit has no Psi, so the total covariance equals the shared part
#' ## and the singular value is 1 by construction: read the trait
#' ## loadings. Hosts with larger size and defence are linked with
#' ## partners of larger size and lower attack. Flipping the signs of
#' ## both axes gives the same module. A tier fitted with
#' ## kernel_latent(..., unique = TRUE) has a Psi component; when Psi is
#' ## estimated above zero the singular values fall below 1.
#' mods <- extract_coevolution_modules(
#'   fit,
#'   level = "cross",
#'   row_traits = c("h_size", "h_defence"),
#'   col_traits = c("p_size", "p_attack"),
#'   n_modules = 1
#' )
#' mods$modules
#' mods$row_axes
#' mods$col_axes
#'
#' @export
extract_coevolution_modules <- function(
  fit,
  level,
  row_traits,
  col_traits,
  scale = c("shape", "effect"),
  n_modules = NULL,
  tol = sqrt(.Machine$double.eps)
) {
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  scale <- match.arg(scale)
  if (
    missing(level) ||
      !is.character(level) ||
      length(level) != 1L ||
      !nzchar(level) ||
      is.na(level)
  ) {
    cli::cli_abort(c(
      "{.arg level} must be one non-empty character string.",
      ">" = "Pass the name of one fitted covariance tier: the {.arg name} given to a {.fn kernel_*} term, {.code level = \"phy\"} for {.fn phylo_latent}, or {.code level = \"unit\"} for {.fn latent} on the {.arg unit} column."
    ))
  }
  row_traits <- .gamma_trait_arg(row_traits, "row_traits")
  col_traits <- .gamma_trait_arg(col_traits, "col_traits")
  if (!is.null(n_modules)) {
    if (
      length(n_modules) != 1L ||
        is.na(n_modules) ||
        n_modules < 1 ||
        n_modules != as.integer(n_modules)
    ) {
      cli::cli_abort(c(
        "{.arg n_modules} must be a positive integer.",
        ">" = "Pass a whole number of at least 1, for example {.code n_modules = 2}, or leave it {.code NULL}."
      ))
    }
    n_modules <- as.integer(n_modules)
  }
  if (!is.numeric(tol) || length(tol) != 1L || is.na(tol) || tol <= 0) {
    cli::cli_abort(c(
      "{.arg tol} must be one positive number.",
      ">" = "Pass a single small positive value, for example {.code tol = 1e-8}."
    ))
  }

  ## Total covariance (shared + Psi): the within-lineage blocks are
  ## standardised by it so the singular values are informative (#1570).
  ## Psi is diagonal, so the cross-lineage block is the shared Gamma.
  total <- suppressMessages(extract_Sigma(
    fit,
    level = level,
    part = "total",
    link_residual = "none"
  ))
  Sigma <- total$Sigma
  if (!is.matrix(Sigma)) {
    cli::cli_abort(c(
      "The requested level has no shared covariance matrix.",
      "i" = "Refit with a {.fn latent}, {.fn phylo_latent}, {.fn spatial_latent}, or {.fn kernel_latent} term before calling {.fn extract_coevolution_modules}."
    ))
  }

  sigma_rows <- rownames(Sigma)
  missing_rows <- setdiff(row_traits, sigma_rows)
  missing_cols <- setdiff(col_traits, sigma_rows)
  if (length(missing_rows) || length(missing_cols)) {
    bullets <- c("Trait block is not present in the shared covariance matrix.")
    if (length(missing_rows)) {
      bullets <- c(
        bullets,
        "x" = "{.arg row_traits} not found: {.val {missing_rows}}."
      )
    }
    if (length(missing_cols)) {
      bullets <- c(
        bullets,
        "x" = "{.arg col_traits} not found: {.val {missing_cols}}."
      )
    }
    bullets <- c(
      bullets,
      "i" = "Available traits are: {.val {sigma_rows}}."
    )
    cli::cli_abort(bullets)
  }

  .warn_high_overlap_gamma(fit, level)

  Sigma_row <- Sigma[row_traits, row_traits, drop = FALSE]
  Sigma_col <- Sigma[col_traits, col_traits, drop = FALSE]
  Gamma <- Sigma[row_traits, col_traits, drop = FALSE]
  if (identical(scale, "effect")) {
    Gamma <- .gamma_level_rho(fit, level) * Gamma
  }
  R <- .matrix_inv_sqrt(Sigma_row, tol = tol, arg = "row_traits") %*%
    Gamma %*%
    .matrix_inv_sqrt(Sigma_col, tol = tol, arg = "col_traits")
  R <- as.matrix(R)
  rownames(R) <- row_traits
  colnames(R) <- col_traits

  sv <- svd(R)
  n_axis <- length(sv$d)
  if (!is.null(n_modules)) {
    n_axis <- min(n_axis, n_modules)
  }
  idx <- seq_len(n_axis)
  module <- paste0("module_", idx)
  singular <- sv$d[idx]
  sq_sum <- sum(sv$d^2)
  share <- if (sq_sum > 0) singular^2 / sq_sum else rep(NA_real_, n_axis)
  modules <- data.frame(
    component = level,
    module = module,
    singular_value = singular,
    squared_share = share,
    stringsAsFactors = FALSE
  )
  row_axes <- .coevolution_axis_table(
    sv$u[, idx, drop = FALSE],
    traits = row_traits,
    modules = module,
    component = level,
    side = "row"
  )
  col_axes <- .coevolution_axis_table(
    sv$v[, idx, drop = FALSE],
    traits = col_traits,
    modules = module,
    component = level,
    side = "column"
  )

  out <- list(
    R = R,
    modules = modules,
    row_axes = row_axes,
    col_axes = col_axes,
    level = level,
    scale = scale,
    row_traits = row_traits,
    col_traits = col_traits,
    note = c(
      "Point-estimate module decomposition only.",
      "No uncertainty, rank-selection, rho-estimation, or null-threshold calibration is included."
    )
  )
  class(out) <- c("gllvmTMB_coevolution_modules", "list")
  out
}

.matrix_inv_sqrt <- function(x, tol, arg) {
  x <- (x + t(x)) / 2
  eg <- eigen(x, symmetric = TRUE)
  scale <- max(abs(eg$values), 1)
  if (min(eg$values) < -tol * scale) {
    cli::cli_abort(c(
      "Cannot standardize the cross-lineage block.",
      "x" = "The shared covariance block for {.arg {arg}} is not positive semidefinite.",
      "i" = "Check the fitted component or use a more stable covariance specification."
    ))
  }
  keep <- eg$values > tol * scale
  if (!any(keep)) {
    cli::cli_abort(c(
      "Cannot standardize the cross-lineage block.",
      "x" = "The shared covariance block for {.arg {arg}} is numerically zero.",
      "i" = "A coevolutionary module requires nonzero within-lineage shared covariance."
    ))
  }
  values <- ifelse(keep, 1 / sqrt(pmax(eg$values, 0)), 0)
  out <- eg$vectors %*% diag(values, nrow = length(values)) %*% t(eg$vectors)
  dimnames(out) <- dimnames(x)
  out
}

.coevolution_axis_table <- function(x, traits, modules, component, side) {
  grid <- expand.grid(
    trait = traits,
    module = modules,
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  grid$component <- component
  grid$side <- side
  grid$loading <- x[cbind(
    match(grid$trait, traits),
    match(grid$module, modules)
  )]
  grid[, c("component", "side", "module", "trait", "loading")]
}
