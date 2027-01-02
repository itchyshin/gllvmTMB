# Felsenstein's Brownian-motion recursion. The numerical reference is
# GLLVModels.jl src/phylo_contrasts.jl (MIT), using make_phy() with the same
# integer node IDs. Columns use ape tip order and row signs use child IDs.
.gllvm_felsenstein_contrasts <- function(tree) {
  info <- .gllvm_validate_phylo_tree(tree, require_ultrametric = FALSE)
  if (any(tree$edge.length <= 0)) {
    cli::cli_abort(c(
      "Felsenstein contrasts require positive branch lengths.",
      ">" = "Pass a tree with estimated positive lengths for every branch."
    ))
  }
  children <- split(tree$edge[, 2L], tree$edge[, 1L])
  if (any(lengths(children) != 2L)) {
    cli::cli_abort(c(
      "Felsenstein contrasts require a strictly bifurcating tree.",
      ">" = "Use a resolved rooted tree with exactly two children at each internal node."
    ))
  }
  children <- lapply(children, sort.int)
  n_tip <- info$n_tip
  n_total <- n_tip + info$n_node
  # Work on branch lengths rescaled by an exact power of two so the longest is
  # in [1, 2). Scaling by 2^k is exact in floating point, so ordinary trees give
  # identical numbers, while lengths near the subnormal limit no longer lose the
  # variance corrections to underflow. Weights and the root variance are
  # scaled back at the end; the contrast rows and centroid weights do not
  # depend on the length units.
  scale_pow2 <- function(x, k) {
    half <- trunc(k / 2)
    x * 2^half * 2^(k - half)
  }
  pow2 <- -floor(log2(max(tree$edge.length)))
  if (!is.finite(pow2)) pow2 <- 0
  extended_length <- numeric(n_total)
  extended_length[tree$edge[, 2L]] <- scale_pow2(tree$edge.length, pow2)

  # Reverse a low-child-first depth-first traversal to match Julia's row order.
  stack <- integer(n_total)
  stack[1L] <- info$root
  top <- 1L
  preorder <- integer(n_total)
  for (i in seq_len(n_total)) {
    node <- stack[[top]]
    top <- top - 1L
    preorder[[i]] <- node
    if (node > n_tip) {
      stack[top + 1:2] <- rev(children[[as.character(node)]])
      top <- top + 2L
    }
  }

  tips <- coefficients <- vector("list", n_total)
  for (tip in seq_len(n_tip)) {
    tips[[tip]] <- tip
    coefficients[[tip]] <- 1
  }
  internal <- rev(preorder[preorder > n_tip])
  weights <- numeric(length(internal))
  row_tips <- row_values <- vector("list", length(internal))
  for (i in seq_along(internal)) {
    node <- internal[[i]]
    child <- children[[as.character(node)]]
    left <- child[[1L]]
    right <- child[[2L]]
    t_left <- extended_length[[left]]
    t_right <- extended_length[[right]]
    total <- t_left + t_right
    if (!is.finite(total)) {
      cli::cli_abort(c(
        "The sum of extended branch lengths must be finite.",
        ">" = "Rescale the branch-length units before computing contrasts."
      ))
    }
    weights[[i]] <- total
    row_tips[[i]] <- c(tips[[left]], tips[[right]])
    row_values[[i]] <- c(coefficients[[left]], -coefficients[[right]])
    tips[[node]] <- row_tips[[i]]
    coefficients[[node]] <- c(
      (t_right / total) * coefficients[[left]],
      (t_left / total) * coefficients[[right]]
    )
    # Multiplying the smaller length by a ratio avoids premature overflow.
    extended_length[[node]] <- extended_length[[node]] +
      min(t_left, t_right) * (max(t_left, t_right) / total)
    tips[child] <- list(NULL)
    coefficients[child] <- list(NULL)
  }

  U <- Matrix::sparseMatrix(
    i = rep(seq_along(internal), lengths(row_tips)),
    j = unlist(row_tips, use.names = FALSE),
    x = unlist(row_values, use.names = FALSE),
    dims = c(length(internal), n_tip),
    dimnames = list(NULL, info$tip_label)
  )
  c_root <- stats::setNames(numeric(n_tip), info$tip_label)
  c_root[tips[[info$root]]] <- coefficients[[info$root]]
  # Each substitution maps two child centroids to their weighted average and
  # difference. Its determinant has magnitude one, so the full log modulus is 0.
  weights <- scale_pow2(weights, -pow2)
  t_root <- scale_pow2(extended_length[[info$root]], -pow2)
  if (!all(is.finite(c(weights, t_root)))) {
    cli::cli_abort(c(
      "The sum of extended branch lengths must be finite.",
      ">" = "Rescale the branch-length units before computing contrasts."
    ))
  }
  list(U = U, weights = weights, c_root = c_root,
       t_root = t_root, logabsdet_T = 0)
}
