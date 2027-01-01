## confint() method for fits returned by gllvmTMB().
##
## This file sorts after methods-gllvmTMB.R (z > m) so that this
## definition of confint.gllvmTMB_multi takes precedence at load time.
##
## Three-method API (Phase K):
##   method = "profile"   (NEW DEFAULT) -- profile-likelihood CI via
##                                          TMB::tmbprofile() + uniroot
##                                          (R/profile-ci.R)
##   method = "wald"                    -- Wald CI from sd_report
##   method = "bootstrap"               -- parametric bootstrap via
##                                          bootstrap_Sigma() for Sigma
##                                          matrices and the derived targets
##                                          that implement it. Fixed effects
##                                          and direct variance/dispersion
##                                          parameters refuse (#2073).
##
## Main parameter-class dispatch paths:
##   parm = "Sigma_unit" | "Sigma_unit_obs" |
##          "Sigma_cluster" | "Sigma_cluster2" | "sigma_phy" |
##          "Sigma_kernel"
##        (legacy aliases: "Sigma_B", "Sigma_W")
##                                                      -> bootstrap or profile
##   parm = "Lambda" | "Lambda:i,j"              -> loading_ci/loading_profile
##   parm = "icc" | "phylo_signal" |
##          "communality:*" | "rho:*" |
##          "proportion:*"                       -> derived-summary helpers
##   parm = character/integer/missing            -> Wald / profile on
##                                                   fixed effects + var
##                                                   components.
##                                                   method = "bootstrap"
##                                                   aborts (#2073).

## Why a profile limit is `NA`, one bullet per reason. `status` has one row per
## interval and columns `lower` and `upper` holding the `.profile_bounds()`
## status of each side; `missing_low` / `missing_high` mark the `NA` limits.
.confint_profile_na_reasons <- function(terms, status, missing_low, missing_high) {
  reason_of <- function(x) {
    x[is.na(x) | !x %in% c("asymptotic", "below_fit", "truncated")] <- "failed"
    x
  }
  reason <- c(reason_of(status$lower)[missing_low], reason_of(status$upper)[missing_high])
  term <- c(terms[missing_low], terms[missing_high])
  text <- c(
    asymptotic = "the profile likelihood is flat on that side. The data do not bound the parameter in that direction, so there is no limit to report.",
    below_fit = "the profile reached a lower objective than the fitted model, so the cutoff measured from the fit has no meaning. Usually the parameter is not identified separately from another one (the likelihood is flat along a ridge), or the fit stopped at a local optimum.",
    truncated = "the search stopped while the profile was still below the cutoff.",
    failed = "the profile could not be computed."
  )
  out <- character(0)
  for (r in intersect(names(text), reason)) {
    who <- unique(term[reason == r])
    ## Braces in a term name must not be read as cli markup later on.
    who <- gsub("}", "}}", gsub("{", "{{", who, fixed = TRUE), fixed = TRUE)
    out <- c(out, paste0(paste0("\"", who, "\"", collapse = ", "), ": ", text[[r]]))
  }
  stats::setNames(out, rep("i", length(out)))
}

.confint_warn_unbounded <- function(out, profile_status = NULL) {
  if (is.null(out) || (!is.matrix(out) && !is.data.frame(out))) {
    return(out)
  }
  mat <- as.matrix(out)
  if (ncol(mat) < 2L || nrow(mat) < 1L) {
    return(mat)
  }
  low <- mat[, 1L, drop = TRUE]
  high <- mat[, 2L, drop = TRUE]
  low[is.infinite(low) & low < 0] <- NA_real_
  high[is.infinite(high) & high > 0] <- NA_real_
  mat[, 1L] <- low
  mat[, 2L] <- high
  unbounded <- is.na(low) | is.na(high)
  if (any(unbounded, na.rm = TRUE)) {
    terms <- rownames(mat)
    bad <- if (length(terms) == nrow(mat)) {
      terms[unbounded]
    } else {
      seq_along(low)[unbounded]
    }
    ## A profile interval knows why each limit is missing: say it, and say
    ## what a Wald interval does and does not show (refs #1924).
    if (is.data.frame(profile_status) && nrow(profile_status) == nrow(mat)) {
      n_missing <- sum(is.na(low)) + sum(is.na(high))
      reasons <- .confint_profile_na_reasons(
        if (length(terms) == nrow(mat)) terms else as.character(seq_along(low)),
        profile_status, is.na(low), is.na(high)
      )
      cli::cli_warn(c(
        "{.fn confint} could not find {n_missing} profile limit{?s} for {cli::qty(length(bad))}term{?s} {.val {bad}}; {cli::qty(n_missing)}{?it is/they are} {.code NA}.",
        reasons,
        "!" = "{.code confint(fit, method = \"wald\")} gives limits from the curvature at the estimate only. They can stay finite on a flat or irregular likelihood, so a finite one does not show that the parameter is well determined. For ordinal fixed effects they are {.code NA} where the profile reached a lower objective than the fitted model.",
        ">" = "Inspect {.fn check_gllvmTMB}. If the model can be simplified, refit and profile again."
      ), class = "gllvmTMB_confint_unbounded")
      return(mat)
    }
    cli::cli_warn(c(
      "{.fn confint} returned unbounded or missing interval limits for {?term/ terms} {.val {bad}}.",
      "i" = "This often reflects an unidentified or boundary parameter, or a profile likelihood that did not bracket the cutoff within the search range.",
      ">" = "Do not treat these as calibrated Wald limits; inspect {.fn check_gllvmTMB} and {.fn tidy} before reporting inference."
    ), class = "gllvmTMB_confint_unbounded")
  }
  mat
}

.confint_finalize_matrix <- function(out, level, profile_status = NULL) {
  mat <- as.matrix(out)
  rownames(mat) <- rownames(out)
  colnames(mat) <- c(
    sprintf("%.1f %%", 100 * (1 - level) / 2),
    sprintf("%.1f %%", 100 * (1 + level) / 2)
  )
  .confint_warn_unbounded(mat, profile_status)
}

## Internal helper: accepted sigma-type parm tokens.
.sigma_parm_tokens <- function() {
  c(
    "Sigma_unit",
    "Sigma_unit_obs",
    "Sigma_cluster",
    "Sigma_cluster2",
    "Sigma_B",
    "Sigma_W",
    "sigma_phy",
    "Sigma_kernel"
  )
}

## Internal helper: return display and extraction metadata for a sigma-type
## parm token. `display` preserves the caller's token so legacy callers keep
## legacy row labels while new callers get canonical `Sigma_unit[...]` labels.
.sigma_parm_info <- function(parm) {
  switch(
    parm,
    Sigma_unit = list(
      display = "Sigma_unit",
      level = "unit",
      internal = "B",
      key = "Sigma_B",
      phy = FALSE,
      diag_param = "theta_diag_B",
      rr_flag = "rr_B",
      diag_flag = "diag_B"
    ),
    Sigma_unit_obs = list(
      display = "Sigma_unit_obs",
      level = "unit_obs",
      internal = "W",
      key = "Sigma_W",
      phy = FALSE,
      diag_param = "theta_diag_W",
      rr_flag = "rr_W",
      diag_flag = "diag_W"
    ),
    Sigma_cluster = list(
      display = "Sigma_cluster",
      level = "cluster",
      internal = "cluster",
      key = "Sigma_cluster",
      phy = FALSE,
      diag_param = "theta_diag_species",
      rr_flag = NULL,
      diag_flag = "diag_species"
    ),
    Sigma_cluster2 = list(
      display = "Sigma_cluster2",
      level = "cluster2",
      internal = "cluster2",
      key = "Sigma_cluster2",
      phy = FALSE,
      diag_param = "theta_diag_cluster2",
      rr_flag = NULL,
      diag_flag = "diag_cluster2"
    ),
    Sigma_B = list(
      display = "Sigma_B",
      level = "unit",
      internal = "B",
      key = "Sigma_B",
      phy = FALSE,
      diag_param = "theta_diag_B",
      rr_flag = "rr_B",
      diag_flag = "diag_B"
    ),
    Sigma_W = list(
      display = "Sigma_W",
      level = "unit_obs",
      internal = "W",
      key = "Sigma_W",
      phy = FALSE,
      diag_param = "theta_diag_W",
      rr_flag = "rr_W",
      diag_flag = "diag_W"
    ),
    sigma_phy = list(
      display = "sigma_phy",
      level = "phy",
      internal = "phy",
      key = "Sigma_phy",
      phy = TRUE
    ),
    NULL
  )
}

## Internal helper: whether a sigma tier has a reduced-rank component.
.sigma_info_rr_used <- function(object, info) {
  flag <- info$rr_flag
  if (is.null(flag)) {
    return(FALSE)
  }
  isTRUE(object$use[[flag]])
}

## Internal helper: whether a sigma tier has a direct diagonal component.
.sigma_info_diag_used <- function(object, info) {
  flag <- info$diag_flag
  if (is.null(flag)) {
    return(FALSE)
  }
  isTRUE(object$use[[flag]])
}

## User-facing label for the reduced-rank term on one Sigma tier. The engine
## fits dep() as a full-rank latent(), flagged per tier (`dep_B`, `dep_W`).
.sigma_rr_tier_label <- function(object, info) {
  dep_flag <- sub("^rr_", "dep_", info$rr_flag)
  if (isTRUE(object$use[[dep_flag]])) "dep" else "latent"
}

## Internal helper: log-SD parameter block for a diagonal sigma tier.
.sigma_info_diag_param <- function(info) {
  if (!is.null(info$diag_param)) {
    return(info$diag_param)
  }
  paste0("theta_diag_", info$internal)
}

## Internal helper: label off-diagonal entries that are fixed at zero by a
## diagonal-only Sigma tier. These are not profiled/Wald-estimated intervals.
.mark_structural_sigma_zeros <- function(out, idx) {
  off_rows <- which(idx[, 1L] != idx[, 2L])
  if (length(off_rows) > 0L) {
    out$estimate[off_rows] <- 0
    out$lower[off_rows] <- 0
    out$upper[off_rows] <- 0
    out$method[off_rows] <- "structural_zero"
  }
  out
}

## Internal helper: recognise sigma-type parm tokens.
.is_sigma_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    parm %in% .sigma_parm_tokens()
}

.is_kernel_derived_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    parm %in% c(
      "Sigma_shared_kernel", "Psi_kernel", "Psi_sd_kernel",
      "Gamma_kernel", "C_HP"
    )
}

## Internal helper (Stage 2 of profile-CI unified framework, 2026-05-27):
## recognise Lambda-entry parm tokens. Accepts:
##   * "Lambda"           -> all free Lambda entries
##   * "Lambda:i,j"       -> single entry
##   * "Lambda:i,j;k,l"   -> multiple entries (semicolon-separated)
##
## Always matches against `Lambda_<unit>` (the unit-level loading matrix).
## A future stage will extend to `unit_obs` via a "Lambda_unit_obs:..." or
## a separate `level` argument; out of scope here.
.is_lambda_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    (identical(parm, "Lambda") || grepl("^Lambda:", parm))
}

## Internal helper (Stage 2): parse a "Lambda:i,j;k,l" string into an
## integer (i, k) matrix suitable for `loading_profile(entries = ...)`.
## Returns `NULL` for the bare token "Lambda" (meaning "all free entries").
## Errors clearly on malformed tokens or out-of-range indices.
.parse_lambda_parm <- function(parm, n_traits, K) {
  if (identical(parm, "Lambda")) {
    return(NULL)
  }
  spec <- sub("^Lambda:", "", parm)
  pairs <- strsplit(spec, ";", fixed = TRUE)[[1L]]
  pairs <- trimws(pairs)
  pairs <- pairs[nzchar(pairs)]
  if (length(pairs) == 0L) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code Lambda} parm token.",
      i = "Expected {.code \"Lambda:i,j\"} or {.code \"Lambda:i,j;k,l\"}."
    ))
  }
  parts_list <- lapply(pairs, function(p) {
    parts <- strsplit(p, ",", fixed = TRUE)[[1L]]
    if (length(parts) != 2L) {
      cli::cli_abort(c(
        "Could not parse {.val {parm}} as a {.code Lambda} parm token.",
        i = "Expected {.code \"Lambda:i,j\"} or {.code \"Lambda:i,j;k,l\"}; each pair must have two integers separated by a comma."
      ))
    }
    i <- .confint_whole_index(parts[1L])
    k <- .confint_whole_index(parts[2L])
    if (anyNA(c(i, k))) {
      cli::cli_abort(c(
        "Could not parse {.val {parm}} as a {.code Lambda} parm token.",
        i = "Indices must be integers; got {.val {parts[1L]}}, {.val {parts[2L]}}."
      ))
    }
    c(i, k)
  })
  m <- do.call(rbind, parts_list)
  storage.mode(m) <- "integer"
  out_of_range <- m[, 1L] < 1L | m[, 1L] > n_traits | m[, 2L] < 1L | m[, 2L] > K
  if (any(out_of_range)) {
    bad <- which(out_of_range)
    cli::cli_abort(c(
      "{cli::qty(length(bad))} Lambda entr{?y/ies} {.val {paste0(m[bad, 1L], ',', m[bad, 2L])}} out of range.",
      i = "Valid indices: {.code i} in 1:{n_traits}, {.code k} in 1:{K}."
    ))
  }
  m
}

## Internal helper (Stage 2): identify Lambda entries that are pinned by
## a user-supplied constraint matrix or by the engine's strict upper
## triangular convention in the first K rows.
.lambda_pinned_matrix <- function(object, internal_level, n_traits, K) {
  M_user <- object$lambda_constraint[[internal_level]]
  is_pinned <- if (is.null(M_user)) {
    matrix(FALSE, n_traits, K)
  } else {
    !is.na(M_user)
  }
  for (i in seq_len(min(n_traits, K))) {
    for (j in seq_len(K)) {
      if (j > i) is_pinned[i, j] <- TRUE
    }
  }
  is_pinned
}

## Internal helper (Stage 2): build the data.frame return value for
## `confint(fit, parm = \"Lambda:...\")`. Wald paths route through
## `loading_ci()` (which already enforces the pdHess gate -> NA + flag);
## the profile path calls `loading_profile()` directly with the requested
## entries (cheaper than going through `loading_ci(method = 'profile')`,
## which always profiles every free entry) and inverts via
## `.invert_profile_loadings()`.
##
## Return shape: data.frame with columns
##   `parameter` (e.g. "Lambda[trait_1,LV1]"), `estimate`, `lower`,
##   `upper`, `method`, `loading_scale`, `pd_hessian`, `ci_status`. Pinned entries are
##   included when `parm = "Lambda"` so row order is stable. Raw pinned
##   intervals collapse to the point; a standardised pinned loading can retain
##   denominator uncertainty, while `ci_status = "pinned"` records provenance.
.confint_lambda <- function(
  object,
  parm,
  level,
  method,
  nsim = 500L,
  seed = NULL,
  ...
) {
  method <- match.arg(method, c("wald", "wald_asym", "profile", "bootstrap"))

  Lambda_mat <- object$report[["Lambda_B"]]
  if (is.null(Lambda_mat)) {
    cli::cli_abort(c(
      "Fit has no {.code Lambda_B} to summarise.",
      i = "Add a {.fn latent} term at {.code level = \"unit\"} and refit."
    ))
  }
  Lambda_mat <- as.matrix(Lambda_mat)
  n_traits <- nrow(Lambda_mat)
  K <- ncol(Lambda_mat)

  entries <- .parse_lambda_parm(parm, n_traits = n_traits, K = K)

  if (method %in% c("wald", "wald_asym")) {
    ## `loading_ci()` already implements the pdHess gate (NA + status
    ## columns) and raw pinned-entry collapse; we just filter rows
    ## down to the requested entries and rename to a `parameter`
    ## column for matrix consistency with the Sigma path.
    ci <- loading_ci(
      fit = object,
      level = "unit",
      method = method,
      conf_level = level,
      loading_scale = if (identical(method, "wald_asym")) {
        "standardized"
      } else {
        "raw"
      }
    )
    trait_lab <- as.character(ci$trait)
    axis_lab <- as.character(ci$axis)
    parameter <- sprintf(
      if (identical(ci$loading_scale[[1L]], "standardized")) {
        "rho[%s,%s]"
      } else {
        "Lambda[%s,%s]"
      },
      trait_lab,
      axis_lab
    )
    ## Promote pinned-entry status: `loading_ci()` reports `ci_status =
    ## "ok"` for pinned entries. Raw bounds collapse to the point; derived
    ## standardised rows can retain denominator uncertainty.
    ## To match the profile-path convention -- and to give callers a
    ## single way to identify pinned entries from the confint output --
    ## upgrade those rows to `"pinned"`. Keep "ok" for free entries on
    ## a PD fit and the non-PD flag untouched.
    ci$ci_status <- ifelse(
      ci$pinned & ci$ci_status == "ok",
      "pinned",
      ci$ci_status
    )
    ## Row layout in `loading_ci()`: column-major over Lambda[i, k]
    ## (trait repeated `times = d`, axis repeated `each = n_traits`).
    if (!is.null(entries)) {
      row_ids <- entries[, 1L] + (entries[, 2L] - 1L) * n_traits
      ci <- ci[row_ids, , drop = FALSE]
      parameter <- parameter[row_ids]
    }
    return(data.frame(
      parameter = parameter,
      estimate = ci$estimate,
      lower = ci$lower,
      upper = ci$upper,
      method = ci$method,
      loading_scale = ci$loading_scale,
      pd_hessian = ci$pd_hessian,
      ci_status = ci$ci_status,
      stringsAsFactors = FALSE,
      row.names = NULL
    ))
  }

  ## ---- Phase B-INF Lane 1 A4 (2026-05-28): bootstrap path -------------------
  if (method == "bootstrap") {
    ci <- .loading_ci_bootstrap(
      fit = object,
      level = "unit",
      entries = entries,
      conf_level = level,
      nsim = nsim,
      seed = seed
    )
    trait_lab <- as.character(ci$trait)
    axis_lab <- as.character(ci$axis)
    parameter <- sprintf("Lambda[%s,%s]", trait_lab, axis_lab)
    return(data.frame(
      parameter = parameter,
      estimate = ci$estimate,
      lower = ci$lower,
      upper = ci$upper,
      method = ci$method,
      loading_scale = "raw",
      pd_hessian = ci$pd_hessian,
      ci_status = ci$ci_status,
      stringsAsFactors = FALSE,
      row.names = NULL
    ))
  }

  ## method == "profile": build curve(s) directly for the requested
  ## free entries, then invert. `loading_profile()` skips pinned entries
  ## when `entries = NULL`, but explicit selected entries can include
  ## pins. Do not ask the profiler to refit those exact-known entries:
  ## they collapse to point rows below, matching the Wald paths.
  is_pinned <- .lambda_pinned_matrix(object, "B", n_traits, K)
  profile_entries <- entries
  if (!is.null(entries)) {
    entry_pos_all <- entries[, 1L] + (entries[, 2L] - 1L) * n_traits
    profile_entries <- entries[!as.vector(is_pinned)[entry_pos_all], ,
                               drop = FALSE]
  }
  bounds <- data.frame(
    i = integer(0),
    k = integer(0),
    estimate = numeric(0),
    lower = numeric(0),
    upper = numeric(0),
    ci_status = character(0)
  )
  if (is.null(profile_entries) || nrow(profile_entries) > 0L) {
    prof <- loading_profile(
      fit = object,
      level = "unit",
      entries = profile_entries,
      n_grid = 11L,
      grid_extent = 6,
      conf_level = level
    )
    bounds <- .invert_profile_loadings(prof)
  }
  ## Map profile bounds back to a per-entry data.frame matching the
  ## Wald-path layout (so callers can rely on a consistent shape).
  trait_names <- rownames(Lambda_mat)
  if (is.null(trait_names)) {
    trait_names <- rownames(object$lambda_constraint[["B"]])
  }
  if (
    is.null(trait_names) &&
      !is.null(object$trait_col) &&
      !is.null(object$data) &&
      !is.null(object$data[[object$trait_col]])
  ) {
    trait_names <- levels(object$data[[object$trait_col]])
  }
  if (is.null(trait_names)) {
    trait_names <- paste0("trait_", seq_len(n_traits))
  }
  axis_names <- colnames(Lambda_mat)
  if (is.null(axis_names)) {
    axis_names <- paste0("LV", seq_len(K))
  }
  pd_ok <- isTRUE(object$sd_report$pdHess)

  if (is.null(entries)) {
    ## Build the full grid of (i, k) entries; pinned ones (not present
    ## in `bounds`) collapse to point.
    is_pinned_vec <- as.vector(is_pinned)
    all_entries <- expand.grid(
      i = seq_len(n_traits),
      k = seq_len(K),
      KEEP.OUT.ATTRS = FALSE
    )
    parameter <- sprintf(
      "Lambda[%s,%s]",
      trait_names[all_entries$i],
      axis_names[all_entries$k]
    )
    estimate <- as.numeric(Lambda_mat)
    lower <- estimate
    upper <- estimate
    ci_status <- ifelse(is_pinned_vec, "pinned", "interval_unavailable")
    ## Overwrite with profile bounds where available
    key_all <- paste(all_entries$i, all_entries$k, sep = ":")
    key_b <- paste(bounds$i, bounds$k, sep = ":")
    hit <- match(key_b, key_all)
    lower[hit] <- bounds$lower
    upper[hit] <- bounds$upper
    ci_status[hit] <- bounds$ci_status
    return(data.frame(
      parameter = parameter,
      estimate = estimate,
      lower = lower,
      upper = upper,
      method = "profile",
      loading_scale = "raw",
      pd_hessian = pd_ok,
      ci_status = ci_status,
      stringsAsFactors = FALSE,
      row.names = NULL
    ))
  }

  ## Specific entries requested: bounds row order matches `entries`
  ## (loading_profile preserves the order of `entries`).
  entry_pos <- entries[, 1L] + (entries[, 2L] - 1L) * n_traits
  estimate <- as.numeric(Lambda_mat)[entry_pos]
  pinned <- as.vector(is_pinned)[entry_pos]
  lower <- rep(NA_real_, length(entry_pos))
  upper <- rep(NA_real_, length(entry_pos))
  ci_status <- ifelse(pinned, "pinned", "interval_unavailable")
  lower[pinned] <- estimate[pinned]
  upper[pinned] <- estimate[pinned]

  parameter <- sprintf(
    "Lambda[%s,%s]",
    trait_names[entries[, 1L]],
    axis_names[entries[, 2L]]
  )
  ## Align rows: bounds may have a different order if loading_profile
  ## reorders, but at present it preserves the row order of `entries`.
  ## Defensive remap by (i, k) key.
  key_req <- paste(entries[, 1L], entries[, 2L], sep = ":")
  key_b <- paste(bounds$i, bounds$k, sep = ":")
  idx <- match(key_req, key_b)
  matched <- !is.na(idx)
  estimate[matched] <- bounds$estimate[idx[matched]]
  lower[matched] <- bounds$lower[idx[matched]]
  upper[matched] <- bounds$upper[idx[matched]]
  ci_status[matched] <- bounds$ci_status[idx[matched]]
  data.frame(
    parameter = parameter,
    estimate = estimate,
    lower = lower,
    upper = upper,
    method = "profile",
    loading_scale = "raw",
    pd_hessian = pd_ok,
    ci_status = ci_status,
    stringsAsFactors = FALSE,
    row.names = NULL
  )
}

## ---- Derived-quantity parm tokens ---------------------------------------
## Routes `parm = "icc[:...]"`, `"phylo_signal[:...]"`,
## `"communality:tier[:trait]"`, and `"rho:tier:i,j[;k,l]"` through the
## supported derived-quantity helpers. Nonlinear penalty profiles and the
## diagonal-only ratio formerly labelled repeatability are withdrawn.
## Mirrors the Stage 2 Lambda template: strict regex anchors on the
## recognizers, parser helpers that return the args to forward, dispatcher
## helpers that build a numeric matrix with `<lo>%` / `<hi>%` colnames.

## Internal helper: parse a per-trait token of the form
##   "<prefix>"                      -> NULL (all traits)
##   "<prefix>:<name1>;<name2>"      -> integer trait indices (by name)
##   "<prefix>:[1,3]"                -> integer trait indices (by 1-based index)
## Returns a sorted integer vector or `NULL` (all traits). Errors with a
## clear message on out-of-range or unknown names.
.parse_pertrait_parm <- function(parm, prefix, trait_names) {
  if (identical(parm, prefix)) {
    return(NULL)
  }
  spec <- sub(paste0("^", prefix, ":"), "", parm)
  spec <- trimws(spec)
  if (!nzchar(spec)) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code {prefix}} parm token.",
      i = "Expected {.code \"{prefix}\"}, {.code \"{prefix}:<trait_name>\"}, {.code \"{prefix}:[k]\"}, or {.code \"{prefix}:[i,j]\"}."
    ))
  }
  ## Bracketed index form: "[1]" or "[1,3]"
  if (grepl("^\\[.*\\]$", spec)) {
    body <- sub("^\\[(.*)\\]$", "\\1", spec)
    parts <- strsplit(body, ",", fixed = TRUE)[[1L]]
    parts <- trimws(parts)
    parts <- parts[nzchar(parts)]
    if (length(parts) == 0L) {
      cli::cli_abort(c(
        "Could not parse {.val {parm}} as a {.code {prefix}} parm token.",
        i = "Bracketed index list is empty."
      ))
    }
    ix <- .confint_whole_index(parts)
    if (anyNA(ix)) {
      cli::cli_abort(c(
        "Could not parse {.val {parm}} as a {.code {prefix}} parm token.",
        i = "Bracketed indices must be integers; got {.val {parts}}."
      ))
    }
    out_of_range <- ix < 1L | ix > length(trait_names)
    if (any(out_of_range)) {
      bad <- ix[out_of_range]
      cli::cli_abort(c(
        "{cli::qty(length(bad))} trait ind{?ex/ices} {.val {bad}} out of range.",
        i = "Valid indices: 1:{length(trait_names)}."
      ))
    }
    return(sort(unique(ix)))
  }
  ## Name list: "<n1>" or "<n1>;<n2>"
  parts <- strsplit(spec, ";", fixed = TRUE)[[1L]]
  parts <- trimws(parts)
  parts <- parts[nzchar(parts)]
  if (length(parts) == 0L) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code {prefix}} parm token.",
      i = "Empty trait list."
    ))
  }
  ix <- match(parts, trait_names)
  if (anyNA(ix)) {
    bad <- parts[is.na(ix)]
    cli::cli_abort(c(
      "{cli::qty(length(bad))} trait name{?s} {.val {bad}} not found.",
      i = "Available trait names: {.val {trait_names}}."
    ))
  }
  sort(unique(ix))
}

## Internal helper: recognise `icc` parm tokens.
.is_icc_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    (identical(parm, "icc") || grepl("^icc:", parm))
}

## Internal helper: recognise `phylo_signal` parm tokens.
.is_phylo_signal_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    (identical(parm, "phylo_signal") || grepl("^phylo_signal:", parm))
}

## Internal helper: recognise `communality:tier[:trait]` parm tokens.
## Strict: must start with "communality:" followed by at least a tier
## token; bare "communality" without a tier is rejected (tier is
## mandatory because there is no sensible default).
.is_communality_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    grepl("^communality:", parm)
}

## Internal helper: parse a communality token "communality:<tier>" or
## "communality:<tier>:<trait>". Returns list(tier = <tier>, trait_idx
## = <int-vec-or-NULL>).
.parse_communality_parm <- function(parm, trait_names) {
  spec <- sub("^communality:", "", parm)
  ## Split on the FIRST ":" only — the trait portion may itself
  ## contain commas (bracketed indices) but not colons.
  ix_colon <- regexpr(":", spec, fixed = TRUE)
  if (ix_colon == -1L) {
    tier <- spec
    trait_part <- NULL
  } else {
    tier <- substr(spec, 1L, ix_colon - 1L)
    trait_part <- substr(spec, ix_colon + 1L, nchar(spec))
  }
  tier <- trimws(tier)
  if (!nzchar(tier)) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code communality} parm token.",
      i = "Expected {.code \"communality:<tier>\"} or {.code \"communality:<tier>:<trait>\"}; tier is mandatory."
    ))
  }
  if (!tier %in% c("unit", "unit_obs", "phy", "B", "W")) {
    cli::cli_abort(c(
      "Invalid tier {.val {tier}} in {.val {parm}}.",
      i = "Communality tiers: {.val unit}, {.val unit_obs}, or {.val phy} (legacy aliases {.val B} / {.val W} also accepted)."
    ))
  }
  trait_idx <- NULL
  if (!is.null(trait_part) && nzchar(trimws(trait_part))) {
    ## Build a synthetic per-trait token and reuse `.parse_pertrait_parm`
    ## so the index / name grammar is identical to icc / phylo_signal.
    fake_parm <- paste0("communality:", trait_part)
    trait_idx <- .parse_pertrait_parm(fake_parm, "communality", trait_names)
  }
  list(tier = tier, trait_idx = trait_idx)
}

## Internal helper: recognise `rho:tier:i,j[;k,l]` parm tokens.
.is_rho_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    grepl("^rho:", parm)
}

## Internal helper: parse "rho:<tier>:i,j[;k,l]" into list(tier, pairs)
## where pairs is an integer matrix with columns (i, j) and i < j.
## `unit_slope` addresses the augmented ordinary coefficient vector, whose
## valid numeric range is 1:(2 * n_traits).
.parse_rho_parm <- function(parm, trait_names) {
  spec <- sub("^rho:", "", parm)
  ix_colon <- regexpr(":", spec, fixed = TRUE)
  if (ix_colon == -1L) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code rho} parm token.",
      i = "Expected {.code \"rho:<tier>:i,j\"} or {.code \"rho:<tier>:i,j;k,l\"}; tier and pair are mandatory."
    ))
  }
  tier <- trimws(substr(spec, 1L, ix_colon - 1L))
  pair_spec <- substr(spec, ix_colon + 1L, nchar(spec))
  if (!nzchar(tier)) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code rho} parm token.",
      i = "Tier is mandatory."
    ))
  }
  if (
    !tier %in%
      c(
        "unit",
        "unit_slope",
        "unit_obs",
        "cluster",
        "cluster2",
        "phy",
        "spatial",
        "B",
        "W",
        "spde"
      )
  ) {
    cli::cli_abort(c(
      "Invalid tier {.val {tier}} in {.val {parm}}.",
      i = "Correlation tiers: {.val unit}, {.val unit_slope}, {.val unit_obs}, {.val cluster}, {.val cluster2}, {.val phy}, or {.val spatial} (legacy aliases {.val B} / {.val W} / {.val spde} also accepted)."
    ))
  }
  pairs <- strsplit(pair_spec, ";", fixed = TRUE)[[1L]]
  pairs <- trimws(pairs)
  pairs <- pairs[nzchar(pairs)]
  if (length(pairs) == 0L) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code rho} parm token.",
      i = "Expected at least one pair {.code i,j}."
    ))
  }
  T <- if (identical(tier, "unit_slope")) {
    2L * length(trait_names)
  } else {
    length(trait_names)
  }
  parts_list <- lapply(pairs, function(p) {
    bits <- strsplit(p, ",", fixed = TRUE)[[1L]]
    bits <- trimws(bits)
    if (length(bits) != 2L) {
      cli::cli_abort(c(
        "Could not parse {.val {parm}} as a {.code rho} parm token.",
        i = "Each pair must have two integers separated by a comma; got {.val {p}}."
      ))
    }
    i <- .confint_whole_index(bits[1L])
    j <- .confint_whole_index(bits[2L])
    if (anyNA(c(i, j))) {
      cli::cli_abort(c(
        "Could not parse {.val {parm}} as a {.code rho} parm token.",
        i = "Pair indices must be integers; got {.val {bits[1L]}}, {.val {bits[2L]}}."
      ))
    }
    if (i < 1L || j < 1L || i > T || j > T) {
      cli::cli_abort(c(
        "Pair {.val {paste0(i, ',', j)}} out of range.",
        i = "Valid indices: 1:{T}."
      ))
    }
    if (i == j) {
      cli::cli_abort(c(
        "Pair {.val {paste0(i, ',', j)}} must have distinct traits.",
        i = "Cross-trait correlations require {.code i != j}."
      ))
    }
    if (i > j) {
      ## Canonicalise to i < j for stable pair labels.
      c(j, i)
    } else {
      c(i, j)
    }
  })
  m <- do.call(rbind, parts_list)
  storage.mode(m) <- "integer"
  list(tier = tier, pairs = m)
}

## Internal helper: turn a confint-style level into the two column
## names `<lo>%` and `<hi>%` (matches the matrix shape used elsewhere).
## Shared gate for every `confint()` route that builds an interval from
## `sd_report`. A Wald interval is estimate +/- z * SE, so with no `sd_report`
## every bound is NA -- and returning that matrix is worse than failing: an
## all-NA interval is not a degraded answer, it is a NON-answer that looks like
## one and flows onward into tables and plots with nothing marking it (D-33).
##
## Profile routes do not read `sd_report`, so they are deliberately NOT gated;
## the error below advertises that alternative, and it was verified to work on
## an `se = FALSE` fit rather than merely offered.
##
## Scope, stated honestly: this closes the NULL-`sd_report` case. It does NOT
## cover a `sd_report` that exists but yields non-finite SEs (a non-positive
## -definite Hessian), which still surfaces as bare `NaN`. That is a separate
## defect, recorded rather than silently folded in.
.confint_require_sdreport <- function(object, method, caller = "confint",
                                      route = "profile",
                                      call = rlang::call2(caller)) {
  ## `call` heads the error: name the function the user knows, not this
  ## internal helper (#1580).
  if (identical(method, "profile")) {
    return(invisible(NULL))
  }
  ## `route` is the Hessian-free method the error offers. It must be one the
  ## CALLER accepts: extract_repeatability() has withdrawn "profile", so it
  ## passes "bootstrap". `vcov()` has no method argument (#1580), so it
  ## passes NULL and the hint is omitted. Pasted into the template (not
  ## interpolated as a value) so the {.code} markup is rendered.
  offer_route <- !is.null(route) && nzchar(route)
  route_md <- if (offer_route) {
    paste0("{.code method = \"", route, "\"}")
  } else {
    NULL
  }

  ## Second way to have no usable standard errors: sd_report EXISTS but its
  ## fixed-effect covariance is entirely non-finite -- the signature of a
  ## Hessian that is not positive-definite. The missing-sd_report gate below
  ## never fires for it, so without this the interval comes back all-NaN,
  ## silently. That is the same defect one level down, and fixing `summary()`
  ## without fixing this is exactly the half-fix that had to be corrected once
  ## already in this file.
  if (!is.null(object$sd_report)) {
    cv <- tryCatch(object$sd_report$cov.fixed, error = function(e) NULL)
    if (!is.null(cv) && length(cv) > 0L && !any(is.finite(diag(as.matrix(cv))))) {
      next_step <- if (offer_route) {
        paste0("Diagnose it with {.run gllvmTMB_diagnose(fit)}, or use ",
               route_md, ", which does not use the Hessian.")
      } else {
        "Diagnose it with {.run gllvmTMB_diagnose(fit)}."
      }
      cli::cli_abort(c(
        "{.fn {caller}} cannot proceed: the standard errors are all non-finite.",
        "x" = "This usually means the Hessian is not positive-definite.",
        "i" = "This is a property of the fit -- {.fn standard_errors} will not
               help, because the numbers were already computed.",
        ">" = next_step
      ), class = "gllvmTMB_confint_nonfinite_se", call = call)
    }
    return(invisible(NULL))
  }
  ## Plain prose, not cli markup: this string is interpolated as a VALUE, and
  ## cli does not evaluate inline markup inside interpolated values -- the
  ## braces would print literally.
  reason <- object$sdreport_error %||%
    "no standard errors were computed for this fit"
  no_se_msg <- c(
    "{.fn {caller}} needs standard errors, and this fit has none.",
    "x" = "This fit has no {.field sd_report}: {reason}",
    ">" = if (.gllvmTMB_standard_errors_refused(object)) {
      paste0("Standard errors cannot be computed for this fit.",
             .gllvmTMB_no_standard_errors_advice(object))
    } else {
      "Compute them without refitting: {.code fit <- standard_errors(fit)}"
    }
  )
  if (offer_route) {
    no_se_msg <- c(
      no_se_msg,
      "i" = paste0("Or use ", route_md, ", which does not need them.")
    )
  }
  cli::cli_abort(no_se_msg, class = "gllvmTMB_confint_no_sdreport",
                 call = call)
}

## #1379: a finite covariance from a Hessian that is not positive-definite is
## not a trustworthy curvature estimate. `.confint_require_sdreport()` catches
## the all-non-finite case as an error; this is the warning for the finite
## case, shared by the Wald readers other than extract_repeatability() (which
## keeps its own classed warning). The interval is still returned.
.wald_warn_nonpd_hessian <- function(object, what) {
  if (isFALSE(object$sd_report$pdHess)) {
    cli::cli_warn(
      c(
        "The Hessian is not positive-definite ({.code pdHess = FALSE}); the Wald {what} intervals are not reliable.",
        "i" = "Diagnose with {.run gllvmTMB_diagnose(fit)}, or use a bootstrap interval ({.code method = \"bootstrap\"})."
      ),
      class = "gllvmTMB_wald_nonpd_hessian"
    )
  }
  invisible(NULL)
}

## #2013: the fixed-effect Wald readers (summary(), vcov(), confint()) withhold
## the numbers, as tidy() does, instead of returning them with a warning.
## Wald intervals for other direct parameters do the same (#1944).
.fixef_warn_nonpd_hessian <- function(what = "fixed-effect") {
  cli::cli_warn(
    c(
      "The Hessian is not positive-definite ({.code pdHess = FALSE}); {what} Wald standard errors, covariances and intervals are returned as {.code NA}.",
      "i" = "Diagnose with {.run gllvmTMB_diagnose(fit)}, or use {.code confint(fit, method = \"profile\")}, which does not use the Hessian."
    ),
    class = "gllvmTMB_wald_nonpd_hessian"
  )
  invisible(NULL)
}

## #1944: profile limits do not use the Hessian, so they are kept, but a fit
## without a positive-definite Hessian should be checked first.
.profile_warn_nonpd_hessian <- function(object) {
  if (isFALSE(object$sd_report$pdHess)) {
    cli::cli_warn(
      c(
        "The Hessian is not positive-definite ({.code pdHess = FALSE}). Profile limits do not use the Hessian and are returned, but the fit itself may be unreliable.",
        "i" = "Check the fit with {.run gllvmTMB_diagnose(fit)}."
      ),
      class = "gllvmTMB_profile_nonpd_hessian"
    )
  }
  invisible(NULL)
}

.confint_colnames <- function(level) {
  c(
    sprintf("%.1f %%", 100 * (1 - level) / 2),
    sprintf("%.1f %%", 100 * (1 + level) / 2)
  )
}

.confint_resolve_parm <- function(parm, terms) {
  terms <- as.character(terms)
  shown <- terms[seq_len(min(length(terms), 8L))]
  suffix <- if (length(terms) > 8L) " ..." else ""

  if (is.numeric(parm)) {
    parm_int <- suppressWarnings(as.integer(parm))
    bad <- is.na(parm) |
      !is.finite(parm) |
      parm != parm_int |
      parm_int < 1L |
      parm_int > length(terms)
    if (any(bad)) {
      cli::cli_abort(c(
        "Unknown {.arg parm} index{?es}: {.val {parm[bad]}}.",
        "i" = "Available index range is 1 to {length(terms)}.",
        ">" = "Available terms: {.val {shown}}{suffix}"
      ))
    }
    return(parm_int)
  }

  if (is.character(parm)) {
    idx <- match(parm, terms)
    if (anyNA(idx)) {
      unknown <- unique(parm[is.na(idx)])
      cli::cli_abort(c(
        "Unknown {.arg parm} value{?s}: {.val {unknown}}.",
        "i" = "Available terms: {.val {shown}}{suffix}"
      ))
    }
    return(idx)
  }

  cli::cli_abort("{.arg parm} must be a character or integer vector.")
}

## Internal helper: dispatch `confint(fit, parm = "icc[:...]")`.
## Routes to extract_repeatability() for Wald / bootstrap. The former profile
## token estimated only a diagonal-companion ratio rather than canonical
## full-Sigma repeatability, so it is withdrawn.
.confint_icc <- function(object, parm, level, method, nsim, seed, ...) {
  trait_names <- levels(object$data[[object$trait_col]])
  trait_idx <- .parse_pertrait_parm(parm, "icc", trait_names)
  if (is.null(trait_idx)) {
    trait_idx <- seq_along(trait_names)
  }

  if (method == "profile") {
    cli::cli_abort(c(
      "A profile interval for canonical full-covariance repeatability is not currently available.",
      "i" = "The former profile token estimated only a diagonal-companion ratio and omitted shared latent variance.",
      ">" = "Request {.code method = \"wald\"} or {.code method = \"bootstrap\"}, and report the method's limitations."
    ), class = "gllvmTMB_repeatability_profile_withdrawn")
  } else if (method %in% c("wald", "bootstrap")) {
    tbl <- suppressMessages(extract_repeatability(
      fit = object,
      level = level,
      method = method,
      nsim = nsim,
      seed = seed
    ))
    ## extract_repeatability() always returns all traits; filter.
    tbl <- tbl[trait_idx, , drop = FALSE]
  } else {
    cli::cli_abort(c(
      "Method {.val {method}} not supported for {.code icc}.",
      i = "Available: {.val wald}, {.val bootstrap}."
    ))
  }
  out <- cbind(as.numeric(tbl$lower), as.numeric(tbl$upper))
  rownames(out) <- paste0("icc:", as.character(tbl$trait))
  colnames(out) <- .confint_colnames(level)
  out
}

## Internal helper: dispatch `confint(fit, parm = "phylo_signal[:...]")`.
## Routes to profile_ci_phylo_signal() for method = "profile" and to the
## companion phylogenetic-signal Wald/bootstrap helpers for method =
## "wald" / "bootstrap".
.confint_phylo_signal <- function(
  object,
  parm,
  level,
  method,
  nsim = 500L,
  seed = NULL,
  ...
) {
  trait_names <- levels(object$data[[object$trait_col]])
  trait_idx <- .parse_pertrait_parm(parm, "phylo_signal", trait_names)
  if (is.null(trait_idx)) {
    trait_idx <- seq_along(trait_names)
  }
  ## Phase B-INF Lane 1 A3 (2026-05-28): wald + bootstrap routes added.
  tbl <- switch(
    method,
    profile = profile_ci_phylo_signal(
      fit = object,
      trait_idx = trait_idx,
      level = level
    ),
    wald = .phylo_signal_wald_ci(
      fit = object,
      trait_idx = trait_idx,
      level = level
    ),
    bootstrap = .phylo_signal_bootstrap_ci(
      fit = object,
      trait_idx = trait_idx,
      level = level,
      nsim = nsim,
      seed = seed
    ),
    cli::cli_abort(c(
      "Method {.val {method}} not implemented for {.code phylo_signal}.",
      i = "Available: {.val profile}, {.val wald}, {.val bootstrap}."
    ))
  )
  out <- cbind(as.numeric(tbl$lower), as.numeric(tbl$upper))
  rownames(out) <- paste0("phylo_signal:", as.character(tbl$trait))
  colnames(out) <- .confint_colnames(level)
  out
}

## Internal helper: dispatch `confint(fit, parm = "communality:tier[:trait]")`.
## Routes to scalar Wald/bootstrap helpers. Explicit profile requests abort.
.confint_communality <- function(
  object,
  parm,
  level,
  method,
  nsim = 500L,
  seed = NULL,
  ...
) {
  trait_names <- levels(object$data[[object$trait_col]])
  parsed <- .parse_communality_parm(parm, trait_names)
  tier <- parsed$tier
  trait_idx <- parsed$trait_idx
  if (is.null(trait_idx)) {
    trait_idx <- seq_along(trait_names)
  }
  ## Phase B-INF Lane 1 A1 (2026-05-28): wald + bootstrap routes added.
  ## A1's `.communality_wald_ci()` / `.communality_bootstrap_ci()` are
  ## scalar-trait functions (one trait per call); we loop here so the
  ## dispatcher exposes the same vector trait_idx semantics as the
  ## profile path.
  tbl <- switch(
    method,
    profile = cli::cli_abort(c(
      "Nonlinear profile intervals for communality are not currently available.",
      "i" = "The penalty-based constrained-refit prototype has been withdrawn pending an exact constraint solver and diagnostic contract.",
      ">" = "Request {.code method = \"wald\"} or {.code method = \"bootstrap\"}, and report the method's limitations."
    ), class = "gllvmTMB_nonlinear_profile_withdrawn"),
    wald = do.call(
      rbind,
      lapply(trait_idx, function(t) {
        v <- .communality_wald_ci(
          fit = object,
          tier = tier,
          trait_idx = t,
          level = level
        )
        ## A1 returns a named numeric vector; wrap in a 1-row data frame
        ## matching the profile path's column layout so downstream
        ## indexing (`tbl$lower`, `tbl$upper`, `tbl$trait`) just works.
        data.frame(
          trait = trait_names[t],
          c2 = unname(v["estimate"]),
          lower = unname(v["lower"]),
          upper = unname(v["upper"]),
          method = "wald",
          stringsAsFactors = FALSE
        )
      })
    ),
    bootstrap = do.call(
      rbind,
      lapply(trait_idx, function(t) {
        v <- .communality_bootstrap_ci(
          fit = object,
          tier = tier,
          trait_idx = t,
          level = level,
          nsim = nsim,
          seed = seed
        )
        data.frame(
          trait = trait_names[t],
          c2 = unname(v["estimate"]),
          lower = unname(v["lower"]),
          upper = unname(v["upper"]),
          method = "bootstrap",
          stringsAsFactors = FALSE
        )
      })
    ),
    cli::cli_abort(c(
      "Method {.val {method}} not implemented for {.code communality}.",
      i = "Available: {.val wald}, {.val bootstrap}."
    ))
  )
  ## Preserve the user-supplied tier in the row labels (the underlying
  ## table reports the internal slot, e.g. "B"; we report what the user
  ## typed, e.g. "unit").
  out <- cbind(as.numeric(tbl$lower), as.numeric(tbl$upper))
  rownames(out) <- paste0(
    "communality:",
    tier,
    ":",
    as.character(tbl$trait)
  )
  colnames(out) <- .confint_colnames(level)
  out
}

## Internal helper: dispatch `confint(fit, parm = "rho:tier:i,j[;k,l]")`.
## Routes to extract_correlations() for Fisher-z / Wald / bootstrap. Explicit
## profile requests abort. `link_residual` reaches here through confint()'s
## `...` and is always passed explicitly, so confint() never triggers the
## extractor's default-change warning (#1588).
.confint_rho <- function(
  object,
  parm,
  level,
  method,
  nsim,
  seed,
  link_residual = c("auto", "none"),
  ...
) {
  link_residual <- rlang::arg_match(link_residual)
  trait_names <- levels(object$data[[object$trait_col]])
  parsed <- .parse_rho_parm(parm, trait_names)
  tier <- parsed$tier
  pairs <- parsed$pairs

  if (identical(tier, "unit_slope")) {
    cli::cli_abort(c(
      "Correlation intervals for {.code rho:unit_slope} are not currently available.",
      "i" = "The former penalty-profile canary has been withdrawn; Wald, Fisher-z, and bootstrap routes also lack supporting evidence."
    ), class = "gllvmTMB_nonlinear_profile_withdrawn")
  }
  if (tier %in% c("cluster", "cluster2")) {
    .profile_abort_point_only_rho(tier, parm = parm)
  }

  n_pairs <- nrow(pairs)
  lo <- numeric(n_pairs)
  hi <- numeric(n_pairs)
  rn <- character(n_pairs)

  if (method == "profile") {
    cli::cli_abort(c(
      "Nonlinear profile intervals for correlations are not currently available.",
      "i" = "The penalty-based constrained-refit prototype has been withdrawn pending an exact constraint solver and diagnostic contract.",
      ">" = "Request {.code method = \"fisher-z\"} or {.code method = \"bootstrap\"}, and report the method's limitations."
    ), class = "gllvmTMB_nonlinear_profile_withdrawn")
  } else if (method %in% c("fisher-z", "wald", "bootstrap")) {
    ## extract_correlations() returns all pairs at the tier; loop per
    ## requested pair and match the row.
    for (m in seq_len(n_pairs)) {
      i <- pairs[m, 1L]
      j <- pairs[m, 2L]
      df <- suppressMessages(extract_correlations(
        fit = object,
        tier = tier,
        pair = c(i, j),
        level = level,
        method = method,
        nsim = nsim,
        seed = seed,
        link_residual = link_residual
      ))
      if (nrow(df) != 1L) {
        cli::cli_abort(c(
          "Unexpected return from {.fn extract_correlations} for pair {.val {paste0(i, ',', j)}}.",
          i = "Expected one row, got {nrow(df)}."
        ))
      }
      lo[m] <- as.numeric(df$lower[1L])
      hi[m] <- as.numeric(df$upper[1L])
      rn[m] <- sprintf("rho:%s:%d,%d", tier, i, j)
    }
  } else {
    cli::cli_abort(c(
      "Method {.val {method}} not supported for {.code rho}.",
      i = "Available: {.val fisher-z}, {.val wald}, {.val bootstrap}."
    ))
  }
  out <- cbind(lo, hi)
  rownames(out) <- rn
  colnames(out) <- .confint_colnames(level)
  out
}

## ---- Proportion parm tokens ----------------------------------------------
## Parses `parm = "proportion[:component[:trait]]"` and variants. Grammar:
##   * "proportion"                                -> all components, all traits
##   * "proportion:<component>"                    -> one component, all traits
##   * "proportion:<component>:<trait>"            -> one (component, trait)
##   * "proportion:<component>:<t1>;<t2>"          -> one component, multiple traits
##   * "proportion:<component>:[1,3]"              -> one component, bracketed indices
##   * "proportion:<c1>;<c2>"                      -> multiple components, all traits

## Known component vocabulary (matches extract_proportions() outputs).
.proportion_components <- function() {
  c(
    "shared_unit",
    "unique_unit",
    "shared_unit_obs",
    "unique_unit_obs",
    "unique_cluster",
    "unique_cluster2",
    "shared_phy",
    "unique_phy",
    "shared_spatial",
    "unique_spatial",
    "shared_temporal",
    "unique_temporal",
    "residual",
    "link_residual"
  )
}

## Recognise `proportion` parm tokens.
.is_proportion_parm <- function(parm) {
  !missing(parm) &&
    is.character(parm) &&
    length(parm) == 1L &&
    (identical(parm, "proportion") || grepl("^proportion:", parm))
}

## Parse a `proportion:<comp[s]>[:<trait[s]>]` token.
## Returns list(components = <chr-or-NULL>, trait_idx = <int-vec-or-NULL>).
## - `components = NULL` means "all components present in the fit".
## - `trait_idx  = NULL` means "all traits".
.parse_proportion_parm <- function(parm, trait_names) {
  if (identical(parm, "proportion")) {
    return(list(components = NULL, trait_idx = NULL))
  }
  spec <- sub("^proportion:", "", parm)
  ## Split on the FIRST ":" only -- the trait portion may contain
  ## commas (bracketed indices) and semicolons (multi-trait lists)
  ## but never a colon.
  ix_colon <- regexpr(":", spec, fixed = TRUE)
  if (ix_colon == -1L) {
    comp_part <- spec
    trait_part <- NULL
  } else {
    comp_part <- substr(spec, 1L, ix_colon - 1L)
    trait_part <- substr(spec, ix_colon + 1L, nchar(spec))
  }
  comp_part <- trimws(comp_part)
  if (!nzchar(comp_part)) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code proportion} parm token.",
      i = "Expected {.code \"proportion\"}, {.code \"proportion:<component>\"}, or {.code \"proportion:<component>:<trait>\"}."
    ))
  }
  comps <- strsplit(comp_part, ";", fixed = TRUE)[[1L]]
  comps <- trimws(comps)
  comps <- comps[nzchar(comps)]
  if (length(comps) == 0L) {
    cli::cli_abort(c(
      "Could not parse {.val {parm}} as a {.code proportion} parm token.",
      i = "Empty component list."
    ))
  }
  known <- .proportion_components()
  bad <- setdiff(comps, known)
  if (length(bad) > 0L) {
    cli::cli_abort(c(
      "{cli::qty(length(bad))} unknown proportion component{?s}: {.val {bad}}.",
      i = "Available components: {.val {known}}."
    ))
  }

  trait_idx <- NULL
  if (!is.null(trait_part) && nzchar(trimws(trait_part))) {
    ## Reuse `.parse_pertrait_parm` for the trait portion: build a
    ## synthetic token "proportion:<trait_part>" so the index / name
    ## grammar is identical to icc / phylo_signal / communality.
    fake_parm <- paste0("proportion:", trait_part)
    trait_idx <- .parse_pertrait_parm(fake_parm, "proportion", trait_names)
  }
  list(components = comps, trait_idx = trait_idx)
}

## Dispatch `confint(fit, parm = "proportion[:...]")`.
## Routes to scalar Wald/bootstrap helpers. Explicit profile requests abort.
.confint_proportion <- function(
  object,
  parm,
  level,
  method,
  nsim = 500L,
  seed = NULL,
  ...
) {
  trait_names <- levels(object$data[[object$trait_col]])
  parsed <- .parse_proportion_parm(parm, trait_names)
  ## Phase B-INF Lane 1 A2 (2026-05-28): wald + bootstrap routes added.
  tbl <- switch(
    method,
    profile = cli::cli_abort(c(
      "Nonlinear profile intervals for variance proportions are not currently available.",
      "i" = "The penalty-based constrained-refit prototype has been withdrawn pending an exact constraint solver and diagnostic contract.",
      ">" = "Request {.code method = \"wald\"} or {.code method = \"bootstrap\"}, and report the method's limitations."
    ), class = "gllvmTMB_nonlinear_profile_withdrawn"),
    wald = .proportions_wald_ci(
      fit = object,
      components = parsed$components,
      trait_idx = parsed$trait_idx,
      level = level
    ),
    bootstrap = .proportions_bootstrap_ci(
      fit = object,
      components = parsed$components,
      trait_idx = parsed$trait_idx,
      level = level,
      nsim = nsim,
      seed = seed
    ),
    cli::cli_abort(c(
      "Method {.val {method}} not implemented for {.code proportion}.",
      i = "Available: {.val wald}, {.val bootstrap}.",
      ">" = "For point estimates of the proportion decomposition see {.fn extract_proportions}."
    ))
  )
  out <- cbind(as.numeric(tbl$lower), as.numeric(tbl$upper))
  rownames(out) <- paste0(
    "proportion:",
    as.character(tbl$component),
    ":",
    as.character(tbl$trait)
  )
  colnames(out) <- .confint_colnames(level)
  out
}

## Internal helper (P1a 2026-05-15): recognise parm tokens that match
## the `profile_targets()` inventory (e.g. "sigma_eps", "sd_B[1]",
## "phi_nbinom2[2]", "Lambda_B_packed[3]"). These are variance,
## dispersion, scaling, loading-packed, or threshold-class targets;
## b_fix elements are routed here too when `parm` is made only of
## `b_fix[k]` labels. Returns TRUE when parm is character, length >= 1, and
## every entry matches a profile-target label in
## profile_targets(object).
.is_profile_target_parm <- function(object, parm) {
  if (missing(parm) || !is.character(parm) || length(parm) == 0L) {
    return(FALSE)
  }
  if (any(parm %in% .sigma_parm_tokens())) {
    return(FALSE)
  }
  tgt <- tryCatch(
    .profile_targets_build(object, include_unlisted = TRUE),
    error = function(e) NULL
  )
  if (is.null(tgt)) {
    return(FALSE)
  }
  all(parm %in% tgt$parm)
}

## Internal helper (P1a 2026-05-15): build a matrix CI for direct
## profile targets via tmbprofile_wrapper(). Mirrors the Sigma-path
## matrix shape (lower / upper, with the requested parm rownames).
.confint_profile_targets <- function(object, parm, level, ...) {
  targets <- .profile_targets_build(object, include_unlisted = TRUE)
  chosen <- targets[targets$parm %in% as.character(parm), , drop = FALSE]
  ## Derived rows are no longer part of profile_targets(), but keep a defensive
  ## error for older serialized inventories.
  derived_rows <- chosen[chosen$target_type == "derived", , drop = FALSE]
  if (nrow(derived_rows) > 0L) {
    derived_pointers <- derived_rows$parm
    cli::cli_abort(c(
      "Profile CIs for {length(derived_pointers)} derived target{?s} ({.val {derived_pointers}}) are not produced by {.fn confint}.",
      "i" = "Nonlinear derived-target profile routes are withheld from the public release."
    ))
  }
  not_ready <- chosen[!chosen$profile_ready, , drop = FALSE]
  if (nrow(not_ready) > 0L) {
    cli::cli_abort(c(
      "Cannot profile {nrow(not_ready)} target{?s}: {.val {not_ready$parm}}.",
      "i" = "Reason{?s}: {.val {unique(not_ready$profile_note)}}.",
      ">" = "If the fit object has been serialised, refit before calling {.fn confint}."
    ))
  }
  .profile_warn_nonpd_hessian(object)
  lower <- numeric(nrow(chosen))
  upper <- numeric(nrow(chosen))
  status <- data.frame(
    lower = rep(NA_character_, nrow(chosen)),
    upper = rep(NA_character_, nrow(chosen)),
    stringsAsFactors = FALSE
  )
  for (i in seq_len(nrow(chosen))) {
    row <- chosen[i, ]
    tf <- row$transformation
    transform_fun <- switch(
      tf,
      "linear_predictor" = identity,
      "exp" = exp,
      "logit" = stats::plogis,
      "logit_p_tweedie" = .gllvmTMB_tweedie_p,
      "lambda_packed" = identity,
      "ordinal_threshold" = exp,
      identity
    )
    which_idx <- if (is.na(row$index)) 1L else row$index
    args <- list(
      fit = object,
      name = row$tmb_parameter,
      which = which_idx,
      level = level,
      transform = transform_fun
    )
    extra <- list(...)
    args <- utils::modifyList(args, extra[!names(extra) %in% names(args)])
    prof <- .profile_with_bound_status(do.call(tmbprofile_wrapper, args))
    res <- prof$value
    lower[i] <- unname(res["lower"])
    upper[i] <- unname(res["upper"])
    status[i, ] <- prof$status
  }
  out <- cbind(lower, upper)
  rownames(out) <- chosen$parm
  .confint_finalize_matrix(out, level, profile_status = status)
}

## Internal helper (P1a 2026-05-15 follow-up; for coverage_study()
## support and audit-API consistency): build a matrix Wald CI for
## direct profile targets using `fit$sd_report$cov.fixed` directly,
## then transforming back to the natural scale via the registered
## transformation. Mirrors `.confint_profile_targets()` but for
## method = "wald".
.confint_wald_targets <- function(object, parm, level, ...) {
  targets <- .profile_targets_build(object, include_unlisted = TRUE)
  chosen <- targets[targets$parm %in% as.character(parm), , drop = FALSE]
  derived_rows <- chosen[chosen$target_type == "derived", , drop = FALSE]
  if (nrow(derived_rows) > 0L) {
    derived_pointers <- derived_rows$parm
    cli::cli_abort(c(
      "Wald CIs for {length(derived_pointers)} derived target{?s} ({.val {derived_pointers}}) are not produced by {.fn confint}.",
      "i" = "Use the matching {.fn extract_*} extractor with {.code method = \"wald\"} instead."
    ))
  }
  ## Withhold every direct target, as vcov() does for the fixed effects
  ## (#2013, #1944): they all read the same covariance matrix.
  withheld <- !is.null(.gllvmTMB_wald_unusable_reason(object))
  if (withheld) {
    .fixef_warn_nonpd_hessian(
      if (all(chosen$tmb_parameter %in% "b_fix")) "fixed-effect" else "direct-parameter"
    )
  }
  z <- stats::qnorm(1 - (1 - level) / 2)
  lower <- numeric(nrow(chosen))
  upper <- numeric(nrow(chosen))
  for (i in seq_len(nrow(chosen))) {
    row <- chosen[i, ]
    transform_fun <- switch(
      row$transformation,
      "linear_predictor" = identity,
      "exp" = exp,
      "logit" = stats::plogis,
      "logit_p_tweedie" = .gllvmTMB_tweedie_p,
      "lambda_packed" = identity,
      "ordinal_threshold" = exp,
      identity
    )
    idx <- .resolve_param_index(
      object,
      name = row$tmb_parameter,
      which = if (is.na(row$index)) 1L else row$index
    )
    se <- tryCatch(
      .gllvmTMB_sdreport_se_index(object, idx),
      error = function(e) NA_real_
    )
    if (withheld || is.na(se) || !is.finite(se)) {
      lower[i] <- NA_real_
      upper[i] <- NA_real_
    } else {
      link_est <- as.numeric(object$opt$par[idx])
      lower[i] <- transform_fun(link_est - z * se)
      upper[i] <- transform_fun(link_est + z * se)
    }
  }
  ## Same withhold as the fixed-effect Wald path, for fixed effects named
  ## as `b_fix[k]` (#1924). `k` counts free coefficients only, so map it to
  ## the fixed-effect row the helper reports.
  is_bfix <- chosen$tmb_parameter %in% "b_fix"
  if (any(is_bfix)) {
    below <- .gllvmTMB_fixef_profile_below_fit(object, level = level)
    ## A lone coefficient is labelled `b_fix` and has no index.
    k <- ifelse(is.na(chosen$index), 1L, chosen$index)
    row_of_k <- match(k, .gllvmTMB_b_fix_profile_which(object))
    hit <- is_bfix & below[row_of_k] %in% TRUE &
      is.finite(lower) & is.finite(upper)
    if (any(hit)) {
      lower[hit] <- NA_real_
      upper[hit] <- NA_real_
      .gllvmTMB_warn_wald_below_fit(chosen$parm[hit])
    }
  }
  out <- cbind(lower, upper)
  rownames(out) <- chosen$parm
  .confint_finalize_matrix(out, level)
}

#' @keywords internal
#' @noRd
.confint_abort_fixef_bootstrap <- function() {
  cli::cli_abort(
    c(
      "A parametric bootstrap is not implemented for fixed effects or for direct variance and dispersion parameters.",
      "i" = "{.arg nsim} and {.arg seed} are not used on this path.",
      ">" = "Use {.code method = \"wald\"} or {.code method = \"profile\"}.",
      ">" = "A parametric bootstrap is available for covariance matrices, for example {.code confint(fit, parm = \"Sigma_unit\", method = \"bootstrap\")}."
    ),
    class = "gllvmTMB_fixef_bootstrap_not_implemented"
  )
}

#' Confidence intervals for a fitted gllvmTMB model
#'
#' Returns 95% (or other-level) confidence intervals for fixed effects,
#' variance components, and trait covariance matrices, with three method
#' choices:
#'
#' \itemize{
#'   \item \code{method = "profile"} (default): profile-likelihood bounds via
#'     \code{TMB::tmbprofile()} + \code{stats::uniroot()}. A successful
#'     numerical route can represent asymmetric likelihood shape, but its
#'     reference distribution and coverage remain target-specific. The limits
#'     do not use the Hessian; for fixed effects and direct parameters a
#'     warning says so when it is not positive-definite.
#'   \item \code{method = "wald"}: Gaussian-approximation CIs from
#'     \code{sd_report}. Fastest; poor near boundaries. Fixed-effect and
#'     direct-parameter bounds are \code{NA}, with a warning, when the Hessian is not
#'     positive-definite (\code{pdHess = FALSE}).
#'   \item \code{method = "bootstrap"}: fitted-model parametric bootstrap via
#'     \code{bootstrap_Sigma()}. Slowest; inspect failed refits, Monte Carlo
#'     resolution, and whether simulation covers every active model component.
#' }
#'
#' Fixed-effect and direct-parameter intervals use the requested \code{method}
#' where supported. \code{method = "bootstrap"} on fixed effects, or on a
#' direct variance or dispersion parameter, stops (class
#' \code{gllvmTMB_fixef_bootstrap_not_implemented}) and does not return the
#' Wald interval. Use \code{method = "wald"} or \code{method = "profile"}.
#' Sigma-matrix
#' intervals accept canonical \code{parm = "Sigma_unit"} /
#' \code{"Sigma_unit_obs"} names, diagonal extra-grouping
#' \code{"Sigma_cluster"} / \code{"Sigma_cluster2"} names, plus legacy
#' \code{"Sigma_B"} / \code{"Sigma_W"} aliases. Profile intervals for full
#' decomposed Sigma entries fall back to
#' bootstrap because those entries are nonlinear functions of rotation-equivalent
#' loadings and diagonal \eqn{\Psi}. Non-Gaussian bootstrap and broader
#' derived-target coverage are not universally calibrated; inspect the returned
#' method and the target-specific article before reporting bounds.
#' For the exact two-named-kernel Gaussian route, `parm = "Sigma_kernel"`
#' requests pointwise delta-method Wald intervals for total covariance
#' entries, including Psi on the diagonal. `parm = "Sigma_shared_kernel"`
#' targets only the shared loading covariance \eqn{\Lambda\Lambda^T}. Each
#' returns one row for every upper-triangle entry, including the diagonal, in
#' each named kernel tier; columns identify the kernel and trait pair and
#' report the estimate, standard error, bounds, method, and boundary flag. A
#' fit with a non-positive-definite Hessian raises an error.
#' For a tier with any fitted direct `Psi` variance at or below `1e-8`, the
#' returned rows retain the point estimates and local standard errors, but the
#' interval bounds are `NA` and the boundary flag is `TRUE`. This route is not
#' coverage-calibrated. Bootstrap support is limited to direct Psi variances.
#' A direct Psi variance can also be profiled by name. The profile result has
#' one row with variance-scale bounds and a status for each side. The search
#' uses a chi-square likelihood-ratio reference with one degree of freedom.
#' An evaluated zero inside the likelihood-ratio set is a zero lower bound.
#' Unresolved crossings and optimizer failures return missing bounds.
#' The reference cutoff has not been calibrated for boundary fits.
#' For complete data on the exact-zero route, \code{parm = "Psi_kernel"}
#' with \code{method = "bootstrap"} refits \code{nsim} parametric draws.
#' The result preserves zero estimates and reports requested, admissible
#' and failed counts. If any refit fails, both percentile limits are missing.
#' Statistical interval coverage remains unverified.
#' On this route, `parm = "Psi_kernel"` returns intervals for direct
#' trait-specific Psi variances, and `parm = "Psi_sd_kernel"` returns
#' intervals for their square roots using the delta method. At or below the
#' `1e-8` boundary, estimates are retained while standard errors and bounds
#' are withheld. Interior lower bounds are truncated at zero to respect the
#' nonnegative parameter space. These local Wald intervals are not
#' coverage-calibrated.
#' Fits using non-unit likelihood weights target a weighted estimating
#' objective, not the ordinary likelihood used by these interval routes.
#' `confint()` therefore refuses them; no sandwich interval is currently
#' certified.
#'
#' Main parm-class dispatch paths:
#'
#' \itemize{
#'   \item \strong{Sigma matrices} -- when \code{parm} is one of
#'     \code{"Sigma_unit"}, \code{"Sigma_unit_obs"},
#'     \code{"Sigma_cluster"}, \code{"Sigma_cluster2"}, or
#'     \code{"sigma_phy"} (legacy aliases \code{"Sigma_B"} and
#'     \code{"Sigma_W"} still work),
#'     returns a tidy \code{data.frame} with columns \code{parameter},
#'     \code{estimate}, \code{lower}, \code{upper}, \code{method}. What each
#'     \code{method} computes depends on the tier.
#'     \itemize{
#'       \item For a diagonal-only tier (no \code{latent()} or \code{dep()}
#'         term at that level), \code{"profile"} profiles the diagonal
#'         variances element-wise via [TMB::tmbprofile()] and \code{"wald"}
#'         gives Wald intervals for them. Off-diagonal entries are fixed at
#'         zero and labelled \code{"structural_zero"}.
#'       \item For \code{"Sigma_unit"} or \code{"Sigma_unit_obs"} with a
#'         \code{latent()} or \code{dep()} term, \code{"profile"} says so and
#'         falls back to parametric bootstrap for every upper-triangle entry
#'         (diagonal and off-diagonal), forwarding \code{nsim} and
#'         \code{seed}; that bootstrap is not coverage-calibrated.
#'         \code{"wald"} returns \code{NA} bounds for every entry.
#'       \item \code{"bootstrap"} uses [bootstrap_Sigma()]. It stops with an
#'         error for \code{"Sigma_cluster"} and \code{"Sigma_cluster2"}.
#'       \item \code{"sigma_phy"} returns standard deviations, not variances.
#'         \code{"profile"} and \code{"wald"} describe only the phylogenetic
#'         unique (diagonal) part, and stop with an error when the fit has
#'         none. \code{"bootstrap"} describes the square roots of the
#'         diagonal of the total phylogenetic covariance.
#'     }
#'   \item \strong{Fixed effects / variance components} -- when \code{parm}
#'     is missing, an integer index, or a character vector of fixed-effect
#'     term names, returns a numeric matrix with rows = parameters and
#'     columns = lower / upper bounds (same shape as
#'     [stats::confint()]). \code{method = "profile"} and
#'     \code{method = "wald"} apply. \code{method = "bootstrap"} stops
#'     rather than returning a Wald interval.
#'   \item \strong{Lambda and derived summaries} -- \code{"Lambda..."},
#'     \code{"icc..."}, \code{"phylo_signal..."}, \code{"communality..."},
#'     \code{"rho..."}, and \code{"proportion..."} tokens dispatch to their
#'     corresponding direct-profile, Wald, or bootstrap helper where that route
#'     is implemented. Nonlinear penalty-profile prototypes are withheld.
#' }
#'
#' @param object A fit returned by [gllvmTMB()].
#' @param parm One of:
#'   \itemize{
#'     \item \code{"Sigma_kernel"} -- the upper-triangle total covariance
#'       entries for each of the two named kernel tiers, including direct Psi
#'       on the diagonal. This token supports only
#'       \code{method = "wald"} on the exact paired-kernel Gaussian route.
#'       A non-positive-definite fitted Hessian raises an error. Bounds are
#'       withheld for a tier when any direct \code{Psi} variance in that tier
#'       is at or below \code{1e-8}. The intervals are not coverage-calibrated.
#'       Profile and parametric-bootstrap intervals are not available for this
#'       token; they exist only for the direct Psi variances
#'       (\code{"Psi_kernel"}).
#'     \item \code{"Sigma_shared_kernel"} -- the upper-triangle entries of
#'       each named tier's shared loading covariance \eqn{\Lambda\Lambda^T},
#'       excluding direct Psi. It supports only \code{method = "wald"} on the
#'       exact paired-kernel Gaussian route. Bounds are withheld for a tier
#'       with any direct Psi at or below \code{1e-8}; diagonal lower bounds are
#'       truncated at zero. These intervals are not coverage-calibrated.
#'     \item \code{"Psi_kernel"} -- direct trait-specific Psi variance
#'       parameters for both named kernels on the exact paired-kernel Gaussian
#'       route. Omitting \code{method} selects Wald. \code{method = "profile"}
#'       profiles one named variance (supply \code{kernel} and \code{trait}
#'       through \code{...}). \code{method = "bootstrap"} returns percentile
#'       intervals for all direct Psi variances on complete-data exact-zero
#'       fits. \code{"Psi_sd_kernel"} -- square roots of those variances via
#'       the delta method; Wald only. On the Wald route of either token, rows
#'       at or below the \code{1e-8} boundary retain their estimates, are
#'       flagged in \code{boundary}, and have \code{NA} standard errors and
#'       bounds; interior lower bounds are truncated at zero. Profile and
#'       bootstrap results have no \code{boundary} column. These intervals are
#'       not coverage-calibrated.
#'     \item \code{"Gamma_kernel"} -- selected cross-trait covariance entries
#'       for each named kernel tier. Supply \code{row_traits} and
#'       \code{col_traits} through \code{...}; the result keeps the supplied
#'       trait order. Bounds are withheld for a tier with a direct Psi variance
#'       at or below \code{1e-8}.
#'     \item \code{"C_HP"} -- selected host-partner covariance entries
#'       reconstructed from the named raw kernels. Supply \code{targets} as
#'       described above and \code{c_hp_component} to select shared
#'       \eqn{\Lambda\Lambda^T} covariance (default) or total covariance
#'       including \code{Psi}. The joint delta method retains covariance
#'       between kernel tiers. Bounds are withheld when a boundary Psi occurs
#'       in any tier contributing to that target.
#'       These Wald intervals are not coverage-calibrated; profile and
#'       parametric-bootstrap intervals are unavailable.
#'     \item \code{"Sigma_unit"} -- between-unit trait covariance matrix.
#'     \item \code{"Sigma_unit_obs"} -- within-unit trait covariance matrix.
#'     \item \code{"Sigma_cluster"} and \code{"Sigma_cluster2"} --
#'       diagonal covariance matrices for the first and second extra grouping
#'       tiers. \code{"profile"} and \code{"wald"} return diagonal variance
#'       intervals; \code{"bootstrap"} is intentionally blocked until a
#'       simulate-refit calibration gate is added for these tiers.
#'     \item \code{"sigma_phy"} -- per-trait phylogenetic standard deviations.
#'     \item Legacy aliases \code{"Sigma_B"} and \code{"Sigma_W"}, retained
#'       for existing scripts.
#'     \item \code{"Lambda"} (all free entries of \code{Lambda_unit}),
#'       \code{"Lambda:i,j"} (single entry), or \code{"Lambda:i,j;k,l"}
#'       (multiple entries, semicolon-separated). Routes to
#'       [loading_ci()] / [loading_profile()]. For these tokens the method
#'       choices are
#'       \code{c("wald", "wald_asym", "profile")} with default
#'       \code{"wald"}. Wald and profile rows target raw \code{Lambda};
#'       \code{"wald_asym"} targets the standardised loading \code{rho} and
#'       labels rows accordingly.
#'     \item \code{"icc"} (all traits), \code{"icc:<trait_name>"} (one
#'       trait by name), \code{"icc:<t1>;<t2>"} (multiple by name), or
#'       \code{"icc:[1,3]"} (1-based trait indices). Routes to
#'       [extract_repeatability()] with \code{"wald"} (default) or
#'       \code{"bootstrap"}. The former profile token is withdrawn because it
#'       estimated a diagonal-only ratio rather than canonical full-covariance
#'       repeatability.
#'     \item \code{"phylo_signal"} / \code{"phylo_signal:<trait>"} etc.
#'       -- same grammar as \code{"icc"}. Routes to
#'       [profile_ci_phylo_signal()] for \code{"profile"} and the companion
#'       Wald/bootstrap helpers for \code{"wald"} / \code{"bootstrap"}.
#'       The interval is always for the phylogenetic signal that
#'       [extract_phylo_signal()] reports. \code{"profile"} computes a
#'       profile-likelihood interval when
#'       \code{phylo_indep(0 + trait | species)} and
#'       \code{indep(0 + trait | species)} are the only species-level terms.
#'       For any other model it says so and returns the delta-method Wald
#'       interval.
#'     \item \code{"communality:<tier>"} (one tier, all traits) or
#'       \code{"communality:<tier>:<trait>"} (one tier, one trait).
#'       Tier is one of \code{"unit"} / \code{"unit_obs"} / \code{"phy"}
#'       (legacy \code{"B"} / \code{"W"}). Defaults to Wald; bootstrap is
#'       available explicitly. The nonlinear profile prototype is withheld.
#'     \item \code{"rho:<tier>:i,j"} (one pair) or
#'       \code{"rho:<tier>:i,j;k,l"} (multiple pairs). Tier is one of
#'       \code{"unit"} / \code{"unit_slope"} / \code{"unit_obs"} /
#'       \code{"cluster"} / \code{"cluster2"} / \code{"phy"} /
#'       \code{"spatial"} (legacy \code{"B"} / \code{"W"} /
#'       \code{"spde"}). \code{"unit_slope"} indexes the augmented
#'       \code{2T} coefficient vector by numeric position and is not
#'       currently an interval target. \code{"cluster"} and
#'       \code{"cluster2"} are recognised but profile intervals are
#'       withheld (see the error from [extract_correlations()]).
#'       Other tiers route to
#'       [extract_correlations()] (\code{"fisher-z"} / \code{"wald"} /
#'       \code{"bootstrap"}); Fisher-z is the default for this \code{confint()}
#'       token. The nonlinear profile prototype is withheld.
#'     \item \code{"proportion"} (all components, all traits),
#'       \code{"proportion:<component>"} (one component, all traits),
#'       \code{"proportion:<component>:<trait>"} (one (component, trait)),
#'       \code{"proportion:<component>:<t1>;<t2>"} (one component,
#'       multiple traits), or \code{"proportion:<c1>;<c2>"} (multiple
#'       components). Components are by name (\code{"shared_unit"},
#'       \code{"unique_unit"}, \code{"shared_unit_obs"},
#'       \code{"unique_unit_obs"}, \code{"unique_cluster"},
#'       \code{"unique_cluster2"}, \code{"shared_phy"},
#'       \code{"unique_phy"}, \code{"shared_spatial"},
#'       \code{"unique_spatial"}, \code{"shared_temporal"},
#'       \code{"unique_temporal"}, \code{"residual"}, \code{"link_residual"}).
#'       Defaults to Wald;
#'       bootstrap is available explicitly. The nonlinear profile prototype is
#'       withheld.
#'     \item An integer index vector or character vector of fixed-effect
#'       term names (same as the standard \code{confint()} interface), or
#'       \code{b_fix[k]} labels from [profile_targets()]; only the requested
#'       fixed effects are profiled.
#'     \item Missing (default) -- all fixed-effect parameters.
#'   }
#' @param level Confidence level in \code{(0, 1)}. Default \code{0.95}.
#' @param method One of \code{"profile"} (default), \code{"wald"},
#'   \code{"bootstrap"}. For \code{parm = "Sigma_kernel"},
#'   \code{"Sigma_shared_kernel"}, \code{"Gamma_kernel"},
#'   \code{"C_HP"}, \code{"Psi_kernel"}, and \code{"Psi_sd_kernel"},
#'   omitting \code{method} selects Wald. Explicit \code{method = "profile"}
#'   also supports one \code{"Psi_kernel"} variance. The bootstrap method supports
#'   all direct \code{"Psi_kernel"} variances on complete-data exact-zero fits.
#'   For \code{parm = "Lambda..."} the accepted
#'   methods are \code{c("wald", "wald_asym", "profile")} with default
#'   \code{"wald"} (matching the base R \code{confint()} convention).
#'   \code{"wald_asym"} returns Fisher-z intervals for standardised
#'   loadings rather than raw \code{Lambda}.
#' @param nsim Number of bootstrap replicates passed to [bootstrap_Sigma()]
#'   when \code{method = "bootstrap"}. Default \code{500}. Use a small
#'   value (e.g. \code{50}) during development or testing.
#' @param seed Optional integer RNG seed forwarded to [bootstrap_Sigma()]
#'   (only meaningful when \code{method = "bootstrap"}).
#' @param ... For a \code{"Psi_kernel"} profile, supply one \code{kernel} and one
#'   \code{trait} name. For \code{"Gamma_kernel"}, supply character vectors
#'   \code{row_traits} and \code{col_traits}. For \code{"C_HP"}, supply
#'   a \code{targets} data frame with the columns described above. For
#'   \code{C_HP}, also choose \code{c_hp_component = "shared"} (default;
#'   \eqn{\Lambda\Lambda^T}) or \code{"total"} (shared plus Psi multiplied
#'   by the raw kernel entry).
#'   \code{"Sigma_kernel"}, \code{"Sigma_shared_kernel"},
#'   \code{"Psi_kernel"}, and \code{"Psi_sd_kernel"} need no additional
#'   arguments. For
#'   \code{"rho..."} tokens, \code{link_residual}
#'   (\code{"auto"}, the default, or \code{"none"}) is passed to
#'   [extract_correlations()]: \code{"auto"} adds the per-family
#'   link-residual variance to the diagonal before the correlation is
#'   computed on non-Gaussian fits. Other tokens currently do not use
#'   additional arguments.
#'
#' @return
#' \itemize{
#'   \item \strong{Sigma path} -- a \code{data.frame} with columns
#'     \code{parameter} (character, e.g. \code{"Sigma_unit[t1,t1]"}),
#'     \code{estimate} (point estimate), \code{lower}, \code{upper}, and
#'     \code{method} (the method used for that row, or
#'     \code{"structural_zero"} for off-diagonal entries that are fixed at
#'     zero by a diagonal-only tier). The parameter prefix follows the
#'     requested \code{parm}, so legacy calls still return legacy
#'     \code{"Sigma_B[...]"} or \code{"Sigma_W[...]"} labels.
#'     With \code{method = "wald"} on a tier that has a \code{latent()} term,
#'     \code{lower} and \code{upper} are \code{NA} and a message says so: the
#'     only available standard error covers the unique-variance part, not the
#'     total. Use \code{method = "bootstrap"}, or
#'     [profile_ci_total_variance()] for the diagonal. Asking for a Sigma tier
#'     the fit does not have is an error that names the public tier. For
#'     \code{parm = "Sigma_kernel"}, rows identify the named kernel and
#'     upper-triangle trait pair; additional columns are \code{kernel},
#'     \code{std.error}, and \code{boundary}. Bounds are \code{NA} for a
#'     boundary tier.
#'   \item \strong{Lambda path} -- a \code{data.frame} with columns
#'     \code{parameter} (e.g. \code{"Lambda[trait_1,LV1]"} for raw rows or
#'     \code{"rho[trait_1,LV1]"} for standardised rows),
#'     \code{estimate}, \code{lower}, \code{upper}, \code{method},
#'     \code{loading_scale}, \code{pd_hessian}, and \code{ci_status}. When
#'     \code{pdHess = FALSE}
#'     on a Wald path,
#'     \code{lower}/\code{upper} are \code{NA} and \code{ci_status}
#'     flags the reason).
#'   \item \strong{Derived-quantity path} (\code{"icc"} /
#'     \code{"phylo_signal"} / \code{"communality"} / \code{"rho"} /
#'     \code{"proportion"}) --
#'     a numeric matrix with two columns named after the requested
#'     \code{level} (e.g. \code{"2.5 \%"} / \code{"97.5 \%"}) and
#'     rownames identifying the entry, e.g. \code{"icc:trait_1"},
#'     \code{"communality:unit:trait_1"}, \code{"rho:unit:1,2"}, or
#'     \code{"proportion:shared_unit:trait_1"}.
#'   \item \strong{Named-kernel derived covariance path}
#'     (\code{"Sigma_kernel"} / \code{"Sigma_shared_kernel"} /
#'     \code{"Gamma_kernel"} / \code{"C_HP"} / \code{"Psi_kernel"} /
#'     \code{"Psi_sd_kernel"}) -- a data frame with the
#'     requested kernel or species-trait target, \code{estimate},
#'     \code{std.error}, \code{lower}, \code{upper}, \code{method}, and
#'     \code{boundary} columns. Boundary rows retain their estimate and
#'     standard error, with \code{NA} bounds. Direct Psi variance and SD
#'     boundary rows also have \code{NA} standard errors; SD intervals use
#'     the delta method. Interior lower bounds for Psi variance and SD are
#'     truncated at zero. \code{"Sigma_shared_kernel"} excludes Psi;
#'     \code{"Sigma_kernel"} includes Psi on its diagonal.
#'   \item \strong{Fixed-effects / variance-component path} -- a numeric
#'     matrix with rownames = parameter names and two columns named
#'     \code{"2.5 \%"} / \code{"97.5 \%"} (or the analogous quantiles for
#'     the requested \code{level}).
#' }
#'
#' @seealso [bootstrap_Sigma()], [extract_Sigma()], [extract_correlations()],
#'   [extract_repeatability()], [extract_communality()], [tmbprofile_wrapper()],
#'   [loading_ci()], [loading_profile()], [gllvmTMB()].
#'
#' @section References:
#' Pawitan, Y. (2001). \emph{In All Likelihood: Statistical Modelling
#' and Inference Using Likelihood}, Oxford University Press, ch. 9.
#'
#' Venzon, D. J. & Moolgavkar, S. H. (1988). A method for computing
#' profile-likelihood-based confidence intervals. \emph{Applied
#' Statistics} \strong{37}, 87-94. \doi{10.2307/2347496}
#'
#' McCune, K. B., \emph{et al.} (2024) \code{coxme_icc_ci()} -- the
#' Nakagawa-authored \code{coxme}-based profile-CI helper that
#' inspired this work, in
#' \url{https://github.com/kelseybmccune/Time-to-Event_Repeatability/blob/main/R/rptRsurv.R}.
#'
#' @examples
#' set.seed(1)
#' # Four traits measured twice on each of 80 units (e.g. individuals).
#' # All four traits load on one shared latent axis, and each trait also
#' # has its own unit-level variance.
#' sim <- simulate_unit_trait(n_units = 80, n_obs_per_unit = 2,
#'                            n_traits = 4,
#'                            Lambda_B = matrix(c(0.9, 0.8, -0.7, 0.5)),
#'                            psi_B = 0.3, sigma2_eps = 0.3)
#' fit <- gllvmTMB(value ~ 0 + trait +
#'                   latent(0 + trait | unit, d = 1, unique = TRUE),
#'                 data = sim$data, trait = "trait", unit = "unit")
#'
#' # Wald intervals for the fixed effects (here the four trait means).
#' # Without `method`, confint() profiles the likelihood instead, which
#' # is slower: one profile per coefficient.
#' confint(fit, method = "wald")
#'
#' # Derived summaries are requested by name: the unit-level correlation
#' # between traits 1 and 3 (a Fisher-z interval), and each trait's
#' # communality, the share of its unit-level variance that comes from
#' # the shared axis (Wald intervals).
#' confint(fit, parm = "rho:unit:1,3")
#' confint(fit, parm = "communality:unit")
#'
#' # Trait covariance matrices. With indep(), each diagonal entry of
#' # Sigma_unit is one variance parameter, so its profile-likelihood
#' # interval is computed directly; the off-diagonal entries are zero by
#' # construction.
#' sim2 <- simulate_unit_trait(n_units = 50, n_obs_per_unit = 2,
#'                             n_traits = 3, psi_B = c(1, 0.6, 0.4),
#'                             sigma2_eps = 0.3)
#' fit2 <- gllvmTMB(value ~ 0 + trait + indep(0 + trait | unit),
#'                  data = sim2$data, trait = "trait", unit = "unit")
#' confint(fit2, parm = "Sigma_unit")
#'
#' # A paired exact-zero Gaussian fit can report selected host-partner
#' # covariance intervals. This compact fit runs only when examples are
#' # explicitly evaluated.
#' \donttest{
#' set.seed(2)
#' n <- 80L
#' unit_levels <- paste0("u", seq_len(n))
#' trait_levels <- c("host_A", "host_B", "partner_A", "partner_B")
#' K_phy <- 0.8^abs(outer(seq_len(n), seq_len(n), "-"))
#' K_tip <- diag(n)
#' dimnames(K_phy) <- dimnames(K_tip) <- list(unit_levels, unit_levels)
#' Sigma_phy <- diag(0.4, 4) + tcrossprod(c(0.8, 0.5, 0.6, -0.4))
#' Sigma_tip <- diag(0.4, 4) + tcrossprod(c(0.4, -0.7, 0.5, 0.8))
#' Y <- t(chol(K_phy)) %*% matrix(rnorm(4 * n), n) %*% chol(Sigma_phy) +
#'   matrix(rnorm(4 * n), n) %*% chol(Sigma_tip)
#' dat_pair <- expand.grid(unit = unit_levels, trait = trait_levels)
#' dat_pair$value <- as.vector(Y)
#' fit_pair <- gllvmTMB(
#'   value ~ 0 + trait +
#'     kernel_latent(unit, K = K_phy, d = 1, name = "phy", unique = TRUE) +
#'     kernel_latent(unit, K = K_tip, d = 1, name = "tip", unique = TRUE),
#'   data = dat_pair, trait = "trait", unit = "unit", cluster = "unit",
#'   family = gaussian(), known_sigma_eps = 0,
#'   control = gllvmTMBcontrol(se = TRUE)
#' )
#' # The same model can be fitted from wide data through traits(...).
#' wide_pair <- data.frame(
#'   unit = unit_levels,
#'   host_A = vapply(unit_levels, function(u) dat_pair$value[
#'     dat_pair$unit == u & dat_pair$trait == "host_A"], numeric(1)),
#'   host_B = vapply(unit_levels, function(u) dat_pair$value[
#'     dat_pair$unit == u & dat_pair$trait == "host_B"], numeric(1)),
#'   partner_A = vapply(unit_levels, function(u) dat_pair$value[
#'     dat_pair$unit == u & dat_pair$trait == "partner_A"], numeric(1)),
#'   partner_B = vapply(unit_levels, function(u) dat_pair$value[
#'     dat_pair$unit == u & dat_pair$trait == "partner_B"], numeric(1))
#' )
#' fit_pair_wide <- gllvmTMB(
#'   traits(host_A, host_B, partner_A, partner_B) ~ 1 +
#'     kernel_latent(unit, K = K_phy, d = 1, name = "phy", unique = TRUE) +
#'     kernel_latent(unit, K = K_tip, d = 1, name = "tip", unique = TRUE),
#'   data = wide_pair, unit = "unit", cluster = "unit",
#'   family = gaussian(), known_sigma_eps = 0,
#'   control = gllvmTMBcontrol(se = TRUE)
#' )
#' confint(fit_pair, parm = "Gamma_kernel",
#'         row_traits = c("host_A", "host_B"),
#'         col_traits = c("partner_A", "partner_B"))
#' confint(fit_pair, parm = "Sigma_shared_kernel")
#' confint(fit_pair, parm = "Sigma_kernel")
#' confint(fit_pair, parm = "Psi_kernel")
#' confint(fit_pair, parm = "Psi_kernel", method = "profile",
#'         kernel = "phy", trait = "host_A")
#' # Use a small draw count here to demonstrate the bootstrap output.
#' confint(fit_pair, parm = "Psi_kernel", method = "bootstrap", nsim = 2, seed = 8)
#' confint(fit_pair, parm = "Psi_sd_kernel")
#' confint(fit_pair, parm = "C_HP", targets = data.frame(
#'   row_level = "u1", col_level = "u2",
#'   row_trait = "host_A", col_trait = "partner_A"
#' ))
#' }
#'
#' # With latent(), each Sigma_unit entry combines several parameters, so
#' # confint(fit, parm = "Sigma_unit") switches to a parametric bootstrap
#' # that refits the model `nsim` times. Use nsim = 999 or more. The default
#' # of 500 does not warn; a smaller nsim does. That takes minutes, so it
#' # is not run here.
#'
#' @export
#' @method confint gllvmTMB_multi
confint.gllvmTMB_multi <- function(
  object,
  parm,
  level = 0.95,
  method = c("profile", "wald", "bootstrap"),
  nsim = 500L,
  seed = NULL,
  ...
) {
  level <- .gtmb_validate_interval_level(level, arg = "level")
  .temporal_assert_no_iid_inference(object, "confint")
  .gllvmTMB_mspl_assert_inference(object, "confint")
  .gllvmTMB_require_unweighted_inference(object, "confint")
  ## `link_residual` is honoured only by the rho route (#1588). Every other
  ## route drops it, so say so instead of ignoring it silently.
  if ("link_residual" %in% ...names() && !.is_rho_parm(parm)) {
    cli::cli_warn(c(
      "{.arg link_residual} is ignored by {.fn confint} for this {.arg parm}.",
      "i" = "Only {.code parm = \"rho:...\"} uses {.arg link_residual}; call the extractor (for example {.fn extract_communality} or {.fn extract_repeatability}) directly to set it."
    ), class = "gllvmTMB_confint_link_residual_ignored")
  }
  ## ---- Lambda entry path (Stage 2, 2026-05-27) -----------------------------
  ## `parm = "Lambda"` (all free entries) or `"Lambda:i,j"` /
  ## `"Lambda:i,j;k,l"` (specific entries) route to Stage 1 machinery in
  ## `loading_ci()` / `loading_profile()`. Lambda uses its own method set
  ## `c("wald", "wald_asym", "profile")` with default `"wald"`, so we
  ## intercept BEFORE the outer `match.arg(method)` (which would reject
  ## `"wald_asym"`).
  if (.is_lambda_parm(parm)) {
    method_lambda <- if ("method" %in% names(match.call())) {
      method
    } else {
      "wald"
    }
    return(.confint_lambda(
      object,
      parm = parm,
      level = level,
      method = method_lambda,
      nsim = nsim,
      seed = seed,
      ...
    ))
  }

  ## ---- Derived-quantity tokens --------------------------------------------
  ## `parm = "icc[:...]"`, `"phylo_signal[:...]"`,
  ## `"communality:tier[:trait]"`, and `"rho:tier:i,j[;k,l]"` route to
  ## extract_repeatability, profile_ci_phylo_signal, and the supported communality / correlation /
  ## proportion interval helpers. Nonlinear penalty profiles are withheld, so
  ## communality and proportion default to Wald and rho defaults to Fisher-z;
  ## explicit method = "profile" errors with a release-boundary explanation.
  ## We intercept the
  ## icc / rho branches BEFORE the outer `match.arg(method)` so that
  ## `extract_correlations()`'s `"fisher-z"` method (which is not in
  ## the base set) is forwardable. The `match.arg()` below validates
  ## the base set for all later branches.
  if (.is_icc_parm(parm)) {
    method_icc <- if ("method" %in% names(match.call())) method else "wald"
    return(.confint_icc(
      object,
      parm = parm,
      level = level,
      method = method_icc,
      nsim = nsim,
      seed = seed,
      ...
    ))
  }
  if (.is_phylo_signal_parm(parm)) {
    method_ps <- if ("method" %in% names(match.call())) method else "profile"
    return(.confint_phylo_signal(
      object,
      parm = parm,
      level = level,
      method = method_ps,
      nsim = nsim,
      seed = seed,
      ...
    ))
  }
  if (.is_communality_parm(parm)) {
    method_co <- if ("method" %in% names(match.call())) method else "wald"
    return(.confint_communality(
      object,
      parm = parm,
      level = level,
      method = method_co,
      nsim = nsim,
      seed = seed,
      ...
    ))
  }
  if (.is_rho_parm(parm)) {
    method_rho <- if ("method" %in% names(match.call())) method else "fisher-z"
    return(.confint_rho(
      object,
      parm = parm,
      level = level,
      method = method_rho,
      nsim = nsim,
      seed = seed,
      ...
    ))
  }
  if (.is_proportion_parm(parm)) {
    method_prop <- if ("method" %in% names(match.call())) method else "wald"
    return(.confint_proportion(
      object,
      parm = parm,
      level = level,
      method = method_prop,
      nsim = nsim,
      seed = seed,
      ...
    ))
  }

  if (.is_kernel_derived_parm(parm)) {
    method_kernel <- if ("method" %in% names(match.call())) {
      match.arg(method)
    } else {
      "wald"
    }
    if (identical(parm, "Psi_kernel") && identical(method_kernel, "profile")) {
      return(.confint_named_kernel_psi_profile(object, level, ...))
    }
    if (identical(parm, "Psi_kernel") && identical(method_kernel, "bootstrap")) {
      return(.confint_named_kernel_psi_bootstrap(object, level, nsim, seed, ...))
    }
    return(.confint_kernel_derived_wald(
      object,
      parm = parm,
      level = level,
      method = method_kernel,
      ...
    ))
  }

  method <- if (missing(method) && !missing(parm) && identical(parm, "Sigma_kernel")) {
    "wald"
  } else {
    match.arg(method)
  }

  ## ---- Sigma matrix path ---------------------------------------------------
  if (.is_sigma_parm(parm)) {
    return(.confint_sigma(
      object,
      parm = parm,
      level = level,
      method = method,
      nsim = nsim,
      seed = seed
    ))
  }

  ## ---- profile_targets() inventory path (P1a, 2026-05-15) ------------------
  ## When `parm` matches a `profile_targets()` user-facing label
  ## (e.g. "sigma_eps", "sd_B[1]", "phi_nbinom2[2]"), route through
  ## the right helper instead of the fixed-effects path. b_fix
  ## labels (and b_fix-only `parm`) go through the same helpers, so one
  ## label gives one row.
  if (.is_profile_target_parm(object, parm)) {
    tgt_filt <- .profile_targets_build(object, include_unlisted = TRUE)
    is_b_fix <- as.character(parm) %in%
      tgt_filt$parm[
        tgt_filt$tmb_parameter == "b_fix" &
          !is.na(tgt_filt$tmb_parameter)
      ]
    if (all(is_b_fix) && method %in% c("profile", "wald")) {
      ## `parm` is made only of `b_fix[k]` labels: send it through the
      ## profile-target helpers so one label gives one row, and only the
      ## requested fixed effects are profiled (#1588).
      .confint_require_sdreport(object, method)
      if (method == "profile") {
        .confint_assert_ml_fixef_profile(object)
        return(.confint_profile_targets(
          object,
          parm = parm,
          level = level,
          ...
        ))
      }
      return(.confint_wald_targets(object, parm = parm, level = level, ...))
    }
    if (!all(is_b_fix)) {
      if (method == "profile") {
        return(.confint_profile_targets(
          object,
          parm = parm,
          level = level,
          ...
        ))
      }
      if (method == "wald") {
        ## Same gate as the fixed-effects path below. This one is easy to miss:
        ## `.confint_wald_targets()` wraps its SE lookup in a tryCatch that
        ## turns a NULL `sd_report` into `NA_real_`, so it produced a silent
        ## all-NA interval for every non-`b_fix` target. An adversarial review
        ## caught it AFTER the fixed-effects guard had already been written and
        ## the closure claimed -- the guard was in the right shape but nineteen
        ## lines too late.
        .confint_require_sdreport(object, method)
        return(.confint_wald_targets(object, parm = parm, level = level, ...))
      }
      ## bootstrap on direct variance/dispersion components is not
      ## implemented. Fall through; the fixed-effects path refuses
      ## method = "bootstrap" instead of returning a Wald interval (#2073).
    }
  }

  ## ---- Fixed-effects / variance-component path -----------------------------
  ## The Sigma and derived-target branches above own the real bootstrap.
  ## This path used to print one note and return the Wald interval, with
  ## nsim and seed ignored and no method tag on the result (#2073).
  if (identical(method, "bootstrap")) {
    .confint_abort_fixef_bootstrap()
  }

  .confint_require_sdreport(object, method)

  if (method == "wald") {
    td <- tidy(object, "fixed", conf.int = FALSE)
    crit <- stats::qnorm((1 + level) / 2)
    V <- stats::vcov(object)
    se_vcov <- sqrt(diag(V))
    if (length(se_vcov) == nrow(td)) {
      td$conf.low <- td$estimate - crit * se_vcov
      td$conf.high <- td$estimate + crit * se_vcov
    } else {
      td <- tidy(object, "fixed", conf.int = TRUE, conf.level = level)
    }
    ## Same withhold as tidy(conf.int = TRUE): a finite Wald interval is
    ## not reported when the profile fell below the fitted objective (#1924).
    below <- .gllvmTMB_fixef_profile_below_fit(object, level = level)
    if (length(below) == nrow(td) && any(below & is.finite(td$conf.low) & is.finite(td$conf.high))) {
      hit <- below & is.finite(td$conf.low) & is.finite(td$conf.high)
      td$conf.low[below] <- NA_real_
      td$conf.high[below] <- NA_real_
      .gllvmTMB_warn_wald_below_fit(td$term[hit])
    }
  } else if (method == "profile") {
    ## Resolve `parm` first so only the requested rows are profiled.
    rows <- if (!missing(parm)) {
      .confint_resolve_parm(
        parm,
        tidy(object, "fixed", conf.int = FALSE)$term
      )
    }
    td <- .confint_fixef_profile(object, level = level, rows = rows)
  } else {
    ## match.arg() admits only profile, wald, and bootstrap. Bootstrap
    ## already aborted above; this guards a future fourth token.
    .confint_abort_fixef_bootstrap()
  }

  if (!missing(parm)) {
    td <- td[.confint_resolve_parm(parm, td$term), , drop = FALSE]
  }
  out <- as.matrix(td[, c("conf.low", "conf.high")])
  rownames(out) <- td$term
  profile_status <- if (!is.null(td$profile_lower_status)) {
    data.frame(
      lower = td$profile_lower_status,
      upper = td$profile_upper_status,
      stringsAsFactors = FALSE
    )
  }
  .confint_finalize_matrix(out, level, profile_status = profile_status)
}

## ---- Sigma path: dispatch on method ---------------------------------------

## Internal helper: stop once, before any method runs, when the fit has no
## covariance tier for a Sigma parm, naming the public tier and the term that
## creates it (#1588).
#' @keywords internal
#' @noRd
.confint_assert_sigma_tier <- function(object, parm) {
  info <- .sigma_parm_info(parm)
  if (is.null(info) || isTRUE(info$phy)) {
    return(invisible(NULL))
  }
  Sigma_pt <- tryCatch(
    suppressMessages(extract_Sigma(
      object,
      level = info$level,
      part = "total",
      link_residual = "none"
    )),
    error = function(e) NULL
  )
  if (is.null(Sigma_pt)) {
    cli::cli_abort(c(
      "This fit has no {.val {info$level}} tier; {.code {parm}} needs a {.fn latent}, {.fn unique} or {.fn indep} term on the {.val {info$level}} grouping.",
      ">" = "Check which tiers the fit has with {.code extract_Sigma(fit, level = ...)}."
    ))
  }
  invisible(NULL)
}

#' @keywords internal
#' @noRd
.confint_sigma <- function(object, parm, level, method, nsim, seed) {
  if (identical(parm, "Sigma_kernel")) {
    if (method != "wald") {
      cli::cli_abort(c(
        "{.code Sigma_kernel} currently supports Wald intervals only.",
        "i" = "Profile and parametric-bootstrap intervals for named kernel tiers remain unavailable.",
        ">" = "Use {.code method = \"wald\"} for interior fits, and treat the intervals as pointwise first-order approximations."
      ), class = "gllvmTMB_kernel_sigma_interval_unsupported")
    }
    return(.confint_sigma_kernel_wald(object, level))
  }
  .confint_assert_sigma_tier(object, parm)
  if (method == "bootstrap") {
    return(.confint_sigma_bootstrap(object, parm, level, nsim, seed))
  }
  if (method == "wald") {
    return(.confint_sigma_wald(object, parm, level))
  }
  ## profile
  .confint_sigma_profile(object, parm, level, nsim = nsim, seed = seed)
}

## Wald intervals for the reported covariance blocks of named kernel tiers.
## Sigma_kernel is REPORTed by the template, so a finite-difference Jacobian
## propagates the fixed-parameter covariance from sdreport(). At a direct Psi
## boundary we retain the local SE as a diagnostic but withhold the interval:
## the ordinary interior Wald approximation is not justified there.
.gllvmTMB_delta_report_covariance <- function(report_fun, par, cov_fixed) {
  if (
    !is.function(report_fun) ||
      !is.numeric(par) ||
      is.null(names(par)) ||
      !is.matrix(cov_fixed) ||
      nrow(cov_fixed) != length(par) ||
      ncol(cov_fixed) != length(par) ||
      any(!is.finite(cov_fixed))
  ) {
    cli::cli_abort(
      c("A finite report function, parameter vector, and matching covariance matrix are required.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals.")
    )
  }
  estimate <- as.numeric(report_fun(par))
  if (length(estimate) == 0L || any(!is.finite(estimate))) {
    cli::cli_abort(c("The reported target must contain finite values.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."))
  }
  jacobian <- matrix(NA_real_, nrow = length(estimate), ncol = length(par))
  for (j in seq_along(par)) {
    step <- 1e-5 * max(1, abs(par[j]))
    plus <- par
    plus[j] <- plus[j] + step
    if (grepl("^psi_kernel_variance", names(par)[j])) {
      jacobian[, j] <- (as.numeric(report_fun(plus)) - estimate) / step
    } else {
      minus <- par
      minus[j] <- minus[j] - step
      jacobian[, j] <- (as.numeric(report_fun(plus)) -
        as.numeric(report_fun(minus))) /
        (2 * step)
    }
  }
  target_cov <- jacobian %*% ((cov_fixed + t(cov_fixed)) / 2) %*% t(jacobian)
  target_var <- diag(target_cov)
  if (any(!is.finite(target_var)) || any(target_var < -1e-8)) {
    cli::cli_abort(c("Delta-method variance for the reported target is invalid.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."))
  }
  list(
    estimate = estimate,
    jacobian = jacobian,
    covariance = target_cov,
    std.error = sqrt(pmax(target_var, 0))
  )
}

# Repeated TMB block labels need positional alignment on the exact-pair route.
.confint_align_kernel_wald_covariance <- function(object, par_names, covariance, error_class) {
  row_labels <- rownames(covariance)
  col_labels <- colnames(covariance)
  if (anyDuplicated(par_names)) {
    if (identical(as.integer(object$tmb_data$use_exact_pair_marginal), 1L) &&
        identical(names(object$tmb_obj$par), par_names) &&
        identical(row_labels, par_names) && identical(col_labels, par_names)) {
      return(covariance)
    }
  } else if (!anyDuplicated(row_labels) && !anyDuplicated(col_labels) &&
             setequal(row_labels, par_names) && setequal(col_labels, par_names)) {
    return(covariance[par_names, par_names, drop = FALSE])
  }
  cli::cli_abort(
    c("The fixed-parameter covariance labels do not match the fitted parameter vector.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
    class = error_class
  )
}

.confint_sigma_kernel_wald <- function(object, level) {
  if (!identical(as.integer(object$tmb_data$use_exact_pair_marginal), 1L)) {
    cli::cli_abort(
      c(
        "{.code Sigma_kernel} intervals require the exact paired-kernel Gaussian route.",
        ">" = "Fit exactly two named {.fn kernel_latent} tiers with {.code unique = TRUE}, Gaussian responses, and known observation SD zero."
      ),
      class = "gllvmTMB_kernel_sigma_interval_route"
    )
  }
  if (
    is.null(object$sd_report) ||
      is.null(object$opt$par) ||
      is.null(object$tmb_obj$report)
  ) {
    cli::cli_abort(
      c(
        "Wald intervals for {.code Sigma_kernel} need the fit's parameter covariance and TMB report function.",
        ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)}."
      ),
      class = "gllvmTMB_kernel_sigma_interval_no_covariance"
    )
  }
  par <- object$opt$par
  if (!isTRUE(object$sd_report$pdHess)) {
    cli::cli_abort(
      c(
        "Wald intervals for {.code Sigma_kernel} are withheld because the fitted Hessian is not positive definite.",
        ">" = "Inspect the fitted Hessian and convergence diagnostics before requesting Wald intervals.",
        ">" = "Inspect {.fn check_gllvmTMB} and refit with better-supported kernels or more observations."
      ),
      class = "gllvmTMB_kernel_sigma_interval_nonpd_hessian"
    )
  }
  par_names <- names(par)
  if (
    is.null(par_names) ||
      anyNA(par_names) ||
      any(!nzchar(par_names))
  ) {
    cli::cli_abort(
      c("The fitted parameter vector must have nonempty names for named-kernel Wald intervals.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly.")
    )
  }
  cov_fixed <- object$sd_report$cov.fixed
  if (
    !is.matrix(cov_fixed) ||
      nrow(cov_fixed) != length(par) ||
      ncol(cov_fixed) != length(par) ||
      any(!is.finite(cov_fixed))
  ) {
    cli::cli_abort(
      c("The fixed-parameter covariance is unavailable or non-finite for {.code Sigma_kernel} Wald intervals.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
      class = "gllvmTMB_kernel_sigma_interval_bad_covariance"
    )
  }
  cov_fixed <- .confint_align_kernel_wald_covariance(
    object, par_names, cov_fixed,
    "gllvmTMB_kernel_sigma_interval_unmatched_covariance"
  )
  kernel_names <- as.character(object$kernel_levels$name)
  report_targets <- function(p) {
    report <- object$tmb_obj$report(p)
    sigma <- report$Sigma_kernel
    if (length(dim(sigma)) != 3L) {
      cli::cli_abort(c("TMB did not report the named kernel covariance array.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."))
    }
    n_traits <- dim(sigma)[1L]
    n_tiers <- dim(sigma)[3L]
    if (
      dim(sigma)[2L] != n_traits ||
        n_tiers != length(kernel_names)
    ) {
      cli::cli_abort(
        c("Reported kernel covariance dimensions do not match the fit.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals.")
      )
    }
    reported_kernel_names <- dimnames(sigma)[[3L]]
    if (
      !is.null(reported_kernel_names) &&
        !identical(reported_kernel_names, kernel_names)
    ) {
      cli::cli_abort(
        c("The reported kernel order does not match the fitted kernel names.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
        class = "gllvmTMB_kernel_sigma_interval_bad_kernels"
      )
    }
    ij <- which(
      upper.tri(matrix(FALSE, n_traits, n_traits), diag = TRUE),
      arr.ind = TRUE
    )
    values <- unlist(
      lapply(seq_len(n_tiers), function(k) {
        as.numeric(sigma[,, k][ij])
      }),
      use.names = FALSE
    )
    list(values = values, ij = ij, n_traits = n_traits, n_tiers = n_tiers)
  }
  point <- report_targets(par)
  if (length(point$values) == 0L || any(!is.finite(point$values))) {
    cli::cli_abort(
      c("The reported named kernel covariance contains non-finite values.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals.")
    )
  }
  delta <- .gllvmTMB_delta_report_covariance(
    function(p) report_targets(p)$values,
    par,
    cov_fixed
  )
  std_error <- delta$std.error
  n_traits <- point$n_traits
  n_tiers <- point$n_tiers
  psi_indices <- grep("^psi_kernel_variance", par_names)
  if (length(psi_indices) != n_tiers * n_traits) {
    cli::cli_abort(
      c("Kernel Psi parameter labels do not match the reported tiers.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
      class = "gllvmTMB_kernel_sigma_interval_bad_parameters"
    )
  }
  expected_psi_names <- paste0("psi_kernel_variance", seq_len(n_tiers * n_traits))
  if (!identical(par_names[psi_indices], expected_psi_names) &&
      !(identical(as.integer(object$tmb_data$use_exact_pair_marginal), 1L) &&
        identical(par_names[psi_indices], rep("psi_kernel_variance", length(psi_indices))))) {
    cli::cli_abort(
      c("Kernel Psi parameter labels do not follow the TMB tier-major trait order.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
      class = "gllvmTMB_kernel_sigma_interval_bad_parameters"
    )
  }
  psi <- unname(par[psi_indices])
  if (any(!is.finite(psi))) {
    cli::cli_abort(
      c("Kernel Psi variance estimates must be finite for Wald intervals.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
      class = "gllvmTMB_kernel_sigma_interval_bad_parameters"
    )
  }
  if (any(psi < 0)) {
    cli::cli_abort(
      c("The fitted kernel Psi variance vector contains a negative estimate.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
      class = "gllvmTMB_kernel_derived_interval_negative_psi"
    )
  }
  boundary_by_tier <- vapply(
    seq_len(n_tiers),
    function(k) {
      any(psi[((k - 1L) * n_traits + 1L):(k * n_traits)] <= 1e-8)
    },
    logical(1L)
  )
  trait_names <- rownames(object$report$Sigma_kernel[,, 1L])
  if (is.null(trait_names) || length(trait_names) != n_traits) {
    trait_names <- paste0("trait_", seq_len(n_traits))
  }
  z <- stats::qnorm(1 - (1 - level) / 2)
  rows <- vector("list", n_tiers)
  n_entries <- nrow(point$ij)
  for (k in seq_len(n_tiers)) {
    ii <- ((k - 1L) * n_entries + 1L):(k * n_entries)
    ij <- point$ij
    estimate <- point$values[ii]
    se <- std_error[ii]
    lower <- estimate - z * se
    upper <- estimate + z * se
    diagonal <- ij[, 1L] == ij[, 2L]
    lower[diagonal] <- pmax(0, lower[diagonal])
    if (boundary_by_tier[k]) {
      lower[] <- upper[] <- NA_real_
    }
    rows[[k]] <- data.frame(
      kernel = kernel_names[k],
      parameter = paste0(
        "Sigma_kernel[",
        kernel_names[k],
        "][",
        trait_names[ij[, 1L]],
        ",",
        trait_names[ij[, 2L]],
        "]"
      ),
      estimate = estimate,
      std.error = se,
      lower = lower,
      upper = upper,
      method = "wald",
      boundary = boundary_by_tier[k],
      stringsAsFactors = FALSE
    )
  }
  do.call(rbind, rows)
}

.confint_kernel_derived_wald <- function(
  object,
  parm,
  level,
  method,
  row_traits = NULL,
  col_traits = NULL,
  targets = NULL,
  c_hp_component = c("shared", "total")
) {
  component_supplied <- !missing(c_hp_component)
  c_hp_component <- match.arg(c_hp_component)
  if (component_supplied && !identical(parm, "C_HP")) {
    cli::cli_abort(c("\\code{c_hp_component} applies only to \\code{C_HP}.", ">" = "Omit this argument or request {.code parm = \"C_HP\"}."))
  }
  if (!identical(method, "wald")) {
    cli::cli_abort(
      c(
        "{.code {parm}} currently supports Wald intervals only.",
        "i" = "Profile support is limited to direct Psi variances. Bootstrap support is limited to direct Psi variances on complete data.",
        ">" = "Use the default Wald method for an interior fit and report that it is not coverage-calibrated."
      ),
      class = "gllvmTMB_kernel_derived_interval_unsupported"
    )
  }
  if (!identical(as.integer(object$tmb_data$use_exact_pair_marginal), 1L)) {
    cli::cli_abort(
      c(
        "{.code {parm}} intervals require the exact paired-kernel Gaussian route.",
        ">" = "Fit exactly two named {.fn kernel_latent} tiers with {.code unique = TRUE}, Gaussian responses, and known observation SD zero."
      ),
      class = "gllvmTMB_kernel_derived_interval_route"
    )
  }
  if (
    is.null(object$sd_report) ||
      is.null(object$opt$par) ||
      is.null(object$tmb_obj$report)
  ) {
    cli::cli_abort(
      c(
        "Wald intervals for {.code {parm}} need the fit's parameter covariance and TMB report function.",
        ">" = "Refit with {.code control = gllvmTMBcontrol(se = TRUE)}."
      ),
      class = "gllvmTMB_kernel_derived_interval_no_covariance"
    )
  }

  par <- object$opt$par
  par_names <- names(par)
  if (
    !is.numeric(par) ||
      is.null(par_names) ||
      anyNA(par_names) ||
      any(!nzchar(par_names))
  ) {
    cli::cli_abort(
      c("The fitted parameter vector must have nonempty names for kernel-derived Wald intervals.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
      class = "gllvmTMB_kernel_derived_interval_bad_parameters"
    )
  }
  cov_fixed <- object$sd_report$cov.fixed
  if (!isTRUE(object$sd_report$pdHess)) {
    cli::cli_abort(
      c(
        "Wald intervals for {.code {parm}} are withheld because the fitted Hessian is not positive definite.",
        ">" = "Inspect the fitted Hessian and convergence diagnostics before requesting Wald intervals.",
        ">" = "Inspect {.fn check_gllvmTMB} and refit with better-supported kernels or more observations."
      ),
      class = "gllvmTMB_kernel_derived_interval_nonpd_hessian"
    )
  }
  if (
    !is.matrix(cov_fixed) ||
      nrow(cov_fixed) != length(par) ||
      ncol(cov_fixed) != length(par) ||
      any(!is.finite(cov_fixed))
  ) {
    cli::cli_abort(
      c("The fixed-parameter covariance is unavailable or non-finite for {.code {parm}} Wald intervals.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
      class = "gllvmTMB_kernel_derived_interval_bad_covariance"
    )
  }
  cov_fixed <- .confint_align_kernel_wald_covariance(
    object, par_names, cov_fixed,
    "gllvmTMB_kernel_derived_interval_unmatched_covariance"
  )

  kernel_names <- as.character(object$kernel_levels$name)
  kernel_matrices <- object$kernel_matrices
  if (
    length(kernel_names) != 2L ||
      anyNA(kernel_names) ||
      any(!nzchar(kernel_names)) ||
      anyDuplicated(kernel_names) ||
      !is.list(kernel_matrices) ||
      is.null(names(kernel_matrices)) ||
      anyDuplicated(names(kernel_matrices)) ||
      !setequal(names(kernel_matrices), kernel_names)
  ) {
    cli::cli_abort(
      c("The fit must retain two uniquely named raw kernels for kernel-derived intervals.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
      class = "gllvmTMB_kernel_derived_interval_bad_kernels"
    )
  }
  kernel_matrices <- kernel_matrices[kernel_names]
  if (
    !all(vapply(
      kernel_matrices,
      function(K) {
        is.matrix(K) &&
          nrow(K) == ncol(K) &&
          !is.null(rownames(K)) &&
          !is.null(colnames(K)) &&
          !anyDuplicated(rownames(K)) &&
          !anyDuplicated(colnames(K)) &&
          identical(rownames(K), colnames(K)) &&
          all(is.finite(K))
      },
      logical(1)
    ))
  ) {
    cli::cli_abort(
      c("The fitted raw kernel matrices must be finite, square, and identically named by row and column.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
      class = "gllvmTMB_kernel_derived_interval_bad_kernels"
    )
  }

  report_fun <- function(p) {
    report <- object$tmb_obj$report(p)
    sigma <- report$Sigma_kernel
    if (
      length(dim(sigma)) != 3L ||
        dim(sigma)[1L] != dim(sigma)[2L] ||
        dim(sigma)[3L] != length(kernel_names)
    ) {
      cli::cli_abort(c("TMB did not report the named kernel covariance array.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."))
    }
    trait_names <- as.character(object$tmb_data$trait_names)
    fitted_traits <- levels(object$data[[object$trait_col]])
    if (!length(trait_names)) trait_names <- fitted_traits
    if (length(fitted_traits) && !identical(trait_names, fitted_traits)) {
      cli::cli_abort(
        c("The TMB trait labels differ from the fitted trait factor levels.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
        class = "gllvmTMB_kernel_derived_interval_bad_traits"
      )
    }
    reported_traits <- dimnames(sigma)[[1L]]
    reported_traits_col <- dimnames(sigma)[[2L]]
    if (
      length(trait_names) != dim(sigma)[1L] ||
        anyNA(trait_names) ||
        any(!nzchar(trait_names)) ||
        anyDuplicated(trait_names) ||
        (!is.null(reported_traits) &&
          !identical(reported_traits, trait_names)) ||
        (!is.null(reported_traits_col) &&
          !identical(reported_traits_col, trait_names))
    ) {
      cli::cli_abort(
        c("The reported named-kernel covariance axes do not match the fit's trait order.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
        class = "gllvmTMB_kernel_derived_interval_bad_traits"
      )
    }
    array_names <- dimnames(sigma)[[3L]]
    if (!is.null(array_names) && !identical(array_names, kernel_names)) {
      cli::cli_abort(
        c("The reported kernel order does not match the fitted kernel names.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
        class = "gllvmTMB_kernel_derived_interval_bad_kernels"
      )
    }
    dimnames(sigma) <- list(trait_names, trait_names, kernel_names)
    list(sigma = sigma, trait_names = trait_names)
  }
  point_report <- report_fun(par)
  sigma_point <- point_report$sigma
  trait_names <- point_report$trait_names

  psi_indices <- grep("^psi_kernel_variance", par_names)
  n_traits <- length(trait_names)
  if (length(psi_indices) != length(kernel_names) * n_traits) {
    cli::cli_abort(
      c("Kernel Psi parameter labels do not match the reported tiers.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
      class = "gllvmTMB_kernel_derived_interval_bad_parameters"
    )
  }
  expected_psi_names <- paste0(
    "psi_kernel_variance",
    seq_len(length(kernel_names) * n_traits)
  )
  if (!identical(par_names[psi_indices], expected_psi_names) &&
      !(identical(as.integer(object$tmb_data$use_exact_pair_marginal), 1L) &&
        identical(par_names[psi_indices], rep("psi_kernel_variance", length(psi_indices))))) {
    cli::cli_abort(
      c("Kernel Psi parameter labels do not follow the TMB tier-major trait order.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
      class = "gllvmTMB_kernel_derived_interval_bad_parameters"
    )
  }
  psi <- unname(par[psi_indices])
  if (any(!is.finite(psi))) {
    cli::cli_abort(
      c("Kernel Psi variance estimates must be finite for Wald intervals.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
      class = "gllvmTMB_kernel_derived_interval_bad_parameters"
    )
  }
  if (any(psi < 0)) {
    cli::cli_abort(
      c("The fitted kernel Psi variance vector contains a negative estimate.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
      class = "gllvmTMB_kernel_derived_interval_negative_psi"
    )
  }
  boundary_by_kernel <- vapply(
    seq_along(kernel_names),
    function(k) {
      idx <- psi_indices[((k - 1L) * n_traits + 1L):(k * n_traits)]
      any(par[idx] <= 1e-8)
    },
    logical(1)
  )

  if (parm %in% c("Psi_kernel", "Psi_sd_kernel")) {
    psi_var <- diag(cov_fixed)[psi_indices]
    if (any(!is.finite(psi_var)) || any(psi_var < -1e-8)) {
      cli::cli_abort(
        c("The fixed-parameter covariance has an invalid variance for a kernel Psi estimate.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
        class = "gllvmTMB_kernel_derived_interval_bad_covariance"
      )
    }
    boundary <- psi <= 1e-8
    is_sd <- identical(parm, "Psi_sd_kernel")
    estimate <- if (is_sd) sqrt(psi) else psi
    std_error <- rep(NA_real_, length(psi))
    regular <- which(!boundary)
    std_error[regular] <- sqrt(pmax(psi_var[regular], 0))
    if (is_sd) {
      std_error[regular] <- std_error[regular] / (2 * sqrt(psi[regular]))
    }
    z <- stats::qnorm(1 - (1 - level) / 2)
    lower <- pmax(estimate - z * std_error, 0)
    upper <- estimate + z * std_error
    lower[boundary] <- upper[boundary] <- NA_real_
    tier <- rep(kernel_names, each = n_traits)
    trait <- rep(trait_names, times = length(kernel_names))
    return(data.frame(
      kernel = tier,
      trait = trait,
      parameter = paste0(parm, "[", tier, ",", trait, "]"),
      estimate = estimate,
      std.error = std_error,
      lower = lower,
      upper = upper,
      method = "wald",
      boundary = boundary,
      stringsAsFactors = FALSE
    ))
  }

  if (identical(parm, "Sigma_shared_kernel")) {
    if (!is.null(row_traits) || !is.null(col_traits) || !is.null(targets)) {
      cli::cli_abort(
        c("{.code Sigma_shared_kernel} does not take trait or species-pair selectors.", ">" = "Check the requested pairs against the fitted kernel rows and trait levels."),
        class = "gllvmTMB_kernel_derived_interval_bad_target"
      )
    }
    lambda_targets <- function(p) {
      report <- object$tmb_obj$report(p)
      lambda <- report$Lambda_kernel
      ranks <- as.integer(object$tmb_data$kernel_rank)
      if (
        length(dim(lambda)) != 3L ||
          dim(lambda)[1L] != n_traits ||
          dim(lambda)[2L] < 1L ||
          dim(lambda)[3L] != length(kernel_names) ||
          length(ranks) != length(kernel_names) ||
          anyNA(ranks) ||
          any(ranks < 1L) ||
          any(ranks > dim(lambda)[2L])
      ) {
        cli::cli_abort(
          c("The reported named-kernel loading array does not match the fitted traits, ranks, and tiers.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
          class = "gllvmTMB_kernel_derived_interval_bad_loadings"
        )
      }
      lambda_traits <- dimnames(lambda)[[1L]]
      lambda_kernels <- dimnames(lambda)[[3L]]
      if (
        (!is.null(lambda_traits) && !identical(lambda_traits, trait_names)) ||
          (!is.null(lambda_kernels) && !identical(lambda_kernels, kernel_names))
      ) {
        cli::cli_abort(
          c("The reported named-kernel loading axes do not match the fitted trait and kernel order.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
          class = "gllvmTMB_kernel_derived_interval_bad_loadings"
        )
      }
      ij <- which(
        upper.tri(matrix(FALSE, n_traits, n_traits), diag = TRUE),
        arr.ind = TRUE
      )
      shared <- lapply(seq_along(kernel_names), function(k) {
        tcrossprod(lambda[, seq_len(ranks[k]), k, drop = FALSE][,, 1L])
      })
      values <- unlist(lapply(shared, function(s) {
        as.numeric(s[ij])
      }), use.names = FALSE)
      list(values = values, ij = ij)
    }
    point <- lambda_targets(par)
    if (!length(point$values) || any(!is.finite(point$values))) {
      cli::cli_abort(
        c("The reported shared named-kernel covariance contains non-finite values.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
        class = "gllvmTMB_kernel_derived_interval_bad_loadings"
      )
    }
    delta <- .gllvmTMB_delta_report_covariance(
      function(p) lambda_targets(p)$values,
      par,
      cov_fixed
    )
    z <- stats::qnorm(1 - (1 - level) / 2)
    n_entries <- nrow(point$ij)
    rows <- lapply(seq_along(kernel_names), function(k) {
      idx <- ((k - 1L) * n_entries + 1L):(k * n_entries)
      ij <- point$ij
      estimate <- point$values[idx]
      se <- delta$std.error[idx]
      lower <- estimate - z * se
      upper <- estimate + z * se
      diagonal <- ij[, 1L] == ij[, 2L]
      lower[diagonal] <- pmax(lower[diagonal], 0)
      boundary <- boundary_by_kernel[k]
      if (boundary) lower[] <- upper[] <- NA_real_
      data.frame(
        kernel = kernel_names[k],
        parameter = paste0(
          "Sigma_shared_kernel[", kernel_names[k], "][",
          trait_names[ij[, 1L]], ",", trait_names[ij[, 2L]], "]"
        ),
        estimate = estimate,
        std.error = se,
        lower = lower,
        upper = upper,
        method = "wald",
        boundary = boundary,
        stringsAsFactors = FALSE
      )
    })
    return(do.call(rbind, rows))
  }

  if (identical(parm, "Gamma_kernel")) {
    if (
      !is.null(targets) ||
        is.null(row_traits) ||
        is.null(col_traits) ||
        !is.character(row_traits) ||
        !length(row_traits) ||
        !is.character(col_traits) ||
        !length(col_traits) ||
        anyNA(row_traits) ||
        anyNA(col_traits) ||
        any(!nzchar(row_traits)) ||
        any(!nzchar(col_traits)) ||
        anyDuplicated(row_traits) ||
        anyDuplicated(col_traits) ||
        any(!row_traits %in% trait_names) ||
        any(!col_traits %in% trait_names)
    ) {
      cli::cli_abort(
        c("{.code Gamma_kernel} requires valid, uniquely named {.arg row_traits} and {.arg col_traits}.", ">" = "Supply distinct names from the fitted trait levels."),
        class = "gllvmTMB_kernel_derived_interval_bad_traits"
      )
    }
    pairs <- expand.grid(
      row_trait = row_traits,
      col_trait = col_traits,
      KEEP.OUT.ATTRS = FALSE,
      stringsAsFactors = FALSE
    )
    meta <- do.call(
      rbind,
      lapply(kernel_names, function(kernel) {
        data.frame(kernel = kernel, pairs, stringsAsFactors = FALSE)
      })
    )
    target_fun <- function(p) {
      sigma <- report_fun(p)$sigma
      unlist(
        lapply(seq_along(kernel_names), function(k) {
          as.vector(sigma[
            match(row_traits, trait_names),
            match(col_traits, trait_names),
            k,
            drop = FALSE
          ])
        }),
        use.names = FALSE
      )
    }
    boundary <- rep(boundary_by_kernel, each = nrow(pairs))
    meta$parameter <- paste0(
      "Gamma_kernel[",
      meta$kernel,
      "][",
      meta$row_trait,
      ",",
      meta$col_trait,
      "]"
    )
  } else {
    required <- c("row_level", "col_level", "row_trait", "col_trait")
    valid_targets <- is.data.frame(targets) &&
      nrow(targets) > 0L &&
      all(required %in% names(targets)) &&
      is.null(row_traits) &&
      is.null(col_traits)
    if (!valid_targets) {
      cli::cli_abort(
        c("{.code C_HP} requires a non-empty {.arg targets} data frame with row_level, col_level, row_trait, and col_trait.", ">" = "Check the requested pairs against the fitted kernel rows and trait levels."),
        class = "gllvmTMB_kernel_derived_interval_bad_targets"
      )
    }
    meta <- targets[, required, drop = FALSE]
    for (nm in required) {
      meta[[nm]] <- as.character(meta[[nm]])
    }
    target_key <- do.call(paste, c(unname(meta), sep = "\r"))
    if (
      anyNA(meta) ||
        any(vapply(meta, function(x) any(!nzchar(x)), logical(1))) ||
        anyDuplicated(target_key)
    ) {
      cli::cli_abort(
        c("{.arg targets} must contain unique, non-missing species-trait pairs.", ">" = "Check the requested pairs against the fitted kernel rows and trait levels."),
        class = "gllvmTMB_kernel_derived_interval_bad_targets"
      )
    }
    if (any(meta$row_level == meta$col_level &
            meta$row_trait == meta$col_trait)) {
      cli::cli_abort(
        paste0("Same-unit, same-trait C_HP targets are within-record marginal ",
          "variances, formed by the kernel-diagonal-weighted sum ",
          "of tier-specific Sigma variances."),
        class = "gllvmTMB_kernel_derived_interval_bad_targets"
      )
    }
    for (kernel in kernel_names) {
      K <- kernel_matrices[[kernel]]
      if (
        any(!meta$row_level %in% rownames(K)) ||
          any(!meta$col_level %in% colnames(K))
      ) {
        cli::cli_abort(
          c("A selected C_HP species is absent from a named raw kernel.", ">" = "Check the requested pairs against the fitted kernel rows and trait levels."),
          class = "gllvmTMB_kernel_derived_interval_bad_targets"
        )
      }
    }
    if (
      any(!meta$row_trait %in% trait_names) ||
        any(!meta$col_trait %in% trait_names)
    ) {
      cli::cli_abort(
        c("A selected C_HP trait is absent from the fitted kernel covariance.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
        class = "gllvmTMB_kernel_derived_interval_bad_targets"
      )
    }
    target_fun <- function(p) {
      if (c_hp_component == "shared") {
        report <- object$tmb_obj$report(p)
        lambda <- report$Lambda_kernel
        ranks <- as.integer(object$tmb_data$kernel_rank)
        if (length(dim(lambda)) != 3L || dim(lambda)[1L] != n_traits ||
            dim(lambda)[2L] < 1L || dim(lambda)[3L] != length(kernel_names) ||
            length(ranks) != length(kernel_names) || anyNA(ranks) ||
            any(ranks < 1L) || any(ranks > dim(lambda)[2L]) ||
            any(!is.finite(lambda))) {
          cli::cli_abort(
            c("Reported Lambda array is invalid for shared C_HP covariance.", ">" = "Inspect the fitted covariance and convergence diagnostics before requesting intervals."),
            class = "gllvmTMB_kernel_derived_interval_bad_loadings"
          )
        }
        lambda_traits <- dimnames(lambda)[[1L]]
        lambda_kernels <- dimnames(lambda)[[3L]]
        if ((!is.null(lambda_traits) && !identical(lambda_traits, trait_names)) ||
            (!is.null(lambda_kernels) && !identical(lambda_kernels, kernel_names))) {
          cli::cli_abort(
            c("Reported Lambda axes do not match the fitted trait and kernel order.", ">" = "Refit the exact paired Gaussian model with standard errors enabled and use the returned fit directly."),
            class = "gllvmTMB_kernel_derived_interval_bad_loadings"
          )
        }
        sigma <- array(0, c(n_traits, n_traits, length(kernel_names)),
                       dimnames = list(trait_names, trait_names, kernel_names))
        for (k in seq_along(kernel_names)) {
          loading <- lambda[, seq_len(ranks[k]), k, drop = FALSE][, , 1L]
          sigma[, , k] <- tcrossprod(loading)
        }
      } else {
        sigma <- report_fun(p)$sigma
      }
      vapply(
        seq_len(nrow(meta)),
        function(i) {
          sum(vapply(
            seq_along(kernel_names),
            function(k) {
              kernel <- kernel_names[k]
              K <- kernel_matrices[[kernel]]
              K[meta$row_level[i], meta$col_level[i]] *
                sigma[meta$row_trait[i], meta$col_trait[i], k]
            },
            numeric(1)
          ))
        },
        numeric(1)
      )
    }
    boundary <- vapply(
      seq_len(nrow(meta)),
      function(i) {
        contributes <- vapply(
          seq_along(kernel_names),
          function(k) {
            kernel <- kernel_names[k]
            K <- kernel_matrices[[kernel]]
            K[meta$row_level[i], meta$col_level[i]] != 0
          },
          logical(1)
        )
        any(boundary_by_kernel & contributes)
      },
      logical(1)
    )
    meta$c_hp_component <- c_hp_component
    meta$parameter <- paste0(
      "C_HP[",
      meta$row_level,
      ",",
      meta$row_trait,
      ";",
      meta$col_level,
      ",",
      meta$col_trait,
      "]"
    )
  }

  delta <- .gllvmTMB_delta_report_covariance(target_fun, par, cov_fixed)
  z <- stats::qnorm(1 - (1 - level) / 2)
  lower <- delta$estimate - z * delta$std.error
  upper <- delta$estimate + z * delta$std.error
  lower[boundary] <- upper[boundary] <- NA_real_
  out <- cbind(
    meta,
    data.frame(
      estimate = delta$estimate,
      std.error = delta$std.error,
      lower = lower,
      upper = upper,
      method = "wald",
      boundary = boundary,
      stringsAsFactors = FALSE
    )
  )
  out
}
#' @keywords internal
#' @noRd
.confint_sigma_bootstrap <- function(object, parm, level, nsim, seed) {
  info <- .sigma_parm_info(parm)
  lvl <- info$internal
  if (info$level %in% c("cluster", "cluster2")) {
    cli::cli_abort(c(
      "{.code confint(..., parm = {.val {parm}}, method = \"bootstrap\")} is not wired for diagonal cluster Sigma tiers.",
      "i" = "Use {.code method = \"profile\"} or {.code method = \"wald\"} for diagonal variance entries.",
      ">" = "A simulate-refit bootstrap for {.code Sigma_cluster} / {.code Sigma_cluster2} needs a separate calibration gate."
    ))
  }

  boot <- .with_bootstrap_count_arg("nsim", bootstrap_Sigma(
    fit = object,
    n_boot = as.integer(nsim),
    level = info$level,
    what = "Sigma",
    conf = level,
    seed = seed,
    progress = FALSE
  ))

  key_pt <- info$key
  pe <- boot$point_est[[key_pt]]
  lo <- boot$ci_lower[[key_pt]]
  hi <- boot$ci_upper[[key_pt]]

  if (is.null(pe)) {
    cli::cli_abort(c(
      "No {.val {parm}} found in the bootstrap output.",
      "i" = "Check that this covariance tier is present in the fit."
    ))
  }

  if (isTRUE(info$phy)) {
    tr_nms <- rownames(pe)
    if (is.null(tr_nms)) {
      tr_nms <- paste0("trait_", seq_len(nrow(pe)))
    }
    return(data.frame(
      parameter = paste0("sigma_phy[", tr_nms, "]"),
      estimate = sqrt(diag(pe)),
      lower = sqrt(diag(lo)),
      upper = sqrt(diag(hi)),
      method = "bootstrap",
      stringsAsFactors = FALSE,
      row.names = NULL
    ))
  }

  n <- nrow(pe)
  tr_nms <- rownames(pe)
  if (is.null(tr_nms)) {
    tr_nms <- paste0("trait_", seq_len(n))
  }
  idx <- which(upper.tri(pe, diag = TRUE), arr.ind = TRUE)
  data.frame(
    parameter = paste0(
      info$display,
      "[",
      tr_nms[idx[, 1L]],
      ",",
      tr_nms[idx[, 2L]],
      "]"
    ),
    estimate = pe[idx],
    lower = lo[idx],
    upper = hi[idx],
    method = "bootstrap",
    stringsAsFactors = FALSE,
    row.names = NULL
  )
}

#' @keywords internal
#' @noRd
.confint_sigma_wald <- function(object, parm, level) {
  ## Wald on Sigma: use sd_report covariance of theta_diag_<tier> +
  ## theta_rr_<tier> entries combined; for now fall back to the
  ## point-estimate diagonal and SE on diagonal-only entries.
  info <- .sigma_parm_info(parm)
  lvl <- info$internal
  Sigma_pt <- suppressMessages(extract_Sigma(
    object,
    level = info$level,
    part = "total",
    link_residual = "none"
  ))
  if (is.null(Sigma_pt)) {
    cli::cli_abort("No tier {.val {lvl}} in fit.")
  }
  pe <- Sigma_pt$Sigma
  tr_nms <- rownames(pe)
  if (is.null(tr_nms)) {
    tr_nms <- paste0("trait_", seq_len(nrow(pe)))
  }

  if (isTRUE(info$phy)) {
    ## Per-trait SDs: profile is direct on log_sd_phy_diag
    ix <- which(names(object$opt$par) == "log_sd_phy_diag")
    if (length(ix) == 0L) {
      cli::cli_abort(
        "Sigma_phy Wald CIs require {.code log_sd_phy_diag} in opt$par."
      )
    }
    se <- sqrt(diag(object$sd_report$cov.fixed))[ix]
    z <- stats::qnorm(1 - (1 - level) / 2)
    log_sd <- as.numeric(object$opt$par[ix])
    return(data.frame(
      parameter = paste0("sigma_phy[", tr_nms, "]"),
      estimate = exp(log_sd),
      lower = exp(log_sd - z * se),
      upper = exp(log_sd + z * se),
      method = "wald",
      stringsAsFactors = FALSE,
      row.names = NULL
    ))
  }

  ## Generic Sigma matrix Wald path: only pure-diagonal tiers get SE'd.
  ## When a reduced-rank latent component is present, the displayed
  ## diagonal is total variance, Lambda Lambda' + Psi. The theta_diag_*
  ## parameter is only the Psi part, so a theta_diag Wald interval would
  ## be an interval for the wrong estimand.
  idx <- which(upper.tri(pe, diag = TRUE), arr.ind = TRUE)
  out <- data.frame(
    parameter = paste0(
      info$display,
      "[",
      tr_nms[idx[, 1L]],
      ",",
      tr_nms[idx[, 2L]],
      "]"
    ),
    estimate = pe[idx],
    lower = NA_real_,
    upper = NA_real_,
    method = "wald",
    stringsAsFactors = FALSE,
    row.names = NULL
  )
  ## Fill diagonal entries only
  diag_rows <- which(idx[, 1L] == idx[, 2L])
  rr_used <- .sigma_info_rr_used(object, info)
  diag_used <- .sigma_info_diag_used(object, info)
  if (rr_used || !diag_used) {
    if (rr_used) {
      tier <- .sigma_rr_tier_label(object, info)
      ## profile_ci_total_variance() needs a unique-variance part on the tier,
      ## which dep() and latent(unique = FALSE) do not have.
      advice <- if (diag_used) {
        c(
          "i" = "The only standard error available covers the unique-variance part, not the total.",
          ">" = "Use {.code method = \"bootstrap\"}, or for the diagonal {.code profile_ci_total_variance(fit, tier = {.val {info$level}})}."
        )
      } else {
        c(">" = "Use {.code method = \"bootstrap\"}.")
      }
      cli::cli_inform(c(
        "Wald intervals are not available for {.val {info$display}} on a {.fn {tier}} tier; {.field lower} and {.field upper} are {.code NA}.",
        advice
      ))
    }
    return(out)
  }
  ## On the log-SD scale of diag_<tier>, get the SE; transform back to var
  ix_diag <- which(names(object$opt$par) == .sigma_info_diag_param(info))
  if (length(ix_diag) >= length(diag_rows) && !is.null(object$sd_report)) {
    se_vec <- tryCatch(
      sqrt(diag(object$sd_report$cov.fixed))[ix_diag],
      error = function(e) NULL
    )
    if (!is.null(se_vec) && length(se_vec) == nrow(pe)) {
      log_sd <- as.numeric(object$opt$par[ix_diag])
      z <- stats::qnorm(1 - (1 - level) / 2)
      var_lo <- exp(2 * (log_sd - z * se_vec))
      var_hi <- exp(2 * (log_sd + z * se_vec))
      out$lower[diag_rows] <- var_lo
      out$upper[diag_rows] <- var_hi
    }
  }
  .mark_structural_sigma_zeros(out, idx)
}

#' @keywords internal
#' @noRd
.confint_sigma_profile <- function(object, parm, level, nsim, seed) {
  ## Profile path on Sigma matrices.
  ##
  ## For sigma_phy (per-trait SDs from log_sd_phy_diag), TMB::tmbprofile()
  ## is direct -- one parameter per trait.
  ##
  ## For Sigma_unit / Sigma_unit_obs / Sigma_cluster / Sigma_cluster2 with
  ## only diag_<tier> (no latent), profile on theta_diag_<tier> gives per-trait
  ## variance; off-diagonals are zero by construction. This is the cleanest
  ## profile case.
  ##
  ## For Sigma_unit / Sigma_unit_obs with latent + diag, the total Sigma_t,t and
  ## off-diagonals are non-linear functions of multiple parameters
  ## (Lambda * Lambda^T + S_t), with rotation indeterminacy in Lambda.
  ## Profile via fix-and-refit is theoretically possible but unstable in
  ## practice (the rotation-equivalent class of Lambda is dense). We
  ## emit a clear advisory and fall back to bootstrap.
  info <- .sigma_parm_info(parm)
  lvl <- info$internal
  Sigma_pt <- suppressMessages(extract_Sigma(
    object,
    level = info$level,
    part = "total",
    link_residual = "none"
  ))
  if (is.null(Sigma_pt)) {
    cli::cli_abort("No tier {.val {lvl}} in fit.")
  }
  pe <- Sigma_pt$Sigma
  tr_nms <- rownames(pe)
  if (is.null(tr_nms)) {
    tr_nms <- paste0("trait_", seq_len(nrow(pe)))
  }

  if (isTRUE(info$phy)) {
    ## Per-trait SDs: profile is direct on log_sd_phy_diag
    df_log <- .tmbprofile_block(
      object,
      "log_sd_phy_diag",
      level = level,
      transform = exp,
      labels = paste0("sigma_phy[", tr_nms, "]")
    )
    if (is.null(df_log)) {
      cli::cli_inform(
        "No {.code log_sd_phy_diag} in opt$par; falling back to Wald for sigma_phy."
      )
      return(.confint_sigma_wald(object, parm, level))
    }
    return(df_log)
  }

  ## For diagonal-only tiers: profile diagonal on theta_diag_<tier> when that
  ## gives the full diagonal (no rr at this tier).
  rr_used <- .sigma_info_rr_used(object, info)
  diag_used <- .sigma_info_diag_used(object, info)
  idx <- which(upper.tri(pe, diag = TRUE), arr.ind = TRUE)

  if (!rr_used && diag_used) {
    ## Pure diag tier: per-trait variance is identifiable and direct profile
    diag_block <- .tmbprofile_block(
      object,
      .sigma_info_diag_param(info),
      level = level,
      transform = function(x) exp(2 * x)
    )
    out <- data.frame(
      parameter = paste0(
        info$display,
        "[",
        tr_nms[idx[, 1L]],
        ",",
        tr_nms[idx[, 2L]],
        "]"
      ),
      estimate = pe[idx],
      lower = NA_real_,
      upper = NA_real_,
      method = "profile",
      stringsAsFactors = FALSE,
      row.names = NULL
    )
    diag_rows <- which(idx[, 1L] == idx[, 2L])
    if (
      !is.null(diag_block) && length(diag_block$estimate) == length(diag_rows)
    ) {
      out$lower[diag_rows] <- diag_block$lower
      out$upper[diag_rows] <- diag_block$upper
    }
    ## Off-diagonals are fixed zero by construction in pure-diag tiers.
    return(.mark_structural_sigma_zeros(out, idx))
  }

  ## rr present (with or without diag): full Sigma is rotation-equivalent
  ## under Lambda. Fall back to bootstrap with a clear advisory.
  cli::cli_inform(c(
    "Profile CIs on {parm} entries when {.code latent()} is present require fix-and-refit on a non-linear function of multiple rotation-equivalent parameters and are unstable.",
    "i" = "Falling back to {.code method = \"bootstrap\"}; pass {.code nsim} to control replicate count.",
    "!" = "The bootstrap fallback is {.strong not coverage-calibrated} for this target. It returns bounds, which is not evidence of nominal repeated-sampling coverage; treat them as exploratory."
  ))
  ## Reuse the bootstrap path with the caller's controls.
  return(.confint_sigma_bootstrap(
    object,
    parm,
    level,
    nsim = nsim,
    seed = seed
  ))
}

## ---- Profile / Wald on fixed effects -------------------------------------

#' @keywords internal
#' @noRd
.confint_assert_ml_fixef_profile <- function(object) {
  if (isTRUE(object$REML)) {
    cli::cli_abort(c(
      "Profile confidence intervals for fixed effects are not available for REML fits.",
      "i" = "Use {.code method = \"wald\"} for REML fixed effects, or refit with {.code REML = FALSE} for ML profiling."
    ))
  }
}

#' @keywords internal
#' @noRd
.confint_fixef_profile <- function(object, level, rows = NULL) {
  .confint_assert_ml_fixef_profile(object)
  ## Loop over b_fix entries via tmbprofile, label as the fixed-effect
  ## term names from $X_fix_names. `rows` (row positions of the tidy fixed
  ## table) limits profiling to the requested terms; other rows get NA.
  ix <- which(names(object$opt$par) == "b_fix")
  bfix <- .gllvmTMB_b_fix_table(object)
  td <- tidy(object, "fixed", conf.int = FALSE)
  if (length(ix) == 0L) {
    ## No fixed effects -- return empty
    td$conf.low <- NA_real_
    td$conf.high <- NA_real_
    return(td)
  }
  k_of_row <- .gllvmTMB_b_fix_profile_which(object)
  if (length(k_of_row) != nrow(td)) {
    td$conf.low <- NA_real_
    td$conf.high <- NA_real_
    return(td)
  }
  n_free <- sum(.gllvmTMB_xcoef_status(object) != "fixed")
  if (n_free > 0L && length(ix) != n_free) {
    cli::cli_warn(c(
      "Profile fixed-effect intervals skipped: could not align {.field b_fix} entries in {.code opt$par} with free fixed-effect columns.",
      "i" = "Expected {n_free} free coefficient{?s}; found {length(ix)} in {.code opt$par}.",
      ">" = "Use {.code confint(fit, method = \"wald\")} for Wald limits that follow {.fn vcov}."
    ), class = "gllvmTMB_confint_b_fix_alignment")
    td$conf.low <- NA_real_
    td$conf.high <- NA_real_
    return(td)
  }
  if (anyNA(k_of_row) && any(!is.na(k_of_row))) {
    cli::cli_warn(c(
      "Profile intervals for mapped-out fixed-effect columns are omitted ({.field conf.low}/{.field conf.high} = {.code NA}).",
      "i" = "Wald intervals from {.fn vcov} remain available via {.code method = \"wald\"}."
    ), class = "gllvmTMB_confint_b_fix_alignment")
  }
  want <- if (is.null(rows)) seq_len(nrow(td)) else unique(rows)
  want <- want[!is.na(k_of_row[want])]
  .profile_warn_nonpd_hessian(object)
  td$conf.low <- NA_real_
  td$conf.high <- NA_real_
  ## How each bound ended, for the warning `confint()` gives on `NA` limits.
  td$profile_lower_status <- NA_character_
  td$profile_upper_status <- NA_character_
  for (r in want) {
    prof <- .profile_with_bound_status(tmbprofile_wrapper(
      object,
      name = "b_fix",
      which = k_of_row[[r]],
      level = level
    ))
    res <- prof$value
    td$conf.low[r] <- unname(res["lower"])
    td$conf.high[r] <- unname(res["upper"])
    td$profile_lower_status[r] <- prof$status[["lower"]]
    td$profile_upper_status[r] <- prof$status[["upper"]]
  }
  td
}

## Internal helper: coerce selector-token components to integers, returning
## NA (not a truncated value) for anything that is not a whole number. A bare
## as.integer("1.9") silently truncates to 1, which would make a typo such as
## "Lambda:1.9,1" select Lambda[1, 1].
.confint_whole_index <- function(x) {
  v <- suppressWarnings(as.numeric(trimws(x)))
  ok <- is.finite(v) & v == trunc(v) & abs(v) <= .Machine$integer.max
  out <- rep(NA_integer_, length(v))
  out[ok] <- as.integer(v[ok])
  out
}
