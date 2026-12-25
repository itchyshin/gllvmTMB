## Two-stage meta-regression utilities.
##
## The legacy two-stage workflow (`fit_trait_stage1`, `fit_site_meta`)
## was deprecated in 0.1.x and dropped in 0.2.0; users should call
## `gllvmTMB()` directly with `phylo_scalar(species)` /
## `phylo_latent(species, d = K)` for stage-1 phylogenetic fits, then
## stage-2 multivariate fits with `meta_V(V = V)`.
##
## What remains here is `block_V()`, the small helper that builds a
## block-diagonal sampling-variance matrix to feed `meta_V()`.

#' Build a block-diagonal sampling-variance matrix V
#'
#' Constructs a block-diagonal `n x n` matrix V suitable for the
#' [meta_V()] / `equalto()` covstruct in [gllvmTMB()], where
#' rows belonging to the same `study_id` are correlated and rows
#' from different studies are independent. Each block is a compound-
#' symmetric covariance matrix
#' \eqn{\mathbf{V}_s = \mathbf{D}_s^{1/2} \mathbf{R}_s \mathbf{D}_s^{1/2}}
#' with \eqn{\mathbf{D}_s = \mathrm{diag}(\sigma^2_{s1}, \ldots)} the
#' per-row sampling variances within study \eqn{s} and \eqn{\mathbf{R}_s}
#' the within-study correlation matrix (1 on the diagonal,
#' `rho_within` on the off-diagonal).
#'
#' Use this when you have multiple effect sizes per study (multiple
#' outcomes, multiple traits per individual, etc.) and the within-study
#' sampling errors share a common cause. The independent-rows / single-
#' effect-per-study case is `block_V(..., rho_within = 0)`, which
#' equals `diag(sampling_var)`.
#'
#' @param study_id A factor (or coercible to one) identifying which
#'   study each row belongs to. Rows with the same `study_id` form a
#'   block in V.
#' @param sampling_var Numeric vector of finite per-row sampling variances,
#'   length `length(study_id)`. Drop rows with a missing or infinite
#'   variance first.
#' @param rho_within Either a single numeric in (-1, 1) used for every
#'   study's off-diagonals, or a named numeric vector with one entry
#'   per `study_id` level (allowing study-specific within-study
#'   correlations). Default 0.5 - a common ad-hoc choice in ecology
#'   meta-analyses when the true rho is unknown but plausibly moderate.
#'
#' @return A symmetric `n x n` covariance matrix, positive-definite for
#'   strictly positive sampling variances and positive-semidefinite when
#'   any sampling variance is zero.
#'
#' @seealso [meta_V()] for the canonical keyword that consumes
#'   the matrix produced here.
#' @examples
#' set.seed(1)
#' df <- data.frame(
#'   study = factor(rep(paste0("s", 1:3), each = 2)),
#'   var   = c(0.04, 0.05, 0.06, 0.04, 0.05, 0.07)
#' )
#' V <- block_V(df$study, df$var, rho_within = 0.5)
#' round(V, 3)
#' @export
block_V <- function(study_id, sampling_var, rho_within = 0.5) {
  if (missing(study_id) || !is.atomic(study_id) || !is.null(dim(study_id)) ||
      length(study_id) == 0L || is.complex(study_id) || is.raw(study_id)) {
    cli::cli_abort(c(
      "study_id must be a non-empty vector or factor.",
      "x" = "A study identifier is required for every observation.",
      ">" = "Supply a one-dimensional vector of study labels, not a matrix or list."
    ))
  }
  if (anyNA(study_id)) {
    cli::cli_abort(c(
      "{.arg study_id} must not contain NA.",
      "x" = "Missing study labels cannot be assigned to covariance blocks.",
      ">" = "Drop or impute the missing study labels before calling {.fn block_V}."
    ))
  }
  if ((is.numeric(study_id) && any(!is.finite(study_id))) ||
      anyNA(as.character(study_id)) ||
      any(!nzchar(trimws(as.character(study_id))))) {
    cli::cli_abort(c(
      "study_id must contain finite, non-empty study labels.",
      "x" = "An infinite, missing or blank identifier cannot identify a study.",
      ">" = "Replace invalid identifiers with distinct, meaningful study labels."
    ))
  }
  ## Unused factor levels have no rows and impose no covariance constraints.
  study_id <- if (is.factor(study_id)) droplevels(study_id) else factor(study_id)
  n <- length(study_id)
  if (missing(sampling_var) || !is.numeric(sampling_var) ||
      !is.null(dim(sampling_var))) {
    cli::cli_abort(c(
      "sampling_var must be a numeric vector.",
      "x" = "Sampling variances cannot be factors, lists or arrays.",
      ">" = "Supply one numeric sampling variance per study_id entry."
    ))
  }
  if (length(sampling_var) != n) {
    cli::cli_abort(c(
      "length(sampling_var) must equal length(study_id) (got {length(sampling_var)} vs {n}).",
      "x" = "The study labels and sampling variances are not aligned.",
      ">" = "Supply exactly one sampling variance for each study_id entry."
    ))
  }
  if (anyNA(sampling_var)) {
    cli::cli_abort(c(
      "{.arg sampling_var} must not contain NA.",
      "x" = "Missing or NaN sampling variances cannot form a covariance matrix.",
      ">" = "Drop or impute the missing sampling variances before calling {.fn block_V}."
    ))
  }
  if (any(is.infinite(sampling_var))) {
    cli::cli_abort(c(
      "{.arg sampling_var} must be finite.",
      "x" = "{sum(is.infinite(sampling_var))} entr{?y is/ies are} infinite.",
      "i" = "An infinite variance gives infinite or NaN entries in the matrix.",
      ">" = "Drop those rows from the data, {.arg study_id} and {.arg sampling_var} before calling {.fn block_V}."
    ))
  }
  if (any(sampling_var < 0)) {
    cli::cli_abort(c(
      "All sampling_var entries must be non-negative.",
      "x" = "A negative sampling variance has no real standard deviation.",
      ">" = "Correct negative entries or remove the corresponding observations."
    ))
  }
  if (!is.numeric(rho_within) || !is.null(dim(rho_within)) ||
      length(rho_within) == 0L) {
    cli::cli_abort(c(
      "rho_within must be a non-empty numeric vector.",
      "x" = "A scalar correlation or named study-specific correlations are required.",
      ">" = "Supply one numeric value or a named numeric vector with one value per study."
    ))
  }
  if (anyNA(rho_within)) {
    cli::cli_abort(c(
      "{.arg rho_within} must not contain NA.",
      "x" = "Missing or NaN correlations cannot define a covariance block.",
      ">" = "Supply a complete within-study correlation, or one named value per study, with no missing entries."
    ))
  }
  if (any(!is.finite(rho_within)) || any(rho_within <= -1) ||
      any(rho_within >= 1)) {
    cli::cli_abort(c(
      "All rho_within entries must lie strictly in (-1, 1).",
      "x" = "Each within-study correlation must be finite and strictly between -1 and 1.",
      ">" = "Replace out-of-range correlations with valid values, for example 0.5."
    ))
  }

  if (length(rho_within) == 1L) {
    ## A scalar broadcasts even when extraction retained a name.
    rho_vec <- stats::setNames(
      rep(as.numeric(rho_within), nlevels(study_id)),
      levels(study_id)
    )
  } else {
    rho_names <- names(rho_within)
    if (is.null(rho_names)) {
      cli::cli_abort(c(
        "If {.arg rho_within} is a vector, it must be named with study levels.",
        "x" = "Unnamed correlations cannot be matched reliably to studies.",
        ">" = "Name each correlation with its study label or pass one scalar."
      ))
    }
    if (anyNA(rho_names) || any(!nzchar(trimws(rho_names))) ||
        anyDuplicated(rho_names)) {
      cli::cli_abort(c(
        "rho_within names must be unique and non-empty.",
        "x" = "Missing, blank or duplicate names make study correlations ambiguous.",
        ">" = "Give every rho_within entry a different, non-missing study label."
      ))
    }
    miss <- setdiff(levels(study_id), rho_names)
    if (length(miss) > 0L) {
      cli::cli_abort(c(
        "Missing rho_within entries for studies: {.val {miss}}.",
        "x" = "Not every observed study has a within-study correlation.",
        ">" = "Add the missing named correlations or use one scalar for all studies."
      ))
    }
    rho_vec <- rho_within[levels(study_id)]
  }

  V <- matrix(0, nrow = n, ncol = n)
  sd_vec <- sqrt(sampling_var)
  for (s in levels(study_id)) {
    idx <- which(study_id == s)
    rho <- rho_vec[[s]]
    m <- length(idx)
    if (m == 1L) {
      V[idx, idx] <- sampling_var[idx]
    } else {
      ## The two correlation eigenvalues are 1 - rho and 1 + (m - 1)*rho.
      ## Strict bounds guarantee positive definiteness for positive variances.
      ## Retain the legacy zero-variance boundary: such rows and columns are
      ## zero and the resulting covariance is positive semidefinite.
      lower_bound <- -1 / (m - 1)
      if (rho <= lower_bound) {
        cli::cli_abort(c(
          "{.arg rho_within} for study {.val {s}} is too negative for a positive-definite block.",
          "x" = "A compound-symmetric {m}x{m} block needs {.code rho > {round(lower_bound, 4)}} (got {rho}).",
          "i" = "The eigenvalue {.code 1 + (m - 1) * rho} must be positive.",
          ">" = "Increase this study's rho_within above -1 / (m - 1), or use zero."
        ))
      }
      ## Avoid diag(x)'s scalar-size interpretation and cubic matrix products.
      ## Multiply standard deviations before scaling by rho: scaling a tiny
      ## standard deviation first can underflow a representable covariance.
      ## Mirror one triangle for exact symmetry.
      sd_s <- sd_vec[idx]
      Vs <- outer(sd_s, sd_s) * rho
      Vs[lower.tri(Vs)] <- t(Vs)[lower.tri(Vs)]
      diag(Vs) <- sampling_var[idx]
      if (any(!is.finite(Vs))) {
        cli::cli_abort(c(
          "sampling_var and rho_within produced a non-finite covariance block.",
          "x" = "The sampling covariance for study {.val {s}} exceeds numeric range.",
          ">" = "Rescale the sampling variances to a representable range before calling block_V()."
        ))
      }
      V[idx, idx] <- Vs
    }
  }
  V
}
