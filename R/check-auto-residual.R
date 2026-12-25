## Phase 1b safeguard for the `extract_correlations()` /
## `extract_Sigma()` / `extract_Omega()` `link_residual = "auto"`
## default (Emmy persona consult 2026-05-14, captured in
## `docs/dev-log/after-task/2026-05-14-phase-1a-batch-d.md`).
##
## The "auto" path adds a per-family link-residual variance to the
## diagonal of the implied trait Sigma before computing correlations.
## Two configurations make that addition incoherent:
##
##   (a) **Within-trait family mixing.** A single trait carries rows
##       from more than one family (e.g., some rows fit as binomial,
##       others as poisson on the same trait). `link_residual_per_trait()`
##       (`R/extract-sigma.R`) picks the modal family and warns, but
##       the per-trait link-residual is then computed for ONE family
##       while the other family's rows still contribute to the trait
##       block of Sigma. The reported correlation is misleading.
##
##   (b) **Ordinal traits are NOT a problem.** The threshold model's
##       liability residual (1 for probit, pi^2/3 for logit) is not
##       estimated; it is added to Sigma exactly once, and only by the
##       `link_residual = "auto"` path (`link_residual_per_trait()` in
##       `R/extract-sigma.R`, fids 14 and 20). `link_residual = "none"`
##       drops it, which makes the unit-tier correlation matrix +/-1
##       (issue #1400). Ordinal traits therefore need no warning.
##
## `check_auto_residual()` inspects the fit and:
##   - errors on (a) -- it is a genuine modelling incoherence.
##   - is silent on ordinal traits (b); "auto" is the correct setting.
##   - is silent when (a) is absent.
##
## Designed to be callable directly by users for introspection AND
## by future internal pre-flight checks inside the extractors.

#' Check whether `link_residual = "auto"` is coherent for this fit
#'
#' Inspects the fit's per-row family vector and flags the one configuration
#' that makes the `link_residual = "auto"` path incoherent: within-trait
#' family mixing, which errors. Ordinal traits do not warn: the liability
#' residual (1 for [ordinal_probit()], pi^2/3 for [ordinal_logit()]) enters
#' the total covariance only through `"auto"`, so `"auto"` is the correct
#' setting and `link_residual = "none"` would drop it and give unit-tier
#' correlations of exactly +/-1.
#'
#' @param fit A fit returned by [gllvmTMB()].
#'
#' @return Invisibly, a list with components `status` (one of `"ok"`,
#'   `"warn"`, or `"err"` -- though the `"err"` path is unreachable
#'   from a successful return because `cli::cli_abort` halts) and
#'   `messages` (a character vector of human-readable findings; empty
#'   when `status = "ok"`).
#'
#' @section Side effects:
#'   - `"err"` path: `cli::cli_abort` is fired and the function does
#'     not return.
#'   - `"warn"` path: reserved; no configuration currently reaches it.
#'   - `"ok"` path: silent.
#'
#' @seealso [extract_correlations()], [extract_Sigma()], [extract_Omega()].
#'
#' @export
check_auto_residual <- function(fit) {
  if (missing(fit)) {
    .gllvmTMB_auto_residual_invalid("A fitted model is required.")
  }
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  if (!.gllvmTMB_auto_residual_record(fit)) {
    .gllvmTMB_auto_residual_invalid("The fitted model has invalid storage.")
  }
  td <- fit[["tmb_data"]]
  if (!.gllvmTMB_auto_residual_record(td)) {
    .gllvmTMB_auto_residual_invalid("The fit has missing or malformed tmb_data.")
  }
  ## This check does not require a report and must not trigger an expensive
  ## report evaluation. Reject corrupt cached reports, but allow older fits
  ## with no cache and implementations exposing a report function.
  report <- fit[["report"]]
  if (!is.null(report) && !is.function(report) &&
      !.gllvmTMB_auto_residual_record(report)) {
    .gllvmTMB_auto_residual_invalid("The fit has a malformed report.")
  }

  fids <- td[["family_id_vec"]]
  tids <- td[["trait_id"]]
  ok <- list(status = "ok", messages = character())
  if (is.null(fids)) {
    ## Legacy single-family fits may only store a scalar family_id.
    ## Do not invent row assignments or infer them from the response.
    fid <- td[["family_id"]]
    if (!is.null(fid) && (length(fid) != 1L ||
        !.gllvmTMB_auto_residual_ids(fid) ||
        anyNA(.family_name_from_id(fid)))) {
      .gllvmTMB_auto_residual_invalid("The fit has an invalid or unknown family_id.")
    }
    if (!is.null(tids) && !.gllvmTMB_auto_residual_ids(tids)) {
      .gllvmTMB_auto_residual_invalid("The fit has invalid zero-based trait_id values.")
    }
    return(invisible(ok))
  }
  if (!.gllvmTMB_auto_residual_ids(fids) ||
      anyNA(.family_name_from_id(unique(fids)))) {
    .gllvmTMB_auto_residual_invalid(
      "family_id_vec must contain known, finite, non-negative integer family IDs without missing values."
    )
  }
  if (is.null(tids)) {
    ## Preserve the older-fit fallback when there is no trait assignment.
    ## A single family cannot mix within a trait; multiple families cannot
    ## safely be certified without the corresponding trait IDs.
    if (length(unique(fids)) > 1L) {
      .gllvmTMB_auto_residual_invalid("Missing trait_id for a multi-family family_id_vec.")
    }
    return(invisible(ok))
  }
  if (!.gllvmTMB_auto_residual_ids(tids)) {
    .gllvmTMB_auto_residual_invalid(
      "trait_id must contain finite, non-negative integer IDs without missing values."
    )
  }
  if (length(fids) != length(tids)) {
    .gllvmTMB_auto_residual_invalid("family_id_vec and trait_id must have the same length.")
  }
  if (!length(tids)) {
    return(invisible(ok))
  }

  data <- fit[["data"]]
  trait_col <- fit[["trait_col"]]
  if (!(is.data.frame(data) || .gllvmTMB_auto_residual_record(data)) ||
      !is.character(trait_col) || !is.null(dim(trait_col)) ||
      length(trait_col) != 1L || is.na(trait_col) || !nzchar(trait_col) ||
      !(trait_col %in% names(data))) {
    .gllvmTMB_auto_residual_invalid("The fit has a missing or invalid data or trait_col field.")
  }
  trait <- data[[trait_col]]
  trait_names <- levels(trait)
  if (!is.factor(trait) || !is.null(dim(trait)) ||
      !length(trait_names) || anyNA(trait_names) ||
      any(!nzchar(trait_names)) || anyDuplicated(trait_names) > 0L) {
    .gllvmTMB_auto_residual_invalid("The trait column must be a factor with valid, unique levels.")
  }
  Tn <- length(trait_names)
  ## Check the zero-based IDs before adding one, avoiding integer overflow
  ## and silently discarded rows outside the fitted trait range.
  if (any(tids >= Tn)) {
    .gllvmTMB_auto_residual_invalid("A zero-based trait_id is outside the fitted trait levels.")
  }
  tids_1 <- as.integer(tids) + 1L

  ## ---- check (a): within-trait family mixing -----------------------------
  mixed_traits <- character()
  mixed_details <- character()
  for (t in seq_len(Tn)) {
    rows_t <- which(tids_1 == t)
    if (length(rows_t) == 0L) {
      next
    }
    fams_t <- unique(fids[rows_t])
    if (length(fams_t) > 1L) {
      mixed_traits <- c(mixed_traits, trait_names[t])
      ## Interpolate the label as a value, never as cli markup or an R
      ## expression. Trait names may themselves contain braces or spaces.
      mixed_details <- c(
        mixed_details,
        paste0(
          "Trait {.val {mixed_traits[", length(mixed_traits),
          "]}} has rows from families ",
          paste(.family_name_from_id(fams_t), collapse = ", "),
          "."
        )
      )
    }
  }

  if (length(mixed_traits) > 0L) {
    cli::cli_abort(
      c(
        "Within-trait family mixing is incoherent for {.code link_residual = \"auto\"}.",
        "x" = "{length(mixed_traits)} trait{?s} carr{?ies/y} rows from multiple families.",
        stats::setNames(mixed_details, rep("i", length(mixed_details))),
        ">" = "Either separate the offending traits into single-family blocks, or pass {.code link_residual = \"none\"} to skip the per-family residual addition."
      ),
      class = "gllvmTMB_auto_residual_incoherent"
    )
  }

  ## Ordinal (14, 20) single-family traits deliberately produce no warning:
  ## their liability variance is added exactly once by "auto" (#1400).
  invisible(ok)
}

.gllvmTMB_auto_residual_record <- function(x) {
  is.environment(x) || (is.list(x) && !is.data.frame(x) && is.null(dim(x)))
}

.gllvmTMB_auto_residual_ids <- function(x) {
  (is.integer(x) || is.double(x)) && !is.object(x) && is.null(dim(x)) &&
    all(is.finite(x)) && all(x >= 0) && all(x <= .Machine$integer.max) &&
    all(x == trunc(x))
}

.gllvmTMB_auto_residual_invalid <- function(reason) {
  cli::cli_abort(
    c(
      "Cannot check {.code link_residual = \"auto\"}: {reason}",
      ">" = "Refit with {.fn gllvmTMB} and verify the family IDs and zero-based trait assignments before extracting correlations."
    ),
    class = "gllvmTMB_auto_residual_invalid_fit"
  )
}

## Map family integer ids back to their canonical names. Mirrors the
## inverse of `family_to_id()` in `R/fit-multi.R`; kept local here
## so this safeguard does not depend on internal helpers.
## Unknown or malformed elements have no canonical name. Preserve their
## positions as NA_character_ rather than truncating, dropping or recycling
## them. The public check rejects such IDs before grouping the rows.
.family_name_from_id <- function(ids) {
  labels <- c(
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
    "20" = "ordinal_logit"
  )
  out <- rep.int(NA_character_, length(ids))
  if (!length(ids) || !is.null(dim(ids)) || is.object(ids)) {
    return(out)
  }
  if (is.character(ids)) {
    ## Exact canonical strings were accepted by the original lookup.
    return(unname(labels[ids]))
  }
  if (!(is.integer(ids) || is.double(ids))) {
    return(out)
  }
  valid <- is.finite(ids) & ids >= 0 & ids <= .Machine$integer.max &
    ids == trunc(ids)
  out[valid] <- unname(labels[as.character(as.integer(ids[valid]))])
  out
}
