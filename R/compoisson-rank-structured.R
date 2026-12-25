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
  if (!inherits(formula, "formula") || !is.call(formula) || length(formula) != 3L ||
      !is.call(formula[[2L]]) || !identical(formula[[2L]][[1L]], quote(traits))) {
    cli::cli_abort(c(
      "Supply a wide {.fn traits} formula for COM-Poisson rank selection.",
      ">" = "Put {.code traits(count_a, count_b)} on the left-hand side of a two-sided formula."
    ))
  }
  lhs <- as.list(formula[[2L]])[-1L]
  if (length(lhs) < 2L || !all(vapply(lhs, is.name, logical(1L)))) {
    cli::cli_abort(c(
      "Supply at least two measured count columns by name in {.fn traits}.",
      ">" = "List the original count column names without transformations inside {.fn traits}."
    ))
  }
  responses <- vapply(lhs, as.character, character(1L))
  if (!is.data.frame(data) || !nrow(data) || anyDuplicated(responses) ||
      !is.character(unit) || !is.null(dim(unit)) || length(unit) != 1L ||
      is.na(unit) || !nzchar(unit) ||
      !all(c(unit, responses) %in% names(data)) ||
      !all(vapply(data[responses], .compoisson_rank_numeric, logical(1L)))) {
    cli::cli_abort(c(
      "Supply distinct numeric count columns and an existing unit column.",
      ">" = "Use a nonempty data frame with one numeric vector per named trait and specify the grouping column by name."
    ))
  }
  if (!.compoisson_rank_scalar(tie_atol) || tie_atol < 0) {
    cli::cli_abort(c(
      "The rank tie tolerance must be a finite nonnegative number.",
      ">" = "Set {.arg tie_atol} to a single finite number greater than or equal to zero."
    ))
  }
  if (!.compoisson_rank_numeric(max_candidates) || length(max_candidates) != 1L ||
      is.na(max_candidates) || max_candidates < 1 ||
      (is.finite(max_candidates) && max_candidates != floor(max_candidates))) {
    cli::cli_abort(c(
      "The maximum number of rank candidates must be a positive integer or infinity.",
      ">" = "Set {.arg max_candidates} to a positive whole number or {.code Inf}."
    ))
  }
  if (!is.list(dots) || is.data.frame(dots) || !is.null(dim(dots)) ||
      length(dots) != length(names(dots)) || anyDuplicated(names(dots)) ||
      !all(names(dots) %in% c("cluster", "missing", "silent")) ||
      any(!nzchar(names(dots))) ||
      (!is.null(dots$missing) && !identical(dots$missing, miss_control()))) {
    cli::cli_abort(c(
      "COM-Poisson rank selection uses the default fitting and missing-data controls.",
      ">" = "Remove extra fitting arguments and leave {.arg missing} at its default."
    ))
  }
  if (!is.null(dots$silent) &&
      (!is.logical(dots$silent) || !is.null(dim(dots$silent)) ||
       length(dots$silent) != 1L || is.na(dots$silent))) {
    cli::cli_abort(c(
      "The silent control must be a single nonmissing logical value.",
      ">" = "Set {.arg silent} to {.code TRUE} or {.code FALSE}, or omit it."
    ))
  }
  group_values <- data[[unit]]
  if (!is.atomic(group_values) || !is.null(dim(group_values)) ||
      length(group_values) != nrow(data) || anyNA(group_values) ||
      (is.numeric(group_values) && any(!is.finite(group_values)))) {
    cli::cli_abort(c(
      "Supply a nonmissing unit group for every measurement row.",
      ">" = "Use a grouping vector with one finite, nonmissing identifier per row."
    ))
  }
  groups <- as.character(group_values)
  if (anyNA(groups) || any(!nzchar(groups))) {
    cli::cli_abort(c(
      "Supply a nonmissing unit group for every measurement row.",
      ">" = "Replace missing or empty group labels with the corresponding unit identifiers."
    ))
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
  if (any(is.nan(values)) || any(!is.finite(values[measured])) ||
      any(values[measured] < 0 | values[measured] != floor(values[measured]))) {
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
      if (!.compoisson_rank_scalar(rank) || !rank %in% 0:1) {
        cli::cli_abort(c(
          "This COM-Poisson fitting route supports ranks zero and one for two sources.",
          ">" = "Use rank 0 or 1 for each of the two named kernels."
        ))
      }
      as.integer(rank)
    }, integer(1L))
  }

  score <- function(configuration, training) {
    if (!is.logical(training) || !is.null(dim(training)) ||
        length(training) != nrow(values) || anyNA(training)) {
      cli::cli_abort(c(
        "The COM-Poisson training mask must contain one logical value per measurement row.",
        ">" = "Check the fold assignment and supply a complete group-aligned training mask."
      ))
    }
    data_train <- .compoisson_rank_data(y, group, trait, kernels, rep(training, each = ncol(values)))
    result <- .compoisson_rank_fit(data_train, ranks_for(configuration))
    if (!result$converged) {
      cli::cli_abort(c(
        "{result$diagnostic}",
        ">" = "Check the training counts and kernel support in the failing fold before retrying."
      ))
    }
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

.compoisson_rank_fit_object <- function(object) {
  if (!inherits(object, "gllvmTMB_compoisson_rank_fit") ||
      !is.list(object) || is.data.frame(object) || !is.null(dim(object))) {
    cli::cli_abort(c(
      "Expected a selected COM-Poisson rank fit object.",
      ">" = "Use the fitted object returned by blocked COM-Poisson rank selection."
    ))
  }
  invisible(TRUE)
}

.compoisson_rank_nobs <- function(object) {
  value <- object[["nobs"]]
  if (!.compoisson_rank_scalar(value) || value < 1 || value != floor(value)) {
    cli::cli_abort(c(
      "The COM-Poisson fit must contain a positive integer nobs value.",
      ">" = "Use a complete fit with the original number of measured responses."
    ))
  }
  value
}

#' @rdname COMPoisson
#' @method logLik gllvmTMB_compoisson_rank_fit
#' @export
logLik.gllvmTMB_compoisson_rank_fit <- function(object, ...) {
  .compoisson_rank_fit_object(object)
  if (!.compoisson_rank_scalar(object[["loglik"]])) {
    cli::cli_abort(c(
      "The COM-Poisson fit must contain a finite scalar loglik value.",
      ">" = "Use a converged fit with a finite approximate marginal log likelihood."
    ))
  }
  structure(object$loglik, df = NA_integer_, nobs = .compoisson_rank_nobs(object),
            class = "logLik")
}

#' @rdname COMPoisson
#' @method nobs gllvmTMB_compoisson_rank_fit
#' @importFrom stats nobs
#' @export
nobs.gllvmTMB_compoisson_rank_fit <- function(object, ...) {
  .compoisson_rank_fit_object(object)
  .compoisson_rank_nobs(object)
}

#' @rdname COMPoisson
#' @method coef gllvmTMB_compoisson_rank_fit
#' @export
coef.gllvmTMB_compoisson_rank_fit <- function(object, ...) {
  .compoisson_rank_fit_object(object)
  parameters <- object[["parameters"]]
  traits <- object[["traits"]]
  if (!.compoisson_rank_numeric(parameters) || !length(parameters) ||
      any(!is.finite(parameters)) || is.null(names(parameters)) ||
      anyNA(names(parameters)) || any(!nzchar(names(parameters))) ||
      anyDuplicated(names(parameters))) {
    cli::cli_abort(c(
      "The COM-Poisson fit needs a finite numeric parameters vector with distinct nonempty names.",
      ">" = "Use the named parameters from a complete selected fit, including its trait intercepts."
    ))
  }
  if (!is.character(traits) || !is.null(dim(traits)) || !length(traits) ||
      anyNA(traits) || any(!nzchar(traits)) || anyDuplicated(traits) ||
      sum(startsWith(names(parameters), "intercept_")) != length(traits)) {
    cli::cli_abort(c(
      "The COM-Poisson fit needs one intercept for each distinct named trait.",
      ">" = "Check that the trait names and fitted intercepts have matching lengths and order."
    ))
  }
  stats::setNames(unname(object$parameters[startsWith(names(object$parameters), "intercept_")]),
                  object$traits)
}
