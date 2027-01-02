#' Construct an SPDE mesh for gllvmTMB
#'
#' Construct a triangular mesh and the finite-element quantities used by the
#' `spatial_*()` keywords. The helper uses the public \pkg{fmesher} API; the
#' SPDE/GMRF construction follows Lindgren, Rue, and Lindstrom (2011).
#' Scope: mesh/FEM construction and fit ingestion are covered by focused
#' tests; evidence across the broader spatial-family surface remains
#' partial; directional anisotropy, spatiotemporal fields, barriers, and
#' likelihood changes are rejected from this helper contract.
#'
#' @param data A data frame containing the coordinate columns.
#' @param xy_cols Character names of exactly two finite numeric coordinate
#'   columns in `data`.
#' @param type Mesh construction method: `"cutoff"`, `"kmeans"`, or
#'   `"cutoff_search"`.
#' @param cutoff Minimum vertex separation for `type = "cutoff"`.
#' @param n_knots Number of coordinate centres for `"kmeans"`, or target
#'   number of mesh vertices for `"cutoff_search"`. The latter returns the
#'   closest valid mesh when the exact target is unavailable.
#' @param seed Seed used only while selecting k-means centres. The caller's RNG
#'   state is restored before this function returns.
#' @param mesh Optional pre-built `fmesher` mesh.
#' @param fmesher_func Mesh constructor from \pkg{fmesher}.
#' @param convex,concave Optional non-convex-hull controls passed to
#'   [fmesher::fm_nonconvex_hull()].
#' @param id_col Optional name of a column containing one unique, non-missing
#'   label per projection row. The labels are retained for formula terms, such
#'   as [spatial_slope()], that align mesh locations to response columns. The
#'   default `NULL` preserves the ordinary observation-aligned mesh contract.
#' @param ... Additional arguments passed to `fmesher_func`.
#'
#' @return A `gllvmTMBmesh` object containing `loc_xy`, `xy_cols`, `mesh`, the
#'   finite-element matrices in `spde`, mesh centres in `loc_centers`, and the
#'   observation-to-mesh projection matrix `A_st`. When `id_col` is supplied,
#'   the object also contains `id_col` and `row_labels`.
#' @references Lindgren F, Rue H, Lindstrom J (2011). An explicit link between
#'   Gaussian fields and Gaussian Markov random fields: the SPDE approach.
#'   *Journal of the Royal Statistical Society: Series B*, 73, 423-498.
#' @export
#'
#' @examples
#' set.seed(1)
#' df <- data.frame(X = runif(40), Y = runif(40))
#' mesh <- make_mesh(df, c("X", "Y"), cutoff = 0.1)
#' plot(mesh)
make_mesh <- function(
  data,
  xy_cols,
  type = c("cutoff", "kmeans", "cutoff_search"),
  cutoff,
  n_knots,
  seed = 42,
  mesh = NULL,
  fmesher_func = fmesher::fm_rcdt_2d_inla,
  convex = NULL,
  concave = convex,
  ...,
  id_col = NULL
) {
  loc_xy <- .gllvm_mesh_coordinates(data, xy_cols)
  row_labels <- .gllvm_mesh_row_labels(data, id_col)
  type <- match.arg(type)
  if (!is.function(fmesher_func)) {
    cli::cli_abort(c(
      "{.arg fmesher_func} must be a mesh-construction function.",
      ">" = "Omit {.arg fmesher_func} to use the default {.fn fmesher::fm_rcdt_2d_inla}."
    ))
  }

  if (!is.null(mesh)) {
    if (!missing(cutoff) || !missing(n_knots)) {
      cli::cli_abort(c(
        "Do not supply {.arg cutoff} or {.arg n_knots} with a pre-built {.arg mesh}.",
        ">" = "Drop {.arg mesh}, or drop {.arg cutoff}/{.arg n_knots}."
      ))
    }
    if (!inherits(mesh, "fm_mesh_2d")) {
      cli::cli_abort(c(
        "{.arg mesh} must inherit from {.cls fm_mesh_2d}.",
        ">" = "Build it with {.fn fmesher::fm_rcdt_2d_inla} or a related {.pkg fmesher} constructor, or omit {.arg mesh} and let {.fn make_mesh} build it."
      ))
    }
  }

  if (!missing(cutoff) && missing(n_knots)) {
    type <- "cutoff"
  }
  if (is.null(mesh) && identical(type, "cutoff") && missing(cutoff)) {
    cli::cli_abort(c(
      "{.arg cutoff} is required for {.code type = 'cutoff'}.",
      ">" = "Pass {.arg cutoff} (a minimum vertex separation), or use {.code type = \"kmeans\"} or {.code type = \"cutoff_search\"} with {.arg n_knots} instead."
    ))
  }
  if (is.null(mesh) && !identical(type, "cutoff") && missing(n_knots)) {
    cli::cli_abort(c(
      "{.arg n_knots} is required for {.code type = '{type}' }.",
      ">" = "Pass {.arg n_knots}, or use {.code type = \"cutoff\"} with {.arg cutoff} instead."
    ))
  }
  if (!missing(n_knots) && identical(type, "cutoff")) {
    cli::cli_abort(c(
      "{.arg n_knots} is not used with {.code type = 'cutoff'}.",
      ">" = "Drop {.arg n_knots}, or switch to {.code type = \"kmeans\"} or {.code type = \"cutoff_search\"}."
    ))
  }
  if (is.null(mesh) && identical(type, "cutoff")) {
    cutoff <- .gllvm_validate_scalar(cutoff, "cutoff", lower = 0, strict = FALSE)
  }
  if (is.null(mesh) && !identical(type, "cutoff")) {
    n_knots <- .gllvm_validate_count(n_knots, "n_knots")
  }
  if (is.null(mesh)) {
    if (!is.null(convex)) {
      convex <- .gllvm_validate_scalar(convex, "convex")
    }
    if (!is.null(concave)) {
      concave <- .gllvm_validate_scalar(concave, "concave")
    }
  }
  if (any(abs(loc_xy) > 1e4)) {
    cli::cli_warn(c(
      "Coordinate magnitudes exceed 10,000.",
      "i" = "Use an equal-distance projection and consider kilometres rather than metres."
    ))
  }

  centres <- NULL
  if (is.null(mesh)) {
    mesh_args <- list(...)
    if (identical(type, "kmeans")) {
      n_unique <- nrow(unique(loc_xy))
      n_centres <- min(n_knots, n_unique - 1L)
      if (n_centres < 1L) {
        cli::cli_abort(c(
          "K-means mesh construction needs at least two distinct coordinate rows.",
          ">" = "Check {.arg xy_cols} for duplicated coordinates, or use {.code type = \"cutoff\"} instead."
        ))
      }
      if (n_centres < n_knots) {
        cli::cli_warn(
          "Reducing {.arg n_knots} to one fewer than the number of coordinate rows."
        )
      }
    }
    if (!is.null(convex) || !is.null(concave)) {
      mesh_args$boundary <- fmesher::fm_nonconvex_hull(
        loc_xy,
        convex = convex,
        concave = concave
      )
    }
    mesh_args$extend <- list()
    mesh_args$refine <- list()

    if (identical(type, "kmeans")) {
      centres <- .gllvm_kmeans_centres(loc_xy, n_centres, seed)
      if (is.null(mesh_args$boundary)) {
        mesh_args$boundary <- .gllvm_bounding_boundary(loc_xy)
      }
      mesh <- do.call(fmesher_func, c(list(loc = centres), mesh_args))
    } else if (identical(type, "cutoff")) {
      mesh <- do.call(
        fmesher_func,
        c(list(loc = loc_xy, cutoff = cutoff), mesh_args)
      )
    } else {
      mesh <- .gllvm_mesh_for_knots(
        loc_xy,
        n_knots,
        fmesher_func,
        mesh_args
      )
    }
  }

  .gllvm_new_mesh(
    loc_xy, xy_cols, mesh, centres,
    id_col = id_col, row_labels = row_labels
  )
}

.gllvm_validate_scalar <- function(x, argument, lower = -Inf, strict = FALSE) {
  valid <- is.numeric(x) && length(x) == 1L && !is.na(x) && is.finite(x)
  if (valid) {
    valid <- if (strict) x > lower else x >= lower
  }
  if (!valid) {
    relation <- if (strict) "greater than" else "at least"
    message <- if (identical(lower, -Inf)) {
      "{.arg {argument}} must be one finite number."
    } else {
      "{.arg {argument}} must be one finite number {relation} {lower}."
    }
    cli::cli_abort(c(
      message,
      ">" = "Pass a single finite numeric value for {.arg {argument}}."
    ))
  }
  as.numeric(x)
}

.gllvm_validate_count <- function(x, argument) {
  value <- .gllvm_validate_scalar(x, argument, lower = 0, strict = TRUE)
  if (value != floor(value)) {
    cli::cli_abort(c(
      "{.arg {argument}} must be a whole number.",
      ">" = "Pass an integer value, e.g. {.code {argument} = 50L}."
    ))
  }
  max_int <- .Machine$integer.max
  if (value > max_int) {
    cli::cli_abort(c(
      "{.arg {argument}} exceeds the maximum R integer value.",
      ">" = "Pass a positive whole number no larger than {max_int}."
    ))
  }
  as.integer(value)
}

.gllvm_mesh_coordinates <- function(data, xy_cols) {
  if (!is.data.frame(data) || !nrow(data)) {
    cli::cli_abort(c(
      "{.arg data} must be a non-empty data frame.",
      ">" = "Pass the data frame that holds your coordinate columns, with at least one row."
    ))
  }
  if (!.gllvm_valid_coordinate_names(xy_cols)) {
    cli::cli_abort(c(
      "{.arg xy_cols} must name exactly two distinct coordinate columns.",
      ">" = "Pass two non-missing, non-empty names, e.g. {.code xy_cols = c(\"X\", \"Y\")} ."
    ))
  }
  if (!.gllvm_unambiguous_columns(data, xy_cols)) {
    cli::cli_abort(c(
      "Every {.arg xy_cols} entry must name a column in {.arg data}.",
      ">" = "Check that each name occurs exactly once in {.code names(data)}."
    ))
  }
  if (!.gllvm_finite_coordinate_columns(data, xy_cols)) {
    cli::cli_abort(c(
      "Coordinate columns must be numeric and contain no missing or infinite values.",
      ">" = "Check {.arg xy_cols} points at the right columns, and drop or impute rows with NA/Inf coordinates first."
    ))
  }
  # A units column (e.g. from units::set_units()) is used as its plain numbers.
  loc_xy <- do.call(cbind, lapply(xy_cols, function(column) {
    x <- .gllvm_coordinate_vector(data, column)
    if (inherits(x, "units")) x <- as.vector(unclass(x))
    x
  }))
  # Match as.matrix.data.frame(): retain explicit, but not automatic, row names.
  rows <- if (.row_names_info(data, type = 1L) > 0L) row.names(data) else NULL
  dimnames(loc_xy) <- list(rows, as.vector(xy_cols))
  storage.mode(loc_xy) <- "double"
  loc_xy
}

.gllvm_mesh_row_labels <- function(data, id_col = NULL) {
  if (is.null(id_col)) return(NULL)
  if (!is.character(id_col) || length(id_col) != 1L || is.na(id_col) ||
      !nzchar(id_col)) {
    cli::cli_abort(c(
      "{.arg id_col} must be `NULL` or one non-empty column name.",
      ">" = "Omit {.arg id_col}, or pass a single existing column name as a string."
    ))
  }
  if (!.gllvm_unambiguous_columns(data, id_col)) {
    cli::cli_abort(c(
      "{.arg id_col} must name a column in {.arg data}.",
      ">" = "Check that {.arg id_col} occurs exactly once in {.code names(data)}."
    ))
  }
  # A one-column matrix, 1-d array, or list of single values is one label per row.
  values <- data[[id_col]]
  if (is.list(values) && !is.data.frame(values) &&
      all(lengths(values) == 1L) && all(vapply(values, is.atomic, logical(1)))) {
    values <- as.character(values)
  }
  if (!is.atomic(values) || NCOL(values) != 1L ||
      length(values) != nrow(data)) {
    cli::cli_abort(c(
      "{.arg id_col} must contain one label per projection row.",
      ">" = "Pass a column of scalar labels, not a list or matrix column."
    ))
  }
  labels <- as.character(values)
  if (length(labels) != nrow(data) || anyNA(values) ||
      anyNA(labels) || any(!nzchar(labels))) {
    cli::cli_abort(c(
      "{.arg id_col} values must be non-missing and non-empty.",
      ">" = "Fill or drop rows with NA or empty-string labels in {.arg data}'s {.arg id_col} column first."
    ))
  }
  if (anyDuplicated(labels)) {
    duplicated_labels <- unique(labels[duplicated(labels)])
    cli::cli_abort(c(
      "{.arg id_col} must identify every mesh projection row uniquely.",
      "x" = "Duplicated label{?s}: {.val {duplicated_labels}}.",
      ">" = "Deduplicate {.arg data} to one row per {.arg id_col} label before calling {.fn make_mesh}."
    ))
  }
  labels
}

# NULL (unseeded centres) and single values that set.seed() can read as an
# integer are returned unchanged.
.gllvm_kmeans_seed <- function(seed) {
  if (is.null(seed) ||
      ((is.character(seed) || is.logical(seed)) && length(seed) == 1L &&
         !is.na(suppressWarnings(as.integer(seed))))) {
    return(seed)
  }
  seed <- .gllvm_validate_scalar(seed, "seed")
  max_int <- .Machine$integer.max
  if (abs(trunc(seed)) > max_int) {
    cli::cli_abort(c(
      "{.arg seed} must be representable as an R integer.",
      ">" = "Pass a finite seed between {-max_int} and {max_int}."
    ))
  }
  seed
}

.gllvm_kmeans_centres <- function(loc_xy, n_centres, seed) {
  had_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  if (had_seed) {
    old_seed <- get(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
  }
  on.exit(
    {
      if (had_seed) {
        assign(".Random.seed", old_seed, envir = .GlobalEnv)
      } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
        rm(".Random.seed", envir = .GlobalEnv)
      }
    },
    add = TRUE
  )
  # `seed` is first read here, after the caller's stream is saved, so one such as
  # `sample(9, 1)` leaves that stream as it was.
  set.seed(.gllvm_kmeans_seed(seed))
  stats::kmeans(loc_xy, centers = n_centres)$centers
}

.gllvm_bounding_boundary <- function(loc_xy) {
  x_range <- range(loc_xy[, 1L])
  y_range <- range(loc_xy[, 2L])
  padding <- max(diff(x_range), diff(y_range)) * 1e-8
  corners <- rbind(
    c(x_range[[1L]] - padding, y_range[[1L]] - padding),
    c(x_range[[2L]] + padding, y_range[[1L]] - padding),
    c(x_range[[2L]] + padding, y_range[[2L]] + padding),
    c(x_range[[1L]] - padding, y_range[[2L]] + padding)
  )
  fmesher::fm_segm(loc = corners, is.bnd = TRUE)
}

.gllvm_mesh_for_knots <- function(loc_xy, n_knots, fmesher_func, mesh_args) {
  coordinate_span <- max(
    diff(range(loc_xy[, 1L])),
    diff(range(loc_xy[, 2L]))
  )
  if (!is.finite(coordinate_span) || coordinate_span <= 0) {
    cli::cli_abort(c(
      "{.code type = 'cutoff_search'} needs coordinates spanning two dimensions.",
      ">" = "Check {.arg xy_cols} covers both a horizontal and a vertical spread of points, or use {.code type = \"cutoff\"} instead."
    ))
  }
  centred <- sweep(loc_xy, 2L, colMeans(loc_xy), FUN = "-")
  if (any(!is.finite(centred)) || qr(centred)$rank < 2L) {
    cli::cli_abort(c(
      "{.code type = 'cutoff_search'} needs coordinates spanning two dimensions.",
      ">" = "Check {.arg xy_cols} covers both a horizontal and a vertical spread of points, or use {.code type = \"cutoff\"} instead."
    ))
  }
  lower <- coordinate_span * 1e-8
  upper <- coordinate_span * 2
  if (lower <= 0 || !is.finite(upper)) {
    cli::cli_abort(c(
      "Coordinate magnitudes are outside the usable range for {.code type = 'cutoff_search'}.",
      ">" = "Rescale the coordinate columns before constructing the mesh."
    ))
  }
  best <- NULL
  best_distance <- Inf
  for (iteration in seq_len(32L)) {
    cutoff <- exp((log(lower) + log(upper)) / 2)
    candidate <- tryCatch(
      do.call(fmesher_func, c(list(loc = loc_xy, cutoff = cutoff), mesh_args)),
      error = function(e) NULL
    )
    valid <- .gllvm_mesh_candidate_is_valid(candidate, loc_xy)
    if (valid) {
      distance <- abs(candidate$n - n_knots)
      if (distance < best_distance) {
        best <- candidate
        best_distance <- distance
      }
      if (candidate$n == n_knots) {
        break
      }
      if (candidate$n > n_knots) lower <- cutoff else upper <- cutoff
    } else {
      # Excessive point consolidation can create a degenerate triangulation;
      # a smaller cutoff moves back toward the valid side of the search.
      upper <- cutoff
    }
  }
  if (is.null(best)) {
    cli::cli_abort(c(
      "Could not construct a valid mesh during {.code type = 'cutoff_search'}.",
      ">" = "Try {.code type = \"cutoff\"} with an explicit {.arg cutoff}, or {.code type = \"kmeans\"} with {.arg n_knots} instead."
    ))
  }
  best
}

.gllvm_valid_mesh_size <- function(mesh, allow_legacy = FALSE) {
  if (!is.list(mesh) ||
      !(inherits(mesh, "fm_mesh_2d") ||
        (allow_legacy && inherits(mesh, "inla.mesh")))) {
    return(FALSE)
  }
  n <- mesh[["n"]]
  loc <- mesh[["loc"]]
  is.numeric(n) && is.null(dim(n)) && length(n) == 1L &&
    is.finite(n) && n >= 1 && n <= .Machine$integer.max && n == floor(n) &&
    is.matrix(loc) && is.numeric(loc) && nrow(loc) == n &&
    ncol(loc) >= 2L && all(is.finite(loc[, 1:2, drop = FALSE]))
}

.gllvm_finite_sparse_matrix <- function(x) {
  inherits(x, "sparseMatrix") &&
    (inherits(x, "nSparseMatrix") || all(is.finite(x@x)))
}

.gllvm_mesh_candidate_is_valid <- function(mesh, loc_xy) {
  if (!.gllvm_valid_mesh_size(mesh)) {
    return(FALSE)
  }
  fem <- tryCatch(fmesher::fm_fem(mesh, order = 2), error = function(e) NULL)
  projection <- tryCatch(
    fmesher::fm_basis(mesh, loc = loc_xy),
    error = function(e) NULL
  )
  if (!is.list(fem) || !all(c("c0", "g1", "g2") %in% names(fem)) ||
      is.null(projection)) {
    return(FALSE)
  }
  matrices <- fem[c("c0", "g1", "g2")]
  finite_matrices <- all(vapply(
    matrices,
    function(x) {
      .gllvm_finite_sparse_matrix(x) &&
        nrow(x) == mesh$n && ncol(x) == mesh$n
    },
    logical(1)
  ))
  projection_ok <- .gllvm_finite_sparse_matrix(projection) &&
    nrow(projection) == nrow(loc_xy) &&
    ncol(projection) == mesh$n &&
    isTRUE(all(abs(Matrix::rowSums(projection) - 1) < 1e-8))
  finite_matrices && projection_ok
}

.gllvm_new_mesh <- function(loc_xy, xy_cols, mesh, centres = NULL,
                            id_col = NULL, row_labels = NULL) {
  if (!.gllvm_valid_mesh_size(mesh)) {
    cli::cli_abort(c(
      "{.arg mesh} must be an `fmesher` mesh with a positive {.field n}.",
      ">" = "Build it with {.fn fmesher::fm_rcdt_2d_inla} or a related {.pkg fmesher} constructor, or omit {.arg mesh} and let {.fn make_mesh} build it."
    ))
  }
  fem <- fmesher::fm_fem(mesh, order = 2)
  projection <- fmesher::fm_basis(mesh, loc = loc_xy)
  if (!all(c("c0", "g1", "g2") %in% names(fem))) {
    cli::cli_abort(c(
      "`fmesher::fm_fem()` did not return the required c0, g1, and g2 matrices.",
      ">" = "Check the {.arg mesh} passed in was built by {.fn fmesher::fm_rcdt_2d_inla} or a related {.pkg fmesher} constructor, not hand-assembled."
    ))
  }
  fields <- list(
    loc_xy = loc_xy,
    xy_cols = xy_cols,
    mesh = mesh,
    spde = fem,
    loc_centers = if (is.null(centres)) NA else centres,
    A_st = projection
  )
  if (!is.null(id_col)) {
    fields$id_col <- id_col
    fields$row_labels <- row_labels
  }
  result <- structure(fields, class = "gllvmTMBmesh")
  .gllvm_validate_mesh(result)
  result
}

.gllvm_validate_mesh <- function(mesh) {
  if (!is.list(mesh)) {
    cli::cli_abort("Pass {.arg mesh} as a result of {.fn make_mesh}.")
  }
  required <- c("loc_xy", "xy_cols", "mesh", "spde", "A_st")
  missing <- setdiff(required, names(mesh))
  if (length(missing)) {
    cli::cli_abort(c(
      "Mesh is missing required field{?s}: {paste(missing, collapse = ', ')}.",
      ">" = "Build the mesh with {.fn make_mesh} instead of assembling a {.cls gllvmTMBmesh} object by hand."
    ))
  }
  if (
    !is.matrix(mesh$loc_xy) || !is.numeric(mesh$loc_xy) ||
      nrow(mesh$loc_xy) == 0L || ncol(mesh$loc_xy) != 2L ||
      any(!is.finite(mesh$loc_xy))
  ) {
    cli::cli_abort(c(
      "Mesh {.field loc_xy} must be a finite two-column numeric matrix.",
      ">" = "Build the mesh with {.fn make_mesh} using at least one coordinate row."
    ))
  }
  has_id <- !is.null(mesh$id_col) || !is.null(mesh$row_labels)
  if (has_id) {
    if (!is.character(mesh$id_col) ||
        length(mesh$id_col) != 1L || is.na(mesh$id_col) ||
        !nzchar(mesh$id_col) || !is.character(mesh$row_labels) ||
        !is.null(dim(mesh$row_labels)) ||
        length(mesh$row_labels) != nrow(mesh$loc_xy) ||
        anyNA(mesh$row_labels) || any(!nzchar(mesh$row_labels)) ||
        anyDuplicated(mesh$row_labels)) {
      cli::cli_abort(paste(
        "Labelled mesh metadata must contain one non-empty unique",
        "{.field row_labels} value per projection row and one {.field id_col}."
      ))
    }
  }
  if (!.gllvm_valid_coordinate_names(mesh$xy_cols)) {
    cli::cli_abort(c(
      "Mesh {.field xy_cols} must contain two coordinate names.",
      ">" = "Use two distinct, non-missing, non-empty coordinate names when calling {.fn make_mesh}."
    ))
  }
  hand_mesh_hint <- c(
    ">" = "Build the mesh with {.fn make_mesh} instead of assembling a {.cls gllvmTMBmesh} object by hand."
  )
  if (!inherits(mesh$A_st, "sparseMatrix")) {
    cli::cli_abort(c(
      "Mesh {.field A_st} must be a sparse {.cls Matrix} projection matrix.",
      hand_mesh_hint
    ), class = "gllvmTMB_mesh_a_st_not_sparse")
  }
  if (nrow(mesh$A_st) != nrow(mesh$loc_xy)) {
    cli::cli_abort(c(
      "Mesh {.field A_st} must have one row per coordinate row in {.field loc_xy}.",
      hand_mesh_hint
    ), class = "gllvmTMB_mesh_a_st_row_mismatch")
  }
  if (!.gllvm_finite_sparse_matrix(mesh$A_st)) {
    cli::cli_abort(c(
      "Mesh {.field A_st} must contain only finite values.",
      hand_mesh_hint
    ), class = "gllvmTMB_mesh_a_st_nonfinite")
  }
  row_mass <- Matrix::rowSums(mesh$A_st)
  outside <- !is.finite(row_mass) | abs(row_mass - 1) >= 1e-8
  n_outside <- sum(outside)
  if (n_outside > 0L) {
    cli::cli_abort(c(
      "{n_outside} location{?s} fall outside the mesh triangulation, so the barycentric projection {.field A_st} does not sum to 1.",
      "i" = "A {.arg cutoff} that is too large for the point pattern is the usual cause.",
      ">" = "Try a smaller {.arg cutoff}, or extend the mesh boundary so it covers all locations."
    ), class = "gllvmTMB_mesh_locations_outside")
  }
  if (!is.list(mesh$spde) ||
      !all(c("c0", "g1", "g2") %in% names(mesh$spde))) {
    cli::cli_abort(c(
      "Mesh {.field spde} must contain sparse c0, g1, and g2 matrices.",
      hand_mesh_hint
    ))
  }
  matrices <- mesh$spde[c("c0", "g1", "g2")]
  if (any(vapply(
    matrices,
    function(x) !inherits(x, "sparseMatrix"),
    logical(1)
  ))) {
    cli::cli_abort(c(
      "Mesh {.field spde} must contain sparse c0, g1, and g2 matrices.",
      hand_mesh_hint
    ))
  }
  dimensions <- vapply(matrices, nrow, integer(1))
  invalid_matrices <- vapply(
    matrices,
    function(x) {
      ncol(x) != nrow(x) || !.gllvm_finite_sparse_matrix(x)
    },
    logical(1)
  )
  if (
    length(unique(dimensions)) != 1L ||
      ncol(mesh$A_st) != dimensions[[1]] ||
      any(invalid_matrices)
  ) {
    cli::cli_abort(
      paste(
        "Mesh finite-element matrices must be square, finite, and mutually",
        "conformable with the projection."
      )
    )
  }
  # Normalized legacy objects can retain their original INLA triangulation.
  if (!.gllvm_valid_mesh_size(mesh$mesh, allow_legacy = TRUE) ||
      mesh$mesh$n != ncol(mesh$A_st)) {
    cli::cli_abort(c(
      "Mesh vertex count {.field n} must be positive and match the number of projection columns.",
      "i" = "The underlying {.field mesh} must be an {.cls fm_mesh_2d} or legacy {.cls inla.mesh} with one finite coordinate row per vertex.",
      hand_mesh_hint
    ))
  }
  invisible(mesh)
}

.gllvm_normalize_mesh <- function(mesh, warn = TRUE) {
  if (!is.list(mesh)) {
    cli::cli_abort("Pass {.arg mesh} as a result of {.fn make_mesh}.")
  }
  legacy <- inherits(mesh, "sdmTMBmesh") && !inherits(mesh, "gllvmTMBmesh")
  if (legacy && isTRUE(warn)) {
    lifecycle::deprecate_warn(
      when = "0.6.1",
      what = "gllvmTMB(mesh = 'must be a gllvmTMBmesh object')",
      details = paste(
        "Legacy sdmTMBmesh objects are converted temporarily.",
        "Create new meshes with gllvmTMB::make_mesh()."
      )
    )
  }
  if (legacy) {
    class(mesh) <- unique(c("gllvmTMBmesh", setdiff(class(mesh), "sdmTMBmesh")))
    mesh$sdm_spatial_id <- NULL
  }
  if (!inherits(mesh, "gllvmTMBmesh")) {
    cli::cli_abort("Pass {.arg mesh} as a result of {.fn make_mesh}.")
  }
  .gllvm_validate_mesh(mesh)
  mesh
}

#' Plot a gllvmTMB SPDE mesh
#'
#' Draw mesh edges and the observed locations. This is the plot method for
#' meshes created by [make_mesh()].
#'
#' @param x A `gllvmTMBmesh` created by [make_mesh()].
#' @param ... Passed to [graphics::plot()].
#' @return Invisibly returns `x` after drawing mesh edges, observations, and
#'   optional k-means centres.
#' @name plot.gllvmTMBmesh
#' @export
plot.gllvmTMBmesh <- function(x, ...) {
  .gllvm_validate_mesh(x)
  graphics::plot(x$mesh, main = NA, edge.color = "grey60", asp = 1, ...)
  graphics::points(x$loc_xy, pch = 21, cex = 0.3, col = "#00000080")
  if (is.matrix(x$loc_centers)) {
    graphics::points(x$loc_centers, pch = 20, col = "red")
  }
  invisible(x)
}

#' @rdname plot.gllvmTMBmesh
#' @details `plot.sdmTMBmesh()` is a temporary legacy compatibility method. New
#'   meshes have class `gllvmTMBmesh` and should be plotted with
#'   `plot.gllvmTMBmesh()`.
#' @export
plot.sdmTMBmesh <- function(x, ...) {
  lifecycle::deprecate_warn(
    when = "0.6.1",
    what = "plot.sdmTMBmesh()",
    with = "plot.gllvmTMBmesh()"
  )
  x <- .gllvm_normalize_mesh(x, warn = FALSE)
  plot.gllvmTMBmesh(x, ...)
}
