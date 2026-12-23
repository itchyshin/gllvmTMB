#' COM-Poisson family for named blocked rank selection
#'
#' Use this family with [select_lv()] or the `rank_candidates` shortcut
#' in [gllvmTMB()]. The predictor is the log rate. Each training fit
#' estimates one dispersion exponent shared by all traits.
#'
#' @details Use a wide [traits()] formula with trait intercepts, two
#'   fixed named kernels on a common grouping column, and ranks zero
#'   or one with trait-specific variances. Choose `"blocked_cv"` and
#'   assign every measurement in a group to the same fold. The
#'   information-criterion penalty at an exact zero variance is
#'   unverified; the selected fit reports its likelihood without an
#'   information-criterion degrees-of-freedom value.
#'
#' @param object A selected COM-Poisson fit.
#' @param ... Additional arguments reserved for the generic.
#' @return `COMPoisson()` returns a family specification. The fit methods
#'   return the approximate marginal log likelihood, the number of
#'   measured responses, or the estimated log-rate intercepts.
#' @examples
#' COMPoisson()
#' @export
COMPoisson <- function() {
  structure(list(family = "compoisson_rate", link = "log"),
            class = c("gllvmTMB_compoisson_rank_family", "family"))
}

.lv_compoisson_rank_selection <- function(formula, data, ranks, criterion, unit, dots,
                                         tie_atol, folds, max_candidates = Inf) {
  if (!identical(criterion, "blocked_cv")) {
    cli::cli_abort(c("COM-Poisson named rank selection currently requires blocked CV.",
                     "i" = "Information-criterion penalties at zero source variance are unverified.",
                     ">" = "Use {.code criterion = 'blocked_cv'} with group-aligned folds."))
  }
  if (!inherits(formula, "formula") || length(formula) != 3L ||
      !is.call(formula[[2L]]) || !identical(formula[[2L]][[1L]], quote(traits))) {
    cli::cli_abort("Supply a wide {.fn traits} formula for COM-Poisson rank selection.")
  }
  lhs <- as.list(formula[[2L]])[-1L]
  if (length(lhs) < 2L || !all(vapply(lhs, is.name, logical(1L)))) {
    cli::cli_abort("Supply at least two measured count columns by name in {.fn traits}.")
  }
  responses <- vapply(lhs, as.character, character(1L))
  if (!is.data.frame(data) || anyDuplicated(responses) ||
      !is.character(unit) || length(unit) != 1L || is.na(unit) ||
      !all(c(unit, responses) %in% names(data)) ||
      !all(vapply(data[responses], function(x) is.numeric(x) && is.null(dim(x)), logical(1L)))) {
    cli::cli_abort("Supply distinct numeric count columns and an existing unit column.")
  }
  if (!is.numeric(tie_atol) || length(tie_atol) != 1L || !is.finite(tie_atol) || tie_atol < 0) {
    cli::cli_abort(c(
      "The rank tie tolerance must be a finite nonnegative number.",
      ">" = "Set {.arg tie_atol} to a single finite number greater than or equal to zero."
    ))
  }
  if (length(dots) != length(names(dots)) ||
      !all(names(dots) %in% c("cluster", "missing", "silent")) ||
      any(!nzchar(names(dots))) ||
      (!is.null(dots$missing) && !identical(dots$missing, miss_control()))) {
    cli::cli_abort(c(
      "COM-Poisson rank selection uses the default fitting and missing-data controls.",
      ">" = "Remove extra fitting arguments and leave {.arg missing} at its default."
    ))
  }
  groups <- as.character(data[[unit]])
  if (anyNA(groups) || any(!nzchar(groups))) {
    cli::cli_abort("Supply a nonmissing unit group for every measurement row.")
  }
  terms <- .lv_rank_terms(formula, length(responses), fixed_kernel_diagonals = TRUE)
  grid <- .lv_rank_grid(ranks, terms, length(responses), max_candidates)
  for (name in setdiff(names(terms), names(grid))) {
    term <- terms[[name]]$matched
    if (identical(term[[1L]], quote(kernel_latent))) {
      fixed <- eval(term$d %||% 1L, environment(formula))
      .lv_rank_grid(stats::setNames(list(fixed), name), terms[name], length(responses))
    }
  }
  kernels <- .lv_named_blocked_kernels(formula, terms, grid, data, unit, dots,
    grouped_counts = TRUE, grouped_count_family = "COM-Poisson", kernel_jitter = 0)
  values <- as.matrix(data[responses])
  measured <- !is.na(values)
  if (any(!is.finite(values[measured])) || any(values[measured] < 0 |
                                             values[measured] != floor(values[measured]))) {
    cli::cli_abort(c(
      "Measured COM-Poisson responses must be finite nonnegative integer counts.",
      ">" = "Pass the original count columns and mark unmeasured responses as {.code NA}."
    ))
  }
  y <- as.vector(t(values))
  group <- rep(match(groups, rownames(kernels[[1L]])), each = ncol(values))
  trait <- rep(seq_len(ncol(values)), times = nrow(values))
  full <- .compoisson_rank_data(y, group, trait, kernels)
  ranks_for <- function(configuration) {
    vapply(names(terms), function(name) {
      term <- terms[[name]]$matched
      rank <- if (identical(term[[1L]], quote(kernel_indep))) 0L else {
        configuration[[name]] %||% eval(term$d %||% 1L, environment(formula))
      }
      as.integer(rank)
    }, integer(1L))
  }

  score <- function(configuration, training) {
    data_train <- .compoisson_rank_data(y, group, trait, kernels, rep(training, each = ncol(values)))
    result <- .compoisson_rank_fit(data_train, ranks_for(configuration))
    if (!result$converged) stop(result$diagnostic, call. = FALSE)
    .compoisson_rank_held_score(result$fit, full)$log_score
  }
  refit <- function(configuration) {
    result <- .compoisson_rank_fit(full, ranks_for(configuration))
    if (result$converged) {
      result$fit$formula <- .lv_rank_formula(formula, terms, configuration)
      result$fit$traits <- responses
      labels <- sub("^sd_", "variance_", names(result$fit$parameters))
      index <- stats::ave(seq_along(labels), labels, FUN = seq_along)
      repeated <- labels != "log_exponent"
      labels[repeated] <- paste0(labels[repeated], "_", index[repeated])
      names(result$fit$parameters) <- labels
      result$fit$attempts <- result$attempts
      class(result$fit) <- "gllvmTMB_compoisson_rank_fit"
    }
    result
  }
  .lv_select_blocked_grid(grid, folds, measured, score, refit, tie_atol, groups,
                          audit_support = TRUE)
}


#' @rdname COMPoisson
#' @method logLik gllvmTMB_compoisson_rank_fit
#' @export
logLik.gllvmTMB_compoisson_rank_fit <- function(object, ...) {
  structure(object$loglik, df = NA_integer_, nobs = object$nobs, class = "logLik")
}

#' @rdname COMPoisson
#' @method nobs gllvmTMB_compoisson_rank_fit
#' @importFrom stats nobs
#' @export
nobs.gllvmTMB_compoisson_rank_fit <- function(object, ...) {
  object$nobs
}

#' @rdname COMPoisson
#' @method coef gllvmTMB_compoisson_rank_fit
#' @export
coef.gllvmTMB_compoisson_rank_fit <- function(object, ...) {
  stats::setNames(unname(object$parameters[startsWith(names(object$parameters), "intercept_")]),
                  object$traits)
}
