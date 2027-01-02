.temporal_abort <- function(message, ...,
                            action = "See {.help [temporal_latent()](gllvmTMB::temporal_latent)} for the admitted temporal workflow.") {
  caller <- parent.frame()
  if (is.character(message) && !any(names(message) %in% c(">", "*"))) {
    message <- c(message, ">" = action)
  }
  cli::cli_abort(message, ..., .envir = caller)
}

.temporal_is_fit <- function(x) {
  inherits(x, "gllvmTMB_multi") && is.list(x) &&
    is.list(x[["temporal"]]) && isTRUE(x[["temporal"]][["active"]])
}

.temporal_finite_scalar <- function(x) {
  is.numeric(x) && is.null(dim(x)) && length(x) == 1L && is.finite(x)
}

.temporal_valid_structure <- function(x) {
  is.character(x) && is.null(dim(x)) && length(x) == 1L &&
    !is.na(x) && x %in% c("ar1", "ou")
}

.temporal_column_name <- function(x) {
  is.name(x) && nzchar(as.character(x))
}

.temporal_trait_lhs <- function(x) {
  is.call(x) && length(x) == 3L && identical(x[[1L]], as.name("+")) &&
    .temporal_finite_scalar(x[[2L]]) && x[[2L]] == 0 &&
    .temporal_column_name(x[[3L]])
}

.temporal_marker <- function(formula, time, mode, d = NULL, unique = FALSE,
                             structure = "ar1", replicate = NULL) {
  if (!is.call(formula) || !identical(formula[[1L]], as.name("|")) ||
      length(formula) != 3L || !.temporal_trait_lhs(formula[[2L]]) ||
      !.temporal_column_name(formula[[3L]])) {
    .temporal_abort("A temporal covariance term requires a formula of the form {.code 0 + trait | series}.")
  }
  if (!.temporal_column_name(time)) {
    .temporal_abort("{.arg time} must be a bare column name.")
  }
  if (!is.null(replicate) && !.temporal_column_name(replicate)) {
    .temporal_abort("{.arg replicate} must be NULL or a bare column name.")
  }
  if (identical(mode, "latent") &&
      (!.temporal_finite_scalar(d) || d != 1)) {
    .temporal_abort("{.fn temporal_latent} currently supports rank one only ({.code d = 1}).")
  }
  if (!.temporal_valid_structure(structure)) {
    .temporal_abort("{.arg structure} must be either {.code \"ar1\"} or {.code \"ou\"}.")
  }
  if (!is.logical(unique) || !is.null(dim(unique)) || length(unique) != 1L || is.na(unique)) {
    .temporal_abort("{.arg unique} must be TRUE or FALSE.")
  }
  structure(list(
    formula = formula,
    time = time,
    mode = mode,
    d = if (identical(mode, "latent")) 1L else NULL,
    unique = if (identical(mode, "latent")) unname(unique) else identical(mode, "indep"),
    structure = unname(structure),
    replicate = replicate
  ), class = c("gllvmTMB_temporal", paste0("gllvmTMB_temporal_", mode)))
}

#' Temporal independent covariance provider
#'
#' @rdname temporal_latent
#' @param formula A bar expression such as `0 + trait | series`.
#' @param time Bare column naming ordered occasions. AR1 requires integers and
#'   preserves their gaps; OU accepts elapsed numeric time without rescaling.
#' @param structure Either `"ar1"` or `"ou"`.
#' @param replicate Optional bare column distinguishing repeated measurements
#'   at a series--occasion--trait cell.
#' @return A formula marker consumed by [gllvmTMB()].
#' @export
temporal_indep <- function(formula, time, structure = "ar1", replicate = NULL) {
  if (missing(formula)) {
    .temporal_abort("A temporal covariance term requires a formula of the form {.code 0 + trait | series}.")
  }
  if (missing(time)) .temporal_abort("{.arg time} must be a bare column name.")
  .temporal_marker(substitute(formula), substitute(time), mode = "indep",
    structure = structure, replicate = substitute(replicate))
}

#' Temporal unstructured covariance provider
#'
#' @rdname temporal_latent
#' @export
temporal_dep <- function(formula, time, structure = "ar1", replicate = NULL) {
  if (missing(formula)) {
    .temporal_abort("A temporal covariance term requires a formula of the form {.code 0 + trait | series}.")
  }
  if (missing(time)) .temporal_abort("{.arg time} must be a bare column name.")
  .temporal_marker(substitute(formula), substitute(time), mode = "dep",
    structure = structure, replicate = substitute(replicate))
}

#' Temporal covariance providers
#'
#' Adds one native temporal covariance source. `temporal_indep()` fits an
#' AR1 or OU process for each trait, `temporal_dep()` fits that process with an
#' unstructured trait covariance, and `temporal_latent()` fits rank-one trait
#' loadings. With `unique = TRUE`, the temporal diagonal Psi is also correlated
#' across occasions; it is not independent occasion noise. Temporal sources can
#' be added to ordinary `unit` and `unit_obs` terms. The initial cross-source
#' cells are replicated AR1 `temporal_indep()` plus one labelled `kernel_indep()`,
#' a fixed labelled `phylo_indep()` term, or a fixed labelled `animal_indep()`
#' term, or a fixed labelled `spatial_indep()` term. The spatial cell redraws
#' its independent SPDE field during unconditional simulation. Other
#' temporal-source combinations remain unavailable. For an unreplicated,
#' Gaussian `temporal_indep()` source by itself, `forecast_temporal()`,
#' `profile_temporal()`, `bootstrap_temporal()`, and `compare_temporal()` have
#' separate bounded contracts. Generic new-data prediction, generic intervals
#' and profiles, automatic selection, and source-pair versions of those routes
#' remain unavailable.
#'
#' @section Requirements:
#' `temporal_indep()`, `temporal_dep()`, and `temporal_latent()` abort unless
#' the response is one complete Gaussian column (no missing values); the
#' long-form term is exactly `0 + trait | series` (the wide `traits(...)`
#' interface is expanded to this form first); the data have at least three
#' traits; and each series has at least three strictly ordered occasions.
#' `time` must be finite numeric; AR1 also requires integer-valued occasions
#' that preserve their gaps.
#'
#' @rdname temporal_latent
#' @param d Latent rank. This version supports `1`.
#' @param unique For `temporal_latent()`, include a trait-diagonal temporal Psi.
#' @export
temporal_latent <- function(formula, time, d = 1, structure = "ar1",
                            replicate = NULL, unique = FALSE) {
  if (missing(formula)) {
    .temporal_abort("A temporal covariance term requires a formula of the form {.code 0 + trait | series}.")
  }
  if (missing(time)) .temporal_abort("{.arg time} must be a bare column name.")
  .temporal_marker(substitute(formula), substitute(time), mode = "latent",
    d = d, unique = unique, structure = structure,
    replicate = substitute(replicate))
}

## Match the unevaluated marker against the public constructor so that
## positional and partially named arguments have ordinary R semantics.
.temporal_match_marker <- function(marker, marker_name) {
  constructor <- switch(marker_name,
    temporal_indep = temporal_indep,
    temporal_dep = temporal_dep,
    temporal_latent = temporal_latent
  )
  tryCatch(
    match.call(constructor, marker, expand.dots = FALSE),
    error = function(e) {
      detail <- conditionMessage(e)
      .temporal_abort(c(
        "{.fn {marker_name}} was called with arguments that do not match its signature.",
        "x" = "{detail}"
      ))
    }
  )
}

## Called only when the fixed-effect design is known to contain NA.
.temporal_abort_missing_covariate <- function(X_fix, mf, data, temporal,
                                              mi_vars = character(0)) {
  i <- which(rowSums(is.na(X_fix)) > 0L)[[1L]]
  used <- attr(stats::terms(mf), "factors")
  used <- intersect(rownames(used)[rowSums(used) > 0L], names(mf))
  used <- setdiff(used, mi_vars)
  is_missing <- vapply(
    used, function(v) anyNA(as.matrix(mf[[v]])[i, ]), logical(1L)
  )
  term <- used[is_missing]
  if (!length(term)) return(invisible(NULL))
  series <- as.character(data[[temporal$series_col]][[i]])
  time <- data[[temporal$time_col]][[i]]
  .temporal_abort(c(
    "Covariate{?s} {.field {term}} {?has/have} missing values and cannot be used in a temporal fit.",
    "i" = "First affected point: series {.val {series}}, time {.val {time}}.",
    ">" = "Fill the missing values, or remove every trait row at each affected series and time.",
    ">" = "Or declare a missing predictor with {.code mi()} under {.code missing = miss_control(predictor = \"model\")}."
  ), class = "gllvmTMB_temporal_missing_covariate")
}

.parse_temporal_latent_formula <- function(formula, data, trait_col = "trait") {
  rhs <- formula[[length(formula)]]
  marker <- NULL
  marker_name <- NULL
  n_marker <- 0L
  walk <- function(x) {
    if (!is.call(x)) return(x)
    if (is.name(x[[1L]]) &&
        as.character(x[[1L]]) %in% c("temporal_indep", "temporal_dep", "temporal_latent")) {
      n_marker <<- n_marker + 1L
      marker <<- x
      marker_name <<- as.character(x[[1L]])
      return(x)
    }
    for (i in seq_along(x)[-1L]) x[[i]] <- walk(x[[i]])
    x
  }
  walk(rhs)
  if (n_marker == 0L) {
    return(list(formula = formula, data = data, spec = list(active = FALSE)))
  }
  if (n_marker != 1L) {
    .temporal_abort("Only one temporal covariance term is supported in a model.")
  }
  if (length(marker) < 2L) {
    example <- paste0(marker_name, "(0 + ", trait_col, " | series, time = occasion)")
    .temporal_abort(c(
      "{.fn {marker_name}} requires a covariance specification.",
      "i" = "You wrote {.code {marker_name}()} with no formula argument.",
      ">" = "Use {.code {example}}, with the names of your own columns."
    ))
  }
  marker <- .temporal_match_marker(marker, marker_name)

  ## Inspect competing providers before covariance desugaring.
  strip_marker <- function(x) {
    if (!is.call(x)) return(x)
    if (is.name(x[[1L]]) &&
        as.character(x[[1L]]) %in% c("temporal_indep", "temporal_dep", "temporal_latent")) {
      return(quote(0))
    }
    for (i in seq_along(x)[-1L]) x[[i]] <- strip_marker(x[[i]])
    x
  }
  provider_heads <- character(0)
  find_provider_heads <- function(x) {
    if (!is.call(x)) return(invisible(NULL))
    head <- x[[1L]]
    if (is.name(head)) {
      fn <- as.character(head)
      if (grepl("^(latent|indep|dep|unique|scalar|animal_|phylo_|spatial_|kernel_|meta_|rr$|diag$|propto$|equalto$|spde$)", fn)) {
        provider_heads <<- c(provider_heads, fn)
      }
    }
    for (i in seq_along(x)[-1L]) find_provider_heads(x[[i]])
    invisible(NULL)
  }
  stripped_formula <- formula
  stripped_formula[[length(formula)]] <- strip_marker(rhs)
  find_provider_heads(stripped_formula[[length(formula)]])
  competing <- unique(c(detect_covstruct_terms(stripped_formula), provider_heads))
  source_terms <- competing[grepl(
    "^(phylo|animal|spatial|kernel|meta_|propto$|equalto$|spde$)", competing
  )]
  temporal_mode <- sub("^temporal_", "", marker_name)
  allowed_source_pair <- identical(temporal_mode, "indep") &&
    identical(length(source_terms), 1L) &&
    source_terms %in% c("kernel_indep", "phylo_indep", "animal_indep", "spatial_indep")
  source_pair <- if (isTRUE(allowed_source_pair)) source_terms[[1L]] else NULL

  ## A labelled identity animal relationship duplicates an ordinary indep
  ## effect over the same labels. Pedigree and precision inputs are different.
  find_calls_named <- function(x, target, out = list()) {
    if (!is.call(x)) return(out)
    if (is.name(x[[1L]]) && identical(as.character(x[[1L]]), target)) {
      out[[length(out) + 1L]] <- x
    }
    for (i in seq_along(x)[-1L]) out <- find_calls_named(x[[i]], target, out)
    out
  }
  marker_names_early <- names(marker)
  if (is.null(marker_names_early)) marker_names_early <- rep("", length(marker))
  marker_arg_early <- function(name, default = NULL) {
    i <- which(marker_names_early == name)
    if (length(i)) marker[[i[[1L]]]] else default
  }
  animal_shape_ready <- identical(marker_name, "temporal_indep") &&
    identical(marker_arg_early("structure", "ar1"), "ar1") &&
    .temporal_column_name(marker_arg_early("replicate", NULL))
  if (identical(source_pair, "animal_indep") && animal_shape_ready) {
    animal_call <- find_calls_named(rhs, "animal_indep")
    if (length(animal_call) == 1L) {
      animal_call <- animal_call[[1L]]
      animal_names <- names(animal_call)
      if (is.null(animal_names)) animal_names <- rep("", length(animal_call))
      animal_relationship_inputs <- c("pedigree", "A", "Ainv")
      if (sum(animal_names %in% animal_relationship_inputs) != 1L) {
        .temporal_abort(c(
          "{.fn animal_indep} accepts exactly one of {.arg pedigree}, {.arg A}, or {.arg Ainv}.",
          ">" = "Choose the one representation that defines the animal relationship matrix."
        ))
      }
      A_pos <- which(animal_names == "A")
      bar_animal <- if (length(animal_call) >= 2L) animal_call[[2L]] else NULL
      animal_group <- if (is.call(bar_animal) && length(bar_animal) == 3L &&
        is.name(bar_animal[[3L]])) as.character(bar_animal[[3L]]) else NULL
      indep_calls <- find_calls_named(stripped_formula[[length(formula)]], "indep")
      duplicate_unit_indep <- any(vapply(indep_calls, function(call) {
        if (length(call) < 2L) return(FALSE)
        bar <- call[[2L]]
        is.call(bar) && length(bar) == 3L && is.name(bar[[1L]]) &&
          identical(as.character(bar[[1L]]), "|") && is.name(bar[[3L]]) &&
          identical(as.character(bar[[3L]]), animal_group)
      }, logical(1L)))
      if (length(A_pos) == 1L && !is.null(animal_group) && animal_group %in% names(data)) {
        A_value <- tryCatch(eval(animal_call[[A_pos]], envir = environment(formula)),
          error = function(e) NULL)
        if (!is.null(A_value) && inherits(A_value, "sparseMatrix")) {
          .temporal_abort(c(
            "{.arg A} must be a dense relatedness matrix.",
            ">" = "Use {.arg Ainv} for a sparse relationship precision matrix."
          ))
        }
        if (isTRUE(duplicate_unit_indep) && !is.null(A_value)) {
          A_value <- as.matrix(A_value)
          ids <- unique(as.character(data[[animal_group]]))
          if (length(ids) && !anyNA(ids) && is.numeric(A_value) &&
              !is.null(rownames(A_value)) && !is.null(colnames(A_value)) &&
              all(ids %in% rownames(A_value)) && all(ids %in% colnames(A_value))) {
            A_observed <- A_value[ids, ids, drop = FALSE]
            scale <- max(1, max(abs(A_observed)))
            is_identity <- all(is.finite(A_observed)) &&
              max(abs(A_observed - diag(diag(A_observed), nrow = nrow(A_observed)))) <= 1e-10 * scale &&
              max(abs(diag(A_observed) - diag(A_observed)[[1L]])) <= 1e-10 * scale
            if (isTRUE(is_identity)) {
              .temporal_abort(c(
                "{.fn animal_indep} with an identity relationship duplicates {.fn indep} for the same grouping factor.",
                ">" = "Keep one static term, or supply a non-identity animal relationship."
              ))
            }
          }
        }
      }
    }
  }
  if (identical(source_pair, "spatial_indep") && animal_shape_ready) {
    spatial_call <- find_calls_named(rhs, "spatial_indep")
    if (length(spatial_call) == 1L) {
      spatial_call <- spatial_call[[1L]]
      spatial_names <- names(spatial_call)
      if (is.null(spatial_names)) spatial_names <- rep("", length(spatial_call))
      mesh_pos <- which(spatial_names == "mesh")
      temporal_bar <- marker_arg_early("formula")
      series_name <- if (is.call(temporal_bar) && length(temporal_bar) == 3L &&
        .temporal_column_name(temporal_bar[[3L]])) as.character(temporal_bar[[3L]]) else NULL
      time_name <- marker_arg_early("time")
      mesh_value <- if (length(mesh_pos) == 1L) {
        tryCatch(eval(spatial_call[[mesh_pos]], envir = environment(formula)),
          error = function(e) NULL)
      } else NULL
      xy_cols <- tryCatch(mesh_value$xy_cols, error = function(e) NULL) %||% character(0)
      if (!is.null(series_name) && .temporal_column_name(time_name) &&
          is.character(xy_cols) && length(xy_cols) == 2L && !anyNA(xy_cols) &&
          all(c(series_name, as.character(time_name), xy_cols) %in% names(data)) &&
          !anyNA(data[[series_name]]) &&
          all(vapply(c(as.character(time_name), xy_cols), function(nm) {
            x <- data[[nm]]
            is.numeric(x) && NCOL(x) == 1L && all(is.finite(x))
          }, logical(1L)))) {
        state_key <- interaction(data[[series_name]], data[[as.character(time_name)]],
          drop = TRUE, lex.order = TRUE)
        state_rows <- !duplicated(state_key)
        state <- data[state_rows, c(series_name, as.character(time_name), xy_cols), drop = FALSE]
        names(state)[1:2] <- c(".series", ".time")
        proportional <- vapply(split(state, state$.series), function(x) {
          if (nrow(x) < 3L) return(FALSE)
          lag <- abs(outer(as.numeric(x$.time), as.numeric(x$.time), `-`))
          dx <- outer(as.numeric(x[[3L]]), as.numeric(x[[3L]]), `-`)
          dy <- outer(as.numeric(x[[4L]]), as.numeric(x[[4L]]), `-`)
          distance <- sqrt(dx^2 + dy^2)
          take <- upper.tri(lag) & lag > 0
          lag <- lag[take]
          distance <- distance[take]
          isTRUE(length(lag) >= 3L && all(is.finite(lag)) &&
            all(is.finite(distance)) && stats::sd(lag) > 0 &&
            stats::sd(distance) > 0 &&
            abs(stats::cor(lag, distance)) >= 1 - 1e-10)
        }, logical(1L))
        if (any(proportional)) {
          .temporal_abort(c(
            "Temporal and spatial covariance bases are proportional within a series.",
            "i" = "Affected series: {.val {names(proportional)[proportional]}}.",
            ">" = "Use locations with spatial contrasts not determined solely by temporal lag, or fit a dedicated space-time interaction model."
          ))
        }
      }
    }
  }
  forbidden_sources <- if (allowed_source_pair) character(0) else source_terms
  if (length(forbidden_sources)) {
    .temporal_abort(c(
      "A temporal covariance term cannot be combined with another covariance source in this version.",
      "i" = "Found source provider(s): {.fn {forbidden_sources}}.",
      ">" = "Use ordinary unit/unit_obs terms, or one of the admitted replicated AR1 {.code temporal_indep() + kernel_indep()}, {.code temporal_indep() + phylo_indep()}, {.code temporal_indep() + animal_indep()}, or {.code temporal_indep() + spatial_indep()} cells. Other temporal source pairs remain deferred."
    ))
  }
  response_cols <- all.vars(formula[[2L]])
  if (length(response_cols) != 1L || !response_cols %in% names(data) ||
      anyNA(data[[response_cols]])) {
    .temporal_abort(c(
      "{.fn {marker_name}} requires complete Gaussian response values.",
      "i" = "Temporal panels are validated before ordinary missing-response handling.",
      ">" = "Remove or impute missing responses before fitting this version."
    ))
  }
  arg <- marker_arg_early
  bar <- arg("formula")
  time <- arg("time")
  mode <- sub("^temporal_", "", marker_name)
  d <- arg("d", 1)
  unique <- arg("unique", FALSE)
  structure_name <- arg("structure", "ar1")
  replicate <- arg("replicate", NULL)
  if (!.temporal_column_name(time)) {
    .temporal_abort("{.fn {marker_name}}'s {.arg time} must be a bare column name.")
  }
  if (identical(mode, "latent") &&
      (!.temporal_finite_scalar(d) || d != 1)) {
    .temporal_abort("{.fn {marker_name}} currently supports rank one only ({.code d = 1}).")
  }
  if (!.temporal_valid_structure(structure_name)) {
    .temporal_abort("A temporal covariance term requires {.code structure = \"ar1\"} or {.code \"ou\"}.")
  }
  structure_name <- unname(structure_name)
  if (!is.logical(unique) || !is.null(dim(unique)) || length(unique) != 1L || is.na(unique)) {
    .temporal_abort("{.arg unique} must be TRUE or FALSE.")
  }
  if (!is.call(bar) || !identical(bar[[1L]], as.name("|")) || length(bar) != 3L ||
      !.temporal_column_name(bar[[3L]])) {
    .temporal_abort("{.fn {marker_name}} requires {.code 0 + trait | series}.")
  }
  if (!.temporal_trait_lhs(bar[[2L]]) ||
      !identical(as.character(bar[[2L]][[3L]]), trait_col)) {
    long_form <- paste0(marker_name, "(0 + trait | series, time = occasion)")
    .temporal_abort(c(
      "{.fn {marker_name}} requires one trait-intercept block {.code 0 + {trait_col} | series}.",
      "i" = "The wide {.code traits(...)} interface is expanded to this form before temporal parsing.",
      ">" = "For long data, use {.code {long_form}}."
    ))
  }
  series <- as.character(bar[[3L]])
  time <- as.character(time)
  if (!all(c(series, time, trait_col) %in% names(data))) {
    missing_cols <- setdiff(c(series, time, trait_col), names(data))
    .temporal_abort("Temporal data are missing column(s): {.field {missing_cols}}.")
  }
  ## A one-column matrix (e.g. from scale()) or 1-d array is one occasion per
  ## row. The checks below use it as a vector; `data` itself is not changed.
  occasion <- data[[time]]
  if (!is.null(dim(occasion)) && length(dim(occasion)) <= 2L &&
      NCOL(occasion) == 1L) {
    occasion <- as.vector(occasion)
  }
  if (!is.numeric(occasion) || !is.null(dim(occasion)) || any(!is.finite(occasion))) {
    .temporal_abort("{.arg time} must contain finite numeric occasions.")
  }
  if (identical(structure_name, "ar1") && any(occasion != floor(occasion))) {
    .temporal_abort("AR1 {.arg time} must contain finite integer-valued occasions.")
  }
  if (anyNA(data[[series]]) || anyNA(data[[trait_col]])) {
    .temporal_abort("Temporal series and trait identifiers must be complete.")
  }
  traits <- unique(as.character(data[[trait_col]]))
  if (length(traits) < 3L) {
    .temporal_abort("{.fn {marker_name}} requires at least three traits.")
  }
  times_by_series <- split(occasion, as.character(data[[series]]))
  for (x in times_by_series) {
    occasions <- sort(unique(as.numeric(x)))
    if (length(occasions) < 3L || any(diff(occasions) <= 0)) {
      .temporal_abort("Each temporal series needs at least three strictly ordered occasions.")
    }
  }
  pair_key <- interaction(data[[series]], occasion, drop = TRUE, lex.order = TRUE)
  pair_col <- ".temporal_pair"
  while (pair_col %in% names(data)) pair_col <- paste0(".", pair_col)
  data[[pair_col]] <- pair_key
  pair_table <- unique(data.frame(
    pair_id = as.character(pair_key),
    series = as.character(data[[series]]),
    time = as.numeric(occasion),
    stringsAsFactors = FALSE
  ))
  pair_table <- pair_table[order(pair_table$series, pair_table$time), , drop = FALSE]

  workflow <- "unreplicated"
  if (!is.null(replicate)) {
    if (!.temporal_column_name(replicate) || !as.character(replicate) %in% names(data)) {
      .temporal_abort("{.arg replicate} must name a column in {.arg data}.")
    }
    replicate <- as.character(replicate)
    if (anyNA(data[[replicate]])) .temporal_abort("{.arg replicate} must be complete.")
    workflow <- "replicated"
    key <- interaction(pair_key, data[[replicate]], data[[trait_col]], drop = TRUE)
    if (anyDuplicated(key)) .temporal_abort("Temporal data contain duplicate series--occasion--replicate--trait rows.")
    panel <- table(interaction(pair_key, data[[replicate]], drop = TRUE), data[[trait_col]])
    if (any(panel != 1L) || any(rowSums(panel > 0L) != length(traits))) {
      .temporal_abort("Each temporal replicate must contain one complete trait panel.")
    }
    reps <- table(pair_key)
    if (any(reps < 2L * length(traits))) {
      .temporal_abort("Replicated temporal data require at least two measurements at every occasion.")
    }
  } else {
    key <- interaction(pair_key, data[[trait_col]], drop = TRUE)
    if (anyDuplicated(key)) {
      .temporal_abort("Repeated temporal observations require {.arg replicate =} to distinguish measurements.")
    }
    panel <- table(pair_key, data[[trait_col]])
    if (any(panel != 1L)) {
      .temporal_abort("Unreplicated temporal data require one complete trait panel at every occasion.")
    }
  }

  if (isTRUE(allowed_source_pair) &&
      (!identical(workflow, "replicated") || !identical(structure_name, "ar1"))) {
    .temporal_abort(c(
      "The temporal cross-source cell requires replicated AR1 observations.",
      "i" = "At zero persistence, unreplicated temporal diagonal variation cannot be separated from observation-level noise.",
      ">" = "Supply {.code replicate = measurement} with at least two complete measurements at every series--occasion, and use {.code structure = 'ar1'}."
    ))
  }

  ## The native temporal tier is supplied directly to TMB from spec.
  formula[[length(formula)]] <- strip_marker(rhs)
  list(
    formula = formula,
    data = data,
    spec = list(
      active = TRUE, workflow = workflow, pair_col = pair_col,
      pair_table = pair_table, series_col = series, time_col = time,
      replicate_col = if (is.null(replicate)) NULL else replicate,
      state_tier = "temporal", mode = mode, source_pair = source_pair,
      d = if (identical(mode, "latent")) as.integer(d) else 0L,
      unique = if (identical(mode, "latent")) unname(unique) else identical(mode, "indep"),
      structure = structure_name
    )
  )
}

.temporal_assert_no_iid_inference <- function(fit, method) {
  if (is.list(fit) && is.list(fit[["temporal"]]) &&
      isTRUE(fit[["temporal"]][["active"]])) {
    .temporal_abort(c(
      "{.fn {method}} is not available for {.fn temporal_latent} fits.",
      "i" = "Its existing algorithm assumes iid latent scores or an iid refit path.",
      ">" = "Use {.fn extract_temporal} for fitted parameters. The bounded {.fn profile_temporal} and {.fn bootstrap_temporal} helpers have their own contracts; this generic iid route remains unavailable."
    ), class = "gllvmTMB_temporal_inference_unsupported")
  }
  invisible(fit)
}

## The rank-one likelihood is invariant to a simultaneous loading/score sign
## change. Select a stable orientation without modifying fitted parameters.
.temporal_report_sign <- function(loadings) {
  if (!is.numeric(loadings) || !length(loadings) ||
      (!is.null(dim(loadings)) && !is.matrix(loadings))) {
    .temporal_abort("Temporal loadings must contain a non-empty numeric loading column.")
  }
  if (is.matrix(loadings)) {
    loading <- as.numeric(loadings[, 1L])
    trait <- rownames(loadings)
  } else {
    loading <- as.numeric(loadings)
    trait <- names(loadings)
  }
  if (any(!is.finite(loading))) {
    .temporal_abort("Temporal loadings must be finite to determine their reporting sign.")
  }
  trait <- trait %||% as.character(seq_along(loading))
  max_abs <- max(abs(loading))
  fallback <- max_abs > 0 && abs(loading[1L]) / max_abs < 1e-8
  anchor_i <- if (fallback) which.max(abs(loading)) else 1L
  list(
    multiplier = if (loading[anchor_i] < 0) -1 else 1,
    anchor_trait = trait[anchor_i],
    first_loading_negligible = fallback,
    anchor_loading = loading[anchor_i]
  )
}

#' Extract temporal covariance provider details
#'
#' Returns the fitted time parameter, trait covariance components, and public
#' series--occasion index for a native temporal-source fit.
#'
#' @param fit A fitted temporal `gllvmTMB_multi` object.
#' @return A list with `parameters`, `time`, `pair_index`, `loadings`, and
#'   `variance`. `variance` is `temporal_indep_variance` for the indep cell
#'   and `temporal_Psi_variance` for `temporal_latent(unique = TRUE)`.
#' @export
extract_temporal <- function(fit) {
  if (!.temporal_is_fit(fit)) {
    .temporal_abort("{.fn extract_temporal} requires a fit made with a temporal covariance term.")
  }
  temporal <- fit[["temporal"]]
  mode <- temporal[["mode"]]
  structure_name <- temporal[["structure"]]
  if (!is.character(mode) || length(mode) != 1L || !is.null(dim(mode)) ||
      !mode %in% c("indep", "dep", "latent")) {
    .temporal_abort("The fitted temporal mode must be indep, dep, or latent.")
  }
  mode <- unname(mode)
  if (!.temporal_valid_structure(structure_name)) {
    .temporal_abort("The fitted temporal {.arg structure} must be either {.code \"ar1\"} or {.code \"ou\"}.")
  }
  structure_name <- unname(structure_name)
  pair_table <- temporal[["pair_table"]]
  workflow <- temporal[["workflow"]]
  if (!is.data.frame(pair_table) || !nrow(pair_table) ||
      !all(c("series", "time") %in% names(pair_table)) ||
      !is.atomic(pair_table[["series"]]) || !is.null(dim(pair_table[["series"]])) ||
      anyNA(pair_table[["series"]]) || !is.numeric(pair_table[["time"]]) ||
      !is.null(dim(pair_table[["time"]])) || any(!is.finite(pair_table[["time"]])) ||
      anyDuplicated(pair_table[c("series", "time")]) ||
      !is.character(workflow) || !is.null(dim(workflow)) ||
      length(workflow) != 1L || !workflow %in% c("unreplicated", "replicated")) {
    .temporal_abort("The fitted temporal workflow or series--occasion pair index is missing or invalid.")
  }
  workflow <- unname(workflow)
  par_list <- tryCatch(fit[["tmb_obj"]][["env"]][["parList"]],
    error = function(e) NULL)
  opt <- fit[["opt"]]
  opt_par <- if (is.list(opt)) opt[["par"]] else NULL
  if (!is.function(par_list) || !is.numeric(opt_par) ||
      !is.null(dim(opt_par)) || !length(opt_par) || any(!is.finite(opt_par))) {
    .temporal_abort("The fitted temporal parameters or TMB parameter list are unavailable.")
  }
  par <- tryCatch(par_list(opt_par), error = function(e) {
    detail <- conditionMessage(e)
    .temporal_abort(c(
      "The fitted temporal parameter list is unavailable.",
      "x" = "{detail}"
    ))
  })
  if (!is.list(par)) {
    .temporal_abort("The fitted temporal parameter list is unavailable.")
  }
  ## TMB may retain a one-element matrix for a scalar parameter.
  time_value <- par[["theta_temporal_time"]]
  if (!is.numeric(time_value) || length(time_value) != 1L || !is.finite(time_value)) {
    .temporal_abort("The fitted temporal time parameter must be a finite numeric value.")
  }
  time_value <- as.numeric(time_value)
  time_parameters <- if (identical(structure_name, "ar1")) {
    data.frame(parameter = "phi", value = (1 - 1e-6) * tanh(time_value))
  } else {
    rate <- exp(time_value)
    if (!is.finite(rate) || rate <= 0) {
      .temporal_abort("The fitted temporal time parameter must give a finite positive OU rate.")
    }
    data.frame(parameter = "ou_rate", value = rate)
  }
  trait_col <- fit[["trait_col"]]
  data <- fit[["data"]]
  if (!is.character(trait_col) || !is.null(dim(trait_col)) ||
      length(trait_col) != 1L || is.na(trait_col) ||
      !nzchar(trait_col) || !trait_col %in% names(data)) {
    .temporal_abort("The fitted temporal trait column is unavailable.")
  }
  trait_data <- data[[trait_col]]
  if (!is.atomic(trait_data) || !is.null(dim(trait_data)) ||
      !length(trait_data) || anyNA(trait_data)) {
    .temporal_abort("The fitted temporal trait labels are unavailable.")
  }
  traits <- levels(trait_data)
  if (is.null(traits)) traits <- unique(as.character(trait_data))
  if (!length(traits) || anyNA(traits)) {
    .temporal_abort("The fitted temporal trait labels are unavailable.")
  }
  ## dep is represented by a full-rank block, not the user-requested rank d.
  loading <- NULL
  if (mode %in% c("latent", "dep")) {
    report <- fit[["report"]]
    raw_loading <- if (is.list(report)) report[["Lambda_temporal"]] else NULL
    if (!is.numeric(raw_loading) || !length(raw_loading) ||
        (!is.null(dim(raw_loading)) && !is.matrix(raw_loading))) {
      .temporal_abort("The fitted temporal loadings are missing or invalid.")
    }
    loading <- as.matrix(raw_loading)
    expected_cols <- if (identical(mode, "dep")) length(traits) else 1L
    if (nrow(loading) != length(traits) || ncol(loading) != expected_cols ||
        any(!is.finite(loading))) {
      .temporal_abort("Temporal loadings must be finite and have one row per trait and the expected number of columns.")
    }
    rownames(loading) <- traits
  }
  if (identical(mode, "indep") ||
      (identical(mode, "latent") && isTRUE(temporal[["unique"]]))) {
    diagonal <- par[["theta_temporal_diag"]]
    if (!is.numeric(diagonal) || length(diagonal) != length(traits) ||
        any(!is.finite(diagonal))) {
      .temporal_abort("The temporal diagonal parameters must contain one finite value per trait.")
    }
    values <- exp(2 * as.numeric(diagonal))
    if (any(!is.finite(values))) {
      .temporal_abort("The temporal diagonal parameters must give finite variances.")
    }
    component <- if (identical(mode, "indep")) {
      "temporal_indep_variance"
    } else {
      "temporal_Psi_variance"
    }
    variance <- data.frame(
      trait = traits, value = values, component = component,
      stringsAsFactors = FALSE
    )
  } else {
    variance <- data.frame(trait = character(), value = numeric(), component = character())
  }
  list(
    parameters = data.frame(
      mode = mode, structure = structure_name, workflow = workflow,
      n_series = length(unique(pair_table[["series"]])),
      n_pairs = nrow(pair_table), stringsAsFactors = FALSE
    ),
    time = time_parameters,
    pair_index = pair_table,
    loadings = loading,
    variance = variance
  )
}
