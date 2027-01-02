#' Profile a temporal persistence or decay parameter
#'
#' Profiles the direct native temporal time parameter with all other TMB
#' parameters re-optimized. This is a fitted-parameter likelihood profile, not
#' a calibrated interval or a profile of conditional temporal states.
#'
#' @param object An unreplicated Gaussian `temporal_indep()` fit.
#' @param level Likelihood-ratio confidence level.
#' @param ... Passed to [tmbprofile_wrapper()].
#' @return Named numeric vector with `estimate`, `lower`, and `upper`, on the
#'   AR1 persistence or OU decay-rate scale. `NA` bounds mean the profile did
#'   not establish an endpoint.
#' @export
profile_temporal <- function(object, level = 0.95, ...) {
  if (!.temporal_is_fit(object)) {
    .temporal_abort("{.fn profile_temporal} requires a native temporal fit.")
  }
  level <- .drop_scalar_dim(level)
  if (!.temporal_finite_scalar(level) || level <= 0 || level >= 1) {
    .temporal_abort("{.arg level} must be a finite numeric scalar strictly between 0 and 1.")
  }
  temporal <- object[["temporal"]]
  tmb_data <- object[["tmb_data"]]
  family_id <- if (is.list(tmb_data)) tmb_data[["family_id_vec"]] else NULL
  workflow <- temporal[["workflow"]]
  if (!identical(temporal[["mode"]], "indep") ||
      !is.null(temporal[["replicate_col"]]) ||
      (!is.null(workflow) && !identical(workflow, "unreplicated")) ||
      !is.numeric(family_id) || !is.null(dim(family_id)) ||
      !length(family_id) || anyNA(family_id) || any(family_id != 0L)) {
    .temporal_abort("{.fn profile_temporal} currently supports unreplicated Gaussian {.fn temporal_indep} fits only.")
  }
  active <- .gllvmTMB_predict_unhandled_re_tiers(object, handled = "temporal")
  if (length(active)) .temporal_abort("{.fn profile_temporal} currently requires the temporal source by itself.")
  structure_name <- temporal[["structure"]]
  if (!.temporal_valid_structure(structure_name)) {
    .temporal_abort("The fitted temporal {.arg structure} must be either {.code \"ar1\"} or {.code \"ou\"}.")
  }
  transform <- if (structure_name == "ar1") {
    function(x) (1 - 1e-6) * tanh(x)
  } else exp
  tmbprofile_wrapper(object, name = "theta_temporal_time", level = level,
    transform = transform, ...)
}
