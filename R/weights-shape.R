## Evaluate `weights =` from the call in `data`, matching glmmTMB / lme4 NSE.
.gllvmTMB_eval_weights_call_arg <- function(mc, data, envir = parent.frame()) {
  if (is.null(mc$weights)) {
    return(NULL)
  }
  eval(mc$weights, if (is.data.frame(data)) data, envir)
}

## Shared weights-shape normalisation for the three public data-entry paths.
##
## The engine always consumes a long-format per-observation vector. This
## helper keeps the user-facing shape rules in one place so `gllvmTMB()`,
## `gllvmTMB_wide()`, and `traits(...)` cannot drift apart.

normalise_weights <- function(
  weights,
  response_shape = c("long", "wide_matrix", "wide_df"),
  n_obs,
  n_units = NULL,
  n_traits = NULL,
  na_mask = NULL,
  drop_masked = TRUE
) {
  response_shape <- match.arg(response_shape)
  n_obs <- .weights_count(n_obs, "n_obs")
  if (!is.logical(drop_masked) || length(drop_masked) != 1L || is.na(drop_masked)) {
    cli::cli_abort("Internal error: {.arg drop_masked} must be a single logical value.")
  }

  if (is.null(weights)) {
    return(NULL)
  }

  if (!is.numeric(weights)) {
    cli::cli_abort(c(
      "{.arg weights} must be numeric.",
      "i" = "Got class {.cls {class(weights)[1]}}.",
      ">" = "Pass a numeric vector, for example {.code weights = as.numeric(w)}."
    ))
  }

  switch(
    response_shape,
    long = .normalise_weights_long(weights, n_obs),
    wide_matrix = .normalise_weights_wide_matrix(
      weights = weights,
      n_obs = n_obs,
      n_units = n_units,
      n_traits = n_traits,
      na_mask = na_mask,
      drop_masked = drop_masked
    ),
    wide_df = .normalise_weights_wide_df(
      weights = weights,
      n_obs = n_obs,
      n_units = n_units,
      n_traits = n_traits,
      na_mask = na_mask,
      drop_masked = drop_masked
    )
  )
}

.normalise_weights_long <- function(weights, n_obs) {
  w_dim <- dim(weights)
  if (!is.null(w_dim)) {
    cli::cli_abort(c(
      "{.arg weights} must be a length-{n_obs} numeric vector in the long-format API.",
      "i" = "Got {.code dim(weights)} = c({paste(w_dim, collapse = ', ')}).",
      "i" = "For per-cell weights aligned with a wide response matrix, use {.fn gllvmTMB_wide}.",
      ">" = "In long format, pass one weight per row of {.arg data}, for example a column of {.arg data}."
    ))
  }
  if (length(weights) != n_obs) {
    cli::cli_abort(c(
      "{.arg weights} must be a length-{n_obs} numeric vector in the long-format API.",
      "i" = "Got length {length(weights)}.",
      ">" = "Pass one weight per row of {.arg data}, for example a column of {.arg data}."
    ))
  }
  .validate_observed_weights(as.numeric(weights))
}

.normalise_weights_wide_matrix <- function(
  weights,
  n_obs,
  n_units,
  n_traits,
  na_mask = NULL,
  drop_masked = TRUE
) {
  n_units <- .weights_count(n_units, "n_units")
  n_traits <- .weights_count(n_traits, "n_traits")
  mask <- .weights_na_mask(na_mask, n_units, n_traits)

  w_dim <- dim(weights)
  matrix_shape <- FALSE
  if (is.null(w_dim)) {
    if (length(weights) == 1L) {
      w_mat <- matrix(weights, nrow = n_units, ncol = n_traits)
    } else if (length(weights) == n_units) {
      w_mat <- matrix(
        rep(as.numeric(weights), times = n_traits),
        nrow = n_units,
        ncol = n_traits
      )
    } else {
      cli::cli_abort(c(
        "{.arg weights} length does not match {.arg Y} shape.",
        "i" = "Vector {.arg weights} must have length {.code nrow(Y)} ({n_units}); got length {length(weights)}.",
        "i" = "For per-cell weights pass a matrix of {.code dim(Y)}; for a single broadcast value pass a scalar.",
        ">" = "Pass a length-{n_units} vector (one weight per row of {.arg Y}), a {n_units} x {n_traits} matrix, or a single number."
      ))
    }
  } else if (length(w_dim) == 2L) {
    matrix_shape <- TRUE
    if (!identical(as.integer(w_dim), c(n_units, n_traits))) {
      cli::cli_abort(c(
        "{.arg weights} matrix shape must equal {.code dim(Y)}.",
        "i" = "Got {.code dim(weights)} = c({w_dim[1]}, {w_dim[2]}); expected c({n_units}, {n_traits}).",
        ">" = "Pass a matrix with one row per row of {.arg Y} and one column per trait, in the same order as {.arg Y}."
      ))
    }
    w_mat <- weights
  } else {
    cli::cli_abort(c(
      "{.arg weights} must be a vector, matrix, or scalar.",
      "i" = "Got an array with {length(w_dim)} dimensions.",
      ">" = "Pass a vector, a matrix of {.code dim(Y)}, or a single number."
    ))
  }

  if (!is.null(mask) && matrix_shape) {
    na_w <- is.na(w_mat)
    if (any(na_w & !mask)) {
      cli::cli_abort(c(
        "{.arg weights} has NA where {.arg Y} is observed.",
        "i" = "Each NA in {.arg weights} must align with an NA cell in {.arg Y}.",
        ">" = "Give those cells a numeric weight, or set the matching cells of {.arg Y} to NA."
      ))
    }
    ## A scalar weight of 1 is broadcast and then masked, so every observed
    ## cell still has weight 1. An explicit all-ones matrix is the same
    ## unit-weight input written cell by cell; drop the masked entries
    ## instead of requiring those cells to be NA (#2133). Non-unit matrices
    ## still have to put NA on every masked response cell.
    unit_weight_matrix <- length(w_mat) > 0L &&
      all(is.finite(w_mat)) &&
      all(w_mat == 1)
    if (!unit_weight_matrix && any(mask & !na_w)) {
      cli::cli_abort(c(
        "{.arg weights} has a value where {.arg Y} is NA.",
        "i" = "Each NA cell in {.arg Y} must also be NA in {.arg weights}.",
        ">" = "Set those weights to NA, for example {.code weights[is.na(Y)] <- NA}."
      ))
    }
  }

  if (!is.null(mask) && !drop_masked) {
    w_mat[mask] <- 0
  }
  observed <- if (is.null(mask)) {
    rep(TRUE, n_units * n_traits)
  } else if (!drop_masked) {
    rep(TRUE, n_units * n_traits)
  } else {
    !as.numeric(mask)
  }
  w_long <- as.numeric(w_mat)[observed]
  if (length(w_long) != n_obs) {
    cli::cli_abort(c(
      "Internal weights normalisation error.",
      "i" = "Expected {n_obs} observed weights; got {length(w_long)}."
    ))
  }
  .validate_observed_weights(w_long)
}

.normalise_weights_wide_df <- function(
  weights,
  n_obs,
  n_units,
  n_traits,
  na_mask = NULL,
  drop_masked = TRUE
) {
  n_units <- .weights_count(n_units, "n_units")
  n_traits <- .weights_count(n_traits, "n_traits")
  mask <- .weights_na_mask(na_mask, n_units, n_traits)

  w_dim <- dim(weights)
  if (!is.null(w_dim)) {
    cli::cli_abort(c(
      "{.arg weights} must be NULL or a length-{n_units} numeric vector when using {.fn traits} on the formula LHS.",
      "i" = "For per-cell weight matrices use {.fn gllvmTMB_wide}; the matrix-in entry point is the only place per-cell weights are supported.",
      ">" = "Pass one weight per row of the wide data frame ({n_units} values)."
    ))
  }
  if (length(weights) != n_units) {
    cli::cli_abort(c(
      "{.arg weights} must be NULL or a length-{n_units} numeric vector when using {.fn traits} on the formula LHS.",
      "i" = "Got length {length(weights)}.",
      "i" = "For per-cell weight matrices use {.fn gllvmTMB_wide}.",
      ">" = "Pass one weight per row of the wide data frame ({n_units} values)."
    ))
  }

  observed <- if (is.null(mask)) {
    rep(TRUE, n_units * n_traits)
  } else if (!drop_masked) {
    rep(TRUE, n_units * n_traits)
  } else {
    !as.vector(t(mask))
  }
  w_long <- rep(as.numeric(weights), each = n_traits)
  if (!is.null(mask) && !drop_masked) {
    ## A kept NA cell is masked out of the likelihood, so a non-finite weight
    ## there is not an error; 1 is also a valid binomial trial count (#2051).
    w_long[as.vector(t(mask)) & !is.finite(w_long)] <- 1
  }
  w_long <- w_long[observed]
  if (length(w_long) != n_obs) {
    cli::cli_abort(c(
      "Internal weights normalisation error.",
      "i" = "Expected {n_obs} observed weights; got {length(w_long)}."
    ))
  }
  .validate_observed_weights(w_long)
}

.validate_observed_weights <- function(weights) {
  if (length(weights) > 0L) {
    if (any(!is.finite(weights))) {
      cli::cli_abort(c(
        "{.arg weights} must be finite at observed cells.",
        ">" = "Replace {.code NA}, {.code NaN} or {.code Inf} weights on rows with an observed response, or drop those rows."
      ))
    }
    if (any(weights < 0)) {
      cli::cli_abort(c(
        "{.arg weights} must be non-negative.",
        ">" = "Use 0 to give an observation no weight; negative weights are not defined."
      ))
    }
  }
  as.numeric(weights)
}

.weights_count <- function(x, arg_name) {
  if (is.null(x) || length(x) != 1L || is.na(x) || x < 0) {
    cli::cli_abort(
      "Internal error: {.arg {arg_name}} must be a non-negative scalar."
    )
  }
  as.integer(x)
}

.weights_na_mask <- function(na_mask, n_units, n_traits) {
  if (is.null(na_mask)) {
    return(NULL)
  }
  mask <- as.matrix(na_mask)
  if (!identical(dim(mask), c(n_units, n_traits))) {
    cli::cli_abort(c(
      "Internal error: {.arg na_mask} must have the response shape.",
      "i" = "Got {.code dim(na_mask)} = c({paste(dim(mask), collapse = ', ')}); expected c({n_units}, {n_traits})."
    ))
  }
  if (!is.logical(mask)) {
    mask <- matrix(as.logical(mask), nrow = n_units, ncol = n_traits)
  }
  if (anyNA(mask)) {
    cli::cli_abort("Internal error: {.arg na_mask} cannot contain NA.")
  }
  mask
}
