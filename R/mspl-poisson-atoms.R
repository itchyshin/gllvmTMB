## Internal Poisson LA-MSPL atoms (admit-packet science, not admission).
##
## Rate: c_P = 2 * sqrt(p_free / max(sum(y), 1)). Event count is the
## information-size proxy. Not Bernoulli c_n (N_rows) and not Gaussian
## c_N (N_units). Not the unpinned placeholder c = 1.
##
## Loading atom: sum_t (sqrt(1 + ||lambda_t||^2 * ybar_t) - 1).
## All-zero traits contribute 0 (Jeffreys-on-beta owns that path).
## Not Bernoulli V_loading. Not Hirose.
##
## Jeffreys twin: (1/2) log det(X^T W_* X) with working logistic
## W_* = mu_*(1-mu_*), mu_* = plogis(eta). Matches live C++ tape
## gll_mspl_log_weight(eta, 0) after G0 SIGNED REPLACE (#1102).
## True Poisson W=diag(mu) remains the historical contrast only.
## Do not export. Do not flip admit_packet -> covered from these helpers.

## Shared count-family validation. Check storage and dimensions before
## coercion so that factors, logicals and malformed arrays cannot silently
## become numeric observations.
.gllvmTMB_mspl_count_numeric <- function(x, name, scalar = FALSE,
                                        nonnegative = FALSE,
                                        positive = FALSE, count = FALSE,
                                        allow_matrix = FALSE,
                                        allow_empty = FALSE,
                                        allow_column = FALSE) {
  if (!is.numeric(x) || is.object(x) ||
      !(typeof(x) %in% c("integer", "double")) ||
      (!is.null(dim(x)) &&
       !(is.matrix(x) &&
         (allow_matrix || (allow_column && ncol(x) == 1L))))) {
    cli::cli_abort(c(
      "{name} must be an unclassed numeric input of the required dimension.",
      ">" = "Supply a numeric vector, or a numeric matrix where supported."
    ))
  }
  if ((!allow_empty && !length(x)) || (scalar && length(x) != 1L)) {
    cli::cli_abort(c(
      "{name} has an invalid length.",
      ">" = "Supply a non-empty input and exactly one value for a scalar parameter."
    ))
  }
  if (any(!is.finite(x))) {
    cli::cli_abort(c(
      "{name} must contain only finite values.",
      ">" = "Remove or replace missing, NaN and infinite values in {name}."
    ))
  }
  if (positive && any(x <= 0)) {
    cli::cli_abort(c(
      "{name} must be strictly positive.",
      ">" = "Supply values greater than zero for {name}."
    ))
  }
  if ((nonnegative || count) && any(x < 0)) {
    cli::cli_abort(c(
      "{name} must be non-negative.",
      ">" = "Supply values greater than or equal to zero for {name}."
    ))
  }
  if (count && any(x != floor(x))) {
    cli::cli_abort(c(
      "{name} must contain whole-number counts.",
      ">" = "Supply integer-valued observations without fractional counts."
    ))
  }
  as.numeric(x)
}

.gllvmTMB_mspl_count_matrix <- function(x, name, allow_zero_cols = FALSE) {
  if (!is.matrix(x) || !is.numeric(x) || is.object(x) ||
      !(typeof(x) %in% c("integer", "double")) ||
      nrow(x) < 1L || (!allow_zero_cols && ncol(x) < 1L)) {
    cli::cli_abort(c(
      "{name} must be a numeric matrix of the required dimensions.",
      ">" = "Supply a numeric matrix with at least one row and the required number of columns."
    ))
  }
  if (any(!is.finite(x))) {
    cli::cli_abort(c(
      "{name} must contain only finite matrix entries.",
      ">" = "Remove or replace missing, NaN and infinite entries in {name}."
    ))
  }
  as.matrix(x)
}

.gllvmTMB_mspl_count_same_length <- function(x, y, x_name, y_name) {
  if (length(x) != length(y)) {
    cli::cli_abort(c(
      "{x_name} and {y_name} must have equal length.",
      ">" = "Supply one {y_name} value for each {x_name} value."
    ))
  }
  invisible(NULL)
}

.gllvmTMB_mspl_count_check_result <- function(x, name,
                                             nonnegative = FALSE,
                                             positive = FALSE) {
  if (any(!is.finite(x)) ||
      (nonnegative && any(x < 0)) ||
      (positive && any(x <= 0))) {
    cli::cli_abort(c(
      "The computed {name} is outside its finite numerical domain.",
      ">" = "Check the input scales and dispersion parameters for overflow or underflow."
    ))
  }
  x
}

.gllvmTMB_mspl_count_loading <- function(Lambda, weights, weight_name) {
  Lambda <- .gllvmTMB_mspl_count_matrix(
    Lambda, "Lambda", allow_zero_cols = TRUE
  )
  weights <- .gllvmTMB_mspl_count_numeric(
    weights, weight_name, nonnegative = TRUE, allow_column = TRUE
  )
  if (length(weights) != nrow(Lambda)) {
    cli::cli_abort(c(
      "The loading atom requires {weight_name} length n_traits.",
      ">" = "Supply one {weight_name} value for each row of Lambda."
    ))
  }
  ## Integer matrix multiplication by itself can overflow before
  ## rowSums() promotes the result to double.
  storage.mode(Lambda) <- "double"
  ## Zero-weight traits contribute exactly zero, even when their
  ## finite loadings would overflow on squaring.
  Lambda[weights == 0, ] <- 0
  norm2 <- .gllvmTMB_mspl_count_check_result(
    rowSums(Lambda * Lambda), "squared loading norms", nonnegative = TRUE
  )
  .gllvmTMB_mspl_count_check_result(
    sum(sqrt(1 + norm2 * weights) - 1),
    "loading atom", nonnegative = TRUE
  )
}

.gllvmTMB_mspl_count_jeffreys <- function(X, w) {
  if (length(w) != nrow(X)) {
    cli::cli_abort(c(
      "The Jeffreys weights must match the number of rows of X.",
      ">" = "Supply one working weight for each observation in X."
    ))
  }
  w <- .gllvmTMB_mspl_count_check_result(
    w, "Jeffreys weights", nonnegative = TRUE
  )
  I <- .gllvmTMB_mspl_count_check_result(
    crossprod(X, X * w), "Jeffreys information matrix"
  )
  ## Preserve the log-determinant contract for singular information:
  ## determinant(..., logarithm = TRUE) has modulus -Inf at zero.
  value <- 0.5 * as.numeric(determinant(I, logarithm = TRUE)$modulus)
  if (is.na(value) || value == Inf) {
    cli::cli_abort(c(
      "The Jeffreys log-determinant is outside its numerical domain.",
      ">" = "Check the design matrix and working weights for extreme scales."
    ))
  }
  value
}

.gllvmTMB_mspl_count_trait_moments <- function(y, trait_id) {
  y <- .gllvmTMB_mspl_count_numeric(
    y, "y", count = TRUE, allow_empty = TRUE, allow_column = TRUE
  )
  trait_id <- .gllvmTMB_mspl_count_numeric(
    trait_id, "trait_id", positive = TRUE, count = TRUE,
    allow_empty = TRUE, allow_column = TRUE
  )
  .gllvmTMB_mspl_count_same_length(y, trait_id, "y", "trait_id")
  if (any(trait_id > .Machine$integer.max)) {
    cli::cli_abort(c(
      "trait_id exceeds the supported integer range.",
      ">" = "Recode the traits using positive integer identifiers within the R integer range."
    ))
  }
  trait_id <- as.integer(trait_id)
  traits <- sort(unique(trait_id))
  out <- lapply(traits, function(t) {
    yt <- y[trait_id == t]
    n <- length(yt)
    if (n > .Machine$integer.max) {
      cli::cli_abort(c(
        "A trait has more observations than the supported integer range.",
        ">" = "Reduce the number of observations per trait to the R integer range."
      ))
    }
    ybar <- mean(yt)
    s2 <- if (n >= 2L) stats::var(yt) else 0
    .gllvmTMB_mspl_count_check_result(
      c(ybar, s2), "trait moments", nonnegative = TRUE
    )
    list(trait = t, n = n, ybar = ybar, s2 = s2)
  })
  data.frame(
    trait = vapply(out, `[[`, integer(1L), "trait"),
    n = vapply(out, `[[`, integer(1L), "n"),
    ybar = vapply(out, `[[`, numeric(1L), "ybar"),
    s2 = vapply(out, `[[`, numeric(1L), "s2"),
    stringsAsFactors = FALSE
  )
}

.gllvmTMB_mspl_count_info_size <- function(tw) {
  s <- .gllvmTMB_mspl_count_check_result(
    sum(tw$n * tw$wbar), "information size", nonnegative = TRUE
  )
  if (s < 1) 1 else s
}

.gllvmTMB_mspl_count_ymax <- function(y_max) {
  y_max <- .gllvmTMB_mspl_count_numeric(
    y_max, "y_max", scalar = TRUE, count = TRUE
  )
  if (y_max >= .Machine$integer.max) {
    cli::cli_abort(c(
      "The PMF summation bound y_max exceeds the supported integer range.",
      ">" = "Check the mean, dispersion and truncation bound before summing the PMF."
    ))
  }
  y_max
}

.gllvmTMB_mspl_poisson_event_count <- function(y) {
  y <- .gllvmTMB_mspl_count_numeric(
    y, "y", count = TRUE, allow_matrix = TRUE, allow_empty = TRUE
  )
  s <- .gllvmTMB_mspl_count_check_result(
    sum(y), "Poisson event count", nonnegative = TRUE
  )
  if (s < 1) 1 else s
}

.gllvmTMB_mspl_poisson_rate <- function(p_free, event_count) {
  p_free <- .gllvmTMB_mspl_count_numeric(
    p_free, "p_free", scalar = TRUE, positive = TRUE, count = TRUE
  )
  event_count <- .gllvmTMB_mspl_count_numeric(
    event_count, "event_count", scalar = TRUE, count = TRUE
  )
  if (event_count < 1) {
    event_count <- 1
  }
  .gllvmTMB_mspl_count_check_result(
    2 * sqrt(p_free / event_count), "Poisson MSPL rate", positive = TRUE
  )
}

.gllvmTMB_mspl_poisson_loading_atom <- function(Lambda, ybar) {
  .gllvmTMB_mspl_count_loading(Lambda, ybar, "ybar")
}

.gllvmTMB_mspl_poisson_jeffreys <- function(X, eta) {
  X <- .gllvmTMB_mspl_count_matrix(X, "X")
  eta <- .gllvmTMB_mspl_count_numeric(eta, "eta", allow_column = TRUE)
  if (length(eta) != nrow(X)) {
    cli::cli_abort(c(
      "Poisson Jeffreys requires eta length nrow(X).",
      ">" = "Supply one finite linear predictor for each row of X."
    ))
  }
  mu_star <- stats::plogis(eta)
  w <- mu_star * (1 - mu_star)
  .gllvmTMB_mspl_count_jeffreys(X, w)
}
