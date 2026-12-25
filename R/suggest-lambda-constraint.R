## Helper that produces a default `lambda_constraint` matrix to fix the
## rotational ambiguity of the reduced-rank loadings Lambda. The implied
## covariance Lambda Lambda^T is identifiable; Lambda alone is not. Users
## then pass the returned matrix to `gllvmTMB(..., lambda_constraint = ...)`.

## Refit formula for `profile_retention`: the stored covstructs use the
## internal `rr` / `diag` keywords, whose re-parse emits "deprecated alias"
## notes the user never caused (#1587). Rewrite them through the current
## keywords without changing the model:
##   * `rr` + the auto-added Psi (`.auto_unique`) on one grouping -> `latent(d)`;
##   * `rr` with no `diag` on its grouping -> `latent(d, unique = FALSE)`;
##   * a lone `diag` -> `indep()`.
## The parser-added `lhs_form = "intercept_only"` tag is dropped on rewritten
## terms (`latent()` / `indep()` reject it and it is re-derived on parse); a
## term with any other `lhs_form` is left as stored. Anything else (e.g. an explicit user `rr` + `diag` pair, which `latent()`
## cannot express) is left as stored.
.slc_name <- function(x) {
  is.character(x) && is.null(dim(x)) && length(x) == 1L &&
    !is.na(x) && nzchar(trimws(x))
}

.slc_dimension <- function(x, name) {
  if (!is.numeric(x) || !is.null(dim(x)) || length(x) != 1L ||
      !is.finite(x) || x < 1 || x > .Machine$integer.max || x != floor(x)) {
    rlang::abort(c(
      sprintf("`%s` must be a single positive integer.", name),
      ">" = "Check the fitted trait count and latent rank, or specify a positive integer d in latent()."
    ))
  }
  as.integer(x)
}

.slc_methods <- function(methods, scalar = FALSE) {
  allowed <- c("lower_triangular", "pin_top_one", "none", "varimax_threshold",
               "wald_retention", "profile_retention")
  if (!is.character(methods) || !is.null(dim(methods)) || !length(methods) ||
      (scalar && length(methods) != 1L)) {
    rlang::abort(c(
      if (scalar) "`method` must be a single convention name." else
        "`methods` must be a non-empty character vector.",
      ">" = paste("Choose from", paste(allowed, collapse = ", "), ".")
    ))
  }
  bad <- setdiff(methods, allowed)
  if (length(bad)) {
    rlang::abort(c(
      "`methods` contains unsupported convention values.",
      ">" = sprintf("Replace %s with a choice from: %s.",
                    paste(bad, collapse = ", "), paste(allowed, collapse = ", "))
    ))
  }
  invisible(methods)
}

.slc_choice <- function(x, choices, name) {
  ## Preserve match.arg()'s NULL and full-default-vector fallbacks.
  if (is.null(x) || identical(x, choices)) return(choices[[1L]])
  if (!.slc_name(x) || is.na(pmatch(x, choices))) {
    rlang::abort(c(
      sprintf("'%s' should be one of %s.", name, paste(dQuote(choices), collapse = ", ")),
      ">" = sprintf("Supply one unambiguous %s name, for example '%s'.", name, choices[1L])
    ))
  }
  match.arg(x, choices)
}

.slc_retention_controls <- function(methods, threshold, retention_prob) {
  if (any(methods %in% c("varimax_threshold", "wald_retention")) &&
      (!is.numeric(threshold) || !is.null(dim(threshold)) || length(threshold) != 1L ||
       !is.finite(threshold) || threshold < 0 || threshold >= 1)) {
    rlang::abort(c(
      "`threshold` must be one finite number in [0, 1) for standardised-loading retention.",
      ">" = "Supply a numeric salience threshold such as 0.30; zero is allowed."
    ))
  }
  if (any(methods %in% c("wald_retention", "profile_retention")) &&
      (!is.numeric(retention_prob) || !is.null(dim(retention_prob)) ||
       length(retention_prob) != 1L || !is.finite(retention_prob) ||
       retention_prob <= 0 || retention_prob >= 1)) {
    rlang::abort(c(
      "`retention_prob` must be one finite number in (0, 1).",
      ">" = "Supply a probability strictly between zero and one, such as 0.90."
    ))
  }
  invisible(NULL)
}

.slc_refit_formula <- function(fit) {
  if (!is.list(fit) || !inherits(fit[["formula"]], "formula") ||
      !is.list(fit[["covstructs"]]) || !length(fit[["covstructs"]]) ||
      !all(vapply(fit[["covstructs"]], function(cs) {
        is.list(cs) && .slc_name(cs[["kind"]]) && !is.null(cs[["group"]]) &&
          (is.null(cs[["extra"]]) || is.list(cs[["extra"]]))
      }, logical(1L)))) {
    rlang::abort(c(
      "The fit lacks a valid formula or covariance-structure metadata for refitting.",
      ">" = "Use the original multivariate fit with its formula, grouping terms, and covariance structures intact."
    ))
  }
  cs_all <- fit$covstructs
  grp <- vapply(cs_all, function(cs) paste(deparse(cs$group), collapse = ""), "")
  kind <- vapply(cs_all, function(cs) cs$kind, "")
  auto <- vapply(cs_all, function(cs) isTRUE(cs$extra$.auto_unique), logical(1))
  keep <- rep(TRUE, length(cs_all))
  plain <- function(cs) {
    is.null(cs$extra$lhs_form) || identical(cs$extra$lhs_form, "intercept_only")
  }
  for (i in seq_along(cs_all)) {
    cs <- cs_all[[i]]
    if (!plain(cs)) {
      next
    }
    if (kind[i] == "rr" && !any(startsWith(names(cs$extra), "."))) {
      partner <- which(kind == "diag" & grp == grp[i])
      if (length(partner) == 0L) {
        cs$extra$unique <- FALSE
        cs$kind <- "latent"
      } else if (all(auto[partner]) && all(vapply(cs_all[partner], plain, TRUE))) {
        cs$kind <- "latent"
        keep[partner] <- FALSE
      }
    } else if (
      kind[i] == "diag" && !auto[i] && !any(kind == "rr" & grp == grp[i])
    ) {
      cs$kind <- "indep"
    }
    if (cs$kind %in% c("latent", "indep")) {
      cs$extra$lhs_form <- NULL
    }
    cs_all[[i]] <- cs
  }
  fit$covstructs <- cs_all[keep]
  .reconstruct_multi_formula(fit)
}

#' Suggest a `lambda_constraint` matrix for a reduced-rank fit
#'
#' Produces a default constraint matrix `M` for the reduced-rank loadings
#' Lambda in a fit returned by [gllvmTMB()] or in a formula-data pair that will
#' be passed to [gllvmTMB()]. The matrix is returned in the format expected by
#' the `lambda_constraint` argument: `NA` in free entries, numeric values in
#' pinned entries. This function supplies an identification convention -- an
#' orientation/scale scaffold that resolves rotational ambiguity -- and does
#' not discover biological factor structure; a low or pinned loading is a
#' constraint choice or a result to interpret, not by itself grounds to
#' exclude a trait.
#'
#' @param fit_or_formula Either a fitted multivariate model returned by
#'   [gllvmTMB()] or a formula. If a formula, `data` must also be supplied.
#' @param data A data frame. Required when `fit_or_formula` is a formula;
#'   ignored when it is a fit.
#' @param level Which loading matrix to constrain: `"unit"` (between-unit,
#'   default) or `"unit_obs"` (within-unit). Deprecated aliases `"B"` and
#'   `"W"` are still accepted with a warning.
#' @param convention One of:
#'   \describe{
#'     \item{`"lower_triangular"` (default)}{Pin every upper-triangular
#'       entry to 0, i.e. `M[i, j] = 0` for `j > i`. Removes the
#'       rotational ambiguity completely. Pins `K(K-1)/2` entries.}
#'     \item{`"pin_top_one"`}{Single-anchor convention: `M[1, 1] = 1`,
#'       rest `NA`. Opt-in only, and not a scale choice: the latent axes
#'       already have unit variance, so the `+1` is an extra restriction
#'       that removes a free parameter and can bias the other loadings and
#'       unique variances (a worse log-likelihood that no check flags,
#'       #1585). It also does NOT remove rotational ambiguity.}
#'     \item{`"none"`}{All-`NA` matrix -- no pins. Useful if you plan to
#'       rotate the fitted loadings after fitting instead.}
#'   }
#' @param trait,unit Name of the trait and unit (site) columns. Forwarded when
#'   `fit_or_formula` is a formula and the data does not already use
#'   defaults.
#' @param unit_obs Name of the within-unit column. Used only when
#'   `fit_or_formula` is a formula and `level = "unit_obs"`: it names the
#'   column in the formula's `latent(... | unit_obs)` term, as in
#'   [gllvmTMB()]. `NULL` (default) means `"site_species"`, the same default
#'   as [gllvmTMB()]. Ignored for a fit.
#' @param threshold Salience threshold on the standardised loading
#'   \eqn{\rho_{tk} = \Lambda_{tk} / \sqrt{\Sigma_{total,tt}}}. Used by
#'   `"varimax_threshold"` and `"wald_retention"`. Comrey-Lee 1992
#'   convention: 0.30 = "fair" salience (default). Must be a finite scalar
#'   in `[0, 1)`. Raise to 0.40 for "good" / 0.50 for "very good".
#' @param retention_prob Retention probability for `"wald_retention"`
#'   and `"profile_retention"`:
#'   \itemize{
#'     \item{`"wald_retention"`: pin entry if
#'       `Pr(|rho| > threshold) < retention_prob`.}
#'     \item{`"profile_retention"`: pin entry if a profile LRT fails to
#'       reject `H0: Lambda = 0` at significance level
#'       `1 - retention_prob`.}
#'   }
#'   Must be a finite scalar in `(0, 1)`. Default 0.90 follows the applied-EFA
#'   bootstrap convention; the stricter BSEM 0.95 often over-prunes at
#'   moderate sample sizes and produces non-PD refits.
#' @param sigma_d2 Deprecated compatibility argument; ignored by the
#'   standardised-loading conventions. Their denominators now come from the
#'   model-implied total variance returned by [extract_Sigma()].
#' @param site Deprecated alias for `unit`. Emits a one-shot warning and maps
#'   to `unit`.
#'
#' @return A list with components:
#'   \describe{
#'     \item{`constraint`}{A `T x K` matrix with `NA` in free entries and
#'       0 (or 1, for `"pin_top_one"`) in pinned entries. Has trait names
#'       as rownames and `"f1", ..., "fK"` as colnames. For
#'       `"varimax_threshold"` and `"wald_retention"` the columns keep the
#'       varimax axis order. [gllvmTMB()] holds entries above the diagonal at
#'       0, so a warning names any trait left with no estimable loading and,
#'       when one exists, a column order that keeps every loading estimable.}
#'     \item{`convention`}{The chosen convention.}
#'     \item{`d`}{The number of factors `K`.}
#'     \item{`n_pins`}{Number of pinned entries.}
#'     \item{`note`}{A short explanation of what was pinned and why.}
#'     \item{`usage_hint`}{An example call as a string showing how to use
#'       the returned matrix with [gllvmTMB()].}
#'   }
#'
#' @examples
#' set.seed(1)
#' # Simulate six traits measured twice on each of 100 units, with two
#' # latent axes: traits 1-3 load on the first, traits 4-6 on the second.
#' Lambda <- cbind(c(0.9, 0.8, 0.7, 0.0, 0.0, 0.0),
#'                 c(0.0, 0.0, 0.0, 0.8, 0.7, 0.6))
#' sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2,
#'                            n_traits = 6, Lambda_B = Lambda,
#'                            psi_B = 0.3, sigma2_eps = 0.3)
#' form <- value ~ 0 + trait +
#'   latent(0 + trait | unit, d = 2, unique = TRUE)
#'
#' # Before fitting: suggest a constraint matrix for the 6 x 2 loadings
#' # (NA = estimated, 0 = pinned). With two axes, one zero is enough to
#' # stop the axes from rotating freely.
#' sug <- suggest_lambda_constraint(form, data = sim$data, unit = "unit")
#' sug$constraint
#' sug$note
#'
#' # Fit with the matrix: trait_1's loading on axis 2 is held at zero and
#' # the other loadings are estimated. gllvmTMB uses this same orientation
#' # when no matrix is given, so the estimates do not change; passing the
#' # matrix states the choice explicitly. The orientation is only a
#' # convention; rotate_loadings() gives a more interpretable one.
#' fit <- gllvmTMB(form, data = sim$data, trait = "trait", unit = "unit",
#'                 lambda_constraint = list(unit = sug$constraint))
#' round(extract_loadings(fit, level = "unit"), 2)
#' @export
suggest_lambda_constraint <- function(
  fit_or_formula,
  data = NULL,
  level = "unit",
  convention = c(
    "lower_triangular",
    "pin_top_one",
    "none",
    "varimax_threshold",
    "wald_retention",
    "profile_retention"
  ),
  trait = "trait",
  unit = NULL,
  unit_obs = NULL,
  threshold = 0.30, # Comrey-Lee convention on standardised loading
  retention_prob = 0.90, # Unified across `wald_retention` and `profile_retention`:
  #   * wald_retention: pin if Pr(|rho| > threshold) < retention_prob
  #   * profile_retention: pin if LRT fails to reject H0:Lambda = 0
  #     at significance level (1 - retention_prob)
  # 0.90 follows the applied-EFA bootstrap convention (less
  # restrictive than the BSEM 0.95) — at moderate sample sizes
  # 0.95 frequently over-prunes and produces non-PD refits.
  sigma_d2 = 1, # Deprecated compatibility argument; standardisation is automatic
  site = NULL
) {
  level <- if (missing(level)) "unit" else .slc_choice(
    level, c("unit", "unit_obs", "B", "W"), "level"
  )
  level <- .normalise_level(level, arg_name = "level")
  ## Backward-compat: `site` is a deprecated alias for `unit`.
  if (!is.null(site)) {
    .Deprecated(
      msg = paste0(
        "The `site` argument of `suggest_lambda_constraint()` is deprecated. ",
        "Use `unit` instead."
      )
    )
    unit <- site
  }
  ## Preserve match.arg's default and unambiguous partial matching.
  convention <- if (missing(convention)) "lower_triangular" else .slc_choice(
    convention, c("lower_triangular", "pin_top_one", "none", "varimax_threshold",
                  "wald_retention", "profile_retention"), "convention"
  )
  if (!missing(sigma_d2)) {
    lifecycle::deprecate_warn(
      when = "0.6.0",
      what = "suggest_lambda_constraint(sigma_d2)",
      details = c(
        i = paste0(
          "Standardisation now uses each trait's model-implied total ",
          "variance from `extract_Sigma()`; `sigma_d2` is ignored."
        )
      ),
      id = "gllvmTMB-suggest-lambda-constraint-sigma-d2"
    )
  }

  ## ---- Resolve T (n_traits), K (rank), trait_names ---------------------
  if (inherits(fit_or_formula, "gllvmTMB_multi")) {
    fit <- fit_or_formula
    if (!is.list(fit) || !is.list(fit[["use"]])) {
      rlang::abort(c(
        "The multivariate fit has invalid loading-level metadata.",
        ">" = "Pass an intact gllvmTMB_multi fit with its use flags and loading dimensions."
      ))
    }
    if (level == "B") {
      if (!isTRUE(fit$use$rr_B)) {
        cli::cli_abort(
          "Fit has no {.code latent(... | unit, ...)} term -- nothing to constrain at level {.val unit}."
        )
      }
      K <- .slc_dimension(fit[["d_B"]], "d_B")
    } else {
      if (!isTRUE(fit$use$rr_W)) {
        cli::cli_abort(
          "Fit has no {.code latent()} term at the within-unit tier -- nothing to constrain at level {.val unit_obs}."
        )
      }
      K <- .slc_dimension(fit[["d_W"]], "d_W")
    }
    n_traits <- .slc_dimension(fit[["n_traits"]], "n_traits")
    key <- fit[["trait_col"]]
    if (!is.data.frame(fit[["data"]]) || !nrow(fit$data) || !.slc_name(key) ||
        sum(names(fit$data) %in% key) != 1L || !is.factor(fit$data[[key]]) ||
        anyNA(fit$data[[key]])) {
      rlang::abort(c(
        "The fit must identify a complete factor trait column in its data.",
        ">" = "Restore the original fitted data and its unique trait_col name before suggesting constraints."
      ))
    }
    trait_names <- levels(fit$data[[key]])
  } else if (inherits(fit_or_formula, "formula")) {
    if (is.null(data)) {
      cli::cli_abort(
        "{.arg data} is required when {.arg fit_or_formula} is a formula."
      )
    }
    if (!is.data.frame(data) || !nrow(data) || !ncol(data)) {
      rlang::abort(c(
        "`data` must be a non-empty data frame when `fit_or_formula` is a formula.",
        ">" = "Supply the original long or wide model data with at least one observation."
      ))
    }
    ## Wide `traits(a, b, ...) ~ ...` formulas: expand to the long format
    ## the same way gllvmTMB() does (#1410); the trait column is then the
    ## synthetic `trait` factor of the rewritten data.
    if (is_traits_lhs(fit_or_formula)) {
      rewrite <- rewrite_traits_lhs(
        formula = fit_or_formula,
        data = data,
        eval_env = environment(fit_or_formula)
      )
      fit_or_formula <- rewrite$formula_long
      data <- rewrite$data_long
      trait <- "trait"
    }
    selected_group <- if (level == "B") unit else unit_obs
    if (!.slc_name(trait) || (!is.null(selected_group) && !.slc_name(selected_group))) {
      rlang::abort(c(
        "The trait and selected grouping column names must be non-empty character scalars.",
        ">" = "Supply a single trait name and the unit or unit_obs name for the selected loading level."
      ))
    }
    ## Run the canonical-keyword + brms-sugar rewriter so that formulas
    ## using `latent()` / `unique()` / `phylo_latent()` etc. are
    ## recognised by parse_multi_formula() (which only knows the
    ## engine-internal names `rr`, `diag`, `phylo_rr`).
    fit_or_formula <- desugar_brms_sugar(
      fit_or_formula,
      trait_col = trait,
      envir = environment(fit_or_formula)
    )
    parsed <- parse_multi_formula(fit_or_formula)
    kinds <- vapply(parsed$covstructs, function(cs) cs$kind, character(1))
    groups <- vapply(
      parsed$covstructs,
      function(cs) deparse(cs$group),
      character(1)
    )
    ## #1196 (2026-09-02 full-suite follow-up): `unit` has no default, so
    ## resolve it via the same staged rule as gllvmTMB() itself -- only
    ## needed when level == "B" (the between-unit tier); the within-unit
    ## tier targets `unit_obs`, which defaults to "site_species" as in
    ## gllvmTMB().
    if (level == "B") {
      unit <- .gllvmTMB_resolve_unit_staged(unit, data)
    }
    target_group <- if (level == "B") unit else (unit_obs %||% "site_species")
    idx <- which(kinds == "rr" & groups == target_group)
    if (length(idx) == 0L) {
      level_name <- .canonical_level_name(level)
      cli::cli_abort(
        "Formula has no {.code latent(... | {target_group}, ...)} term -- nothing to constrain at level {.val {level_name}}."
      )
    }
    cs <- parsed$covstructs[[idx[1]]]
    K <- .slc_dimension(cs$extra$d %||% 1L, "d")
    if (!trait %in% names(data)) {
      cli::cli_abort(c(
        "Column {.val {trait}} not found in {.arg data}.",
        ">" = "Pass the correct trait column name via {.arg trait = ...}."
      ))
    }
    if (sum(names(data) %in% trait) != 1L || sum(names(data) %in% target_group) != 1L) {
      rlang::abort(c(
        "The selected trait and grouping columns must each occur exactly once in `data`.",
        ">" = "Check the trait and grouping names and remove duplicate column names."
      ))
    }
    tcol <- data[[trait]]
    if (!is.atomic(tcol) || !is.null(dim(tcol)) || !length(tcol) || anyNA(tcol)) {
      rlang::abort(c(
        "The trait column must be a complete, non-empty vector.",
        ">" = "Use a factor or atomic vector with one non-missing trait label per observation."
      ))
    }
    trait_names <- if (is.factor(tcol)) {
      levels(tcol)
    } else {
      sort(unique(as.character(tcol)))
    }
    n_traits <- length(trait_names)
  } else {
    cli::cli_abort(
      "{.arg fit_or_formula} must be a fit returned by {.fun gllvmTMB} or a formula."
    )
  }

  ## ---- Validate K vs T --------------------------------------------------
  if (!length(trait_names) || length(trait_names) != n_traits ||
      anyNA(trait_names) || any(!nzchar(trimws(trait_names))) || anyDuplicated(trait_names)) {
    rlang::abort(c(
      "Trait names must be unique, non-empty, and consistent with the number of traits.",
      ">" = "Check the trait factor levels and the fitted n_traits before constructing a loading matrix."
    ))
  }
  if (K > n_traits) {
    rlang::abort(c(
      sprintf("Number of factors K = %d exceeds number of traits T = %d.", K, n_traits),
      ">" = "A T x K loadings matrix requires K <= T. Reduce the latent rank."
    ))
  }
  .slc_retention_controls(convention, threshold, retention_prob)

  ## ---- Build constraint matrix ----------------------------------------
  M <- matrix(NA_real_, nrow = n_traits, ncol = K)
  rownames(M) <- trait_names
  colnames(M) <- paste0("f", seq_len(K))

  n_pins <- 0L
  note <- ""
  if (convention == "lower_triangular") {
    if (K == 1L) {
      note <- paste0(
        "K = 1: no rotational ambiguity exists for a single factor, so ",
        "no entries are pinned. Returned matrix is all NA."
      )
    } else {
      for (i in seq_len(n_traits)) {
        for (j in seq_len(K)) {
          if (j > i) M[i, j] <- 0
        }
      }
      n_pins <- as.integer(K * (K - 1L) / 2L)
      note <- paste0(
        "Pinned the K(K-1)/2 = ",
        n_pins,
        " upper-triangular entries of Lambda to 0 (lower-triangular ",
        "convention). Removes the rotational ambiguity completely."
      )
    }
  } else if (convention == "pin_top_one") {
    M[1L, 1L] <- 1
    n_pins <- 1L
    note <- paste0(
      "Pinned M[1, 1] = 1 (single-anchor convention). The latent axes ",
      "already have unit variance, so this +1 is an extra restriction, not ",
      "a scale choice, and can bias the other loadings. It does NOT remove ",
      "the rotational ambiguity; consider rotation after fitting (e.g. ",
      "varimax) for interpretation."
    )
  } else if (convention == "varimax_threshold") {
    ## α: data-driven hard-threshold retention on the varimax-rotated
    ## exploratory Λ̂. No uncertainty involved — Comrey-Lee 1992 convention.
    if (!inherits(fit_or_formula, "gllvmTMB_multi")) {
      cli::cli_abort(
        "{.code convention = \"varimax_threshold\"} requires a fitted {.fun gllvmTMB} model; cannot be supplied as a formula."
      )
    }
    if (K == 1L) {
      note <- paste0(
        "K = 1: no rotational ambiguity exists for a single factor, so ",
        "varimax_threshold returns an all-NA matrix."
      )
    } else {
      L_rot <- getLoadings(
        fit,
        level = .canonical_level_name(level),
        rotate = "varimax"
      )
      rho_rot <- .standardize_loadings_by_total_variance(
        fit,
        Lambda = L_rot,
        level = .canonical_level_name(level)
      )
      ## Comrey-Lee thresholds live on the standardised-loading scale.
      ## Compare rho directly: one raw-Lambda cutoff cannot represent a
      ## trait-specific total-variance denominator when K > 1.
      .slc_loading_matrix(rho_rot, M, "standardised loadings")
      mask <- abs(rho_rot) < threshold
      M[mask] <- 0
      n_pins <- sum(mask)
      note <- sprintf(
        "varimax_threshold: rotated Lambda to varimax, standardised each row by sqrt(Sigma_total[t,t]), and pinned %d entries with |rho| < %.2f. Hard cutoff; no uncertainty. Use 'wald_retention' for the uncertainty-aware version.",
        n_pins,
        threshold
      )
    }
  } else if (convention == "wald_retention") {
    ## β: uncertainty-aware retention. Asymmetric Wald via Fisher-z on
    ## the standardised loading; pin entries whose retention probability
    ## P(|rho| > threshold_rho) falls below retention_prob.
    if (!inherits(fit_or_formula, "gllvmTMB_multi")) {
      cli::cli_abort(
        "{.code convention = \"wald_retention\"} requires a fitted {.fun gllvmTMB} model; cannot be supplied as a formula."
      )
    }
    if (K == 1L) {
      note <- paste0(
        "K = 1: no rotational ambiguity; wald_retention falls back to ",
        "a salience filter on the unrotated rho."
      )
    }
    ## Treat the fitted varimax rotation as fixed, then evaluate the complete
    ## standardised-loading vector at every fixed-parameter perturbation. This
    ## includes cross-axis covariance plus fitted denominator uncertainty.
    T_rot <- NULL
    if (K > 1L) {
      rot <- rotate_loadings(
        fit,
        level = .canonical_level_name(level),
        method = "varimax"
      )
      T_rot <- rot$T
    }
    delta_info <- .loading_delta_at_mle(
      fit,
      internal_level = level,
      loading_scale = "standardized",
      T_mat = T_rot
    )
    ## Asymmetric retention probability per entry.
    if (!is.list(delta_info)) {
      rlang::abort(c(
        "The loading delta calculation did not return a result list.",
        ">" = "Check the fitted covariance information before requesting Wald retention."
      ))
    }
    .slc_loading_matrix(delta_info[["Lambda"]], M, "standardised loadings")
    .slc_loading_matrix(delta_info[["se"]], M, "loading standard errors", nonnegative = TRUE)
    P_salient <- .salience_prob_asym(
      rho = as.numeric(delta_info$Lambda),
      se_rho = as.numeric(delta_info$se),
      threshold_rho = threshold
    )
    if (!is.numeric(P_salient) || length(P_salient) != length(M) ||
        any(!is.finite(P_salient)) || any(P_salient < 0 | P_salient > 1)) {
      rlang::abort(c(
        "Wald retention requires one finite probability in [0, 1] per loading.",
        ">" = "Inspect the loading estimates and their standard errors or choose a non-Wald convention."
      ))
    }
    ## Pin where retention probability < retention_prob.
    mask <- matrix(P_salient < retention_prob, nrow = n_traits, ncol = K)
    M[mask] <- 0
    n_pins <- sum(mask)
    note <- sprintf(
      "wald_retention: %s pinned %d entries where Pr(|rho| > %.2f) < %.2f under the joint-delta Fisher-z approximation. Each rho uses sqrt(Sigma_total[t,t]); the fitted rotation matrix is treated as fixed. Use profile_retention when you want raw-Lambda likelihood-ratio refits for higher-order curvature checks.",
      if (K > 1L) "varimax-rotated loadings;" else "unrotated loadings (K=1);",
      n_pins,
      threshold,
      retention_prob
    )
  } else if (convention == "profile_retention") {
    ## Per-entry likelihood-ratio test against zero, in the un-rotated
    ## (lower-triangular) parameterisation. For each free entry of the
    ## exploratory Lambda, refit with that entry pinned to zero; compare
    ## logLik via LRT against the unconstrained baseline; pin if the
    ## test fails to reject H0: Lambda_{i,k} = 0 at `alpha_level`.
    ##
    ## More robust than `wald_retention` in two ways:
    ##  - Does not use the unconstrained-fit Hessian (so non-PD baseline
    ##    is not a blocker), only its logLik value.
    ##  - Per-test refits are independent, so any non-PD or non-converged
    ##    test refit is conservatively skipped (entry stays free), it
    ##    does not poison the rest of the suggestions.
    ##
    ## Cost: ~n_free refits per call. Slow (minutes for large fits) but
    ## tractable. Works in lower-triangular coordinates -- the resulting
    ## constraint pattern is in that frame, not varimax-rotated.
    if (!inherits(fit_or_formula, "gllvmTMB_multi")) {
      cli::cli_abort(
        "{.code convention = \"profile_retention\"} requires a fitted {.fun gllvmTMB} model; cannot be supplied as a formula."
      )
    }
    if (
      !is.null(fit$sd_report) &&
        isTRUE(fit$sd_report$pdHess == FALSE)
    ) {
      cli::cli_warn(
        "Baseline exploratory fit has a non-PD Hessian. Profile retention is more robust than Wald here (it doesn't use the baseline Hessian), but consider whether the baseline fit itself should be refit with fewer free parameters."
      )
    }

    ll_full <- tryCatch(as.numeric(stats::logLik(fit)), error = function(e) NA_real_)
    if (length(ll_full) != 1L || !is.finite(ll_full)) {
      rlang::abort(c(
        "Profile retention requires a finite baseline log-likelihood.",
        ">" = "Check convergence and refit the exploratory model before comparing likelihoods."
      ))
    }
    ## Critical value: retention_prob = 0.95 means "retain only if the
    ## LRT rejects H0:Lambda = 0 at significance level alpha = 1 - 0.95
    ## = 0.05" -- equivalent to qchisq(0.95, 1) = 3.841. Same semantic
    ## as wald_retention: the higher the retention_prob, the stricter
    ## the bar for retaining an entry.
    chisq_crit <- stats::qchisq(retention_prob, df = 1L)
    arg_canon <- if (level == "B") "unit" else "unit_obs"

    ## Reconstruct the FULL formula (fit$formula stores only the fixed-
    ## effect part after covstructs are extracted into fit$covstructs).
    ## The package's own `.reconstruct_multi_formula()` is the canonical
    ## source -- it's the same helper bootstrap_Sigma() and the coverage
    ## study use for refit-from-fit.
    full_formula <- .slc_refit_formula(fit)

    ## Engine already pins the strict-upper-triangle of Lambda for the
    ## first d rows (lower-triangular convention). Skip those entries
    ## -- they're 0 by engine convention, not a test target.
    engine_pinned <- matrix(FALSE, n_traits, K)
    for (i in seq_len(min(n_traits, K))) {
      for (j in seq_len(K)) {
        if (j > i) engine_pinned[i, j] <- TRUE
      }
    }

    ## Sweep: per-entry refit with that one entry pinned to 0.
    n_tested <- 0L
    n_skipped <- 0L
    for (i in seq_len(n_traits)) {
      for (j in seq_len(K)) {
        if (engine_pinned[i, j]) {
          next
        }
        M_test <- matrix(NA_real_, n_traits, K)
        M_test[i, j] <- 0
        lc_test <- stats::setNames(list(M_test), arg_canon)
        ## The baseline fit has already warned about exact copies of rows.
        fit_test <- try(
          .gllvmTMB_no_copy_warning(gllvmTMB(
            formula = full_formula,
            data = fit$data,
            family = fit$family_input,
            trait = fit$trait_col,
            unit = fit$unit_col,
            ## Preserve the within-unit and cluster groupings on the test
            ## refit; omitting them silently changed the model (and voided
            ## the LRT) for non-default groupings. Only pass a grouping the
            ## formula uses: the fit stores defaults (e.g. "site_species")
            ## that would otherwise trigger "Unused optional grouping
            ## argument(s)" on every refit (#1587).
            unit_obs = if (isTRUE(fit$unit_obs_col %in% all.vars(full_formula))) {
              fit$unit_obs_col
            },
            cluster = if (isTRUE(fit$cluster_col %in% all.vars(full_formula))) {
              fit$cluster_col
            },
            lambda_constraint = lc_test,
            silent = TRUE
          )),
          silent = TRUE
        )
        if (
          inherits(fit_test, "try-error") ||
            isTRUE(fit_test$opt$convergence != 0L) ||
            (!is.null(fit_test$sd_report) &&
              isTRUE(fit_test$sd_report$pdHess == FALSE))
        ) {
          n_skipped <- n_skipped + 1L
          next # conservative: keep free (NA in M)
        }
        ll_test <- tryCatch(as.numeric(stats::logLik(fit_test)), error = function(e) NA_real_)
        if (length(ll_test) != 1L || !is.finite(ll_test)) {
          n_skipped <- n_skipped + 1L
          next
        }
        LR <- 2 * (ll_full - ll_test)
        n_tested <- n_tested + 1L
        if (LR <= chisq_crit) {
          ## Cannot reject H0: Lambda_{i,k} = 0 -- pin to zero
          M[i, j] <- 0
        }
        ## Else: keep free (NA in M).
      }
    }

    n_pins <- sum(!is.na(M))
    note <- sprintf(
      "profile_retention: per-entry LRT against H0:Lambda = 0 (retention_prob = %.2f => alpha = %.2f, chi^2_1 critical = %.3f). Tested %d entries; %d skipped (non-converged or non-PD test refit, kept free for safety); pinned %d entries where the data did not reject the null. Lower-triangular parameterisation (not varimax-rotated). Robust to non-PD Hessians in baseline and test refits.",
      retention_prob,
      1 - retention_prob,
      chisq_crit,
      n_tested,
      n_skipped,
      n_pins
    )
  } else {
    note <- paste0(
      "No pins. Returned matrix is all NA. Use this if you intend to ",
      "rotate the fitted Lambda after fitting (e.g. varimax)."
    )
  }

  ## The varimax conventions pin in the rotated frame, but gllvmTMB() applies
  ## the matrix to its lower-triangular loadings, where a free entry above the
  ## diagonal is held at 0. A trait whose only free entries sit there gets no
  ## shared loading at all (#1585).
  if (convention %in% c("varimax_threshold", "wald_retention") && K > 1L) {
    lost <- .lambda_unestimable_rows(M)
    if (length(lost) > 0L) {
      lost_lab <- .lambda_row_labels(M, lost)
      ord <- .lambda_engine_frame_order(M)
      fixed <- !identical(ord, seq_len(K)) &&
        length(.lambda_unestimable_rows(M[, ord, drop = FALSE])) == 0L
      fix_cmd <- paste0("constraint[, c(", paste(ord, collapse = ", "), ")]")
      cli::cli_warn(c(
        "The suggested constraint leaves {.val {lost_lab}} with no estimated loading in {.fn gllvmTMB}.",
        "x" = "{cli::qty(length(lost))}Every entry on or below the diagonal of {?this row/these rows} is pinned at 0, and the free entries sit above the diagonal, where the lower-triangular loadings are fixed at 0.",
        if (fixed) {
          c(">" = "Pass {.code {fix_cmd}} instead: the order of rotated axes carries no meaning, and this order keeps every loading estimable.")
        } else {
          c(">" = "{cli::qty(length(lost))}Reorder the traits so {?this trait/these traits} {?is/are} not among the first rows, or use {.code convention = \"lower_triangular\"}.")
        }
      ))
    }
  }

  ## `level` has been normalised to the internal slot name (`B`/`W`).
  ## Translate back to the canonical user-facing name for the hint string
  ## so users see the recommended modern API.
  arg <- if (level == "B") "unit" else "unit_obs"
  usage_hint <- sprintf("lambda_constraint = list(%s = result$constraint)", arg)

  list(
    constraint = M,
    convention = convention,
    d = K,
    n_pins = n_pins,
    note = note,
    usage_hint = usage_hint
  )
}


#' Compare several `lambda_constraint` suggestions
#'
#' Runs [suggest_lambda_constraint()] under several conventions and returns a
#' compact comparison table. This is the convenience layer for exploratory
#' loading workflows where the analyst wants to see the cheap point-threshold
#' suggestion beside uncertainty-aware Wald or profile-retention suggestions
#' before choosing the matrix to pass to `lambda_constraint`.
#'
#' The default compares `varimax_threshold` and `wald_retention`. Add
#' `"profile_retention"` to `methods` when you want the likelihood-ratio
#' version; it is slower because it refits once per testable loading entry.
#'
#' @inheritParams suggest_lambda_constraint
#' @param methods Character vector of conventions to run. Accepted values are
#'   the same as the `convention` argument of [suggest_lambda_constraint()].
#'
#' @return A list of class `gllvmTMB_lambda_constraint_suggestions` with:
#'   \describe{
#'     \item{`summary`}{A data frame with one row per method and columns for
#'       decision basis, cost, number of pinned/free entries, and the helper
#'       note.}
#'     \item{`suggestions`}{A named list of the full
#'       [suggest_lambda_constraint()] return objects, one per method.}
#'     \item{`recommended_method`}{The highest-evidence method among the
#'       requested methods. By default this is `"wald_retention"`; if
#'       `"profile_retention"` is requested, it is recommended because it uses
#'       likelihood-ratio refits rather than the baseline Hessian.}
#'     \item{`recommended`}{The full suggestion object for
#'       `recommended_method`.}
#'   }
#'
#' @examples
#' set.seed(1)
#' # Simulate six traits measured twice on each of 100 units. Traits 1, 3
#' # and 5 share one latent axis; traits 2, 4 and 6 share a second one.
#' Lambda <- cbind(c(1.0, 0.0, 0.9, 0.0, 0.8, 0.0),
#'                 c(0.0, 0.7, 0.0, 0.7, 0.0, 0.6))
#' sim <- simulate_unit_trait(n_units = 100, n_obs_per_unit = 2,
#'                            n_traits = 6, Lambda_B = Lambda,
#'                            psi_B = 0.3, sigma2_eps = 0.3)
#' form <- value ~ 0 + trait +
#'   latent(0 + trait | unit, d = 2, unique = TRUE)
#'
#' # Exploratory fit: all loadings are estimated, apart from the single
#' # zero the model always uses to fix the orientation of the two axes.
#' fit <- gllvmTMB(form, data = sim$data, trait = "trait", unit = "unit")
#'
#' # Two quick suggestions, neither of which refits the model: a hard
#' # cut-off on the rotated, standardised loadings, and a version that
#' # also accounts for their uncertainty.
#' cmp <- suggest_lambda_constraints(
#'   fit,
#'   methods = c("varimax_threshold", "wald_retention"),
#'   threshold = 0.30,
#'   retention_prob = 0.90
#' )
#' cmp$summary[, c("method", "cost", "n_pins", "n_free")]
#'
#' # The recommended matrix: 0 = pinned to zero, NA = estimated.
#' cmp$recommended_method
#' cmp$recommended$constraint
#'
#' # Refit with those zeros pinned. The pins were chosen from these same
#' # data, so read the AIC comparison as a sanity check, not as
#' # independent evidence that the pattern is right.
#' fit_con <- gllvmTMB(form, data = sim$data, trait = "trait", unit = "unit",
#'                     lambda_constraint = list(
#'                       unit = cmp$recommended$constraint))
#' round(extract_loadings(fit_con, level = "unit"), 2)
#' AIC(fit, fit_con)
#'
#' # A likelihood-ratio version, methods = "profile_retention", is also
#' # available. It is expensive: one refit per testable loading.
#' @export
suggest_lambda_constraints <- function(
  fit_or_formula,
  data = NULL,
  level = "unit",
  methods = c("varimax_threshold", "wald_retention"),
  trait = "trait",
  unit = NULL,
  unit_obs = NULL,
  threshold = 0.30,
  retention_prob = 0.90,
  sigma_d2 = 1,
  site = NULL
) {
  if (!missing(sigma_d2)) {
    lifecycle::deprecate_warn(
      when = "0.6.0",
      what = "suggest_lambda_constraints(sigma_d2)",
      details = c(
        i = paste0(
          "Standardisation now uses each trait's model-implied total ",
          "variance from `extract_Sigma()`; `sigma_d2` is ignored."
        )
      ),
      id = "gllvmTMB-suggest-lambda-constraints-sigma-d2"
    )
  }
  .slc_methods(methods)
  methods <- unique(methods)
  ## Validate all controls before starting a potentially expensive profile refit.
  .slc_retention_controls(methods, threshold, retention_prob)

  suggestions <- stats::setNames(vector("list", length(methods)), methods)
  for (method in methods) {
    suggestions[[method]] <- suggest_lambda_constraint(
      fit_or_formula = fit_or_formula,
      data = data,
      level = level,
      convention = method,
      trait = trait,
      unit = unit,
      unit_obs = unit_obs,
      threshold = threshold,
      retention_prob = retention_prob,
      site = site
    )
  }

  summary <- do.call(
    rbind,
    lapply(methods, function(method) {
      suggestion <- suggestions[[method]]
      constraint <- suggestion$constraint
      n_entries <- length(constraint)
      n_pins <- sum(!is.na(constraint))
      data.frame(
        method = method,
        decision_basis = .lambda_constraint_decision_basis(method),
        cost = .lambda_constraint_decision_cost(method),
        n_entries = n_entries,
        n_pins = n_pins,
        n_free = n_entries - n_pins,
        note = suggestion$note,
        stringsAsFactors = FALSE
      )
    })
  )
  rownames(summary) <- NULL

  recommended_method <- .recommend_lambda_constraint_method(methods)
  structure(
    list(
      summary = summary,
      suggestions = suggestions,
      recommended_method = recommended_method,
      recommended = suggestions[[recommended_method]]
    ),
    class = "gllvmTMB_lambda_constraint_suggestions"
  )
}


.slc_loading_matrix <- function(x, template, what, nonnegative = FALSE) {
  if (!is.matrix(x) || !is.numeric(x) || !identical(dim(x), dim(template)) ||
      any(!is.finite(x)) || (nonnegative && any(x < 0))) {
    rlang::abort(c(
      sprintf("Invalid %s for the requested loading dimensions.", what),
      ">" = "Check for a finite T x K loading matrix and matching non-negative standard errors."
    ))
  }
  invisible(NULL)
}

.lambda_constraint_decision_basis <- function(method) {
  .slc_methods(method, scalar = TRUE)
  switch(
    method,
    lower_triangular = "rotation convention",
    pin_top_one = "single anchor",
    none = "no pins",
    varimax_threshold = "standardized varimax point threshold",
    wald_retention = "standardized joint-delta Fisher-z retention",
    profile_retention = "profile LRT retention"
  )
}


.lambda_constraint_decision_cost <- function(method) {
  .slc_methods(method, scalar = TRUE)
  switch(
    method,
    lower_triangular = "no refit",
    pin_top_one = "no refit",
    none = "no refit",
    varimax_threshold = "no refit",
    wald_retention = "no refit; needs PD Hessian",
    profile_retention = "one refit per testable loading"
  )
}


.recommend_lambda_constraint_method <- function(methods) {
  .slc_methods(methods)
  evidence_rank <- c(
    none = 0,
    pin_top_one = 1,
    lower_triangular = 2,
    varimax_threshold = 3,
    wald_retention = 4,
    profile_retention = 5
  )
  methods[which.max(unname(evidence_rank[methods]))]
}
