.compoisson_rank_data <- function(y, group, trait, kernels, keep = rep(TRUE, length(y)),
                                 support = 90L) {
  if (!is.numeric(y) || !is.null(dim(y)) || length(y) == 0L ||
      !is.logical(keep) || length(keep) != length(y) || anyNA(keep)) {
    cli::cli_abort("Supply a count vector and one TRUE or FALSE mask value per count.")
  }
  if (!is.numeric(group) || !is.numeric(trait) || length(group) != length(y) ||
      length(trait) != length(y) || any(!is.finite(group)) || any(!is.finite(trait)) ||
      any(group < 1 | group != floor(group)) || any(trait < 1 | trait != floor(trait))) {
    cli::cli_abort("Supply positive integer group and trait indices for every count.")
  }
  if (!is.numeric(support) || length(support) != 1L || !is.finite(support) ||
      support < 1 || support != floor(support) || support >= .Machine$integer.max) {
    cli::cli_abort("Use a positive integer endpoint for the count partition sum.")
  }
  if (!is.list(kernels) || length(kernels) != 2L) {
    cli::cli_abort("Supply two group kernels for this COM-Poisson objective.")
  }

  use <- keep & !is.na(y)
  if (!any(use) || any(!is.finite(y[use])) || any(y[use] < 0 | y[use] != floor(y[use]))) {
    cli::cli_abort(c(
      "The COM-Poisson objective needs measured nonnegative integer counts.",
      ">" = "Use the original counts, keep observed zeros, and retain at least one measured count in the split."
    ))
  }
  traits <- sort(unique(trait))
  if (!all(traits == seq_along(traits)) || length(unique(trait[use])) != length(traits)) {
    cli::cli_abort("Use consecutive trait indices and retain a measured count for every trait.")
  }
  groups <- sort(unique(group[use]))
  roots <- lapply(kernels, function(kernel) {
    if (!is.matrix(kernel) || !is.numeric(kernel) || nrow(kernel) != ncol(kernel) ||
        nrow(kernel) < max(group) || any(!is.finite(kernel)) || !isSymmetric(kernel)) {
      cli::cli_abort(c(
        "Each kernel must be a finite symmetric matrix covering every group index.",
        ">" = "Check that the row and column orders match the group indices and that every entry is finite."
      ))
    }
    tryCatch(t(chol(kernel[groups, groups, drop = FALSE])), error = function(condition) {
      cli::cli_abort(c(
        "Each represented group kernel must be positive definite.",
        ">" = "Check the kernel construction for duplicate group rows or invalid covariances."
      ), parent = condition)
    })
  })

  cell <- group[use] + (trait[use] - 1) * max(group)
  first <- !duplicated(cell)
  log_factorial <- lgamma(y[use] + 1)
  if (any(!is.finite(log_factorial))) {
    cli::cli_abort(c(
      "A measured count is too large to represent its log factorial.",
      ">" = "Check the unusually large count against the original record and correct any data-entry error."
    ))
  }
  stats <- rowsum(cbind(observed_count = 1, count_sum = y[use], log_factorial_sum = log_factorial),
                  cell, reorder = FALSE)
  list(compoisson_rank_objective = 1L,
       observed_count = stats[, "observed_count"],
       count_sum = stats[, "count_sum"],
       log_factorial_sum = stats[, "log_factorial_sum"],
       support_log_factorial = lgamma(seq_len(as.integer(support) + 1L)),
       group_index = as.integer(match(group[use][first], groups) - 1L),
       trait_index = as.integer(trait[use][first] - 1L),
       left_root = roots[[1L]], right_root = roots[[2L]])
}

.compoisson_rank_tail <- function(report, exponent, support_log_factorial) {
  support <- length(support_log_factorial) - 1L
  eta <- report$eta
  log_last_mass <- support * eta - exponent * utils::tail(support_log_factorial, 1L) -
    report$log_partition
  if (!length(log_last_mass) || any(!is.finite(log_last_mass))) return(Inf)
  log_ratio <- outer(eta - exponent * log(support + 1L), 0:4 * log1p(1 / support), "+")
  if (any(!is.finite(log_ratio) | log_ratio >= 0)) return(Inf)
  bound <- sweep(log_ratio - log(-expm1(log_ratio)), 1L, log_last_mass, "+")
  exp(max(sweep(bound, 2L, 0:4 * log(support), "+")))
}
