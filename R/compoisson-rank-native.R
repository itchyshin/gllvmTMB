.compoisson_rank_numeric <- function(x) {
  is.numeric(x) && !is.object(x) && is.null(dim(x)) &&
    typeof(x) %in% c("integer", "double")
}

.compoisson_rank_scalar <- function(x) {
  .compoisson_rank_numeric(x) && length(x) == 1L && is.finite(x)
}

.compoisson_rank_integer <- function(x, lower = 0, upper = .Machine$integer.max) {
  .compoisson_rank_numeric(x) && length(x) > 0L &&
    all(is.finite(x)) && all(x >= lower & x <= upper & x == floor(x))
}

.compoisson_rank_support <- function(support_log_factorial) {
  if (!.compoisson_rank_numeric(support_log_factorial) ||
      length(support_log_factorial) < 2L ||
      length(support_log_factorial) > .Machine$integer.max ||
      any(!is.finite(support_log_factorial)) ||
      any(support_log_factorial < 0) ||
      any(support_log_factorial[1:2] != 0) ||
      is.unsorted(support_log_factorial)) {
    cli::cli_abort(c(
      "The support_log_factorial vector must contain finite nonnegative log factorials starting at zero.",
      ">" = "Construct the vector with {.code lgamma(seq_len(support + 1L))} for a positive integer support."
    ))
  }
  invisible(TRUE)
}

.compoisson_rank_data <- function(y, group, trait, kernels, keep = rep(TRUE, length(y)),
                                 support = 90L) {
  if (!.compoisson_rank_numeric(y) || length(y) == 0L ||
      !is.logical(keep) || is.object(keep) || !is.null(dim(keep)) ||
      length(keep) != length(y) || anyNA(keep)) {
    cli::cli_abort(c(
      "Supply a count vector and one TRUE or FALSE mask value per count.",
      ">" = "Use a nonempty numeric vector for {.arg y} and an equally long logical vector without missing values for {.arg keep}."
    ))
  }
  if (!.compoisson_rank_integer(group, 1) ||
      !.compoisson_rank_integer(trait, 1) ||
      length(group) != length(y) || length(trait) != length(y)) {
    cli::cli_abort(c(
      "Supply positive integer group and trait indices for every count.",
      ">" = "Use finite, one-based integer vectors of the same length as {.arg y}."
    ))
  }
  if (!.compoisson_rank_scalar(support) ||
      support < 1 || support != floor(support) || support >= .Machine$integer.max) {
    cli::cli_abort(c(
      "Use a positive integer endpoint for the count partition sum.",
      ">" = "Set {.arg support} to a single positive integer smaller than {.code .Machine$integer.max}."
    ))
  }
  if (!is.list(kernels) || is.data.frame(kernels) || !is.null(dim(kernels)) ||
      length(kernels) != 2L) {
    cli::cli_abort(c(
      "Supply two group kernels for this COM-Poisson objective.",
      ">" = "Pass a list containing exactly two numeric group covariance matrices."
    ))
  }

  use <- keep & !is.na(y)
  if (!any(use) || any(is.nan(y[keep])) || any(!is.finite(y[use])) ||
      any(y[use] < 0 | y[use] != floor(y[use]))) {
    cli::cli_abort(c(
      "The COM-Poisson objective needs measured nonnegative integer counts.",
      ">" = "Use the original counts, keep observed zeros, and retain at least one measured count in the split."
    ))
  }
  traits <- sort(unique(trait))
  if (!all(traits == seq_along(traits)) || length(unique(trait[use])) != length(traits)) {
    cli::cli_abort(c(
      "Use consecutive trait indices and retain a measured count for every trait.",
      ">" = "Number traits from one without gaps and check that each training split includes every trait."
    ))
  }
  groups <- sort(unique(group[use]))
  roots <- lapply(kernels, function(kernel) {
    if (!is.matrix(kernel) || !is.numeric(kernel) ||
        !typeof(kernel) %in% c("integer", "double") ||
        nrow(kernel) != ncol(kernel) ||
        nrow(kernel) < max(group) || any(!is.finite(kernel)) ||
        !isTRUE(isSymmetric(kernel))) {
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
  if (any(!is.finite(stats))) {
    cli::cli_abort(c(
      "The aggregated COM-Poisson count statistics are nonfinite.",
      ">" = "Check unusually large counts and repeated measurements for data-entry errors."
    ))
  }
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
  if (!is.list(report) || is.data.frame(report) ||
      !all(c("eta", "log_partition") %in% names(report)) ||
      !.compoisson_rank_numeric(report[["eta"]]) ||
      !.compoisson_rank_numeric(report[["log_partition"]]) ||
      !length(report[["eta"]]) ||
      length(report[["eta"]]) != length(report[["log_partition"]]) ||
      any(!is.finite(report[["eta"]])) ||
      any(!is.finite(report[["log_partition"]]))) {
    cli::cli_abort(c(
      "The COM-Poisson report needs equally long, nonempty finite numeric eta and log_partition vectors.",
      ">" = "Obtain a fresh report from the evaluated tape and check both reported vectors."
    ))
  }
  if (!.compoisson_rank_scalar(exponent) || exponent <= 0) {
    cli::cli_abort(c(
      "The COM-Poisson exponent must be a finite positive number.",
      ">" = "Supply a single strictly positive dispersion exponent on its natural scale."
    ))
  }
  .compoisson_rank_support(support_log_factorial)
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
