## S3 methods specific to gllvmTMB_multi objects.

#' Refit a temporal latent model or prior-table fit
#'
#' Replays the public long- or wide-format call saved for a
#' [temporal_latent()] fit. Private pair identifiers are rebuilt from the
#' supplied data and are never reused as public input.
#' Ordinary fits without a prior table do not store a public call, so
#' `update()` refuses them rather than forwarding to
#' [stats::update.default()]. A prior-table fit retains its original control
#' object and replays the exact prior rows when updated.
#'
#' @param object A fitted `gllvmTMB_multi` temporal model or a prior-table fit.
#' @param ... Named arguments to replace in the saved public call.
#' @param evaluate Whether to evaluate the reconstructed call.
#' @return The refitted model, or the reconstructed call if `evaluate = FALSE`.
#' @export
update.gllvmTMB_multi <- function(object, ..., evaluate = TRUE) {
  is_temporal <- isTRUE(object$temporal$active)
  is_prior_table <- !is.null(object$prior_table)
  if (!is_temporal && !is_prior_table) {
    cli::cli_abort(c(
      "{.fn update} is supported for temporal latent and prior-table fits.",
      ">" = "Refit from the original formula and data."
    ))
  }
  call <- object$call_wide %||% object$call
  if (is.null(call) || !is.call(call)) {
    cli::cli_abort(c("This temporal fit does not retain a public call for {.fn update}.", ">" = "Refit from the original temporal formula and data."))
  }
  dots <- list(...)
  if (length(dots)) {
    if (is.null(names(dots)) || any(!nzchar(names(dots)))) {
      cli::cli_abort(c("Temporal {.fn update} accepts named argument overrides only.", ">" = "Use named formula, data, or fitting-argument overrides."))
    }
    for (nm in names(dots)) {
      call[[nm]] <- dots[[nm]]
    }
  }
  if (is_prior_table) {
    replay_control <- if ("control" %in% names(dots)) {
      dots$control
    } else {
      object$prior_table_replay_control
    }
    if (!is.list(replay_control)) {
      cli::cli_abort(c(
        "This prior-table fit does not retain the original fitting controls.",
        ">" = "Refit the model once with the current version before using {.fn update}."
      ))
    }
    replay_control$prior_table <- object$prior_table
    classes <- vapply(object$prior_table_resolved %||% list(),
      `[[`, character(1), "class")
    if ("fixef" %in% classes) replay_control$fixed_effect_priors <- NULL
    if ("loading" %in% classes) {
      replay_control$loading_ridge <- NULL
      replay_control$loading_ridge_explicit <- FALSE
      replay_control$aghq_ridge <- 2
      replay_control$aghq_ridge_explicit <- FALSE
    }
    if ("unique_variance" %in% classes) {
      replay_control$kernel_psi_sd_prior <- NULL
    }
    if ("residual_sd" %in% classes) replay_control$residual_sd_prior <- NULL
    replay_control$prior_table_resolved <- NULL
    replay_control$prior_table_adapted_from <- NULL
    ## Store the control list as a call constant. This also keeps calls
    ## returned by evaluate = FALSE executable after this method returns.
    call$control <- replay_control
  }
  if (!isTRUE(evaluate)) {
    return(call)
  }
  eval(call, envir = parent.frame())
}

#' Residual standard deviation for gllvmTMB fits
#'
#' @description
#' `stats::sigma()` is not defined for multivariate `gllvmTMB()` fits: a
#' single residual scale is not meaningful across mixed response families.
#' Use family-specific dispersion extractors instead (for example
#' [extract_Sigma()] on Gaussian traits).
#'
#' @param object A fitted `gllvmTMB` object.
#' @param ... Not used.
#' @return An error is always thrown.
#' @importFrom stats sigma
#' @keywords internal
#' @exportS3Method stats::sigma
sigma.gllvmTMB_multi <- function(object, ...) {
  cli::cli_abort(c(
    "{.fn sigma} is not defined for {.cls gllvmTMB} fits.",
    "i" = "Multivariate fits can mix families, so there is no single residual standard deviation.",
    ">" = "For Gaussian traits use {.fn extract_Sigma} or the per-trait dispersion columns from {.fn tidy}."
  ))
}

#' @exportS3Method stats::sigma
sigma.gllvmTMB_julia <- sigma.gllvmTMB_multi

#' @exportS3Method stats::sigma
sigma.gllvmTMB_va <- sigma.gllvmTMB_multi

.modal_integer_id <- function(x, fallback = NA_integer_) {
  x <- as.integer(x)
  x <- x[!is.na(x)]
  if (!length(x)) {
    return(as.integer(fallback)[1L])
  }
  ux <- unique(x)
  tab <- tabulate(match(x, ux))
  ux[which.max(tab)]
}

## Build a per-trait link-function label vector for a fitted multi
## object. Used by print.gllvmTMB_multi() (column annotation in mixed
## fits) and tidy.gllvmTMB_multi() (the new `link` column on
## effect = "fixed" rows).
##
## Returns a length-T character vector, one label per trait, in the
## level order of the trait factor. Labels are the canonical link
## names (`"identity"`, `"logit"`, `"probit"`, `"cloglog"`, `"log"`).
## When a trait has rows from multiple links (rare), the modal one is
## used; when a trait has no rows it is reported as `"(no rows)"`.
.per_trait_link <- function(fit) {
  trait_names <- levels(fit$data[[fit$trait_col]])
  Tn <- length(trait_names)
  fids <- fit$tmb_data$family_id_vec
  lids <- fit$tmb_data$link_id_vec
  tids_obs <- fit$tmb_data$trait_id + 1L
  out <- character(Tn)
  ## Family-id -> default link mapping when link_id is unavailable.
  ## fid 14 (ordinal_probit) carries no per-trait link; tag as "probit".
  ## fid 20 (ordinal_logit) is the same situation, tagged "logit".
  default_link <- function(fid) {
    switch(
      as.character(fid),
      "0" = "identity", # gaussian
      "1" = "logit", # binomial (resolved further by lid below)
      "2" = "log", # poisson
      "3" = "log", # lognormal
      "4" = "log", # Gamma
      "5" = "log", # nbinom2
      "6" = "log", # tweedie
      "7" = "logit", # Beta
      "8" = "logit", # betabinomial
      "9" = "identity", # student
      "10" = "log", # truncated_poisson
      "11" = "log", # truncated_nbinom2
      "12" = "log", # delta_lognormal
      "13" = "log", # delta_gamma
      "14" = "probit", # ordinal_probit
      "15" = "log", # nbinom1
      "20" = "logit", # ordinal_logit
      "22" = "logit", # tab
      "23" = "logit", # zitab
      NA_character_
    )
  }
  for (t in seq_len(Tn)) {
    rows_t <- which(tids_obs == t)
    if (length(rows_t) == 0L) {
      out[t] <- "(no rows)"
      next
    }
    fid_t <- fids[rows_t]
    fid_uniq <- unique(fid_t)
    if (length(fid_uniq) > 1L) {
      tab <- tabulate(match(fid_t, fid_uniq))
      modal <- fid_uniq[which.max(tab)]
      fid_use <- modal
    } else {
      fid_use <- fid_uniq
    }
    ## Binomial: dispatch on link_id_vec (logit / probit / cloglog).
    if (identical(fid_use, 1L)) {
      lid_t <- lids[rows_t]
      lid_uniq <- unique(lid_t)
      if (length(lid_uniq) > 1L) {
        tab2 <- tabulate(match(lid_t, lid_uniq))
        lid_use <- lid_uniq[which.max(tab2)]
      } else {
        lid_use <- lid_uniq
      }
      out[t] <- switch(
        as.character(lid_use),
        "0" = "logit",
        "1" = "probit",
        "2" = "cloglog",
        default_link(fid_use)
      )
    } else {
      out[t] <- default_link(fid_use)
    }
  }
  names(out) <- trait_names
  out
}

## Build a per-fixed-effect link vector aligned with X_fix_names. Each
## fixed-effect column carries the trait factor in its column name as a
## prefix `<trait_col><level>` (e.g. `traittrait_1`, `traittrait_1:env_1`)
## courtesy of `model.matrix`'s default contrast naming. We parse the
## prefix to recover the trait, then look up the trait's link.
##
## When a column doesn't match any trait level (e.g. an
## intercept-bearing column from `~1 + …`), we return NA — the print /
## tidy callers fall back to omitting the link annotation for that row.
.per_fixef_link <- function(fit) {
  per_trait <- .per_trait_link(fit)
  trait_col <- fit$trait_col %||% "trait"
  trait_lvls <- names(per_trait)
  cols <- fit$X_fix_names %||% character(0)
  out <- rep(NA_character_, length(cols))
  if (length(cols) == 0L || length(trait_lvls) == 0L) {
    return(out)
  }
  ## Match `<trait_col><level>` followed by either end-of-string or a
  ## `:` interaction marker. Levels with regex metacharacters are escaped
  ## via fixed substring matching to avoid false matches.
  for (i in seq_along(cols)) {
    nm <- cols[i]
    for (lv in trait_lvls) {
      pref <- paste0(trait_col, lv)
      if (
        identical(nm, pref) ||
          startsWith(nm, paste0(pref, ":")) ||
          endsWith(nm, paste0(":", pref))
      ) {
        out[i] <- per_trait[[lv]]
        break
      }
    }
  }
  out
}

.gllvmTMB_b_fix_values <- function(fit) {
  n <- length(fit$X_fix_names %||% character(0))
  if (n == 0L) return(numeric(0))
  fixed <- fit$opt$par[names(fit$opt$par) == "b_fix"]
  if (length(fixed) >= n) {
    return(unname(as.numeric(fixed[seq_len(n)])))
  }
  par_list <- tryCatch(
    fit$tmb_obj$env$parList(fit$opt$par),
    error = function(e) NULL
  )
  if (!is.null(par_list$b_fix) && length(par_list$b_fix) >= n) {
    return(unname(as.numeric(par_list$b_fix[seq_len(n)])))
  }
  random <- fit$sd_report$par.random
  idx <- which(names(random) == "b_fix")
  if (length(idx) >= n) {
    return(unname(as.numeric(random[idx[seq_len(n)]])))
  }
  rep(NA_real_, n)
}

.gllvmTMB_restore_newdata_factor_levels <- function(newdata, training_data,
                                                    allow_unseen = character(),
                                                    typed_observation = character()) {
  nd <- as.data.frame(newdata)
  common <- intersect(names(nd), names(training_data))
  for (nm in common) {
    ref <- training_data[[nm]]
    is_chr <- is.character(ref)
    if (!is.factor(ref) && !is_chr) {
      next
    }
    raw <- as.character(nd[[nm]])
    ## Character training columns become factors with the same levels
    ## `model.frame()` would have used (`sort(unique(ref))`). Otherwise a
    ## newdata grid that omits the baseline level rebuilds a different
    ## dummy coding and silently predicts those rows as the baseline (#1425).
    lv <- if (is.factor(ref)) levels(ref) else levels(factor(ref))
    restored <- factor(
      raw,
      levels = lv,
      ordered = is.ordered(ref)
    )
    unseen <- unique(raw[!is.na(raw) & is.na(restored)])
    if (length(unseen) && !nm %in% allow_unseen) {
      err_class <- "gllvmTMB_predict_unseen_level"
      if (nm %in% typed_observation) {
        err_class <- c(err_class, "gllvmTMB_predict_isdm_observation_level")
      }
      cli::cli_abort(c(
        "New data contains unseen level(s) in factor {.arg {nm}}.",
        "x" = "Unseen level(s): {.val {unseen}}.",
        "i" = "Use levels present in the training data or refit the model with the expanded factor scale."
      ), class = err_class)
    }
    ## `factor()` drops contrasts. Copy any user-set coding (contr.sum,
    ## contr.helmert, ...) so model.matrix() does not fall back to
    ## treatment dummies whose column names are absent from the fit (#1424).
    if (is.factor(ref)) {
      ctr <- attr(ref, "contrasts")
      if (!is.null(ctr) && nlevels(restored) >= 2L) {
        restored <- stats::`contrasts<-`(restored, value = ctr)
      }
    }
    nd[[nm]] <- restored
  }
  nd
}

## Rows whose grouping factor levels are unseen in training are coerced to
## `NA` for index lookup; echo the user's supplied labels back on output.
.gllvmTMB_drop_newdata_est <- function(nd) {
  ## An incoming `est` would shadow the computed `est` in the returned table
  ## (#2132), so the computed values replace it.
  if ("est" %in% names(nd)) {
    cli::cli_inform(
      "The {.field est} column in {.arg newdata} is replaced by the computed values.",
      class = "gllvmTMB_newdata_est_replaced"
    )
    nd <- nd[names(nd) != "est"]
  }
  nd
}

.gllvmTMB_echo_newdata_allow_unseen <- function(out, newdata, allow_unseen) {
  if (!length(allow_unseen) || !NROW(out)) {
    return(out)
  }
  nd_raw <- as.data.frame(newdata)
  for (nm in unique(allow_unseen)) {
    if (!nm %in% names(out) || !nm %in% names(nd_raw)) {
      next
    }
    raw <- as.character(nd_raw[[nm]])
    out_lab <- as.character(out[[nm]])
    restore <- !is.na(raw) & is.na(out_lab)
    if (!any(restore)) {
      next
    }
    if (is.factor(out[[nm]])) {
      out[[nm]] <- out_lab
    }
    out[[nm]][restore] <- raw[restore]
  }
  out
}

.gllvmTMB_predict_fixed_eta <- function(fit, X_new) {
  train_cols <- fit$X_fix_names %||% character(0)
  bfix <- .gllvmTMB_b_fix_values(fit)
  if (length(train_cols) != length(bfix)) {
    cli::cli_abort(c(
      "Cannot align fixed-effect coefficients for prediction.",
      "x" = "The fitted object stores {length(train_cols)} fixed-effect column name(s) but {length(bfix)} coefficient value(s)."
    ))
  }
  unknown <- setdiff(colnames(X_new), train_cols)
  if (length(unknown)) {
    shown <- unknown[seq_len(min(length(unknown), 8L))]
    suffix <- if (length(unknown) > 8L) " ..." else ""
    cli::cli_abort(c(
      "New data produced fixed-effect column(s) absent from the fitted model.",
      "x" = "Unknown column(s): {.val {shown}}{suffix}.",
      "i" = "Check factor levels, contrasts, and fixed-effect terms in {.arg newdata}."
    ))
  }
  ## Multiplying only the columns that happen to be present treats a
  ## missing dummy as zero -- the #1425 silent misprediction when a
  ## character predictor's baseline level is absent from newdata.
  missing <- setdiff(train_cols, colnames(X_new))
  if (length(missing)) {
    shown <- missing[seq_len(min(length(missing), 8L))]
    suffix <- if (length(missing) > 8L) " ..." else ""
    cli::cli_abort(c(
      "New data is missing fixed-effect column(s) present in the fitted model.",
      "x" = "Missing column(s): {.val {shown}}{suffix}.",
      "i" = "This usually means a character or factor predictor in {.arg newdata} does not carry the training levels."
    ), class = "gllvmTMB_predict_missing_columns")
  }
  names(bfix) <- train_cols
  as.numeric(X_new[, train_cols, drop = FALSE] %*% bfix)
}

## Training-frame terms, factor levels, and contrasts for newdata designs.
## `terms(formula)` has no predvars, so scale()/poly()/ns() would be
## re-evaluated on newdata. Building the model frame on the training data
## freezes those constants the way predict.lm does (#1423). The same frame
## supplies xlevels (character predictors become factors with the training
## levels; #1425) and the fitted contrasts (#1424).
.gllvmTMB_predict_design_basis <- function(fit) {
  if (is.null(fit$formula) || is.null(fit$data)) {
    cli::cli_abort(c(
      "Cannot rebuild the fixed-effect design for {.arg newdata}.",
      "x" = "The fitted object stores no formula or training data."
    ))
  }
  form <- stats::delete.response(stats::terms(fit$formula))
  mf <- stats::model.frame(
    form,
    data = as.data.frame(fit$data),
    na.action = stats::na.pass
  )
  tt <- stats::terms(mf)
  mm <- stats::model.matrix(tt, mf)
  list(
    terms = tt,
    xlevels = stats::.getXlevels(tt, mf),
    contrasts = attr(mm, "contrasts")
  )
}

## Put a shortened model.matrix back onto the newdata row index.
## model.matrix() drops rows with an NA covariate unless the frame used
## na.pass. If a row is still dropped, pad with NA rather than recycling
## a shorter eta onto the wrong newdata rows (#1384).
.gllvmTMB_align_design_rows <- function(X_new, nd) {
  n_nd <- nrow(nd)
  if (nrow(X_new) == n_nd) {
    return(X_new)
  }
  out <- matrix(
    NA_real_,
    nrow = n_nd,
    ncol = ncol(X_new),
    dimnames = list(rownames(nd), colnames(X_new))
  )
  rn_x <- rownames(X_new)
  rn_nd <- rownames(nd)
  if (!is.null(rn_x) && !is.null(rn_nd)) {
    idx <- match(rn_x, rn_nd)
    if (!anyNA(idx)) {
      out[idx, ] <- X_new
      return(out)
    }
  }
  cli::cli_abort(c(
    "The fixed-effect design for {.arg newdata} has {nrow(X_new)} row{?s} but {.arg newdata} has {n_nd}.",
    "i" = "Rows with a missing covariate should stay in place as NA predictions."
  ), class = "gllvmTMB_predict_newdata_row_mismatch")
}

## Fixed-effect design for predict(newdata), row-aligned with newdata.
.gllvmTMB_newdata_model_matrix <- function(fit, nd) {
  basis <- .gllvmTMB_predict_design_basis(fit)
  ## model.frame(xlev=) rebuilds each factor and warns "contrasts dropped"
  ## if the column already carries a contrasts attribute. The fitted coding
  ## is reapplied below via contrasts.arg, so strip it here.
  nd_mf <- nd
  for (nm in names(basis$xlevels)) {
    if (nm %in% names(nd_mf) && is.factor(nd_mf[[nm]])) {
      attr(nd_mf[[nm]], "contrasts") <- NULL
    }
  }
  mf <- tryCatch(
    stats::model.frame(
      basis$terms,
      data = nd_mf,
      xlev = basis$xlevels,
      na.action = stats::na.pass
    ),
    error = function(e) {
      cli::cli_abort(c(
        "Cannot build the fixed-effect design for {.arg newdata}.",
        "x" = .gllvmTMB_cli_escape(conditionMessage(e)),
        "i" = "Use the training factor levels and the same transforms as the fitted formula."
      ), parent = e, class = "gllvmTMB_predict_newdata_design")
    }
  )
  mm <- stats::model.matrix(
    basis$terms,
    mf,
    contrasts.arg = basis$contrasts
  )
  .gllvmTMB_align_design_rows(mm, nd)
}

.gllvmTMB_b_fix_se <- function(fit) {
  n <- length(fit$X_fix_names %||% character(0))
  if (n == 0L) return(numeric(0))
  if (is.null(fit$sd_report)) return(rep(NA_real_, n))
  status <- .gllvmTMB_xcoef_status(fit)
  free <- status != "fixed"
  out <- rep(NA_real_, n)
  fixed_sum <- tryCatch(
    suppressWarnings(summary(fit$sd_report, "fixed")),
    error = function(e) NULL
  )
  if (!is.null(fixed_sum)) {
    rows <- grepl("^b_fix$", rownames(fixed_sum))
    if (sum(rows) == sum(free)) {
      out[free] <- unname(as.numeric(fixed_sum[rows, "Std. Error"]))
      return(out)
    }
    if (sum(rows) >= n) {
      return(unname(as.numeric(fixed_sum[rows, "Std. Error"][seq_len(n)])))
    }
  }
  random <- fit$sd_report$par.random
  diag_random <- fit$sd_report$diag.cov.random
  idx <- which(names(random) == "b_fix")
  if (length(idx) >= n && length(diag_random) >= max(idx)) {
    return(sqrt(unname(as.numeric(diag_random[idx[seq_len(n)]]))))
  }
  rep(NA_real_, n)
}

## Why Wald standard errors from `fit$sd_report` cannot be trusted, or NULL when
## they can. Used by tidy(), summary(), vcov() and fixed-effect Wald confint()
## (#2013): a non-positive-definite Hessian still yields finite
## numbers from `sdreport()`, but they are not standard errors.
.gllvmTMB_wald_unusable_reason <- function(fit) {
  sdr <- fit$sd_report
  if (is.null(sdr)) {
    return("sdreport_unavailable")
  }
  if (!isTRUE(sdr$pdHess)) {
    return("non_positive_definite_hessian")
  }
  NULL
}

.gllvmTMB_b_fix_table <- function(fit) {
  n <- length(fit$X_fix_names %||% character(0))
  if (n == 0L) {
    return(data.frame(
      term = character(0),
      Estimate = numeric(0),
      Std.Err = numeric(0),
      stringsAsFactors = FALSE
    ))
  }
  data.frame(
    term = fit$X_fix_names,
    Estimate = .gllvmTMB_b_fix_values(fit),
    Std.Err = .gllvmTMB_b_fix_se(fit),
    status = .gllvmTMB_xcoef_status(fit),
    stringsAsFactors = FALSE,
    row.names = NULL
  )
}

## Apply the PER-ROW inverse link to a linear-predictor vector, dispatching on
## `(family_id, link_id)` exactly as the per-family draw helper does for the
## conditional mean. A mixed-family fit carries one (family_id, link_id) per
## long row in `family_id_vec` / `link_id_vec`; using `object$family$linkinv`
## (the first trait's link only, via family[[1]] in fit-multi.R) would apply the
## WRONG inverse link to every non-first-family cell (BUG-1 / issue #399). The
## conditional-mean inverse link per link_id: identity (0) -> eta; logit (0 for
## binomial fid) -> plogis; probit (1) -> pnorm; cloglog (2) -> 1 - exp(-exp);
## log (the default for fid 2/4/5/6/10-13/15) -> exp. Lognormal (fid 3)
## returns its conditional mean exp(eta + sigma_eps^2 / 2), not the median
## exp(eta). fids whose mean is on the link scale (none here) pass through.
## Length(eta) MUST equal length(family_id) == length(link_id).
## Per-category prediction for a multinomial (fid 16) fit (Design 83). The fit
## stores K-1 category-contrast pseudo-trait rows per observation; reconstruct
## the per-observation softmax over all K categories (baseline first).
##   type = "response": K rows per observation, est = P(category); sums to 1.
##   type = "link":     K-1 rows per observation, est = baseline-category logit.
.predict_multinomial <- function(object, type,
                                 eta = as.numeric(object$report$eta)) {
  gid       <- object$data[[".multinom_group_"]]
  unit_lbl  <- if (!is.null(object$unit_col)) object$unit_col else "site"
  trait_lbl <- if (!is.null(object$trait_col)) object$trait_col else "trait"
  units     <- object$data[[unit_lbl]]
  ptrait    <- as.character(object$data[[trait_lbl]])   # "<orig-trait>:<category>"
  part      <- .predict_multinomial_labels(object, ptrait)
  row_cat   <- part$category                            # non-baseline category label
  orig_tr   <- part$trait                               # original trait name
  base      <- object$multinomial_meta$baseline %||% NA_character_

  if (identical(type, "link")) {
    out <- data.frame(units, orig_tr, row_cat, est = eta, stringsAsFactors = FALSE)
    names(out) <- c(unit_lbl, trait_lbl, "category", "est")
    rownames(out) <- NULL
    return(out)
  }

  ## type == "response": per-observation softmax P(k) = exp(eta_k) / (1 + sum exp),
  ## baseline category (eta = 0) prepended as 1 / (1 + sum exp).
  ord   <- order(gid)                                   # stable, group-contiguous
  parts <- lapply(split(ord, gid[ord]), function(rows) {
    e     <- eta[rows]                                  # K-1 logits, category order
    denom <- 1 + sum(exp(e))
    data.frame(
      units[rows[1L]], orig_tr[rows[1L]],
      category = c(base, row_cat[rows]),
      est = c(1, exp(e)) / denom,
      stringsAsFactors = FALSE
    )
  })
  out <- do.call(rbind, parts)
  names(out)[1:2] <- c(unit_lbl, trait_lbl)
  rownames(out) <- NULL
  out
}

## Trait and category of the "<trait>:<category>" labels in `ptrait`.
.predict_multinomial_labels <- function(object, ptrait) {
  trait_names <- .gllvmTMB_trait_names(object)
  part <- .multinomial_blocks(trait_names, object$tmb_data,
                              object$multinomial_meta$categories)
  at <- match(ptrait, trait_names)
  list(trait = part$base[at], category = part$category[at])
}

## The same for a family list that contains multinomial(). `out` is the
## ordinary per-row prediction (labels plus `est`), right for every row that is
## not multinomial, and `eta` the linear predictor. Those rows are kept, one
## each, with category NA. They all carry group id -1, so they must never
## enter the softmax. As in .predict_multinomial(), `type = "response"` gives
## K rows per multinomial observation, after the other rows.
.predict_multinomial_mixed <- function(object, type, out, eta) {
  gid <- object$data[[".multinom_group_"]]
  mn <- which(object$tmb_data$family_id_vec == 16L)
  other <- setdiff(seq_len(nrow(out)), mn)
  trait_lbl <- object$trait_col %||% "trait"
  labels <- out[setdiff(names(out), "est")]
  ptrait <- as.character(labels[[trait_lbl]])
  category <- rep(NA_character_, nrow(out))
  part <- .predict_multinomial_labels(object, ptrait[mn])
  category[mn] <- part$category
  ptrait[mn] <- part$trait
  labels[[trait_lbl]] <- ptrait
  est <- out$est
  row <- seq_len(nrow(out))
  if (identical(type, "response")) {
    parts <- lapply(split(mn, gid[mn]), function(rows) {
      e <- c(0, eta[rows])
      p <- exp(e - max(e))
      list(row = rows[c(1L, seq_along(rows))],
           category = c(object$multinomial_meta$baseline %||% NA_character_,
                        category[rows]),
           est = p / sum(p))
    })
    pull <- function(name) unlist(lapply(parts, `[[`, name), use.names = FALSE)
    row <- c(other, pull("row"))
    category <- c(category[other], pull("category"))
    est <- c(est[other], pull("est"))
  }
  out <- labels[row, , drop = FALSE]
  out$category <- category
  out$est <- est
  rownames(out) <- NULL
  out
}

.apply_linkinv_per_row <- function(eta, family_id, link_id, sigma_eps = NULL,
                                   zi = NULL, tab_delta = NULL,
                                   tab_phi = NULL) {
  n <- length(eta)
  out <- eta
  sigma_eps <- as.numeric(sigma_eps %||% 0)
  sigma_eps[!is.finite(sigma_eps)] <- 0
  sigma_lognormal <- if (length(sigma_eps) >= 2L) {
    sigma_eps[[2L]]
  } else if (length(sigma_eps)) sigma_eps[[1L]] else 0
  ## Zero-inflated families (fid 17/18/19, Arc D): fitted_response_rule is
  ## E[y] = (1 - zi) * mu (Decision 5). `zi` is a PER-ROW vector (already
  ## resolved by the caller, one value per observation, mirroring `eta`) --
  ## NULL means "caller did not supply it", in which case these rows fall
  ## through to the naive count-only mean below (a graceful default, not
  ## the documented rule; every in-package caller supplies `zi`).
  zi_row <- if (is.null(zi)) rep(NA_real_, n) else as.numeric(zi)
  for (i in seq_len(n)) {
    fid <- family_id[i]
    lid <- link_id[i]
    e <- eta[i]
    if (fid == 0L || fid == 9L) {
      ## gaussian / student: identity link.
      out[i] <- e
    } else if (fid == 1L || fid == 7L || fid == 8L) {
      ## binomial / Beta / betabinomial: dispatch on link_id.
      out[i] <- if (lid == 1L) {
        stats::pnorm(e)            # probit
      } else if (lid == 2L) {
        -expm1(-exp(e))            # cloglog
      } else {
        stats::plogis(e)           # logit (default)
      }
    } else if (fid %in% c(22L, 23L)) {
      out[i] <- .tab_recorded_mean(e, tab_phi[i], tab_delta[i])
      if (fid == 23L) out[i] <- (1 - zi_row[i]) * out[i]
    } else if (fid == 14L) {
      ## ordinal_probit: placeholder on the latent (probit) scale. predict()
      ## overwrites these rows with the expected category
      ## (`.gllvmTMB_ordinal_expected_category()`), which needs the cutpoints.
      out[i] <- stats::pnorm(e)
    } else if (fid == 20L) {
      ## ordinal_logit: same "no single-row response mean" situation as
      ## fid 14, on the latent (logit) scale instead of probit.
      out[i] <- stats::plogis(e)
    } else if (fid == 3L) {
      ## lognormal: eta is the mean on the log scale, so exp(eta) is the
      ## median; the conditional response mean includes sigma_eps^2 / 2.
      out[i] <- exp(e + 0.5 * sigma_lognormal^2)
    } else if (fid %in% c(17L, 18L)) {
      ## zi_poisson / zi_nbinom2: E[y] = (1 - zi) * exp(eta).
      mu_c <- exp(e)
      out[i] <- if (is.finite(zi_row[i])) (1 - zi_row[i]) * mu_c else mu_c
    } else if (fid == 19L) {
      ## zi_binomial: E[y] = (1 - zi) * N * plogis(eta) on the SUCCESS-COUNT
      ## scale would need n_trials here too; this function reports the
      ## per-trial probability scale like plain binomial() does, so
      ## E[y/N] = (1 - zi) * plogis(eta).
      mu_c <- stats::plogis(e)
      out[i] <- if (is.finite(zi_row[i])) (1 - zi_row[i]) * mu_c else mu_c
    } else {
      ## log-link families (poisson, Gamma, nbinom1/2, tweedie,
      ## truncated, delta): the conditional mean is exp(eta).
      out[i] <- exp(e)
    }
  }
  out
}

## d(inverse-link)/d(eta) per row, same (family_id, link_id) dispatch as
## `.apply_linkinv_per_row()` above -- used to delta-method-transform a
## link-scale SE into a response-scale SE (`predict(..., se.fit = TRUE,
## type = "response")`). Every branch mirrors the corresponding branch of
## `.apply_linkinv_per_row()`; a family added there without an entry here
## would silently fall through to the log-link default, so keep the two
## functions' family/link dispatch in sync.
.dlinkinv_per_row <- function(eta, family_id, link_id, sigma_eps = NULL,
                              zi = NULL) {
  n <- length(eta)
  out <- eta
  sigma_eps <- as.numeric(sigma_eps %||% 0)
  sigma_eps[!is.finite(sigma_eps)] <- 0
  sigma_lognormal <- if (length(sigma_eps) >= 2L) {
    sigma_eps[[2L]]
  } else if (length(sigma_eps)) sigma_eps[[1L]] else 0
  zi_row <- if (is.null(zi)) rep(NA_real_, n) else as.numeric(zi)
  for (i in seq_len(n)) {
    fid <- family_id[i]
    lid <- link_id[i]
    e <- eta[i]
    if (fid == 0L || fid == 9L) {
      ## gaussian / student: identity link, derivative 1.
      out[i] <- 1
    } else if (fid == 1L || fid == 7L || fid == 8L) {
      ## binomial / Beta / betabinomial: dispatch on link_id.
      out[i] <- if (lid == 1L) {
        stats::dnorm(e)                          # d/de pnorm(e)
      } else if (lid == 2L) {
        exp(e - exp(e))                          # stable cloglog derivative
      } else {
        p <- stats::plogis(e)
        p * (1 - p)                               # d/de plogis(e)
      }
    } else if (fid == 14L) {
      ## ordinal_probit: out was pnorm(e).
      out[i] <- stats::dnorm(e)
    } else if (fid == 20L) {
      ## ordinal_logit: out was plogis(e); d/de plogis(e) = plogis(e)*(1-plogis(e)).
      p <- stats::plogis(e)
      out[i] <- p * (1 - p)
    } else if (fid == 3L) {
      ## lognormal: out was exp(e + 0.5 * sigma_eps^2); sigma_eps does not
      ## depend on e, so the derivative keeps the same multiplier.
      out[i] <- exp(e + 0.5 * sigma_lognormal^2)
    } else if (fid %in% c(17L, 18L)) {
      ## zi_poisson / zi_nbinom2: out was (1 - zi) * exp(eta); zi does not
      ## depend on eta (intercept-only, Decision 2), so the derivative
      ## keeps the same (1 - zi) multiplier.
      d <- exp(e)
      out[i] <- if (is.finite(zi_row[i])) (1 - zi_row[i]) * d else d
    } else if (fid == 19L) {
      ## zi_binomial: out was (1 - zi) * plogis(eta).
      p <- stats::plogis(e)
      d <- p * (1 - p)
      out[i] <- if (is.finite(zi_row[i])) (1 - zi_row[i]) * d else d
    } else {
      ## log-link families (poisson, Gamma, nbinom1/2, tweedie,
      ## truncated, delta): d/de exp(e) = exp(e).
      out[i] <- exp(e)
    }
  }
  out
}

## Validate that a `predict(..., se.fit = TRUE)` request is one this
## function can currently answer. Kept separate from the SE computation
## itself so the guard runs (and fails fast) before any prediction work.
.gllvmTMB_predict_se_guard <- function(object, newdata, re_form = ~.) {
  if (!is.null(object$tmb_data$tab_delta)) {
    cli::cli_abort(c(
      "Prediction standard errors are currently unavailable for cover fits.",
      ">" = "Use {.code se.fit = FALSE} to obtain point predictions."
    ))
  }
  .gllvmTMB_mspl_assert_inference(object, "predict(se.fit = TRUE)")
  .gllvmTMB_require_unweighted_inference(object, "predict(se.fit = TRUE)")
  if (!is.null(newdata)) {
    ## Quiet check: `predict()` itself warns later on an unsupported
    ## `re_form`. The guard only needs to know whether this call asked
    ## for the fixed-effects-only predictor.
    re_zero <- (inherits(re_form, "formula") &&
      identical(gsub("[[:space:]]", "", paste(deparse(re_form), collapse = "")), "~0")) ||
      (length(re_form) == 1L && is.na(re_form)) ||
      (is.numeric(re_form) && length(re_form) == 1L && isTRUE(re_form == 0))
    if (re_zero || !.gllvmTMB_predict_spde_map_se_supported(object)) {
      cli::cli_abort(c(
        "{.code se.fit = TRUE} is not yet supported together with {.arg newdata} for this fit.",
        "i" = "Training-row {.code se.fit} is fixed-effect-only and is not a map interval. Random-effect-aware {.code se.fit} on {.arg newdata} is available only for ordinary intercept-only spatial SPDE fits with the default {.code re_form}.",
        ">" = "Use {.code predict(fit, se.fit = TRUE)} on the training rows, or refit with a single intercept-only {.fn spatial_indep} / {.fn spatial_dep} / {.fn spatial_latent} term and call {.code predict(fit, newdata = grid, se.fit = TRUE)}."
      ), class = "gllvmTMB_predict_se_newdata_unsupported")
    }
  }
  if (!is.null(object$tmb_data$family_id_vec) &&
        any(object$tmb_data$family_id_vec == 16L)) {
    cli::cli_abort(c(
      "{.code se.fit = TRUE} is not supported for {.fn multinomial} fits.",
      "i" = "The response is a per-observation softmax over categories, not a per-row delta-method target yet."
    ), class = "gllvmTMB_predict_se_multinomial_unsupported")
  }
  if (isTRUE(object$tmb_data$has_mi == 1L)) {
    cli::cli_abort(c(
      "{.code se.fit = TRUE} is not yet supported for fits with a missing-covariate {.fn mi} model.",
      "i" = "The masked/imputed cells' linear predictor is not simply {.code X_fix \\%*\\% b_fix}, which {.code se.fit} assumes."
    ), class = "gllvmTMB_predict_se_mi_unsupported")
  }
  if (isTRUE(object$REML)) {
    cli::cli_abort(c(
      "{.code se.fit = TRUE} is not yet supported for {.arg REML = TRUE} fits.",
      "i" = "REML integrates {.field b_fix} into TMB's random vector, so it never appears in {.code sd_report$par.fixed} and {.code .gllvmTMB_predict_se_link()} cannot read a {.field b_fix} covariance block for it.",
      ">" = "Refit with {.code REML = FALSE} to get {.code se.fit}."
    ), class = "gllvmTMB_predict_se_reml_unsupported")
  }
  if (is.null(object$sd_report)) {
    cli::cli_abort(c(
      "{.code se.fit = TRUE} requires the fit's TMB {.fn sdreport}.",
      "i" = "This fit has no {.field sd_report} ({.code gllvmTMBcontrol(se = FALSE)}, or {.fn sdreport} failed at fitting time).",
      ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)} (the default)."
    ), class = "gllvmTMB_predict_se_no_sdreport")
  }
  invisible(TRUE)
}

## Conditional (fixed-effect-only) delta-method standard error of the
## training-row linear predictor. `eta_fix = X_fix %*% b_fix` is exactly
## linear in `b_fix` (src/gllvmTMB.cpp:848 `eta_fix`), and every
## random-effect contribution to `eta` is held FIXED at its predicted
## (conditional-mode) value -- so d(eta)/d(b_fix) is exactly the free-column
## design matrix `X_fix` and d(eta)/d(everything else) is 0. No extra
## `sdreport()` call or numerical Jacobian is needed: `fit$sd_report$cov.fixed`
## already carries Cov(b_fix) from the one production `sdreport()` call
## (R/fit-multi.R). This propagates ONLY fixed-effect (Wald) uncertainty --
## random-effect uncertainty is NOT included. Including it would need the
## joint fixed + random precision (`TMB::sdreport(obj, getJointPrecision =
## TRUE)`), which this fit's `sdreport()` does not compute
## (`getJointPrecision = FALSE`, R/fit-multi.R) and which this function does
## not attempt.
.gllvmTMB_predict_se_link <- function(fit) {
  X_fix <- fit$X_fix
  n_obs <- if (!is.null(X_fix)) nrow(X_fix) else length(fit$report$eta)
  status <- .gllvmTMB_xcoef_status(fit)
  free <- status != "fixed"
  if (is.null(X_fix) || !any(free)) {
    return(rep(0, n_obs))
  }
  sd_rep <- fit$sd_report
  if (!isTRUE(sd_rep$pdHess)) {
    cli::cli_warn(c(
      "Fit's Hessian is not positive-definite at the optimum.",
      "i" = "Returning {.code NA} standard errors -- Wald inference is unavailable for this fit."
    ))
    return(rep(NA_real_, n_obs))
  }
  par_names <- names(sd_rep$par.fixed)
  idx <- which(par_names == "b_fix")
  if (length(idx) != sum(free)) {
    cli::cli_abort(c(
      "Could not align the {.field b_fix} block in {.code sd_report$par.fixed} with the free fixed-effect columns.",
      "i" = "Expected {sum(free)} free {.field b_fix} entries; found {length(idx)}.",
      "i" = "This usually means {.field sd_report} is stale relative to {.field tmb_obj}; refit and retry."
    ), class = "gllvmTMB_predict_se_block_mismatch")
  }
  V <- sd_rep$cov.fixed[idx, idx, drop = FALSE]
  Xf <- X_fix[, free, drop = FALSE]
  var_eta <- rowSums((Xf %*% V) * Xf)
  sqrt(pmax(var_eta, 0))
}

## Ordinary intercept-only SPDE fits whose linear predictor at a new
## in-hull coordinate is a linear functional of parameters in the joint
## precision: eta = x'b + A_new omega (per-trait fields) and/or
## Lambda_spde * (A_new omega_lv). Other random-effect tiers, slope
## engines, AGHQ, and rho-attenuated spatial sources stay refused.
.gllvmTMB_predict_spde_map_se_supported <- function(object) {
  if (!isTRUE(object$use$spde)) {
    return(FALSE)
  }
  if (isTRUE(object$temporal$active) || isTRUE(object$aghq$used)) {
    return(FALSE)
  }
  if (!is.null(object$source_strength) &&
        identical(object$source_strength$source, "spatial")) {
    return(FALSE)
  }
  td <- object$tmb_data
  if (!is.list(td)) {
    return(FALSE)
  }
  ## Active tiers are the template `use_*` switches, not `fit$use` mode
  ## descriptors. Any switch other than intercept-only `use_spde` is a
  ## different regime (Design 129 B/C) and stays refused.
  flags <- setdiff(grep("^use_", names(td), value = TRUE), c("use_aghq", "use_spde"))
  is_on <- vapply(flags, function(n) {
    v <- td[[n]]
    length(v) == 1L && !is.na(v) && isTRUE(as.integer(v) == 1L)
  }, logical(1))
  if (any(is_on)) {
    return(FALSE)
  }
  TRUE
}

## Joint-precision delta-method SE of the SPDE linear predictor at
## `newdata` rows. kappa, tau, and dispersion enter as plug-ins, matching
## Design 129 regime A. Coverage of this quantity has not been measured.
.gllvmTMB_predict_se_newdata_spde <- function(object, nd, X_new) {
  n <- nrow(nd)
  se <- rep(NA_real_, n)
  if (n < 1L) {
    return(se)
  }
  if (!isTRUE(object$sd_report$pdHess)) {
    cli::cli_warn(c(
      "Fit's Hessian is not positive-definite at the optimum.",
      "i" = "Returning {.code NA} standard errors -- Wald inference is unavailable for this fit."
    ))
    return(se)
  }

  A <- .gllvmTMB_spde_newdata_projector(object, nd)
  if (is.null(A)) {
    cli::cli_abort(c(
      "Random-effect-aware prediction standard errors need mesh coordinates in {.arg newdata}.",
      ">" = "Supply the fitted coordinate columns used by {.fn make_mesh}."
    ), class = "gllvmTMB_predict_se_newdata_coords_missing")
  }

  sdr_joint <- .gllvmTMB_sdreport_loading_ridge(
    object$tmb_obj, object$opt$par,
    object$aghq$ridge_tau %||% Inf, getJointPrecision = TRUE
  )
  Q <- sdr_joint$jointPrecision
  if (is.null(Q)) {
    cli::cli_abort(c(
      "Random-effect-aware {.code se.fit} requires a joint precision from {.fn sdreport}.",
      "i" = "{.fn TMB::sdreport} did not return a {.field jointPrecision} block for this fit.",
      ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)} and retry."
    ), class = "gllvmTMB_predict_se_joint_precision_unavailable")
  }
  par_names <- rownames(Q)
  if (is.null(par_names)) {
    par_names <- names(object$tmb_obj$env$last.par.best)
  }

  status <- .gllvmTMB_xcoef_status(object)
  free <- status != "fixed"
  train_cols <- object$X_fix_names %||% character(0)
  bfix_pos <- which(par_names == "b_fix")
  if (length(bfix_pos) != sum(free)) {
    cli::cli_abort(c(
      "Could not align the {.field b_fix} block in the joint precision with the free fixed-effect columns.",
      "i" = "Expected {sum(free)} free {.field b_fix} entries; found {length(bfix_pos)}.",
      ">" = "Refit the model; do not attach an {.field sd_report} from another fit."
    ), class = "gllvmTMB_predict_se_joint_block_mismatch")
  }

  trait_col <- object$trait_col %||% "trait"
  if (!trait_col %in% names(nd)) {
    cli::cli_abort(c(
      "Random-effect-aware prediction standard errors need the fitted trait column in {.arg newdata}.",
      ">" = "Add {.field {trait_col}} to {.arg newdata} with the training levels."
    ), class = "gllvmTMB_predict_se_newdata_trait_missing")
  }
  tr_id <- as.integer(nd[[trait_col]])
  n_mesh <- ncol(A)
  n_traits <- object$n_traits
  lv_k <- as.integer(object$tmb_data$spde_lv_k %||% 0L)
  lv_unique <- as.integer(object$tmb_data$spde_lv_unique %||% 0L)

  W <- Matrix::Matrix(0, nrow = length(par_names), ncol = n, sparse = TRUE)
  if (length(bfix_pos) && length(train_cols)) {
    Xf <- as.matrix(X_new[, train_cols, drop = FALSE][, free, drop = FALSE])
    W[bfix_pos, ] <- t(Xf)
  }

  par <- object$tmb_obj$env$last.par.best
  if (lv_k == 0L || lv_unique == 1L) {
    omega_pos <- which(par_names == "omega_spde")
    if (length(omega_pos) != n_mesh * n_traits) {
      cli::cli_abort(c(
        "Could not align the {.field omega_spde} block in the joint precision.",
        "i" = "Expected {n_mesh * n_traits} mesh-by-trait field entries; found {length(omega_pos)}.",
        ">" = "Refit the spatial model and retry {.code se.fit = TRUE}."
      ), class = "gllvmTMB_predict_se_joint_block_mismatch")
    }
    omega_mat <- matrix(omega_pos, nrow = n_mesh, ncol = n_traits)
    A_dense <- as.matrix(A)
    for (i in seq_len(n)) {
      t1 <- tr_id[i]
      if (is.na(t1) || t1 < 1L || t1 > n_traits) next
      W[omega_mat[, t1], i] <- W[omega_mat[, t1], i] + A_dense[i, ]
    }
  }
  if (lv_k > 0L) {
    omega_lv_pos <- which(par_names == "omega_spde_lv")
    theta_pos <- which(par_names == "theta_rr_spde_lv")
    expected_theta <- n_traits * lv_k - (lv_k * (lv_k - 1L)) %/% 2L
    if (length(omega_lv_pos) != n_mesh * lv_k) {
      cli::cli_abort(c(
        "Could not align the {.field omega_spde_lv} block in the joint precision.",
        "i" = "Expected {n_mesh * lv_k} shared-field entries; found {length(omega_lv_pos)}.",
        ">" = "Refit the spatial model and retry {.code se.fit = TRUE}."
      ), class = "gllvmTMB_predict_se_joint_block_mismatch")
    }
    if (length(theta_pos) != expected_theta) {
      cli::cli_abort(c(
        "Could not align the {.field theta_rr_spde_lv} block in the joint precision.",
        "i" = "Expected {expected_theta} free spatial loading entries; found {length(theta_pos)}.",
        ">" = "Refit the spatial model and retry {.code se.fit = TRUE}."
      ), class = "gllvmTMB_predict_se_joint_block_mismatch")
    }
    Lambda <- as.matrix(object$report$Lambda_spde)
    theta_map <- .gllvmTMB_rr_loading_theta_positions(n_traits, lv_k)
    omega_lv <- matrix(
      par[names(par) == "omega_spde_lv"], nrow = n_mesh, ncol = lv_k
    )
    A_lv <- as.matrix(A %*% omega_lv)
    omega_lv_mat <- matrix(omega_lv_pos, nrow = n_mesh, ncol = lv_k)
    A_dense <- as.matrix(A)
    for (i in seq_len(n)) {
      t1 <- tr_id[i]
      if (is.na(t1) || t1 < 1L || t1 > n_traits) next
      for (k in seq_len(lv_k)) {
        W[omega_lv_mat[, k], i] <- W[omega_lv_mat[, k], i] +
          Lambda[t1, k] * A_dense[i, ]
        packed <- theta_map[t1, k]
        if (!is.na(packed)) {
          W[theta_pos[packed], i] <- W[theta_pos[packed], i] + A_lv[i, k]
        }
      }
    }
  }

  solved <- tryCatch(
    Matrix::solve(Q, W),
    error = function(e) {
      cli::cli_abort(c(
        "The joint-precision solve for map standard errors failed.",
        "x" = conditionMessage(e),
        ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)} and retry, or use {.code se.fit = FALSE}."
      ), class = "gllvmTMB_predict_se_joint_precision_unavailable")
    }
  )
  var_eta <- as.numeric(Matrix::colSums(W * solved))
  ok <- is.finite(var_eta) & !is.na(tr_id)
  se[ok] <- sqrt(pmax(var_eta[ok], 0))
  se
}

## Map internal flag names to user-facing printed labels.
##
## NOTE: phylo_unique (LEGACY-alone path), spatial_scalar, and spatial_latent
## are sub-flavours of phylo_rr / spde respectively (same engine, different
## parameterisation). When phylo_unique co-occurs with phylo_latent, it
## populates a separate `phylo_diag` engine slot (paired phylo decomposition); both
## phylo_rr and phylo_diag are printed as their respective canonical
## keywords.
##
## The printed label uses the canonical-keyword name. Diagonal terms print as
## their canonical `indep` spelling regardless of whether the user wrote the
## deprecated `unique()` / `*_unique()` form (same engine). Resolution happens
## in .resolve_covstruct_labels() below, which inspects the sub-flags
## (`phylo_unique`, `spatial_scalar`, `spatial_latent`) before mapping the
## engine flag (`phylo_rr`, `spde`, `phylo_diag`) to a label.
.covstruct_label <- function(name, cluster_col = NULL) {
  ## `cluster_col` (when supplied) tunes the cluster-tier label so the
  ## printed name reflects the user's third-slot column (e.g.
  ## `indep_population` instead of `indep_species` when
  ## `cluster = "population"`).
  ## Stage 4 of dev/design/02-sigma-naming.md (2026-05-08): the
  ## printed labels now use the canonical user-facing names that match
  ## the gllvmTMB() argument vocabulary (`unit`, `unit_obs`, `cluster`).
  ## Old labels (`unique_B`, `latent_W`, `indep_B`, etc.) are gone.
  ## NEWS.md flags this as a user-visible string change.
  switch(
    name,
    rr_B = "latent_unit",
    diag_B = "indep_unit",
    rr_W = "latent_unit_obs",
    diag_W = "indep_unit_obs",
    diag_species = paste0(
      "indep_",
      if (!is.null(cluster_col)) cluster_col else "species"
    ),
    phylo_rr = "phylo_latent",
    phylo_diag = "phylo_indep",
    phylo_unique = "phylo_indep",
    spde = "spatial_indep",
    spatial_scalar = "spatial_scalar",
    spatial_latent = "spatial_latent",
    ## "indep" mode (quartet): marginal-only canonical keywords -- the
    ## canonical printed form for every diagonal term, including fits that
    ## used the deprecated unique() / *_unique() spelling (same engine).
    indep_B = "indep_unit",
    indep_W = "indep_unit_obs",
    indep_cluster = paste0(
      "indep_",
      if (!is.null(cluster_col)) cluster_col else "species"
    ),
    phylo_indep = "phylo_indep",
    spatial_indep = "spatial_indep",
    ## "dep" quartet: full-unstructured canonical keywords. Same engine
    ## path as latent(d = n_traits) / phylo_latent(d = n_traits) /
    ## spatial_latent(d = n_traits) standalone; the label dispatch
    ## surfaces the dep form when the user wrote it.
    dep_B = "dep_unit",
    dep_W = "dep_unit_obs",
    dep_cluster = paste0(
      "dep_",
      if (!is.null(cluster_col)) cluster_col else "species"
    ),
    phylo_dep = "phylo_dep",
    spatial_dep = "spatial_dep",
    name # fallback: print as-is (covers phylo, propto, equalto, etc.)
  )
}

## Resolve which of phylo_rr / phylo_unique (resp. spde / spatial_scalar /
## spatial_latent) is active and return the user-facing label list. The
## fit's `use` list carries both the engine flag (phylo_rr / spde) AND a
## sub-flag (phylo_unique / spatial_scalar / spatial_latent) when the user
## wrote the canonical keyword. Called by print() and print.summary() so
## both honour the printed name. Optional `cluster_col` overrides the
## printed third-slot label so non-`"species"` cluster columns (e.g.
## `"population"`) read naturally.
.resolve_covstruct_labels <- function(use, cluster_col = NULL) {
  ## Drop sub-flags from the engine list -- they're not engine slots,
  ## they only carry the keyword flavour.
  sub_flags <- c("phylo_unique", "spatial_scalar", "spatial_latent")
  engine_flags <- setdiff(names(use), sub_flags)
  active <- vapply(engine_flags, function(nm) isTRUE(use[[nm]]), logical(1L))
  used <- engine_flags[active]
  ## A latent() term carries its diagonal Psi in the same tier's diag slot, so
  ## the diagonal flag is not a second user-written term (#1580).
  if ("rr_B" %in% used) used <- setdiff(used, "diag_B")
  if ("rr_W" %in% used) used <- setdiff(used, "diag_W")
  ## Translate each engine flag to its label, swapping in the canonical
  ## sub-flavour name when it applies.
  labs <- vapply(
    used,
    function(nm) {
      if (identical(nm, "phylo_rr") && isTRUE(use$phylo_unique)) {
        return(.covstruct_label("phylo_unique"))
      }
      if (identical(nm, "spde") && isTRUE(use$spatial_scalar)) {
        return(.covstruct_label("spatial_scalar"))
      }
      if (identical(nm, "spde") && isTRUE(use$spatial_latent)) {
        return(.covstruct_label("spatial_latent"))
      }
      .covstruct_label(nm, cluster_col = cluster_col)
    },
    character(1L)
  )
  ## Several engine flags can map to one printed keyword (diag_B and
  ## indep_B are both `indep_unit`): print each label once.
  labs[!duplicated(labs)]
}

#' Methods on a fitted gllvmTMB model
#'
#' Standard model-object accessors for a multivariate fit returned by
#' [gllvmTMB()], whether the call started from wide `traits(...)` data
#' or already-stacked long data. Internally the fit has class
#' `gllvmTMB_multi`, which is what these S3 methods dispatch on, but
#' you call `print(fit)` and `summary(fit)` as usual. Likelihood and inference
#' accessors depend on the estimator, as described below.
#'
#' * For ML fits, `print()` shows the active covstructs, the number of fixed
#'   effects, and the converged log-likelihood.
#' * For ML fits, `summary()` adds a fixed-effects table with SEs, the global and
#'   local trait correlation matrices, per-trait ICCs,
#'   and global / local communalities.
#' * For predictor-informed `latent(..., lv = ~ x)` fits, `summary()` also
#'   returns `lv_effects`, with `axis_effect` and `trait_effect` tables from
#'   [extract_lv_effects()]. Printed raw-axis coefficients depend on axis
#'   orientation; trait effects are on the response link scale. Unavailable
#'   uncertainty is labelled, and experimental Wald output does not establish
#'   interval coverage. MSPL and non-unit likelihood weights withhold this
#'   block's inference with an explicit reason.
#' * For an unpenalised native-Laplace ML fit, `logLik()` is the converged
#'   maximum with `df = length(opt$par)` and `nobs` equal to the number of
#'   likelihood-contributing response cells. AGHQ has a distinct integration
#'   objective; a loading ridge is penalised MAP; and non-unit likelihood
#'   weights define an estimating objective. Ordinary likelihood comparison is
#'   unavailable on each of those restricted surfaces.
#' * `logLik()`, and so `AIC()`, `BIC()` and `deviance()`, warns (class
#'   `gllvmTMB_logLik_not_converged`) when `fit$fit_health$convergence_status`
#'   is not `"converged"`. The value is still returned.
#' * For non-Gaussian and mixed-family fits, the native-Laplace `logLik()` is
#'   a Laplace *approximation* to the marginal log-likelihood, not the exact
#'   value. Its error can be tens to hundreds of log-likelihood units, and it
#'   changes with the latent rank `d`, the number of groups `K` and the
#'   family. AIC/BIC differences across `d`, `K` or families can therefore
#'   reflect approximation error rather than fit; check the leading candidates
#'   with an AGHQ / Laplace-accuracy audit before choosing between them.
#' * For `estimator = "mspl"`, `print()` and `summary()` identify the
#'   experimental softly penalised Laplace point estimator and show the
#'   unpenalised Laplace value at that point only as provenance. `logLik()`,
#'   AIC, BIC, likelihood-ratio tests, standard errors, intervals, and profiles
#'   fail closed because the point is not the ordinary likelihood maximum and
#'   repeated-sampling inference is not calibrated.
#'
#' @param x,object,formula A fit returned by [gllvmTMB()]. `model.frame()`
#'   names this argument `formula`, as its generic does.
#' @param digits Decimal digits in the printed summary. Default 3.
#' @param ... Passed on by `model.frame()` and `model.matrix()`; otherwise
#'   unused.
#' @name gllvmTMB_multi-methods
#' @export
print.gllvmTMB_multi <- function(x, ...) {
  cat("Stacked-trait gllvmTMB fit\n")
  .structured_rho_print(x$source_strength)
  unit_label <- if (!is.null(x$unit_col)) x$unit_col else "sites"
  ## B-tier line: always show (there is always a B-tier grouping for the unit)
  dim_line <- sprintf(
    "  Traits = %d, %s = %d",
    x$n_traits,
    unit_label,
    x$n_sites
  )
  ## W-tier line: only append when a W-tier covstruct (rr_W or diag_W) is active.
  ## For 1-level morphometric / simulation fits with no within-unit replication,
  ## species = 1, site_species = N are artefacts of the default data layout and
  ## carry no meaning for the user.
  has_W <- isTRUE(x$use$rr_W) || isTRUE(x$use$diag_W)
  if (has_W) {
    obs_label <- if (!is.null(x$unit_obs_col)) {
      x$unit_obs_col
    } else {
      "site_species"
    }
    dim_line <- paste0(
      dim_line,
      sprintf(", %s = %d", obs_label, x$n_site_species)
    )
  }
  cat(dim_line, "\n")
  cluster_col <- x$cluster_col %||% x$species_col
  used_labels <- .resolve_covstruct_labels(x$use, cluster_col = cluster_col)
  if (length(used_labels)) {
    cat("  Covstructs:", paste(used_labels, collapse = ", "), "\n")
  }
  ## Fixed-effects line. In a mixed-family fit (more than one distinct
  ## family across traits) we annotate the count with the per-trait link
  ## table, so the reader can tell that e.g. trait_1 estimates are on the
  ## probit scale while trait_2 estimates are on the log scale. For
  ## single-family fits the scale is implicit; we suppress the
  ## annotation to avoid clutter.
  fids_x <- x$tmb_data$family_id_vec
  multi_family <- !is.null(fids_x) && length(unique(fids_x)) > 1L
  cat(sprintf("  Fixed effects (b_fix): %d\n", length(x$X_fix_names)))
  if (multi_family) {
    per_trait_link <- .per_trait_link(x)
    cat("  Per-trait link (mixed-family fit):\n")
    link_show <- data.frame(
      trait = names(per_trait_link),
      link = unname(per_trait_link),
      stringsAsFactors = FALSE
    )
    print(link_show, row.names = FALSE)
  }
  if (!is.null(x$opt)) {
    estimator <- x$estimator %||% if (isTRUE(x$REML)) "REML" else "ML"
    if (.gllvmTMB_is_mspl(x)) {
      cat("  Estimator: MSPL (experimental)\n")
      cat("  Objective: softly penalised Laplace likelihood\n")
      cat(sprintf(
        "  Unpenalised log L at estimate = %.3f   convergence = %d   engine = Laplace\n",
        x$mspl$unpenalized_loglik_at_estimate,
        x$opt$convergence
      ))
      cat("  Inference: point estimates only; repeated-sampling uncertainty is not yet calibrated.\n")
    } else {
      weighted <- isTRUE(x$likelihood_weights$active)
      penalised <- !is.null(x$fixed_effect_priors) ||
        !is.null(x$kernel_psi_sd_prior) ||
        !is.null(x$residual_sd_prior) || isTRUE(x$aghq$penalised)
      objective_label <- if (weighted) {
        "Weighted objective (-value)"
      } else if (penalised) {
        "Unpenalised log L at MAP point"
      } else {
        paste(estimator, "log L")
      }
      cat(sprintf(
        "  %s = %.3f   convergence = %d   engine = %s\n",
        objective_label,
        if (penalised) -(x$objective_components$likelihood_nll %||% NA_real_) else -x$opt$objective,
        x$opt$convergence,
        .aghq_engine_label(x)
      ))
      if (weighted) {
        cat("  Note: ordinary Wald and likelihood-based inference is not validated for non-unit likelihood weights.\n")
      } else if (penalised) {
        cat("  Note: parameters are a penalised MAP point; ordinary AIC, BIC, and likelihood-ratio interpretations do not apply.\n")
        if (!is.null(x$fixed_effect_priors) || !is.null(x$kernel_psi_sd_prior) ||
            !is.null(x$residual_sd_prior)) cat("  Covariance: local approximate posterior curvature, not calibrated sampling uncertainty.\n")
      }
    }
  }
  ## Rotation advisory note (only if any of B / W / phy is unconstrained
  ## with rank > 1)
  rot <- x$needs_rotation_advice
  if (!is.null(rot) && any(unlist(rot, use.names = FALSE))) {
    flagged <- names(rot)[unlist(rot, use.names = FALSE)]
    cat(sprintf(
      "  Note: Lambda_%s identified up to rotation (use suggest_lambda_constraint() or rotate_loadings()).\n",
      paste(flagged, collapse = "/")
    ))
  }
  ## ordinal_probit / ordinal_logit cutpoints, when at least one trait uses
  ## fid 14 or fid 20.
  fids_x <- x$tmb_data$family_id_vec
  if (!is.null(fids_x) && any(fids_x %in% c(14L, 20L))) {
    ## quiet = TRUE: these callers show cutpoint ESTIMATES only, with no
    ## `tau_se` column, so the missing-standard-error note would explain a
    ## column the reader is not looking at.
    cuts <- tryCatch(extract_cutpoints(x, quiet = TRUE), error = function(e) NULL)
    if (!is.null(cuts) && nrow(cuts) > 0L) {
      cat("  Cutpoints (ordinal_probit/ordinal_logit, tau_1 = 0 fixed):\n")
      cuts_show <- cuts[,
        c("trait", "cutpoint_label", "tau_estimate"),
        drop = FALSE
      ]
      cuts_show$tau_estimate <- round(cuts_show$tau_estimate, 3)
      print(cuts_show, row.names = FALSE)
    }
  }
  conv <- x$opt$convergence
  if (length(conv) == 1L && !is.na(conv) && conv != 0L) {
    cat(
      "  The optimiser did not converge cleanly: gllvmTMB_diagnose(fit) ",
      "shows which checks failed and why.\n",
      sep = ""
    )
  }
  cat(
    "  Run gllvmTMB_diagnose(fit) for a full health check, or summary(fit) for parameter estimates.\n"
  )
  invisible(x)
}

## Evaluate `expr`, holding back its messages, then re-signal each distinct
## message once, in first-seen order.
.summary_unique_messages <- function(expr) {
  held <- list()
  withCallingHandlers(
    expr,
    message = function(m) {
      held[[length(held) + 1L]] <<- m
      invokeRestart("muffleMessage")
    }
  )
  text <- vapply(held, conditionMessage, character(1))
  for (m in held[!duplicated(text)]) message(m)
  invisible(NULL)
}

#' @rdname gllvmTMB_multi-methods
#' @export
summary.gllvmTMB_multi <- function(object, ...) {
  out <- list()
  out$header <- list(
    n_traits = object$n_traits,
    n_sites = object$n_sites,
    n_species = object$n_species,
    n_site_species = object$n_site_species,
    use = object$use,
    unit_col = object$unit_col,
    unit_obs_col = object$unit_obs_col,
    cluster_col = object$cluster_col %||% object$species_col,
    estimator = object$estimator %||% if (isTRUE(object$REML)) "REML" else "ML",
    logLik = if (.gllvmTMB_is_mspl(object)) {
      object$mspl$unpenalized_loglik_at_estimate
    } else if ((!is.null(object$fixed_effect_priors) ||
                !is.null(object$kernel_psi_sd_prior) ||
                !is.null(object$residual_sd_prior) ||
                isTRUE(object$aghq$penalised)) &&
               !isTRUE(object$likelihood_weights$active)) {
      tryCatch(
        as.numeric(suppressWarnings(stats::logLik(object))),
        gllvmTMB_penalised_logLik_unavailable = function(e) NA_real_
      )
    } else {
      -object$opt$objective
    },
    objective_label = if (isTRUE(object$likelihood_weights$active)) {
      "Weighted objective (-value)"
    } else if (!is.null(object$fixed_effect_priors) ||
               !is.null(object$kernel_psi_sd_prior) ||
               !is.null(object$residual_sd_prior) ||
               isTRUE(object$aghq$penalised)) {
      "Unpenalised log L at MAP point"
    } else {
      paste(object$estimator %||% if (isTRUE(object$REML)) "REML" else "ML", "log L")
    },
    weighted_objective = isTRUE(object$likelihood_weights$active),
    penalised = !is.null(object$fixed_effect_priors) ||
      !is.null(object$kernel_psi_sd_prior) ||
      !is.null(object$residual_sd_prior) || isTRUE(object$aghq$penalised),
    fixed_effect_prior = !is.null(object$fixed_effect_priors),
    kernel_psi_sd_prior = !is.null(object$kernel_psi_sd_prior),
    convergence = object$opt$convergence,
    engine = .aghq_engine_label(object),
    mspl = .gllvmTMB_is_mspl(object),
    objective = if (.gllvmTMB_is_mspl(object)) object$mspl$objective else "likelihood"
  )
  if (!is.null(object$residual_sd_prior)) {
    out$header$residual_sd_prior <- TRUE
  }
  if (.gllvmTMB_is_mspl(object)) {
    out$estimation <- object$mspl[c(
      "objective", "penalized_nll", "unpenalized_nll_at_estimate",
      "total_penalty_nll", "c_n", "p_free", "N_eff", "scope", "penalty"
    )]
    out$inference <- object$mspl$inference
  }

  ## Fixed effects with SE
  df <- .gllvmTMB_b_fix_table(object)
  if (nrow(df) > 0L) {
    ## Mixed-family fits get a `link` column so each row's scale is
    ## explicit (probit / log / identity / logit / ...). Single-family
    ## fits suppress the column to avoid clutter.
    fids_obj <- object$tmb_data$family_id_vec
    if (!is.null(fids_obj) && length(unique(fids_obj)) > 1L) {
      df$link <- .per_fixef_link(object)[seq_len(nrow(df))]
    }
    if (isTRUE(object$likelihood_weights$active)) {
      df$Std.Err[] <- NA_real_
    } else if (!is.null(.gllvmTMB_wald_unusable_reason(object))) {
      df$Std.Err[] <- NA_real_
      ## A missing sd_report is reported in `se_status` only; MSPL fits
      ## print their own note.
      if (!is.null(object$sd_report) && !.gllvmTMB_is_mspl(object)) {
        .fixef_warn_nonpd_hessian()
      }
    }
    out$fixef <- df
  }
  ## Predictor-informed score means are a separate coefficient block from
  ## b_fix. Reuse the extractor's uncertainty checks, without crossing the
  ## weighted-objective or experimental MSPL inference boundaries.
  if (isTRUE(object$use$lv_B)) {
    if (.gllvmTMB_is_mspl(object) || isTRUE(object$likelihood_weights$active)) {
      out$lv_effects <- list(
        status = "withheld_unsupported_inference",
        reason = "LV-effect extraction is not supported for MSPL or non-unit likelihood weights"
      )
    } else {
      out$lv_effects <- list(
        axis_effect = extract_lv_effects(object, type = "axis_effect"),
        trait_effect = extract_lv_effects(object, type = "trait_effect")
      )
      # The admitted fixed-effect design is constant within each trait.
      # Evaluate that design to accommodate both indicator and contrast coding.
      traits <- unique(out$lv_effects$trait_effect$trait)
      rows <- match(traits, object$data[[object$trait_col]])
      if (nrow(df) > 0L && !is.null(object$X_fix) && !anyNA(rows)) {
        baseline <- object$X_fix[rows, , drop = FALSE] %*% df$Estimate
        out$lv_effects$trait_intercept <- setNames(as.numeric(baseline), traits)
      }
    }
  }
  ## These five extractors call extract_Sigma() on the same tiers, so a
  ## note such as "Sigma_unit is latent-only" would print once per call.
  ## Show each distinct note once (#1580).
  .summary_unique_messages({
    out$Sigma_B <- .extract_Sigma_legacy_payload(object, level = "unit")
    out$Sigma_W <- .extract_Sigma_legacy_payload(object, level = "unit_obs")
    out$ICC_site <- extract_ICC_site(object)
    out$communality_B <- extract_communality(object, "unit")
    out$communality_W <- extract_communality(object, "unit_obs")
  })

  ## Missing-response accounting (design 59 sec.4b). Surface the original-row +
  ## response-pattern counts from fit$missing_data, but only when there is
  ## actually missing-response structure to report -- a complete-data fit (no
  ## dropped or masked responses) gets no $missing block, so the default
  ## summary is unchanged for non-missing fits.
  md <- object$missing_data
  if (!is.null(md) && !is.null(md$counts)) {
    n_missing <- md$counts$n_missing_response %||% 0L
    n_dropped <- md$counts$n_dropped %||% 0L
    if (n_missing > 0L || n_dropped > 0L) {
      out$missing <- list(
        response = md$response,
        counts = md$counts,
        slice = md$slice
      )
    }
  }

  ## Why the `Std.Err` column is empty, if it is. Unlike `confint()`, a summary
  ## without standard errors is still worth printing -- the point estimates are
  ## the package's supported claim -- so this reports rather than aborts. But it
  ## must REPORT: a column of bare NAs reads as "the standard error is unknown"
  ## when the truth is "nobody computed one." (D-33.)
  ## Two ways to have no usable standard errors, and they are different facts:
  ## none were COMPUTED (se = FALSE / sdreport failed), or they were computed
  ## and came back non-finite -- the signature of a Hessian that is not
  ## positive-definite. Reporting only the first would leave the second as a
  ## column of bare NaN, which is the same defect one level down.
  out$se_status <- if (isTRUE(object$likelihood_weights$active)) {
    list(
      available = FALSE,
      reason = "ordinary Wald uncertainty is not validated for non-unit likelihood weights",
      weighted_objective = TRUE
    )
  } else if (is.null(object$sd_report)) {
    list(
      available = FALSE,
      reason = object$sdreport_error %||% "no sd_report on this fit"
    )
  } else if (!is.null(wald_bad <- .gllvmTMB_wald_unusable_reason(object))) {
    ## sd_report exists here, so the only reason left is pdHess = FALSE.
    list(
      available = FALSE,
      reason = paste(
        "the Hessian is not positive-definite (pdHess = FALSE),",
        "so standard errors are not reliable"
      ),
      wald_unusable = wald_bad,
      non_finite = TRUE
    )
  } else if (!is.null(out$fixef) && nrow(out$fixef) > 0L &&
             !any(is.finite(out$fixef$Std.Err))) {
    ## Every one non-finite, not merely some: a single NA is the legitimate
    ## mapped-out-coefficient case and must not trip this.
    list(
      available = FALSE,
      reason = paste(
        "standard errors were computed but are all non-finite,",
        "which usually means the Hessian is not positive-definite"
      ),
      non_finite = TRUE
    )
  } else {
    list(available = TRUE, reason = NULL)
  }
  ## Where standard_errors() would refuse, the summary must not point to it.
  if (isFALSE(out$se_status$available)) {
    out$se_status$refused <- .gllvmTMB_standard_errors_refused(object)
    out$se_status$advice <- .gllvmTMB_no_standard_errors_advice(object)
  }

  if (!is.null(object$source_strength)) out$source_strength <- .structured_rho_metadata(object)
  class(out) <- "summary.gllvmTMB_multi"
  out
}

#' @rdname gllvmTMB_multi-methods
#' @export
print.summary.gllvmTMB_multi <- function(x, digits = 3, ...) {
  .structured_rho_print(x$source_strength)
  ## Header block: dimensions, covstructs, optimiser convergence.
  with(x$header, {
    cat("Stacked-trait gllvmTMB summary\n")
    unit_label <- if (!is.null(unit_col)) unit_col else "sites"
    dim_line <- sprintf("  Traits = %d, %s = %d", n_traits, unit_label, n_sites)
    has_W <- isTRUE(use$rr_W) || isTRUE(use$diag_W)
    if (has_W) {
      obs_label <- if (!is.null(unit_obs_col)) unit_obs_col else "site_species"
      dim_line <- paste0(
        dim_line,
        sprintf(", %s = %d", obs_label, n_site_species)
      )
    }
    cat(dim_line, "\n")
    used_labels <- .resolve_covstruct_labels(use, cluster_col = cluster_col)
    if (length(used_labels)) {
      cat("  Covstructs:", paste(used_labels, collapse = ", "), "\n")
    }
    if (isTRUE(mspl)) {
      cat("  Estimator: MSPL (experimental)\n")
      cat("  Objective: softly penalised Laplace likelihood\n")
      cat(sprintf(
        "  Unpenalised log L at estimate = %.3f   convergence = %d   engine = Laplace\n",
        logLik,
        convergence
      ))
    } else {
      ## Match print.gllvmTMB_multi(): penalised MAP fits report the
      ## unpenalised likelihood at the ridge optimum, not "ML log L".
      objective_label <- x$header$objective_label
      cat(sprintf(
        "  %s = %.3f   convergence = %d   engine = %s\n",
        objective_label,
        logLik,
        convergence,
        engine
      ))
      if (weighted_objective) {
        cat("  Note: ordinary Wald and likelihood-based inference is not validated for non-unit likelihood weights.\n")
      } else if (penalised) {
        cat("  Note: parameters are a penalised MAP point; ordinary AIC, BIC, and likelihood-ratio interpretations do not apply.\n")
        if (!is.finite(logLik)) {
          cat("  Log L is unavailable: this stored fit has no retained unpenalised likelihood or usable TMB objective. Refit to obtain it.\n")
        }
        if (isTRUE(x$header$fixed_effect_prior)) cat("  Covariance: local approximate posterior curvature, not calibrated sampling uncertainty.\n")
      }
    }
  })

  ## Fixed-effects table — one row per term, named. For mixed-family
  ## fits, append a `link` column so the reader can tell which trait's
  ## coefficient is on which scale (identity / probit / log / logit / ...).
  if (!is.null(x$fixef)) {
    cat("\nFixed effects:\n")
    ftab <- x$fixef
    rownames(ftab) <- ftab$term
    cols <- c("Estimate", "Std.Err")
    if ("status" %in% names(ftab) && any(ftab$status == "fixed")) {
      cols <- c(cols, "status")
    }
    if ("link" %in% names(ftab)) {
      cols <- c(cols, "link")
    }
    ## Round numeric columns only.
    tbl <- ftab[, cols, drop = FALSE]
    tbl$Estimate <- round(tbl$Estimate, digits)
    tbl$Std.Err <- round(tbl$Std.Err, digits)
    print(tbl)

    ## Say why the column is empty, rather than leaving a wall of NAs to be
    ## read as a computed result. The two causes need DIFFERENT advice:
    ## standard_errors() fixes "never computed" and does nothing at all for a
    ## non-positive-definite Hessian, where the fit itself is the problem.
    if (isTRUE(x$header$mspl)) {
      cat(
        "\n  Std.Err is withheld: LA-MSPL is an experimental point estimator",
        "\n  and repeated-sampling uncertainty is not yet calibrated.\n",
        sep = ""
      )
    } else if (isFALSE(x$se_status$available)) {
      if (isTRUE(x$se_status$refused)) {
        cat(
          "\n  Std.Err is empty: ", sub("[.]$", "", x$se_status$reason), ".",
          "\n  Standard errors cannot be computed for this fit; the estimates remain usable.",
          if (nzchar(x$se_status$advice)) paste0("\n ", x$se_status$advice), "\n",
          sep = ""
        )
      } else if (isTRUE(x$se_status$non_finite)) {
        cat(
          "\n  Std.Err is empty: ", x$se_status$reason, ".",
          "\n  This is a property of the fit, not a missing step -- ",
          "recomputing will not help.",
          "\n  Diagnose it with:  gllvmTMB_diagnose(fit)\n",
          sep = ""
        )
      } else {
        cat(
          "\n  Std.Err is empty: standard errors were not computed",
          "\n  (", x$se_status$reason, ").",
          "\n  Compute them without refitting:  fit <- standard_errors(fit)\n",
          sep = ""
        )
      }
    }
  }

  if (!is.null(x$lv_effects)) {
    cat("\nPredictor-informed latent-variable effects (unit tier):\n")
    if (!is.null(x$lv_effects$reason)) {
      cat("  ", x$lv_effects$reason, ".\n", sep = "")
    } else {
      print_lv_table <- function(table, labels) {
        tbl <- table[, c(labels, "estimate", "std.error", "uncertainty_status"),
                     drop = FALSE]
        tbl$estimate <- round(tbl$estimate, digits)
        tbl$std.error <- round(tbl$std.error, digits)
        print(tbl, row.names = FALSE)
      }
      cat("  Raw-axis coefficients (axis scale and rotation dependent):\n")
      print_lv_table(x$lv_effects$axis_effect, c("axis", "predictor"))
      cat("\n  Induced trait effects (loading times score coefficient; response link scale):\n")
      trait_effect <- x$lv_effects$trait_effect
      labels <- c("trait", "predictor")
      if (!is.null(x$lv_effects$trait_intercept)) {
        trait_effect$trait_intercept <- round(
          unname(x$lv_effects$trait_intercept[trait_effect$trait]), digits
        )
        labels <- c("trait", "trait_intercept", "predictor")
      }
      print_lv_table(trait_effect, labels)
      posterior <- any(grepl("loading_ridge_posterior_sd", x$lv_effects$axis_effect$uncertainty_status,
                             fixed = TRUE))
      if (posterior) {
        cat("  std.error reports approximate posterior SDs conditional on the loading ridge; sampling interval coverage is not validated.\n")
      } else {
        cat("  Wald standard errors, when available, are experimental; interval coverage is not validated.\n")
      }
      cat("  NA standard errors are explained by uncertainty_status; see extract_lv_effects().\n")
    }
  }

  ## Trait-correlation matrices (B / W tiers); only print if the fit has them.
  if (!is.null(x$Sigma_B)) {
    cat("\nBetween-unit trait correlation (R_B):\n")
    print(round(x$Sigma_B$R_B, digits))
  }
  if (!is.null(x$Sigma_W)) {
    cat("\nWithin-unit trait correlation (R_W):\n")
    print(round(x$Sigma_W$R_W, digits))
  }

  ## Per-trait scalar summaries: ICC, communalities, in one compact frame.
  scalars <- list()
  if (!is.null(x$ICC_site)) {
    scalars$ICC <- x$ICC_site
  }
  if (!is.null(x$communality_B)) {
    scalars$comm_B <- x$communality_B
  }
  if (!is.null(x$communality_W)) {
    scalars$comm_W <- x$communality_W
  }
  if (length(scalars)) {
    cat("\nPer-trait variance summaries:\n")
    n <- max(vapply(scalars, length, 1L))
    pad <- function(v) {
      if (length(v) < n) c(v, rep(NA_real_, n - length(v))) else v
    }
    df <- do.call(cbind, lapply(scalars, pad))
    df <- as.data.frame(round(df, digits))
    rownames(df) <- names(scalars[[1L]])
    print(df)
  }

  ## Missing-response accounting (design 59 sec.4b), shown only when the fit
  ## carries missing-response structure.
  if (!is.null(x$missing)) {
    cn <- x$missing$counts
    cat("\nMissing responses:\n")
    cat(sprintf(
      "  response = \"%s\"   total cells = %d   observed = %d   missing = %d\n",
      x$missing$response,
      cn$n_total,
      cn$n_observed,
      cn$n_missing_response
    ))
    if (isTRUE(cn$n_dropped > 0L)) {
      cat(sprintf("  dropped rows = %d (response = \"drop\")\n", cn$n_dropped))
    }
  }

  cat(
    "\nFor more, see: extract_Sigma(), extract_communality(),
  extract_phylo_signal(), extract_proportions(), getLoadings(),
  bootstrap_Sigma(), gllvmTMB_diagnose(), or plot(fit, type = ...).\n"
  )
  invisible(x)
}

#' @rdname gllvmTMB_multi-methods
#' @export
logLik.gllvmTMB_multi <- function(object, ...) {
  if (.gllvmTMB_is_mspl(object)) {
    cli::cli_abort(c(
      "{.fn logLik} is not defined for an {.code estimator = \"mspl\"} fit.",
      "i" = "The fit stores the unpenalised Laplace value at the MSPL point as provenance, but that point is not the maximum of the ordinary likelihood.",
      ">" = "Inspect {.code fit$mspl$unpenalized_loglik_at_estimate}; do not use it for AIC, BIC, or likelihood-ratio tests."
    ), class = "gllvmTMB_mspl_likelihood_unsupported")
  }
  if (isTRUE(object$likelihood_weights$active)) {
    cli::cli_abort(c(
      "{.fn logLik} is undefined for this non-unit weighted objective.",
      "i" = "The fitted point minimizes a weighted estimating criterion; it is not an ordinary maximum-likelihood estimate.",
      ">" = "Inspect {.code fit$opt$objective} for optimization diagnostics, or refit with unit likelihood weights for likelihood-based comparison."
    ), class = "gllvmTMB_weighted_objective_no_logLik")
  }
  ridge_tau <- object$aghq$ridge_tau %||% Inf
  pen <- !is.null(object$fixed_effect_priors) ||
    !is.null(object$kernel_psi_sd_prior) ||
    !is.null(object$residual_sd_prior) || isTRUE(object$aghq$penalised) ||
    (is.numeric(ridge_tau) && length(ridge_tau) == 1L &&
       is.finite(ridge_tau) && ridge_tau > 0)
  likelihood_nll <- object$objective_components$likelihood_nll %||% NA_real_
  if (length(likelihood_nll) != 1L || !is.finite(likelihood_nll)) {
    if (pen) {
      likelihood_nll <- tryCatch(
        as.numeric((object$tmb_obj$fixed_effect_priors$likelihood_fn %||%
          object$tmb_obj$kernel_psi_sd_prior$likelihood_fn %||%
          object$tmb_obj$residual_sd_prior$likelihood_fn %||%
          object$tmb_obj$fn)(object$opt$par)),
        error = function(e) NA_real_
      )
      if (length(likelihood_nll) != 1L || !is.finite(likelihood_nll)) {
        cli::cli_abort(c(
          "The unpenalised likelihood at this stored MAP point is unavailable.",
          "i" = "Older penalised fit objects did not retain separate likelihood and ridge-criterion values.",
          ">" = "Refit in the current package version before using {.fn logLik}."
        ), class = "gllvmTMB_penalised_logLik_unavailable")
      }
    } else {
      likelihood_nll <- object$opt$objective
    }
  }
  ll <- -likelihood_nll
  attr(ll, "df") <- length(object$opt$par) +
    if (isTRUE(object$REML)) length(object$X_fix_names %||% character(0)) else 0L
  attr(ll, "estimator") <- object$estimator %||%
    if (isTRUE(object$REML)) "REML" else "ML"
  attr(ll, "REML") <- isTRUE(object$REML)
  attr(ll, "at_maximum") <- TRUE
  ## Package code (rank selection, profiles) fits many candidates and reports
  ## their status itself, so only calls from outside the package warn. AIC() and
  ## BIC() reach this method from the stats namespace and do warn.
  if (!identical(topenv(parent.frame()), topenv())) {
    .gllvmTMB_warn_convergence_status(object)
  }
  ## Which integration engine produced this value (Arc 0 AGHQ). "Laplace" on
  ## a fit that predates AGHQ (fit$aghq is NULL) or explicitly used it
  ## (fit$aghq$used == FALSE); the AGHQ node count, route and ridge otherwise. AIC()/
  ## BIC() (R/aghq-report.R) read this indirectly via .aghq_engine_label()
  ## to warn once when a comparison mixes engines.
  attr(ll, "engine") <- .aghq_engine_label(object)
  ## PENALISED FITS: this is a LIKELIHOOD, but not at its own maximum.
  ##
  ## With a loading ridge active the optimiser minimises
  ## F + 0.5*||lambda||^2/tau^2, so `opt$par` is a MAP point -- while
  ## `opt$objective` is route-specific: native Laplace retains the penalised
  ## criterion, whereas the AGHQ finaliser stores the unpenalised objective.
  ## `objective_components$likelihood_nll` is the explicit common source used
  ## here. The returned value is therefore a genuine log-likelihood sitting OFF
  ## ITS OWN MAXIMUM by an amount nobody has measured. Left undisclosed that is
  ## an ML quantity computed at a MAP point -- the defect the D-43 method lens
  ## named.
  ##
  ## It is deliberately NOT rewritten to the penalised value. In a nested LRT the
  ## penalty pull scales with the NUMBER OF LOADINGS, so it does not cancel
  ## between models: reporting the penalised objective as a log-likelihood would
  ## bias every comparison against the larger model by an unquantified amount.
  ## Returning the honest likelihood and labelling where it was evaluated is the
  ## lesser evil; AIC()/BIC() warn on top (R/aghq-report.R).
  attr(ll, "penalised") <- pen
  attr(ll, "ridge_tau") <- ridge_tau
  if (pen) {
    attr(ll, "at_maximum") <- FALSE
    attr(ll, "penalised_note") <- paste0(
      "evaluated at a penalised (MAP) optimum, ",
      if (!is.null(object$kernel_psi_sd_prior)) {
        "kernel Psi half-normal prior"
      } else if (!is.null(object$residual_sd_prior)) {
        "Gamma prior on natural residual SD"
      } else if (!is.null(object$fixed_effect_priors)) {
        paste0("fixed-effect priors; loading ridge tau = ",
               format(ridge_tau, digits = 4))
      } else {
        paste0("loading ridge tau = ", format(ridge_tau, digits = 4))
      },
      "; this is the unpenalised log-likelihood AT that point, not its maximum"
    )
    cli::cli_warn(c(
      "{.fn logLik} is the unpenalised likelihood evaluated at a penalised MAP point, not at its maximum.",
      "i" = "The fit includes a loading ridge and/or coefficient, residual-SD, or kernel Psi prior.",
      ">" = "For ordinary likelihood-based comparison, refit without loading ridge or priors."
    ))
  }
  ## nobs = likelihood-contributing rows. Under the default response="drop"
  ## every fitted row is observed, so this equals length(y) (unchanged). Under
  ## response="include" the masked rows carry a sentinel y gated out of the
  ## likelihood and must not be counted (design 59 sec.4b: nobs stays
  ## likelihood-contributing; original-row counts live in fit$missing_data).
  iyo <- object$tmb_data$is_y_observed
  attr(ll, "nobs") <- if (is.null(iyo)) {
    length(object$tmb_data$y)
  } else {
    sum(iyo == 1L)
  }
  class(ll) <- "logLik"
  ll
}

## Warn that a likelihood value comes from a fit outside the convergence rule.
## A fit saved before `convergence_status` existed carries no status: no warning.
.gllvmTMB_warn_convergence_status <- function(object) {
  status <- object$fit_health$convergence_status %||% "converged"
  if (!identical(status, "converged")) {
    cli::cli_warn(c(
      "The log-likelihood comes from a fit that did not pass the convergence rule (status {.val {status}}).",
      "i" = "The value is returned unchanged, but AIC, BIC and likelihood-ratio comparisons that use it can mislead.",
      ">" = "Inspect {.code fit$fit_health$boundary_params} and {.fn check_gllvmTMB} before comparing models."
    ), class = "gllvmTMB_logLik_not_converged")
  }
  invisible(NULL)
}

## n for the BIC penalty (#1905): observed responses that enter the likelihood
## with positive weight. `nobs()` keeps counting every observed response, so the
## two differ only when an observed row has weight zero.
.gllvmTMB_bic_n <- function(object) {
  iyo <- object$tmb_data$is_y_observed
  used <- if (is.null(iyo)) {
    rep(TRUE, length(object$tmb_data$y))
  } else {
    iyo == 1L
  }
  w <- object$tmb_data$weights_i
  if (!is.null(w) && length(w) == length(used)) {
    used <- used & as.numeric(w) > 0
  }
  sum(used)
}

#' @rdname gllvmTMB_multi-methods
#' @details
#' `nobs()` returns the number of **likelihood-contributing** observations --
#' the observed-response cells. This equals
#' `fit$missing_data$counts$likelihood_rows` and the `nobs` attribute of
#' [logLik()]. Under the default `miss_control(response = "drop")` every fitted
#' row is observed, so it equals `length(fit$tmb_data$y)`; under
#' `response = "include"` the masked rows are excluded. Original-row counts
#' live in `fit$missing_data`, never in `nobs()`.
#'
#' `nobs()` counts an observed row whose weight is zero. [BIC()] and the `bic`
#' column of [select_lv()] do not: their sample size is the number of observed
#' rows that enter the likelihood with positive weight, because a row with
#' weight zero adds nothing to the likelihood. The two counts are equal for
#' every fit without zero weights. `aicc` in [select_lv()] uses `nobs()`.
#' @exportS3Method stats::nobs
nobs.gllvmTMB_multi <- function(object, ...) {
  ## Prefer the shared-contract count (drmTMB-aligned likelihood_rows) when the
  ## missing-data slot is present; fall back to the is_y_observed mask, then to
  ## length(y). All three agree by construction -- this just keeps nobs() and
  ## logLik()'s nobs attribute consistent.
  lr <- object$missing_data$counts$likelihood_rows
  if (!is.null(lr)) {
    return(as.integer(lr))
  }
  iyo <- object$tmb_data$is_y_observed
  if (is.null(iyo)) {
    length(object$tmb_data$y)
  } else {
    sum(iyo == 1L)
  }
}

.gllvmTMB_fit_training_frame <- function(object, ...) {
  ## One row per likelihood row, so nrow() equals nobs(). R's default
  ## na.action would also drop rows whose mi() predictor is missing, and the
  ## fit does use those rows.
  if (is.null(object$formula) || is.null(object$data)) {
    cli::cli_abort(c(
      "Cannot rebuild the fixed-effect model frame from this fit.",
      "x" = "The fitted object stores no formula or training data.",
      ">" = "Refit with the current package version if this object predates those slots."
    ), class = "gllvmTMB_training_frame_unavailable")
  }
  observed <- object$tmb_data$is_y_observed
  ## do.call() because model.frame() evaluates `subset` in the formula's
  ## environment, where `observed` is not visible.
  do.call(stats::model.frame, list(
    object$formula,
    data = object$data,
    subset = if (is.null(observed)) NULL else observed == 1L,
    na.action = stats::na.pass,
    ...
  ))
}

#' @rdname gllvmTMB_multi-methods
#' @details
#' `model.frame()`, `terms()`, and `model.matrix()` rebuild the fixed-effect
#' design from `fit$formula` and `fit$data`. The frame has one row per
#' likelihood-contributing row, so `nrow(model.frame(fit))` equals `nobs(fit)`.
#' Rows with a masked response are left out. Rows with a missing `mi()`
#' predictor are kept, because the fit uses them. Factors keep the contrasts
#' used in the fit. An `offset()` term, weights and latent variables are not
#' included, so a function that refits this frame by least squares, such as
#' `lmtest::bptest()`, tests a different model.
#' @exportS3Method stats::model.frame
model.frame.gllvmTMB_multi <- function(formula, ...) {
  ## With new data, stats' default method builds the frame, as it always has.
  if ("data" %in% ...names()) return(NextMethod())
  .gllvmTMB_fit_training_frame(formula, ...)
}

#' @rdname gllvmTMB_multi-methods
#' @exportS3Method stats::terms
terms.gllvmTMB_multi <- function(x, ...) {
  stats::terms(.gllvmTMB_fit_training_frame(x))
}

#' @rdname gllvmTMB_multi-methods
#' @exportS3Method stats::model.matrix
model.matrix.gllvmTMB_multi <- function(object, ...) {
  mf <- .gllvmTMB_fit_training_frame(object)
  if ("contrasts.arg" %in% ...names()) {
    return(stats::model.matrix(stats::terms(mf), mf, ...))
  }
  ## The coding used in the fit, not the current options("contrasts").
  stats::model.matrix(
    stats::terms(mf), mf,
    contrasts.arg = attr(object$tmb_data$X_fix, "contrasts"), ...
  )
}

#' @exportS3Method stats::model.frame
model.frame.gllvmTMB_julia <- model.frame.gllvmTMB_multi

#' @exportS3Method stats::terms
terms.gllvmTMB_julia <- terms.gllvmTMB_multi

#' @exportS3Method stats::model.matrix
model.matrix.gllvmTMB_julia <- model.matrix.gllvmTMB_multi

#' @rdname gllvmTMB_multi-methods
#' @details
#' `df.residual()` returns `nobs(fit)` minus the parameter count stored on
#' [logLik()] as attribute `"df"` (the same count `logLik.gllvmTMB_multi()`
#' attaches from `length(fit$opt$par)` plus any REML fixed-effect name count).
#' This is a convention, not an exact residual degrees of freedom: the count
#' ignores the latent variables and other random effects. It is negative when
#' the model has more parameters than observations.
#' @exportS3Method stats::df.residual
df.residual.gllvmTMB_multi <- function(object, ...) {
  ll <- stats::logLik(object, ...)
  as.numeric(stats::nobs(object) - attr(ll, "df"))
}

#' @exportS3Method stats::df.residual
df.residual.gllvmTMB_julia <- df.residual.gllvmTMB_multi

#' Tidy a fitted gllvmTMB model
#'
#' Returns a tibble (or data.frame) of either the fixed-effect coefficient
#' table, the random-effects variance / covariance terms, or the ordinal
#' threshold cutpoints. Mirrors the `tidy.sdmTMB()` API but augmented for
#' the additional covstructs and the gllvmTMB-native `ordinal_probit()` /
#' `ordinal_logit()` families.
#'
#' @param x A fit returned by [gllvmTMB()].
#' @param effects One of `"fixed"` (default), `"ran_pars"`, or
#'   `"cutpoint"`. The `"cutpoint"` class returns the ordinal
#'   cutpoints (one row per (trait, threshold) pair); it is empty for
#'   fits with no `ordinal_probit()` / `ordinal_logit()` traits. (Earlier
#'   releases lumped the cutpoints into `"ran_pars"` as a categorisation
#'   hack — see *NEWS*.)
#' @param conf.int Whether to add `conf.low` / `conf.high` columns. Limits
#'   are computed for `effects = "fixed"` only; for `"ran_pars"` and
#'   `"cutpoint"` both columns are `NA`, with a warning.
#' @param conf.level Confidence level in (0, 1). Default 0.95.
#' @param ... Currently unused.
#'
#' @return A data.frame. `effects = "fixed"` rows include a `link` column
#'   reporting each trait's link function (`"identity"`, `"probit"`,
#'   `"log"`, `"logit"`, …). `effects = "cutpoint"` rows carry the
#'   ordinal-probit thresholds. For a non-unit weighted objective, fixed-effect
#'   point estimates remain available but `std.error` is `NA`, an
#'   `inference_status` column explains the boundary, and `conf.int = TRUE`
#'   fails because no sandwich interval is certified. When the Hessian is not
#'   positive definite (or the `sdreport()` is missing), `std.error` is `NA`,
#'   `conf.low` / `conf.high` are `NA`, and `inference_status` says why.
#'   With fixed-effect normal priors or a named-kernel Psi SD prior,
#'   `std.error` describes local approximate posterior curvature and
#'   `inference_status` identifies that interpretation. `conf.int = TRUE` is
#'   refused for those fits because ordinary sampling interval calibration has
#'   not been established.
#' @export
tidy.gllvmTMB_multi <- function(
  x,
  effects = c("fixed", "ran_pars", "cutpoint"),
  conf.int = FALSE,
  conf.level = 0.95,
  ...
) {
  effects <- match.arg(effects)
  if (isTRUE(conf.int)) {
    conf.level <- .gtmb_validate_interval_level(conf.level, arg = "conf.level")
    .gllvmTMB_mspl_assert_inference(x, "tidy(conf.int = TRUE)")
    .gllvmTMB_fixed_prior_inference(x, "tidy(conf.int = TRUE)")
  }
  if (effects == "fixed") {
    weighted <- isTRUE(x$likelihood_weights$active)
    if (weighted && isTRUE(conf.int)) {
      .gllvmTMB_require_unweighted_inference(x, "tidy(conf.int = TRUE)")
    }
    bfix <- .gllvmTMB_b_fix_table(x)
    out <- data.frame(
      term = bfix$term,
      estimate = bfix$Estimate,
      std.error = if (weighted) rep(NA_real_, nrow(bfix)) else bfix$Std.Err,
      stringsAsFactors = FALSE,
      row.names = NULL
    )
    if (weighted) {
      out$inference_status <- "point_estimate_only_weighted_objective"
    } else if (!is.null(reason <- .gllvmTMB_wald_unusable_reason(x))) {
      out$std.error <- rep(NA_real_, nrow(out))
      out$inference_status <- reason
    } else if (!is.null(x$fixed_effect_priors) ||
               !is.null(x$kernel_psi_sd_prior) ||
               !is.null(x$residual_sd_prior)) {
      out$inference_status <- "local_approximate_posterior_curvature"
    }
    ## Per-trait link column. For single-family fits this is a single
    ## value repeated; for mixed-family fits each row carries the link
    ## that applies to its trait. Useful for downstream reporting code
    ## that needs to convert estimates back to the response scale.
    out$link <- .per_fixef_link(x)[seq_len(nrow(out))]
    if ("status" %in% names(bfix) && any(bfix$status == "fixed")) {
      out$status <- bfix$status
    }
    if (conf.int) {
      crit <- stats::qnorm((1 + conf.level) / 2)
      out$conf.low <- out$estimate - crit * out$std.error
      out$conf.high <- out$estimate + crit * out$std.error
      ## On an ordinal ridge the Laplace Hessian can be positive-definite
      ## while the profile falls below the fit. Keep tidy() aligned with
      ## confint(method = "wald") by withholding those Wald limits (#1924).
      if (!weighted &&
          is.null(.gllvmTMB_wald_unusable_reason(x)) &&
          any(is.finite(out$std.error))) {
        below <- .gllvmTMB_fixef_profile_below_fit(x, level = conf.level)
        if (length(below) == nrow(out) && any(below)) {
          out$std.error[below] <- NA_real_
          out$conf.low[below] <- NA_real_
          out$conf.high[below] <- NA_real_
          if (!"inference_status" %in% names(out)) {
            out$inference_status <- rep(NA_character_, nrow(out))
          }
          out$inference_status[below] <- "profile_below_fit"
          .gllvmTMB_warn_wald_below_fit(out$term[below])
        }
      }
    }
    out
  } else if (effects == "cutpoint") {
    ## Dedicated effect class for ordinal_probit / ordinal_logit cutpoints.
    ## Earlier releases routed these into ran_pars, which is a
    ## categorisation hack: cutpoints are not variance components. Returns
    ## the empty data.frame when the fit has no ordinal traits.
    fids_x <- x$tmb_data$family_id_vec
    if (is.null(fids_x) || !any(fids_x %in% c(14L, 20L))) {
      return(.gllvmTMB_tidy_na_interval(data.frame(
        term = character(0),
        estimate = numeric(0),
        stringsAsFactors = FALSE
      ), conf.int, effects))
    }
    ## quiet = TRUE: these callers show cutpoint ESTIMATES only, with no
    ## `tau_se` column, so the missing-standard-error note would explain a
    ## column the reader is not looking at.
    cuts <- tryCatch(extract_cutpoints(x, quiet = TRUE), error = function(e) NULL)
    if (is.null(cuts) || nrow(cuts) == 0L) {
      return(.gllvmTMB_tidy_na_interval(data.frame(
        term = character(0),
        estimate = numeric(0),
        stringsAsFactors = FALSE
      ), conf.int, effects))
    }
    out <- data.frame(
      term = sprintf(
        "ordinal_cutpoint[%s, %s]",
        cuts$trait,
        cuts$cutpoint_label
      ),
      estimate = cuts$tau_estimate,
      stringsAsFactors = FALSE
    )
    .gllvmTMB_tidy_na_interval(out, conf.int, effects)
  } else {
    rows <- list()
    if (x$use$diag_B) {
      rows[[length(rows) + 1L]] <- data.frame(
        term = paste0("sd_diag_B[", levels(x$data[[x$trait_col]]), "]"),
        estimate = as.numeric(x$report$sd_B),
        stringsAsFactors = FALSE
      )
    }
    if (x$use$diag_W) {
      rows[[length(rows) + 1L]] <- data.frame(
        term = paste0("sd_diag_W[", levels(x$data[[x$trait_col]]), "]"),
        estimate = as.numeric(x$report$sd_W),
        stringsAsFactors = FALSE
      )
    }
    if (x$use$diag_species) {
      cluster_col <- x$cluster_col %||% x$species_col %||% "species"
      rows[[length(rows) + 1L]] <- data.frame(
        term = paste0(
          "sd_diag_",
          cluster_col,
          "[",
          levels(x$data[[x$trait_col]]),
          "]"
        ),
        estimate = as.numeric(x$report$sd_q),
        stringsAsFactors = FALSE
      )
    }
    if (x$use$propto) {
      rows[[length(rows) + 1L]] <- data.frame(
        term = "loglambda_phy",
        estimate = unname(as.numeric(x$opt$par["loglambda_phy"])),
        stringsAsFactors = FALSE
      )
    }
    if (x$use$rr_B) {
      Sigma_B <- .extract_Sigma_legacy_payload(x, level = "unit")$Sigma_B
      diag_sd <- sqrt(diag(Sigma_B))
      rows[[length(rows) + 1L]] <- data.frame(
        term = paste0("sd_global[", levels(x$data[[x$trait_col]]), "]"),
        estimate = diag_sd,
        stringsAsFactors = FALSE
      )
    }
    if (x$use$rr_W) {
      Sigma_W <- .extract_Sigma_legacy_payload(x, level = "unit_obs")$Sigma_W
      diag_sd <- sqrt(diag(Sigma_W))
      rows[[length(rows) + 1L]] <- data.frame(
        term = paste0("sd_local[", levels(x$data[[x$trait_col]]), "]"),
        estimate = diag_sd,
        stringsAsFactors = FALSE
      )
    }
    if (x$use$spde) {
      if (isTRUE(x$use$spatial_latent)) {
        ## spatial_latent: tau is absorbed into Lambda_spde for
        ## identifiability on the shared latent field. With
        ## spatial_latent(unique = TRUE), log_tau_spde additionally
        ## parameterises the per-trait unique SPDE companion on the
        ## 1 / tau scale.
        L <- x$report$Lambda_spde
        sd_spde_shared <- sqrt(diag(L %*% t(L)))
        if (isTRUE(x$use$spatial_latent_unique) &&
            !is.null(x$report$sd_spde_unique)) {
          sd_spde_unique <- as.numeric(x$report$sd_spde_unique)
          sd_spde_total <- sqrt(sd_spde_shared^2 + sd_spde_unique^2)
          term_spde <- c(
            "kappa_spde",
            paste0("sd_spde_shared[", levels(x$data[[x$trait_col]]), "]"),
            paste0("sd_spde_unique[", levels(x$data[[x$trait_col]]), "]"),
            paste0("sd_spde_total[", levels(x$data[[x$trait_col]]), "]")
          )
          est_spde <- c(
            as.numeric(x$report$kappa),
            sd_spde_shared,
            sd_spde_unique,
            sd_spde_total
          )
        } else {
          term_spde <- c(
            "kappa_spde",
            paste0("sd_spde[", levels(x$data[[x$trait_col]]), "]")
          )
          est_spde <- c(as.numeric(x$report$kappa), sd_spde_shared)
        }
        rows[[length(rows) + 1L]] <- data.frame(
          term = term_spde,
          estimate = est_spde,
          stringsAsFactors = FALSE
        )
      } else {
        rows[[length(rows) + 1L]] <- data.frame(
          term = c(
            "kappa_spde",
            paste0("log_tau_spde[", levels(x$data[[x$trait_col]]), "]")
          ),
          estimate = c(
            as.numeric(x$report$kappa),
            as.numeric(x$report$log_tau_spde)
          ),
          stringsAsFactors = FALSE
        )
      }
    }
    if (isTRUE(x$use$phylo_diag)) {
      rows[[length(rows) + 1L]] <- data.frame(
        term = paste0("sd_phy_diag[", levels(x$data[[x$trait_col]]), "]"),
        estimate = as.numeric(x$report$sd_phy_diag),
        stringsAsFactors = FALSE
      )
    }
    ## ordinal_probit cutpoints used to live here. They have moved to
    ## the dedicated `effect = "cutpoint"` class, since cutpoints are
    ## thresholds on the latent linear predictor — not variance
    ## components. Call `tidy(fit, "cutpoint")` to retrieve them.
    .gllvmTMB_tidy_na_interval(do.call(rbind, rows), conf.int, effects)
  }
}

## Intervals are computed for fixed effects only. A request for another
## effect class gets NA limits and a warning, not a silent drop (#2135).
.gllvmTMB_tidy_na_interval <- function(out, conf.int, effects) {
  if (!isTRUE(conf.int) || is.null(out)) {
    return(out)
  }
  out$conf.low <- rep(NA_real_, nrow(out))
  out$conf.high <- rep(NA_real_, nrow(out))
  if (nrow(out)) {
    cli::cli_warn(c(
      "{.fn tidy} has no confidence intervals for {.code effects = \"{effects}\"}.",
      "i" = "{.field conf.low} and {.field conf.high} are {.code NA}; the estimates are unchanged."
    ), class = "gllvmTMB_tidy_interval_unavailable")
  }
  out
}

## Masked response rows (missing = include) must not return finite draws.
.gllvmTMB_simulate_na_masked_response <- function(object, y) {
  iyo <- object$tmb_data$is_y_observed
  if (!is.null(iyo) && length(iyo) == length(y)) {
    y[as.integer(iyo) == 0L] <- NA_real_
  }
  y
}

#' Simulate new responses from a fitted gllvmTMB model
#'
#' Draws `nsim` new response vectors from a fitted model. By default
#' (`condition_on_RE = FALSE`) the random effects are **redrawn** from the
#' fitted covariance and the response is drawn from the fitted family — the
#' unconditional simulation appropriate for a parametric bootstrap. Redraw is
#' not implemented for every tier; a fit using an unhandled tier falls back to
#' conditional simulation with a warning, and intervals derived from it are too
#' narrow. Set `condition_on_RE = TRUE` for the older conditional behaviour,
#' which reuses the fitted random-effect modes and only adds residual noise.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @details For rho-enabled structured trait intercepts, unconditional draws
#'   use the attenuated source covariance for both loadings and folded Psi,
#'   with independent observation residuals retained. Unsupported additional
#'   components produce an error instead of a conditional fallback. This
#'   supports simulation; automatic covariance bootstrap refits are not yet
#'   supported for these fits.
#'   For multiple named kernel tiers, unconditional simulation and simulation
#'   with `newdata` are not supported. Use `condition_on_RE = TRUE` for a
#'   conditional draw on the training rows.
#' @param nsim Number of replicate response vectors to draw. Must be a
#'   single positive integer. Default 1.
#' @param seed Optional RNG seed.
#' @param newdata Optional new data frame; if supplied, predictions are
#'   computed at `newdata` and noise is drawn around them. The newdata
#'   must contain enough columns to rebuild the fixed-effects design and
#'   any random-effect grouping that was active.
#' @param condition_on_RE Logical (default `FALSE`). When `FALSE`
#'   (the default), random effects are redrawn from the fitted
#'   covariance — the unconditional simulation appropriate for
#'   parametric bootstrap. Redraw is currently implemented for the
#'   `rr_B`, `diag_B`, `rr_W`, `diag_W`, `propto`, `lv_B`, `phylo_rr`,
#'   `phylo_diag`, `diag_species`, the SPDE spatial fields of
#'   `spatial_unique()`, `spatial_indep()`, `spatial_scalar()`,
#'   `spatial_dep()`, `spatial_latent()` (with or without a slope) and
#'   `spatial_slope()`, and the native temporal tier. A temporal fit redraws its
#'   recursive temporal state together with every supported ordinary/source
#'   tier; it does not retain fitted ordinary modes in an unconditional draw.
#'
#'   **Not every tier is covered.** A tier that cannot be redrawn makes the
#'   draw fall back to conditional simulation, with a one-shot warning naming
#'   the unhandled tiers. Because conditional simulation reuses the fitted random-
#'   effect modes rather than redrawing them, it understates
#'   between-unit variability: intervals derived from it (for example
#'   via [bootstrap_Sigma()]) are **too narrow** and should not be read
#'   as calibrated. Treat the warning as a signal that simulate-based
#'   uncertainty is not trustworthy for that fit.
#'
#'   When `TRUE`, the existing fitted RE modes
#'   are reused (the older glmmTMB-style conditional simulation that
#'   uses the fitted conditional predictor). For AGHQ, the predictor uses
#'   the stored latent modes at the fitted parameters. Forced to
#'   `TRUE` when `newdata` is supplied (RE modes for unseen levels
#'   cannot be redrawn).
#' @param ... Unused. Anything passed here (for example `family`) is ignored with
#'   a warning of class `gllvmTMB_simulate_unused_arg`; `simulate()` always uses
#'   the family fitted to each row.
#' @param n Must not be used. A bare `n =` argument partially matches both
#'   `nsim` and `newdata` in R; supplying it triggers a classed error that
#'   names `nsim` as the supported spelling.
#'
#' @return A matrix of dimension `n_obs x nsim` (or `nrow(newdata) x nsim`
#'   when `newdata` is supplied). **Per-row family coverage (#1079):** rows
#'   are drawn from their true fitted distribution for gaussian, binomial
#'   (at the row's actual trial count, not forced to Bernoulli), poisson,
#'   lognormal, Gamma, nbinom2, nbinom1, Beta, betabinomial, student-t,
#'   zero-truncated poisson, zero-truncated nbinom2, delta_lognormal,
#'   delta_gamma, ordinal_probit, and multinomial. The one exception is
#'   tweedie, which has no exact draw implemented; its rows (and any other
#'   unrecognised family) are returned as `NA_real_`, together with a
#'   warning naming the affected `family_id` values — never a
#'   Gaussian-on-link-scale substitute, and never silent. The `newdata`
#'   path uses the same family-aware draw when each row's family and link
#'   can be resolved. Otherwise it falls back to a Gaussian-on-link-scale
#'   draw with a warning on the first fallback in the session.
#'
#'   Rows whose response was missing and masked under
#'   `missing = miss_control(response = "include")` are `NA` in every draw,
#'   as in [residuals.gllvmTMB_multi()]. Use [predict.gllvmTMB_multi()] for
#'   fitted values on those rows.
#'
#'   On right-censored rows of a [censored_poisson()] fit, each count is drawn
#'   from the uncensored Poisson distribution and then capped at that row's
#'   censoring limit. A value below the limit is therefore expected, and means
#'   that the new count was not censored.
#' @importFrom stats simulate
#' @export
simulate.gllvmTMB_multi <- function(
  object,
  nsim = 1,
  seed = NULL,
  newdata = NULL,
  condition_on_RE = FALSE,
  ...,
  n = NULL
) {
  mc <- match.call(expand.dots = FALSE)
  n_given <- "n" %in% names(mc)
  nsim_given <- "nsim" %in% names(mc)
  if (isTRUE(n_given)) {
    if (isTRUE(nsim_given)) {
      cli::cli_abort(c(
        "Supply only one of {.arg nsim} and {.arg n}.",
        "i" = "Both were set in this {.fn simulate} call.",
        ">" = "Use {.code nsim = ...} for the number of simulations."
      ), class = "gllvmTMB_simulate_n_nsim_conflict")
    }
    cli::cli_abort(c(
      "This {.fn simulate} method uses {.arg nsim}, not {.arg n}.",
      "i" = "A bare {.code n =} argument partially matches both {.arg nsim} and {.arg newdata} in R.",
      ">" = "Call {.code simulate(fit, nsim = ...)} instead."
    ), class = "gllvmTMB_simulate_n_use_nsim")
  }
  ## Count and name the extra arguments without evaluating them.
  .gllvmTMB_simulate_warn_unused(...length(), ...names())
  nsim_value <- suppressWarnings(as.numeric(nsim))
  if (
    length(nsim) != 1L ||
      length(nsim_value) != 1L ||
      is.na(nsim_value) ||
      !is.finite(nsim_value) ||
      nsim_value < 1L ||
      nsim_value != floor(nsim_value)
  ) {
    cli::cli_abort("{.arg nsim} must be a single positive integer.")
  }
  nsim <- as.integer(nsim_value)
  if (!is.null(newdata) && !is.null(object$tmb_data$tab_delta)) {
    cli::cli_abort(c(
      "Cover families support simulation at the fitted rows only.",
      ">" = "Omit {.arg newdata}."
    ))
  }

  if (!is.null(newdata) &&
      isTRUE((object$tmb_data$n_kernel_tiers %||% 0L) > 0L)) {
    cli::cli_abort(c(
      "Simulation with new data for multiple named kernel tiers is not supported.",
      ">" = "Simulate training rows conditionally with {.code condition_on_RE = TRUE}."
    ), class = "gllvmTMB_multi_kernel_simulation_newdata_unsupported")
  }
  if (is.null(newdata) && !isTRUE(condition_on_RE) &&
      isTRUE((object$tmb_data$n_kernel_tiers %||% 0L) > 0L)) {
    cli::cli_abort(c(
      "Unconditional simulation for multiple named kernel tiers is not supported.",
      "i" = "The kernel random effects cannot yet be redrawn by this simulator.",
      ">" = "Use {.code condition_on_RE = TRUE} only for a conditional draw."
    ), class = "gllvmTMB_multi_kernel_simulation_unsupported")
  }
  .gllvmTMB_local_seed(seed)

  if (isTRUE(object$temporal$active) && is.null(newdata)) {
    if (isTRUE(condition_on_RE)) {
      out <- replicate(nsim, .gllvmTMB_simulate_na_masked_response(
        object,
        .draw_y_per_family(object, as.numeric(object$report$eta))
      ))
      if (is.null(dim(out))) out <- as.matrix(out)
      return(out)
    }
    ## The ordinary simulator builds a fresh predictor from every supported
    ## non-temporal tier.  Add an independently redrawn temporal contribution
    ## rather than subtracting only the temporal state from report$eta: that
    ## would retain fitted B/W/source modes in an allegedly unconditional draw.
    ok <- .check_simulate_unconditional(object)
    if (!isTRUE(ok$can_redraw)) {
      cli::cli_abort(c(
        "Unconditional {.fn simulate} cannot redraw every component of this temporal fit.",
        "i" = "Unsupported components: {.val {ok$unhandled}}.",
        ">" = "Use {.code condition_on_RE = TRUE} for a conditional response draw, or remove the unsupported covariance tier."
      ), class = "gllvmTMB_temporal_composed_simulation_unsupported")
    }
    out <- replicate(nsim, {
      eta <- .simulate_eta_unconditional(object) +
        .simulate_temporal_effect(object, redraw_scores = TRUE)
      .gllvmTMB_simulate_na_masked_response(object, .draw_y_per_family(object, eta))
    })
    if (is.null(dim(out))) out <- as.matrix(out)
    return(out)
  }

  ## Path 1: newdata or explicit condition_on_RE => use fitted eta (the
  ## old conditional behaviour). Newdata always uses fitted eta because
  ## we cannot redraw RE tiers for unseen levels.
  if (!is.null(newdata) || isTRUE(condition_on_RE)) {
    if (is.null(newdata)) {
      ## eta length matches family_id_vec length — family-aware OK.
      eta <- .aghq_conditional_training_eta(object)
      out <- replicate(nsim, .gllvmTMB_simulate_na_masked_response(
        object, .draw_y_per_family(object, eta)
      ))
    } else {
      pp <- predict(object, newdata = newdata)
      eta <- pp$est
      row_meta <- .gllvmTMB_newdata_simulate_row_meta(
        object, newdata, length(eta)
      )
      if (!is.null(row_meta)) {
        out <- replicate(
          nsim,
          .draw_y_per_family(
            object,
            eta,
            family_id_vec = row_meta$family_id_vec,
            link_id_vec = row_meta$link_id_vec,
            trait_id = row_meta$trait_id,
            n_trials = row_meta$n_trials
          )
        )
      } else {
        sigma <- .gllvmTMB_sigma_eps(object)
        cache_key <- "gllvmTMB.warned_simulate_newdata_gaussian_fallback"
        if (is.null(getOption(cache_key))) {
          cli::cli_warn(
            c(
              "{.fn simulate} with {.arg newdata} falls back to Gaussian-on-link-scale draws.",
              "i" = "Could not resolve a per-row family for every {.arg newdata} row from the fit (trait and family-selector columns may be required on mixed-family fits).",
              ">" = "For mixed-family bootstrap-style refits, call {.fn simulate} without {.arg newdata}."
            ),
            class = "gllvmTMB_simulate_newdata_gaussian_fallback"
          )
          options(stats::setNames(list(TRUE), cache_key))
        }
        out <- replicate(nsim, eta + stats::rnorm(length(eta), sd = sigma))
      }
    }
    if (is.null(dim(out))) {
      out <- as.matrix(out)
    }
    return(out)
  }

  ## Path 2: parametric bootstrap (default) -- redraw REs at each tier
  ## from their fitted distributions, rebuild eta from scratch, then add
  ## residual noise. This is what `bootstrap_Sigma()` (and any other
  ## downstream caller) needs for the variance-component CIs to span the
  ## parametric simulate-refit uncertainty.
  ##
  ## Currently handles: rr_B, diag_B, rr_W, diag_W, propto, lv_B, phylo_rr,
  ## phylo_diag, diag_species and the SPDE field tiers -- see
  ## .check_simulate_unconditional(), which is the single source of truth for
  ## this list. Other tiers fall back
  ## to conditional with a one-shot warning.
  ok <- .check_simulate_unconditional(object)
  if (!ok$can_redraw) {
    if (!is.null(object$source_strength)) cli::cli_abort(c(
      "Unconditional simulation cannot redraw every component of this rho-enabled fit.",
      "x" = "Unsupported components: {.val {ok$unhandled}}.",
      "i" = "Use {.code condition_on_RE = TRUE} only when conditional simulation is intended."
    ), class = "gllvmTMB_structured_rho_simulation_unsupported")
    cli::cli_warn(c(
      "Unconditional {.fn simulate} does not yet redraw RE tiers: {.val {ok$unhandled}}.",
      "!" = "Falling back to conditional simulation, which reuses the fitted random-effect modes. It understates between-unit variability, so simulate-based intervals for this fit (e.g. from {.fn bootstrap_Sigma}) are too narrow and are not calibrated.",
      "i" = "Use {.code condition_on_RE = TRUE} explicitly to acknowledge conditional simulation and silence this warning."
    ))
    return(simulate.gllvmTMB_multi(
      object,
      nsim = nsim,
      seed = NULL,
      newdata = NULL,
      condition_on_RE = TRUE
    ))
  }

  ## M1.8 (2026-05-17): family-aware per-row draw. For mixed-family fits,
  ## each row uses its own (family, link) to map eta -> y. Single-family
  ## Gaussian fits behave exactly as before (sigma_eps shared).
  out <- replicate(nsim, {
    eta_new <- .simulate_eta_unconditional(object)
    .gllvmTMB_simulate_na_masked_response(
      object, .draw_y_per_family(object, eta_new)
    )
  })
  if (is.null(dim(out))) {
    out <- as.matrix(out)
  }
  out
}

#' Warn about arguments that `simulate()` received in `...` and ignored (#2004).
#' @keywords internal
#' @noRd
.gllvmTMB_simulate_warn_unused <- function(n, nm) {
  if (n == 0L) return(invisible(NULL))
  if (is.null(nm)) nm <- rep("", n)
  ## Before R 4.1.3, `...names()` did not match `names(list(...))` exactly, so
  ## a missing name is also read as unnamed.
  items <- ifelse(is.na(nm) | !nzchar(nm), "<unnamed>", nm)
  bullets <- vapply(items, function(item) {
    sprintf("`%s` is not an argument of simulate() and was ignored.", item)
  }, character(1))
  msg <- c(
    "{.fn simulate} ignored {length(items)} unused argument{?s} passed in {.arg ...}.",
    stats::setNames(.gllvmTMB_cli_escape(bullets), rep("!", length(bullets)))
  )
  if ("family" %in% items) {
    msg <- c(msg, "i" = "{.fn simulate} always uses the family fitted to each row.")
  }
  cli::cli_warn(msg, class = "gllvmTMB_simulate_unused_arg")
  invisible(NULL)
}

#' Draw one Gaussian response vector from a temporal-source fit
#'
#' The score prior is redrawn only for an unconditional draw.  The independent
#' Gaussian terms are always new response variation, matching the ordinary
#' `condition_on_RE` contract.
#'
#' @keywords internal
#' @noRd
.simulate_temporal_effect <- function(fit, redraw_scores = TRUE) {
  if (!isTRUE(fit$temporal$active)) {
    stop("Internal temporal simulation requires a temporal fit.", call. = FALSE)
  }
  td <- fit$tmb_data
  trait_id <- td$trait_id + 1L
  n_traits <- td$n_traits
  par <- fit$tmb_obj$env$parList(fit$opt$par)
  n_state <- td$n_temporal_states
  state_id <- td$temporal_state_id + 1L
  predecessor <- td$temporal_predecessor + 1L
  rank <- td$temporal_rank
  lambda <- if (rank > 0L) as.matrix(fit$report$Lambda_temporal) else NULL
  ## TMB optimizes standard-normal innovations but reports the recursively
  ## constructed AR1/OU states that actually enter eta.  Subtract the latter
  ## before an unconditional redraw; subtracting innovations leaves a
  ## persistence-dependent piece of the fitted state in every draw.
  z <- as.matrix(fit$report$z_temporal_state)
  q <- if (isTRUE(fit$temporal$unique)) {
    as.matrix(fit$report$q_temporal_state)
  } else {
    matrix(0, nrow = n_traits, ncol = n_state)
  }
  effect <- function(z, q) {
    out <- numeric(length(state_id))
    if (rank > 0L) out <- out + rowSums(lambda[trait_id, , drop = FALSE] *
      t(z[, state_id, drop = FALSE]))
    if (isTRUE(fit$temporal$unique)) out <- out + q[cbind(trait_id, state_id)]
    out
  }
  fitted_effect <- effect(z, q)
  if (redraw_scores) {
    a <- function(s) {
      if (predecessor[s] == 0L) return(0)
      if (identical(fit$temporal$structure, "ar1")) {
        phi <- (1 - 1e-6) * tanh(par$theta_temporal_time)
        phi^td$temporal_gap[s]
      } else exp(-exp(par$theta_temporal_time) * td$temporal_elapsed[s])
    }
    z[] <- 0
    q[] <- 0
    sd_q <- exp(as.numeric(par$theta_temporal_diag))
    for (s in seq_len(n_state)) {
      aa <- a(s)
      innovation <- if (identical(fit$temporal$structure, "ou")) {
        sqrt(-expm1(-2 * exp(par$theta_temporal_time) * td$temporal_elapsed[s]))
      } else sqrt(1 - aa^2)
      prev <- predecessor[s]
      if (rank > 0L) z[, s] <- if (prev == 0L) stats::rnorm(rank) else
        aa * z[, prev] + innovation * stats::rnorm(rank)
      if (isTRUE(fit$temporal$unique)) q[, s] <- if (prev == 0L) {
        stats::rnorm(n_traits, sd = sd_q)
      } else aa * q[, prev] + innovation * stats::rnorm(n_traits, sd = sd_q)
    }
  }
  effect(z, q)
}

#' @keywords internal
#' @noRd
.simulate_temporal_response <- function(fit, redraw_scores = TRUE) {
  temporal_new <- .simulate_temporal_effect(fit, redraw_scores = redraw_scores)
  temporal_fitted <- .simulate_temporal_effect(fit, redraw_scores = FALSE)
  eta <- as.numeric(fit$report$eta) - temporal_fitted + temporal_new
  par <- fit$tmb_obj$env$parList(fit$opt$par)
  eta + stats::rnorm(length(eta), sd = exp(as.numeric(par$log_sigma_eps[1L])))
}

#' Family-aware per-row draw from a fitted model
#'
#' For each row in the long-format data, look up `(family_id, link_id)`
#' from `fit$tmb_data` and draw `y` from the appropriate distribution at
#' the linear predictor `eta`, using the SAME per-family parameterisations
#' as `.gllvmTMB_exact_rq_residuals()` (`R/predictive-diagnostics.R`).
#' Drawn from their true distribution: gaussian (0), binomial (1, at the
#' row's actual `n_trials`), poisson (2), lognormal (3), Gamma (4),
#' nbinom2 (5), Beta (7), betabinomial (8), student-t (9),
#' zero-truncated poisson (10, by CDF inversion), zero-truncated nbinom2
#' (11, by CDF inversion), delta_lognormal (12, presence + positive part
#' sharing the fitted eta), delta_gamma (13, same), ordinal_probit (14,
#' latent-threshold draw), nbinom1 (15), multinomial (16, grouped
#' softmax pass below). Tweedie (6) has no simple exact draw without a
#' new package dependency and is NOT implemented. Any unsupported
#' family_id draws `NA_real_` for the affected rows (never a
#' Gaussian-on-link-scale substitute) and warns on every call (#1079).
#'
#' @keywords internal
#' @noRd
.draw_y_per_family <- function(
  fit,
  eta,
  family_id_vec = NULL,
  link_id_vec = NULL,
  trait_id = NULL,
  n_trials = NULL
) {
  fids <- family_id_vec %||% fit$tmb_data$family_id_vec
  lids <- link_id_vec %||% fit$tmb_data$link_id_vec
  tids <- trait_id %||% fit$tmb_data$trait_id # 0-indexed in TMB
  n <- length(eta)
  if (length(fids) != n || length(lids) != n || length(tids) != n) {
    cli::cli_abort(c(
      "Per-row family vectors do not match the length of {.arg eta}.",
      "i" = "Expected length {.val {n}} for family, link, and trait indices.",
      ">" = "Refit using the original data. If this happens only with {.arg newdata}, report a reproducible example with the fitted and new-data trait columns."
    ), class = "gllvmTMB_simulate_row_meta_length")
  }
  if (is.null(n_trials)) {
    n_trials <- fit$tmb_data$n_trials # checked for length before draw (#1865)
  }
  if (!is.null(n_trials) && length(n_trials) != n) {
    cli::cli_abort(c(
      "The stored per-row trial-count vector length does not match the model rows.",
      "i" = "Expected length {.val {n}}; got {.val {length(n_trials)}}.",
      ">" = "Re-fit with a trial count for every row before calling {.fn simulate}."
    ), class = "gllvmTMB_simulate_n_trials_length")
  }
  y <- numeric(n)

  ## Pure fits retain one scalar. Joint Gaussian-lognormal fits carry a raw-
  ## scale Gaussian slot and a log-scale lognormal slot.
  sigma_eps_gaussian <- .gllvmTMB_sigma_eps_for_family(fit, 0L)
  sigma_eps_lognormal <- .gllvmTMB_sigma_eps_for_family(fit, 3L)
  phi_gamma <- as.numeric(fit$report$phi_gamma %||% numeric(0L))
  phi_nbinom2 <- fit$report$phi_nbinom2 # length n_traits
  phi_nbinom1 <- fit$report$phi_nbinom1 # length n_traits
  phi_beta <- fit$report$phi_beta # length n_traits
  phi_betabinom <- fit$report$phi_betabinom # length n_traits
  sigma_student <- fit$report$sigma_student # length n_traits, a SCALE not an sd
  df_student <- fit$report$df_student # length n_traits
  phi_truncnb2 <- fit$report$phi_truncnb2 # length n_traits (NOT phi_nbinom2)
  sigma_lognormal_delta <- fit$report$sigma_lognormal_delta # length n_traits
  phi_gamma_delta <- fit$report$phi_gamma_delta # length n_traits
  zi <- fit$report$zi # length n_traits (fid 17/18/19, Arc D)
  cens_limit <- fit$tmb_data$cens_limit # length n; 0 = uncensored (fid 21, Arc E #1244; renumbered from 20)

  ## ordinal_probit (fid 14) cutpoint reconstruction -- the SAME convention
  ## .gllvmTMB_exact_rq_residuals() uses (R/predictive-diagnostics.R):
  ## tau_1 = 0 fixed, tau_2 .. tau_{K-1} read from the flattened report
  ## vector via n_ordinal_cuts_per_trait / ordinal_offset_per_trait.
  n_ordinal_cuts_per_trait <- as.integer(
    fit$tmb_data$n_ordinal_cuts_per_trait %||% integer(0)
  )
  ordinal_offset_per_trait <- as.integer(
    fit$tmb_data$ordinal_offset_per_trait %||% integer(0)
  )
  ordinal_cutpoints_flat <- as.numeric(fit$report$ordinal_cutpoints %||% numeric(0))
  ordinal_full_cuts <- if (length(n_ordinal_cuts_per_trait) > 0L) {
    lapply(seq_along(n_ordinal_cuts_per_trait), function(t) {
      k_minus_2 <- n_ordinal_cuts_per_trait[t]
      if (is.na(k_minus_2) || k_minus_2 < 0L) {
        return(NULL)
      }
      base <- ordinal_offset_per_trait[t]
      extra <- if (k_minus_2 > 0L) {
        ordinal_cutpoints_flat[(base + 1L):(base + k_minus_2)]
      } else {
        numeric(0)
      }
      c(0, extra)
    })
  } else {
    list()
  }

  ## Pre-flag any unsupported families with a warning so users know
  ## fall-back-to-NA is in play. Fires on EVERY call (i.e. per simulate()
  ## draw, not once per session, #1079) -- a repeated warning is a much
  ## smaller cost than a user missing it entirely because an earlier fit
  ## in the same session already tripped it once.
  uniq_fids <- unique(fids)
  ## family_id 16 (multinomial, baseline-category softmax) is drawn in the
  ## grouped pass after the per-row loop (one categorical draw per observation-
  ## group, not per contrast row); the per-row loop leaves those rows at 0.
  supported <- c(
    0L, 1L, 2L, 3L, 4L, 5L, 7L, 8L, 9L, 10L, 11L, 12L, 13L, 14L, 15L, 16L,
    17L, 18L, 19L, 20L, 21L, 22L, 23L
  )
  unsupp <- setdiff(uniq_fids, supported)
  if (length(unsupp) > 0L) {
    cli::cli_warn(
      c(
        "Family-aware {.fn simulate} not yet implemented for family_id values: {.val {unsupp}}.",
        "i" = "Affected rows are drawn as {.val NA}, not a Gaussian-on-link-scale substitute -- a wrong number is worse than a missing one.",
        ">" = "Currently supported: gaussian (0), binomial (1), poisson (2), lognormal (3), Gamma (4), nbinom2 (5), Beta (7), betabinomial (8), student-t (9), truncated_poisson (10), truncated_nbinom2 (11), delta_lognormal (12), delta_gamma (13), ordinal_probit (14), nbinom1 (15), multinomial (16), zi_poisson (17), zi_nbinom2 (18), zi_binomial (19), ordinal_logit (20), censored_poisson (21). Tweedie (6) has no exact draw implemented."
      ),
      class = "gllvmTMB_simulate_unsupported_family"
    )
  }

  for (i in seq_len(n)) {
    fid <- fids[i]
    lid <- lids[i]
    tid_1 <- tids[i] + 1L # 1-indexed for R
    eta_i <- eta[i]

    if (fid == 0L) {
      ## Gaussian, identity link
      y[i] <- eta_i + stats::rnorm(1L, sd = sigma_eps_gaussian)
    } else if (fid == 1L) {
      ## Binomial, dispatched on link_id_vec exactly as src/gllvmTMB.cpp
      ## fid == 1 does. size is the row's actual n_trials (cbind(succ, fail)
      ## or weights = n_trials) -- previously hard-coded to 1, silently
      ## drawing Bernoulli for every row regardless of trial count (#1079).
      p <- if (lid == 0L) {
        stats::plogis(eta_i) # logit
      } else if (lid == 1L) {
        stats::pnorm(eta_i) # probit
      } else if (lid == 2L) {
        -expm1(-exp(eta_i))  # cloglog
      } else {
        stats::plogis(eta_i) # fallback
      }
      Nt <- if (!is.null(n_trials) && length(n_trials) >= i) n_trials[i] else 1
      if (!is.finite(Nt) || Nt < 1) Nt <- 1
      y[i] <- stats::rbinom(1L, size = as.integer(round(Nt)), prob = p)
    } else if (fid == 2L) {
      ## Poisson, log link
      y[i] <- stats::rpois(1L, lambda = exp(eta_i))
    } else if (fid == 3L) {
      ## Lognormal — y = exp(eta + N(0, sigma_eps))
      y[i] <- exp(eta_i + stats::rnorm(1L, sd = sigma_eps_lognormal))
    } else if (fid == 4L) {
      ## Gamma, log link with per-trait shape phi_gamma.
      ## scale = mu / shape; E(y) = mu.
      mu <- exp(eta_i)
      shape <- if (length(phi_gamma) >= tid_1) phi_gamma[tid_1] else 1
      scale <- mu / shape
      y[i] <- stats::rgamma(1L, shape = shape, scale = scale)
    } else if (fid == 5L) {
      ## nbinom2, log link
      mu <- exp(eta_i)
      size <- if (is.null(phi_nbinom2)) 1 else phi_nbinom2[tid_1]
      y[i] <- stats::rnbinom(1L, mu = mu, size = size)
    } else if (fid %in% c(22L, 23L)) {
      if (fid == 23L && stats::runif(1L) < fit$report$zi[tid_1]) {
        y[i] <- 0
        next
      }
      delta <- fit$tmb_data$tab_delta[tid_1]
      phi <- phi_beta[tid_1]
      draw <- stats::rbeta(1L, stats::plogis(eta_i) * phi,
                           stats::plogis(-eta_i) * phi)
      y[i] <- if (draw < delta) 0 else if (draw > 1 - delta) 1 else draw
    } else if (fid == 7L) {
      ## Beta, logit link, mean-precision parametrisation (src/gllvmTMB.cpp
      ## fid == 7): mu = plogis(eta), shape1 = mu*phi, shape2 = (1-mu)*phi.
      ## The engine hardcodes logit for this family regardless of link_id
      ## (R/fit-multi.R aborts at fit time on any other link).
      mu_b <- stats::plogis(eta_i)
      phi_b <- if (!is.null(phi_beta) && length(phi_beta) >= tid_1) {
        phi_beta[tid_1]
      } else {
        1
      }
      if (!is.finite(phi_b) || phi_b <= 0) phi_b <- 1
      y[i] <- stats::rbeta(1L, shape1 = mu_b * phi_b, shape2 = (1 - mu_b) * phi_b)
    } else if (fid == 8L) {
      ## Beta-binomial (src/gllvmTMB.cpp fid == 8; same hardcoded-logit note
      ## as fid 7): draw p ~ Beta(a, b) with mu = plogis(eta), a = mu*phi,
      ## b = (1-mu)*phi, then y ~ Binomial(n_trials, p).
      mu_bb <- stats::plogis(eta_i)
      phi_bb <- if (!is.null(phi_betabinom) && length(phi_betabinom) >= tid_1) {
        phi_betabinom[tid_1]
      } else {
        1
      }
      if (!is.finite(phi_bb) || phi_bb <= 0) phi_bb <- 1
      Nt <- if (!is.null(n_trials) && length(n_trials) >= i) n_trials[i] else 1
      if (!is.finite(Nt) || Nt < 1) Nt <- 1
      p_bb <- stats::rbeta(1L, shape1 = mu_bb * phi_bb, shape2 = (1 - mu_bb) * phi_bb)
      y[i] <- stats::rbinom(1L, size = as.integer(round(Nt)), prob = p_bb)
    } else if (fid == 9L) {
      ## Student-t, identity link (src/gllvmTMB.cpp fid == 9): eta IS the
      ## location mu directly. sigma_student is a SCALE, not an sd -- the
      ## draw is eta + sigma_student * rt(df), matching z = (y-eta)/sigma_t
      ## ~ t_df in the exact-residual code.
      sigma_t <- if (!is.null(sigma_student) && length(sigma_student) >= tid_1) {
        sigma_student[tid_1]
      } else {
        1
      }
      df_t <- if (!is.null(df_student) && length(df_student) >= tid_1) {
        df_student[tid_1]
      } else {
        5
      }
      if (!is.finite(sigma_t) || sigma_t <= 0) sigma_t <- 1
      if (!is.finite(df_t) || df_t <= 0) df_t <- 5
      y[i] <- eta_i + sigma_t * stats::rt(1L, df = df_t)
    } else if (fid == 10L) {
      ## Zero-truncated Poisson (src/gllvmTMB.cpp fid == 10): support starts
      ## at y = 1. Exact draw by CDF inversion: u ~ Unif(0,1), target =
      ## u*(1-p0) + p0 lands in [p0, 1), and qpois(target, lambda) inverts
      ## the ordinary Poisson CDF at that target -- exactly the truncated-
      ## CDF inverse restricted above the truncation point.
      lambda_t <- exp(eta_i)
      p0_t <- exp(-lambda_t)
      denom_t <- 1 - p0_t
      if (!is.finite(denom_t) || denom_t <= 0) {
        y[i] <- NA_real_
      } else {
        target <- stats::runif(1L) * denom_t + p0_t
        y[i] <- stats::qpois(target, lambda = lambda_t)
      }
    } else if (fid == 11L) {
      ## Zero-truncated NB2 (src/gllvmTMB.cpp fid == 11): same inversion as
      ## truncated Poisson above. Dispersion is the SEPARATE per-trait
      ## phi_truncnb2 (its own log_phi_truncnb2 PARAMETER_VECTOR), NOT
      ## phi_nbinom2.
      mu_t <- exp(eta_i)
      size_t <- if (!is.null(phi_truncnb2) && length(phi_truncnb2) >= tid_1) {
        phi_truncnb2[tid_1]
      } else {
        NA_real_
      }
      p0_t <- if (is.finite(size_t) && size_t > 0) {
        stats::pnbinom(0, size = size_t, mu = mu_t)
      } else {
        NA_real_
      }
      denom_t <- if (is.finite(p0_t)) 1 - p0_t else NA_real_
      if (!is.finite(denom_t) || denom_t <= 0) {
        y[i] <- NA_real_
      } else {
        target <- stats::runif(1L) * denom_t + p0_t
        y[i] <- stats::qnbinom(target, size = size_t, mu = mu_t)
      }
    } else if (fid == 12L) {
      ## delta_lognormal (hurdle; src/gllvmTMB.cpp fid == 12): ONE shared
      ## eta drives both components -- presence I{y>0} ~ Bernoulli(plogis(eta)),
      ## and log(y) | y>0 ~ Normal(eta, sigma_lognormal_delta) at the SAME
      ## eta (not a separate presence/positive predictor).
      pres <- stats::rbinom(1L, size = 1L, prob = stats::plogis(eta_i))
      if (pres == 1L) {
        sigma_ld <- if (
          !is.null(sigma_lognormal_delta) && length(sigma_lognormal_delta) >= tid_1
        ) {
          sigma_lognormal_delta[tid_1]
        } else {
          1
        }
        if (!is.finite(sigma_ld) || sigma_ld <= 0) sigma_ld <- 1
        y[i] <- exp(eta_i + stats::rnorm(1L, sd = sigma_ld))
      } else {
        y[i] <- 0
      }
    } else if (fid == 13L) {
      ## delta_gamma (hurdle; src/gllvmTMB.cpp fid == 13): same shared-eta
      ## presence draw as delta_lognormal above; positive part has
      ## shape = 1/phi^2, scale = mu*phi^2 (mu = exp(eta), CV(y) = phi).
      pres <- stats::rbinom(1L, size = 1L, prob = stats::plogis(eta_i))
      if (pres == 1L) {
        phi_gd <- if (
          !is.null(phi_gamma_delta) && length(phi_gamma_delta) >= tid_1
        ) {
          phi_gamma_delta[tid_1]
        } else {
          1
        }
        if (!is.finite(phi_gd) || phi_gd <= 0) phi_gd <- 1
        mu_g <- exp(eta_i)
        shape_g <- 1 / (phi_gd^2)
        scale_g <- mu_g * (phi_gd^2)
        y[i] <- stats::rgamma(1L, shape = shape_g, scale = scale_g)
      } else {
        y[i] <- 0
      }
    } else if (fid == 14L) {
      ## ordinal_probit (Hadfield 2015 eqn 9; src/gllvmTMB.cpp fid == 14):
      ## draw the latent y* = eta + N(0, 1) and bin it against the
      ## reconstructed cutpoints tau_1 = 0 .. tau_{K-1} (tau_0 = -Inf,
      ## tau_K = +Inf) -- the SAME cutpoints .gllvmTMB_exact_rq_residuals()
      ## reconstructs. y = k iff tau_{k-1} < y* <= tau_k, so counting how
      ## many cutpoints y* exceeds gives k - 1.
      cuts_t <- if (tid_1 >= 1L && tid_1 <= length(ordinal_full_cuts)) {
        ordinal_full_cuts[[tid_1]]
      } else {
        NULL
      }
      if (is.null(cuts_t)) {
        y[i] <- NA_real_
      } else {
        ystar <- eta_i + stats::rnorm(1L)
        y[i] <- 1L + sum(ystar > cuts_t)
      }
    } else if (fid == 20L) {
      ## ordinal_logit (src/gllvmTMB.cpp fid == 20): identical draw
      ## mechanics to fid 14 above, with the latent error drawn from the
      ## standard logistic distribution (stats::rlogis) instead of N(0, 1).
      cuts_t <- if (tid_1 >= 1L && tid_1 <= length(ordinal_full_cuts)) {
        ordinal_full_cuts[[tid_1]]
      } else {
        NULL
      }
      if (is.null(cuts_t)) {
        y[i] <- NA_real_
      } else {
        ystar <- eta_i + stats::rlogis(1L)
        y[i] <- 1L + sum(ystar > cuts_t)
      }
    } else if (fid == 15L) {
      ## nbinom1, log link. LINEAR mean-variance Var = mu * (1 + phi),
      ## so the dispersion enters the size as size = mu / phi (NOT size =
      ## phi as for NB2): then Var = mu + mu^2/size = mu + mu*phi =
      ## mu*(1 + phi). phi -> 0 gives size -> Inf, recovering Poisson.
      mu <- exp(eta_i)
      phi <- if (is.null(phi_nbinom1)) 1 else phi_nbinom1[tid_1]
      if (mu > 0 && phi > 0) {
        y[i] <- stats::rnbinom(1L, mu = mu, size = mu / phi)
      } else {
        ## Degenerate mu (0) or phi (0, Poisson limit): fall back to a
        ## Poisson draw, which is the phi -> 0 limit of NB1 and handles
        ## mu = 0 (deterministic 0) without an invalid size argument.
        y[i] <- stats::rpois(1L, lambda = mu)
      }
    } else if (fid == 16L) {
      ## Multinomial (softmax) — drawn in the grouped pass below, one categorical
      ## draw per observation-group. Leave y[i] = 0 so it isn't left as NA by
      ## the terminal fallback below (panel Slice-1 correctness).
    } else if (fid == 17L || fid == 18L || fid == 19L) {
      ## Zero-inflated families (Arc D / Design 62): draw a structural zero
      ## with probability zi_t, else draw from the ordinary count kernel
      ## (matches the mixture density in dev/gapclose/arcD/alignment-zi.md
      ## by construction -- the standard ZI simulation identity).
      zi_t <- if (!is.null(zi) && length(zi) >= tid_1) zi[tid_1] else 0
      structural_zero <- stats::rbinom(1L, 1L, zi_t) == 1L
      if (structural_zero) {
        y[i] <- 0
      } else if (fid == 17L) {
        y[i] <- stats::rpois(1L, lambda = exp(eta_i))
      } else if (fid == 18L) {
        mu <- exp(eta_i)
        size <- if (!is.null(phi_nbinom2) && length(phi_nbinom2) >= tid_1) {
          phi_nbinom2[tid_1]
        } else {
          1
        }
        y[i] <- stats::rnbinom(1L, mu = mu, size = size)
      } else {
        p <- stats::plogis(eta_i)
        Nt <- if (!is.null(n_trials) && length(n_trials) >= i) n_trials[i] else 1
        if (!is.finite(Nt) || Nt < 1) Nt <- 1
        y[i] <- stats::rbinom(1L, size = as.integer(round(Nt)), prob = p)
      }
    } else if (fid == 21L) {
      ## censored_poisson (Arc E, #1244; renumbered 2026-09-03 from 20 --
      ## ordinal_logit, PR #1250, holds 20): draw the LATENT (uncensored)
      ## Poisson count, then re-apply this row's OWN censoring design --
      ## the censoring limit is a fixed property of the observation
      ## mechanism (e.g. a detection ceiling), not part of the random draw
      ## itself, so a resimulated dataset keeps the same row-level limits
      ## and only redraws whether each replicate happens to exceed them
      ## (dev/gapclose/arcE/alignment-censored-poisson.md).
      C_i <- if (!is.null(cens_limit) && length(cens_limit) >= i) cens_limit[i] else 0
      y_latent <- stats::rpois(1L, lambda = exp(eta_i))
      y[i] <- if (is.finite(C_i) && C_i >= 1 && y_latent >= C_i) C_i else y_latent
    } else {
      ## Unsupported family (currently only tweedie, fid 6, and anything
      ## unrecognised) — NA, not a Gaussian-on-link-scale substitute
      ## (warned above, once per call, #1079).
      y[i] <- NA_real_
    }
  }

  ## Multinomial (baseline-category logit / softmax) grouped draw. The K-1 contrast
  ## pseudo-rows of one observation are contiguous and share multinom_group_id,
  ## with the baseline category pinned at eta = 0. One categorical draw per group;
  ## a non-baseline draw writes a single 1 into its contrast row (baseline leaves
  ## all L rows at 0), matching the one-hot the TMB softmax likelihood consumes
  ## (src/gllvmTMB.cpp) and the encoding expand_multinomial_response() produces.
  mn_rows <- which(fids == 16L)
  if (length(mn_rows) > 0L) {
    mgid <- fit$tmb_data$multinom_group_id
    if (is.null(mgid)) {
      cli::cli_abort(c(
        "Internal: multinomial rows present but {.code fit$tmb_data$multinom_group_id} is missing.",
        "i" = "Cannot group the softmax contrast rows for a categorical draw.",
        ">" = "Check that {.arg fit} was returned by {.fn gllvmTMB} unmodified; if it was, file an issue at https://github.com/itchyshin/gllvmTMB/issues with a reproducible example and {.code sessionInfo()}."
      ), class = "gllvmTMB_simulate_multinomial_group_missing")
    }
    for (g in split(mn_rows, mgid[mn_rows])) {
      m <- max(0, eta[g])                        # softmax stabiliser over {baseline 0, contrasts}
      p <- exp(c(0, eta[g]) - m)
      p <- p / sum(p)
      kk <- sample.int(length(p), 1L, prob = p)  # 1 = baseline (no write); 2..K -> contrast row
      if (kk > 1L) y[g[kk - 1L]] <- 1
    }
  }
  y
}

#' Is the fit's SPDE spatial tier one that `simulate()` can redraw?
#'
#' Redrawable: the per-trait field (`spatial_indep()`, `spatial_scalar()`), the
#' low-rank `spatial_latent()` fields with or without the per-trait unique
#' companion, the slope-augmented blocks, and the `spatial_slope()`
#' response-column field. Rho-enabled spatial fits carry their own redraw route.
#'
#' @keywords internal
#' @noRd
.spde_redrawable <- function(fit) {
  if (!is.null(fit$source_strength) || !is.list(fit$tmb_data)) {
    return(FALSE)
  }
  isTRUE(fit$use$spde) || .spde_slope_on(fit, "use_spde_slope") ||
    .spde_slope_on(fit, "use_spde_latent_slope")
}

#' @keywords internal
#' @noRd
.spde_slope_on <- function(fit, flag) {
  v <- fit$tmb_data[[flag]]
  length(v) == 1L && !is.na(v) && as.integer(v) == 1L
}

#' Draw the SPDE spatial contribution to the linear predictor
#'
#' With `Q = kappa^4 M0 + 2 kappa^2 M1 + M2`, the per-trait path draws
#' `omega_t ~ N(0, (tau_t^2 Q)^-1)`; the `spatial_latent()` path draws `K`
#' shared fields `~ N(0, Q^-1)` (tau is absorbed into `Lambda_spde`) and maps
#' them through `Lambda_spde`, adding the per-trait field when
#' `spde_lv_unique == 1`. Mirrors the template's eta construction.
#'
#' Slope-augmented blocks: the `C` fields are jointly
#' `N(0, Sigma_field (x) Q^-1)` and enter eta through `Z_spde_aug`
#' (`spatial_slope()` also rescales each response's projection to unit
#' variance). The `spatial_latent(1 + x)` fields are independent `N(0, Q^-1)`,
#' mapped through `Lambda_spde_slope` and `Z_spde_lat`. When both slope
#' blocks are on, their contributions add.
#'
#' @keywords internal
#' @noRd
.simulate_spde_field <- function(fit) {
  if (!.spde_redrawable(fit)) {
    stop("Internal SPDE redraw was requested for a fit it cannot redraw.",
      call. = FALSE)
  }
  td <- fit$tmb_data
  par <- fit$tmb_obj$env$parList(fit$opt$par)
  kappa <- exp(as.numeric(par$log_kappa_spde[[1L]]))
  n_mesh <- ncol(td$A_proj)
  if (n_mesh < 1L) {
    stop("Internal SPDE parameter dimensions do not match the fitted mesh.",
      call. = FALSE)
  }
  Q <- kappa^4 * as.matrix(td$spde_M0) +
    2 * kappa^2 * as.matrix(td$spde_M1) + as.matrix(td$spde_M2)
  U <- tryCatch(chol(Q), error = function(e) NULL)
  if (is.null(U)) {
    stop("The fitted SPDE precision matrix could not be factorized for unconditional simulation.",
      call. = FALSE)
  }
  trait <- td$trait_id + 1L
  out <- numeric(length(trait))
  ## Projected draws of `n` independent fields with precision Q.
  draw_fields <- function(n) {
    as.matrix(td$A_proj %*%
      backsolve(U, matrix(stats::rnorm(n_mesh * n), n_mesh, n)))
  }
  ## The two slope engines can be on together (`spatial_latent(1 + x,
  ## unique = TRUE)`, or the explicit latent + unique pair): the template adds
  ## both to eta, so accumulate and return only after both.
  slope_on <- .spde_slope_on(fit, "use_spde_slope")
  latent_slope_on <- .spde_slope_on(fit, "use_spde_latent_slope")
  if (slope_on) {
    if (.spde_slope_on(fit, "use_spde_dep_slope")) {
      S <- as.matrix(fit$report$Sigma_field)
    } else {
      S <- diag(as.numeric(fit$report$sd_spde_b)^2,
        nrow = length(fit$report$sd_spde_b))
      if (nrow(S) == 2L) {
        S[1L, 2L] <- S[2L, 1L] <-
          as.numeric(fit$report$cor_spde_b) * sqrt(S[1L, 1L] * S[2L, 2L])
      }
    }
    ## Symmetric square root: stays defined when a correlation is near 1.
    e <- eigen(S, symmetric = TRUE)
    root <- e$vectors %*% (sqrt(pmax(e$values, 0)) * t(e$vectors))
    fields <- draw_fields(nrow(S)) %*% root
    contrib <- rowSums(fields * td$Z_spde_aug)
    if (.spde_slope_on(fit, "use_spatial_column_slope")) {
      contrib <- contrib /
        sqrt(as.numeric(fit$report$spatial_column_variance_raw)[trait])
    }
    out <- out + contrib
  }
  if (latent_slope_on) {
    d <- as.integer(td$d_spde_slope)
    n_lhs <- as.integer(td$n_lhs_cols_spde_lat)
    Lambda <- array(as.numeric(fit$report$Lambda_spde_slope),
      c(td$n_traits, d, n_lhs))
    for (k in seq_len(n_lhs)) {
      fields <- draw_fields(d)
      for (f in seq_len(d)) {
        out <- out + td$Z_spde_lat[, k] * Lambda[trait, f, k] * fields[, f]
      }
    }
  }
  ## A slope block replaces the intercept-only tier.
  if (slope_on || latent_slope_on) {
    return(out)
  }
  n_lv <- as.integer(td$spde_lv_k %||% 0L)
  if (n_lv == 0L || identical(as.integer(td$spde_lv_unique %||% 0L), 1L)) {
    tau <- exp(as.numeric(par$log_tau_spde))
    if (length(tau) != td$n_traits) {
      stop("Internal SPDE parameter dimensions do not match the fitted mesh.",
        call. = FALSE)
    }
    omega <- matrix(0, nrow = n_mesh, ncol = td$n_traits)
    for (t in seq_len(td$n_traits)) {
      omega[, t] <- backsolve(U, stats::rnorm(n_mesh)) / tau[[t]]
    }
    projected <- as.matrix(td$A_proj %*% omega)
    out <- out + projected[cbind(seq_along(trait), trait)]
  }
  if (n_lv > 0L) {
    Lambda <- as.matrix(fit$report$Lambda_spde)
    for (k in seq_len(n_lv)) {
      field <- as.numeric(td$A_proj %*% backsolve(U, stats::rnorm(n_mesh)))
      out <- out + Lambda[cbind(trait, k)] * field
    }
  }
  out
}

#' @keywords internal
#' @noRd
.check_simulate_unconditional <- function(fit) {
  handled <- c(
    "rr_B", "diag_B", "rr_W", "diag_W", "propto",
    "lv_B", "phylo_rr", "phylo_diag", "diag_species", "re_int",
    ## The temporal tier is redrawn by the temporal branch above rather than
    ## .simulate_eta_unconditional(); count it as covered when determining
    ## whether the remaining tiers can be redrawn.
    "temporal"
  )
  if (identical(fit$source_strength$source, "spatial") ||
      .spde_redrawable(fit)) {
    handled <- c(handled, "spde")
  }
  if (.spde_redrawable(fit)) {
    handled <- c(handled, "spde_slope", "spde_dep_slope",
                 "spde_latent_slope", "spatial_column_slope")
  }
  if (is.list(fit$tmb_data)) {
    # Mode descriptors do not add another field. Actual engine flags are the
    # authority, so folded Psi and indep/dep cannot force a silent fallback.
    return(list(can_redraw = !length(.gllvmTMB_predict_unhandled_re_tiers(fit,handled)),
      unhandled = .gllvmTMB_predict_unhandled_re_tiers(fit,handled)))
  }
  active <- names(fit$use)[vapply(fit$use, isTRUE, logical(1))]
  unhandled <- setdiff(active, handled)
  list(
    can_redraw = length(unhandled) == 0L,
    unhandled = unhandled
  )
}

#' @keywords internal
#' @noRd
.simulate_eta_unconditional <- function(fit) {
  ## Fixed-effects part: eta_fix = X b_fix, plus the known offset. The offset
  ## is stored row-aligned with X_fix, so it needs no re-evaluation here.
  ## Omitting it would redraw responses from a predictor the fit never used --
  ## silently wrong rather than an error, and it would propagate into
  ## bootstrap_Sigma() and coverage_study(), which both redraw through here.
  X <- fit$tmb_data$X_fix
  b_fix <- .gllvmTMB_b_fix_values(fit)
  eta <- as.numeric(X %*% b_fix) + .gllvmTMB_offset_vec(fit)

  trait_id <- fit$tmb_data$trait_id + 1L # 1-indexed
  n_traits <- fit$tmb_data$n_traits

  ## rr_B + diag_B at unit (site) level -------------------------------
  if (isTRUE(fit$use$rr_B) || isTRUE(fit$use$diag_B)) {
    site_id <- fit$tmb_data$site_id + 1L
    n_sites <- fit$tmb_data$n_sites
    if (isTRUE(fit$use$rr_B)) {
      d_B <- fit$tmb_data$d_B
      Lambda_B <- fit$report$Lambda_B # (n_traits x d_B)
      score_B <- matrix(stats::rnorm(d_B * n_sites), d_B, n_sites)
      ## Predictor-informed latent scores (lv): the fitted mean X_lv alpha is
      ## deterministic, so add it to the redrawn innovation before the loading
      ## map. This is what a parametric B_lv bootstrap needs to span the effect.
      if (isTRUE(fit$use$lv_B)) {
        U_lv_mean_B <- as.matrix(fit$report$U_lv_mean_B) # (n_sites x d_B)
        score_B <- score_B + t(U_lv_mean_B)
      }
      ## eta[i] += sum_k Lambda_B[t_i, k] * score_B[k, s_i]
      contrib <- rowSums(
        Lambda_B[trait_id, , drop = FALSE] *
          t(score_B[, site_id, drop = FALSE])
      )
      eta <- eta + contrib
    }
    if (isTRUE(fit$use$diag_B)) {
      sd_B <- fit$report$sd_B # length n_traits
      s_B_new <- matrix(stats::rnorm(n_traits * n_sites), n_traits, n_sites)
      s_B_new <- s_B_new * sd_B # row t scaled by sd_B[t]
      eta <- eta + s_B_new[cbind(trait_id, site_id)]
    }
  }

  ## rr_W + diag_W at within-unit (site_species) level ---------------
  if (isTRUE(fit$use$rr_W) || isTRUE(fit$use$diag_W)) {
    sse_id <- fit$tmb_data$site_species_id + 1L
    n_sse <- fit$tmb_data$n_site_species
    if (isTRUE(fit$use$rr_W)) {
      d_W <- fit$tmb_data$d_W
      Lambda_W <- fit$report$Lambda_W # (n_traits x d_W)
      z_W_new <- matrix(stats::rnorm(d_W * n_sse), d_W, n_sse)
      contrib <- rowSums(
        Lambda_W[trait_id, , drop = FALSE] *
          t(z_W_new[, sse_id, drop = FALSE])
      )
      eta <- eta + contrib
    }
    if (isTRUE(fit$use$diag_W)) {
      sd_W <- fit$report$sd_W
      s_W_new <- matrix(stats::rnorm(n_traits * n_sse), n_traits, n_sse)
      s_W_new <- s_W_new * sd_W
      eta <- eta + s_W_new[cbind(trait_id, sse_id)]
    }
  }

  ## propto: single-factor phylogeny via Cphy precision matrix --------
  ## p_phy ~ MVN(0, lam_phy * Cphy) per trait, where Cphy = inv(Cphy_inv).
  ## Sample: chol(Cphy_inv) = U => P = U^T U. If z ~ N(0,1) then
  ## u = backsolve(U, z) has Cov(u) = (U^T U)^{-1} = P^{-1} = Cphy.
  if (isTRUE(fit$use$propto)) {
    sp_id <- fit$tmb_data$species_id + 1L
    n_species <- fit$tmb_data$n_species
    lam_phy <- as.numeric(fit$report$lam_phy)
    if (!is.null(fit$source_strength)) {
      p_phy_new <- sqrt(lam_phy)*.structured_rho_scores(fit,n_traits,redraw=TRUE)
    } else {
      P <- as.matrix(fit$tmb_data$Cphy_inv)
      U <- chol(P)
      p_phy_new <- matrix(0, n_species, n_traits)
      for (t in seq_len(n_traits)) {
        p_phy_new[, t] <- sqrt(lam_phy) * backsolve(U, stats::rnorm(n_species))
      }
    }
    eta <- eta + p_phy_new[cbind(sp_id, trait_id)]
  }

  ## phylo_rr: reduced-rank phylogenetic latent factors. g_phy[, k] ~ MVN(0, A)
  ## on the augmented node set (precision Ainv_phy_rr = A^{-1}); mapped to obs via
  ## species_aug_id and the phylo loadings Lambda_phy. Draw via the precision
  ## Cholesky: backsolve(chol(A^{-1}), z) has covariance (A^{-1})^{-1} = A.
  if (identical(fit$source_strength$source,"spatial")) {
    effect <- .structured_rho_spatial_contribution(fit,redraw=TRUE)
    eta <- eta + effect[cbind(fit$tmb_data$spatial_rho_group_id+1L,trait_id)]
  } else if (!is.null(fit$source_strength)) {
    effect <- .structured_rho_contribution(fit,redraw=TRUE)
    eta <- eta + effect[cbind(fit$tmb_data$species_id+1L,trait_id)]
  } else if (isTRUE(fit$use$phylo_rr)) {
    d_phy <- fit$tmb_data$d_phy
    n_aug <- fit$tmb_data$n_aug_phy
    Lambda_phy <- fit$report$Lambda_phy # (n_traits x d_phy)
    U_phy <- chol(as.matrix(fit$tmb_data$Ainv_phy_rr))
    sp_aug_id <- fit$tmb_data$species_aug_id + 1L
    g_phy_new <- matrix(0, n_aug, max(d_phy, 1L))
    for (k in seq_len(d_phy)) {
      g_phy_new[, k] <- backsolve(U_phy, stats::rnorm(n_aug))
    }
    contrib <- rowSums(
      Lambda_phy[trait_id, , drop = FALSE] *
        g_phy_new[sp_aug_id, , drop = FALSE]
    )
    eta <- eta + contrib
  }

  if (is.null(fit$source_strength) && isTRUE(fit$use$phylo_diag)) {
    scores <- .structured_rho_scores(fit,n_traits,"g_phy_diag","g_phy_diag_iid",redraw=TRUE)
    eta <- eta + scores[cbind(fit$tmb_data$species_id+1L,trait_id)]*fit$report$sd_phy_diag[trait_id]
  }

  ## SPDE spatial tier (per-trait or low-rank fields), redrawn from the exact
  ## fitted Q precision. This also serves the one composed spatial route
  ## admitted with temporal covariance, `temporal_indep() + spatial_indep()`.
  if (.spde_redrawable(fit)) {
    eta <- eta + .simulate_spde_field(fit)
  }

  if (isTRUE(fit$use$re_int)) {
    td <- fit$tmb_data
    for (k in seq_len(td$n_re_int_terms)) {
      effect <- stats::rnorm(td$re_int_n_groups[k],sd=exp(fit$report$log_sigma_re_int[k]))
      eta <- eta + effect[td$re_int_group_id[,k]+1L]
    }
  }

  ## diag_species: non-phylogenetic species random effect (Stage-3, cpp l.959):
  ## q_sp[t, s] ~ N(0, sd_q[t]) iid over (trait, species).
  if (isTRUE(fit$use$diag_species)) {
    sp_id <- fit$tmb_data$species_id + 1L
    n_species <- fit$tmb_data$n_species
    sd_q <- as.numeric(fit$report$sd_q) # length n_traits
    q_new <- matrix(stats::rnorm(n_traits * n_species), n_traits, n_species)
    q_new <- q_new * sd_q
    eta <- eta + q_new[cbind(trait_id, sp_id)]
  }

  eta
}


#' Print a quick convergence and parameter sanity report
#'
#' Use `sanity_multi()` as the fast first screen after fitting. It
#' prints, and returns invisibly, pass / warn status flags covering
#' optimiser convergence, max gradient component, Hessian definiteness,
#' parameter standard errors, and identifiability of the `latent()`
#' loadings. For report tables use [check_gllvmTMB()]; for a broader
#' human-readable summary use [gllvmTMB_diagnose()].
#'
#' Scope: fast numerical and loading-shape checks for fitted models.
#' A PASS here does not prove interval calibration or latent-rank
#' identifiability; use target-explicit known-DGP simulation studies for
#' those heavier questions.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param gradient_thresh Maximum allowed absolute gradient component.
#'   Default 0.01.
#' @param se_thresh Threshold above which a parameter SE is flagged as
#'   suspiciously large. Default 100.
#' @return Invisibly a list of diagnostic results.
#' @export
sanity_multi <- function(object, gradient_thresh = 1e-2, se_thresh = 100) {
  if (!inherits(object, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(object)
  }
  is_mspl <- .gllvmTMB_is_mspl(object)
  flags <- list()

  ## 1-2. Convergence and max gradient. #1092: on a ridged fit the raw
  ## `tmb_obj$gr()` reports the UNPENALISED gradient at the PENALISED optimum
  ## (|lambda|/tau^2, not ~0), so the gradient check must judge the objective
  ## the fit actually optimised. #1352: a gradient that errors or is not finite
  ## is reported (max |gr| = NA), never passed to `if()`, and `converged` comes
  ## from the same builder as `fit_health` so the two reports agree.
  ## The gradient is projected onto the optimiser's limits, as in `fit_health`.
  g <- tryCatch(
    .gllvmTMB_health_gradient(object)$gradient,
    error = function(e) NA_real_
  )
  grad_finite <- length(g) > 0L && all(is.finite(g))
  flags$max_gradient <- if (grad_finite) max(abs(g)) else NA_real_
  ## An AGHQ route that measured its own convergence is judged on that record.
  aghq_record <- if (is_mspl) NULL else .aghq_measured_record(object)
  flags$converged <- if (is.null(aghq_record)) {
    isTRUE(.gllvmTMB_build_fit_health(object)$converged && grad_finite)
  } else {
    aghq_record$converged
  }
  flags$aghq_record <- aghq_record
  cat(sprintf(
    "%-44s %s\n",
    if (is.null(aghq_record)) {
      "Converged (optimiser, objective, gradient):"
    } else {
      "Converged (AGHQ record):"
    },
    if (flags$converged) "PASS" else "FAIL"
  ))
  if (!is.null(aghq_record)) {
    cat(sprintf("%-44s %s\n", "AGHQ stop reason:", aghq_record$stop_reason))
    unique_zero <- .aghq_unique_sd_at_zero(object)
    if (!is.null(unique_zero)) {
      flags$unique_sd_at_zero <- unique_zero
      cat(sprintf("%-44s %d of %d\n", "Unique SDs at zero:",
                  unique_zero[["zero"]], unique_zero[["total"]]))
    }
  }
  if (grad_finite) {
    cat(sprintf(
      "%-44s %s (max |gr| = %.3g%s)\n",
      sprintf("Max |gradient| < %.1e:", gradient_thresh),
      if (flags$max_gradient < gradient_thresh) "PASS" else "WARN",
      flags$max_gradient,
      if (isTRUE(object$aghq$penalised)) ", penalised objective" else ""
    ))
  } else {
    cat(sprintf(
      "%-44s %s\n",
      sprintf("Max |gradient| < %.1e:", gradient_thresh),
      "FAIL (gradient not finite)"
    ))
  }

  ## 3. Hessian PD-ness
  sdreport_ok <- !is.null(object$sd_report)
  flags$sdreport_ok <- sdreport_ok
  if (!sdreport_ok) {
    flags$sdreport_error <- object$sdreport_error %||% "sdreport unavailable"
  }
  pd <- if (is_mspl) {
    NA
  } else {
    isTRUE(.gllvmTMB_pd_hessian(object))
  }
  flags$pd_hessian <- pd
  no_se_route <- !is.null(aghq_record) && !sdreport_ok
  if (no_se_route) flags$pd_hessian <- NA
  cat(sprintf(
    "%-44s %s\n",
    "Hessian positive-definite:",
    if (is_mspl) "WITHHELD (MSPL point estimate)" else if (no_se_route) {
      "NOT APPLICABLE (no standard errors on this AGHQ route)"
    } else if (pd) "PASS" else "WARN"
  ))
  if (!sdreport_ok && !is_mspl && !no_se_route) {
    cat(sprintf(
      "%-44s WARN (%s)\n",
      "sdreport available:",
      flags$sdreport_error
    ))
  }

  ## 4. Largest fixed-effect SE
  se <- if (is_mspl) {
    NA_real_
  } else if (sdreport_ok) {
    tryCatch(
      .gllvmTMB_b_fix_se(object),
      error = function(e) NA_real_
    )
  } else {
    NA_real_
  }
  flags$max_se <- if (length(se) == 0 || all(is.na(se))) {
    NA_real_
  } else {
    max(se, na.rm = TRUE)
  }
  if (is_mspl) {
    cat(sprintf(
      "%-44s %s\n",
      sprintf("Max fixed-effect SE < %g:", se_thresh),
      "WITHHELD (MSPL point estimate)"
    ))
  } else {
    cat(sprintf(
      "%-44s %s (max SE = %.3g)\n",
      sprintf("Max fixed-effect SE < %g:", se_thresh),
      if (no_se_route) "NOT APPLICABLE" else if (!is.na(flags$max_se) && flags$max_se < se_thresh) "PASS" else "WARN",
      flags$max_se
    ))
  }

  ## 5. latent loadings: are any near-zero?
  if (object$use$rr_B) {
    diag_B <- diag(object$report$Lambda_B[
      seq_len(object$d_B),
      seq_len(object$d_B),
      drop = FALSE
    ])
    flags$rr_B_min_loading <- min(abs(diag_B))
    b_lbl <- if (!is.null(object$unit_col)) object$unit_col else "unit"
    cat(sprintf(
      "%-44s %s (min |Lambda_B diag| = %.3g)\n",
      sprintf("latent(%s, d=%d) diag loadings non-zero:", b_lbl, object$d_B),
      if (flags$rr_B_min_loading > 1e-3) "PASS" else "WARN",
      flags$rr_B_min_loading
    ))
  }
  if (object$use$rr_W) {
    diag_W <- diag(object$report$Lambda_W[
      seq_len(object$d_W),
      seq_len(object$d_W),
      drop = FALSE
    ])
    flags$rr_W_min_loading <- min(abs(diag_W))
    w_lbl <- if (!is.null(object$unit_obs_col)) {
      object$unit_obs_col
    } else {
      "site_species"
    }
    cat(sprintf(
      "%-44s %s (min |Lambda_W diag| = %.3g)\n",
      sprintf("latent(%s, d=%d) diag loadings non-zero:", w_lbl, object$d_W),
      if (flags$rr_W_min_loading > 1e-3) "PASS" else "WARN",
      flags$rr_W_min_loading
    ))
  }

  ## 6. Gaussian latent Heywood / near-zero uniqueness (Refs #2289)
  heywood_tiers <- tryCatch(
    .gllvmTMB_heywood_uniqueness_tiers(object),
    error = function(e) list()
  )
  heywood_flagged <- character(0L)
  for (tr in heywood_tiers) {
    bad <- tr$traits[tr$flagged]
    if (length(bad) > 0L) {
      heywood_flagged <- c(
        heywood_flagged,
        paste0(tr$level, ": ", paste(bad, collapse = ", "))
      )
    }
  }
  if (length(heywood_flagged) > 0L) {
    flags$heywood_uniqueness <- heywood_flagged
    cat(sprintf(
      "%-44s WARN (%s)
",
      "Gaussian latent Heywood uniqueness:",
      paste(heywood_flagged, collapse = "; ")
    ))
  }

  invisible(flags)
}


## ---- predict(newdata=) support helpers (#1132) ------------------------------

#' Random-effect matrix for `predict(newdata=)`
#'
#' TMB reports only *free* random effects in `last.par.best`. When every trait's
#' `diag_B` / `diag_W` row is mapped off (single-trial binomial under the Psi
#' gate, for example), `s_B` or `s_W` can be absent from that vector, and
#' `matrix(numeric(0), ...)` becomes an all-`NA` grid (the #1982 defect).
#' `parList()` still carries the full internal array with pinned rows at zero,
#' matching what enters `report$eta`. If neither source has a matrix of the
#' expected size, stop: zeros would silently drop the term from the prediction.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_predict_random_effect_matrix <- function(object, par, name, n_row, n_col) {
  len <- n_row * n_col
  par_slice <- par[names(par) == name]
  if (length(par_slice) == len) {
    return(matrix(as.numeric(par_slice), nrow = n_row, ncol = n_col))
  }
  ## `par` is the full vector, so it goes to `parList(par = )`; the first
  ## argument of `parList()` takes the fixed parameters only.
  pl <- object$tmb_obj$env$parList(par = par)
  mat <- pl[[name, exact = TRUE]]
  if (is.matrix(mat) && identical(dim(mat), as.integer(c(n_row, n_col)))) {
    return(mat)
  }
  found <- if (is.null(mat)) {
    "no such block"
  } else {
    paste(dim(mat) %||% length(mat), collapse = " x ")
  }
  cli::cli_abort(c(
    "Cannot read the fitted random effects {.field {name}} for {.arg newdata}.",
    "x" = "Expected a {n_row} x {n_col} matrix; the fit has {found}.",
    ">" = "Refit the model with this version of {.pkg gllvmTMB}, or pass {.code re_form = ~0} to {.fn predict} for the fixed-effects-only prediction."
  ), class = "gllvmTMB_predict_random_effect_mismatch")
}

#' Warn about arguments that `predict()` received in `...` and ignored
#'
#' `predict.gllvmTMB_multi()` uses no argument from `...`, so anything there is
#' dropped. The near-miss spelling `se_fit` is the easy one to hit and
#' silently return a different quantity (#1414), so the warning names the
#' argument to use instead. `re.form` is accepted as an alias of `re_form`
#' (#1911) and must be removed from `dots` before this runs.
#' @noRd
.gllvmTMB_predict_warn_unused <- function(dots) {
  if (length(dots) == 0L) return(invisible(NULL))
  nm <- names(dots)
  if (is.null(nm)) nm <- rep("", length(dots))
  hint <- c(se_fit = "se.fit")
  items <- ifelse(nzchar(nm), nm, "<unnamed>")
  bullets <- vapply(seq_along(items), function(i) {
    if (items[i] %in% names(hint)) {
      sprintf("`%s` is not an argument of predict(); use `%s`.",
              items[i], hint[[items[i]]])
    } else {
      sprintf("`%s` is not an argument of predict() and was ignored.", items[i])
    }
  }, character(1))
  cli::cli_warn(c(
    "{.fn predict} ignored {length(items)} unused argument{?s} passed in {.arg ...}.",
    stats::setNames(.gllvmTMB_cli_escape(bullets), rep("!", length(bullets)))
  ), class = "gllvmTMB_predict_unused_arg")
  invisible(NULL)
}

#' Is `re_form` a request to drop the random effects?
#'
#' The roxygen for [predict.gllvmTMB_multi()] promises that `~ 0` *or* `NA`
#' gives the fixed-effects-only prediction. Before #1132 only the literal
#' `~0` was recognised, so `NA` -- a documented form -- and numeric `0`
#' silently returned the full conditional predictor. Anything else is not a
#' supported form; warn rather than silently including the random effects,
#' which is how `~1` used to pass unnoticed.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_re_form_is_zero <- function(re_form) {
  if (inherits(re_form, "formula")) {
    flat <- gsub("[[:space:]]", "", paste(deparse(re_form), collapse = ""))
    if (identical(flat, "~0")) return(TRUE)
    if (identical(flat, "~.")) return(FALSE)
    cli::cli_warn(c(
      "{.arg re_form} value {.code {flat}} is not a supported form.",
      "i" = "Supported: {.code ~.} (all random effects), {.code ~0} or {.val NA} (fixed effects only).",
      "!" = "Including all random effects."
    ), class = "gllvmTMB_predict_re_form_unsupported")
    return(FALSE)
  }
  if (is.null(re_form)) return(FALSE)
  if (length(re_form) == 1L && is.na(re_form)) return(TRUE)
  if (is.numeric(re_form) && length(re_form) == 1L && isTRUE(re_form == 0)) {
    return(TRUE)
  }
  cli::cli_warn(c(
    "{.arg re_form} must be a formula or {.val NA}; got {.cls {class(re_form)}}.",
    "i" = "Supported: {.code ~.} (all random effects), {.code ~0} or {.val NA} (fixed effects only).",
    "!" = "Including all random effects."
  ), class = "gllvmTMB_predict_re_form_unsupported")
  FALSE
}

#' Per-row (family, link) ids for `newdata`
#'
#' `family_id_vec` / `link_id_vec` are a deterministic function of the fit's
#' `family_var` column (see `gllvmTMB()`), never of the trait. Reducing them
#' to a per-trait modal id -- the pre-#1132 behaviour -- cannot represent an
#' [isdm_sources()] fit, where the family varies by *source within* trait: the
#' detection arm silently received the count arm's inverse link.
#'
#' Returns `NULL` (caller falls back to the per-trait route) whenever the
#' mapping cannot be established exactly, so single-family and by-trait fits
#' are untouched.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_newdata_family_ids <- function(object, nd) {
  fid_vec <- object$tmb_data$family_id_vec
  lid_vec <- object$tmb_data$link_id_vec
  if (is.null(fid_vec) || is.null(lid_vec)) return(NULL)
  fam_var <- attr(object$family_input, "family_var") %||% "family"
  if (!fam_var %in% names(nd) || !fam_var %in% names(object$data)) return(NULL)
  train_lvl <- as.character(object$data[[fam_var]])
  if (length(train_lvl) != length(fid_vec)) return(NULL)
  lvls <- unique(train_lvl)
  key <- match(train_lvl, lvls)
  fid_by <- integer(length(lvls))
  lid_by <- integer(length(lvls))
  for (k in seq_along(lvls)) {
    rows <- which(key == k)
    ## The (family, link) pair must be unique within a level, and is taken
    ## together -- reducing family and link separately can synthesise a
    ## combination that never occurred in the data.
    if (length(unique(fid_vec[rows])) != 1L ||
          length(unique(lid_vec[rows])) != 1L) {
      return(NULL)
    }
    fid_by[k] <- as.integer(fid_vec[rows[1L]])
    lid_by[k] <- as.integer(lid_vec[rows[1L]])
  }
  idx <- match(as.character(nd[[fam_var]]), lvls)
  if (anyNA(idx)) return(NULL)
  list(fid = fid_by[idx], lid = lid_by[idx])
}

#' Per-row family metadata for `simulate(newdata = )`
#'
#' Mirrors the `(family_id, link_id)` resolution on the `predict()` `newdata`
#' path: family-selector column when present, else a single-family constant,
#' else the per-trait modal ids. Returns `NULL` when any row cannot be resolved
#' (mixed-family fits without the selector column and without traits).
#'
#' @keywords internal
#' @noRd
.gllvmTMB_newdata_simulate_row_meta <- function(object, nd, n) {
  if (n < 1L) return(NULL)
  fid_train <- object$tmb_data$family_id_vec
  lid_train <- object$tmb_data$link_id_vec
  if (is.null(fid_train) || is.null(lid_train)) return(NULL)

  trait_col <- object$trait_col
  has_trait <- !is.null(trait_col) && trait_col %in% names(nd)
  if (has_trait) {
    fitted_levels <- levels(object$data[[trait_col]])
    trait_idx <- match(as.character(nd[[trait_col]]), fitted_levels)
    if (anyNA(trait_idx)) return(NULL)
  } else if (object$n_traits == 1L) {
    trait_idx <- rep(1L, n)
  } else {
    return(NULL)
  }

  per_row <- .gllvmTMB_newdata_family_ids(object, nd)
  if (!is.null(per_row)) {
    fids <- per_row$fid
    lids <- per_row$lid
  } else if (length(unique(fid_train)) == 1L) {
    fids <- rep(as.integer(fid_train[1L]), n)
    lids <- rep(as.integer(lid_train[1L]), n)
  } else if (has_trait) {
    n_tr <- length(fitted_levels)
    fid_by_trait <- integer(n_tr)
    lid_by_trait <- integer(n_tr)
    tids_train <- object$tmb_data$trait_id
    for (t in seq_len(n_tr)) {
      rows_t <- which((tids_train + 1L) == t)
      if (length(rows_t) == 0L) {
        fid_by_trait[t] <- fid_train[1L]
        lid_by_trait[t] <- lid_train[1L]
      } else {
        fid_by_trait[t] <- .modal_integer_id(fid_train[rows_t], fid_train[1L])
        lid_by_trait[t] <- .modal_integer_id(lid_train[rows_t], lid_train[1L])
      }
    }
    fids <- fid_by_trait[trait_idx]
    lids <- lid_by_trait[trait_idx]
  } else {
    return(NULL)
  }

  n_trials_out <- NULL
  train_trials <- object$tmb_data$n_trials
  if ("weights" %in% names(nd)) {
    n_trials_out <- as.numeric(nd[["weights"]])
  } else if (!is.null(train_trials) &&
             length(train_trials) == length(fid_train) &&
             length(unique(train_trials)) == 1L) {
    n_trials_out <- rep(as.numeric(train_trials[1L]), n)
  }

  list(
    family_id_vec = as.integer(fids),
    link_id_vec = as.integer(lids),
    trait_id = trait_idx - 1L,
    n_trials = n_trials_out
  )
}

#' SPDE mesh projector at `newdata` rows
#'
#' Rebuilds the row-to-mesh projector with `fmesher::fm_basis()` on the stored
#' mesh -- the same call that built `A_st` in the first place (R/mesh.R) -- so
#' training coordinates reproduce the fitted `A_proj` exactly, and new
#' coordinates project off-mesh for free. Every SPDE tier re-added on the
#' `newdata` path projects through this one function, so they share one
#' projector and one outside-hull warning.
#'
#' Returns `NULL` when the rows cannot be projected (no mesh, coordinates
#' absent from `newdata`), leaving the caller to report the omission.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_spde_newdata_projector <- function(object, nd) {
  mesh <- object$mesh
  if (is.null(mesh) || is.null(mesh$mesh) || is.null(mesh$xy_cols)) return(NULL)
  if (!all(mesh$xy_cols %in% names(nd))) return(NULL)
  loc <- tryCatch(
    .gllvm_mesh_coordinates(nd, mesh$xy_cols),
    error = function(e) NULL
  )
  if (is.null(loc)) return(NULL)
  A <- tryCatch(
    fmesher::fm_basis(mesh$mesh, loc = loc),
    error = function(e) NULL
  )
  if (is.null(A) || nrow(A) != nrow(nd)) return(NULL)

  ## fmesher returns an all-zero basis row for a location outside the mesh
  ## hull, so the field silently becomes 0 there -- indistinguishable from a
  ## field that is genuinely near zero, and the reader has no way to tell a
  ## blank patch of map from a cold one. `make_mesh()` rejects such rows at
  ## fit time, so predict() must not be quietly more permissive than the fit.
  row_mass <- Matrix::rowSums(A)
  n_outside <- sum(!is.finite(row_mass) | abs(row_mass) < 1e-8)
  if (n_outside > 0L) {
    cli::cli_warn(c(
      "{n_outside} {.arg newdata} row{?s} fall outside the mesh hull.",
      "x" = "The spatial field is exactly 0 there -- not estimated, and not distinguishable from a field that is genuinely near zero.",
      "i" = "Restrict {.arg newdata} to the meshed domain, or rebuild the mesh to cover it."
    ), class = "gllvmTMB_predict_newdata_outside_mesh")
  }
  A
}

#' SPDE field contribution at `newdata` rows
#'
#' Mirrors the template's spatial block: the projected field is
#' `A_omega(o, t) = (A_proj %*% omega_spde)(o, t)` (src/gllvmTMB.cpp:2418-2423),
#' entering eta per row at src/gllvmTMB.cpp:2518-2528 -- the per-trait field
#' when `spde_lv_k == 0`, the low-rank `sum_k Lambda_spde(t, k) * A_omega_lv(o, k)`
#' when `spde_lv_k >= 1`, and both when `spde_lv_unique == 1`.
#'
#' The projector is rebuilt with `fmesher::fm_basis()` on the stored mesh --
#' the same call that built `A_st` in the first place (R/mesh.R) -- so training
#' coordinates reproduce the fitted projection exactly, and new coordinates
#' project off-mesh for free.
#'
#' Returns `NULL` when the field cannot be projected (no mesh, coordinates
#' absent from `newdata`), leaving the caller to report the omission.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_spde_newdata_contrib <- function(object, nd, tr_id) {
  if (!isTRUE(object$use$spde)) return(NULL)
  if(identical(object$source_strength$source,"spatial")) {
    strength <- object$source_strength
    ids <- match(as.character(nd[[strength$grouping]]),strength$labels)
    if(length(ids)!=nrow(nd) || anyNA(ids)) cli::cli_abort(c(
      "Prediction for an attenuated spatial source currently requires known location groups.",
      "i"="Supply the fitted location identifier; prediction at new locations is not yet supported for rho-enabled spatial models."
    ),class="gllvmTMB_structured_rho_spatial_prediction")
    xy <- object$mesh$xy_cols
    if(all(xy %in% names(nd))) {
      original <- object$data[match(strength$labels,as.character(object$data[[strength$grouping]])),xy,drop=FALSE]
      if(!isTRUE(all.equal(unname(as.matrix(nd[,xy,drop=FALSE])),
          unname(as.matrix(original[ids,,drop=FALSE])),tolerance=1e-12)))
        cli::cli_abort("Known spatial location identifiers must retain their fitted coordinates.",
          class="gllvmTMB_structured_rho_spatial_prediction")
    }
    effect <- .structured_rho_spatial_contribution(object)
    return(effect[cbind(ids,tr_id+1L)])
  }
  A <- .gllvmTMB_spde_newdata_projector(object, nd)
  if (is.null(A)) return(NULL)

  par <- object$tmb_obj$env$last.par.best
  n_mesh <- ncol(A)
  n_traits <- object$n_traits
  lv_k <- as.integer(object$tmb_data$spde_lv_k %||% 0L)
  lv_unique <- as.integer(object$tmb_data$spde_lv_unique %||% 0L)

  contrib <- numeric(nrow(nd))
  t1 <- tr_id + 1L
  ok <- !is.na(t1) & t1 >= 1L & t1 <= n_traits
  if (!any(ok)) return(contrib)

  if (lv_k == 0L || lv_unique == 1L) {
    om <- par[names(par) == "omega_spde"]
    if (length(om) != n_mesh * n_traits) return(NULL)
    A_omega <- as.matrix(A %*% matrix(om, nrow = n_mesh, ncol = n_traits))
    contrib[ok] <- contrib[ok] + A_omega[cbind(which(ok), t1[ok])]
  }
  if (lv_k > 0L) {
    om_lv <- par[names(par) == "omega_spde_lv"]
    lam <- object$report$Lambda_spde
    if (length(om_lv) != n_mesh * lv_k || is.null(lam)) return(NULL)
    lam <- matrix(as.numeric(lam), nrow = n_traits, ncol = lv_k)
    A_lv <- as.matrix(A %*% matrix(om_lv, nrow = n_mesh, ncol = lv_k))
    contrib[ok] <- contrib[ok] +
      rowSums(lam[t1[ok], , drop = FALSE] * A_lv[ok, , drop = FALSE])
  }
  contrib
}

#' Base augmented SPDE slope contribution at `newdata` rows
#'
#' The `spde_slope` tier of `spatial_unique(1 + x | coords)`: one intercept
#' field and one slope field on the covariate `x`, shared by all traits. The
#' template states the layout of both blocks:
#'
#' * `omega_spde_aug` is `n_mesh x n_lhs_cols_spde`, column 0 the intercept
#'   field and column 1 the slope field (src/gllvmTMB.cpp:1585);
#' * `Z_spde_aug` is `n_obs x n_lhs_cols_spde`, column 0 ones and column 1 the
#'   covariate (src/gllvmTMB.cpp:1093, built at R/fit-multi.R:5825-5828);
#' * each field column is projected once,
#'   `A_omega_aug(o, j) = (A_proj %*% omega_spde_aug[, j])(o)`
#'   (src/gllvmTMB.cpp:3376-3391), and eta gets
#'   `sum_j A_omega_aug(o, j) * Z_spde_aug(o, j)` (src/gllvmTMB.cpp:3486-3494).
#'
#' The sum below runs over `j` in the template's order, so training rows
#' reproduce `report$eta` exactly.
#'
#' Only the two-column channel is rebuilt here. `spatial_dep(1 + x | coords)`
#' and `spatial_indep(1 + x | coords)` raise the same `use_spde_slope` switch
#' but carry `2 * n_traits` interleaved fields (`use_spde_dep_slope`), and the
#' response-column slope rescales each projected field
#' (`use_spatial_column_slope`). Those return `NULL`, as does a `newdata`
#' without the covariate or the coordinates, leaving the caller to name the
#' tier as omitted. A row whose covariate is `NA` gets an `NA` prediction.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_spde_slope_newdata_contrib <- function(object, nd) {
  td <- object$tmb_data
  flag_on <- function(name) {
    v <- td[[name]]
    length(v) == 1L && !is.na(v) && as.integer(v) == 1L
  }
  if (!is.list(td) || !flag_on("use_spde_slope")) return(NULL)
  if (flag_on("use_spde_dep_slope") || flag_on("use_spatial_column_slope")) {
    return(NULL)
  }
  n_lhs <- as.integer(td$n_lhs_cols_spde %||% 0L)
  if (!identical(n_lhs, 2L)) return(NULL)

  ## The slope covariate is the one the fit read: `extra$slope_col` on the
  ## augmented spde term (R/fit-multi.R:2286-2332).
  is_aug <- vapply(object$covstructs %||% list(), function(cs) {
    identical(cs$kind, "spde") &&
      (isTRUE(cs$extra[[".spatial_unique_augmented"]]) ||
         isTRUE(cs$extra[[".spatial_dep_augmented"]]))
  }, logical(1))
  if (sum(is_aug) != 1L) return(NULL)
  x_col <- object$covstructs[[which(is_aug)]]$extra$slope_col
  if (!is.character(x_col) || length(x_col) != 1L || is.na(x_col) ||
        !x_col %in% names(nd)) {
    return(NULL)
  }

  par <- object$tmb_obj$env$last.par.best
  om <- par[names(par) == "omega_spde_aug"]
  A <- .gllvmTMB_spde_newdata_projector(object, nd)
  if (is.null(A) || length(om) != ncol(A) * n_lhs) return(NULL)

  A_omega_aug <- as.matrix(A %*% matrix(om, nrow = ncol(A), ncol = n_lhs))
  Z <- cbind(rep(1, nrow(nd)), as.numeric(nd[[x_col]]))
  contrib <- numeric(nrow(nd))
  for (j in seq_len(n_lhs)) {
    contrib <- contrib + A_omega_aug[, j] * Z[, j]
  }
  contrib
}

#' The training fixed-effect design matrix, with column names
#'
#' `.gllvmTMB_predict_fixed_eta()` aligns coefficients by column name, so the
#' stored design matrix needs its `X_fix_names` restored when it carries none.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_training_X_fix <- function(object) {
  X <- object$X_fix %||% object$tmb_data$X_fix
  if (is.null(X)) {
    cli::cli_abort(c(
      "Cannot build the fixed-effects-only prediction.",
      "x" = "The fitted object stores no fixed-effect design matrix."
    ))
  }
  X <- as.matrix(X)
  if (is.null(colnames(X))) colnames(X) <- object$X_fix_names
  X
}

#' Reduced-rank SPDE slope contribution at `newdata` rows
#'
#' The `spde_latent_slope` tier of `spatial_latent(1 + x | coords, d = K)`:
#' `K` shared spatial fields for the intercept and `K` for the slope on `x`,
#' each set with its own trait loadings. The template states the layout of
#' every block:
#'
#' * `g_spde_slope` is `n_mesh x d_spde_slope x n_lhs_cols_spde_lat`
#'   (src/gllvmTMB.cpp:1604);
#' * `Lambda_spde_slope` is reported as
#'   `n_traits x d_spde_slope x n_lhs_cols_spde_lat` (src/gllvmTMB.cpp:3250);
#' * `Z_spde_lat` is `n_obs x n_lhs_cols_spde_lat`, column 0 ones and column 1
#'   the covariate (src/gllvmTMB.cpp:1116, built by
#'   `.spde_latent_slope_design()`);
#' * each field is projected once,
#'   `A_g(o, f, k) = (A_proj %*% g_spde_slope[, f, k])(o)`
#'   (src/gllvmTMB.cpp:3393-3408), and eta gets
#'   `sum_k Z_spde_lat(o, k) * sum_f Lambda_spde_slope(t(o), f, k) * A_g(o, f, k)`
#'   (src/gllvmTMB.cpp:3495-3507).
#'
#' The two sums below run in the template's order: over factors `f` inside,
#' over design columns `k` outside.
#'
#' Returns `NULL` when the tier is not active or cannot be rebuilt (`newdata`
#' without the covariate or the coordinates, or parameter blocks whose sizes do
#' not match the layout above), leaving the caller to name the tier as omitted.
#' A row whose covariate is `NA` gets an `NA` prediction.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_spde_latent_slope_newdata_contrib <- function(object, nd, tr_id) {
  td <- object$tmb_data
  if (!is.list(td)) return(NULL)
  flag <- td$use_spde_latent_slope
  if (length(flag) != 1L || is.na(flag) || as.integer(flag) != 1L) return(NULL)
  d <- as.integer(td$d_spde_slope %||% 0L)
  n_lhs <- as.integer(td$n_lhs_cols_spde_lat %||% 0L)
  n_traits <- as.integer(object$n_traits)
  if (length(d) != 1L || is.na(d) || d < 1L || !identical(n_lhs, 2L)) {
    return(NULL)
  }

  ## The slope covariate is the one the fit read: `extra$slope_col` on the
  ## augmented spatial_latent term (R/fit-multi.R:2369-2445).
  is_aug <- vapply(object$covstructs %||% list(), function(cs) {
    identical(cs$kind, "spde") &&
      isTRUE(cs$extra[[".spatial_latent_augmented"]])
  }, logical(1))
  if (sum(is_aug) != 1L) return(NULL)
  x_col <- object$covstructs[[which(is_aug)]]$extra$slope_col
  if (!is.character(x_col) || length(x_col) != 1L || is.na(x_col) ||
        !x_col %in% names(nd)) {
    return(NULL)
  }

  par <- object$tmb_obj$env$last.par.best
  g <- par[names(par) == "g_spde_slope"]
  lam <- object$report$Lambda_spde_slope
  if (is.null(lam) || length(lam) != n_traits * d * n_lhs) return(NULL)
  A <- .gllvmTMB_spde_newdata_projector(object, nd)
  if (is.null(A) || length(g) != ncol(A) * d * n_lhs) return(NULL)

  g <- array(g, dim = c(ncol(A), d, n_lhs))
  lam <- array(as.numeric(lam), dim = c(n_traits, d, n_lhs))
  Z <- cbind(rep(1, nrow(nd)), as.numeric(nd[[x_col]]))

  contrib <- numeric(nrow(nd))
  t1 <- tr_id + 1L
  ok <- !is.na(t1) & t1 >= 1L & t1 <= n_traits
  if (!any(ok)) return(contrib)
  rows <- which(ok)
  for (k in seq_len(n_lhs)) {
    u <- numeric(length(rows))
    for (f in seq_len(d)) {
      A_g <- as.numeric(A %*% g[, f, k])
      u <- u + lam[t1[rows], f, k] * A_g[rows]
    }
    contrib[rows] <- contrib[rows] + Z[rows, k] * u
  }
  contrib
}

#' Reduced-rank phylogenetic random-regression contribution at `newdata` rows
#'
#' The `phylo_latent_slope` tier of `phylo_latent(1 + x | species, d = K)`
#' and `animal_latent(1 + x | id, d = K, ...)` (#1138). The template states
#' the layout:
#'
#' * `g_phy_slope` is `n_aug_phy x d_phy_slope x n_lhs_cols_lat`
#'   (src/gllvmTMB.cpp:1721), with `n_lhs_cols_lat == 2` (column 1 = intercept,
#'   column 2 = slope on `x`);
#' * `Lambda_phy_slope` is `n_traits x d_phy_slope x n_lhs_cols_lat`
#'   (src/gllvmTMB.cpp:3057-3086, REPORTed);
#' * `Z_phy_lat` is `n_obs x 2`, `(1, x)` (R/fit-multi.R:6641-6644);
#' * per row `o`, eta gets
#'   `sum_k Z_phy_lat(o, k) * sum_f Lambda_phy_slope(t, f, k) * g_phy_slope(species_aug_id(o), f, k)`
#'   (src/gllvmTMB.cpp:3713-3725).
#'
#' The augmented node index of each observed species/individual level is read
#' off the training rows (`tmb_data$species_aug_id`), which covers trees with
#' internal nodes and unobserved tips as well as sparse pedigrees and dense
#' VCV matrices without a second lookup. Unseen species levels (including
#' unobserved tips of the tree) get zero contribution. The two sums run in the
#' template's order: over factors `f` inside, over design columns `k` outside.
#'
#' Returns `NULL` when the tier is not active or cannot be rebuilt (`newdata`
#' without the grouping or covariate column, or parameter/report blocks whose
#' sizes do not match the layout above), leaving the caller to name the tier
#' as omitted. Otherwise returns `list(contrib = <numeric>, any_matched = <logical>)`.
#' A matched row whose covariate is `NA` gets an `NA` contribution.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_phylo_latent_slope_newdata_contrib <- function(object, nd, tr_id) {
  td <- object$tmb_data
  if (!is.list(td)) return(NULL)
  flag <- td$use_phylo_latent_slope
  if (length(flag) != 1L || is.na(flag) || as.integer(flag) != 1L) return(NULL)
  d <- as.integer(td$d_phy_slope %||% 0L)
  n_lhs <- as.integer(td$n_lhs_cols_lat %||% 0L)
  n_aug <- as.integer(td$n_aug_phy %||% 0L)
  n_traits <- as.integer(object$n_traits)
  if (length(d) != 1L || is.na(d) || d < 1L ||
        !identical(n_lhs, 2L) ||
        length(n_aug) != 1L || is.na(n_aug) || n_aug < 1L ||
        length(n_traits) != 1L || is.na(n_traits) || n_traits < 1L) {
    return(NULL)
  }

  ## The slope covariate is the one the fit read: `extra$slope_col` on the
  ## augmented phylo_rr term (R/fit-multi.R:3583-3628).
  is_aug <- vapply(object$covstructs %||% list(), function(cs) {
    identical(cs$kind, "phylo_rr") && isTRUE(cs$extra[[".latent_slope"]])
  }, logical(1L))
  if (sum(is_aug) != 1L) return(NULL)
  x_col <- object$covstructs[[which(is_aug)]]$extra$slope_col
  g_col <- object$species_col
  if (!is.character(x_col) || length(x_col) != 1L || is.na(x_col) ||
        !nzchar(x_col) || !x_col %in% names(nd) ||
        !is.character(g_col) || length(g_col) != 1L || is.na(g_col) ||
        !nzchar(g_col) || !g_col %in% names(nd) ||
        !g_col %in% names(object$data)) {
    return(NULL)
  }

  par <- object$tmb_obj$env$last.par.best
  g <- par[names(par) == "g_phy_slope"]
  lam <- object$report$Lambda_phy_slope
  node_train <- as.integer(td$species_aug_id)
  if (is.null(lam) || length(lam) != n_traits * d * n_lhs ||
        length(g) != n_aug * d * n_lhs ||
        length(node_train) != NROW(object$data) ||
        anyNA(node_train)) {
    return(NULL)
  }

  g_train <- as.character(object$data[[g_col]])
  if (anyNA(g_train)) return(NULL)
  lv_pls <- unique(g_train)
  node_lv <- node_train[match(lv_pls, g_train)]
  ## Refuse to guess if the stored rows and nodes do not line up as
  ## one node per level.
  if (!identical(node_lv[match(g_train, lv_pls)], node_train)) {
    return(NULL)
  }
  node <- node_lv[match(as.character(nd[[g_col]]), lv_pls)]

  g <- array(g, dim = c(n_aug, d, n_lhs))
  lam <- array(as.numeric(lam), dim = c(n_traits, d, n_lhs))
  Z <- cbind(rep(1, nrow(nd)), as.numeric(nd[[x_col]]))

  contrib <- numeric(nrow(nd))
  t1 <- tr_id + 1L
  ok <- !is.na(node) & node >= 0L & node < n_aug &
    !is.na(t1) & t1 >= 1L & t1 <= n_traits
  if (!any(ok)) {
    return(list(contrib = contrib, any_matched = FALSE))
  }
  rows <- which(ok)
  n1 <- node[rows] + 1L
  tr_rows <- t1[rows]
  for (k in seq_len(n_lhs)) {
    u <- numeric(length(rows))
    for (f in seq_len(d)) {
      u <- u + lam[tr_rows, f, k] * g[n1, f, k]
    }
    contrib[rows] <- contrib[rows] + Z[rows, k] * u
  }
  list(contrib = contrib, any_matched = TRUE)
}

#' Active random-effect tiers this predict path cannot re-add
#'
#' `predict(newdata=)` rebuilds eta in R and re-adds a named subset of the
#' template's random-effect tiers. Before #1132 every other active tier was
#' dropped in silence -- at training rows too -- while the branch reported
#' that random effects had been added. Naming them is the honest minimum;
#' re-adding the rest is tracked separately, because several parameter blocks
#' have no established reshape convention (see `getREsd()`).
#'
#' The active set is read from the template's own `use_*` switches in
#' `tmb_data`, NOT from `fit$use`. `fit$use` mixes engine flags with
#' *mode descriptors* -- `spatial_scalar`, `spatial_latent`, `dep_B` and
#' friends record which syntax produced a term, and ride alongside the engine
#' flag that actually adds it to eta. Warning on those would raise a false
#' alarm on a prediction that is exactly right, which is worse than useless:
#' it teaches the reader to ignore the warning.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_predict_unhandled_re_tiers <- function(object, handled) {
  td <- object$tmb_data
  if (!is.list(td)) return(character(0))
  ## `use_aghq` selects the integrator, not a random-effect tier.
  flags <- setdiff(grep("^use_", names(td), value = TRUE), "use_aghq")
  is_on <- vapply(flags, function(n) {
    v <- td[[n]]
    length(v) == 1L && !is.na(v) && isTRUE(as.integer(v) == 1L)
  }, logical(1))
  sort(setdiff(sub("^use_", "", flags[is_on]), handled))
}

#' Per-trait augmented SPDE slope contribution at `newdata` rows
#'
#' The `spde_dep_slope` tier of `spatial_dep(1 + x | coords)` and
#' `spatial_indep(1 + x | coords)`: every trait has its own intercept field
#' and its own slope field on the covariate `x`. The engine runs it through
#' the `spde_slope` eta block with a wider field matrix, so both switches are
#' on together. The template states the layout:
#'
#' * `omega_spde_aug` is `n_mesh x n_lhs_cols_spde` with
#'   `n_lhs_cols_spde = 2 * n_traits` (src/gllvmTMB.cpp:1585);
#' * the columns are INTERLEAVED, `(alpha_t0, beta_t0, alpha_t1, beta_t1, ...)`,
#'   and `Z_spde_aug` routes each row to its own trait's pair: for a row of
#'   zero-based trait `t0`, column `2 * t0` holds 1 and column `2 * t0 + 1`
#'   holds the covariate (src/gllvmTMB.cpp:1093, built at
#'   R/fit-multi.R:5815-5823);
#' * each field column is projected once,
#'   `A_omega_aug(o, j) = (A_proj %*% omega_spde_aug[, j])(o)`
#'   (src/gllvmTMB.cpp:3376-3391), and eta gets
#'   `sum_j A_omega_aug(o, j) * Z_spde_aug(o, j)` (src/gllvmTMB.cpp:3486-3494).
#'
#' Every other column of `Z_spde_aug` is zero for the row, so the template's
#' sum over `j` is the row's intercept field plus `x` times its slope field,
#' in that order. That is what is formed below.
#'
#' Returns `NULL` when the tier is not active or cannot be rebuilt: `newdata`
#' without the covariate or the coordinates, a field matrix that is not
#' `2 * n_traits` wide, or the response-column slope
#' (`use_spatial_column_slope`), which rescales each projected field. The
#' caller then names the tier as omitted. A row whose covariate is `NA` gets
#' an `NA` prediction.
#'
#' @keywords internal
#' @noRd
.gllvmTMB_spde_dep_slope_newdata_contrib <- function(object, nd, tr_id) {
  td <- object$tmb_data
  flag_on <- function(name) {
    v <- td[[name]]
    length(v) == 1L && !is.na(v) && as.integer(v) == 1L
  }
  if (!is.list(td) || !flag_on("use_spde_slope") ||
        !flag_on("use_spde_dep_slope") ||
        flag_on("use_spatial_column_slope")) {
    return(NULL)
  }
  n_traits <- as.integer(object$n_traits)
  n_lhs <- as.integer(td$n_lhs_cols_spde %||% 0L)
  if (!identical(n_lhs, 2L * n_traits)) return(NULL)

  ## The slope covariate is the one the fit read: `extra$slope_col` on the
  ## augmented spde term (R/fit-multi.R:2286-2332).
  is_aug <- vapply(object$covstructs %||% list(), function(cs) {
    identical(cs$kind, "spde") &&
      (isTRUE(cs$extra[[".spatial_unique_augmented"]]) ||
         isTRUE(cs$extra[[".spatial_dep_augmented"]]))
  }, logical(1))
  if (sum(is_aug) != 1L) return(NULL)
  x_col <- object$covstructs[[which(is_aug)]]$extra$slope_col
  if (!is.character(x_col) || length(x_col) != 1L || is.na(x_col) ||
        !x_col %in% names(nd)) {
    return(NULL)
  }

  par <- object$tmb_obj$env$last.par.best
  om <- par[names(par) == "omega_spde_aug"]
  A <- .gllvmTMB_spde_newdata_projector(object, nd)
  if (is.null(A) || length(om) != ncol(A) * n_lhs) return(NULL)

  A_omega_aug <- as.matrix(A %*% matrix(om, nrow = ncol(A), ncol = n_lhs))
  x <- as.numeric(nd[[x_col]])
  contrib <- numeric(nrow(nd))
  ok <- !is.na(tr_id) & tr_id >= 0L & tr_id < n_traits
  if (!any(ok)) return(contrib)
  rows <- which(ok)
  t0 <- tr_id[rows]
  contrib[rows] <- A_omega_aug[cbind(rows, 2L * t0 + 1L)] +
    A_omega_aug[cbind(rows, 2L * t0 + 2L)] * x[rows]
  contrib
}


## #1406: internal sentinels that must never reach a user-facing data frame.
## `gllvmTMB()` fills the species/cluster column with the constant "placeholder"
## when the user gave no such grouping, and a wide mixed-family `traits()` fit
## gets an auto-generated family label `.family_wide_` (dot-prefixed further if
## that name is already taken). Both helpers match only these sentinels.
.gllvmTMB_is_placeholder_col <- function(x) {
  !is.null(x) && length(x) > 0L && all(as.character(x) == "placeholder")
}

.gllvmTMB_is_auto_family_var <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) &&
    grepl("^[.]*[.]family_wide_$", x)
}

#' Predict from a fitted gllvmTMB model
#'
#' Returns the linear predictor or inverse-link response at each observation
#' in the training data, or at user-supplied `newdata`. For mixed-family fits,
#' `type = "response"` uses the row's own trait/family inverse link rather
#' than the first trait's link.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param newdata Optional new data frame. If `NULL`, predictions are
#'   produced for the training rows. For a fit made with the wide
#'   `traits(...)` syntax, `newdata` must be in long form with a `trait`
#'   factor column (one row per unit and trait, with the training levels);
#'   wide `newdata` is refused with an error. For example,
#'   `data.frame(id = rep(ids, each = 4), trait = factor(rep(trait_names,
#'   length(ids)), levels = trait_names))`. A missing covariate stays `NA` in
#'   that row; the other rows keep their own predictions. Data-dependent
#'   transforms in the fixed formula (`scale()`, `poly()`, `ns()`) reuse
#'   the training centre, scale, and basis, so a row's value does not
#'   depend on which other rows travel with it. Character predictors use
#'   the training levels, and user-set factor contrasts (for example
#'   `contr.sum`) are copied onto the restored factor.
#'   Conditional prediction with `newdata` for multiple named kernel tiers
#'   is not supported; use `re_form = ~0` for fixed-effects-only predictions.
#' @param type One of `"link"` (default) or `"response"`.
#'
#'   `"response"` includes the row's **offset**, so on a fit with an effort
#'   or support offset it returns an expected count *at that effort*, or a
#'   detection probability *at that support* -- not a relative intensity. For
#'   a map or any effort-free comparison, set the offset variable to zero in
#'   `newdata` (e.g. `newdata$log_support <- 0`) and predict from that; the
#'   offset is re-evaluated against `newdata`, so this is exact rather than
#'   an approximation.
#'
#'   For [ordinal_probit()] / [ordinal_logit()] traits `"response"` is the
#'   **expected category** \eqn{E[k] = \sum_k k \cdot P(\mathrm{category}\ k
#'   \mid \eta, \tau)} on the 1 to K scale, computed from the fitted
#'   cutpoints (see [extract_cutpoints()]), not a probability. This holds
#'   with and without `newdata`, and `se.fit` is the delta-method standard
#'   error of that expected category.
#'
#'   For a [multinomial()] trait the output has a `category` column.
#'   `"response"` gives one row per category of each observation, with the
#'   category probability; `"link"` gives one row per non-baseline category,
#'   with its logit against the baseline. In a family list, each row of the
#'   other traits is returned once, on the scale of its own family, with
#'   `category = NA`; for `"response"` these rows come first.
#'
#'   On a mixed-family fit the returned `est` column mixes scales by design
#'   (expected counts beside probabilities). The fit's family/source column
#'   is returned alongside it so each row's scale is identifiable.
#' @param re_form Random-effect formula controlling which random
#'   effects are *included* in the predicted linear predictor. The
#'   default `~ .` includes them; `~ 0`, `NA`, and numeric `0` all
#'   request the fixed-effects-only / population-mean prediction. Any
#'   other value is not a supported form and warns rather than silently
#'   including the random effects. Honoured on **both** the training-row
#'   and the `newdata` path (before 0.7.1 it was read only on the
#'   `newdata` path, and there only as the literal `~ 0`). For `newdata`
#'   with sites/species not present in the training data the random
#'   effects cannot be drawn, so those rows are fixed-effects-only
#'   regardless of `re_form`. A missing unit column is not an unseen
#'   level: if `newdata` omits the fitted unit column while unit-level
#'   random effects are being re-added, `predict()` stops and asks for
#'   that column or for `re_form = ~0`. A missing species column is not
#'   an unseen level: if `newdata` omits the fitted species column while
#'   phylogenetic random effects are being re-added, `predict()` stops and
#'   asks for that column or for `re_form = ~0`. The same rule applies to
#'   the fitted `cluster2` column when `diag_cluster2` would be re-added
#'   (#1788).
#'
#'   For AGHQ fits, conditional predictions use the latent modes at the
#'   fitted parameters. They are not averages over latent-score uncertainty.
#'   If those modes are unavailable, request `re_form = ~0` or refit.
#'
#'   On `newdata`, `predict()` rebuilds the linear predictor in R and can
#'   re-add only some of the model's random-effect tiers (the unit-level
#'   `rr`/`diag` terms, `propto`, and the spatial SPDE field). Structured
#'   intercepts also include their shared and folded Psi effects
#'   at known source levels; ancestral prediction is not added. A fit
#'   carrying any other active tier gets a warning naming exactly what was
#'   omitted; `newdata = NULL` always returns the full conditional
#'   predictor.
#' @param se.fit Logical, default `FALSE`. If `TRUE`, add an `se.fit`
#'   column: a **conditional, fixed-effect-only, delta-method (Wald)**
#'   standard error of `est`. "Conditional" means the random-effect
#'   contributions to the linear predictor are held fixed at their
#'   predicted (conditional-mode) values -- their own uncertainty is
#'   **not** propagated, only the fixed-effect coefficients' `sdreport()`
#'   covariance is. This is a smaller quantity than a full marginal SE
#'   would be; it is also not a claim about coverage, which has not been
#'   measured for this quantity. For AGHQ fits, the local fixed-node
#'   covariance has not been validated for interval coverage.
#'   `type = "link"` returns the SE of the
#'   linear predictor directly; `type = "response"` multiplies it by the
#'   local derivative of the per-row inverse link (the standard
#'   delta-method transform), so it approximates the SE of the
#'   inverse-link fitted value, not an exact one.
#'   Training-row `se.fit` (`newdata = NULL`) is the fixed-effect-only
#'   quantity above. On `newdata`, `se.fit = TRUE` is available only for an
#'   ordinary intercept-only spatial SPDE fit (one `spatial_*()` field, no
#'   other random-effect tier) with the default `re_form`. That route
#'   rebuilds `A_proj` at the new coordinates and propagates joint
#'   fixed-plus-field uncertainty; it is **not** a calibrated map interval,
#'   and `kappa` / `tau` enter as plug-ins. Other `newdata` fits still
#'   refuse `se.fit`. Also unsupported: `multinomial()` fits, fits with an
#'   active `mi()` missing-covariate model, and fits with non-unit
#'   likelihood weights. A non-unit weighted objective has no certified
#'   prediction-standard-error route.
#' @param ... Additional arguments are ignored with a warning, except
#'   `re.form` which is accepted as an alias of `re_form` (lme4 / glmmTMB
#'   spelling); supplying both is an error. Near-miss `se_fit` (use `se.fit`) is warned and ignored.
#'
#' @return A data frame with the original row identifiers plus an `est`
#'   column on the requested link or response scale, and (if
#'   `se.fit = TRUE`) an `se.fit` column carrying the conditional
#'   delta-method standard error described above. An `est` column already in
#'   `newdata` is replaced, with a message.
#' @export
predict.gllvmTMB_multi <- function(
  object,
  newdata = NULL,
  type = c("link", "response"),
  re_form = ~.,
  se.fit = FALSE,
  ...
) {
  if (is.character(newdata) && length(newdata) == 1L &&
      newdata %in% c("link", "response")) {
    cli::cli_abort(c(
      "The second positional argument was interpreted as {.arg newdata}, not {.arg type}.",
      "i" = "Did you mean {.code predict(fit, type = \"{newdata}\")}?",
      ">" = "Pass {.arg type} by name: {.code predict(fit, type = \"{newdata}\")}."
    ), class = "gllvmTMB_predict_type_positional")
  }
  type <- match.arg(type)
  dots <- list(...)
  if ("re.form" %in% names(dots)) {
    if (!missing(re_form)) {
      cli::cli_abort(c(
        "{.arg re_form} and {.arg re.form} were both supplied.",
        "i" = "{.arg re.form} is an alias of {.arg re_form}.",
        ">" = "Pass only one of them."
      ), class = "gllvmTMB_predict_re_form_twice")
    }
    re_form <- dots[["re.form"]]
    dots <- dots[names(dots) != "re.form"]
  }
  .gllvmTMB_predict_warn_unused(dots)
  if (isTRUE(object$temporal$active) && !is.null(newdata)) {
    temporal_fn <- paste0("temporal_", object$temporal$mode)
    cli::cli_abort(c(
      "{.fn predict} with {.arg newdata} is not yet available for {.fn {temporal_fn}} fits.",
      "i" = "New rows need an explicitly reconstructed series--occasion score index.",
      ">" = "Use {.code predict(fit)} for the training rows or {.code re_form = ~0} for fixed-effects-only training predictions."
    ), class = "gllvmTMB_temporal_predict_newdata")
  }
  if (isTRUE(se.fit)) {
    .gllvmTMB_predict_se_guard(object, newdata, re_form = re_form)
  }
  ## Tier-1 fence (Design 83): a multinomial() fit stores K-1 category-contrast
  ## pseudo-trait rows; the response scale is a per-observation softmax over
  ## categories, NOT a per-row inverse link. Returning per-pseudo-row values
  ## would be silently wrong, so predict() is fenced for multinomial fits until
  ## the per-category-probability path lands. Fixed-effect coefficients (the
  ## Tier-1 estimand) are available via summary() / broom::tidy().
  has_multinomial <- any(object$tmb_data$family_id_vec == 16L)
  if (has_multinomial) {
    if (!is.null(newdata)) {
      cli::cli_abort(c(
        "{.fn predict} with {.arg newdata} is not yet supported for {.fn multinomial} fits.",
        "i" = "Training-row per-category predictions are available with the default {.code newdata = NULL}."
      ), class = "gllvmTMB_multinomial_predict_newdata")
    }
    ## In a family list the other traits follow the ordinary route below.
    if (all(object$tmb_data$family_id_vec == 16L)) {
      if (!.gllvmTMB_re_form_is_zero(re_form)) {
        return(.predict_multinomial(object, type))
      }
      return(.predict_multinomial(
        object, type,
        eta = .gllvmTMB_predict_fixed_eta(object, .gllvmTMB_training_X_fix(object))
      ))
    }
  }
  ## #1132: `re_form` is normalised once, for BOTH branches. It used to be
  ## read only on the newdata path, and there only as the literal `~0`, so on
  ## the package's DEFAULT calling convention `predict(fit, re_form = ~0)`
  ## silently returned the full conditional predictor.
  re_zero <- .gllvmTMB_re_form_is_zero(re_form)
  nd_for_se <- NULL
  X_for_se <- NULL
  if (!is.null(newdata) && !re_zero &&
      isTRUE((object$tmb_data$n_kernel_tiers %||% 0L) > 0L)) {
    cli::cli_abort(c(
      "Conditional prediction with new data for multiple named kernel tiers is not supported.",
      ">" = "Use {.code re_form = ~0} for fixed-effects-only predictions."
    ), class = "gllvmTMB_multi_kernel_predict_newdata_unsupported")
  }
  if (is.null(newdata)) {
    eta <- if (re_zero) {
      .gllvmTMB_predict_fixed_eta(object, .gllvmTMB_training_X_fix(object)) +
        .gllvmTMB_offset_vec(object)
    } else {
      .aghq_conditional_training_eta(object)
    }
    ## Use the user's actual column names (not hard-coded sdmTMB ecology labels).
    ## A temporal fit internally uses a private pair factor, which must never
    ## leak as the only training-data identifier.
    unit_lbl <- if (!is.null(object$unit_col)) object$unit_col else "site"
    species_lbl <- if (!is.null(object$species_col)) {
      object$species_col
    } else {
      "species"
    }
    trait_lbl <- if (!is.null(object$trait_col)) object$trait_col else "trait"
    if (isTRUE(object$temporal$active)) {
      temporal_cols <- c(object$temporal$series_col, object$temporal$time_col,
        object$temporal$replicate_col, trait_lbl)
      temporal_cols <- unique(stats::na.omit(temporal_cols))
      out <- data.frame(object$data[temporal_cols], est = eta, check.names = FALSE)
    } else {
      out <- data.frame(
        object$data[[unit_lbl]],
        object$data[[species_lbl]],
        object$data[[trait_lbl]],
        est = eta,
        stringsAsFactors = FALSE
      )
      names(out)[1:3] <- c(unit_lbl, species_lbl, trait_lbl)
      ## #1406: drop the internal "placeholder" species column.
      if (.gllvmTMB_is_placeholder_col(out[[2L]])) {
        out <- out[, -2L, drop = FALSE]
      }
    }
    ## Carry the arm/source label through (#1133 item 3). On a mixed-family
    ## fit -- an isdm_sources() fit above all -- `est` mixes scales: Poisson
    ## expected counts beside cloglog detection probabilities, in one numeric
    ## column, distinguishable only by the reader's memory of which rows were
    ## which. The `newdata` path already returns this column (it returns all
    ## of `newdata`); the in-sample path did not, so the DEFAULT call -- and
    ## `fitted()`, which wraps it -- was the one missing the label.
    ## Single-family fits carry no `family_var` column and are unchanged.
    fam_var <- attr(object$family_input, "family_var") %||% "family"
    ## #1406: but not the auto-generated `.family_wide_` label.
    if (fam_var %in% names(object$data) && !fam_var %in% names(out) &&
        !.gllvmTMB_is_auto_family_var(fam_var)) {
      out[[fam_var]] <- object$data[[fam_var]]
      out <- out[, c(setdiff(names(out), "est"), "est"), drop = FALSE]
    }
  } else {
    isdm_observation <- attr(
      object$family_input, "isdm_observation", exact = TRUE
    )
    isdm_family_attr <- attr(
      object$family_input, "family_var", exact = TRUE
    )
    isdm_family_var <- isdm_family_attr %||% "isdm_source"
    is_integrated_source <- identical(isdm_family_attr, "isdm_source")
    observation_data <- as.data.frame(newdata)
    ## A traits() fit is stored in stacked long form, so newdata must be
    ## long too; wide newdata used to fail inside model.matrix() (#1412).
    trait_lbl_nd <- object$trait_col %||% "trait"
    if (!is.null(object$traits_meta) && !trait_lbl_nd %in% names(observation_data)) {
      cli::cli_abort(c(
        "{.arg newdata} must be in long format with a {.field {trait_lbl_nd}} column.",
        "x" = "This fit was made with {.fn traits} (wide data), but {.arg newdata} has no {.field {trait_lbl_nd}} column.",
        ">" = "Stack {.arg newdata}: one row per unit and trait, with {.field {trait_lbl_nd}} a factor carrying the training levels.",
        "i" = "For example: {.code data.frame(id = rep(ids, each = 4), trait = factor(rep(trait_names, length(ids)), levels = trait_names))}."
      ), class = "gllvmTMB_predict_wide_newdata")
    }
    if (is_integrated_source) {
      if (!isdm_family_var %in% names(newdata)) {
        cli::cli_abort(c(
          "Integrated-source prediction needs source column {.arg {isdm_family_var}} in {.arg newdata}.",
          "i" = "Use a declared source name on every prediction row."
        ), class = "gllvmTMB_predict_isdm_source_missing")
      }
      source_raw <- as.character(newdata[[isdm_family_var]])
      if (anyNA(source_raw)) {
        cli::cli_abort(
          "Integrated-source prediction does not allow missing source labels in {.arg newdata}.",
          class = "gllvmTMB_predict_isdm_source_missing"
        )
      }
      unknown_source <- setdiff(unique(source_raw), names(object$family_input))
      if (length(unknown_source)) {
        cli::cli_abort(c(
          "New data names undeclared integrated source{?s}: {.val {unknown_source}}.",
          "i" = "Use the source names supplied to {.fn isdm_sources} when fitting."
        ), class = "gllvmTMB_predict_isdm_source_unknown")
      }
    }
    observation_vars <- unique(unlist(
      lapply(isdm_observation %||% list(), all.vars),
      use.names = FALSE
    ))
    fixed_vars <- all.vars(stats::delete.response(stats::terms(object$formula)))
    observation_only_vars <- setdiff(observation_vars, fixed_vars)
    allow_unseen_cols <- stats::na.omit(c(
      object$unit_col, object$species_col, observation_only_vars
    ))
    nd <- .gllvmTMB_restore_newdata_factor_levels(
      newdata,
      object$data,
      allow_unseen = allow_unseen_cols,
      typed_observation = observation_vars
    )

    ## Build the design from the RIGHT-HAND SIDE only (#1154), using the
    ## training model-frame terms so `predvars`, factor levels, and
    ## contrasts stay those of the fit (#1423, #1424, #1425). `na.pass`
    ## keeps a row with a missing covariate; the prediction is NA there
    ## instead of recycling a shorter vector onto the wrong rows (#1384).
    X_new <- .gllvmTMB_newdata_model_matrix(object, nd)
    if (!is.null(isdm_observation)) {
      X_new <- .gll_isdm_observation_prediction_design(
        X_fix = X_new,
        data = observation_data,
        source = source_raw,
        family_input = object$family_input,
        training_data = object$data,
        target_columns = object$X_fix_names,
        basis = object$isdm_observation_basis
      )
    }
    ## `object$formula` is the offset-free fixed formula (the offset is held
    ## out of it so model.matrix cannot drop it), so the offset for the new
    ## rows is re-evaluated separately against `nd`.
    eta <- .gllvmTMB_predict_fixed_eta(object, X_new) +
      .gllvmTMB_offset_newdata(object, nd)
    nd_for_se <- nd
    X_for_se <- X_new

    ## Random-effect contributions for KNOWN sites / species ----------------
    if (!re_zero) {
      par <- object$tmb_obj$env$last.par.best
      added <- character(0)
      ## A missing unit *column* used to leave every st_id NA, skip the
      ## contributions, and still report rr_B / diag_B as re-added (#1782).
      ## An unseen level of a column that is present stays fixed-effects-only.
      unit_lbl <- object$unit_col
      unit_tiers <- c(
        if (isTRUE(object$use$rr_B)) "rr_B",
        if (isTRUE(object$use$diag_B)) "diag_B"
      )
      if (length(unit_tiers) && (is.null(unit_lbl) || !nzchar(unit_lbl) ||
            !unit_lbl %in% names(nd))) {
        unit_show <- unit_lbl %||% "unit"
        cli::cli_abort(c(
          "{.arg newdata} is missing the unit column {.field {unit_show}}.",
          "x" = "Unit-level random effects ({.val {unit_tiers}}) cannot be re-added without it.",
          ">" = "Add {.field {unit_show}} to {.arg newdata}, or pass {.code re_form = ~0} for the fixed-effects-only prediction."
        ), class = "gllvmTMB_predict_newdata_unit_missing")
      }
      ## A missing species *column* used to leave every sp_id NA, skip the
      ## contributions, and still report phylo_rr / phylo_diag as re-added (#1787).
      ## An unseen level of a column that is present stays fixed-effects-only.
      species_lbl <- object$species_col
      phylo_tiers <- c(
        if (isTRUE(object$use$phylo_rr)) "phylo_rr",
        if (isTRUE(object$use$phylo_diag)) "phylo_diag"
      )
      if (length(phylo_tiers) &&
            (is.null(species_lbl) || !nzchar(species_lbl) ||
              !species_lbl %in% names(nd))) {
        species_show <- species_lbl %||% "species"
        cli::cli_abort(c(
          "{.arg newdata} is missing the species column {.field {species_show}}.",
          "x" = "Phylogenetic random effects ({.val {phylo_tiers}}) cannot be re-added without it.",
          "i" = "Add {.field {species_show}} to {.arg newdata}, or pass {.code re_form = ~0} for the fixed-effects-only prediction."
        ), class = "gllvmTMB_predict_newdata_species_missing")
      }
      ## A missing cluster2 column used to skip diag_cluster2 in silence (#1788).
      c2_lbl <- object$cluster2_col
      if (isTRUE(object$use$diag_cluster2) && !is.null(c2_lbl) &&
            nzchar(c2_lbl) && !c2_lbl %in% names(nd)) {
        cli::cli_abort(c(
          "{.arg newdata} is missing the cluster2 column {.field {c2_lbl}}.",
          "x" = "The {.val diag_cluster2} random effect cannot be re-added without it.",
          ">" = "Add {.field {c2_lbl}} to {.arg newdata}, or pass {.code re_form = ~0} for the fixed-effects-only prediction."
        ), class = "gllvmTMB_predict_newdata_cluster2_missing")
      }
      ## Build per-row indices on the training factor scales
      tr_id <- as.integer(nd[[object$trait_col]]) - 1L
      st_id <- as.integer(nd[[object$unit_col]]) - 1L
      sp_id <- if (object$species_col %in% names(nd)) {
        as.integer(nd[[object$species_col]]) - 1L
      } else {
        NA_integer_
      }
      unit_ok <- !is.na(st_id) & st_id >= 0L & st_id < object$n_sites & !is.na(tr_id)
      ## The augmented unit-level tiers also need their slope covariate; without
      ## it they stay in the omitted-tier warning below.
      unit_index_tiers <- c(
        unit_tiers,
        if (isTRUE(object$use$rr_B_slope) &&
              isTRUE(object$use$rr_B_slope_col %in% names(nd))) "rr_B_slope",
        if (isTRUE(object$use$diag_B_slope) &&
              isTRUE(object$use$diag_B_slope_col %in% names(nd))) "diag_B_slope"
      )
      if (length(unit_index_tiers) && !is.null(unit_lbl) && nzchar(unit_lbl) &&
            unit_lbl %in% names(observation_data)) {
        raw_unit <- as.character(observation_data[[unit_lbl]])
        unit_unseen <- is.na(st_id)
        if (any(unit_unseen)) {
          n_unseen <- sum(unit_unseen)
          unit_missing <- is.na(raw_unit[unit_unseen])
          what <- if (all(unit_missing)) {
            "a missing"
          } else if (any(unit_missing)) {
            "an unseen or missing"
          } else {
            "an unseen"
          }
          cli::cli_inform(c(
            "i" = "{n_unseen} row{?s} {?has/have} {what} {.field {unit_lbl}} level and {cli::qty(n_unseen)}{?gets/get} population-level (zero unit effect) predictions."
          ))
        }
      }
      ## Add rr_B + diag_B if active
      if (object$use$rr_B) {
        ## When lv_B is active the `z_B` PARAMETER is only the zero-mean
        ## innovation e_i; the score entering eta is
        ## U_B_total = X_lv_B alpha_lv_B + z_B (src/gllvmTMB.cpp:1518-1543).
        ## Using z_B alone would drop the predictor-informed score mean.
        z_B <- if (isTRUE(object$use$lv_B) &&
                     !is.null(object$report$U_B_total)) {
          t(matrix(
            as.numeric(object$report$U_B_total),
            nrow = object$n_sites,
            ncol = object$d_B
          ))
        } else if (isTRUE(object$aghq$used) && !isTRUE(object$aghq$nested_poisson)) {
          t(.aghq_conditional_modes(object))
        } else {
          matrix(
            par[names(par) == "z_B"],
            nrow = object$d_B,
            ncol = object$n_sites
          )
        }
        L_B <- object$report$Lambda_B
        for (i in seq_along(eta)) {
          s <- st_id[i]
          t <- tr_id[i]
          if (!is.na(s) && s >= 0 && s < object$n_sites) {
            eta[i] <- eta[i] + sum(L_B[t + 1L, ] * z_B[, s + 1L])
          }
        }
        if (any(unit_ok)) {
          added <- c(added, "rr_B")
        }
      }
      ## rr_B_slope: augmented unit-level random regression.
      ## src/gllvmTMB.cpp:1580-1584 -- z_B_slope is d_B_slope x n_sites and
      ## Lambda_B_slope has 2T rows interleaved by trait (intercept.t1,
      ## slope.t1, intercept.t2, ...); :3562-3572 adds
      ## eta(o) += sum_j Z_B_lat(o, j) * sum_k Lambda_B_slope(j, k) z_B_slope(k, s),
      ## where row o of Z_B_lat is 1 at 2t and x(o) at 2t + 1
      ## (R/fit-multi.R:6450-6456). It is added here, between rr_B and
      ## diag_B, in the same order as the template so training rows agree
      ## to rounding. A missing slope covariate stays NA in that row, as in
      ## the other slope tiers.
      xs_col <- object$use$rr_B_slope_col
      if (isTRUE(object$use$rr_B_slope) && !is.null(xs_col) &&
            xs_col %in% names(nd) && !is.null(object$report$Lambda_B_slope)) {
        L_Bs <- object$report$Lambda_B_slope
        z_Bs <- matrix(
          par[names(par) == "z_B_slope"],
          nrow = ncol(L_Bs),
          ncol = object$n_sites
        )
        x_s <- as.numeric(nd[[xs_col]])
        ok_s <- !is.na(st_id) & st_id >= 0 & st_id < object$n_sites &
          !is.na(tr_id)
        for (i in which(ok_s)) {
          s <- st_id[i] + 1L
          r <- 2L * tr_id[i] + 1L
          coef_int <- 0
          coef_slp <- 0
          for (k in seq_len(ncol(L_Bs))) {
            coef_int <- coef_int + L_Bs[r, k] * z_Bs[k, s]
            coef_slp <- coef_slp + L_Bs[r + 1L, k] * z_Bs[k, s]
          }
          eta[i] <- eta[i] + (coef_int + x_s[i] * coef_slp)
        }
        if (any(ok_s)) added <- c(added, "rr_B_slope")
      }
      if (object$use$diag_B) {
        s_B <- if (isTRUE(object$integrated_gaussian_diag_B)) {
          object$report$s_B_conditional_mean
        } else {
          .gllvmTMB_predict_random_effect_matrix(
            object, par, "s_B", object$n_traits, object$n_sites
          )
        }
        if (!identical(dim(s_B), c(object$n_traits, object$n_sites))) {
          cli::cli_abort("The fitted unit-level diagonal effects have incompatible dimensions.")
        }
        for (i in seq_along(eta)) {
          s <- st_id[i]
          t <- tr_id[i]
          if (!is.na(s) && s >= 0 && s < object$n_sites) {
            eta[i] <- eta[i] + s_B[t + 1L, s + 1L]
          }
        }
        if (any(unit_ok)) {
          added <- c(added, "diag_B")
        }
      }
      ## diag_B_slope: augmented unit-level diagonal random regression.
      ## src/gllvmTMB.cpp:1586-1592 -- s_B_slope is 2T x n_sites with rows
      ## interleaved by trait (intercept.t1, slope.t1, intercept.t2, ...);
      ## :3574-3580 adds eta(o) += sum_j Z_B_diag(o, j) * s_B_slope(j, s),
      ## where row o of Z_B_diag is 1 at 2t and x(o) at 2t + 1
      ## (R/fit-multi.R:6484-6490). It is added after diag_B, in the same
      ## order as the template, so training rows agree to rounding. A missing
      ## slope covariate stays NA in that row, as in the other slope tiers.
      xd_col <- object$use$diag_B_slope_col
      if (isTRUE(object$use$diag_B_slope) && !is.null(xd_col) &&
            xd_col %in% names(nd)) {
        s_Bs <- matrix(
          par[names(par) == "s_B_slope"],
          nrow = as.integer(object$tmb_data$n_lhs_cols_B_diag),
          ncol = object$n_sites
        )
        x_d <- as.numeric(nd[[xd_col]])
        ok_d <- !is.na(st_id) & st_id >= 0 & st_id < object$n_sites &
          !is.na(tr_id) & 2L * tr_id + 2L <= nrow(s_Bs)
        if (any(ok_d)) {
          r <- 2L * tr_id[ok_d] + 1L
          s <- st_id[ok_d] + 1L
          eta[ok_d] <- eta[ok_d] +
            (s_Bs[cbind(r, s)] + x_d[ok_d] * s_Bs[cbind(r + 1L, s)])
          added <- c(added, "diag_B_slope")
        }
      }
      ## propto: per-species random effect, additive.
      ## The guard was `!is.na(sp_id[1])` -- row ONE only -- so a newdata
      ## frame whose first row had an unseen species silently skipped the
      ## tier for every other row too. Each row is now guarded on its own,
      ## inside the loop, as rr_B and diag_B already were.
      propto_ok <- !is.na(sp_id) & sp_id >= 0 & sp_id < object$n_species &
        !is.na(tr_id)
      if (isTRUE(object$use$propto) && any(propto_ok)) {
        p_phy <- matrix(
          par[names(par) == "p_phy"],
          nrow = object$n_species,
          ncol = object$n_traits
        )
        for (i in seq_along(eta)) {
          sp <- sp_id[i]
          t <- tr_id[i]
          if (!is.na(sp) && sp >= 0 && sp < object$n_species) {
            eta[i] <- eta[i] + p_phy[sp + 1L, t + 1L]
          }
        }
        added <- c(added, "propto")
      }
      ## phylo_rr, then phylo_diag: two separate additions, in the template's
      ## order. src/gllvmTMB.cpp adds the shared block first
      ## (eta(o) += sum_k Lambda_phy(t, k) * g_phy(species_aug_id(o), k)) and
      ## the per-trait block second
      ## (eta(o) += exp(log_sd_phy_diag(t)) * g_phy_diag(species_aug_id(o), t)).
      ## Adding their sum in one step rounds differently, which left
      ## predict(newdata = training rows) a few ulp off report$eta on every
      ## fit carrying phylo_diag (#1138).
      if (isTRUE(object$use$phylo_rr) || isTRUE(object$use$phylo_diag)) {
        ok <- !is.na(sp_id) & sp_id >= 0 & sp_id < object$n_species & !is.na(tr_id)
        if (any(ok)) {
          cell <- cbind(sp_id[ok] + 1L, tr_id[ok] + 1L)
          for (tier in c("phylo_rr", "phylo_diag")) {
            if (!isTRUE(object$use[[tier]])) next
            effects <- .structured_rho_contribution(object, tiers = tier)
            eta[ok] <- eta[ok] + effects[cell]
            added <- c(added, tier)
          }
        }
      }
      ## diag_species: per-(trait, species) random intercept.
      ## src/gllvmTMB.cpp:2513 -- eta(o) += q_sp(t, species_id(o)). Note the
      ## index order is (trait, species), the TRANSPOSE of p_phy above; that
      ## is why each tier gets its own exact-identity test rather than a
      ## shared one.
      if (isTRUE(object$use$diag_species)) {
        q_sp <- matrix(
          par[names(par) == "q_sp"],
          nrow = object$n_traits,
          ncol = object$n_species
        )
        ok <- !is.na(sp_id) & sp_id >= 0 & sp_id < object$n_species &
          !is.na(tr_id)
        if (any(ok)) {
          eta[ok] <- eta[ok] + q_sp[cbind(tr_id[ok] + 1L, sp_id[ok] + 1L)]
          added <- c(added, "diag_species")
        }
      }

      ## diag_cluster2: per-(trait, cluster2-level) random intercept.
      ## src/gllvmTMB.cpp:1500 declares r_c2 as n_traits x n_cluster2 and
      ## :3409 adds eta(o) += r_c2(t, cluster2_id(o)) -- a renamed copy of
      ## diag_species, so the same (trait, group) index order. The levels are
      ## rebuilt the way the fit built them: factor() on the training column
      ## (R/fit-multi.R:4743-4747). A new row whose cluster2 level is unseen
      ## gets no contribution, as for the species tier.
      c2_col <- object$cluster2_col
      if (isTRUE(object$use$diag_cluster2) && !is.null(c2_col) &&
            c2_col %in% names(nd) && c2_col %in% names(object$data)) {
        lv_c2 <- levels(factor(object$data[[c2_col]]))
        c2_id <- as.integer(factor(as.character(nd[[c2_col]]),
                                   levels = lv_c2)) - 1L
        r_c2 <- matrix(
          par[names(par) == "r_c2"],
          nrow = object$n_traits,
          ncol = length(lv_c2)
        )
        ok_c2 <- !is.na(c2_id) & c2_id >= 0L & c2_id < length(lv_c2) &
          !is.na(tr_id)
        if (any(ok_c2)) {
          eta[ok_c2] <- eta[ok_c2] + r_c2[cbind(tr_id[ok_c2] + 1L, c2_id[ok_c2] + 1L)]
          added <- c(added, "diag_cluster2")
        }
      }

      ## Site-species (W) tiers. These are indexed by the unit-observation
      ## column, which `newdata` need not carry at all -- so they are added
      ## only when it is present and its levels resolve against training.
      ss_col <- object$unit_obs_col
      ss_id <- if (!is.null(ss_col) && ss_col %in% names(nd)) {
        as.integer(factor(as.character(nd[[ss_col]]),
                          levels = levels(object$data[[ss_col]]))) - 1L
      } else {
        NULL
      }
      if (!is.null(ss_id) && any(!is.na(ss_id))) {
        ok_ss <- !is.na(ss_id) & ss_id >= 0 & ss_id < object$n_site_species &
          !is.na(tr_id)
        ## rr_W: src/gllvmTMB.cpp:2503-2507 --
        ## eta(o) += sum_k Lambda_W(t, k) * z_W(k, ss).
        if (isTRUE(object$use$rr_W)) {
          z_W <- matrix(
            par[names(par) == "z_W"],
            nrow = object$d_W,
            ncol = object$n_site_species
          )
          L_W <- object$report$Lambda_W
          if (!is.null(L_W) && any(ok_ss)) {
            eta[ok_ss] <- eta[ok_ss] + rowSums(
              L_W[tr_id[ok_ss] + 1L, , drop = FALSE] *
                t(z_W[, ss_id[ok_ss] + 1L, drop = FALSE])
            )
            added <- c(added, "rr_W")
          }
        }
        ## diag_W: src/gllvmTMB.cpp:2509 -- eta(o) += s_W(t, ss).
        if (isTRUE(object$use$diag_W) && any(ok_ss)) {
          s_W <- .gllvmTMB_predict_random_effect_matrix(
            object, par, "s_W", object$n_traits, object$n_site_species
          )
          eta[ok_ss] <- eta[ok_ss] +
            s_W[cbind(tr_id[ok_ss] + 1L, ss_id[ok_ss] + 1L)]
          added <- c(added, "diag_W")
        }
      }

      ## phylo_slope: the slope-only phylogenetic / pedigree random regression,
      ## `phylo_slope(x | group)` or `animal_slope(x | group)` grouped on a
      ## column other than the trait column. src/gllvmTMB.cpp documents the
      ## block beside its DATA declarations and adds it as
      ##   PARAMETER_VECTOR(b_phy_slope)   -- length n_aug_phy_slope
      ##   eta(o) += b_phy_slope(phylo_slope_aug_id(o)) * x_phy_slope(o)
      ## in the `else` arm of use_phylo_slope_correlated, so it is rebuilt only
      ## when that flag is off. The intercept-plus-slope and response-column
      ## routes raise use_phylo_slope too, but they live in b_phy_aug /
      ## Z_phy_aug, are not rebuilt here, and stay in the warning below.
      ##
      ## The node of a group level is read off the training rows:
      ## phylo_slope_aug_id is one node per level (R/fit-multi.R,
      ## .resolve_phylo_slope_precision()), and extract_Sigma() resolves labels
      ## the same way. That covers a tree with unobserved tips and internal
      ## nodes without a second lookup. A level the fit never saw gets no
      ## contribution, like the other group-indexed tiers. If `newdata` lacks
      ## the grouping or the covariate column the tier is not re-added and the
      ## warning below still names it.
      td_ps <- object$tmb_data
      if (isTRUE(as.integer(td_ps$use_phylo_slope) == 1L) &&
            !isTRUE(as.integer(td_ps$use_phylo_slope_correlated) == 1L)) {
        cs_ps <- Filter(
          function(cs) identical(cs$kind, "phylo_slope"),
          object$covstructs
        )
        b_ps <- par[names(par) == "b_phy_slope"]
        node_train <- as.integer(td_ps$phylo_slope_aug_id)
        if (length(cs_ps) == 1L && is.name(cs_ps[[1L]]$group) &&
              length(b_ps) == td_ps$n_aug_phy_slope &&
              length(node_train) == NROW(object$data)) {
          g_col <- as.character(cs_ps[[1L]]$group)
          x_col <- deparse(cs_ps[[1L]]$lhs)
          if (all(c(g_col, x_col) %in% names(nd)) &&
                g_col %in% names(object$data)) {
            g_train <- as.character(object$data[[g_col]])
            lv_ps <- unique(g_train)
            node_lv <- node_train[match(lv_ps, g_train)]
            ## Refuse to guess if the stored rows and nodes do not line up as
            ## one node per level.
            if (identical(node_lv[match(g_train, lv_ps)], node_train)) {
              node <- node_lv[match(as.character(nd[[g_col]]), lv_ps)]
              ok_ps <- !is.na(node)
              if (any(ok_ps)) {
                eta[ok_ps] <- eta[ok_ps] +
                  b_ps[node[ok_ps] + 1L] * as.numeric(nd[[x_col]])[ok_ps]
                added <- c(added, "phylo_slope")
              }
            }
          }
        }
      }

      ## phylo_latent_slope: reduced-rank phylogenetic / animal random
      ## regression, `phylo_latent(1 + x | species, d = K)` or
      ## `animal_latent(1 + x | id, d = K, ...)` (#1138). The template adds
      ## this block straight after `phylo_slope` and before `re_int`
      ## (src/gllvmTMB.cpp:3713-3725); the same order is kept here.
      phylo_latent_slope_res <-
        .gllvmTMB_phylo_latent_slope_newdata_contrib(object, nd, tr_id)
      if (!is.null(phylo_latent_slope_res) &&
            isTRUE(phylo_latent_slope_res$any_matched)) {
        eta <- eta + phylo_latent_slope_res$contrib
        added <- c(added, "phylo_latent_slope")
      }

      ## re_int: ordinary `(1 | group)` random intercepts.
      ## src/gllvmTMB.cpp:2609 -- eta(o) += u_re_int(re_int_offsets(term) + gid),
      ## where gid indexes the term's own grouping factor and the terms are
      ## packed end-to-end into one vector via re_int_offsets.
      ##
      ## #1138 originally recorded this tier as unreachable, on the grounds
      ## that its group mapping was not a top-level field on the fit. That was
      ## wrong: `fit$re_int` carries `groups`, `n_groups` and `offsets`
      ## (R/fit-multi.R:7217), which is exactly what is needed. Levels are
      ## rebuilt the way the fit built them -- `factor()` on the training
      ## column (R/fit-multi.R:2385-2387).
      if (isTRUE(object$use$re_int) && is.list(object$re_int) &&
            length(object$re_int$groups)) {
        u_re <- par[names(par) == "u_re_int"]
        grps <- as.character(object$re_int$groups)
        offs <- as.integer(object$re_int$offsets)
        ngr <- as.integer(object$re_int$n_groups)
        hit <- FALSE
        for (k in seq_along(grps)) {
          gcol <- grps[k]
          if (!gcol %in% names(nd) || !gcol %in% names(object$data)) next
          lv <- levels(factor(object$data[[gcol]]))
          gid <- as.integer(factor(as.character(nd[[gcol]]), levels = lv)) - 1L
          okg <- !is.na(gid) & gid >= 0L & gid < ngr[k]
          if (!any(okg)) next
          idx <- offs[k] + gid[okg] + 1L
          if (max(idx) > length(u_re)) next
          eta[okg] <- eta[okg] + u_re[idx]
          hit <- TRUE
        }
        if (hit) added <- c(added, "re_int")
      }

      ## spde_dep_slope: the per-trait intercept and slope fields of
      ## `spatial_dep(1 + x | coords)` / `spatial_indep(1 + x | coords)`
      ## (#1138). The template adds them through its `use_spde_slope` block
      ## (src/gllvmTMB.cpp:3486-3494), so both switches are accounted for.
      ## Such a fit has no intercept-only SPDE field, so nothing is added
      ## between this term and the ones above it.
      spde_dep_slope_contrib <-
        .gllvmTMB_spde_dep_slope_newdata_contrib(object, nd, tr_id)
      if (!is.null(spde_dep_slope_contrib)) {
        eta <- eta + spde_dep_slope_contrib
        added <- c(added, "spde_slope", "spde_dep_slope")
      }

      ## Spatial (SPDE) field. Before #1132 this tier was dropped in silence
      ## -- at training locations too -- while the branch below reported that
      ## random effects had been added.
      spde_contrib <- .gllvmTMB_spde_newdata_contrib(object, nd, tr_id)
      if (!is.null(spde_contrib)) {
        eta <- eta + spde_contrib
        added <- c(added, "spde")
      }
      ## spde_slope: the intercept and slope fields of
      ## `spatial_unique(1 + x | coords)` (#1138). The template adds this
      ## block straight after the intercept-only field above
      ## (src/gllvmTMB.cpp:3486-3494); the same order is kept here.
      spde_slope_contrib <- .gllvmTMB_spde_slope_newdata_contrib(object, nd)
      if (!is.null(spde_slope_contrib)) {
        eta <- eta + spde_slope_contrib
        added <- c(added, "spde_slope")
      }
      ## `lv_B` carries no eta term of its own: it is the score mean, already
      ## inside U_B_total above, so it counts as handled whenever rr_B is.
      ##
      ## spde_latent_slope: the reduced-rank intercept and slope fields of
      ## `spatial_latent(1 + x | coords, d = K)` (#1138). It is the last
      ## spatial term the template adds (src/gllvmTMB.cpp:3495-3507), so it
      ## stays the last one added here.
      spde_latent_slope_contrib <-
        .gllvmTMB_spde_latent_slope_newdata_contrib(object, nd, tr_id)
      if (!is.null(spde_latent_slope_contrib)) {
        eta <- eta + spde_latent_slope_contrib
        added <- c(added, "spde_latent_slope")
      }
      handled <- added
      if (!is.null(phylo_latent_slope_res) &&
            !isTRUE(phylo_latent_slope_res$any_matched)) {
        ## Every row had an unseen or missing species level while both the
        ## grouping and covariate columns were present: zero contribution is
        ## intentional, not an omitted tier.
        handled <- c(handled, "phylo_latent_slope")
      }
      if (length(unit_index_tiers) && !any(unit_ok) &&
            !is.null(unit_lbl) && unit_lbl %in% names(nd)) {
        ## Every row had an unseen or missing unit level: tiers were intentionally skipped,
        ## not omitted for lack of newdata support (#1946).
        handled <- c(handled, unit_index_tiers)
      }
      if (isTRUE(object$use$lv_B) &&
            (isTRUE(object$use$rr_B) || "rr_B" %in% handled)) {
        handled <- c(handled, "lv_B")
      }
      unhandled <- .gllvmTMB_predict_unhandled_re_tiers(object, handled)
      if (length(added)) {
        cli::cli_inform(c(
          "i" = "Random effects re-added on {.arg newdata} for: {.val {added}} (where site / species levels matched the training factors)."
        ))
      }
      if (length(unhandled)) {
        cli::cli_warn(c(
          "{.fn predict} cannot re-add every active random-effect tier on {.arg newdata}.",
          "x" = "Omitted from the returned prediction: {.val {unhandled}}.",
          "!" = "These terms are missing at training rows too, so the result is not comparable with {.code predict(object)}.",
          "i" = "Use {.code newdata = NULL} for the full conditional predictor, or {.code re_form = ~0} for the fixed-effects-only one."
        ), class = "gllvmTMB_predict_newdata_re_dropped")
      }
    }
    out <- data.frame(
      .gllvmTMB_drop_newdata_est(nd), est = eta, stringsAsFactors = FALSE
    )
    out <- .gllvmTMB_echo_newdata_allow_unseen(
      out, newdata, allow_unseen_cols
    )
  }
  if (type == "response") {
    ## Per-row inverse link (BUG-1 / issue #399). On a mixed-family fit each
    ## row's link differs; `object$family$linkinv` is only the FIRST trait's
    ## link (family[[1]]), so it would mis-transform every non-first-family
    ## cell. Dispatch on the per-row (family_id, link_id).
    fid_vec <- object$tmb_data$family_id_vec
    lid_vec <- object$tmb_data$link_id_vec
    if (is.null(newdata)) {
      ## Training-row prediction: eta is row-aligned with family_id_vec /
      ## link_id_vec (both length n_obs).
      if (!is.null(fid_vec) && length(fid_vec) == nrow(out)) {
        ## Per-row structural-zero probability for zi_* families (fid
        ## 17/18/19): object$report$zi is per-TRAIT (length n_traits),
        ## looked up here via the training rows' trait_id.
        tids_row <- object$tmb_data$trait_id
        zi_row <- if (!is.null(object$report$zi) && !is.null(tids_row) &&
                     length(tids_row) == length(fid_vec)) {
          object$report$zi[tids_row + 1L]
        } else {
          NULL
        }
        eta_link <- out$est
        out$est <- .apply_linkinv_per_row(
          eta_link,
          fid_vec,
          lid_vec,
          sigma_eps = object$report$sigma_eps,
          zi = zi_row,
          tab_delta = object$tmb_data$tab_delta[tids_row + 1L],
          tab_phi = object$report$phi_beta[tids_row + 1L]
        )
        ## ordinal_probit / ordinal_logit rows: expected category (#1949).
        out$est <- .gllvmTMB_ordinal_expected_category(
          object, out$est, eta_link, fid_vec, tids_row + 1L
        )
      } else if (!is.null(object$family$linkinv)) {
        out$est <- object$family$linkinv(out$est)
      }
    } else {
      ## newdata rows. The per-row (family, link) is recovered from the fit's
      ## `family_var` column when `newdata` carries it -- the ids are a
      ## function of that column, never of the trait. The per-trait modal
      ## fallback below cannot represent a family that varies WITHIN a trait,
      ## which is exactly an isdm_sources() fit: the detection arm silently
      ## received the count arm's inverse link (#1132).
      per_row <- .gllvmTMB_newdata_family_ids(object, nd)
      tids_train <- object$tmb_data$trait_id
      if (!is.null(per_row)) {
        ## S1 (2026-09-02 review): zi_* rows here previously got NO zi
        ## lookup at all, so this branch silently returned the naive
        ## count-only mean `mu` instead of `(1-zi)*mu` -- unlike the
        ## training-row branch above. .gllvmTMB_newdata_family_ids() keys
        ## on the family-selector column, not the trait, but object$report
        ## $zi is indexed by TRAIT, so the lookup goes through
        ## object$trait_col on `out` (present whenever newdata carries a
        ## trait column, which every mixed-family predict() requires).
        zi_row_nd <- if (!is.null(object$report$zi) &&
                         !is.null(object$trait_col) &&
                         object$trait_col %in% names(out)) {
          tr_nd <- as.integer(out[[object$trait_col]])
          out_zi <- rep(NA_real_, length(tr_nd))
          in_range <- !is.na(tr_nd) & tr_nd >= 1L & tr_nd <= length(object$report$zi)
          out_zi[in_range] <- object$report$zi[tr_nd[in_range]]
          out_zi
        } else {
          NULL
        }
        tr_tab <- match(as.character(out[[object$trait_col]]),
                        levels(object$data[[object$trait_col]]))
        eta_link <- out$est
        out$est <- .apply_linkinv_per_row(
          eta_link,
          per_row$fid,
          per_row$lid,
          sigma_eps = object$report$sigma_eps,
          zi = zi_row_nd,
          tab_delta = object$tmb_data$tab_delta[tr_tab],
          tab_phi = object$report$phi_beta[tr_tab]
        )
        out$est <- .gllvmTMB_ordinal_expected_category(
          object, out$est, eta_link, per_row$fid, tr_tab
        )
      } else if (!is.null(fid_vec) && !is.null(tids_train) &&
            object$trait_col %in% names(out)) {
        n_tr <- nlevels(object$data[[object$trait_col]])
        fid_by_trait <- integer(n_tr)
        lid_by_trait <- integer(n_tr)
        for (t in seq_len(n_tr)) {
          rows_t <- which((tids_train + 1L) == t)
          if (length(rows_t) == 0L) {
            fid_by_trait[t] <- fid_vec[1L]
            lid_by_trait[t] <- lid_vec[1L]
          } else {
            fid_by_trait[t] <- .modal_integer_id(
              fid_vec[rows_t],
              fallback = fid_vec[1L]
            )
            lid_by_trait[t] <- .modal_integer_id(
              lid_vec[rows_t],
              fallback = lid_vec[1L]
            )
          }
        }
        tr_out <- as.integer(out[[object$trait_col]])
        ## Rows whose trait is unknown to the training factor fall back to the
        ## first trait's link (NA trait index).
        tr_out[is.na(tr_out)] <- 1L
        ## Per-trait zi (fid 17/18/19), same modal-fallback shape as
        ## fid_by_trait/lid_by_trait above: object$report$zi is already
        ## indexed by trait, so no modal step is needed, just the same
        ## trait-index lookup.
        zi_by_trait <- if (!is.null(object$report$zi) &&
                           length(object$report$zi) == n_tr) {
          object$report$zi
        } else {
          rep(NA_real_, n_tr)
        }
        eta_link <- out$est
        out$est <- .apply_linkinv_per_row(
          eta_link,
          fid_by_trait[tr_out],
          lid_by_trait[tr_out],
          sigma_eps = object$report$sigma_eps,
          zi = zi_by_trait[tr_out],
          tab_delta = object$tmb_data$tab_delta[tr_out],
          tab_phi = object$report$phi_beta[tr_out]
        )
        out$est <- .gllvmTMB_ordinal_expected_category(
          object, out$est, eta_link, fid_by_trait[tr_out], tr_out
        )
      } else if (!is.null(object$family$linkinv)) {
        out$est <- object$family$linkinv(out$est)
      }
    }
  }
  if (has_multinomial) {
    return(.predict_multinomial_mixed(object, type, out, eta))
  }
  if (isTRUE(se.fit)) {
    ## Training rows keep the historical fixed-effect-only SE. Newdata
    ## rows that passed the guard use the joint-precision SPDE route.
    if (!is.null(newdata)) {
      se_link <- .gllvmTMB_predict_se_newdata_spde(object, nd_for_se, X_for_se)
    } else {
      se_link <- .gllvmTMB_predict_se_link(object)
    }
    if (type == "response") {
      if (!is.null(newdata)) {
        per_row <- .gllvmTMB_newdata_family_ids(object, nd_for_se)
        if (!is.null(per_row)) {
          zi_row_se <- if (!is.null(object$report$zi) &&
                           !is.null(object$trait_col) &&
                           object$trait_col %in% names(out)) {
            tr_nd <- as.integer(out[[object$trait_col]])
            out_zi <- rep(NA_real_, length(tr_nd))
            in_range <- !is.na(tr_nd) & tr_nd >= 1L &
              tr_nd <= length(object$report$zi)
            out_zi[in_range] <- object$report$zi[tr_nd[in_range]]
            out_zi
          } else {
            NULL
          }
          tr_tab <- match(
            as.character(out[[object$trait_col]]),
            levels(object$data[[object$trait_col]])
          )
          deriv <- .dlinkinv_per_row(
            eta, per_row$fid, per_row$lid,
            sigma_eps = object$report$sigma_eps,
            zi = zi_row_se
          )
          deriv <- .gllvmTMB_ordinal_expected_category(
            object, deriv, eta, per_row$fid, tr_tab, deriv = TRUE
          )
          out$se.fit <- se_link * abs(deriv)
        } else if (!is.null(object$tmb_data$family_id_vec) &&
                     !is.null(object$tmb_data$trait_id) &&
                     !is.null(object$trait_col) &&
                     object$trait_col %in% names(out)) {
          fid_vec <- object$tmb_data$family_id_vec
          lid_vec <- object$tmb_data$link_id_vec
          tids_train <- object$tmb_data$trait_id
          n_tr <- nlevels(object$data[[object$trait_col]])
          fid_by_trait <- integer(n_tr)
          lid_by_trait <- integer(n_tr)
          for (t in seq_len(n_tr)) {
            rows_t <- which((tids_train + 1L) == t)
            if (length(rows_t) == 0L) {
              fid_by_trait[t] <- fid_vec[1L]
              lid_by_trait[t] <- lid_vec[1L]
            } else {
              fid_by_trait[t] <- .modal_integer_id(
                fid_vec[rows_t], fallback = fid_vec[1L]
              )
              lid_by_trait[t] <- .modal_integer_id(
                lid_vec[rows_t], fallback = lid_vec[1L]
              )
            }
          }
          tr_out <- as.integer(out[[object$trait_col]])
          tr_out[is.na(tr_out)] <- 1L
          zi_by_trait <- if (!is.null(object$report$zi) &&
                             length(object$report$zi) == n_tr) {
            object$report$zi
          } else {
            rep(NA_real_, n_tr)
          }
          deriv <- .dlinkinv_per_row(
            eta, fid_by_trait[tr_out], lid_by_trait[tr_out],
            sigma_eps = object$report$sigma_eps,
            zi = zi_by_trait[tr_out]
          )
          deriv <- .gllvmTMB_ordinal_expected_category(
            object, deriv, eta, fid_by_trait[tr_out], tr_out, deriv = TRUE
          )
          out$se.fit <- se_link * abs(deriv)
        } else {
          cli::cli_warn(c(
            "Could not determine the per-row inverse-link derivative for {.code type = \"response\"}.",
            "i" = "Returning {.code NA} for {.field se.fit}."
          ))
          out$se.fit <- rep(NA_real_, length(eta))
        }
      } else {
        fid_vec <- object$tmb_data$family_id_vec
        lid_vec <- object$tmb_data$link_id_vec
        if (!is.null(fid_vec) && length(fid_vec) == length(eta)) {
          tids_se <- object$tmb_data$trait_id
          zi_row_se <- if (!is.null(object$report$zi) && !is.null(tids_se) &&
                           length(tids_se) == length(fid_vec)) {
            object$report$zi[tids_se + 1L]
          } else {
            NULL
          }
          deriv <- .dlinkinv_per_row(
            eta, fid_vec, lid_vec,
            sigma_eps = object$report$sigma_eps,
            zi = zi_row_se
          )
          ## ordinal rows: derivative of the expected category, to match `est`.
          deriv <- .gllvmTMB_ordinal_expected_category(
            object, deriv, eta, fid_vec, tids_se + 1L, deriv = TRUE
          )
          out$se.fit <- se_link * abs(deriv)
        } else {
          cli::cli_warn(c(
            "Could not determine the per-row inverse-link derivative for {.code type = \"response\"}.",
            "i" = "Returning {.code NA} for {.field se.fit}."
          ))
          out$se.fit <- rep(NA_real_, length(eta))
        }
      }
    } else {
      out$se.fit <- se_link
    }
    attr(out, "se.fit.scale") <- type
    attr(out, "se.fit.conditional") <- is.null(newdata)
    if (!is.null(newdata)) {
      attr(out, "se.fit.re_aware") <- TRUE
    }
  }
  out
}

#' Fitted values from a fitted gllvmTMB model
#'
#' A thin wrapper over [predict.gllvmTMB_multi()] at the training rows
#' (`newdata = NULL`). Returns the fitted values as a numeric vector in the
#' same row order as the model's training data (so `as.numeric(fitted(fit))`
#' works without reaching for `$est`). Row identifiers live on
#' `predict(object, newdata = NULL, ...)` instead. `...` is forwarded to
#' `predict()` unchanged, so its other arguments (`se.fit`, `re_form`) work
#' here too.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param type One of `"response"` (default, the `fitted()` convention) or
#'   `"link"`.
#' @param ... Forwarded to [predict.gllvmTMB_multi()] (e.g. `se.fit`,
#'   `re_form`); see its documentation for what each accepts.
#'
#' @return A numeric vector of fitted values on the requested scale, one
#'   element per training row in data order. When `se.fit = TRUE`, a
#'   `se.fit` attribute carries the conditional standard errors from
#'   `predict()`, with `se.fit.scale` and `se.fit.conditional` copied from
#'   that call. **For a `multinomial()` fit** the vector follows
#'   `.predict_multinomial()`'s row order (K values per observation on
#'   `type = "response"`, K-1 on `type = "link"`). In a family list with a
#'   `multinomial()` trait it follows the rows of `predict()`.
#' @export
fitted.gllvmTMB_multi <- function(object, type = c("response", "link"), ...) {
  type <- match.arg(type)
  out <- predict(object, newdata = NULL, type = type, ...)
  vals <- as.numeric(out[["est"]])
  if ("se.fit" %in% names(out)) {
    attr(vals, "se.fit") <- as.numeric(out[["se.fit"]])
  }
  for (nm in c("se.fit.scale", "se.fit.conditional")) {
    a <- attr(out, nm)
    if (!is.null(a)) {
      attr(vals, nm) <- a
    }
  }
  vals
}

#' Deviance of a fitted gllvmTMB model
#'
#' `-2 * logLik(object)`, delegating through [logLik.gllvmTMB_multi()]
#' rather than recomputing anything independently. This is deliberate: on a
#' penalised (ridged) fit -- `aghq_ridge` set to a finite value --
#' `logLik()` already discloses, with a warning, that the returned value is
#' the unpenalised log-likelihood evaluated AT a penalised MAP point, not at
#' its own maximum. Because `deviance()` is defined purely in terms of
#' `logLik()` here, that same disclosure fires exactly once and is not
#' repeated or re-derived.
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param ... Currently unused.
#'
#' @return A single numeric value, `-2 * as.numeric(logLik(object))`. On a
#'   ridged fit this carries the same MAP-point caveat as `logLik()`: the
#'   value is `-2` times the unpenalised likelihood at the penalised
#'   estimate, not at its own maximum, and the warning issued by `logLik()`
#'   is inherited unchanged.
#' @export
deviance.gllvmTMB_multi <- function(object, ...) {
  .gllvmTMB_warn_convergence_status(object)
  -2 * as.numeric(stats::logLik(object, ...))
}

## Internal-only reconstruction-uncertainty helper for `predict_missing(se =
## TRUE)` (Design 119 Slice 1, the R1-quad route). GAUSSIAN FAMILIES ONLY in
## this slice; register status `heuristic_unvalidated` -- no coverage
## evidence exists and nothing here is exported or advertised.
##
## se_confidence: delta-method SE of the conditional mean mu_ut at a masked
## cell (u, t), combining two curvature sources in quadrature (design sec.3
## R1-quad):
##   var(eta_ut) = var_fix(eta_ut)                  -- .gllvmTMB_predict_se_link()
##               + lambda_t' Cov(u_hat_i) lambda_t   -- getLV(se = TRUE)'s
##                                                       per-axis marginal
##                                                       variance (diagonal
##                                                       only -- cross-axis
##                                                       and b_fix/u_hat
##                                                       cross-covariance are
##                                                       OMITTED, exactly the
##                                                       approximation Design
##                                                       119 sec.3 documents
##                                                       for R1-quad)
##   se_confidence = sqrt(var(eta_ut)) * |d(linkinv)/d(eta)|   (identity for
##                                                               gaussian)
## se_prediction: se_confidence in quadrature with the family noise variance
## V_family (gaussian: sigma_eps^2 on the response scale; identical on the
## link scale here because the family's link is identity).
##
## Only the ordinary between-site latent-variable block (rr_B / z_B, the
## loadings tier of `latent()`) is added. A diag_B ("unique"/Psi) companion
## or a within-site rr_W block, if present in the fit, is NOT accounted for
## -- this mirrors the scope of predict()'s own newdata random-effect loop
## above, which likewise only ever adds rr_B/diag_B/propto and never rr_W.
## Whether that omission is material is exactly the open question the
## Design 119 sec.4 coverage campaign exists to answer, not something this
## comment can settle.
##
## `route = "quad"` is the R1-quad approximation above. `route = "joint"` is
## the R1-joint route Design 119 sec.7 prescribes after wave-1 found R1-quad
## systematically OVER-covers se_confidence (diagonal conditional latent
## variance plus the full fixed block double-counts shared information):
## var(eta_ut) = w' Q^{-1} w, where Q is the joint (fixed + random)
## precision from `TMB::sdreport(obj, getJointPrecision = TRUE)` and w is
## the exact (not approximate -- eta is linear in b_fix and z_B) gradient
## of eta_ut with respect to the full joint parameter vector: the free
## X_fix row entries at the b_fix positions, plus lambda_t at that unit's
## z_B positions, zero elsewhere. This is the same b_fix/z_B block-position
## convention `.gllvmTMB_predict_se_link()` and `extract_ordination()`
## already rely on (verified positionally identical to
## `names(fit$tmb_obj$env$last.par.best)` -- see
## `test-predict-missing-se.R`'s one-cell numeric cross-check). The solve is
## always sparse (`Matrix::solve(Q, W)`, CHOLMOD under the hood); Q is never
## densified in production code.
##
## `route = "joint_load"` is R1-joint+loadings (Design 119 sec.7b), added
## after wave-1b found route = "joint" UNDER-covers: eta_ut = x_ut'b +
## lambda_t'u_i has a THIRD nonzero gradient block,
## d(eta_ut)/d(lambda_{t,k}) = u_{i,k}, that route = "joint" omitted. The
## loading lambda_{t,k} is not itself a free TMB parameter -- it is read
## out of a packed vector `theta_rr_B` by `gll_unpack_rr_loadings()`
## (src/gllvmTMB.cpp), one scalar copy per free (row, column) cell of the
## loading matrix (diagonal first, then the strict lower triangle,
## column-by-column) and a hard structural zero above the diagonal. This
## packing is a pure position embedding, not a smooth reparameterisation
## (no exp/Cholesky-product/normalisation), so d(lambda_{t,k})/d(theta_j)
## is exactly 1 at the one theta position lambda_{t,k} was copied from and
## 0 elsewhere -- no chain rule beyond that copy is needed.
## `.gllvmTMB_rr_loading_theta_positions()` below reproduces the C++
## cursor exactly and was checked empirically (not just read off the
## source) on a rank-2, 4-trait fixture: every free (row, column) cell's
## `fit$report$Lambda_B` value matched
## `fit$tmb_obj$env$last.par.best[theta_rr_B position]` exactly, and every
## NA (structural) cell was exactly 0 (see the "loading position mapping"
## test in test-predict-missing-se.R). The third block's w entries are
## therefore `u_hat_{i,k}` (the unit's own fitted `z_B` score, from
## `last.par.best`) at each free theta position for that trait row.
.gllvmTMB_predict_missing_se <- function(
  fit,
  type = c("link", "response"),
  route = c("quad", "joint", "joint_load", "sim", "boot"),
  n_sim = 2000L,
  sim_seed = NULL,
  n_boot = 200L,
  boot_seed = NULL,
  boot_dgp = c("ml", "reml")
) {
  type <- match.arg(type)
  route <- match.arg(route)
  boot_dgp <- match.arg(boot_dgp)
  fid_vec <- fit$tmb_data$family_id_vec
  if (is.null(fid_vec) || !all(fid_vec == 0L)) {
    cli::cli_abort(c(
      "{.code predict_missing(se = TRUE)} is only implemented for gaussian fits in this slice.",
      "i" = "Design 119 Slice 3 will extend {.code se = TRUE} to other families once per-family coverage evidence exists.",
      ">" = "Use {.code se = FALSE} for point-only reconstructions on this family."
    ), class = "gllvmTMB_predict_missing_se_family_unsupported")
  }
  ## Reuses the same refusal set predict(se.fit = TRUE) already enforces:
  ## mi(), REML, multinomial, no sdreport, non-pdHess. `newdata = NULL`
  ## always holds here -- predict_missing() has no newdata argument.
  .gllvmTMB_predict_se_guard(fit, newdata = NULL)

  eta <- as.numeric(fit$report$eta)
  n_obs <- length(eta)
  iyo <- fit$tmb_data$is_y_observed
  masked <- if (is.null(iyo)) integer(0L) else which(iyo == 0L)

  ## `route = "sim"` (Design 119 R2) bypasses the shared quad/joint variance
  ## + sigma_eps-in-quadrature machinery entirely -- it gets se_confidence,
  ## se_prediction AND the empirical quantile columns directly from Monte
  ## Carlo draws. See `.gllvmTMB_predict_missing_sim()`'s header comment.
  if (route == "sim") {
    return(.gllvmTMB_predict_missing_sim(
      fit, masked, n_obs, n_sim = n_sim, sim_seed = sim_seed
    ))
  }

  ## `route = "boot"` (Design 119 R3, sec.7d) likewise bypasses the shared
  ## machinery entirely -- every quantity comes from full refits, not a
  ## variance-propagation formula. See
  ## `.gllvmTMB_predict_missing_boot()`'s header comment for the derivation.
  if (route == "boot") {
    return(.gllvmTMB_predict_missing_boot(
      fit, masked, n_obs, n_boot = n_boot, boot_seed = boot_seed,
      boot_dgp = boot_dgp
    ))
  }

  var_eta <- if (route == "joint") {
    .gllvmTMB_predict_missing_var_eta_joint(fit, masked, n_obs)
  } else if (route == "joint_load") {
    .gllvmTMB_predict_missing_var_eta_joint(
      fit, masked, n_obs, include_loadings = TRUE
    )
  } else {
    .gllvmTMB_predict_missing_var_eta_quad(fit, masked, n_obs)
  }
  se_eta <- sqrt(pmax(var_eta, 0))

  sigma_eps <- .gllvmTMB_sigma_eps(fit)
  deriv <- .dlinkinv_per_row(
    eta, fid_vec, fit$tmb_data$link_id_vec, sigma_eps = sigma_eps
  )
  ## Gaussian is identity-link (deriv == 1 exactly), so se_confidence is the
  ## same whether `type` is "link" or "response" -- kept type-aware anyway
  ## so the shape of this function generalises when Slice 3 adds families
  ## whose link is not identity.
  se_confidence <- if (type == "response") se_eta * abs(deriv) else se_eta
  se_prediction <- sqrt(se_confidence^2 + sigma_eps^2)

  list(se_confidence = se_confidence, se_prediction = se_prediction)
}

## R1-quad: var_fix(eta) (.gllvmTMB_predict_se_link()) plus the diagonal
## rr_B latent-score curvature, in quadrature. See the parent function's
## header comment for the full derivation and documented omissions.
.gllvmTMB_predict_missing_var_eta_quad <- function(fit, masked, n_obs) {
  se_fix <- .gllvmTMB_predict_se_link(fit)

  se_lat2 <- rep(0, n_obs)
  if (isTRUE(fit$use$rr_B) && length(masked) > 0L) {
    ord <- extract_ordination(fit, level = "unit")
    if (!is.null(ord)) {
      se_mat   <- .getLV_se(fit, level = "B", scores = ord$scores)
      var_mat  <- se_mat^2
      Lambda   <- ord$loadings
      trait_id <- as.integer(fit$data[[fit$trait_col]])
      unit_id  <- as.integer(fit$data[[fit$unit_col]])
      lam_rows <- Lambda[trait_id[masked], , drop = FALSE]
      var_rows <- var_mat[unit_id[masked], , drop = FALSE]
      se_lat2[masked] <- rowSums(lam_rows^2 * var_rows)
    }
  }

  se_fix^2 + se_lat2
}

## Position map for `gll_unpack_rr_loadings()` (src/gllvmTMB.cpp): for an
## `n_rows x rank` loading matrix packed as `theta` (diagonal entries
## first, column by column; then the strict lower triangle, column by
## column), returns an `n_rows x rank` integer matrix whose (row, column)
## entry is that cell's 1-indexed position within `theta`, or `NA` for a
## structural (upper-triangle) zero that is not a free parameter at all.
## Reproduces the C++ cursor loop exactly rather than a closed-form
## formula, so it is trivially checkable against the source side by side.
.gllvmTMB_rr_loading_theta_positions <- function(n_rows, rank) {
  pos <- matrix(NA_integer_, nrow = n_rows, ncol = rank)
  cursor <- 0L
  for (column in seq_len(rank)) {
    cursor <- cursor + 1L
    pos[column, column] <- cursor
  }
  for (column in seq_len(rank)) {
    if (column < n_rows) {
      for (row in (column + 1L):n_rows) {
        cursor <- cursor + 1L
        pos[row, column] <- cursor
      }
    }
  }
  pos
}

## R1-joint (`include_loadings = FALSE`): var(eta_ut) = w' Q^{-1} w via the
## joint (fixed + random) precision, w carrying the b_fix and z_B blocks.
## R1-joint+loadings (`include_loadings = TRUE`, Design 119 sec.7b): w
## gains a third block, the free `theta_rr_B` positions for trait row t,
## with entries u_hat_{i,k} (that unit's own fitted z_B score at axis k).
## See the parent function's header comment for the full derivation. The
## sparse-solve machinery is otherwise shared between the two so
## `route = "joint"` cannot silently drift when the third block is added.
## Exported (`@noRd`, internal) mainly so the test suite can call it
## directly for the one-cell numeric cross-check against a dense solve.
.gllvmTMB_predict_missing_var_eta_joint <- function(
  fit, masked, n_obs, include_loadings = FALSE
) {
  var_eta <- rep(0, n_obs)
  if (length(masked) == 0L) {
    return(var_eta)
  }

  sdr_joint <- .gllvmTMB_sdreport_loading_ridge(fit$tmb_obj, fit$opt$par,
    fit$aghq$ridge_tau %||% Inf, getJointPrecision = TRUE)
  Q <- sdr_joint$jointPrecision
  if (is.null(Q)) {
    cli::cli_abort(c(
      "{.code route = \"joint\"} requires a joint precision from {.fn sdreport}.",
      "i" = "{.fn TMB::sdreport} did not return a {.field jointPrecision} block for this fit."
    ), class = "gllvmTMB_predict_missing_se_joint_precision_unavailable")
  }
  par_names <- rownames(Q)

  status <- .gllvmTMB_xcoef_status(fit)
  free <- status != "fixed"
  Xf <- fit$X_fix[, free, drop = FALSE]
  bfix_pos <- which(par_names == "b_fix")
  if (length(bfix_pos) != sum(free)) {
    cli::cli_abort(c(
      "Could not align the {.field b_fix} block in the joint precision with the free fixed-effect columns.",
      "i" = "Expected {sum(free)} free {.field b_fix} entries; found {length(bfix_pos)}."
    ), class = "gllvmTMB_predict_missing_se_joint_block_mismatch")
  }

  has_rr_B <- isTRUE(fit$use$rr_B)
  zB_pos_mat <- NULL
  Lambda <- NULL
  theta_pos_mat <- NULL
  theta_idx <- NULL
  z_B_est <- NULL
  if (has_rr_B) {
    zB_pos <- which(par_names == "z_B")
    if (length(zB_pos) != fit$d_B * fit$n_sites) {
      cli::cli_abort(c(
        "Could not align the {.field z_B} block in the joint precision.",
        "i" = "Expected {fit$d_B * fit$n_sites} entries; found {length(zB_pos)}."
      ), class = "gllvmTMB_predict_missing_se_joint_block_mismatch")
    }
    zB_pos_mat <- matrix(zB_pos, nrow = fit$d_B, ncol = fit$n_sites)
    Lambda <- fit$report$Lambda_B

    if (isTRUE(include_loadings)) {
      n_traits <- nrow(Lambda)
      theta_idx <- which(par_names == "theta_rr_B")
      ## The parenthesis is load-bearing: `%/%` binds TIGHTER than `*` in R,
      ## so `d * (d - 1L) %/% 2L` evaluates as `d * ((d - 1L) %/% 2L)`, which
      ## is 0 at d = 2 (and 4 at d = 4) instead of the intended triangular
      ## count 1 (and 6). The guard then demanded p*d free entries where the
      ## packing supplies p*d - d(d-1)/2, and every rank-2 fit aborted --
      ## invisible at rank 1, where both spellings agree. Caught by the
      ## wave-1c campaign (25 traits, d = 2: expected 50, found 49).
      expected_theta <- n_traits * fit$d_B - (fit$d_B * (fit$d_B - 1L)) %/% 2L
      if (length(theta_idx) != expected_theta) {
        cli::cli_abort(c(
          "Could not align the {.field theta_rr_B} block in the joint precision.",
          "i" = "Expected {expected_theta} free loading entries; found {length(theta_idx)}."
        ), class = "gllvmTMB_predict_missing_se_joint_block_mismatch")
      }
      theta_pos_mat <- .gllvmTMB_rr_loading_theta_positions(n_traits, fit$d_B)
      par_est <- fit$tmb_obj$env$last.par.best
      z_B_est <- matrix(
        par_est[names(par_est) == "z_B"], nrow = fit$d_B, ncol = fit$n_sites
      )
    }
  }

  trait_id <- as.integer(fit$data[[fit$trait_col]])
  unit_id  <- as.integer(fit$data[[fit$unit_col]])

  n_par <- nrow(Q)
  n_m <- length(masked)
  i_idx <- integer(0); j_idx <- integer(0); x_val <- numeric(0)
  for (k in seq_along(masked)) {
    i <- masked[k]
    xf_row <- Xf[i, ]
    nz <- which(xf_row != 0)
    if (length(nz)) {
      i_idx <- c(i_idx, bfix_pos[nz])
      j_idx <- c(j_idx, rep(k, length(nz)))
      x_val <- c(x_val, xf_row[nz])
    }
    if (has_rr_B) {
      s <- unit_id[i]
      t <- trait_id[i]
      pos <- zB_pos_mat[, s]
      lam <- Lambda[t, ]
      i_idx <- c(i_idx, pos)
      j_idx <- c(j_idx, rep(k, length(pos)))
      x_val <- c(x_val, lam)

      if (isTRUE(include_loadings)) {
        theta_row <- theta_pos_mat[t, ]
        free_axes <- which(!is.na(theta_row))
        if (length(free_axes)) {
          pos_theta <- theta_idx[theta_row[free_axes]]
          u_vals <- z_B_est[free_axes, s]
          i_idx <- c(i_idx, pos_theta)
          j_idx <- c(j_idx, rep(k, length(pos_theta)))
          x_val <- c(x_val, u_vals)
        }
      }
    }
  }
  W <- Matrix::sparseMatrix(
    i = i_idx, j = j_idx, x = x_val, dims = c(n_par, n_m)
  )

  ## Sparse solve -- never a dense inverse of Q.
  V <- Matrix::solve(Q, W)
  var_masked <- Matrix::colSums(W * V)

  var_eta[masked] <- as.numeric(var_masked)
  var_eta
}

## Design 119 R2 (sec.3 "R2 -- Simulation-based prediction intervals";
## sec.7c residual diagnosis). `route = "joint_load"` (the best delta-method
## route measured) still under-covers by ~1.2 points at 95%, and sec.7c
## names two remaining structural limits of ANY delta-method route: (a) the
## plug-in/Laplace curvature has no allowance for the extra uncertainty a
## fully Bayesian treatment would add for estimated hyperparameters
## (no Kass-Steffey-style second-order term), and (b) mean +/- z*se assumes
## the predictive distribution of eta_ut (and, for se_prediction, y_ut) is
## NORMAL. `route = "sim"` replaces assumption (b) with Monte Carlo draws
## and empirical quantiles -- it makes NO normality assumption -- and gets
## V_family EXACTLY by simulating the response rather than adding a plug-in
## sigma_eps^2 term in quadrature. It still keeps every parameter at its
## ESTIMATE (a plug-in simulation, exactly like joint_load's w' Q^{-1} w
## curvature), so it does NOT address (a) -- that is R3's job (sec.3
## parametric bootstrap). If "sim" lands calibrated where "joint_load" did
## not, the residual gap was tail shape (b); if "sim" still under-covers by
## a similar margin, the residual is parameter/hyperparameter uncertainty
## (a) and R3 is required. That contrast is the reason to build this route
## at all, not a fourth delta variant.
##
## Mechanics: draws the SAME gradient-relevant parameter subvector that
## `route = "joint_load"` uses -- the free `b_fix` positions actually used
## by a masked row's design row, the `z_B` scores of every masked cell's
## own unit, and the free `theta_rr_B` loading entries of every masked
## cell's own trait row -- from its EXACT joint-precision-implied marginal
## normal, N(theta_hat, Sigma_sub), where Sigma_sub is the relevant
## submatrix of Q^{-1} (never the inverse of a submatrix of Q -- that is a
## different, wrong, quantity). Sigma_sub is obtained the same way the
## existing joint route gets `var_masked`: solving Q against unit-vector
## columns (`Matrix::solve(Q, S)`), never densifying Q. One multivariate
## draw per simulation replicate gives a joint (b_fix*, z_B*, theta_rr_B*)
## triple; eta*_ut is then formed EXACTLY (not linearised, unlike every
## other route in this file) as
##   eta*_ut = eta_hat_ut + x_ut'(b_free* - b_free_hat)
##                        + [lambda_t*' u_i* - lambda_t_hat' u_i_hat]
## which is algebraically identical to recomputing eta* = x'b* +
## lambda_t*'u_i* from scratch, given every OTHER term (rr_W, diag_B, ...)
## is held at its fitted value -- the same scope every other route in this
## file documents (see the parent dispatcher's header comment). y*_ut is
## eta*_ut plus one gaussian family draw, `rnorm(sd = sigma_eps_hat)`.
## `se_confidence` / `se_prediction` are the empirical sd of eta* / y*
## across replicates; `q_lo_conf`/`q_hi_conf` and `q_lo_pred`/`q_hi_pred`
## (nominal 95%) and their `*90` companions (nominal 90%) are the empirical
## 2.5/97.5 and 5/95 percentiles -- the actual point of this route, since a
## non-normal EMPIRICAL quantile is exactly what mean +/- z*se cannot
## produce.
.gllvmTMB_predict_missing_sim <- function(
  fit, masked, n_obs, n_sim = 2000L, sim_seed = NULL
) {
  out_names <- c(
    "se_confidence", "se_prediction",
    "q_lo_conf", "q_hi_conf", "q_lo_pred", "q_hi_pred",
    "q_lo_conf90", "q_hi_conf90", "q_lo_pred90", "q_hi_pred90"
  )
  result <- stats::setNames(
    lapply(out_names, function(nm) rep(NA_real_, n_obs)), out_names
  )
  if (length(masked) == 0L) {
    return(result)
  }
  stopifnot(
    "n_sim must be a single value >= 2" =
      is.numeric(n_sim) && length(n_sim) == 1L && n_sim >= 2L
  )
  n_sim <- as.integer(round(n_sim))

  sdr_joint <- .gllvmTMB_sdreport_loading_ridge(fit$tmb_obj, fit$opt$par,
    fit$aghq$ridge_tau %||% Inf, getJointPrecision = TRUE)
  Q <- sdr_joint$jointPrecision
  if (is.null(Q)) {
    cli::cli_abort(c(
      "{.code route = \"sim\"} requires a joint precision from {.fn sdreport}.",
      "i" = "{.fn TMB::sdreport} did not return a {.field jointPrecision} block for this fit."
    ), class = "gllvmTMB_predict_missing_se_joint_precision_unavailable")
  }
  par_names <- rownames(Q)
  par_est <- fit$tmb_obj$env$last.par.best

  status <- .gllvmTMB_xcoef_status(fit)
  free <- status != "fixed"
  Xf <- fit$X_fix[, free, drop = FALSE]
  bfix_pos_all <- which(par_names == "b_fix")
  if (length(bfix_pos_all) != sum(free)) {
    cli::cli_abort(c(
      "Could not align the {.field b_fix} block in the joint precision with the free fixed-effect columns.",
      "i" = "Expected {sum(free)} free {.field b_fix} entries; found {length(bfix_pos_all)}."
    ), class = "gllvmTMB_predict_missing_se_joint_block_mismatch")
  }

  trait_id <- as.integer(fit$data[[fit$trait_col]])
  unit_id  <- as.integer(fit$data[[fit$unit_col]])
  masked_trait <- trait_id[masked]
  masked_unit  <- unit_id[masked]
  n_masked <- length(masked)

  xf_masked <- Xf[masked, , drop = FALSE]
  nz_cols <- which(Matrix::colSums(abs(xf_masked) > 0) > 0)
  bfix_needed_pos <- bfix_pos_all[nz_cols]
  needed_pos <- bfix_needed_pos

  has_rr_B <- isTRUE(fit$use$rr_B)
  u_sites <- integer(0)
  zB_pos_mat <- NULL
  theta_pos_mat <- NULL
  theta_idx <- NULL
  Lambda_hat <- NULL
  trait_axis_map <- list()
  zB_needed_pos <- integer(0)
  theta_needed_pos <- integer(0)

  if (has_rr_B) {
    zB_pos <- which(par_names == "z_B")
    if (length(zB_pos) != fit$d_B * fit$n_sites) {
      cli::cli_abort(c(
        "Could not align the {.field z_B} block in the joint precision.",
        "i" = "Expected {fit$d_B * fit$n_sites} entries; found {length(zB_pos)}."
      ), class = "gllvmTMB_predict_missing_se_joint_block_mismatch")
    }
    zB_pos_mat <- matrix(zB_pos, nrow = fit$d_B, ncol = fit$n_sites)
    u_sites <- sort(unique(masked_unit))
    zB_needed_pos <- as.vector(zB_pos_mat[, u_sites, drop = FALSE])
    needed_pos <- c(needed_pos, zB_needed_pos)

    Lambda_hat <- fit$report$Lambda_B
    n_traits <- nrow(Lambda_hat)
    theta_idx <- which(par_names == "theta_rr_B")
    ## Same parenthesisation fix as the joint_load route (sec.7c): `%/%`
    ## binds tighter than `*`, so this parenthesis is load-bearing.
    expected_theta <- n_traits * fit$d_B - (fit$d_B * (fit$d_B - 1L)) %/% 2L
    if (length(theta_idx) != expected_theta) {
      cli::cli_abort(c(
        "Could not align the {.field theta_rr_B} block in the joint precision.",
        "i" = "Expected {expected_theta} free loading entries; found {length(theta_idx)}."
      ), class = "gllvmTMB_predict_missing_se_joint_block_mismatch")
    }
    theta_pos_mat <- .gllvmTMB_rr_loading_theta_positions(n_traits, fit$d_B)

    u_traits <- sort(unique(masked_trait))
    cursor <- 0L
    for (t in u_traits) {
      row <- theta_pos_mat[t, ]
      free_axes <- which(!is.na(row))
      n_axes <- length(free_axes)
      pos_theta <- if (n_axes > 0L) theta_idx[row[free_axes]] else integer(0)
      theta_needed_pos <- c(theta_needed_pos, pos_theta)
      trait_axis_map[[as.character(t)]] <- list(
        free_axes = free_axes,
        rows = if (n_axes > 0L) (cursor + 1L):(cursor + n_axes) else integer(0)
      )
      cursor <- cursor + n_axes
    }
    needed_pos <- c(needed_pos, theta_needed_pos)
  }

  n_needed <- length(needed_pos)
  n_par <- nrow(Q)
  S <- Matrix::sparseMatrix(
    i = needed_pos, j = seq_len(n_needed), x = 1,
    dims = c(n_par, n_needed)
  )
  ## Sparse solve -- never a dense inverse of Q. Sigma_sub is the SUBMATRIX
  ## of Q^{-1} at the needed positions (obtained via S), not the inverse of
  ## the submatrix of Q -- those are different quantities.
  V <- Matrix::solve(Q, S)
  Sigma_sub <- as.matrix(V[needed_pos, , drop = FALSE])
  Sigma_sub <- (Sigma_sub + t(Sigma_sub)) / 2

  U <- tryCatch(chol(Sigma_sub), error = function(e) NULL)
  if (is.null(U)) {
    jitter <- 1e-8 * mean(diag(Sigma_sub))
    U <- tryCatch(
      chol(Sigma_sub + diag(jitter, n_needed)), error = function(e) NULL
    )
  }
  if (is.null(U)) {
    cli::cli_abort(
      "{.code route = \"sim\"}: the involved-parameter covariance is not numerically positive definite.",
      class = "gllvmTMB_predict_missing_se_sim_not_pd"
    )
  }

  ## RNG discipline: never disturb the caller's global RNG state.
  has_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  old_seed <- if (has_seed) get(".Random.seed", envir = .GlobalEnv) else NULL
  on.exit({
    if (has_seed) {
      assign(".Random.seed", old_seed, envir = .GlobalEnv)
    } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
      rm(".Random.seed", envir = .GlobalEnv)
    }
  }, add = TRUE)
  seed_use <- if (is.null(sim_seed)) {
    .gllvmTMB_predict_missing_sim_default_seed(fit)
  } else {
    as.integer(sim_seed)
  }
  set.seed(seed_use)

  Z <- matrix(stats::rnorm(n_needed * n_sim), nrow = n_needed, ncol = n_sim)
  Devs <- t(U) %*% Z

  n_bfix <- length(bfix_needed_pos)
  bfix_dev <- Devs[seq_len(n_bfix), , drop = FALSE]
  eta_hat_masked <- as.numeric(fit$report$eta)[masked]
  delta_fix <- if (length(nz_cols) > 0L) {
    as.matrix(xf_masked[, nz_cols, drop = FALSE] %*% bfix_dev)
  } else {
    matrix(0, n_masked, n_sim)
  }
  sim_eta <- delta_fix + eta_hat_masked

  if (has_rr_B) {
    n_zB <- length(zB_needed_pos)
    zB_dev <- Devs[(n_bfix + 1L):(n_bfix + n_zB), , drop = FALSE]
    dU_arr <- array(
      as.matrix(zB_dev), dim = c(fit$d_B, length(u_sites), n_sim)
    )
    n_theta <- length(theta_needed_pos)
    theta_dev <- if (n_theta > 0L) {
      Devs[(n_bfix + n_zB + 1L):(n_bfix + n_zB + n_theta), , drop = FALSE]
    } else {
      matrix(numeric(0), 0L, n_sim)
    }

    ## The bilinear cross term (lambda_t*)'(u_i*) is recomputed EXACTLY per
    ## masked cell -- see the header comment. Looping over masked cells
    ## (rarely more than a few hundred at a coverage-campaign scale) with
    ## vectorised n_sim-length arithmetic inside each iteration.
    delta_lat <- matrix(0, n_masked, n_sim)
    for (k in seq_len(n_masked)) {
      t <- masked_trait[k]
      s <- masked_unit[k]
      s_idx <- match(s, u_sites)
      dU_s <- dU_arr[, s_idx, ]
      if (is.null(dim(dU_s))) dU_s <- matrix(dU_s, nrow = fit$d_B)
      lam_hat_t <- Lambda_hat[t, ]
      u_hat_s <- par_est[zB_pos_mat[, s]]

      info <- trait_axis_map[[as.character(t)]]
      dLam_t <- matrix(0, fit$d_B, n_sim)
      if (length(info$rows) > 0L) {
        dLam_t[info$free_axes, ] <- theta_dev[info$rows, , drop = FALSE]
      }

      term1 <- as.numeric(crossprod(lam_hat_t, dU_s))
      term2 <- as.numeric(crossprod(dLam_t, u_hat_s))
      term3 <- colSums(dLam_t * dU_s)
      delta_lat[k, ] <- term1 + term2 + term3
    }
    sim_eta <- sim_eta + delta_lat
  }

  sigma_eps <- .gllvmTMB_sigma_eps(fit)
  sim_y <- sim_eta + matrix(
    stats::rnorm(n_masked * n_sim, sd = sigma_eps), n_masked, n_sim
  )

  se_confidence <- apply(sim_eta, 1L, stats::sd)
  se_prediction <- apply(sim_y, 1L, stats::sd)
  q_conf   <- t(apply(sim_eta, 1L, stats::quantile,
                       probs = c(0.025, 0.975), names = FALSE))
  q_pred   <- t(apply(sim_y,   1L, stats::quantile,
                       probs = c(0.025, 0.975), names = FALSE))
  q_conf90 <- t(apply(sim_eta, 1L, stats::quantile,
                       probs = c(0.05, 0.95), names = FALSE))
  q_pred90 <- t(apply(sim_y,   1L, stats::quantile,
                       probs = c(0.05, 0.95), names = FALSE))

  result$se_confidence[masked] <- se_confidence
  result$se_prediction[masked] <- se_prediction
  result$q_lo_conf[masked]   <- q_conf[, 1L]
  result$q_hi_conf[masked]   <- q_conf[, 2L]
  result$q_lo_pred[masked]   <- q_pred[, 1L]
  result$q_hi_pred[masked]   <- q_pred[, 2L]
  result$q_lo_conf90[masked] <- q_conf90[, 1L]
  result$q_hi_conf90[masked] <- q_conf90[, 2L]
  result$q_lo_pred90[masked] <- q_pred90[, 1L]
  result$q_hi_pred90[masked] <- q_pred90[, 2L]
  result
}

## Deterministic default seed for `route = "sim"` when the caller does not
## supply `sim_seed`: a pure function of the fitted parameter vector, so
## repeated calls on the SAME fit reproduce identical draws without the
## caller needing to know or pass anything. Not a cryptographic hash --
## just a cheap, deterministic scalar summary of `last.par.best`.
.gllvmTMB_predict_missing_sim_default_seed <- function(fit) {
  par <- as.numeric(fit$tmb_obj$env$last.par.best)
  h <- sum(par * seq_along(par))
  as.integer(abs(round(h * 1e6)) %% 2147483647L)
}

## R3 (Design 119 sec.3, sec.7d): the parametric bootstrap route.
##
## DERIVATION. The target is the sampling distribution of the pivot
## `eta_hat - eta_true` at a masked cell -- what every delta-method route
## (quad/joint/joint_load) and the plug-in simulation route ("sim")
## approximate holding theta fixed at theta_hat. `route = "sim"` (sec.7d)
## established that the residual 0.4-0.9-point coverage shortfall is NOT
## the normal-quantile assumption (empirical quantiles removed that) -- it
## is that sigma_eps and the joint precision Q are both evaluated AT
## theta_hat (the classic plug-in of the estimator's own uncertainty),
## which only REFITTING propagates. R3 refits:
##
##   for b = 1..n_boot:
##     1. Simulate a COMPLETE dataset at theta_hat: draw fresh latent
##        scores u_b ~ N(0, I_q) (the model's own prior, at the fitted
##        scale), form eta_b = X b_hat + Lambda_hat u_b for EVERY cell
##        (observed AND masked), and draw y_b = eta_b + N(0, sigma_eps_hat^2)
##        (gaussian family draw). eta_b/y_b at the masked cells are this
##        replicate's TRUTH.
##     2. Mask the SAME cells in y_b and refit (same formula/spec,
##        `miss_control(response = "include")`, silent, `se = FALSE` --
##        no sdreport inside the loop) -> theta_hat_b.
##     3. Predict the masked cells from the refit: eta_hat_b. Gaussian is
##        identity-link, so the response-scale estimate IS eta_hat_b (same
##        convention every other route here already documents).
##     4. Record the pivot residuals d_eta_b = eta_hat_b - eta_b (the
##        confidence estimand) and d_y_b = eta_hat_b - y_b (the prediction
##        estimand, which folds in the family draw).
##
## Every b is a FULL refit, so parameter uncertainty (b_fix, loadings,
## sigma_eps), conditional latent-score uncertainty, AND dispersion
## uncertainty are all propagated together -- nothing here is plug-in.
## se_confidence/se_prediction are sd(d_eta)/sd(d_y). The interval for the
## REAL fit is `eta_hat - quantile(d_eta, c(0.975, 0.025))` for the
## confidence estimand and `eta_hat - quantile(d_y, c(0.975, 0.025))` for
## the prediction estimand -- note the reversed order: subtracting the
## UPPER pivot quantile gives the LOWER endpoint, because
## `eta_hat - eta_true =d= eta_hat_b - eta_b` is solved for `eta_true`.
##
## SCOPE (narrow, matching the other three routes' own rr_B-only scope, but
## STRICT here rather than silently-omitted: a full refit needs the WHOLE
## generative model, so an unsupported structure is an error, not a missing
## term in a variance sum). Gaussian family only (checked by the parent
## function, `.gllvmTMB_predict_missing_se()`). The random-effect structure
## must be a single ordinary loadings-only `latent()` term (rr_B,
## `unique = FALSE`) and nothing else -- no diag_B/Psi companion, no rr_W,
## no phylo/spatial/kernel/spde term, no `Xcoef_fixed` constraint. This is
## exactly what `.pm_se_data()`/`.pm_se_fit()` in test-predict-missing-se.R
## and the Design 119 sec.4 campaign fixture
## (dev/cov119/harness/cov119-dgp.R) both fit.
##
## REFIT MECHANICS. There is no general `update()`/stored `$call` for a
## `gllvmTMB_multi` fit to replay with new data, so the refit formula is
## rebuilt from already-resolved, post-desugar fields every `gllvmTMB()`
## call already carries: `fit$formula` (the fixed-effect-only formula,
## identical whether the original call used the long or the `traits()`
## wide grammar) plus the single `fit$covstructs[[1]]` entry (`kind =
## "rr"`, `lhs`/`group` language objects) reassembled into a `latent()`
## term. Verified empirically (not just read off the source) to reproduce
## the ORIGINAL fit's logLik to full numerical precision on both a
## long-format fixture and the wide `traits()` campaign fixture.
.gllvmTMB_predict_missing_boot_refit_spec <- function(fit) {
  .structured_rho_refit_assert(fit, ".gllvmTMB_predict_missing_boot_refit_spec")
  other_flags <- c(
    "diag_B", "rr_W", "diag_W", "rr_B_slope", "diag_B_slope",
    "phylo_rr", "phylo_latent_slope", "phylo_diag", "phylo_unique",
    "spatial_scalar", "spatial_latent", "spatial_latent_unique",
    "indep_B", "indep_W", "indep_cluster", "phylo_indep", "spatial_indep",
    "dep_B", "dep_W", "dep_cluster", "phylo_dep", "spatial_dep",
    "phylo_dep_slope", "phylo_indep_slope", "kernel", "spde",
    "spde_slope", "spde_dep_slope", "spde_indep_slope", "spde_latent_slope",
    "lv_B", "diag_species", "diag_cluster2", "equalto", "propto", "re_int"
  )
  ## `fit$Xcoef_fixed` is always a resolved (non-NULL) structure with a
  ## `status` entry per fixed-effect column -- "estimated" for every column
  ## is the ordinary, unconstrained case; anything else means one or more
  ## coefficients are held at a user-supplied fixed value, which the refit
  ## reconstruction below does not carry through.
  has_constrained_xcoef <- !is.null(fit$Xcoef_fixed$status) &&
    any(fit$Xcoef_fixed$status != "estimated")
  unsupported <- !isTRUE(fit$use$rr_B) ||
    any(vapply(fit$use[other_flags], isTRUE, logical(1))) ||
    length(fit$covstructs) != 1L ||
    !identical(fit$covstructs[[1]]$kind, "rr") ||
    has_constrained_xcoef
  if (unsupported) {
    cli::cli_abort(c(
      "{.code se_route = \"boot\"} currently supports gaussian fits with a single ordinary loadings-only {.fn latent} term only.",
      "i" = "Refitting needs the WHOLE generative model; an unsupported random-effect structure cannot be safely simulated by this route.",
      ">" = "Use {.code se_route = \"sim\"} or a delta-method route for other structures."
    ), class = "gllvmTMB_predict_missing_se_boot_unsupported_structure")
  }
  cs <- fit$covstructs[[1]]
  latent_call <- as.call(list(
    quote(latent), bquote(.(cs$lhs) | .(cs$group)), d = fit$d_B, unique = FALSE
  ))
  ## Keep the fitted formula's environment, as .reconstruct_multi_formula()
  ## does: a term such as I(x^power) may refer to an object held only there.
  formula_full <- stats::as.formula(
    paste(
      paste(deparse(fit$formula), collapse = " "), "+",
      paste(deparse(latent_call), collapse = " ")
    ),
    env = environment(fit$formula) %||% parent.frame()
  )
  list(
    formula   = formula_full,
    resp_name = all.vars(fit$formula)[1],
    unit      = fit$unit_col,
    trait     = fit$trait_col,
    cluster   = fit$cluster_col,
    cluster2  = fit$cluster2_col
  )
}

.gllvmTMB_predict_missing_boot <- function(
  fit, masked, n_obs, n_boot = 200L, boot_seed = NULL, boot_dgp = "ml"
) {
  out_names <- c(
    "se_confidence", "se_prediction",
    "q_lo_conf", "q_hi_conf", "q_lo_pred", "q_hi_pred",
    "q_lo_conf90", "q_hi_conf90", "q_lo_pred90", "q_hi_pred90"
  )
  result <- stats::setNames(
    lapply(out_names, function(nm) rep(NA_real_, n_obs)), out_names
  )
  result$n_boot_ok <- rep(NA_integer_, n_obs)
  if (length(masked) == 0L) {
    return(result)
  }
  stopifnot(
    "n_boot must be a single value >= 2" =
      is.numeric(n_boot) && length(n_boot) == 1L && n_boot >= 2L
  )
  n_boot <- as.integer(round(n_boot))

  spec <- .gllvmTMB_predict_missing_boot_refit_spec(fit)

  ## Design 119 sec.7e (wave-3 diagnosis): the generative WORLD for the B
  ## complete-data draws should come from the LEAST-BIASED estimate of
  ## truth, while the quantity being pivoted (`eta_hat_masked` below, and
  ## every inner refit) stays exactly the user's own estimator (ML).
  ## `boot_dgp = "ml"` (default, byte-identical to the pre-sec.7e route)
  ## generates from the same ML fit being intervalised. `boot_dgp = "reml"`
  ## fits ONE auxiliary REML model on the SAME (masked) data/formula/spec
  ## and reads b_fix/Lambda_B/sigma_eps from IT instead -- REML's known
  ## direction of correction (larger variance/loading estimates at small
  ## n, converging to ML as n grows) is exactly what wave-3 found the "ml"
  ## world was missing (ML pivots systematically narrow because the world
  ## they are drawn from already carries ML's own downward bias, so the
  ## bootstrap "re-imports" it instead of correcting for it, unlike `sim`
  ## which draws from the joint-precision NORMAL rather than resimulating
  ## the point estimate itself).
  ##
  ## EXTRACTION, verified empirically (not read off the source): under
  ## `REML = TRUE`, `b_fix` moves into TMB's `random` vector (integrated
  ## out by Laplace) and therefore never appears in `sd_report$par.fixed`
  ## -- but it DOES still appear, under the same name, at the SAME
  ## `last.par.best` positions (the FULL joint parameter vector at the
  ## optimum, "random" and "fixed" alike) that the ML path already reads.
  ## So no extraction change was needed for `b_fix`; `Lambda_B`/`sigma_eps`
  ## come from `report$`/`.gllvmTMB_sigma_eps()`, which are populated
  ## identically regardless of REML/ML (TMB's REPORT() runs at
  ## `last.par.best` either way). Checked on a large-n (300-site) fixture
  ## where REML approx ML: max|b_fix_reml - b_fix_ml| = 8.4e-6,
  ## sigma_eps relative difference 0.34%, max|Lambda_B_reml - Lambda_B_ml|
  ## = 0.0042 -- REML converges to ML as expected, confirming the read is
  ## from the right block rather than some other (silently wrong) one.
  theta_src <- fit
  if (identical(boot_dgp, "reml")) {
    fit_reml_aux <- tryCatch(
      suppressWarnings(suppressMessages(gllvmTMB(
        formula  = spec$formula,
        data     = fit$data,
        unit     = spec$unit,
        trait    = spec$trait,
        cluster  = spec$cluster,
        cluster2 = spec$cluster2,
        family   = fit$family_input,
        known_sigma_eps = fit$known_sigma_eps,
        missing  = miss_control(response = "include"),
        REML     = TRUE,
        silent   = TRUE
      ))),
      error = function(e) NULL
    )
    reml_ok <- !is.null(fit_reml_aux) && tryCatch(
      isTRUE(identical(fit_reml_aux$opt$convergence, 0L)) &&
        is.finite(as.numeric(stats::logLik(fit_reml_aux))),
      error = function(e) FALSE
    )
    if (!reml_ok) {
      cli::cli_abort(c(
        "{.code se_route = \"boot\", boot_dgp = \"reml\"}: the auxiliary REML fit failed or did not converge.",
        "i" = "The REML-corrected bootstrap world could not be generated -- no silent fallback to {.code boot_dgp = \"ml\"}.",
        ">" = "Inspect the data/model, or explicitly pass {.code boot_dgp = \"ml\"}."
      ), class = "gllvmTMB_predict_missing_se_boot_reml_aux_failed")
    }
    theta_src <- fit_reml_aux
  }

  par_names <- names(theta_src$tmb_obj$env$last.par.best)
  par_est   <- theta_src$tmb_obj$env$last.par.best
  b_hat        <- as.numeric(par_est[par_names == "b_fix"])
  Lambda_hat   <- theta_src$report$Lambda_B
  sigma_eps_hat <- .gllvmTMB_sigma_eps(theta_src)
  trait_id <- as.integer(fit$data[[fit$trait_col]])
  unit_id  <- as.integer(fit$data[[fit$unit_col]])
  n_masked <- length(masked)
  ## The REAL fit's own (ML) point estimate -- the anchor the returned
  ## interval is built around (`eta_hat - quantile(pivot, ...)`), ALWAYS
  ## from `fit`, never from `theta_src`/a bootstrap replicate's estimate,
  ## regardless of `boot_dgp`.
  eta_hat_masked <- as.numeric(fit$report$eta)[masked]

  Xb <- as.numeric(theta_src$X_fix %*% b_hat)
  Lambda_row_all <- Lambda_hat[trait_id, , drop = FALSE]

  ## RNG discipline, matching route = "sim": never disturb the caller's
  ## global RNG state.
  has_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  old_seed <- if (has_seed) get(".Random.seed", envir = .GlobalEnv) else NULL
  on.exit({
    if (has_seed) {
      assign(".Random.seed", old_seed, envir = .GlobalEnv)
    } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
      rm(".Random.seed", envir = .GlobalEnv)
    }
  }, add = TRUE)
  seed_use <- if (is.null(boot_seed)) {
    .gllvmTMB_predict_missing_sim_default_seed(fit)
  } else {
    as.integer(boot_seed)
  }
  set.seed(seed_use)

  d_eta <- matrix(NA_real_, n_masked, n_boot)
  d_y   <- matrix(NA_real_, n_masked, n_boot)
  n_ok  <- 0L

  data_b   <- fit$data
  iyo_ref  <- fit$tmb_data$is_y_observed

  for (b in seq_len(n_boot)) {
    u_b   <- matrix(stats::rnorm(fit$d_B * fit$n_sites), fit$d_B, fit$n_sites)
    lat_b <- rowSums(Lambda_row_all * t(u_b)[unit_id, , drop = FALSE])
    eta_b <- Xb + lat_b
    y_b   <- eta_b + stats::rnorm(n_obs, sd = sigma_eps_hat)

    data_b[[spec$resp_name]] <- y_b
    data_b[[spec$resp_name]][masked] <- NA_real_

    fit_b <- tryCatch(
      suppressWarnings(suppressMessages(gllvmTMB(
        formula  = spec$formula,
        data     = data_b,
        unit     = spec$unit,
        trait    = spec$trait,
        cluster  = spec$cluster,
        cluster2 = spec$cluster2,
        family   = fit$family_input,
        known_sigma_eps = fit$known_sigma_eps,
        missing  = miss_control(response = "include"),
        silent   = TRUE
      ))),
      error = function(e) NULL
    )
    if (is.null(fit_b)) next

    conv <- tryCatch(
      isTRUE(identical(fit_b$opt$convergence, 0L)) &&
        is.finite(as.numeric(stats::logLik(fit_b))) &&
        identical(fit_b$tmb_data$is_y_observed, iyo_ref),
      error = function(e) FALSE
    )
    if (!conv) next

    eta_hat_b <- as.numeric(fit_b$report$eta)[masked]
    if (!all(is.finite(eta_hat_b))) next

    n_ok <- n_ok + 1L
    d_eta[, n_ok] <- eta_hat_b - eta_b[masked]
    d_y[, n_ok]   <- eta_hat_b - y_b[masked]
  }

  result$n_boot_ok[masked] <- n_ok

  ## Failure discipline (Design 119 R3 build note): a refit that errors or
  ## does not converge is DROPPED from the pivot sample and COUNTED, never
  ## silently ignored. Fewer than 50% surviving refits is treated as too
  ## thin a sample to trust -- return NA SEs/quantiles with a recorded
  ## (warned) reason rather than reporting an interval from a handful of
  ## draws.
  if (n_ok < ceiling(n_boot / 2)) {
    cli::cli_warn(c(
      "{.code se_route = \"boot\"}: only {n_ok} of {n_boot} refits converged (< 50%).",
      "i" = "Returning NA standard errors and quantiles for this fit rather than a silently thin bootstrap sample.",
      ">" = "See {.field n_boot_ok} in the returned data frame."
    ), class = "gllvmTMB_predict_missing_se_boot_too_few_ok")
    return(result)
  }

  d_eta <- d_eta[, seq_len(n_ok), drop = FALSE]
  d_y   <- d_y[, seq_len(n_ok), drop = FALSE]

  se_confidence <- apply(d_eta, 1L, stats::sd)
  se_prediction <- apply(d_y,   1L, stats::sd)

  q_eta   <- t(apply(d_eta, 1L, stats::quantile,
                      probs = c(0.025, 0.975), names = FALSE))
  q_y     <- t(apply(d_y,   1L, stats::quantile,
                      probs = c(0.025, 0.975), names = FALSE))
  q_eta90 <- t(apply(d_eta, 1L, stats::quantile,
                      probs = c(0.05, 0.95), names = FALSE))
  q_y90   <- t(apply(d_y,   1L, stats::quantile,
                      probs = c(0.05, 0.95), names = FALSE))

  result$se_confidence[masked] <- se_confidence
  result$se_prediction[masked] <- se_prediction
  ## `eta_hat - quantile(pivot, c(0.975, 0.025))`: subtracting the UPPER
  ## pivot quantile (column 2, the 0.975 probability) gives the LOWER
  ## endpoint; see the header derivation.
  result$q_lo_conf[masked]   <- eta_hat_masked - q_eta[, 2L]
  result$q_hi_conf[masked]   <- eta_hat_masked - q_eta[, 1L]
  result$q_lo_pred[masked]   <- eta_hat_masked - q_y[, 2L]
  result$q_hi_pred[masked]   <- eta_hat_masked - q_y[, 1L]
  result$q_lo_conf90[masked] <- eta_hat_masked - q_eta90[, 2L]
  result$q_hi_conf90[masked] <- eta_hat_masked - q_eta90[, 1L]
  result$q_lo_pred90[masked] <- eta_hat_masked - q_y90[, 2L]
  result$q_hi_pred90[masked] <- eta_hat_masked - q_y90[, 1L]

  result
}

#' Predict the masked (missing) response cells of a gllvmTMB fit
#'
#' For a model fitted with `missing = miss_control(response = "include")`
#' (see [miss_control()]), [gllvmTMB()] keeps the rows / cells whose response
#' was missing, masks them out of the likelihood, and predicts them from the
#' fitted model. `predict_missing()` returns those masked response cells with
#' their model-based predictions and the original-row / cell accounting from
#' `fit$missing_data`.
#'
#' Missing responses are *predicted / reconstructed* as fitted values,
#' not latent covariates. The separate [imputed()] extractor returns modelled
#' missing **predictors** from supported `mi()` fits.
#' The point predictions here are the fitted linear predictor (`type = "link"`)
#' or its inverse-link response (`type = "response"`). Reconstruction standard
#' errors and prediction intervals are not currently returned by default.
#'
#' `se = TRUE` is **experimental**: no repeated-sampling coverage evidence
#' exists for `se_confidence` or `se_prediction`, and neither is an interval
#' claim of any kind. It is currently implemented for gaussian
#' fits only (other families abort). Five routes exist (`se_route`):
#' `"quad"` (default) omits the b_fix/latent-score cross-covariance and any
#' `diag_B` ("unique"/Psi) or within-unit (`rr_W`) random-effect
#' contribution and OVER-covers `se_confidence`;
#' `"joint"` computes the exact joint-precision variance for the b_fix and
#' latent-score blocks but omits the loading-uncertainty
#' block entirely and UNDER-covers; `"joint"` and `"quad"` BRACKET nominal
#' coverage. `"joint_load"` adds that third block; it is the best-calibrated
#' delta-method route measured and still falls short of nominal coverage.
#' `"sim"` is a
#' Monte Carlo route: it draws the same gradient-relevant parameter
#' subvector `"joint_load"` uses from its exact joint-precision marginal
#' normal, forms `n_sim` EXACT (non-linearised) draws of
#' `eta* = x'b* + lambda_t*'u_i*`, and adds one gaussian family draw per
#' replicate for `y*`. Unlike the delta-method routes it makes NO normality
#' assumption about the predictive distribution -- `se_confidence` /
#' `se_prediction` are the empirical sd of `eta*` / `y*`, and it ALSO
#' returns empirical-quantile columns (`q_lo_conf`/`q_hi_conf`,
#' `q_lo_pred`/`q_hi_pred` at nominal 95%, and their `*90` companions at
#' nominal 90%) that a normal-quantile route cannot produce. It still holds
#' every parameter at its estimate (a plug-in simulation), so it does not
#' address hyperparameter uncertainty.
#' `"boot"` is a parametric bootstrap: it simulates a
#' complete dataset at the fitted parameters (fresh latent scores AND a
#' fresh family draw for every cell), masks the same cells, and REFITS the
#' model `n_boot` times. Because every replicate is a full refit, it is the
#' only route that propagates parameter (and dispersion) uncertainty rather
#' than holding it fixed at the plug-in estimate; it is also by far the
#' most expensive route (`n_boot` model fits per call) and, in this slice,
#' only supports gaussian fits with a single ordinary loadings-only
#' `latent()` term (see Details in the source for the derivation and the
#' scope guard). A refit that errors or fails to converge is dropped from
#' the pivot sample and counted in `n_boot_ok`; if fewer than half the
#' refits survive, `se_confidence`/`se_prediction`/the quantile columns are
#' `NA` for that fit (with a warning) rather than reporting an interval
#' built from a thin sample.
#'
#' `boot_dgp` controls what parameters generate the `n_boot` complete-data
#' worlds. A bootstrap with `boot_dgp = "ml"` can under-cover at the same
#' level as `"joint_load"`.
#' `"ml"` (default, byte-identical to the pre-sec.7e route) simulates from
#' the SAME ML fit being intervalised -- so at small n its known downward
#' variance/loading bias is "re-imported" into the bootstrap world, making
#' the pivots systematically narrow. `"reml"` fits ONE auxiliary REML model
#' on the same (masked) data/formula first and simulates from ITS
#' parameters instead -- REML's own known bias direction (larger, less
#' biased at small n, converging to ML as n grows) targets exactly that
#' gap. The quantity being pivoted (the point estimate the interval is
#' centred on, and every inner refit) stays ML either way; only the
#' generative world changes. Ignored unless `se_route = "boot"`.
#'
#' Do not surface `se_confidence` / `se_prediction` / the quantile columns
#' as calibrated uncertainty in any user-facing output until a route and family
#' have direct coverage evidence.
#'
#' For [ordinal_probit()] / [ordinal_logit()] traits, `type = "response"`
#' is the **expected category** \eqn{E[k] = \sum_k k \cdot
#' P(\mathrm{category}\ k \mid \eta, \tau)}, computed from the fitted
#' cutpoints (Hadfield 2015 convention: \eqn{\tau_1 = 0} fixed,
#' \eqn{\tau_2, \ldots, \tau_{K-1}} estimated; see [extract_cutpoints()])
#' -- not a probability. It is not an elementwise `pnorm(eta)` /
#' `plogis(eta)`, which is not a category quantity once \eqn{K > 2}.
#' `type = "link"` is unchanged: the probit- or logit-scale linear
#' predictor (per the trait's own family).
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param type One of `"link"` (default; the linear predictor) or
#'   `"response"` (the inverse-link conditional mean; for
#'   [ordinal_probit()] / [ordinal_logit()] traits, the expected category
#'   instead -- see Details). `"response"` stops for a fit with a
#'   [multinomial()] trait; use `predict(fit, type = "response")` there.
#' @param se EXPERIMENTAL, internal-only. If `TRUE`, appends `se_confidence`
#'   (delta-method SE of the reconstructed mean) and `se_prediction`
#'   (`se_confidence` combined with the family noise variance) columns.
#'   Gaussian fits only in this slice; unavailable for AGHQ fits. See Details.
#'   Default `FALSE`.
#' @param se_route EXPERIMENTAL, internal-only. One of `"quad"` (default;
#'   R1-quad), `"joint"` (R1-joint), `"joint_load"` (R1-joint+loadings),
#'   `"sim"` (R2, simulation-based), or `"boot"` (R3, parametric
#'   bootstrap -- see Details). Ignored unless `se = TRUE`.
#' @param n_sim EXPERIMENTAL, internal-only. Number of Monte Carlo
#'   replicates drawn per masked cell when `se_route = "sim"`. Ignored for
#'   every other route. Default `2000`.
#' @param sim_seed EXPERIMENTAL, internal-only. Integer RNG seed for
#'   `se_route = "sim"`. Default `NULL`, which derives a fixed seed from
#'   the fitted parameter vector so repeated calls on the same fit
#'   reproduce identical draws; the caller's global RNG state is always
#'   saved and restored, never disturbed. Ignored for every other route.
#' @param n_boot EXPERIMENTAL, internal-only. Number of full-refit bootstrap
#'   replicates when `se_route = "boot"`. Ignored for every other route.
#'   Default `200`.
#' @param boot_seed EXPERIMENTAL, internal-only. Integer RNG seed for
#'   `se_route = "boot"`. Default `NULL`, which derives a fixed seed from
#'   the fitted parameter vector (same convention as `sim_seed`); the
#'   caller's global RNG state is always saved and restored. Ignored for
#'   every other route.
#' @param boot_dgp EXPERIMENTAL, internal-only. One of `"ml"` (default) or
#'   `"reml"` -- see Details. Ignored unless `se_route = "boot"`.
#' @param ... Unused.
#'
#' @return A data frame with one row per masked response cell, with columns:
#'   `original_row` (the supplied long-data row, the supplied wide-data row
#'   before `traits()` stacking, or -- for a [multinomial()] fit -- the
#'   pre-expansion row of the user's data that the K-1 category-contrast
#'   pseudo-row belongs to; `NA`, with a warning, for a [multinomial()] fit
#'   saved by a version that did not keep these rows),
#'   `model_row` (the row index into the fitted long-format data / response),
#'   the unit / cluster / trait identifier columns, `est` (the prediction
#'   on the requested scale), and, when `se = TRUE`, `se_confidence` and
#'   `se_prediction` (see Details -- EXPERIMENTAL, not a calibrated
#'   interval). When `se = TRUE` and `se_route` is `"sim"` or `"boot"`,
#'   also `q_lo_conf`/`q_hi_conf`, `q_lo_pred`/`q_hi_pred` (empirical
#'   2.5%/97.5% quantiles / bootstrap interval endpoints) and
#'   `q_lo_conf90`/`q_hi_conf90`, `q_lo_pred90`/`q_hi_pred90` (the nominal
#'   90% companions). When `se_route = "boot"`, also `n_boot_ok` (the
#'   number of the `n_boot` refits that converged and entered the pivot
#'   sample). A complete-data fit (no masked cells) returns a zero-row data
#'   frame with the same columns.
#'
#' @seealso [gllvmTMB()], [miss_control()], [predict.gllvmTMB_multi()].
#' @export
predict_missing <- function(
  object,
  type = c("link", "response"),
  se = FALSE,
  se_route = c("quad", "joint", "joint_load", "sim", "boot"),
  n_sim = 2000L,
  sim_seed = NULL,
  n_boot = 200L,
  boot_seed = NULL,
  boot_dgp = c("ml", "reml"),
  ...
) {
  if (!inherits(object, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(object)
  }
  type <- match.arg(type)
  se_route <- match.arg(se_route)
  boot_dgp <- match.arg(boot_dgp)
  if (isTRUE(se) && isTRUE(object$aghq$used)) {
    cli::cli_abort(c(
      "Missing-response uncertainty is not available for AGHQ fits.",
      "i" = "The available uncertainty routes have not been validated for AGHQ fits.",
      ">" = "Use {.code se = FALSE} for point predictions, or refit with Laplace."
    ), class = c("gllvmTMB_aghq_inference_unsupported",
                 "gllvmTMB_aghq_missing_se_unsupported"))
  }

  if (identical(type, "response") && any(object$tmb_data$family_id_vec == 16L)) {
    cli::cli_abort(c(
      "{.fn predict_missing} has no {.code type = \"response\"} for a fit with a {.fn multinomial} trait.",
      "i" = "A missing multinomial response has one probability per category, not one value per model row.",
      ">" = "Use {.code predict(fit, type = \"response\")}, which also returns the missing cells, or {.code type = \"link\"}."
    ), class = "gllvmTMB_predict_missing_multinomial_response")
  }

  md <- object$missing_data
  iyo <- object$tmb_data$is_y_observed
  ## Full per-model-row prediction (eta or response), aligned with the long
  ## stacked data the fit was built on.
  preds <- predict(object, type = type)
  est <- preds$est
  n_model <- length(est)

  ## Identify the masked rows. is_y_observed is the authoritative per-row
  ## mask; fit$missing_data carries the original-row map. Under response="drop"
  ## (or a complete-data include fit) there are no masked rows -> zero rows.
  masked <- if (is.null(iyo)) {
    integer(0L)
  } else {
    which(iyo == 0L)
  }

  ## Original-row / model-row accounting from the shared-contract slot.
  original_row <- if (!is.null(md) && !is.null(md$original_row)) {
    as.integer(md$original_row)
  } else {
    seq_len(n_model)
  }
  if (length(original_row) != n_model) {
    original_row <- seq_len(n_model)
  }
  wide_source_row <- object$traits_meta$source_row
  if (
    identical(object$traits_meta$input_shape, "wide_data_frame") &&
      length(wide_source_row) == n_model
  ) {
    original_row <- as.integer(wide_source_row)
  }

  ## Multinomial (fid 16) fits expand each observation into K-1
  ## category-contrast pseudo-rows before fitting, and a family list also
  ## moves those rows behind the other traits. `md$original_row` above counts
  ## rows of the ALREADY-EXPANDED data, so go back through the row map of the
  ## expansion, and then to the wide row for `traits()` input. Data that the
  ## user expanded have no map and need none. A fit saved by a version that
  ## expanded the data but kept no map (it has `categories`) cannot be mapped.
  expansion_row <- object$multinomial_meta$source_row
  if (!is.null(expansion_row)) {
    long_row <- expansion_row[as.integer(md$original_row)]
    original_row <- if (is.null(wide_source_row)) long_row else
      as.integer(wide_source_row)[long_row]
  } else if (!is.null(object$multinomial_meta$categories)) {
    original_row <- rep(NA_integer_, n_model)
    if (length(masked) > 0L) {
      cli::cli_warn(c(
        "{.field original_row} is {.val {NA}}: this fit was saved by an older version of gllvmTMB, which did not keep the row numbers of a {.fn multinomial} trait.",
        "i" = "The predictions are right.",
        ">" = "Refit the model to get {.field original_row}."
      ), class = "gllvmTMB_multinomial_original_row_unknown")
    }
  }

  ## Cell identifiers: reuse the user's column names where available.
  unit_lbl <- object$unit_col %||% "site"
  trait_lbl <- object$trait_col %||% "trait"
  cluster_lbl <- object$cluster_col %||% object$species_col
  cluster_is_placeholder <- !is.null(cluster_lbl) &&
    cluster_lbl %in% names(object$data) &&
    .gllvmTMB_is_placeholder_col(object$data[[cluster_lbl]])

  base <- data.frame(
    original_row = original_row,
    model_row = seq_len(n_model),
    stringsAsFactors = FALSE
  )
  if (!is.null(unit_lbl) && unit_lbl %in% names(object$data)) {
    base[[unit_lbl]] <- object$data[[unit_lbl]]
  }
  if (
    !is.null(cluster_lbl) && cluster_lbl %in% names(object$data) &&
      !identical(cluster_lbl, unit_lbl) && !cluster_is_placeholder
  ) {
    base[[cluster_lbl]] <- object$data[[cluster_lbl]]
  }
  if (!is.null(trait_lbl) && trait_lbl %in% names(object$data)) {
    base[[trait_lbl]] <- object$data[[trait_lbl]]
  }
  base$est <- est
  if (isTRUE(se)) {
    se_out <- .gllvmTMB_predict_missing_se(
      object, type = type, route = se_route, n_sim = n_sim, sim_seed = sim_seed,
      n_boot = n_boot, boot_seed = boot_seed, boot_dgp = boot_dgp
    )
    base$se_confidence <- se_out$se_confidence
    base$se_prediction <- se_out$se_prediction
    ## Additive columns, "sim"/"boot" routes only -- the campaign driver
    ## ignores extras, so this never disturbs the other routes' interface.
    if (se_route %in% c("sim", "boot")) {
      base$q_lo_conf     <- se_out$q_lo_conf
      base$q_hi_conf     <- se_out$q_hi_conf
      base$q_lo_pred     <- se_out$q_lo_pred
      base$q_hi_pred     <- se_out$q_hi_pred
      base$q_lo_conf90   <- se_out$q_lo_conf90
      base$q_hi_conf90   <- se_out$q_hi_conf90
      base$q_lo_pred90   <- se_out$q_lo_pred90
      base$q_hi_pred90   <- se_out$q_hi_pred90
    }
    if (se_route == "boot") {
      base$n_boot_ok <- se_out$n_boot_ok
    }
  }

  out <- base[masked, , drop = FALSE]

  ## ordinal_probit / ordinal_logit (fid 14 / 20) have no single-row
  ## response mean, so `predict(object, type = "response")` (via
  ## `.apply_linkinv_per_row()`) falls back to the latent probit/logit-scale
  ## `pnorm(eta)`/`plogis(eta)` -- not a category quantity once K > 2.
  ## Replace those rows' `est` with the expected category. predict() does
  ## the same for its own rows via `.gllvmTMB_ordinal_expected_category()`.
  if (identical(type, "response")) {
    fid_vec <- object$tmb_data$family_id_vec
    if (!is.null(fid_vec) && length(fid_vec) == n_model &&
        any(fid_vec %in% c(14L, 20L))) {
      out <- .predict_missing_ordinal_response(object, out, fid_vec, trait_lbl)
    }
  }

  rownames(out) <- NULL
  out
}

## Expected category for the ordinal_probit (fid 14) / ordinal_logit (fid 20)
## rows of a `predict(type = "response")` result, on any row set (training
## rows or `newdata`). `eta` is the link-scale predictor, `fid` the per-row
## family id and `trait` the per-row 1-based trait index; `out` is returned
## with its ordinal rows replaced and every other row untouched. With
## cutpoints c_1 = 0 < c_2 < ... < c_{K-1} and CDF F (pnorm or plogis),
##   E[k]        = K - sum_j F(c_j - eta)
##   dE[k]/deta  =     sum_j f(c_j - eta)      (`deriv = TRUE`)
## which is the same quantity as `.predict_missing_ordinal_response()`
## below. An ordinal row whose trait is unknown gets NA, never a probability.
.gllvmTMB_ordinal_expected_category <- function(object, out, eta, fid, trait,
                                                deriv = FALSE) {
  ord_idx <- which(fid %in% c(14L, 20L))
  if (!length(ord_idx)) {
    return(out)
  }
  n_cuts_pt <- as.integer(object$tmb_data$n_ordinal_cuts_per_trait)
  off_pt <- as.integer(object$tmb_data$ordinal_offset_per_trait)
  taus <- as.numeric(object$report$ordinal_cutpoints %||% numeric(0))
  for (i in ord_idx) {
    t <- as.integer(trait[i])
    if (is.na(t) || t < 1L || t > length(n_cuts_pt)) {
      out[i] <- NA_real_
      next
    }
    kt_minus_2 <- n_cuts_pt[t]
    tau_free <- if (kt_minus_2 > 0L) {
      taus[(off_pt[t] + 1L):(off_pt[t] + kt_minus_2)]
    } else {
      numeric(0)
    }
    cuts <- c(0, tau_free)
    out[i] <- if (isTRUE(deriv)) {
      dens_fun <- if (fid[i] == 20L) stats::dlogis else stats::dnorm
      sum(dens_fun(cuts - eta[i]))
    } else {
      cdf_fun <- if (fid[i] == 20L) stats::plogis else stats::pnorm
      length(cuts) + 1 - sum(cdf_fun(cuts - eta[i]))
    }
  }
  out
}

## For fid == 14 (ordinal_probit) / fid == 20 (ordinal_logit) rows in
## `predict_missing(type = "response")`'s output, replace the
## pnorm(eta)/plogis(eta) placeholder with the EXPECTED CATEGORY
## E[k] = sum_k k * P(category k | eta, cutpoints), following the Hadfield
## (2015) convention also used by extract_cutpoints(): tau_1 = 0 fixed for
## identifiability, tau_2 .. tau_{K-1} estimated. Built directly from
## `object$tmb_data`/`object$report` (the same fields `extract_cutpoints()`
## reads) rather than calling `extract_cutpoints()` itself, so a K = 2 trait
## (Hadfield eqn 10 / its logit analogue: K = 2 reduces exactly to
## binomial(), zero free cutpoints) is still handled -- `extract_cutpoints()`
## omits such traits from its per-cutpoint data frame entirely. The CDF
## (pnorm for fid 14, plogis for fid 20) is chosen per-row from its own
## family; non-ordinal rows in `out` are untouched.
.predict_missing_ordinal_response <- function(object, out, fid_vec, trait_lbl) {
  ord_idx <- which(fid_vec[out$model_row] %in% c(14L, 20L))
  if (length(ord_idx) == 0L || is.null(trait_lbl) || !trait_lbl %in% names(out)) {
    return(out)
  }
  n_cuts_pt <- as.integer(object$tmb_data$n_ordinal_cuts_per_trait)
  off_pt <- as.integer(object$tmb_data$ordinal_offset_per_trait)
  trait_lab <- levels(object$data[[trait_lbl]])
  taus <- as.numeric(object$report$ordinal_cutpoints %||% numeric(0))
  eta <- .aghq_conditional_training_eta(object)
  traits_out <- as.character(out[[trait_lbl]])
  for (i in ord_idx) {
    t <- match(traits_out[i], trait_lab)
    if (is.na(t) || t > length(n_cuts_pt)) {
      next
    }
    kt_minus_2 <- n_cuts_pt[t]
    tau_free <- if (kt_minus_2 > 0L) {
      base_off <- off_pt[t]
      taus[(base_off + 1L):(base_off + kt_minus_2)]
    } else {
      numeric(0)
    }
    bnds <- c(-Inf, 0, tau_free, Inf)
    e <- eta[out$model_row[i]]
    cdf_fun <- if (fid_vec[out$model_row[i]] == 20L) stats::plogis else stats::pnorm
    probs <- diff(cdf_fun(bnds - e))
    out$est[i] <- sum(seq_along(probs) * probs)
  }
  out
}
