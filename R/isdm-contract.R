## -------------------------------------------------------------------------
## Developer-only input contract for the two-source iSDM preparation lane.
##
## This does not construct a gllvmTMB fit.  It only makes the observation
## contract explicit before a future likelihood can consume it.
## -------------------------------------------------------------------------

.isdm_abort <- function(message, guidance = "Correct the indicated iSDM input and retry with the documented row contract.") {
  cli::cli_abort(c("{message}", ">" = "{guidance}"))
}

.isdm_numeric_vector <- function(x, n) {
  ## A one-column matrix, such as `X %*% beta`, is a vector here.
  is.numeric(x) && is.atomic(x) &&
    (length(dim(x)) < 2L || (length(dim(x)) == 2L && dim(x)[2L] == 1L)) &&
    length(x) == n && all(is.finite(x))
}

.isdm_positive_integer <- function(x) {
  .isdm_numeric_vector(x, 1L) && x >= 1 &&
    x <= .Machine$integer.max && x == floor(x)
}

.isdm_flag <- function(x) {
  is.logical(x) && is.null(dim(x)) && length(x) == 1L && !is.na(x)
}

.isdm_labels <- function(x, n) {
  (is.character(x) || is.factor(x) || is.numeric(x)) &&
    is.null(dim(x)) && length(x) == n && !anyNA(x) &&
    (!is.numeric(x) || all(is.finite(x))) &&
    all(nzchar(trimws(as.character(x))))
}

.isdm_require_matrix <- function(x, name, n_rows, allow_na = FALSE) {
  if (!.isdm_positive_integer(n_rows) || !.isdm_flag(allow_na)) {
    .isdm_abort("n_rows must be a positive integer and allow_na must be one non-missing logical value.",
                "Supply the number of observations and a scalar TRUE or FALSE missingness policy.")
  }
  if (is.data.frame(x)) {
    x <- as.matrix(x)
  }
  if (
    !is.matrix(x) ||
      !is.numeric(x) ||
      nrow(x) != n_rows ||
      ncol(x) < 1L ||
      any(!is.finite(x) & !(allow_na & is.na(x)))
  ) {
    .isdm_abort(sprintf(
      "%s must be a finite numeric matrix/data frame with one row per observation.",
      name
    ))
  }
  if (
    is.null(colnames(x)) ||
      anyNA(colnames(x)) ||
      any(!nzchar(trimws(colnames(x)))) ||
      anyDuplicated(colnames(x))
  ) {
    .isdm_abort(sprintf("%s must have unique, non-empty column names.", name))
  }
  x
}

.isdm_require_id <- function(x, name, allow_missing = FALSE) {
  if (!.isdm_flag(allow_missing) || !is.atomic(x) || !is.null(dim(x)) ||
      !length(x) || !(is.character(x) || is.factor(x) || is.numeric(x) || is.logical(x)) ||
      (is.numeric(x) && !allow_missing && any(is.nan(x) | is.infinite(x)))) {
    .isdm_abort(sprintf("%s must be a one-dimensional identifier vector.", name),
                "Use finite identifiers and reserve NA for explicitly optional identifiers.")
  }
  x <- as.character(x)
  missing <- is.na(x) | !nzchar(trimws(x))
  if (any(!is.na(x) & grepl("\r", x, fixed = TRUE))) {
    .isdm_abort(sprintf("%s must not contain carriage returns.", name),
                "Remove carriage returns from identifiers before constructing observation keys.")
  }
  if (any(missing) && !allow_missing) {
    .isdm_abort(sprintf("%s must be present for every applicable row.", name))
  }
  x
}

#' Prepare the private two-source iSDM row contract
#' @keywords internal
#' @noRd
.prepare_isdm_contract <- function(rows, X, B) {
  if (!is.data.frame(rows) || nrow(rows) == 0L) {
    .isdm_abort("rows must be a non-empty data frame in long format.")
  }
  if (anyNA(names(rows)) || anyDuplicated(names(rows)) ||
      any(!nzchar(trimws(names(rows))))) {
    .isdm_abort("rows must have unique, non-empty column names.",
                "Name each long-table column exactly once before preparing the contract.")
  }

  required <- c(
    "cell_id",
    "source",
    "survey_event_id",
    "branch",
    "value",
    "support"
  )
  missing <- setdiff(required, names(rows))
  if (length(missing)) {
    .isdm_abort(sprintf(
      "rows is missing required column(s): %s.",
      paste(missing, collapse = ", ")
    ))
  }
  trait_cols <- intersect(c("trait", "species"), names(rows))
  if (length(trait_cols) != 1L) {
    .isdm_abort(
      "rows must contain exactly one species identifier column: trait or species."
    )
  }

  n <- nrow(rows)
  X <- .isdm_require_matrix(X, "X", n)
  B <- .isdm_require_matrix(B, "B", n, allow_na = TRUE)

  out <- rows
  out$cell_id <- .isdm_require_id(out$cell_id, "cell_id")
  out$trait <- .isdm_require_id(out[[trait_cols]], trait_cols)
  out$source <- tolower(.isdm_require_id(out$source, "source"))
  if (any(!out$source %in% c("gbif", "survey"))) {
    .isdm_abort("source must be either 'gbif' or 'survey'.")
  }
  if (!all(c("gbif", "survey") %in% out$source)) {
    .isdm_abort(
      "a two-source iSDM contract requires both gbif and survey rows."
    )
  }

  out$survey_event_id <- .isdm_require_id(
    out$survey_event_id,
    "survey_event_id",
    allow_missing = TRUE
  )
  survey <- out$source == "survey"
  gbif <- out$source == "gbif"
  if (
    any(
      is.na(out$survey_event_id[survey]) | !nzchar(trimws(out$survey_event_id[survey]))
    )
  ) {
    .isdm_abort("survey rows must carry a non-missing survey_event_id.")
  }
  if (
    any(!is.na(out$survey_event_id[gbif]) & nzchar(out$survey_event_id[gbif]))
  ) {
    .isdm_abort("gbif rows must not carry a survey_event_id.")
  }

  out$branch <- tolower(.isdm_require_id(out$branch, "branch"))
  if (any(!out$branch %in% c("pa", "count"))) {
    .isdm_abort("branch must be either 'pa' or 'count'.")
  }
  if (any(gbif & out$branch != "count")) {
    .isdm_abort("gbif rows must use the count/Poisson branch.")
  }
  survey_branches <- unique(out$branch[survey])
  if (length(survey_branches) != 1L) {
    .isdm_abort(paste0(
      "a two-source iSDM fit admits exactly one survey branch; ",
      "fit pa and count survey events in separate branch-pure models."
    ))
  }
  .isdm_validate_response(out, n)
  pa <- out$branch == "pa"
  out$log_support <- log(out$support)
  out$family <- ifelse(pa, "binomial", "poisson")
  out$link <- ifelse(pa, "cloglog", "log")

  ## A survey observation has one response representation.  In particular, a
  ## presence/absence row derived from a count cannot accompany the count row.
  survey_key <- paste(
    out$cell_id[survey],
    out$trait[survey],
    out$survey_event_id[survey],
    sep = "\r"
  )
  if (anyDuplicated(survey_key)) {
    .isdm_abort(paste0(
      "survey rows must be unique by cell_id, trait, and survey_event_id; ",
      "do not add a count-derived pa duplicate."
    ))
  }

  ## B is an observation-process design matrix: it is defined only for GBIF
  ## rows.  Survey rows must explicitly be NA so a future fit cannot silently
  ## borrow their ecological covariates as sampling-bias covariates.
  if (any(!is.na(B[survey, , drop = FALSE]))) {
    .isdm_abort("B is GBIF-only: survey rows must be NA in every B column.")
  }
  if (any(!is.finite(B[gbif, , drop = FALSE]))) {
    .isdm_abort("B must be finite for every gbif row.")
  }

  ## The ecological design is cell-level: all GBIF and survey rows linked to
  ## one cell must receive exactly the same environmental predictors.
  cell_rows <- split(seq_len(n), out$cell_id)
  x_varies_within_cell <- vapply(
    cell_rows,
    function(idx) any(vapply(
      seq_len(ncol(X)),
      function(k) any(X[idx, k] != X[idx[[1L]], k]),
      logical(1L)
    )),
    logical(1L)
  )
  if (any(x_varies_within_cell)) {
    .isdm_abort(
      "X is ecological and cell-level: it must be identical across all rows sharing cell_id."
    )
  }

  list(
    rows = out,
    X = X,
    B = B,
    B_gbif = B[gbif, , drop = FALSE],
    gbif_row = which(gbif),
    survey_row = which(survey)
  )
}

## Keep the independent likelihood and preparation lane on the same support.
.isdm_validate_response <- function(rows, n) {
  value <- rows[["value"]]
  support <- rows[["support"]]
  branch <- rows[["branch"]]
  if (!.isdm_numeric_vector(value, n)) {
    .isdm_abort("value must be finite and numeric.",
                "Supply one finite numeric response per observation.")
  }
  if (any(branch == "pa" & !(value %in% c(0, 1)))) {
    .isdm_abort("pa rows must have binary 0/1 values.",
                "Encode absence as 0 and presence as 1.")
  }
  if (any(branch == "count" & (value < 0 | value != floor(value)))) {
    .isdm_abort("count rows must have non-negative integer values.",
                "Supply untransformed non-negative counts.")
  }
  if (!.isdm_numeric_vector(support, n) || any(support <= 0)) {
    .isdm_abort("support must be known, finite, and strictly positive.",
                "Provide one positive effort or area measurement per observation.")
  }
  invisible(TRUE)
}

#' Assert the G2d GBIF/first-visit pairing invariant without fitting
#' @keywords internal
#' @noRd
.isdm_assert_gbif_first_visit_pairs <- function(rows, visit) {
  required <- c("cell_id", "trait", "source")
  if (!is.data.frame(rows) || !nrow(rows) || anyDuplicated(names(rows)) ||
      !all(required %in% names(rows)) || !is.numeric(visit) ||
      !is.null(dim(visit)) || length(visit) != nrow(rows)) {
    .isdm_abort("rows and visit must define one source-labelled visit per observation.",
                "Supply a non-empty row table and one numeric visit index per row.")
  }
  cell <- .isdm_require_id(rows[["cell_id"]], "cell_id")
  trait <- .isdm_require_id(rows[["trait"]], "trait")
  source <- .isdm_require_id(rows[["source"]], "source")
  if (any(!source %in% c("gbif", "survey"))) {
    .isdm_abort("source must be either 'gbif' or 'survey'.")
  }
  gbif <- source == "gbif"
  survey_visit <- visit[!gbif]
  if (any(!is.finite(survey_visit)) || any(survey_visit < 1) ||
      any(survey_visit != floor(survey_visit))) {
    .isdm_abort("survey visit indices must be finite positive integers.",
                "Number survey visits from one; use NA only for rows without a survey visit.")
  }
  first_visit <- !gbif & visit == 1L
  if (!any(gbif) || !any(first_visit)) {
    .isdm_abort("G2d requires both GBIF and first-visit survey rows.")
  }
  key <- function(i) paste(cell[i], trait[i], sep = "\r")
  gbif_key <- key(gbif)
  first_key <- key(first_visit)
  if (anyDuplicated(gbif_key) || anyDuplicated(first_key) ||
      !identical(sort(gbif_key), sort(first_key))) {
    .isdm_abort("GBIF and first-visit survey rows must pair exactly by cell_id and trait.")
  }
  invisible(TRUE)
}

#' Whether a G2d scenario must retain exact GBIF/first-visit pairing
#' @keywords internal
#' @noRd
.isdm_requires_exact_first_visit_pairing <- function(scenario) {
  if (!is.character(scenario) || !is.null(dim(scenario)) ||
      length(scenario) != 1L || is.na(scenario) || !nzchar(trimws(scenario))) {
    .isdm_abort("scenario must be one non-missing character value.",
                "Supply a non-empty scenario label, for example ordinary.")
  }
  identical(unname(scenario), "ordinary")
}

#' Independent fixed-predictor observation NLL for the private iSDM contract
#' @keywords internal
#' @noRd
.isdm_observation_nll <- function(rows, eta_ecological, eta_gbif_bias = 0) {
  if (!is.data.frame(rows) || !nrow(rows) || anyDuplicated(names(rows)) ||
      !all(c("source", "branch", "value", "support") %in% names(rows))) {
    .isdm_abort("rows must be the normalised iSDM observation table.",
                "Supply non-empty source, branch, value and support columns.")
  }
  n <- nrow(rows)
  source <- rows[["source"]]
  branch <- rows[["branch"]]
  if (!.isdm_labels(source, n) || any(!source %in% c("gbif", "survey"))) {
    .isdm_abort("source must be either 'gbif' or 'survey'.")
  }
  if (!.isdm_labels(branch, n) || any(!branch %in% c("pa", "count"))) {
    .isdm_abort("branch must be either 'pa' or 'count'.")
  }
  if (any(source == "gbif" & branch != "count")) {
    .isdm_abort("gbif rows must use the count/Poisson branch.")
  }
  .isdm_validate_response(rows, n)
  if (!.isdm_numeric_vector(eta_ecological, n)) {
    .isdm_abort("eta_ecological must be finite with one value per row.",
                "Supply a finite numeric ecological predictor vector aligned with rows.")
  }
  if (.isdm_numeric_vector(eta_gbif_bias, 1L)) {
    eta_gbif_bias <- rep(eta_gbif_bias, n)
  }
  if (!.isdm_numeric_vector(eta_gbif_bias, n)) {
    .isdm_abort("eta_gbif_bias must be finite with one value per row.",
                "Supply a finite numeric scalar or a row-aligned GBIF bias vector.")
  }

  gbif <- rows$source == "gbif"
  log_mu <- log(rows$support) + eta_ecological + ifelse(gbif, eta_gbif_bias, 0)
  if (any(!is.finite(log_mu))) {
    .isdm_abort("The combined iSDM log intensity must be finite.",
                "Rescale the predictors or support to avoid overflow in the linear predictor.")
  }
  log_lik <- numeric(n)
  count <- rows$branch == "count"
  mu <- exp(log_mu)
  log_lik[count] <- stats::dpois(rows$value[count], mu[count], log = TRUE)
  ## Avoid loss of log-scale precision for subnormal or zero intensities.
  tiny_count <- count & mu < .Machine$double.xmin & rows$value > 0
  log_lik[tiny_count] <- rows$value[tiny_count] * log_mu[tiny_count] -
    lgamma(rows$value[tiny_count] + 1)
  pa <- rows$branch == "pa"
  ## log P(Y=0) = -mu, even when 1-exp(-mu) rounds to one.
  absent <- pa & rows$value == 0
  present <- pa & rows$value == 1
  log_lik[absent] <- -mu[absent]
  log_lik[present] <- log(-expm1(-mu[present]))
  tiny_pa <- present & mu < .Machine$double.xmin
  log_lik[tiny_pa] <- log_mu[tiny_pa]
  list(
    nll = -sum(log_lik),
    gbif_nll = -sum(log_lik[gbif]),
    survey_nll = -sum(log_lik[!gbif]),
    log_lik = log_lik
  )
}
