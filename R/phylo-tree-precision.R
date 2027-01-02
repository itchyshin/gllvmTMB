## Sparse phylogenetic precision (A^{-1}) built directly from an ape `phylo`
## tree -- no MCMCglmm dependency. Deterministic branch-length construction
## (Hadfield & Nakagawa 2010; Felsenstein contrasts): each edge contributes
## 1/edge_length on its child node, with parent/child cross-terms, giving the
## same sparse A^{-1} as MCMCglmm::inverseA(tree)$Ainv but with only `ape` +
## `Matrix`. Replaces the MCMCglmm::inverseA call on the phylo_tree path
## (R/fit-multi.R).
##
## PROVENANCE: ported from drmTMB (R/phylo-utils.R, drm_phylo_augmented_precision
## and its validators phylo_node_depths / validate_phylo_tree /
## validate_phylo_species / phylo_augmented_node_labels), the univariate sister
## package, which never depended on MCMCglmm. See inst/COPYRIGHTS. Kept close to
## the drmTMB source so the two stay easy to reconcile.

#' @keywords internal
#' @noRd
.gllvm_validate_phylo_species <- function(species, tip_label) {
  if (is.null(species)) {
    return(NULL)
  }
  if (!is.atomic(species) || !is.null(dim(species))) {
    cli::cli_abort(c(
      "{.arg species} must be an atomic vector without dimensions.",
      ">" = "Supply a character vector with one species label per observation."
    ))
  }
  if (length(species) == 0L) {
    cli::cli_abort(c(
      "{.arg species} must contain at least one observed species.",
      ">" = "Supply at least one observed species label matching a tree tip."
    ))
  }
  if (anyNA(species)) {
    cli::cli_abort(c(
      "{.arg species} must not contain missing or empty labels.",
      ">" = "Replace missing species labels with the corresponding tree tip labels."
    ))
  }
  if ((is.numeric(species) || is.complex(species)) &&
      any(!is.finite(species))) {
    cli::cli_abort(c(
      "{.arg species} must not contain non-finite labels.",
      ">" = "Replace non-finite species labels with valid tree tip labels."
    ))
  }
  species <- as.character(species)
  if (anyNA(species) ||
      any(!nzchar(trimws(species, whitespace = "[\\h\\v]")))) {
    cli::cli_abort(c(
      "{.arg species} must not contain missing or empty labels.",
      ">" = "Replace missing or blank species labels with matching tree tip labels."
    ))
  }
  species_levels <- unique(species)
  missing <- setdiff(species_levels, tip_label)
  if (length(missing) > 0L) {
    cli::cli_abort(c(
      "All observed species must be represented in {.arg tree}.",
      "x" = "Missing tip label{?s}: {.val {missing}}.",
      ">" = "Correct species label mismatches or supply a tree containing all observed species."
    ))
  }
  species_levels
}

#' @keywords internal
#' @noRd
.gllvm_phylo_node_depths <- function(edge, edge_length, n_total, root) {
  children <- split(seq_len(nrow(edge)), edge[, 1L])
  depths <- rep(NA_real_, n_total)
  depths[[root]] <- 0
  ## A node is marked on discovery, not on removal from the stack. Even a
  ## direct call with a reachable cycle cannot repeatedly enqueue nodes.
  stack <- integer(n_total)
  stack[[1L]] <- root
  top <- 1L
  while (top > 0L) {
    node <- stack[[top]]
    top <- top - 1L
    child_edges <- children[[as.character(node)]]
    if (is.null(child_edges)) next
    for (edge_id in child_edges) {
      child <- edge[edge_id, 2L]
      if (!is.na(depths[[child]])) {
        cli::cli_abort(c(
          "{.arg tree} is invalid: a cycle or repeated child was found.",
          ">" = "Remove cyclic edges and keep exactly one parent per non-root node."
        ))
      }
      depth <- depths[[node]] + edge_length[[edge_id]]
      if (!is.finite(depth)) {
        cli::cli_abort(c(
          "{.arg tree} must have finite root-to-node distances.",
          ">" = "Check branch lengths and rescale them to prevent distance overflow."
        ))
      }
      depths[[child]] <- depth
      top <- top + 1L
      stack[[top]] <- child
    }
  }
  depths
}

#' @keywords internal
#' @noRd
.gllvm_phylo_augmented_node_labels <- function(node_id, tip_label) {
  labels <- paste0("node", node_id)
  tip <- node_id <= length(tip_label)
  labels[tip] <- tip_label[node_id[tip]]
  labels
}

#' @keywords internal
#' @noRd
.gllvm_validate_phylo_tree <- function(tree, species = NULL,
                                       tolerance = sqrt(.Machine$double.eps),
                                       require_ultrametric = TRUE) {
  if (!inherits(tree, "phylo")) {
    cli::cli_abort(c(
      "{.arg tree} must be a phylogeny object.",
      "x" = "Use an object with class {.cls phylo}, branch lengths, and tip labels."
    ))
  }
  if (!is.list(tree)) {
    cli::cli_abort(c(
      "{.arg tree} must be a list-like {.cls phylo} object.",
      ">" = "Supply a phylogeny read with {.fn ape::read.tree}."
    ))
  }
  if (!is.numeric(tolerance) || !is.null(dim(tolerance)) ||
      length(tolerance) != 1L || !is.finite(tolerance) || tolerance < 0) {
    cli::cli_abort(c(
      "{.arg tolerance} must be a finite non-negative numeric scalar.",
      ">" = "Set {.arg tolerance} to a single non-negative number, such as {.code 1e-8}."
    ))
  }
  if (!is.logical(require_ultrametric) || !is.null(dim(require_ultrametric)) ||
      length(require_ultrametric) != 1L || is.na(require_ultrametric)) {
    cli::cli_abort(c(
      "{.arg require_ultrametric} must be {.code TRUE} or {.code FALSE}.",
      ">" = "Set {.arg require_ultrametric} to {.code TRUE} to enforce equal root-to-tip distances or {.code FALSE} otherwise."
    ))
  }
  ## Use exact extraction: a missing edge must not partially match edge.length.
  edge <- tree[["edge"]]
  edge_length <- tree[["edge.length"]]
  tip_label <- tree[["tip.label"]]
  n_node <- tree[["Nnode"]]
  if (!is.character(tip_label) || !is.null(dim(tip_label)) ||
      length(tip_label) < 2L || anyNA(tip_label) ||
      any(!nzchar(trimws(tip_label, whitespace = "[\\h\\v]")))) {
    cli::cli_abort(c(
      "{.arg tree} must contain at least two non-missing tip labels.",
      ">" = "Supply a tree with at least two tips and a nonblank character label for each tip."
    ))
  }
  if (anyDuplicated(tip_label)) {
    duplicate <- tip_label[duplicated(tip_label)][[1L]]
    cli::cli_abort(c(
      "{.arg tree} tip labels must be unique.",
      "x" = "Duplicated tip label: {.val {duplicate}}.",
      ">" = "Rename duplicate tips so each species has a unique label."
    ))
  }
  n_tip <- length(tip_label)
  ## Validate the combined count before integer coercion or allocation.
  if (!is.numeric(n_node) || !is.null(dim(n_node)) || length(n_node) != 1L ||
      !is.finite(n_node) || n_node < 1 ||
      n_node > .Machine$integer.max - n_tip || n_node != floor(n_node)) {
    cli::cli_abort(c(
      "{.arg tree} must contain a scalar positive integer {.field Nnode} within the supported node index range.",
      ">" = "Set {.field Nnode} to the internal node count and keep the total node count within the integer range."
    ))
  }
  n_node <- as.integer(n_node)
  n_total <- n_tip + n_node
  if (!is.matrix(edge) || ncol(edge) != 2L || nrow(edge) < 2L ||
      !is.numeric(edge) || anyNA(edge)) {
    cli::cli_abort(c(
      "{.arg tree$edge} must be a two-column numeric matrix.",
      ">" = "Supply one row per edge with numeric parent and child indices in that order."
    ))
  }
  if (any(!is.finite(edge)) || any(edge < 1) || any(edge > n_total) ||
      any(edge != floor(edge))) {
    cli::cli_abort(c(
      "{.arg tree$edge} contains invalid node indices.",
      ">" = "Use integer node indices from 1 through {.val {n_total}}."
    ))
  }
  edge <- matrix(as.integer(edge), ncol = 2L)
  if (!is.numeric(edge_length) || !is.null(dim(edge_length)) ||
      length(edge_length) != nrow(edge) || any(!is.finite(edge_length))) {
    cli::cli_abort(c(
      "{.arg tree} must contain finite branch lengths for every edge.",
      ">" = "Supply one finite numeric value in {.field edge.length} for each row of {.field edge}."
    ))
  }
  if (any(edge_length < 0)) {
    cli::cli_abort(c(
      "{.arg tree} branch lengths must be non-negative.",
      ">" = "Correct negative values in {.field edge.length} using the original branch lengths."
    ))
  }
  parent <- edge[, 1L]
  child <- edge[, 2L]
  if (any(parent == child)) {
    cli::cli_abort(c(
      "{.arg tree} is invalid: self-loops are not allowed; a node cannot be its own parent.",
      ">" = "Correct edge rows where the parent and child indices are identical."
    ))
  }
  if (any(parent <= n_tip)) {
    cli::cli_abort(c(
      "{.arg tree} is invalid: tip nodes cannot be parent nodes.",
      ">" = "Use only internal node indices greater than {.val {n_tip}} in the parent column."
    ))
  }
  if (anyDuplicated(child)) {
    cli::cli_abort(c(
      "{.arg tree} is invalid: at least one node has more than one parent.",
      ">" = "Correct repeated child indices so each non-root node has exactly one parent."
    ))
  }
  root <- setdiff(unique(parent), child)
  if (length(root) != 1L) {
    cli::cli_abort(c(
      "{.arg tree} must have exactly one root node and contain no cycles.",
      ">" = "Supply an acyclic tree with exactly one node that has no parent."
    ))
  }
  ## Reject inconsistent counts before allocating storage indexed by Nnode.
  ## A disconnected cycle can still have the correct edge count, so also
  ## check reachability after traversing from the unique root.
  if (nrow(edge) != n_total - 1L) {
    cli::cli_abort(c(
      "{.arg tree} must be connected from a single root, with exactly one edge per non-root node; check {.field Nnode} and {.field edge}.",
      ">" = "Correct the node count or edge rows so the edge count equals the total node count minus one."
    ))
  }
  if (any(!seq.int(n_tip + 1L, n_total) %in% parent)) {
    cli::cli_abort(c(
      "{.arg tree} is invalid: every internal node must have at least one child.",
      ">" = "Correct the edge list so every internal node appears in the parent column."
    ))
  }
  root <- root[[1L]]
  depths <- .gllvm_phylo_node_depths(edge, edge_length, n_total, root)
  if (anyNA(depths)) {
    cli::cli_abort(c(
      "{.arg tree} must be connected from a single root and contain no disconnected cycles.",
      ">" = "Break disconnected cycles and reconnect all nodes to the root."
    ))
  }
  tip_depths <- depths[seq_len(n_tip)]
  height <- tip_depths[[1L]]
  if (any(tip_depths <= 0)) {
    cli::cli_abort(c(
      "{.arg tree} must have positive root-to-tip height.",
      ">" = "Correct branch lengths so every root-to-tip path has positive total length."
    ))
  }
  ## A short tree may differ by rounding (branch lengths written to a file)
  ## while its relative difference exceeds `tolerance`, so keep the absolute
  ## floor of one, but never accept tips that differ by a visible share of the
  ## height. Dividing by the maximum depth is safe for subnormal lengths.
  difference <- max(abs(tip_depths - height))
  is_ultrametric <- difference <= tolerance * max(1, tip_depths) &&
    difference / max(tip_depths) <= sqrt(tolerance)
  if (require_ultrametric && !is_ultrametric) {
    cli::cli_abort(c(
      "{.arg tree} must be ultrametric.",
      "x" = "Root-to-tip distances differ by more than the tolerance {.val {tolerance}} allows.",
      ">" = "Supply an ultrametric tree with equal root-to-tip distances."
    ))
  }
  ## Validate before conversion so matrices and lists cannot be flattened.
  species_levels <- .gllvm_validate_phylo_species(species, tip_label)
  species_values <- if (is.null(species_levels)) NULL else as.character(species)
  species_index <- if (is.null(species_levels)) NULL else match(species_levels, tip_label)
  observation_species_index <- if (is.null(species_levels)) NULL else match(species_values, species_levels)
  list(
    n_tip = n_tip, n_node = n_node, root = root, tip_label = tip_label,
    height = height, is_ultrametric = is_ultrametric, node_depth = depths,
    species_levels = species_levels, species_index = species_index,
    observation_species_index = observation_species_index
  )
}

#' Sparse phylogenetic precision (A^{-1}) from an ape tree, without MCMCglmm
#'
#' Builds the augmented (tips + internal nodes) sparse phylogenetic precision
#' matrix \eqn{A^{-1}} directly from an \pkg{ape} \code{phylo} tree, using only
#' \pkg{ape} and \pkg{Matrix}. This is the deterministic Hadfield-Nakagawa
#' construction and returns the same \eqn{A^{-1}} as
#' \code{MCMCglmm::inverseA(tree)$Ainv}, so gllvmTMB's \code{phylo_latent(...,
#' tree = ...)} path no longer needs MCMCglmm.
#'
#' @param tree An \pkg{ape} \code{phylo} tree with branch lengths and tip labels.
#' @param species Optional observed species labels (subset of tip labels) used to
#'   build the observation -> node index maps.
#' @param correlation If \code{TRUE} (default) scale to the correlation (unit
#'   root-to-tip height) form, which requires an ultrametric tree; \code{FALSE}
#'   keeps the raw branch-length Brownian precision.
#' @param tolerance Ultrametricity tolerance. Root-to-tip distances may differ
#'   by `tolerance` times the larger of 1 and the maximum depth, but by no more
#'   than `sqrt(tolerance)` of the maximum depth.
#' @return A list with `precision` (sparse \eqn{A^{-1}}, a `dgCMatrix`),
#'   `log_det_precision` (\eqn{\log\det A^{-1}}), `node_labels`,
#'   `tip_node_index`, `species_node_index`, and related index maps.
#' @keywords internal
#' @noRd
.gllvm_phylo_tree_precision <- function(tree, species = NULL,
                                        correlation = TRUE,
                                        tolerance = sqrt(.Machine$double.eps)) {
  if (!is.logical(correlation) || !is.null(dim(correlation)) ||
      length(correlation) != 1L || is.na(correlation)) {
    cli::cli_abort(c(
      "{.arg correlation} must be {.code TRUE} or {.code FALSE}.",
      ">" = "Set {.arg correlation} to {.code TRUE} for unit-height scaling or {.code FALSE} for raw branch lengths."
    ))
  }
  info <- .gllvm_validate_phylo_tree(tree, species = species, tolerance = tolerance,
                                     require_ultrametric = correlation)
  edge <- matrix(as.integer(tree[["edge"]]), ncol = 2L)
  edge_length <- tree[["edge.length"]]
  if (any(edge_length <= 0)) {
    cli::cli_abort(c(
      "{.arg tree} branch lengths must be positive to build sparse precision.",
      ">" = "Supply a tree with strictly positive lengths for all branches."
    ))
  }
  n_total <- info$n_tip + info$n_node
  ## Order augmented nodes internal-first, tips-last -- matching the convention
  ## MCMCglmm::inverseA() used ("tips live at the end") that the downstream fit
  ## and its seed-tuned tests were built around. Node ordering never changes the
  ## fitted model (the internal nodes are marginalised), but keeping tips last
  ## makes this builder a numerical drop-in for the previous MCMCglmm path so the
  ## sparse-Cholesky trajectory of fragile fits is unchanged.
  internal_nodes <- setdiff(seq.int(info$n_tip + 1L, n_total), info$root)
  included_nodes <- c(internal_nodes, seq_len(info$n_tip))
  node_index <- integer(n_total)
  node_index[included_nodes] <- seq_along(included_nodes)
  n_aug <- length(included_nodes)

  scale <- if (isTRUE(correlation)) info$height else 1
  ## Retain the original reciprocal-then-scale arithmetic for ordinary trees.
  ## For subnormal lengths the reciprocal alone can overflow even when the
  ## scaled weight is representable, so retry those entries as a direct ratio.
  weights <- scale * (1 / edge_length)
  retry <- !is.finite(weights) | weights <= 0
  if (any(retry)) {
    weights[retry] <- scale / edge_length[retry]
  }
  if (any(!is.finite(weights)) || any(weights <= 0)) {
    cli::cli_abort(c(
      "{.arg tree} branch lengths must yield finite positive precision weights.",
      ">" = "Check for extremely short branches and correct any erroneous branch lengths."
    ))
  }

  rows <- integer(0); cols <- integer(0); values <- numeric(0)
  for (edge_id in seq_len(nrow(edge))) {
    parent <- edge[edge_id, 1L]
    child <- edge[edge_id, 2L]
    child_index <- node_index[[child]]
    weight <- weights[[edge_id]]
    rows <- c(rows, child_index); cols <- c(cols, child_index); values <- c(values, weight)
    if (parent != info$root) {
      parent_index <- node_index[[parent]]
      rows <- c(rows, parent_index, parent_index, child_index)
      cols <- c(cols, parent_index, child_index, parent_index)
      values <- c(values, weight, -weight, -weight)
    }
  }
  node_labels <- .gllvm_phylo_augmented_node_labels(included_nodes, info$tip_label)
  precision <- Matrix::drop0(Matrix::sparseMatrix(
    i = rows, j = cols, x = values,
    dims = c(n_aug, n_aug), dimnames = list(node_labels, node_labels)
  ))
  ## Repeated diagonal triplets may overflow even if each weight is finite.
  if (any(!is.finite(precision@x))) {
    cli::cli_abort(c(
      "{.arg tree} branch lengths yield non-finite sparse precision entries.",
      ">" = "Check for extremely short branches sharing a node and correct any erroneous lengths."
    ))
  }
  tip_node_index <- node_index[seq_len(info$n_tip)]
  names(tip_node_index) <- info$tip_label
  species_node_index <- if (is.null(info$species_index)) {
    NULL
  } else {
    out <- tip_node_index[info$species_index]
    names(out) <- info$species_levels
    out
  }
  ## One independent increment per non-root node. The edge-to-node change
  ## of basis has determinant +/-1, including for non-ultrametric raw trees.
  list(
    precision = precision,
    log_det_precision = n_aug * log(scale) - sum(log(edge_length)),
    correlation = isTRUE(correlation), scale = scale,
    node_id = included_nodes, node_index = node_index, node_labels = node_labels,
    tip_label = info$tip_label, tip_node_index = tip_node_index,
    species_levels = info$species_levels, species_tip_index = info$species_index,
    species_node_index = species_node_index,
    observation_species_index = info$observation_species_index,
    root = info$root, height = info$height
  )
}
