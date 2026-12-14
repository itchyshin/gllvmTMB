# Independent structured rank search, separated from the existing selector.
.lv_map_terms <- function(rhs, transform) {
  if (is.call(rhs) && identical(rhs[[1L]], quote(`+`)) && length(rhs) == 3L) {
    rhs[[2L]] <- .lv_map_terms(rhs[[2L]], transform)
    rhs[[3L]] <- .lv_map_terms(rhs[[3L]], transform)
    return(rhs)
  }
  transform(rhs)
}

.lv_rank_terms <- function(formula, ntraits) {
  terms <- list()
  env <- environment(formula)
  signatures <- list(latent = latent, phylo_latent = phylo_latent, kernel_latent = kernel_latent)
  .lv_map_terms(formula[[3L]], function(term) {
    if (!is.call(term) || !is.symbol(term[[1L]])) return(term)
    head <- as.character(term[[1L]])
    definition <- signatures[[head]]
    if (is.null(definition)) return(term)
    matched <- match.call(definition, term)
    value <- function(name) {
      if (name %in% names(matched)) return(eval(matched[[name]], env))
      formals(definition)[[name]]
    }
    name <- switch(head, latent = "tip", phylo_latent = "phy", kernel_latent = value("name"))
    unique <- value("unique")
    common <- if (head == "latent") value("common") else FALSE
    if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(name) ||
        !is.logical(unique) || length(unique) != 1L || is.na(unique) ||
        !is.logical(common) || length(common) != 1L || is.na(common)) {
      stop("Latent source names and diagonal settings must be scalar.", call. = FALSE)
    }
    if (name %in% names(terms)) stop("Latent source names must be unique.", call. = FALSE)
    terms[[name]] <<- list(
      original = term, matched = matched,
      unique = unique, common = common,
      max_coordinates = ntraits * (ntraits + 1) / 2
    )
    term
  })
  terms
}

.lv_rank_grid <- function(ranks, terms, ntraits) {
  nm <- names(ranks)
  if (!is.list(ranks) || !length(ranks) || is.null(nm) || anyNA(nm) ||
      anyDuplicated(nm) || !all(nm %in% names(terms))) {
    stop("Supply a named list of rank vectors for distinct latent sources.", call. = FALSE)
  }
  reserved <- c("status", "message", "loglik", "npar", "nobs", "aic", "bic", "bic_sites", "blocked_cv")
  if (any(nm %in% reserved)) stop("Latent source names cannot duplicate result columns.", call. = FALSE)
  ranks <- ranks[intersect(names(terms), nm)]
  for (name in names(ranks)) {
    values <- ranks[[name]]
    term <- terms[[name]]
    if (!is.numeric(values) || !is.null(dim(values)) || !length(values) ||
        anyNA(values) || any(!is.finite(values)) ||
        any(values != floor(values) | values < 0 | values > ntraits) ||
        anyDuplicated(values)) {
      stop("Invalid candidate rank vector for ", name, ".", call. = FALSE)
    }
    if (0 %in% values && !term$unique) {
      stop("Rank zero requires trait-specific variances for ", name, ".", call. = FALSE)
    }
    if (0 %in% values && "lv" %in% names(term$matched)) {
      stop("Rank zero cannot retain predictor-informed latent scores for ", name, ".", call. = FALSE)
    }
    coordinates <- ntraits * values - values * (values - 1) / 2
    diagonals <- if (term$unique) if (term$common) 1 else ntraits else 0
    if (any(coordinates + diagonals > term$max_coordinates)) {
      stop("A candidate rank has more free coordinates than covariance entries for ", name, ".", call. = FALSE)
    }
    ranks[[name]] <- sort(as.integer(values))
  }
  grid <- expand.grid(ranks, KEEP.OUT.ATTRS = FALSE)
  grid[do.call(order, unname(as.list(grid))), , drop = FALSE]
}

.lv_rank_formula <- function(formula, terms, configuration) {
  formula[[3L]] <- .lv_map_terms(formula[[3L]], function(term) {
    for (name in names(configuration)) {
      source <- terms[[name]]
      if (!identical(term, source$original)) next
      rank <- configuration[[name]]
      candidate <- as.list(source$matched)
      if (rank > 0L) {
        candidate[["d"]] <- rank
        return(as.call(candidate))
      }
      kind <- as.character(candidate[[1L]])
      candidate[[1L]] <- as.name(switch(kind, latent = "indep", phylo_latent = "phylo_indep",
                                      kernel_latent = "kernel_indep"))
      candidate[["d"]] <- NULL
      candidate[["unique"]] <- NULL
      if (kind == "phylo_latent") {
        names(candidate)[names(candidate) == "species"] <- "formula"
      }
      return(as.call(candidate))
    }
    term
  })
  formula
}

.lv_select_rank_grid <- function(grid, fit_candidate, cells, sites, criterion, tie_atol) {
  attempts <- lapply(seq_len(nrow(grid)), function(i) {
    candidate <- as.list(grid[i, , drop = FALSE])
    tryCatch({
      result <- fit_candidate(candidate)
      ll <- result$loglik
      npar <- result$npar
      nobs <- result$nobs
      comparable <- isTRUE(nobs == cells && is.finite(ll) && is.finite(npar) && npar >= 0)
      diagnostic <- result$diagnostic
      status <- if (!comparable) {
        "incomparable"
      } else if (!isTRUE(result$converged)) {
        "nonconverged"
      } else if (!is.null(diagnostic)) {
        "diagnostic_failure"
      } else {
        "ok"
      }
      scores <- if (comparable) c(-2 * ll + 2 * npar, -2 * ll + log(cells) * npar,
                                 -2 * ll + log(sites) * npar) else rep(NA_real_, 3L)
      message <- if (!comparable) "Incompatible likelihood or counts." else diagnostic %||% NA_character_
      list(status = status, message = message,
           loglik = ll, npar = npar, nobs = nobs, aic = scores[1L], bic = scores[2L],
           bic_sites = scores[3L], fit = result$fit)
    }, error = function(err) {
      list(status = "error", message = conditionMessage(err), loglik = NA_real_,
           npar = NA_integer_, nobs = NA_integer_, aic = NA_real_, bic = NA_real_,
           bic_sites = NA_real_, fit = NULL)
    })
  })
  audit <- do.call(rbind, lapply(attempts, function(row) as.data.frame(row[names(row) != "fit"])))
  table <- cbind(grid, audit)
  rownames(table) <- NULL
  eligible <- which(table$status == "ok")
  complete <- length(eligible) == nrow(table)
  ties <- integer()
  winner <- NULL
  if (length(eligible)) {
    scores <- table[[criterion]]
    ties <- eligible[scores[eligible] - min(scores[eligible]) <= tie_atol]
    # Grid rows already follow lexicographic order in source declaration order.
    winner <- ties[which.min(rowSums(grid[ties, , drop = FALSE]))]
  }
  list(table = table, criterion = criterion, winner = winner, ties = ties, complete = complete,
       provisional = !complete && !is.null(winner),
       selected_fit = if (is.null(winner)) NULL else attempts[[winner]]$fit,
       selected_ranks = if (is.null(winner)) NULL else as.list(grid[winner, , drop = FALSE]))
}

.lv_rank_cells <- function(rewrite, observed, values) {
  list(traits = rewrite$trait_cols, rows = rewrite$source_row, observed = unname(observed),
       trait = as.character(rewrite$data_long$trait),
       source_rows = rewrite$source_row[observed], values = as.numeric(values[observed]))
}

.lv_binomial_rank_data <- function(formula, data, column_data, missing, family = "binomial") {
  pairs <- as.list(formula[[2L]])[-1L]
  paired <- function(expr) is.call(expr) && identical(.traits_call_name(expr), "cbind")
  if (!length(pairs) || !all(vapply(pairs, paired, logical(1L)))) {
    stop("Multi-trial ", family, " rank selection requires cbind(successes, failures) for every trait.",
         call. = FALSE)
  }
  rewrite <- rewrite_traits_lhs(formula, data, column_data = column_data,
                                missing = missing %||% miss_control())
  long <- rewrite$data_long
  counts <- as.matrix(long[c(".succ_wide_", ".fail_wide_")])
  observed <- unname(stats::complete.cases(counts))
  counts <- counts[observed, , drop = FALSE]
  trials <- rowSums(counts)
  if (any(!is.finite(counts)) || any(counts != floor(counts)) || any(trials < 2) ||
      any(counts[, 1L] > 2^53 - counts[, 2L])) {
    stop("Supply finite integer successes and failures with at least two trials and at most 2^53 per observed cell.",
         call. = FALSE)
  }
  if (any(table(long$trait[observed & long$.succ_wide_ > 0]) == 0) ||
      any(table(long$trait[observed & long$.fail_wide_ > 0]) == 0)) {
    stop("Every ", family, " trait must have both successes and failures.", call. = FALSE)
  }
  cells <- .lv_rank_cells(rewrite, observed, long$.succ_wide_)
  cells$trials <- unname(trials)
  cells
}

.lv_check_rank_cells <- function(fit, expected) {
  tmb <- fit$tmb_data
  observed <- as.logical(tmb$is_y_observed)
  trait <- levels(fit$data[[fit$trait_col]])[tmb$trait_id + 1L]
  if (!identical(fit$traits_meta$trait_cols, expected$traits) ||
      !identical(fit$traits_meta$source_row, expected$rows) ||
      !identical(observed, expected$observed) ||
      !identical(trait, expected$trait) ||
      !identical(as.numeric(tmb$y[observed]), expected$values)) {
    stop("Fit did not use the expected observations.", call. = FALSE)
  }
  if (!is.null(expected$trials) &&
      !identical(as.numeric(tmb$n_trials[observed]), expected$trials)) {
    stop("Fit did not use the expected binomial trial counts.", call. = FALSE)
  }
  if (!is.null(expected$family_id) &&
      (!identical(as.integer(tmb$family_id_vec), rep.int(expected$family_id, length(observed))) ||
       !identical(as.integer(tmb$link_id_vec), rep.int(0L, length(observed))))) {
    stop("Fit did not use the expected response family and link.", call. = FALSE)
  }
}

.lv_nb2_rank_diagnostic <- function(sizes, traits) {
  if (length(sizes) != length(traits) || any(!is.finite(sizes) | sizes <= 0)) {
    return("NB2 fit did not return a finite positive size for every trait.")
  }
  cutoff <- formals(check_gllvmTMB)$phi_nbinom2_ceiling_thresh
  flagged <- sizes >= cutoff
  if (any(flagged)) {
    return(paste0("NB2 size reached the Poisson-limit diagnostic (size >= ", cutoff,
                  ") for ", paste(traits[flagged], collapse = ", "), "."))
  }
  NULL
}

.lv_estimated_dispersion_diagnostic <- function(values, fitted_log, traits, family, parameter) {
  if (length(fitted_log) != length(traits) || any(!is.finite(fitted_log))) {
    return(paste0(family, " rank selection requires one estimated ", parameter, " per trait."))
  }
  if (length(values) != length(traits) || any(!is.finite(values) | values <= 0) ||
      !isTRUE(all.equal(as.numeric(values), exp(as.numeric(fitted_log))))) {
    return(paste0(family, " fit did not report a finite positive ", parameter,
                  " matching the fitted value for every trait."))
  }
  NULL
}

.lv_nb1_rank_diagnostic <- function(dispersions, fitted_log, traits) {
  diagnostic <- .lv_estimated_dispersion_diagnostic(dispersions, fitted_log, traits, "NB1", "dispersion")
  if (!is.null(diagnostic)) return(diagnostic)
  floor <- 1e-6
  ceiling <- formals(check_gllvmTMB)$phi_nbinom1_ceiling_thresh
  poisson_limit <- traits[dispersions <= floor]
  heavy_tail <- traits[dispersions >= ceiling]
  messages <- c(
    if (length(poisson_limit)) {
      paste0("NB1 dispersion reached the Poisson-limit diagnostic (dispersion <= ", floor,
             ") for ", paste(poisson_limit, collapse = ", "), ".")
    },
    if (length(heavy_tail)) {
      paste0("NB1 dispersion reached the heavy-tail diagnostic (dispersion >= ", ceiling,
             ") for ", paste(heavy_tail, collapse = ", "), ".")
    }
  )
  if (length(messages)) paste(messages, collapse = " ") else NULL
}

.lv_betabinomial_rank_diagnostic <- function(precisions, fitted_log_precisions, traits) {
  diagnostic <- .lv_estimated_dispersion_diagnostic(
    precisions, fitted_log_precisions, traits, "Beta-binomial", "precision"
  )
  if (!is.null(diagnostic)) return(diagnostic)
  cutoff <- formals(check_gllvmTMB)$phi_betabinom_ceiling_thresh
  flagged <- precisions >= cutoff
  if (any(flagged)) {
    return(paste0("Beta-binomial precision reached the binomial-limit diagnostic (precision >= ", cutoff,
                  ") for ", paste(traits[flagged], collapse = ", "), "."))
  }
  NULL
}

.lv_gamma_rank_diagnostic <- function(shapes, traits) {
  if (!identical(names(shapes), traits) || any(!is.finite(shapes) | shapes <= 0)) {
    return("Gamma fit did not return a finite positive shape for every trait.")
  }
  floor <- 1e-6
  ceiling <- 1e5
  flagged <- shapes <= floor | shapes >= ceiling
  if (any(flagged)) {
    return(sprintf("Gamma shape reached the selector boundary (shape <= %g or shape >= %g) for %s.",
                   floor, ceiling, paste(traits[flagged], collapse = ", ")))
  }
  NULL
}

.lv_beta_rank_diagnostic <- function(precisions, traits) {
  if (length(precisions) != length(traits) || any(!is.finite(precisions) | precisions <= 0)) {
    return("Beta fit did not return a finite positive precision for every trait.")
  }
  flagged <- precisions <= 1e-6
  if (any(flagged)) {
    return(paste0("Beta precision reached the lower selector boundary (precision <= 1e-6) for ",
                  paste(traits[flagged], collapse = ", "), "."))
  }
  NULL
}

.lv_lognormal_rank_diagnostic <- function(residual_sd, fitted_log_sd) {
  if (length(fitted_log_sd) != 1L || !is.finite(fitted_log_sd)) {
    return("Lognormal rank selection requires one estimated residual SD on the log scale.")
  }
  if (length(residual_sd) != 1L || !is.finite(residual_sd) || residual_sd <= 0 ||
      !isTRUE(all.equal(as.numeric(residual_sd), exp(as.numeric(fitted_log_sd))))) {
    return("Lognormal fit did not report a finite positive residual SD matching the fitted value.")
  }
  NULL
}

.lv_select_structured <- function(formula, data, ranks, criterion, unit, ...,
                                  family = stats::gaussian(), tie_atol = 1e-8, folds = NULL) {
  criterion <- match.arg(criterion, c("aic", "bic", "bic_sites", "blocked_cv"))
  gaussian <- inherits(family, "family") && identical(family$family, "gaussian") &&
    identical(family$link, "identity")
  poisson <- inherits(family, "family") && identical(family$family, "poisson") &&
    identical(family$link, "log")
  nbinom1 <- inherits(family, "family") && identical(family$family, "nbinom1") &&
    identical(family$link, "log")
  nbinom2 <- inherits(family, "family") && identical(family$family, "nbinom2") &&
    identical(family$link, "log")
  negative_binomial <- nbinom1 || nbinom2
  gamma <- inherits(family, "family") && identical(family$family, "Gamma") &&
    identical(family$link, "log")
  beta <- inherits(family, "family") && isTRUE(family$family %in% c("Beta", "beta")) &&
    identical(family$link, "logit")
  lognormal <- inherits(family, "family") && identical(family$family, "lognormal") &&
    identical(family$link, "log") && !isTRUE(family$delta)
  binomial <- inherits(family, "family") && identical(family$family, "binomial") &&
    identical(family$link, "logit")
  beta_binomial <- inherits(family, "family") && identical(family$family, "betabinomial") &&
    identical(family$link, "logit")
  if (!gaussian && !poisson && !binomial && !beta_binomial && !negative_binomial && !gamma && !beta && !lognormal) {
    stop("Structured rank selection supports Gaussian identity, Poisson log, multi-trial binomial logit, NB1 log, NB2 log, Gamma log, Beta logit, lognormal log, and multi-trial beta-binomial logit.",
         call. = FALSE)
  }
  if (criterion == "blocked_cv" && !gaussian) {
    stop("Blocked CV currently requires Gaussian responses.", call. = FALSE)
  }
  if (length(tie_atol) != 1L || !is.numeric(tie_atol) || !is.finite(tie_atol) || tie_atol < 0) {
    stop("tie_atol must be finite and nonnegative.", call. = FALSE)
  }
  if (!inherits(formula, "formula") || length(formula) != 3L ||
      !is.call(formula[[2L]]) || !identical(formula[[2L]][[1L]], quote(traits))) {
    stop("Structured rank selection requires a wide traits() formula.", call. = FALSE)
  }
  if (!is.character(unit) || length(unit) != 1L || !unit %in% names(data) || anyNA(data[[unit]])) {
    stop("Supply distinct response columns and a nonmissing unit column.", call. = FALSE)
  }
  dots <- list(...)
  label <- switch(family$family, nbinom1 = "NB1", betabinomial = "Beta-binomial", Gamma = "Gamma", Beta = "Beta",
                  beta = "Beta", lognormal = "Lognormal", "Count-response")
  if (!gaussian && !is.null(dots[["known_sigma_eps"]])) {
    stop(label, " rank selection cannot use known_sigma_eps.", call. = FALSE)
  }
  protected <- c("formula", "data", "unit", "site", "family", "REML", "estimator",
                 "weights", "engine")
  legal <- setdiff(names(formals(gllvmTMB)), protected)
  if (length(dots) && (is.null(names(dots)) || anyDuplicated(names(dots)) ||
                      !all(names(dots) %in% legal))) {
    stop("Supply exact named fit arguments for unweighted TMB maximum likelihood.", call. = FALSE)
  }
  settings <- dots$control
  prior_keys <- c("prior_table", "loading_ridge", "fixed_effect_priors",
                  "kernel_psi_sd_prior", "residual_sd_prior")
  if (any(vapply(settings[intersect(names(settings), prior_keys)],
                 Negate(is.null), logical(1L)))) {
    stop("Structured rank selection requires unpenalized fits.", call. = FALSE)
  }
  if (!is.null(settings$integration) && !identical(settings$integration, "laplace") ||
      !is.null(settings$aghq) && !identical(settings$aghq, FALSE)) {
    stop("Structured rank selection requires Laplace integration.", call. = FALSE)
  }
  grouped_trials <- binomial || beta_binomial
  if (grouped_trials) {
    trial_family <- if (beta_binomial) "beta-binomial" else "binomial"
    expected <- .lv_binomial_rank_data(formula, data, dots$column_data, dots$missing, trial_family)
    ntraits <- length(expected$traits)
    cells <- length(expected$trials)
    sites <- length(unique(data[[unit]][expected$source_rows]))
  } else {
    responses <- as.list(formula[[2L]])[-1L]
    if (!length(responses) || !all(vapply(responses, is.symbol, logical(1L)))) {
      stop("traits() must name the response columns.", call. = FALSE)
    }
    responses <- vapply(responses, as.character, character(1L))
    if (anyDuplicated(responses) || !all(responses %in% names(data))) {
      stop("Supply distinct response columns and a nonmissing unit column.", call. = FALSE)
    }
    if (poisson || negative_binomial) {
      valid <- vapply(data[responses], function(y) {
        is.numeric(y) && all(is.finite(y[!is.na(y)])) &&
          all(y[!is.na(y)] >= 0 & y[!is.na(y)] == floor(y[!is.na(y)]))
      }, logical(1L))
      if (!all(valid)) stop("Responses must be finite nonnegative counts.", call. = FALSE)
    }
    if (gamma || beta || lognormal) {
      upper <- if (beta) 1 else Inf
      valid <- vapply(data[responses], function(y) {
        observed <- y[!is.na(y)]
        is.numeric(y) && all(is.finite(observed) & observed > 0 & observed < upper)
      }, logical(1L))
      if (!all(valid)) {
        range_message <- if (beta) "finite and strictly between zero and one" else "finite and strictly positive"
        stop(label, " responses must be ", range_message, ".", call. = FALSE)
      }
    }
    measured <- !is.na(data[responses])
    if (any(colSums(measured) == 0L)) {
      stop("Observe every response trait and at least two units.", call. = FALSE)
    }
    if (poisson) {
      positive <- vapply(data[responses], function(y) any(y > 0, na.rm = TRUE), logical(1L))
      if (!all(positive)) {
        stop("Every Poisson trait must have at least one observed positive count. Check ",
             paste(names(positive)[!positive], collapse = ", "), ".", call. = FALSE)
      }
    }
    ntraits <- length(responses)
    cells <- sum(measured)
    sites <- length(unique(data[[unit]][rowSums(measured) > 0L]))
    if (negative_binomial || gamma || beta || lognormal) {
      rewrite <- rewrite_traits_lhs(formula, data, column_data = dots$column_data,
                                    missing = dots$missing %||% miss_control())
      y <- rewrite$data_long$.y_wide_
      expected <- .lv_rank_cells(rewrite, !is.na(y), y)
      if (negative_binomial && any(table(rewrite$data_long$trait[!is.na(y) & y > 0]) == 0)) {
        name <- if (nbinom1) "NB1" else "NB2"
        stop("Every ", name, " trait must have positive total count.", call. = FALSE)
      }
      if (nbinom1) expected$family_id <- 15L
    }
  }
  if (sites < 2L) {
    stop("Observe every response trait and at least two units.", call. = FALSE)
  }
  terms <- .lv_rank_terms(formula, ntraits)
  grid <- .lv_rank_grid(ranks, terms, ntraits)
  fit_candidate <- function(configuration, fit_data = data) {
    rewritten <- .lv_rank_formula(formula, terms, configuration)
    fit <- do.call(gllvmTMB, c(list(formula = rewritten, data = fit_data, unit = unit,
      family = family, REML = FALSE, estimator = "ml", engine = "tmb"), dots))
    ll <- stats::logLik(fit)
    if (!isTRUE(attr(ll, "at_maximum")) || !identical(tolower(attr(ll, "estimator")), "ml") ||
        !identical(attr(ll, "engine"), "Laplace")) {
      stop("Fit did not return a comparable unpenalized Laplace likelihood.", call. = FALSE)
    }
    diagnostic <- NULL
    if (grouped_trials || negative_binomial || gamma || beta || lognormal) .lv_check_rank_cells(fit, expected)
    if (binomial) {
      screen <- .gllvmTMB_binomial_prevalence_loading_row(fit)
      if (!identical(as.character(screen$status), "PASS")) {
        diagnostic <- paste(c("Binomial prevalence, loading and saturation screen did not pass.",
                              as.character(screen$value)), collapse = " ")
      }
    }
    if (nbinom1) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_nbinom1"]
      diagnostic <- .lv_nb1_rank_diagnostic(fit$report$phi_nbinom1, fitted_log, fitted_traits)
    } else if (nbinom2) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      diagnostic <- .lv_nb2_rank_diagnostic(fit$report$phi_nbinom2, fitted_traits)
    } else if (beta_binomial) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      fitted_log_precisions <- fit$opt$par[names(fit$opt$par) == "log_phi_betabinom"]
      diagnostic <- .lv_betabinomial_rank_diagnostic(fit$report$phi_betabinom, fitted_log_precisions,
                                                    fitted_traits)
    } else if (gamma) {
      diagnostic <- .lv_gamma_rank_diagnostic(.gllvmTMB_gamma_shapes(fit), expected$traits)
    } else if (beta) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      diagnostic <- .lv_beta_rank_diagnostic(fit$report$phi_beta, fitted_traits)
    } else if (lognormal) {
      fitted_log_sd <- fit$opt$par[names(fit$opt$par) == "log_sigma_eps"]
      diagnostic <- .lv_lognormal_rank_diagnostic(fit$report$sigma_eps, fitted_log_sd)
    }
    list(loglik = as.numeric(ll), npar = attr(ll, "df"), nobs = stats::nobs(fit),
         converged = fit$opt$convergence == 0L, diagnostic = diagnostic, fit = fit)
  }
  if (criterion == "blocked_cv") {
    kernel <- .lv_blocked_kernel(formula, terms, data, unit, dots)
    score <- function(configuration, training) {
      train_data <- data
      train_data[!training, responses] <- NA
      result <- fit_candidate(configuration, train_data)
      if (!isTRUE(result$converged)) stop("Training fit did not converge.", call. = FALSE)
      .lv_blocked_log_score(result, data[responses], training, kernel, dots$known_sigma_eps)
    }
    return(.lv_select_blocked_grid(grid, folds, measured, score, fit_candidate, tie_atol))
  }
  if (!is.null(folds)) stop("Fold assignments require criterion = 'blocked_cv'.", call. = FALSE)
  .lv_select_rank_grid(grid, fit_candidate, cells, sites, criterion, tie_atol)
}

.lv_blocked_kernel <- function(formula, terms, data, unit, dots) {
  reject <- function() {
    stop(paste("Blocked CV currently requires one row per unit, trait intercepts, a fixed",
               "positive observation SD, and phylo_latent(vcv = ...) plus latent()."),
         call. = FALSE)
  }
  if (anyDuplicated(data[[unit]]) || !identical(dots$cluster, unit) ||
      !all(names(dots) %in% c("cluster", "known_sigma_eps", "control", "missing", "silent"))) reject()
  if (!is.null(dots$control$start_from)) {
    stop("Blocked CV cannot use start_from. Fit each fold from training data only.", call. = FALSE)
  }
  sigma <- dots$known_sigma_eps
  if (!is.numeric(sigma) || length(sigma) != 1L || !is.finite(sigma) || sigma <= 0) reject()
  if (!identical(sort(names(terms)), c("phy", "tip"))) reject()
  phy <- terms$phy$matched
  tip <- terms$tip$matched
  group <- call("|", quote(0 + trait), as.name(unit))
  if (!identical(phy[["species"]], group) || !identical(tip[["formula"]], group) ||
      !all(names(phy)[-1L] %in% c("species", "d", "vcv", "unique")) ||
      !all(names(tip)[-1L] %in% c("formula", "d", "unique", "common"))) reject()
  rhs <- list()
  .lv_map_terms(formula[[3L]], function(term) {
    rhs[[length(rhs) + 1L]] <<- term
    term
  })
  if (length(rhs) != 3L || !any(vapply(rhs, identical, logical(1L), 1))) reject()
  K <- eval(phy[["vcv"]], environment(formula))
  labels <- as.character(data[[unit]])
  if (!is.matrix(K) || !all(labels %in% rownames(K)) || !all(labels %in% colnames(K))) reject()
  K[labels, labels, drop = FALSE]
}

.lv_blocked_log_density <- function(covariance, y) {
  U <- chol(covariance)
  z <- backsolve(U, y, transpose = TRUE)
  -(length(y) * log(2 * pi) + 2 * sum(log(diag(U))) + sum(z^2)) / 2
}

.lv_blocked_log_score <- function(result, responses, training, kernel, sigma) {
  fit <- result$fit
  units_and_traits <- which(!is.na(as.matrix(responses)), arr.ind = TRUE)
  unit <- units_and_traits[, 1L]
  trait <- units_and_traits[, 2L]
  train_cells <- training[unit]
  traits <- names(responses)
  phy <- extract_Sigma(fit, level = "phy", part = "total")$Sigma[traits, traits]
  tip <- extract_Sigma(fit, level = "unit", part = "total")$Sigma[traits, traits]
  tmb <- fit$tmb_data
  observed <- which(tmb$is_y_observed == 1L)
  unit_names <- levels(fit$data[[fit$species_col]])
  trait_names <- levels(fit$data[[fit$trait_col]])
  fitted_cells <- cbind(
    match(unit_names[tmb$species_id[observed] + 1L], rownames(kernel)),
    match(trait_names[tmb$trait_id[observed] + 1L], traits)
  )
  expected <- units_and_traits[train_cells, , drop = FALSE]
  cell_id <- function(x) as.integer(x[, 1L] + nrow(responses) * (x[, 2L] - 1L))
  if (!identical(sort(cell_id(fitted_cells)), sort(cell_id(expected))) ||
      !isTRUE(all.equal(tmb$y[observed], unname(as.matrix(responses)[fitted_cells]), tolerance = 1e-12))) {
    stop("Training response mask did not match the intended fold.", call. = FALSE)
  }
  beta <- fit$opt$par[names(fit$opt$par) == "b_fix"]
  means <- drop(tmb$X_fix[observed, , drop = FALSE] %*% beta)
  trait_means <- vapply(seq_along(traits), function(j) {
    values <- unique(means[fitted_cells[, 2L] == j])
    if (length(values) != 1L) stop("Expected an intercept for each trait.", call. = FALSE)
    values
  }, numeric(1L))
  covariance <- kernel[unit, unit] * phy[trait, trait] +
    outer(unit, unit, "==") * tip[trait, trait]
  diag(covariance) <- diag(covariance) + sigma^2
  centered <- as.matrix(responses)[units_and_traits] - trait_means[trait]
  train_ll <- .lv_blocked_log_density(covariance[train_cells, train_cells], centered[train_cells])
  if (abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different likelihoods.", call. = FALSE)
  }
  .lv_blocked_log_density(covariance, centered) - train_ll
}

.lv_select_blocked_grid <- function(grid, folds, measured, score, refit, tie_atol) {
  if (length(folds) != nrow(measured) || anyNA(folds) || length(unique(folds)) < 2L) {
    stop("Supply one nonmissing fold label per unit and at least two folds.", call. = FALSE)
  }
  labels <- unique(folds)
  training <- lapply(labels, function(label) folds != label)
  for (train in training) {
    if (any(colSums(measured[train, , drop = FALSE]) == 0L) || !any(measured[!train, ])) {
      stop("Each fold must retain every training trait and hold out observed responses.", call. = FALSE)
    }
  }
  audit <- lapply(seq_len(nrow(grid)), function(i) {
    configuration <- as.list(grid[i, , drop = FALSE])
    rows <- lapply(seq_along(training), function(j) {
      tryCatch({
        value <- score(configuration, training[[j]])
        if (!is.finite(value)) stop("Prediction score was not finite.", call. = FALSE)
        data.frame(fold = labels[j], log_score = value, message = NA_character_)
      }, error = function(err) {
        data.frame(fold = labels[j], log_score = NA_real_, message = conditionMessage(err))
      })
    })
    cbind(grid[rep(i, length(training)), , drop = FALSE], do.call(rbind, rows))
  })
  loss <- vapply(audit, function(fold_table) -sum(fold_table$log_score), numeric(1L))
  table <- cbind(grid, blocked_cv = loss, status = ifelse(is.finite(loss), "ok", "incomplete"))
  complete <- all(is.finite(loss))
  fits <- do.call(rbind, audit)
  rownames(fits) <- NULL
  result <- list(table = table, folds = fits, criterion = "blocked_cv", winner = NULL,
                 ties = integer(), complete = complete, provisional = FALSE,
                 selected_fit = NULL, selected_ranks = NULL, refit_message = NULL)
  if (!complete) return(result)
  ties <- which(loss - min(loss) <= tie_atol)
  winner <- ties[which.min(rowSums(grid[ties, , drop = FALSE]))]
  result$ties <- ties
  result$winner <- winner
  result$selected_ranks <- as.list(grid[winner, , drop = FALSE])
  result$selected_fit <- tryCatch({
    full <- refit(result$selected_ranks)
    if (!isTRUE(full$converged)) stop("Full-data refit did not converge.", call. = FALSE)
    full$fit
  }, error = function(err) {
    result$refit_message <<- conditionMessage(err)
    NULL
  })
  result
}
