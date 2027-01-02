## Direct precision-builder regressions. No model fits, random trees, or
## optional reference packages are needed for these small dense oracles.

guard_pedigree <- function() {
  data.frame(
    id = c("A", "B", "C"),
    dam = c(NA, NA, "A"),
    sire = c(NA, NA, "B"),
    stringsAsFactors = FALSE
  )
}

guard_phylo <- function() {
  ## Root 4, internal node 5. All three tips have height 3.
  ## Deliberately put a daughter edge before its parent's incoming edge.
  structure(list(
    edge = matrix(c(5L, 2L, 4L, 1L, 4L, 5L, 5L, 3L),
                  ncol = 2L, byrow = TRUE),
    edge.length = c(2, 3, 1, 2),
    tip.label = c("a", "b", "c"),
    Nnode = 2L
  ), class = "phylo")
}

guard_star <- function(lengths = c(2, 2)) {
  structure(list(
    edge = matrix(c(3L, 1L, 3L, 2L), ncol = 2L, byrow = TRUE),
    edge.length = lengths,
    tip.label = c("a", "b"),
    Nnode = 1L
  ), class = "phylo")
}

test_that("one-dimensional array pedigree columns read as plain vectors", {
  ped <- guard_pedigree()
  plain <- .gllvm_standardize_pedigree(ped)
  for (field in c("id", "dam", "sire")) ped[[field]] <- array(ped[[field]])
  expect_identical(.gllvm_standardize_pedigree(ped), plain)
})

test_that("pedigree columns must be atomic vectors", {
  for (field in c("id", "dam", "sire")) {
    for (bad in list(list(1:2, 3:4, 5:6), matrix(1:3, ncol = 1L),
                     matrix(1:6, nrow = 3L))) {
      ped <- guard_pedigree()
      ped[[field]] <- bad
      expect_error(.gllvm_standardize_pedigree(ped), "atomic vector")
    }
  }
  ped <- guard_pedigree()
  ped$another <- ped$id
  names(ped)[[4L]] <- "id"
  expect_error(.gllvm_standardize_pedigree(ped), "exactly one")
  expect_error(.gllvm_standardize_pedigree(list()), "data frame")
  expect_error(.gllvm_standardize_pedigree(guard_pedigree()[1:2]), "sire")
})

test_that("pedigree label validation happens before lossy conversion", {
  for (bad in list(c(1, NA_real_), c(1, NaN), c(1, Inf), c(-Inf, 2),
                   factor(c("A", NA)), factor(c("A", "  ")),
                   c("A", "\t\r\n"), c("", "B"))) {
    ped <- data.frame(id = bad, dam = NA, sire = NA)
    expect_error(.gllvm_standardize_pedigree(ped), "non-missing|finite")
  }
  for (field in c("dam", "sire")) {
    for (bad in c(NaN, Inf, -Inf)) {
      ped <- guard_pedigree()
      ped[[field]] <- c(NA_real_, NA_real_, bad)
      expect_error(.gllvm_standardize_pedigree(ped), "finite")
    }
  }
  ped <- data.frame(
    id = factor(c(" A ", "B", "C", "D")),
    dam = factor(c("\t", "   ", " A ", "0")),
    sire = factor(c("", NA, "B", "\n"))
  )
  sp <- .gllvm_standardize_pedigree(ped)
  expect_identical(sp$id, c(" A ", "B", "C", "D"))
  expect_identical(sp$dam, c(NA_character_, NA_character_, " A ", NA_character_))
  expect_identical(sp$sire, c(NA_character_, NA_character_, "B", NA_character_))
  numeric_ped <- data.frame(id = 1:3, dam = c(NA, 0, 1), sire = c(0, NA, 2))
  expect_identical(.gllvm_standardize_pedigree(numeric_ped)$id, as.character(1:3))
  expect_equal(unname(as.matrix(.gllvm_pedigree_precision(numeric_ped))),
               unname(as.matrix(.gllvm_pedigree_precision(guard_pedigree()))))
})

test_that("horizontal and vertical whitespace cannot serve as labels", {
  for (blank in c("\v", "\f", "\u00a0", "\u2003", " \t\v\f")) {
    ped <- guard_pedigree()
    ped$id[[3L]] <- blank
    expect_error(.gllvm_standardize_pedigree(ped), "non-missing")
    ped <- guard_pedigree()
    ped$dam[[3L]] <- blank
    ped$sire[[3L]] <- blank
    sp <- .gllvm_standardize_pedigree(ped)
    expect_true(is.na(sp$dam[[3L]]))
    expect_true(is.na(sp$sire[[3L]]))
    tree <- guard_phylo()
    expect_error(.gllvm_validate_phylo_tree(tree, species = blank),
                 "missing or empty")
    tree$tip.label[[1L]] <- blank
    expect_error(.gllvm_validate_phylo_tree(tree), "tip labels")
  }
})

test_that("self-parenting and longer pedigree cycles fail explicitly", {
  for (field in c("dam", "sire")) {
    ped <- guard_pedigree()
    ped[[field]][[3L]] <- "C"
    expect_error(.gllvm_standardize_pedigree(ped), "own parent")
    expect_error(.gllvm_pedigree_precision(ped), "cycles")
  }
  ped <- guard_pedigree()
  ped$dam <- c("B", "A", NA)
  ped$sire <- NA_character_
  expect_error(.gllvm_pedigree_precision(ped), "cycles")
  expect_error(.gllvm_pedigree_precision_dense_F(ped), "cycles")
  ped$dam <- c("B", "C", "A")
  expect_error(.gllvm_pedigree_precision(ped), "cycles")
})

test_that("diagnostics interpolate labels as data rather than glue templates", {
  ped <- guard_pedigree()
  ped$dam[[3L]] <- "{not_a_glue_expression}"
  expect_error(.gllvm_standardize_pedigree(ped, object = "{unknown_object}"),
               "must appear")
  expect_error(.gllvm_validate_phylo_species("{unknown_species}", c("a", "b")),
               "represented")
})

test_that("all founders give zero inbreeding and identity precision", {
  ped <- data.frame(id = letters[1:5], dam = NA, sire = "0")
  sp <- .gllvm_standardize_pedigree(ped)
  expect_identical(.gllvm_pedigree_topological_order(sp), 1:5)
  expect_identical(.gllvm_pedigree_inbreeding_meuwissen_luo(sp), numeric(5L))
  ans <- .gllvm_pedigree_precision(ped)
  expect_s4_class(ans, "dgCMatrix")
  expect_identical(rownames(ans), ped$id)
  expect_identical(colnames(ans), ped$id)
  expect_equal(unname(as.matrix(ans)), diag(5L))
})

test_that("selfing and single-parent pedigrees agree with the dense inverse", {
  ## B is a selfed offspring of A; C and D each have one unknown parent.
  ## E and F exercise repeated ancestors and selfing of an inbred parent.
  ped <- data.frame(
    id = LETTERS[1:6],
    dam = c(NA, "A", "B", NA, "C", "E"),
    sire = c(NA, "A", NA, "B", "D", "E"),
    stringsAsFactors = FALSE
  )
  sp <- .gllvm_standardize_pedigree(ped)
  A <- .gllvm_pedigree_additive_relationship(sp)
  F_ml <- .gllvm_pedigree_inbreeding_meuwissen_luo(sp)
  expect_equal(F_ml, unname(diag(A) - 1), tolerance = 1e-12)
  expect_equal(F_ml[1:4], c(0, 0.5, 0, 0), tolerance = 1e-12)
  expected <- solve(A)
  direct <- .gllvm_pedigree_quaas_ainv(sp, F_ml)
  expect_equal(as.matrix(direct), expected, tolerance = 1e-12)
  expect_true(Matrix::isSymmetric(direct))
  shuffled <- ped[c(6L, 4L, 2L, 5L, 1L, 3L), , drop = FALSE]
  observed <- as.matrix(.gllvm_pedigree_precision(shuffled))
  expect_equal(observed[sp$id, sp$id], expected, tolerance = 1e-12)
  dense_F <- as.matrix(.gllvm_pedigree_precision_dense_F(shuffled))
  expect_equal(dense_F[sp$id, sp$id], expected, tolerance = 1e-12)
})

test_that("ordered pedigree helpers reject unavailable parents and invalid F", {
  sp <- .gllvm_standardize_pedigree(guard_pedigree())
  reversed <- sp[3:1, , drop = FALSE]
  expect_error(.gllvm_pedigree_inbreeding_meuwissen_luo(reversed), "ancestors")
  expect_error(.gllvm_pedigree_quaas_ainv(reversed, numeric(3L)), "ancestors")
  expect_error(.gllvm_pedigree_additive_relationship(reversed), "ancestors")
  for (field in c("dam", "sire")) {
    unknown <- sp
    unknown[[field]][[3L]] <- "unknown"
    expect_error(.gllvm_pedigree_inbreeding_meuwissen_luo(unknown), "must appear")
    expect_error(.gllvm_pedigree_quaas_ainv(unknown, numeric(3L)), "must appear")
    expect_error(.gllvm_pedigree_additive_relationship(unknown), "must appear")
  }
  for (bad in list(numeric(), numeric(2L), rep("0", 3L), matrix(0, 3L, 1L),
                   c(NA, 0, 0), c(0, Inf, 0), c(0, NaN, 0),
                   c(-0.1, 0, 0), c(0, 0, 1.1))) {
    expect_error(.gllvm_pedigree_quaas_ainv(sp, bad), "Finb")
  }
  expect_error(.gllvm_pedigree_quaas_ainv(sp, c(1, 1, 0)), "sampling variance")
})

test_that("phylogenetic node counts are checked before integer coercion", {
  for (bad in list(NULL, NA_real_, NaN, Inf, -Inf, 0, -1, 1.5, "2", TRUE,
                   numeric(), c(2, 2), matrix(2), .Machine$integer.max,
                   as.double(.Machine$integer.max) + 1, 1e100)) {
    tree <- guard_phylo()
    tree$Nnode <- bad
    expect_warning(expect_error(.gllvm_validate_phylo_tree(tree), "Nnode"), NA)
  }
  tree <- guard_phylo()
  tree$Nnode <- 100000000L
  expect_error(.gllvm_validate_phylo_tree(tree), "connected|Nnode")
})

test_that("phylogenetic scalar controls are validated in both scaling modes", {
  tree <- guard_phylo()
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, -0.1, TRUE,
                   "0", c(0, 1), matrix(0))) {
    expect_error(.gllvm_validate_phylo_tree(tree, tolerance = bad), "tolerance")
    expect_error(.gllvm_phylo_tree_precision(tree, correlation = FALSE,
                                             tolerance = bad), "tolerance")
  }
  for (bad in list(NULL, logical(), NA, 1, "TRUE", c(TRUE, FALSE), matrix(TRUE))) {
    expect_error(.gllvm_validate_phylo_tree(tree, require_ultrametric = bad),
                 "require_ultrametric")
    expect_error(.gllvm_phylo_tree_precision(tree, correlation = bad), "correlation")
  }
  expect_true(.gllvm_validate_phylo_tree(tree, tolerance = 0)$is_ultrametric)
  tree$edge.length[[1L]] <- 2 + 1e-9
  expect_error(.gllvm_validate_phylo_tree(tree, tolerance = 0), "ultrametric")
  expect_true(.gllvm_validate_phylo_tree(tree, tolerance = 1e-8)$is_ultrametric)
  expect_false(.gllvm_validate_phylo_tree(tree, tolerance = 0,
                                           require_ultrametric = FALSE)$is_ultrametric)
})

test_that("phylogenetic indices reject non-finite, fractional and invalid values", {
  for (bad in c(NA_real_, NaN, Inf, -Inf, 0, -1, 1.5, 6, 1e100)) {
    tree <- guard_phylo()
    tree$edge[1L, 2L] <- bad
    expect_warning(expect_error(.gllvm_validate_phylo_tree(tree),
                                "node indices|numeric matrix"), NA)
  }
  for (bad in list(NULL, 1:8, matrix(1:6, ncol = 3L), matrix("1", 4L, 2L))) {
    tree <- guard_phylo()
    tree$edge <- bad
    expect_error(.gllvm_validate_phylo_tree(tree), "two-column")
  }
  tree <- guard_phylo()
  tree$edge[1L, 1L] <- 1L
  expect_error(.gllvm_validate_phylo_tree(tree), "tip nodes")
  tree <- guard_phylo()
  tree$edge[1L, 2L] <- 3L
  expect_error(.gllvm_validate_phylo_tree(tree), "more than one parent")
  tree <- guard_phylo()
  tree$edge[3L, 2L] <- 4L
  expect_error(.gllvm_validate_phylo_tree(tree), "self-loop")
})

test_that("cycles and disconnected phylogenies fail without unbounded traversal", {
  ## A disconnected two-node cycle has unique children and exactly N-1 edges.
  tree <- guard_star()
  tree$Nnode <- 3L
  tree$edge <- rbind(tree$edge, c(4L, 5L), c(5L, 4L))
  tree$edge.length <- rep(1, 4L)
  expect_error(.gllvm_validate_phylo_tree(tree), "connected|cycles")
  ## A cycle containing every internal node has no root.
  tree <- guard_phylo()
  tree$edge <- rbind(tree$edge, c(5L, 4L))
  tree$edge.length <- c(tree$edge.length, 1)
  expect_error(.gllvm_validate_phylo_tree(tree), "root|cycles")
  ## Exercise the traversal's own visited guard independently of validation.
  cycle <- matrix(c(3L, 4L, 4L, 3L), ncol = 2L, byrow = TRUE)
  expect_error(.gllvm_phylo_node_depths(cycle, c(1, 1), 4L, 3L), "cycle")
  tree <- guard_phylo()
  tree$edge <- tree$edge[-1L, , drop = FALSE]
  tree$edge.length <- tree$edge.length[-1L]
  expect_error(.gllvm_validate_phylo_tree(tree), "connected|edge")
  tree <- guard_phylo()
  tree$edge <- tree$edge[-3L, , drop = FALSE]
  tree$edge.length <- tree$edge.length[-3L]
  expect_error(.gllvm_validate_phylo_tree(tree), "root")
  tree <- guard_phylo()
  tree$edge[, 1L] <- 4L
  expect_error(.gllvm_validate_phylo_tree(tree), "internal node")
})

test_that("tip and observed species labels are checked before coercion", {
  tree <- guard_phylo()
  for (bad in list(list("a", "b"), matrix(c("a", "b"), ncol = 1L),
                   data.frame(x = "a"), array("a", dim = c(1L, 1L, 1L)))) {
    expect_error(.gllvm_validate_phylo_species(bad, tree$tip.label), "atomic vector")
    expect_error(.gllvm_validate_phylo_tree(tree, species = bad), "atomic vector")
    expect_error(.gllvm_phylo_tree_precision(tree, species = bad), "atomic vector")
  }
  for (bad in list(character(), NA_character_, "", "  \t", factor(c("a", NA)),
                   NaN, Inf, -Inf)) {
    expect_error(.gllvm_validate_phylo_tree(tree, species = bad), "species")
  }
  expect_error(.gllvm_validate_phylo_tree(tree, species = NA_character_),
               "missing or empty labels")
  expect_error(.gllvm_validate_phylo_tree(tree, species = Inf), "non-finite")
  expect_error(.gllvm_validate_phylo_tree(tree, species = "unknown"), "represented")
  for (bad in list(c("a", " ", "c"), c("a", NA, "c"), matrix(letters[1:3]),
                   factor(letters[1:3]), "a")) {
    invalid <- tree
    invalid$tip.label <- bad
    expect_error(.gllvm_validate_phylo_tree(invalid), "tip labels")
  }
  invalid <- tree
  invalid$tip.label <- c("a", "a", "c")
  expect_error(.gllvm_validate_phylo_tree(invalid), "unique")
  expect_null(.gllvm_validate_phylo_species(NULL, tree$tip.label))
  expect_identical(.gllvm_validate_phylo_species(c(2, 1, 2), c("1", "2")),
                   c("2", "1"))
})

test_that("observed species mappings preserve first occurrence and tips-last order", {
  tree <- guard_phylo()
  species <- factor(c("c", "a", "c", "a"), levels = c("b", "a", "c"))
  p <- .gllvm_phylo_tree_precision(tree, species)
  expect_identical(p$node_id, c(5L, 1L, 2L, 3L))
  expect_identical(p$node_labels, c("node5", "a", "b", "c"))
  expect_identical(p$node_index, c(2L, 3L, 4L, 0L, 1L))
  expect_identical(p$tip_node_index, c(a = 2L, b = 3L, c = 4L))
  expect_identical(p$species_levels, c("c", "a"))
  expect_identical(p$species_tip_index, c(3L, 1L))
  expect_identical(p$species_node_index, c(c = 4L, a = 2L))
  expect_identical(p$observation_species_index, c(1L, 2L, 1L, 2L))
  absent <- .gllvm_phylo_tree_precision(tree)
  expect_null(absent$species_levels)
  expect_null(absent$species_node_index)
  expect_null(absent$observation_species_index)
})

test_that("branch lengths and accumulated depths have explicit numerical guards", {
  for (bad in list(NULL, c(1, 1), rep(NA_real_, 4L), c(1, 1, Inf, 1),
                   c(1, 1, NaN, 1), rep("1", 4L), matrix(1, 4L, 1L))) {
    tree <- guard_phylo()
    tree$edge.length <- bad
    expect_error(.gllvm_validate_phylo_tree(tree), "finite branch lengths")
  }
  tree <- guard_phylo()
  tree$edge.length[[1L]] <- -1
  expect_error(.gllvm_validate_phylo_tree(tree), "non-negative")
  tree <- guard_phylo()
  tree$edge.length <- c(3, 3, 0, 3)
  expect_true(.gllvm_validate_phylo_tree(tree)$is_ultrametric)
  expect_error(.gllvm_phylo_tree_precision(tree), "positive")
  expect_error(.gllvm_validate_phylo_tree(guard_star(c(0, 0))), "positive")
  tree <- guard_phylo()
  tree$edge.length <- rep(.Machine$double.xmax, 4L)
  expect_error(.gllvm_validate_phylo_tree(tree, require_ultrametric = FALSE),
               "finite root-to-node")
  tiny <- .Machine$double.xmin / 8
  if (tiny > 0) {
    tree <- guard_star(rep(tiny, 2L))
    expect_error(.gllvm_phylo_tree_precision(tree, correlation = FALSE),
                 "finite positive precision")
    scaled <- .gllvm_phylo_tree_precision(tree)
    expect_equal(unname(as.matrix(scaled$precision)), diag(2L), tolerance = 1e-12)
    expect_equal(scaled$log_det_precision, 0, tolerance = 1e-12)
  }
})

test_that("ultrametricity is invariant to branch-length units", {
  units <- c(1, 1e-12, 1e-100, .Machine$double.xmin / 8)
  for (unit in units[units > 0]) {
    tree <- guard_star(c(unit, 2 * unit))
    expect_error(.gllvm_phylo_tree_precision(tree), "ultrametric")
    info <- .gllvm_validate_phylo_tree(tree, require_ultrametric = FALSE)
    expect_false(info$is_ultrametric)
    tree <- guard_star(c(unit, unit))
    p <- .gllvm_phylo_tree_precision(tree)
    expect_equal(unname(as.matrix(p$precision)), diag(2L), tolerance = 1e-12)
  }
  tree <- guard_star(c(1e-12, 2e-12))
  raw <- .gllvm_phylo_tree_precision(tree, correlation = FALSE)
  expect_equal(unname(as.matrix(raw$precision)), diag(c(1e12, 5e11)),
               tolerance = 1e-12)
})

test_that("raw and correlation precision agree with full dense Brownian covariance", {
  tree <- guard_phylo()
  ## Augmented order: node 5, a, b, c. Entries are shared path lengths
  ## from root 4; this oracle does not use precision assembly or inversion rules.
  covariance <- matrix(c(
    1, 0, 1, 1,
    0, 3, 0, 0,
    1, 0, 3, 1,
    1, 0, 1, 3
  ), nrow = 4L, byrow = TRUE)
  raw <- .gllvm_phylo_tree_precision(tree, correlation = FALSE)
  scaled <- .gllvm_phylo_tree_precision(tree, correlation = TRUE)
  expect_equal(raw$scale, 1)
  expect_equal(scaled$scale, 3)
  for (p in list(raw, scaled)) {
    Q <- as.matrix(p$precision)
    expected <- covariance / p$scale
    expect_s4_class(p$precision, "dgCMatrix")
    expect_true(Matrix::isSymmetric(p$precision))
    expect_identical(rownames(Q), p$node_labels)
    expect_identical(colnames(Q), p$node_labels)
    expect_equal(unname(Q), solve(expected), tolerance = 1e-12)
    expect_equal(unname(solve(Q)), expected, tolerance = 1e-12)
    expect_equal(p$log_det_precision,
                 as.numeric(determinant(Q, logarithm = TRUE)$modulus),
                 tolerance = 1e-12)
    expect_equal(p$log_det_precision,
                 -as.numeric(determinant(expected, logarithm = TRUE)$modulus),
                 tolerance = 1e-12)
  }
  expect_equal(as.matrix(scaled$precision), 3 * as.matrix(raw$precision),
               tolerance = 1e-12)
  expect_equal(scaled$log_det_precision - raw$log_det_precision,
               4 * log(3), tolerance = 1e-12)
  permutation <- c(4L, 2L, 1L, 3L)
  tree$edge <- tree$edge[permutation, , drop = FALSE]
  tree$edge.length <- tree$edge.length[permutation]
  reordered <- .gllvm_phylo_tree_precision(tree)
  expect_equal(as.matrix(reordered$precision), as.matrix(scaled$precision),
               tolerance = 1e-12)
  expect_identical(reordered$node_id, scaled$node_id)
})

test_that("non-ultrametric trees retain raw covariance and log determinant", {
  tree <- guard_phylo()
  tree$edge.length[[4L]] <- 4
  expect_error(.gllvm_phylo_tree_precision(tree), "ultrametric")
  p <- .gllvm_phylo_tree_precision(tree, correlation = FALSE)
  expected <- matrix(c(
    1, 0, 1, 1,
    0, 3, 0, 0,
    1, 0, 3, 1,
    1, 0, 1, 5
  ), nrow = 4L, byrow = TRUE)
  expect_false(p$correlation)
  expect_equal(unname(as.matrix(p$precision)), solve(expected), tolerance = 1e-12)
  expect_equal(p$log_det_precision,
               -as.numeric(determinant(expected, logarithm = TRUE)$modulus),
               tolerance = 1e-12)
})

test_that("two-tip star trees have no augmented internal rows", {
  tree <- guard_star()
  raw <- .gllvm_phylo_tree_precision(tree, correlation = FALSE)
  scaled <- .gllvm_phylo_tree_precision(tree)
  expect_identical(scaled$node_id, 1:2)
  expect_identical(scaled$tip_node_index, c(a = 1L, b = 2L))
  expect_identical(scaled$node_labels, c("a", "b"))
  expect_equal(unname(as.matrix(raw$precision)), diag(0.5, 2L))
  expect_equal(unname(as.matrix(scaled$precision)), diag(2L))
  expect_equal(raw$log_det_precision, -2 * log(2), tolerance = 1e-12)
  expect_equal(scaled$log_det_precision, 0, tolerance = 1e-12)
})
