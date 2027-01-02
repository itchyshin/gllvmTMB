## Builder for a confirmatory `lambda_constraint` matrix from
## functional-group membership. The intended user is an ecologist who
## arrives with the prior hypothesis "species in group A respond to
## gradient 1, species in group B respond to gradient 2, ..." and wants
## to convert that into the pinned-Lambda matrix that `gllvmTMB()`
## expects in its `lambda_constraint` argument.
##
## This is the biology-aware companion to `suggest_lambda_constraint()`.
## `suggest_lambda_constraint()` returns a minimal *statistical*
## identification scaffold (one of three conventions). This function
## returns the full *biological* constraint matrix (group->axis +
## per-axis anchors) in one call.

#' Build a confirmatory `lambda_constraint` matrix from group membership
#'
#' Construct the `n_species` by `d` confirmatory loading-constraint matrix
#' `M` from a discrete functional-group hypothesis. Each named group is
#' pinned to load on a specific latent axis (zero on all other axes).
#' By default no `+1` anchors are applied. The latent axes already have unit
#' variance and the lower-triangular form fixes the rotation, so a `+1` anchor
#' does not set a scale: it removes a free parameter and can bias the other
#' loadings and unique variances (#1585). Anchors are an explicit opt-in via
#' `anchors`. Groups present in `group` but absent from `loads_on` remain free
#' on all axes.
#'
#' This is the recommended starting point for confirmatory JSDMs where
#' prior knowledge takes the form "species in group A respond to
#' gradient 1, species in group B respond to gradient 2, ...". The
#' engine parameterises Lambda as lower-triangular, so an axis-`j`
#' anchor must fall on species row `i >= j`; otherwise the pin has no
#' packed slot and would be dropped. Auto-anchors (`anchors = NULL`) honour
#' that rule.
#' For free-form constraint patterns (psychometric CFA, idiosyncratic
#' species-by-species pins), build the matrix directly; for purely
#' statistical identification scaffolding when no biology is in play,
#' see [suggest_lambda_constraint()].
#'
#' @param species Character vector of species names. Becomes the
#'   rownames of the returned matrix. Must match the species (i.e.
#'   `trait` levels) used in the `gllvmTMB()` fit.
#' @param group Character or factor vector parallel to `species`; the
#'   functional-group code for each species.
#' @param d Integer; number of latent axes (matches the `d` argument
#'   of `latent(0 + trait | site, d = d)`).
#' @param loads_on Named list or named integer vector mapping group code
#'   to latent axis index. For example, `list(A = 1L, B = 2L)` means
#'   species in group A load on axis 1 only (zero on all other axes),
#'   species in group B load on axis 2 only. Groups present in `group`
#'   but absent from `loads_on` remain free on all axes.
#' @param anchors Opt-in `+1` anchors. The default, `NA`, applies no anchor
#'   on any axis (a zeros-only pattern). **A `+1` anchor is a restriction,
#'   not a scale choice**: the latent axes have unit variance, so pinning a
#'   loading at 1 removes one parameter and can bias the other loadings and
#'   unique variances, with no diagnostic flagging the loss. Supply a
#'   length-`d` character vector (one anchor species per axis, pinned at
#'   `+1`; `NA` skips an axis) only when you want that restriction. Use
#'   `NULL` to auto-pick anchors as the first species of the group that loads
#'   on each axis whose row index is on or below the diagonal (row >= axis).
#'   That placement is required because the engine can pin only the lower
#'   triangle of Lambda. An explicit or auto-picked anchor in the strict
#'   upper triangle is an error.
#' @param axis_labels Optional length-`d` character vector for the
#'   matrix column names. Defaults to `c("LV1", "LV2", ...)`.
#'
#' @return An `length(species)` by `d` numeric matrix with `NA` entries
#'   (estimated), `0` entries (pinned to zero), and `1` entries (pinned
#'   at an opt-in anchor), ready to pass to `gllvmTMB()` as
#'   `lambda_constraint = list(unit = M)`.
#'
#' @seealso [suggest_lambda_constraint()] for the lower-level statistical
#'   identification scaffold, [gllvmTMB()] for the `lambda_constraint`
#'   argument.
#'
#' @examples
#' species <- c(paste0("A_", 1:3), paste0("B_", 1:3), paste0("C_", 1:4))
#' group   <- c(rep("A", 3), rep("B", 3), rep("C", 4))
#'
#' # Group A loads on axis 1; group B loads on axis 2; group C is free.
#' M <- confirmatory_lambda(
#'   species  = species,
#'   group    = group,
#'   d        = 2L,
#'   loads_on = list(A = 1L, B = 2L)
#' )
#' M
#'
#' @export
confirmatory_lambda <- function(species,
                                group,
                                d,
                                loads_on,
                                anchors     = NA,
                                axis_labels = NULL) {

  ## ---- Validation ----
  if (!is.character(species) || !is.null(dim(species)))
    cli::cli_abort(c(
      "{.code species} must be a character vector.",
      ">" = "Pass one character label per species in trait order."
    ))
  n <- length(species)
  if (n == 0L)
    cli::cli_abort(c(
      "{.code species} must have at least one element.",
      ">" = "Supply the species represented in the model."
    ))
  if (anyNA(species) || any(!nzchar(trimws(species))))
    cli::cli_abort(c(
      "{.code species} must not contain missing or blank names.",
      ">" = "Give every species a non-missing, non-blank name."
    ))
  if (anyDuplicated(species))
    cli::cli_abort(c(
      "{.code species} must not contain duplicates.",
      ">" = "Supply each species exactly once."
    ))

  if (!is.null(dim(group)) ||
      !(is.character(group) || is.factor(group) ||
        (is.numeric(group) && !is.object(group) && all(is.finite(group)))))
    cli::cli_abort(c(
      "{.code group} must be a character or factor vector, or a finite numeric vector.",
      ">" = "Pass one group code per species, in species order."
    ))
  if (length(group) != n)
    cli::cli_abort(c(
      "{.code species} and {.code group} must have the same length (got {n} and {length(group)}).",
      ">" = "Supply exactly one group code for each species."
    ))
  group <- as.character(group)
  if (anyNA(group) || any(!nzchar(trimws(group))))
    cli::cli_abort(c(
      "{.code group} must not contain missing or blank group codes.",
      ">" = "Give every species a group code; omit unconstrained groups from loads_on."
    ))

  if (!.lambda_is_count(d))
    cli::cli_abort(c(
      "{.code d} must be a single positive integer.",
      ">" = "Pass a finite whole number of latent axes."
    ))
  if (d > n)
    cli::cli_abort(c(
      "{.code d} must not exceed the number of species.",
      ">" = "Choose at most one latent axis per species row."
    ))
  d <- as.integer(d)
  .lambda_packed_size(n, d)

  if ((!is.list(loads_on) && !is.numeric(loads_on)) ||
      is.object(loads_on) || !is.null(dim(loads_on)) || length(loads_on) == 0L)
    cli::cli_abort(c(
      "{.code loads_on} must be a named list or named integer vector mapping group -> axis.",
      ">" = "Supply at least one group-to-axis mapping, for example list(A = 1L)."
    ))
  codes <- names(loads_on)
  if (is.null(codes) || anyNA(codes) || any(!nzchar(trimws(codes))))
    cli::cli_abort(c(
      "{.code loads_on} must be fully named (group codes as names).",
      ">" = "Give each mapping a non-missing, non-blank group code."
    ))
  if (anyDuplicated(codes))
    cli::cli_abort(c(
      "{.code loads_on} must not contain duplicate group names.",
      ">" = "Use one entry per group; put multiple allowed axes in a single list entry."
    ))
  ## Validate before integer conversion: as.integer() truncates fractions
  ## and silently accepts several non-numeric representations.
  for (k in seq_along(loads_on)) {
    value <- loads_on[[k]]
    ## A list entry may allow a group to load on several axes.
    ## Numeric-vector mappings naturally supply one index per group.
    if (!is.numeric(value) || is.object(value) || !is.null(dim(value)) ||
        length(value) == 0L || any(!is.finite(value)) ||
        any(value < 1 | value > d | value != floor(value)) ||
        anyDuplicated(value)) {
      grp <- codes[k]
      cli::cli_abort(c(
        "Axis index for group {.val {grp}} must be in {.code 1:{d}}.",
        ">" = "Supply distinct, finite whole-number axis indices; use a list entry for multiple axes."
      ))
    }
  }

  if (!is.null(axis_labels)) {
    if (length(axis_labels) != d)
      cli::cli_abort(c(
        "{.code axis_labels} must have length {.code d} (got {length(axis_labels)}).",
        ">" = "Supply exactly one label per latent axis."
      ))
    if (!is.character(axis_labels) || !is.null(dim(axis_labels)) ||
        anyNA(axis_labels) || any(!nzchar(trimws(axis_labels))) ||
        anyDuplicated(axis_labels))
      cli::cli_abort(c(
        "{.code axis_labels} must be a character vector of unique, non-missing, non-blank labels.",
        ">" = "Give every axis a distinct character label, or use NULL for default labels."
      ))
  }

  ## A scalar ordinary NA is the documented no-anchor sentinel. Do not let
  ## NaN, a list, or a one-cell matrix enter through that shortcut.
  no_anchors <- is.null(dim(anchors)) && !is.object(anchors) &&
    (is.logical(anchors) || is.numeric(anchors) || is.character(anchors)) &&
    length(anchors) == 1L && is.na(anchors) && !isTRUE(is.nan(anchors))
  if (!is.null(anchors) && !no_anchors) {
    if (length(anchors) != d)
      cli::cli_abort(c(
        "{.code anchors} must have length {.code d} (got {length(anchors)}).",
        ">" = "Supply one anchor per axis, NA for no anchors, or NULL for automatic anchors."
      ))
    if (!is.null(dim(anchors)) ||
        !(is.character(anchors) ||
          (!is.object(anchors) && (is.logical(anchors) || is.numeric(anchors)) &&
           all(is.na(anchors)) && !any(is.nan(anchors)))))
      cli::cli_abort(c(
        "{.code anchors} must be a character vector of species names or NA.",
        ">" = "Use species names and NA entries, or NULL for automatic anchors."
      ))
    if (!is.character(anchors)) anchors <- rep(NA_character_, d)
    if (any(!is.na(anchors) & anchors != "" & !nzchar(trimws(anchors))))
      cli::cli_abort(c(
        "{.code anchors} must not contain whitespace-only species names.",
        ">" = "Use an exact species name or NA to skip an axis."
      ))
  }

  ## ---- Build matrix ----
  M <- matrix(NA_real_, nrow = n, ncol = d)
  rownames(M) <- species
  colnames(M) <- if (is.null(axis_labels)) paste0("LV", seq_len(d)) else axis_labels

  ## Apply loads_on: group X loads on axis k => zero on all OTHER axes.
  for (grp in codes) {
    axis_for_grp <- as.integer(loads_on[[grp]])
    members <- which(group == grp)
    if (length(members) == 0L) {
      cli::cli_warn(
        "Group {.val {grp}} has no matching species in {.code group}; skipping."
      )
      next
    }
    other_axes <- setdiff(seq_len(d), axis_for_grp)
    if (length(other_axes) > 0L)
      M[members, other_axes] <- 0
  }

  ## ---- Anchors ----
  if (no_anchors) {
    ## Default: zeros-only, no +1 anchors (#1585).
    anchors <- rep(NA_character_, d)
  } else if (is.null(anchors)) {
    ## Opt-in auto-pick: for each axis with at least one loaded group, anchor
    ## on the first species of the first loaded group whose row index
    ## is on or below the diagonal. The engine has no packed slot for
    ## Lambda[i, j] when j > i (#1418).
    anchors <- rep(NA_character_, d)
    for (j in seq_len(d)) {
      groups_on_j <- codes[vapply(loads_on, function(x) j %in% x, logical(1))]
      ## Unmatched groups were already warned about and skipped above.
      groups_on_j <- groups_on_j[groups_on_j %in% group]
      if (length(groups_on_j) > 0L) {
        ## Preserve mapping order, but do not fail merely because the first
        ## group has no eligible row when a later group on this axis does.
        for (grp in groups_on_j) {
          members <- which(group == grp)
          eligible <- members[members >= j]
          if (length(eligible) > 0L) {
            anchors[j] <- species[eligible[1L]]
            break
          }
        }
        if (is.na(anchors[j])) {
          cli::cli_abort(c(
            "No species in group {.val {groups_on_j}} can anchor axis {.val {j}} under the lower-triangular loading convention.",
            "x" = "Every member sits above row {.val {j}}, so the +1 pin would fall in the strict upper triangle and cannot be applied.",
            ">" = "Reorder species so a member of a mapped group is at or below row {.val {j}}, or supply eligible anchors."
          ))
        }
      }
    }
  }

  ## Check all structural constraints before checking loads_on conflicts.
  anchored_axes <- which(!is.na(anchors) & anchors != "")
  anchor_rows <- match(anchors, species)
  for (j in anchored_axes) {
    sp <- anchors[j]
    i <- anchor_rows[j]
    if (is.na(i))
      cli::cli_abort(c(
        "Anchor species {.val {sp}} for axis {.val {j}} not in {.code species}.",
        ">" = "Use an exact species name or NA to skip this axis."
      ))
    if (j > i) {
      cli::cli_abort(c(
        "Anchor species {.val {sp}} for axis {.val {j}} sits at row {.val {i}}, which is the strict upper triangle of Lambda.",
        "x" = "The engine's lower-triangular loading parameterisation cannot pin Lambda[{i}, {j}].",
        ">" = "Choose an anchor at or below row {.val {j}}, or reorder {.code species} so {.val {sp}} is on or below the diagonal."
      ))
    }
  }

  for (j in anchored_axes) {
    sp <- anchors[j]
    i <- anchor_rows[j]
    if (!is.na(M[i, j]) && M[i, j] == 0)
      cli::cli_abort(c(
        "Anchor species {.val {sp}} for axis {.val {j}} conflicts with a zero imposed by {.code loads_on}.",
        ">" = "Choose a species allowed to load on this axis, or revise its group mapping."
      ))
    M[i, j] <- 1
  }

  lost <- .lambda_unestimable_rows(M)
  if (length(lost) > 0L) {
    cli::cli_warn(c(
      "{.val {species[lost]}} will have no estimated loading in {.fn gllvmTMB}.",
      "x" = "{cli::qty(length(lost))}{?Its/Their} group loads only on axes above {?its/their} row, where the lower-triangular loadings are fixed at 0.",
      ">" = "Renumber the axes in {.code loads_on} (give the first species' group axis 1), or reorder {.code species}."
    ))
  }

  M
}
