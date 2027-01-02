## Galamm-style confirmatory loadings via the existing TMB packed-vector
## parameterisation.
##
## In the engine, theta_rr_B is packed as
##    theta_rr_B[0:rank-1]              = lam_diag (diagonal entries)
##    theta_rr_B[rank : rank + nl - 1]  = lam_lower (strict lower triangle,
##                                                   filled column-wise)
## with `nl = rank * n_traits - rank * (rank + 1) / 2` lower-triangle
## entries. The C++ kernel writes the upper triangle as zero, reads the
## diagonal first, and then reads the strict lower triangle column-by-column.
##
## To "pin" a Lambda entry to a user-specified value v, we set the
## corresponding theta_rr_B entry to v and mark it via a TMB `map` so
## the optimiser leaves it alone. Upper-triangle zeros are already
## satisfied (those entries are zero by construction) and are skipped.
## A non-zero upper-triangle pin cannot be placed in the packed
## theta and is an error (#1418). All other entries remain free, so
## the rest of the lower-triangular Cholesky structure is preserved.
##
## This covers the galamm-style "fix the leading loading of each factor
## to 1" pattern (`lambda_constraint = list(B = diag(1, n_traits, d))`)
## and the "freeze a particular trait at zero on a particular factor"
## pattern (which sets an off-diagonal lower-triangle entry to 0).
## Patterns that require non-zero entries in the upper triangle (free
## confirmatory factor analysis with reflective indicators) are NOT
## supported by this lightweight path; a future stage may add a full
## PARAMETER_MATRIX(Lambda) entry point for that case.

## Reject lossy coercions, dimensioned scalars and non-finite counts before
## calling seq_len(), performing integer arithmetic or allocating a matrix.
.lambda_is_count <- function(x, minimum = 1L) {
  is.numeric(x) && !is.object(x) && is.null(dim(x)) && length(x) == 1L &&
    is.finite(x) && x >= minimum && x <= .Machine$integer.max && x == floor(x)
}

## Use double arithmetic for intermediate products, even for integer inputs.
.lambda_packed_size <- function(p, rank) {
  if (!.lambda_is_count(p) || !.lambda_is_count(rank) || rank > p)
    cli::cli_abort(c(
      "Loading dimensions must be positive integers with rank <= n_traits.",
      ">" = "Pass a positive trait count and a rank between 1 and the trait count."
    ))
  size <- as.double(rank) * (as.double(p) - (rank - 1) / 2)
  if (size > .Machine$integer.max)
    cli::cli_abort(c(
      "The packed loading vector exceeds the supported integer index range.",
      ">" = "Reduce the number of traits or the loading rank."
    ))
  as.integer(size)
}

## Validated zero-based coordinates. Column j follows j complete strict-lower
## columns, containing j * (p - 1) - j * (j - 1) / 2 entries in total.
.lambda_packed_offset <- function(i, j, p, rank) {
  if (j > i) return(NA_integer_)
  if (i == j) return(as.integer(j + 1))
  cursor <- rank + 1L
  as.integer(cursor + as.double(j) * (p - 1) -
               as.double(j) * (j - 1) / 2 + (i - j - 1))
}

#' Translate a (i, j) Lambda position into the packed-theta index
#' @keywords internal
#' @noRd
lambda_packed_index <- function(i, j, p, rank) {
  .lambda_packed_size(p, rank)
  valid <- .lambda_is_count(i, 0L) && .lambda_is_count(j, 0L) && i < p
  if (valid && j > i && j < p) return(NA_integer_)
  if (!valid || j >= rank)
    cli::cli_abort(c(
      "Internal loading coordinate is outside the packed triangle.",
      ">" = "Pass zero-based integer coordinates with 0 <= i < p and 0 <= j < rank."
    ))
  .lambda_packed_offset(i, j, p, rank)
}

#' Build a TMB map + init pair from a Lambda constraint matrix
#'
#' @param constraint An `n_traits × rank` matrix; `NA` = free, numeric
#'   = pin to that value. Upper-triangle zeros are skipped (already
#'   structural zeros). A non-zero upper-triangle pin is an error.
#' @param n_traits Number of trait rows of Lambda.
#' @param rank Number of factors (columns of Lambda).
#' @param theta_init Current init vector for the packed theta.
#' @return A list with `map` (a factor — `NA` at fixed entries) and
#'   `init` (the modified init vector with fixed entries set to the
#'   user values).
#' @keywords internal
#' @noRd
## Cross-block strictly-lower `theta_dep_chol` indices for a BLOCK-DIAGONAL
## augmented covariance (per-trait indep slope). The dep Cholesky packs L
## (C x C lower-triangular) as: the C diagonal entries first, then the
## strictly-lower entries in column-major order (src/gllvmTMB.cpp:1224-1237).
## The 2T augmented columns are grouped by trait in runs of
## `block_size = 1 + n_slopes`, so pinning the cross-block strictly-lower
## entries to 0 makes L block-lower-triangular and Sigma_b = L L^T
## block-diagonal -- T independent (intercept, slope) blocks, i.e. T stacked
## univariate random regressions (Design 79/80). Returns the 1-based indices
## into `theta_dep_chol` to pin (map off + init 0).
dep_chol_crossblock_pins <- function(C, block_size) {
  .lambda_packed_size(C, C)
  if (!.lambda_is_count(block_size) || block_size > C || C %% block_size != 0)
    cli::cli_abort(c(
      "block_size must be a positive integer that divides C into complete blocks.",
      ">" = "Pass the number of augmented columns per trait and a compatible total C."
    ))
  if (block_size == C) return(integer(0))
  blk <- (seq_len(C) - 1L) %/% block_size
  pins <- integer(0)
  idx <- C                              # diagonal entries occupy indices 1..C
  for (j in seq_len(C)) {
    if (j < C) {
      for (i in (j + 1L):C) {
        idx <- idx + 1L                 # theta index of L(i, j), column-major
        if (blk[i] != blk[j]) pins <- c(pins, idx)
      }
    }
  }
  pins
}

## Strictly-lower `theta_dep_chol` indices for the `dep(1 + x || g)` UNCORRELATED
## coupling: Sigma_b = Sigma_int (T x T) (+) Sigma_slope (T x T) -- full cross-trait
## covariance among intercepts and (separately) among slopes, but intercept _|_
## slope everywhere. With the single-slope interleaved 2T ordering
## (int_1, slope_1, int_2, slope_2, ...), intercepts occupy the ODD positions and
## slopes the EVEN positions. Sigma_b[i, j] = 0 exactly when i and j have
## DIFFERENT parity, which holds iff L is parity-structured: pin every
## strictly-lower L(i, j) with parity(i) != parity(j). Diagonal entries (same
## position, always same parity) are never pinned. Free-param count is
## T(T + 1) = two T x T Cholesky blocks. Same column-major packing as
## dep_chol_crossblock_pins(). Single-slope only (block_size = 2). Design 79 §4.
dep_chol_parity_pins <- function(C) {
  .lambda_packed_size(C, C)
  if (C %% 2L != 0L)
    cli::cli_abort(c(
      "Parity pins require an even number of augmented columns C.",
      ">" = "Pass two interleaved columns per trait (intercept and slope)."
    ))
  pins <- integer(0)
  idx <- C                              # diagonal entries occupy indices 1..C
  for (j in seq_len(C)) {
    if (j < C) {
      for (i in (j + 1L):C) {
        idx <- idx + 1L                 # theta index of L(i, j), column-major
        if ((i %% 2L) != (j %% 2L)) pins <- c(pins, idx)
      }
    }
  }
  pins
}

## Rows of a constraint matrix left with no estimable shared loading: every
## entry on or below the diagonal is pinned at 0, and the entries left free
## (NA) all sit in the strict upper triangle, which the packed lower-triangular
## loadings hold at 0. The trait's intended free loading is silently not
## estimated (#1585).
.lambda_unestimable_rows <- function(M) {
  K <- ncol(M)
  rows <- integer(0)
  if (K < 2L) return(rows)
  for (i in seq_len(min(nrow(M), K - 1L))) {
    lower <- M[i, seq_len(i)]
    upper <- M[i, (i + 1L):K]
    if (any(is.na(upper)) && !anyNA(lower) &&
        all(as.numeric(lower) == 0)) {
      rows <- c(rows, i)
    }
  }
  rows
}

.lambda_row_labels <- function(M, rows) {
  rn <- rownames(M)
  if (is.null(rn)) return(as.character(rows))
  labels <- rn[rows]
  ifelse(!is.na(labels) & nzchar(trimws(labels)), labels, as.character(rows))
}

## Column order for a constraint whose axis order carries no meaning (e.g.
## varimax-rotated axes) that best fits the packed lower-triangular frame
## (applied by suggest_lambda_constraint() when it leaves no such row):
## fewest rows left with no estimable loading, then fewest free (NA) entries
## in the strict upper triangle, where they cannot be estimated, then fewest
## diagonals pinned at 0. Ties keep the given order.
.lambda_engine_frame_order <- function(M) {
  K <- ncol(M)
  ident <- seq_len(K)
  if (K < 2L || K > 7L) return(ident)
  n_diag <- min(nrow(M), K)
  score <- function(p) {
    Mp <- M[, p, drop = FALSE]
    d <- Mp[cbind(seq_len(n_diag), seq_len(n_diag))]
    c(
      length(.lambda_unestimable_rows(Mp)),
      sum(is.na(Mp[upper.tri(Mp)])),
      sum(!is.na(d) & d == 0)
    )
  }
  perms <- function(v) {
    if (length(v) <= 1L) return(list(v))
    out <- list()
    for (k in seq_along(v)) {
      for (rest in perms(v[-k])) out[[length(out) + 1L]] <- c(v[k], rest)
    }
    out
  }
  best <- ident
  best_score <- score(ident)
  for (p in perms(ident)) {
    s <- score(p)
    if (s[1] < best_score[1] ||
        (s[1] == best_score[1] &&
         (s[2] < best_score[2] ||
          (s[2] == best_score[2] && s[3] < best_score[3])))) {
      best <- p
      best_score <- s
    }
  }
  best
}

lambda_packed_map <- function(constraint, n_traits, rank, theta_init) {
  expected <- .lambda_packed_size(n_traits, rank)
  if (!is.matrix(constraint))
    cli::cli_abort(c(
      "lambda_constraint entries must be matrices.",
      ">" = "Pass an n_traits by rank matrix of numeric pins and NA entries."
    ))
  if (nrow(constraint) != n_traits || ncol(constraint) != rank)
    cli::cli_abort(c(
      "lambda_constraint matrix has wrong dimensions.",
      "i" = "expected {n_traits}x{rank}, got {nrow(constraint)}x{ncol(constraint)}.",
      ">" = "Supply one row per trait and one column per loading axis."
    ))
  ## matrix(NA, ...) is a common, valid all-free specification.
  if (!(is.numeric(constraint) || is.logical(constraint) ||
        all(is.na(constraint))))
    cli::cli_abort(c(
      "lambda_constraint entries must be numeric matrices or all-NA logical matrices.",
      ">" = "Use numeric values for pins and NA for free loadings."
    ))
  ## NaN is treated as NA (a free loading).
  if (is.atomic(constraint) && any(is.infinite(constraint)))
    cli::cli_abort(c(
      "lambda_constraint pins must be finite numbers or NA, not Inf.",
      ">" = "Replace infinite pins with finite values or NA."
    ))
  if (!is.numeric(theta_init) || is.object(theta_init) || !is.null(dim(theta_init)) ||
      length(theta_init) != expected || any(!is.finite(theta_init)))
    cli::cli_abort(c(
      "theta_init must be a finite numeric vector of packed length {expected}.",
      ">" = "Supply the diagonal followed by the strict lower triangle in column-major order."
    ))
  map <- seq_along(theta_init)
  init <- theta_init
  unsupported_i <- integer(0)
  unsupported_j <- integer(0)
  unsupported_v <- numeric(0)
  for (i in seq_len(n_traits)) {
    for (j in seq_len(rank)) {
      v <- constraint[i, j]
      if (is.na(v)) next
      if (j > i) {
        ## Structural zero: a requested 0 is already satisfied.
        ## Any other pin has no packed-theta slot (#1418).
        if (!isTRUE(all.equal(as.numeric(v), 0))) {
          unsupported_i <- c(unsupported_i, i)
          unsupported_j <- c(unsupported_j, j)
          unsupported_v <- c(unsupported_v, as.numeric(v))
        }
        next
      }
      idx <- .lambda_packed_offset(i - 1L, j - 1L, n_traits, rank)
      if (!is.na(idx)) {
        map[idx]  <- NA
        init[idx] <- v
      }
    }
  }
  ## A diagonal pinned at 0 would leave every free loading below it on that
  ## axis at its start of exactly 0, a stationary point (the likelihood sees
  ## column j only through products of its entries), so the axis never moves.
  ## Start those free entries away from 0 (#1585).
  for (j in seq_len(min(rank, n_traits))) {
    d <- constraint[j, j]
    if (is.na(d) || !isTRUE(all.equal(as.numeric(d), 0))) next
    for (i in seq_len(n_traits)) {
      if (i <= j || !is.na(constraint[i, j])) next
      idx <- .lambda_packed_offset(i - 1L, j - 1L, n_traits, rank)
      if (!is.na(idx) && init[idx] == 0) init[idx] <- 0.5
    }
  }
  if (length(unsupported_i) > 0L) {
    row_lab <- .lambda_row_labels(constraint, unsupported_i[1])
    cn <- colnames(constraint)
    col_lab <- if (!is.null(cn) && !is.na(cn[unsupported_j[1]]) &&
                   nzchar(trimws(cn[unsupported_j[1]]))) {
      cn[unsupported_j[1]]
    } else {
      paste0("axis ", unsupported_j[1])
    }
    extra <- if (length(unsupported_i) > 1L) {
      c("i" = "{length(unsupported_i) - 1L} additional non-zero upper-triangle pin{?s} {?was/were} also requested.")
    } else {
      character()
    }
    cli::cli_abort(c(
      "lambda_constraint pin at ({.val {row_lab}}, {.val {col_lab}}) = {.val {unsupported_v[1]}} lies in the strict upper triangle.",
      "x" = "The engine's lower-triangular loading parameterisation has no packed slot for Lambda[i, j] when j > i, so this pin cannot be applied.",
      extra,
      "i" = "Pins of 0 in the upper triangle are already structural zeros and are accepted.",
      ">" = "Move the pin onto or below the diagonal (row index >= axis index), or omit it."
    ))
  }
  list(map = factor(map), init = init)
}
