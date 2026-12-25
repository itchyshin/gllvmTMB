## Wide-matrix entry point — the gllvm-style API.
##
## Most users (ecology, evolution, environmental science) think of
## their data as a wide unit × trait matrix Y -- rows are the units
## (sites, individuals, species, papers, ...) and columns are the
## traits (species occurrences, body measurements, study outcomes,
## ...). The gllvmTMB engine works in long format under the hood.
## This wrapper pivots the wide form into long format and dispatches
## to gllvmTMB().

#' Fit a GLLVM from a wide unit × trait matrix
#'
#' Convenience wrapper that lets users supply a wide `unit × trait`
#' response matrix `Y` (rows = units, columns = traits) and an
#' optional unit-level predictor data frame `X`. Pivots to long
#' format internally and dispatches to [gllvmTMB()].
#'
#' The "unit × trait" framing is generic: `site × species` (joint
#' species distribution modelling), `individual × trait`
#' (morphometrics / behavioural syndromes), `species × trait`
#' (phylogenetic comparative), `paper × outcome` (meta-analysis),
#' or any similar layout. The function does not assume the
#' ecological special case; it is the unified matrix-in entry point
#' for the stacked-trait GLLVM engine.
#'
#' @param Y A `n_units × n_traits` numeric matrix of responses
#'   (presence / absence, abundance, continuous measurements, item
#'   scores). Rows must be unique units; columns must be unique
#'   traits.
#' @param X Optional `n_units × n_predictors` data frame of
#'   unit-level predictors. Row order must match `Y`.
#' @param d Integer; the number of latent factors. Default 2.
#' @param family A `family` object (default `gaussian()`); for
#'   presence/absence matrices use `binomial()`.
#' @param phylo_vcv Optional `n_traits x n_traits` phylogenetic
#'   correlation matrix (rownames must match colnames of `Y`). When
#'   supplied, a `phylo_latent()` term with `d` factors is added.
#'   For the canonical site × species use case the "traits" are
#'   species, so this is the species-level phylogenetic correlation.
#' @param formula_extra Optional formula RHS to splice into the fixed
#'   effects, e.g. `~ env_temp + env_precip`. Defaults to `~ 1`.
#' @param weights Optional per-cell observation weights, parallel to `Y`.
#'   At wide level the semantic is always lme4 / glmmTMB-style: each
#'   cell's log-likelihood contribution is multiplied by its weight.
#'   Accepted shapes are normalised to the same stacked response vector used
#'   by [gllvmTMB()] and the wide data-frame [traits()] path:
#'   * `NULL` (default): unit weights; byte-identical to the no-weight fit.
#'   * `numeric(nrow(Y))`: row vector. Each cell `(i, j)` inherits
#'     `weights[i]` for every column `j`. The common case (per-row sample
#'     size, per-individual study weight, per-site sampling intensity).
#'   * `matrix` of `dim(Y)`: per-cell weights. NA cells in `Y` MUST be NA
#'     in `weights` (the only meaningful alignment); a mismatch errors.
#'     Use this for meta-analytic / per-cell-uncertainty weighting.
#'   * single positive numeric (length 1): broadcast to all cells.
#'   Disambiguation when `nrow(Y) == ncol(Y)`: `length(dim(weights))`
#'   decides -- `NULL` (1-d) -> vector, row-broadcast; `c(n, m)` (2-d) ->
#'   per-cell. Values must be non-negative and finite (NA-aligned cells
#'   excepted). For binomial trial-count semantics use an explicit long-data
#'   [gllvmTMB()] call with `weights = n_trials` instead.
#' @param REML Logical; passed to [gllvmTMB()]. The current REML pilot is
#'   Gaussian-only and does not support observation weights, so
#'   `gllvmTMB_wide(..., REML = TRUE, weights = ...)` fails loudly.
#' @param ... Passed to [gllvmTMB()].
#'
#' @return A fit returned by [gllvmTMB()]. The column dimension of `Y` is
#'   exposed as the "trait" axis of the model (so
#'   [extract_ordination()] returns the trait loadings). For the
#'   site × species special case the columns are species, and the
#'   loadings are species loadings; the same machinery returns
#'   trait loadings for individual × trait morphometrics, study
#'   loadings for paper × outcome meta-analysis, etc.
#'
#' @seealso [gllvmTMB()] for the recommended formula-API entry point
#'   (long format or wide data frames via [traits()] LHS sugar);
#'   [extract_Sigma()] for post-fit covariance summaries;
#'   [extract_ordination()] for scores and loadings.
#'
#' @section Deprecation:
#' `gllvmTMB_wide()` is **soft-deprecated** as of gllvmTMB 0.2.0. The
#' recommended replacement is [gllvmTMB()] with the [traits()] LHS
#' marker, which is more general (formula-native predictors, full
#' covariance grammar, mixed-family fits) and matches the
#' formula-first idiom used by `lme4`, `glmmTMB`, `brms`, `drmTMB`.
#'
#' Migration:
#'
#' ```r
#' ## Old:
#' fit <- gllvmTMB_wide(Y, X = X_df, d = 2,
#'                      formula_extra = ~ env_temp + env_precip)
#'
#' ## New:
#' df_wide <- cbind(data.frame(unit = rownames(Y)),
#'                  as.data.frame(Y), X_df)
#' fit <- gllvmTMB(
#'   traits(<colnames of Y>) ~ 1 + env_temp + env_precip +
#'     latent(1 | unit, d = 2),
#'   data = df_wide,
#'   unit = "unit"
#' )
#' ```
#'
#' Per-cell weight matrices (the one path `gllvmTMB_wide()` uniquely
#' supports) remain available via the long-format API by passing a
#' long-format `weights` column aligned with `(unit, trait)` rows.
#'
#' @keywords internal
#' @export
gllvmTMB_wide <- function(
  Y,
  X = NULL,
  d = 2,
  family = gaussian(),
  phylo_vcv = NULL,
  formula_extra = NULL,
  weights = NULL,
  REML = FALSE,
  ...
) {
  lifecycle::deprecate_soft(
    "0.2.0",
    "gllvmTMB_wide()",
    "gllvmTMB()",
    details = c(
      "i" = paste0(
        "Use `gllvmTMB(traits(<cols>) ~ 1 + <predictors> + ",
        "latent(1 | unit, d = K), data = df_wide, unit = \"unit\")` ",
        "for the recommended formula-API path."
      )
    )
  )
  ## Validate before integer coercion or formula construction (#637).
  .wide_check_rank(d, "d")
  d <- as.integer(d)
  if (!missing(Y) && inherits(Y, "Matrix")) {
    Y <- as.matrix(Y)
  }
  if (missing(Y) || (!is.matrix(Y) && !is.data.frame(Y))) {
    cli::cli_abort(c(
      "Y must be a matrix or data frame.",
      "x" = "The wide pivot requires a two-dimensional response.",
      ">" = "Supply a numeric matrix with units in rows and traits in columns."
    ))
  }
  if (nrow(Y) == 0L || ncol(Y) == 0L) {
    cli::cli_abort(c(
      "Y must have at least one row and one column.",
      "x" = "The response has dimensions {nrow(Y)} by {ncol(Y)}.",
      ">" = "Supply a non-empty unit-by-trait response matrix."
    ))
  }
  if (is.data.frame(Y)) {
    valid_columns <- vapply(Y, function(z) {
      is.null(dim(z)) && (is.numeric(z) || is.logical(z))
    }, logical(1))
    if (!all(valid_columns)) {
      cli::cli_abort(c(
        "Y must contain numeric or logical response columns.",
        "x" = "Some columns are non-numeric or are themselves arrays.",
        ">" = "Move predictors to X and encode the response columns numerically."
      ))
    }
  }
  Y <- as.matrix(Y)
  if ((!is.numeric(Y) && !is.logical(Y)) || any(is.infinite(Y)) ||
      any(is.nan(Y))) {
    cli::cli_abort(c(
      "Y must contain finite numeric or logical responses, or NA.",
      "x" = "Non-numeric responses, NaN and infinite values cannot be fitted.",
      ">" = "Encode the responses numerically and use NA for missing cells."
    ))
  }
  if (all(is.na(Y))) {
    cli::cli_abort(c(
      "Y must contain at least one observed response.",
      "x" = "Every response cell is missing.",
      ">" = "Supply at least one finite, observed response before fitting."
    ))
  }
  if (is.null(colnames(Y))) {
    colnames(Y) <- paste0("sp", seq_len(ncol(Y)))
  }
  if (is.null(rownames(Y))) {
    rownames(Y) <- paste0("site", seq_len(nrow(Y)))
  }
  .wide_check_names(colnames(Y), "Y column names")
  .wide_check_names(rownames(Y), "Y row names")

  n_sites <- nrow(Y)
  n_species <- ncol(Y)
  if (!is.null(X)) {
    if (inherits(X, "Matrix")) {
      X <- as.matrix(X)
    }
    if (!is.matrix(X) && !is.data.frame(X)) {
      cli::cli_abort(c(
        "X must be a matrix or data frame.",
        "x" = "Unit-level predictors must be two-dimensional.",
        ">" = "Supply a predictor data frame with one row per row of Y, or NULL."
      ))
    }
    if (nrow(X) != n_sites) {
      cli::cli_abort(c(
        "X must have nrow(X) == nrow(Y).",
        "x" = "X has {nrow(X)} rows but Y has {n_sites}.",
        ">" = "Align the predictor rows with the units in Y."
      ))
    }
    ## Check the original names before as.data.frame() can repair them.
    if (!is.null(colnames(X))) {
      .wide_check_names(colnames(X), "X column names")
    }
    X <- as.data.frame(X)
    .wide_check_names(names(X), "X column names")
    .wide_long_reserved_cols <- c(
      "site", "species", "value", "trait", "site_species",
      ".gllvmTMB_w_long"
    )
    colliding_x_cols <- intersect(names(X), .wide_long_reserved_cols)
    if (length(colliding_x_cols) > 0L) {
      cli::cli_abort(c(
        "{.arg X} cannot use column names reserved by the wide-to-long pivot.",
        "x" = "Reserved names: {.field {colliding_x_cols}}.",
        ">" = "Rename the covariate(s) in {.arg X} (for example {.code z} instead of {.code value})."
      ))
    }
  }

  if (!is.logical(REML) || !is.null(dim(REML)) || length(REML) != 1L ||
      is.na(REML)) {
    cli::cli_abort(c(
      "REML must be a single non-missing logical value.",
      "x" = "The estimation mode is ambiguous.",
      ">" = "Set REML to TRUE or FALSE."
    ))
  }
  if (!is.null(formula_extra) &&
      (!inherits(formula_extra, "formula") || length(formula_extra) != 2L)) {
    cli::cli_abort(c(
      "formula_extra must be a one-sided formula.",
      "x" = "Only a formula right-hand side can be spliced into the model.",
      ">" = "Supply a formula such as {.code ~ temperature + rainfall}, or NULL."
    ))
  }
  ## Family resolution and the supported family catalogue belong to the
  ## engine. Also allow constructors, names and mixed-family specifications.
  family_ok <- is.function(family) ||
    (is.character(family) && is.null(dim(family)) && length(family) > 0L &&
       !anyNA(family) && all(nzchar(trimws(family)))) ||
    (is.list(family) && !is.data.frame(family) && length(family) > 0L &&
       (inherits(family, "family") || !is.null(family[["family"]]) ||
          all(vapply(family, function(z) {
            is.function(z) || inherits(z, "family") ||
              (is.list(z) && !is.null(z[["family"]])) ||
              (is.character(z) && length(z) == 1L && !is.na(z) &&
                 nzchar(trimws(z)))
          }, logical(1)))))
  if (!family_ok) {
    cli::cli_abort(c(
      "family must be a valid family specification.",
      "x" = "The supplied family is empty or has an unsupported structure.",
      ">" = "Supply a family object such as gaussian() or binomial()."
    ))
  }

  ## Response mode (issue #399 GAP-7). Under response = "include" the NA cells
  ## must SURVIVE the pivot so gllvmTMB()'s is_y_observed machinery can mask
  ## them out of the likelihood (and predict_missing() can return them);
  ## stripping them unconditionally silently defeated response = "include".
  ## Gate both the weight replication and the NA-cell strip on the mode,
  ## mirroring the traits() LHS path (R/traits-keyword.R).
  dots <- list(...)
  dot_names <- names(dots)
  named <- dot_names[!is.na(dot_names) & nzchar(dot_names)]
  if (anyDuplicated(named) || any(named %in% c("data", "formula", "unit"))) {
    cli::cli_abort(c(
      "Duplicated or reserved arguments in ... are not allowed.",
      "x" = "The wide wrapper supplies formula, data and unit itself.",
      ">" = "Remove repeated arguments and use gllvmTMB() directly for a custom long-data call."
    ))
  }
  ## These are not additional wrapper formals. Validate explicitly supplied
  ## values without consuming, renaming or otherwise rewriting forwarded dots.
  if ("q" %in% named && !is.null(dots[["q"]])) {
    .wide_check_rank(dots[["q"]], "q")
  }
  for (arg in intersect(c("unit_col", "trait_col", "response_col"), named)) {
    z <- dots[[arg]]
    if (!is.null(z) && (!is.character(z) || !is.null(dim(z)) ||
        length(z) != 1L || is.na(z) || !nzchar(trimws(z)))) {
      cli::cli_abort(c(
        "{arg} must be a single non-empty column name.",
        "x" = "The supplied column identifier is invalid.",
        ">" = "Supply one non-missing character string or omit the argument."
      ))
    }
  }
  column_args <- dots[intersect(c("unit_col", "trait_col", "response_col"), named)]
  column_names <- unlist(column_args, use.names = FALSE)
  if (anyDuplicated(column_names)) {
    cli::cli_abort(c(
      "unit_col, trait_col and response_col must be distinct.",
      "x" = "Multiple roles refer to the same column name.",
      ">" = "Use different column names for units, traits and responses."
    ))
  }
  site_id <- dots[["site_id"]]
  if (!is.null(site_id) && (!is.atomic(site_id) || !is.null(dim(site_id)) ||
      length(site_id) != n_sites || anyNA(site_id) ||
      (is.numeric(site_id) && any(!is.finite(site_id))) ||
      any(!nzchar(trimws(as.character(site_id)))) || anyDuplicated(site_id))) {
    cli::cli_abort(c(
      "site_id must identify each row of Y uniquely.",
      "x" = "Expected {n_sites} distinct, non-missing unit labels.",
      ">" = "Supply one finite, non-empty identifier per unit, or omit site_id."
    ))
  }
  miss <- dots[["missing"]]
  miss_mode <- if (is.list(miss)) miss[["response"]] else NULL
  drop_na_cells <- !(is.character(miss_mode) && is.null(dim(miss_mode)) &&
                     length(miss_mode) == 1L && isTRUE(miss_mode == "include"))
  n_obs <- if (drop_na_cells) sum(!is.na(Y)) else length(Y)

  offset <- dots[["offset"]]
  if (!is.null(offset)) {
    offset_shape <- if (is.null(dim(offset))) {
      length(offset) %in% c(1L, n_sites, length(Y), n_obs)
    } else {
      is.matrix(offset) && identical(dim(offset), dim(Y))
    }
    if (!is.numeric(offset) || !offset_shape || any(!is.finite(offset))) {
      cli::cli_abort(c(
        "offset must be numeric, finite and aligned with Y.",
        "x" = "The offset has an incompatible type, shape or non-finite entries.",
        ">" = "Supply a finite scalar, a unit or observation vector, a matrix matching Y, or NULL."
      ))
    }
  }

  ## Keep the shared normaliser authoritative for weighting semantics,
  ## including masked-cell sentinels, all-zero weights and scalar handling.
  if (inherits(weights, "Matrix") ||
      (is.data.frame(weights) && all(vapply(weights, function(z) {
        is.null(dim(z)) && is.numeric(z)
      }, logical(1))))) {
    weights <- as.matrix(weights)
  }
  if (!is.null(weights) && (!is.numeric(weights) ||
      (!is.null(dim(weights)) && !is.matrix(weights)))) {
    cli::cli_abort(c(
      "weights must be numeric.",
      "x" = "Only scalar, row-vector and two-dimensional per-cell weights are supported.",
      ">" = "Supply NULL, a numeric scalar, a vector of length nrow(Y), or a matrix matching Y."
    ))
  }
  w_long <- tryCatch(
    normalise_weights(
      weights = weights,
      response_shape = "wide_matrix",
      n_obs = n_obs,
      n_units = n_sites,
      n_traits = n_species,
      ## Always pass the NA mask (both modes) so the weights/Y NA-alignment is
      ## validated; in include mode the normaliser keeps masked cells with a
      ## finite sentinel rather than flowing their NA into validation (#589).
      na_mask = is.na(Y),
      drop_masked = drop_na_cells
    ),
    error = function(e) {
      ## Retain existing typed conditions and their diagnostics when they
      ## already provide actionable guidance.
      msg <- conditionMessage(e)
      if (grepl("(^|\n)[[:blank:]]*(>|→|➜|›|❯|↳|➤)[[:blank:]]+", msg)) {
        rlang::cnd_signal(e)
      }
      cli::cli_abort(c(
        "Invalid weights for the wide response matrix.",
        "x" = "{msg}",
        ">" = "Use finite non-negative weights of the documented shape and align per-cell NA values with Y."
      ), class = setdiff(class(e), c("error", "condition")), parent = e)
    }
  )

  long_df <- data.frame(
    site = factor(rep(rownames(Y), n_species), levels = rownames(Y)),
    species = factor(rep(colnames(Y), each = n_sites), levels = colnames(Y)),
    value = as.numeric(Y),
    stringsAsFactors = FALSE
  )
  long_df$trait <- long_df$species
  long_df$site_species <- factor(paste(
    long_df$site,
    long_df$species,
    sep = "_"
  ))

  if (!is.null(X)) {
    X$site <- factor(rownames(Y), levels = rownames(Y))
    x_match <- match(long_df$site, X$site)
    x_cols <- setdiff(names(X), "site")
    if (length(x_cols) > 0L) {
      long_df <- cbind(long_df, X[x_match, x_cols, drop = FALSE])
    }
  }

  ## NA-cell filtering. Under the default response = "drop" the stacked
  ## response cannot contain NA rows, so drop NA-Y rows here (normalise_weights()
  ## above applied the same mask to w_long). Under response = "include" the NA
  ## cells are kept (drop_na_cells = FALSE, computed above) so gllvmTMB() masks
  ## them out of the likelihood instead of dropping them (issue #399 GAP-7).
  if (drop_na_cells && anyNA(long_df$value)) {
    keep <- !is.na(long_df$value)
    long_df <- long_df[keep, , drop = FALSE]
    attr(long_df, "gllvmTMB_all_na_units") <- .empty_factor_levels(long_df$site)
  }

  ## Build formula
  rhs_text <- "0 + trait"
  if (!is.null(formula_extra)) {
    extra_text <- as.character(formula_extra)[2L] # strip leading ~
    if (!grepl("^\\s*1\\s*$", extra_text)) {
      rhs_text <- paste0(rhs_text, " + (0 + trait):(", extra_text, ")")
    }
  }
  rhs_text <- paste0(
    rhs_text,
    " + latent(0 + trait | site, d = ",
    as.integer(d),
    ")"
  )
  if (!is.null(phylo_vcv)) {
    rhs_text <- paste0(
      rhs_text,
      " + phylo_latent(species, d = ",
      as.integer(d),
      ")"
    )
  }

  fmla <- stats::as.formula(paste("value ~", rhs_text))

  ## gllvmTMB() looks the `weights` expression up in `data` first, so use a
  ## name that a column of `X` will not share.
  .gllvmTMB_w_long <- w_long
  gllvmTMB(
    fmla,
    data = long_df,
    unit = "site",
    family = family,
    phylo_vcv = phylo_vcv,
    weights = .gllvmTMB_w_long,
    REML = REML,
    ...
  )
}

.wide_check_rank <- function(z, arg) {
  if (!is.numeric(z) || !is.null(dim(z)) || length(z) != 1L ||
      !is.finite(z) || z < 1 || z > .Machine$integer.max || z != round(z)) {
    cli::cli_abort(c(
      "{arg} (latent rank) must be a single positive integer.",
      "x" = "The supplied rank cannot be represented as a positive R integer.",
      ">" = "Supply one finite whole number, for example 1 or 2."
    ))
  }
  invisible(NULL)
}

.wide_check_names <- function(nm, what) {
  if (anyNA(nm) || any(!nzchar(trimws(nm))) || anyDuplicated(nm)) {
    cli::cli_abort(c(
      "{what} must be unique and non-empty.",
      "x" = "Missing, blank or duplicate names make the wide pivot ambiguous.",
      ">" = "Assign distinct, non-missing names before calling gllvmTMB_wide()."
    ))
  }
  invisible(NULL)
}
