# Independent structured rank search, separated from the existing selector.
.lv_map_terms <- function(rhs, transform) {
  if (is.call(rhs) && identical(rhs[[1L]], quote(`+`)) && length(rhs) == 3L) {
    rhs[[2L]] <- .lv_map_terms(rhs[[2L]], transform)
    rhs[[3L]] <- .lv_map_terms(rhs[[3L]], transform)
    return(rhs)
  }
  transform(rhs)
}

.lv_valid_ranks <- function(x, upper = .Machine$integer.max) {
  is.numeric(x) && is.null(dim(x)) && length(x) > 0L &&
    all(is.finite(x)) && all(x >= 0 & x <= upper & x == floor(x))
}

.lv_check_ntraits <- function(ntraits) {
  if (length(ntraits) != 1L || !.lv_valid_ranks(ntraits)) {
    cli::cli_abort(c(
      "ntraits must be a nonnegative integer.",
      ">" = "Supply the number of traits as one whole number within R's integer range."
    ))
  }
}

.lv_check_rank_limit <- function(max_candidates) {
  if (!is.numeric(max_candidates) || !is.null(dim(max_candidates)) ||
      length(max_candidates) != 1L || is.na(max_candidates) ||
      max_candidates < 1 || max_candidates != floor(max_candidates)) {
    cli::cli_abort(c(
      "max_candidates must be a positive integer or Inf.",
      ">" = "Set max_candidates to the largest grid size you can fit, or use Inf for no limit."
    ))
  }
}

.lv_check_rank_selection <- function(criterion, tie_atol, allow_blocked = FALSE) {
  choices <- c("aic", "bic", "bic_sites", if (allow_blocked) "blocked_cv")
  if (!is.character(criterion) || !is.null(dim(criterion)) ||
      length(criterion) != 1L || !criterion %in% choices) {
    cli::cli_abort(c(
      "Invalid rank selection criterion.",
      ">" = "Choose one of {.val {choices}}."
    ))
  }
  if (!is.numeric(tie_atol) || !is.null(dim(tie_atol)) || length(tie_atol) != 1L ||
      !is.finite(tie_atol) || tie_atol < 0) {
    cli::cli_abort(c(
      "tie_atol must be finite and nonnegative.",
      ">" = "Supply one absolute tolerance, such as 0 for exact ties."
    ))
  }
}

.lv_rank_result_fields <- c("status", "message", "loglik", "npar", "nobs",
                            "aic", "bic", "bic_sites", "blocked_cv")

.lv_check_rank_grid <- function(grid) {
  nm <- names(grid)
  if (!is.data.frame(grid) || !nrow(grid) || !ncol(grid) || anyNA(nm) ||
      any(!nzchar(trimws(nm))) || anyDuplicated(nm) || any(nm %in% .lv_rank_result_fields) ||
      !all(vapply(grid, .lv_valid_ranks, logical(1L))) || anyDuplicated(grid)) {
    cli::cli_abort(c(
      "Invalid rank grid.",
      ">" = "Supply a nonempty data frame with distinct source names and distinct rows of nonnegative integer ranks."
    ))
  }
}

.lv_rank_terms <- function(formula, ntraits, fixed_kernel_diagonals = FALSE) {
  .lv_check_ntraits(ntraits)
  if (!inherits(formula, "formula") || length(formula) != 3L) {
    cli::cli_abort(c(
      "Rank selection requires a two-sided formula.",
      ">" = "Include the response on the left and the latent terms on the right."
    ))
  }
  terms <- list()
  env <- environment(formula)
  signatures <- list(latent = latent, phylo_latent = phylo_latent,
                     animal_latent = animal_latent, kernel_latent = kernel_latent)
  if (fixed_kernel_diagonals) signatures$kernel_indep <- kernel_indep
  .lv_map_terms(formula[[3L]], function(term) {
    if (!is.call(term) || !is.symbol(term[[1L]])) return(term)
    head <- as.character(term[[1L]])
    definition <- signatures[[head]]
    if (is.null(definition)) return(term)
    matched <- match.call(definition, term)
    value <- function(name) {
      if (name %in% names(matched)) return(eval(matched[[name]], env))
      formals(definition)[[name]]
    }
    name <- switch(head, latent = "tip", phylo_latent = "phy", animal_latent = "animal",
                   kernel_latent = value("name"), kernel_indep = value("name"))
    unique <- if (head == "kernel_indep") TRUE else value("unique")
    common <- if (head %in% c("latent", "kernel_indep")) value("common") else FALSE
    if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(trimws(name)) ||
        !is.logical(unique) || length(unique) != 1L || is.na(unique) ||
        !is.logical(common) || length(common) != 1L || is.na(common)) {
      cli::cli_abort(c(
        "Latent source names and diagonal settings must be scalar.",
        ">" = "Give each source a nonempty name and use TRUE or FALSE for unique and common."
      ))
    }
    generated_name <- identical(head, "kernel_latent") && !"name" %in% names(matched) &&
      name %in% names(terms)
    if (generated_name) {
      name <- paste0("kernel_", length(terms) + 1L)
      matched$name <- name
    }
    if (name %in% names(terms)) {
      cli::cli_abort(c(
        "Latent source names must be unique.",
        ">" = "Give each kernel a distinct name and include each other source only once."
      ))
    }
    if (any(vapply(terms, function(other) identical(other$original, term), logical(1L)))) {
      cli::cli_abort(c(
        "Rank-bearing terms must be distinguishable in the model formula.",
        ">" = "Remove repeated terms or give the kernels distinct names."
      ))
    }
    terms[[name]] <<- list(
      original = term, matched = matched, generated_name = generated_name,
      unique = unique, common = common,
      ntraits = ntraits, max_coordinates = ntraits * (ntraits + 1) / 2
    )
    term
  })
  terms
}

.lv_rank_groups <- function(terms) {
  unname(vapply(terms, function(term) {
    matched <- term$matched
    group <- switch(as.character(matched[[1L]]),
                    latent = matched$formula, phylo_latent = matched$species,
                    animal_latent = matched$id, kernel_latent = matched$unit,
                    kernel_indep = matched$unit)
    if (is.call(group) && length(group) == 3L && identical(group[[1L]], quote(`|`))) {
      group <- group[[3L]]
    }
    if (is.symbol(group)) as.character(group) else NA_character_
  }, character(1L)))
}

.lv_auto_rank_candidates <- function(terms, formula, ntraits) {
  .lv_check_ntraits(ntraits)
  automatic <- vapply(terms, function(term) {
    identical(eval(term$matched$d, environment(formula)), "auto")
  }, logical(1L))
  lapply(terms[automatic], function(term) {
    lower <- if (term$unique && !"lv" %in% names(term$matched)) 0L else 1L
    upper <- min(5L, ntraits - 1L)
    if (upper < lower) return(integer())
    values <- seq.int(lower, upper)
    coordinates <- as.double(ntraits) * values - values * (values - 1) / 2 +
      if (term$unique) if (term$common) 1L else ntraits else 0L
    values[values <= ntraits & coordinates <= term$max_coordinates]
  })
}

.lv_rank_grid <- function(ranks, terms, ntraits, max_candidates = Inf) {
  .lv_check_ntraits(ntraits)
  .lv_check_rank_limit(max_candidates)
  if (is.list(ranks) && length(ranks) && is.null(names(ranks))) {
    selectable <- vapply(terms, function(term) {
      !identical(term$matched[[1L]], quote(kernel_indep))
    }, logical(1L))
    if (length(ranks) != sum(selectable)) {
      cli::cli_abort(c(
        "Supply one positional rank vector per rank-bearing term in formula order.",
        ">" = "Use a named list to vary only a subset of sources."
      ))
    }
    names(ranks) <- names(terms)[selectable]
  }
  nm <- names(ranks)
  if (!is.list(ranks) || !is.null(dim(ranks)) || !length(ranks) || is.null(nm) ||
      anyNA(nm) || any(!nzchar(trimws(nm))) || anyDuplicated(nm) || !all(nm %in% names(terms))) {
    cli::cli_abort(c(
      "Supply a named list of rank vectors for distinct latent sources.",
      ">" = "Match each name to a source in the formula, for example {.code list(tip = 1:2)}."
    ))
  }
  if (any(nm %in% .lv_rank_result_fields)) {
    cli::cli_abort(c(
      "Latent source names cannot duplicate result columns.",
      ">" = "Rename the source in both the formula and the rank list."
    ))
  }
  ranks <- ranks[intersect(names(terms), nm)]
  for (name in names(ranks)) {
    values <- ranks[[name]]
    term <- terms[[name]]
    if (identical(term$matched[[1L]], quote(kernel_indep))) {
      cli::cli_abort(c(
        "A supplied kernel_indep() term is fixed at rank zero.",
        ">" = "Use kernel_latent(unique = TRUE) to compare ranks for {name}."
      ))
    }
    if (!.lv_valid_ranks(values, ntraits) || anyDuplicated(values)) {
      cli::cli_abort(c(
        "Invalid candidate rank vector for {name}.",
        ">" = "Supply distinct integer ranks from 0 to {ntraits}, with at least one rank and no missing values."
      ))
    }
    if (0 %in% values && !term$unique) {
      cli::cli_abort(c(
        "Rank zero requires trait-specific variances for {name}.",
        ">" = "Set unique = TRUE or remove zero from the candidates."
      ))
    }
    if (0 %in% values && "lv" %in% names(term$matched)) {
      cli::cli_abort(c(
        "Rank zero cannot retain predictor-informed latent scores for {name}.",
        ">" = "Use positive ranks or remove the lv argument."
      ))
    }
    coordinates <- as.double(ntraits) * values - values * (values - 1) / 2
    diagonals <- if (term$unique) if (term$common) 1 else ntraits else 0
    if (any(coordinates + diagonals > term$max_coordinates)) {
      cli::cli_abort(c(
        "A candidate rank has more free coordinates than covariance entries for {name}.",
        ">" = "Reduce the largest rank for {name}."
      ))
    }
    ranks[[name]] <- sort(as.integer(values))
  }
  count <- prod(lengths(ranks))
  if (count > max_candidates || count > .Machine$integer.max) {
    cli::cli_abort(c(
      if (count > max_candidates) {
        "Rank grid has {count} candidates and exceeds max_candidates = {max_candidates}."
      } else {
        "Rank grid has too many candidates for R's integer indexing."
      },
      ">" = "Reduce the number of ranks per source before expanding the grid."
    ))
  }
  grid <- expand.grid(ranks, KEEP.OUT.ATTRS = FALSE)
  grid[do.call(order, unname(as.list(grid))), , drop = FALSE]
}

.lv_rank_formula <- function(formula, terms, configuration, phy_kernel = NULL, censored_cv = FALSE) {
  nm <- names(configuration)
  if (!length(configuration) || is.null(nm) || anyNA(nm) || anyDuplicated(nm) ||
      !all(nm %in% names(terms)) || !all(vapply(nm, function(name) {
        rank <- configuration[[name]]
        length(rank) == 1L && .lv_valid_ranks(rank, terms[[name]]$ntraits)
      }, logical(1L)))) {
    cli::cli_abort(c(
      "Invalid rank configuration.",
      ">" = "Use one row of the rank grid with one integer rank per selected source."
    ))
  }
  if (!is.null(phy_kernel)) terms$phy$matched[["vcv"]] <- phy_kernel
  formula[[3L]] <- .lv_map_terms(formula[[3L]], function(term) {
    for (name in names(configuration)) {
      source <- terms[[name]]
      if (!identical(term, source$original)) next
      rank <- configuration[[name]]
      candidate <- as.list(source$matched)
      if (rank > 0L) {
        candidate[["d"]] <- rank
        return(as.call(candidate))
      }
      kind <- as.character(candidate[[1L]])
      if (censored_cv && kind == "phylo_latent") {
        # Use the native diagonal phylogenetic representation. The long
        # phylo_indep sugar also checks for column slopes before lowering.
        return(call("phylo_rr", candidate[["species"]][[3L]],
                    .phylo_unique = TRUE, .indep = TRUE, vcv = candidate[["vcv"]]))
      }
      candidate[[1L]] <- as.name(switch(kind, latent = "indep", phylo_latent = "phylo_indep",
                                      kernel_latent = "kernel_indep", animal_latent = "animal_indep"))
      candidate[["d"]] <- NULL
      candidate[["unique"]] <- NULL
      if (kind == "phylo_latent") {
        names(candidate)[names(candidate) == "species"] <- "formula"
      }
      if (kind == "animal_latent") names(candidate)[names(candidate) == "id"] <- "formula"
      return(as.call(candidate))
    }
    for (source in terms) {
      if (source$generated_name && identical(source$original, term)) return(source$matched)
    }
    if (!is.null(phy_kernel) && identical(term, terms$phy$original)) {
      return(terms$phy$matched)
    }
    term
  })
  formula
}

# The table keeps this message; the class tells the warning about the default
# quadrature refit in gllvmTMB().
.lv_stop_not_laplace <- function(fit) {
  stop(errorCondition(
    "Fit did not return a comparable unpenalized Laplace likelihood.",
    class = if (isTRUE(fit$laplace_auto_refit$triggered)) "gllvmTMB_select_lv_refitted"
  ))
}

# Warn once when candidates were left out of an information-criterion search.
# A grid can have 100 candidates, so reasons are grouped and long lists are cut.
.lv_warn_incomplete_grid <- function(grid, table, refitted, winner) {
  left_out <- which(table$status != "ok")
  if (!length(left_out)) return(invisible(NULL))
  shorten <- function(x, width) ifelse(nchar(x) > width, paste0(substr(x, 1L, width - 3L), "..."), x)
  escape <- function(x) gsub("}", "}}", gsub("{", "{{", x, fixed = TRUE), fixed = TRUE)
  label <- do.call(paste, c(unname(Map(paste, names(grid), "=", grid)), sep = ", "))
  detail <- gsub("\\s+", " ", cli::ansi_strip(table$message))
  prefix <- c(error = "could not be fitted or checked", nonconverged = "the optimizer did not converge",
              diagnostic_failure = "failed a model check",
              incomparable = "used a different number of responses, or has no finite likelihood")[table$status]
  prefix[refitted] <- paste("automatically refitted by quadrature with a loading ridge, because the Laplace",
                            "approximation was inaccurate. Such a fit cannot be compared with Laplace fits")
  detail[refitted | table$status == "incomparable"] <- NA
  # This message is long, and would be cut before the name of the trait.
  screened <- startsWith(detail, "Binomial prevalence, loading and saturation screen did not pass.") %in% TRUE
  prefix[screened] <- paste("the check for extreme prevalence, loadings or fitted probabilities did not pass.",
                            "The message column of the table names the trait")
  detail[screened] <- NA
  # Messages that differ only in their numbers give one reason.
  key <- paste(refitted, screened, table$status, gsub("[0-9.]+", "#", detail))
  left_out <- left_out[order(!refitted[left_out])]
  groups <- split(left_out, factor(key[left_out], unique(key[left_out])))
  reasons <- vapply(utils::head(groups, 3L), function(rows) {
    shown <- utils::head(rows, 4L)
    paste0(
      escape(shorten(paste(label[shown], collapse = "; "), 120L)),
      if (length(rows) > 4L) paste(" and", length(rows) - 4L, "more"), ": ", prefix[rows[1L]],
      if (is.na(detail[rows[1L]])) "." else {
        paste0(if (length(unique(detail[rows])) > 1L) ", for example", ": ",
               escape(shorten(detail[rows[1L]], 160L)))
      }
    )
  }, character(1L))
  n_other <- length(unlist(groups[-(1:3)]))
  if (n_other) reasons <- c(reasons, paste(n_other, if (n_other == 1L) "more candidate was" else "more candidates were", "left out for other reasons."))
  reasons <- stats::setNames(reasons, rep("x", length(reasons)))
  own_rank <- "choose a rank from what you know about the system, fit it with {.fn gllvmTMB} and run {.fn check_gllvmTMB} on the fit."
  advice <- c(
    ">" = if (all(refitted[left_out])) {
      paste(if (is.null(winner)) "You can" else "Or", own_rank)
    } else {
      paste("Where a reason can be fixed, fix it and search again. Otherwise,", own_rank)
    },
    if (any(refitted)) c("i" = "{.code laplace_auto_refit = FALSE} is not a fix: it keeps the inaccurate Laplace fit, which with binary responses can then fail the loading check."),
    "i" = if (is.null(winner)) {
      "Every candidate is listed in the {.field table} of the {.fn select_lv} result (from {.fn gllvmTMB}: in the {.field rank_selection} field of the error)."
    } else {
      "Every candidate is listed in the {.field table} of the result (from {.fn gllvmTMB}: {.code fit$select_lv$table})."
    }
  )
  if (is.null(winner)) {
    cli::cli_warn(c(
      if (nrow(table) == 1L) {
        "No rank was chosen: the only candidate did not pass the checks needed to choose it."
      } else {
        "No rank was chosen: none of the {nrow(table)} candidates could be compared."
      },
      reasons, advice
    ), class = "gllvmTMB_select_lv_none_compared")
  } else {
    n_left <- nrow(table) - length(left_out)
    cli::cli_warn(c(
      "The rank choice is provisional: {length(left_out)} of {nrow(table)} candidates could not be compared.",
      "!" = if (n_left == 1L) {
        "The choice, {label[winner]}, is the only candidate left, so it was not compared with any other."
      } else {
        "The choice, {label[winner]}, is among the other {n_left} candidates only."
      },
      reasons,
      ">" = "Run {.fn check_gllvmTMB} on the returned fit before you use it, and do not report its rank as the best of all the candidates.",
      advice
    ), class = "gllvmTMB_select_lv_provisional")
  }
}

# Break equal totals in source declaration order, even for unsorted grids.
.lv_rank_winner <- function(grid, ties) {
  tied <- grid[ties, , drop = FALSE]
  indices <- do.call(order, c(list(rowSums(tied)), unname(as.list(tied))))
  ties[indices[1L]]
}

.lv_select_rank_grid <- function(grid, fit_candidate, cells, sites, criterion, tie_atol) {
  .lv_check_rank_selection(criterion, tie_atol)
  .lv_check_rank_grid(grid)
  if (criterion == "bic_sites" &&
      (length(sites) != 1L || !.lv_valid_ranks(sites, Inf) || sites < 1)) {
    cli::cli_abort(c(
      "bic_sites requires a positive site count.",
      ">" = "Supply the number of observed sites or choose bic or aic."
    ))
  }
  attempts <- lapply(seq_len(nrow(grid)), function(i) {
    candidate <- as.list(grid[i, , drop = FALSE])
    tryCatch({
      result <- fit_candidate(candidate)
      ll <- result$loglik
      npar <- result$npar
      nobs <- result$nobs
      comparable <- isTRUE(nobs == cells && is.finite(ll) && is.finite(npar) && npar >= 0)
      diagnostic <- result$diagnostic
      status <- if (!comparable) {
        "incomparable"
      } else if (!isTRUE(result$converged)) {
        "nonconverged"
      } else if (!is.null(diagnostic)) {
        "diagnostic_failure"
      } else {
        "ok"
      }
      scores <- if (comparable) c(-2 * ll + 2 * npar, -2 * ll + log(cells) * npar,
                                 -2 * ll + log(sites) * npar) else rep(NA_real_, 3L)
      message <- if (!comparable) "Incompatible likelihood or counts." else diagnostic %||% NA_character_
      list(status = status, message = message,
           loglik = ll, npar = npar, nobs = nobs, aic = scores[1L], bic = scores[2L],
           bic_sites = scores[3L], fit = result$fit)
    }, error = function(err) {
      list(status = "error", message = conditionMessage(err), loglik = NA_real_,
           npar = NA_integer_, nobs = NA_integer_, aic = NA_real_, bic = NA_real_,
           bic_sites = NA_real_, fit = NULL,
           refitted = inherits(err, "gllvmTMB_select_lv_refitted"))
    })
  })
  audit <- do.call(rbind, lapply(attempts, function(row) {
    as.data.frame(row[!names(row) %in% c("fit", "refitted")])
  }))
  table <- cbind(grid, audit)
  rownames(table) <- NULL
  eligible <- which(table$status == "ok")
  complete <- length(eligible) == nrow(table)
  ties <- integer()
  winner <- NULL
  if (length(eligible)) {
    scores <- table[[criterion]]
    ties <- eligible[scores[eligible] - min(scores[eligible]) <= tie_atol]
    winner <- .lv_rank_winner(grid, ties)
  }
  refitted <- vapply(attempts, function(row) isTRUE(row$refitted), logical(1L))
  .lv_warn_incomplete_grid(grid, table, refitted, winner)
  list(table = table, criterion = criterion, winner = winner, ties = ties, complete = complete,
       provisional = !complete && !is.null(winner),
       selected_fit = if (is.null(winner)) NULL else attempts[[winner]]$fit,
       selected_ranks = if (is.null(winner)) NULL else as.list(grid[winner, , drop = FALSE]))
}

.lv_rank_cells <- function(rewrite, observed, values) {
  list(traits = rewrite$trait_cols, rows = rewrite$source_row, observed = unname(observed),
       trait = as.character(rewrite$data_long$trait),
       source_rows = rewrite$source_row[observed], values = as.numeric(values[observed]))
}

.lv_bernoulli_rank_data <- function(formula, data, responses, column_data, missing,
                                    blocked, check_outcomes, allow_missing) {
  if (anyDuplicated(responses) || !all(responses %in% names(data)) ||
      any(nzchar(names(responses)) & names(responses) != responses)) {
    stop("Bernoulli rank selection requires distinct response columns without renaming in traits().",
         call. = FALSE)
  }
  valid <- vapply(data[responses], function(y) {
    (is.numeric(y) || is.logical(y)) && is.null(dim(y)) && all(y[!is.na(y)] %in% c(0, 1))
  }, logical(1L))
  if (!all(valid)) stop("Bernoulli responses must be numeric or logical values of zero or one.", call. = FALSE)
  if (blocked && !allow_missing && anyNA(data[responses])) {
    stop("Bernoulli blocked CV requires complete responses.", call. = FALSE)
  }

  rewrite <- rewrite_traits_lhs(formula, data, column_data = column_data,
                                missing = missing %||% miss_control())
  y <- as.numeric(rewrite$data_long$.y_wide_)
  observed <- !is.na(y)
  if (check_outcomes) {
    outcomes <- table(rewrite$data_long$trait[observed], factor(y[observed], levels = c(0, 1)))
    if (any(outcomes == 0L)) {
      stop("Every Bernoulli trait must have both observed outcomes (0 and 1).", call. = FALSE)
    }
  }
  cells <- .lv_rank_cells(rewrite, observed, y)
  cells$trials <- rep.int(1, sum(observed))
  cells$family_id <- 1L
  cells
}

.lv_binomial_rank_data <- function(formula, data, column_data, missing, family = "binomial",
                                   blocked = FALSE, training_fold = FALSE, allow_missing = FALSE) {
  pairs <- as.list(formula[[2L]])[-1L]
  if (identical(family, "binomial") && length(pairs) &&
      all(vapply(pairs, is.symbol, logical(1L)))) {
    responses <- vapply(pairs, as.character, character(1L))
    return(.lv_bernoulli_rank_data(formula, data, responses, column_data, missing,
                                   blocked, check_outcomes = !blocked || training_fold, allow_missing = allow_missing))
  }
  beta_binomial <- identical(family, "beta-binomial")
  zib <- identical(family, "zero-inflated binomial")
  paired <- function(expr) is.call(expr) && identical(.traits_call_name(expr), "cbind")
  if (!length(pairs) || !all(vapply(pairs, paired, logical(1L)))) {
    if (blocked && !beta_binomial && !zib) {
      stop(paste("Binomial blocked CV requires either plain zero/one columns or",
                 "cbind(successes, failures) for every trait."), call. = FALSE)
    }
    stop("Multi-trial ", family, " rank selection requires cbind(successes, failures) for every trait.",
         call. = FALSE)
  }
  rewrite <- rewrite_traits_lhs(formula, data, column_data = column_data,
                                missing = missing %||% miss_control())
  long <- rewrite$data_long
  counts <- as.matrix(long[c(".succ_wide_", ".fail_wide_")])
  observed <- unname(stats::complete.cases(counts))
  if (!allow_missing && (blocked || zib) &&
      (!all(observed) || sum(observed) != nrow(data) * length(rewrite$trait_cols))) {
    if (zib) {
      stop("Zero-inflated binomial rank selection requires complete successes and failures with positive trial counts.",
           call. = FALSE)
    }
    label <- if (beta_binomial) "Beta-binomial" else "Binomial"
    stop(label, " blocked CV requires complete successes and failures with positive trial counts.",
         call. = FALSE)
  }
  counts <- counts[observed, , drop = FALSE]
  trials <- rowSums(counts)
  min_trials <- if (zib) 1L else 2L
  if (any(!is.finite(counts)) || any(counts < 0 | counts != floor(counts)) ||
      any(trials < min_trials) ||
      any(counts[, 1L] > 2^53 - counts[, 2L])) {
    lower <- if (zib) "one trial" else "two trials"
    stop("Supply finite integer successes and failures with at least ", lower,
         " and at most 2^53 trials per observed cell.",
         call. = FALSE)
  }
  if (zib) {
    observed_traits <- as.character(long$trait[observed])
    if (!all(rewrite$trait_cols %in% observed_traits[trials >= 2L])) {
      stop("Zero-inflated binomial requires at least one cell with two or more trials per trait.",
           call. = FALSE)
    }
    if (!all(rewrite$trait_cols %in% observed_traits[counts[, 1L] == 0L]) ||
        !all(rewrite$trait_cols %in% observed_traits[counts[, 1L] > 0L])) {
      stop("Zero-inflated binomial requires zeros and positive counts for every trait.", call. = FALSE)
    }
  }
  check_outcomes <- !zib && (!beta_binomial || !blocked || training_fold)
  if (check_outcomes &&
      (any(table(long$trait[observed & long$.succ_wide_ > 0]) == 0) ||
       any(table(long$trait[observed & long$.fail_wide_ > 0]) == 0))) {
    stop("Every ", family, " trait must have both successes and failures.", call. = FALSE)
  }
  cells <- .lv_rank_cells(rewrite, observed, long$.succ_wide_)
  cells$trials <- unname(trials)
  if (zib || blocked) cells$family_id <- if (zib) 19L else if (beta_binomial) 8L else 1L
  cells
}

.lv_censored_poisson_rank_data <- function(formula, data, unit, dots, blocked = FALSE) {
  lhs <- formula[[2L]]
  if (!is.call(lhs) || !identical(.traits_call_name(lhs), "cbind") || length(lhs) != 3L ||
      !is.symbol(lhs[[2L]]) || !is.symbol(lhs[[3L]])) {
    stop("Censored Poisson rank selection requires long-format cbind(y, censored) with two response column names.",
         call. = FALSE)
  }
  value_col <- as.character(lhs[[2L]])
  flag_col <- as.character(lhs[[3L]])
  trait_col <- if ("trait" %in% names(dots)) dots$trait else "trait"
  if (!is.character(trait_col) || length(trait_col) != 1L || is.na(trait_col) ||
      anyDuplicated(c(value_col, flag_col, trait_col, unit)) ||
      !all(c(value_col, flag_col, trait_col) %in% names(data)) || anyNA(data[[trait_col]])) {
    stop("Censored Poisson rank selection requires distinct count, censoring, unit, and trait columns and nonmissing trait labels.",
         call. = FALSE)
  }
  missing <- if ("missing" %in% names(dots)) dots$missing else miss_control()
  if (!is.list(missing) || !isTRUE(missing$response %in% c("drop", "include")) ||
      !identical(missing$predictor, "fail") || !identical(missing$engine, "laplace") ||
      !is.null(dots$impute)) {
    stop("Censored Poisson rank selection supports missing response policies 'drop' or 'include' with the Laplace engine and no predictor imputation.",
         call. = FALSE)
  }
  y <- unname(data[[value_col]])
  flag <- unname(data[[flag_col]])
  if ((!is.numeric(flag) && !is.logical(flag)) || !is.null(dim(flag)) ||
      any(!flag[!is.na(flag)] %in% c(0, 1))) {
    stop("Censored Poisson indicators must be 0 for exact counts or 1 for right-censored counts.",
         call. = FALSE)
  }
  if (!is.numeric(y) || !is.null(dim(y))) {
    stop("Censored Poisson responses require a numeric count and limit column.", call. = FALSE)
  }
  observed <- !is.na(y) & !is.na(flag)
  counts <- y[observed]
  if (any(!is.finite(counts) | counts < 0 | counts != floor(counts) | counts > 2^53)) {
    stop("Censored Poisson counts and limits must be finite nonnegative integers at most 2^53.",
         call. = FALSE)
  }
  if (any(counts[flag[observed] == 1L] == 0L)) {
    stop("Censored Poisson right-censoring limits must be positive integers.", call. = FALSE)
  }
  trait <- as.character(data[[trait_col]])
  traits <- unique(trait)
  if (!all(traits %in% trait[observed])) {
    stop("Censored Poisson rank selection requires observed responses for every trait.", call. = FALSE)
  }
  if (!blocked && !all(traits %in% trait[observed & flag == 0L])) {
    stop("Censored Poisson rank selection requires an exact count for every trait. All-censored traits have no finite rate maximum.",
         call. = FALSE)
  }
  if (!blocked && !all(traits %in% trait[observed & y > 0])) {
    stop("Censored Poisson rank selection requires a positive count or censoring limit for every trait.",
         call. = FALSE)
  }
  rows <- if (identical(missing$response, "drop")) which(observed) else seq_len(nrow(data))
  censored <- observed[rows] & flag[rows] == 1L
  list(traits = traits, rows = rows, observed = observed[rows], trait = trait[rows],
       groups = as.character(data[[unit]][rows]), values = as.numeric(counts),
       censor_flags = as.integer(censored), censor_limits = ifelse(censored, as.numeric(y[rows]), 0),
       family_id = 21L)
}

.lv_check_rank_cells <- function(fit, expected) {
  tmb <- fit$tmb_data
  observed <- as.logical(tmb$is_y_observed)
  trait <- levels(fit$data[[fit$trait_col]])[tmb$trait_id + 1L]
  long <- !is.null(expected$censor_limits)
  if (long) {
    units <- levels(fit$data[[fit$unit_col]])[tmb$site_id + 1L]
    same_rows <- identical(fit$missing_data$original_row, expected$rows) &&
      identical(units, expected$groups)
  } else {
    same_rows <- identical(fit$traits_meta$trait_cols, expected$traits) &&
      identical(fit$traits_meta$source_row, expected$rows)
  }
  if (!same_rows || !identical(observed, expected$observed) ||
      !identical(trait, expected$trait) ||
      !identical(as.numeric(tmb$y[observed]), expected$values)) {
    stop("Fit did not use the expected observations.", call. = FALSE)
  }
  if (!is.null(expected$trials) &&
      !identical(as.numeric(tmb$n_trials[observed]), expected$trials)) {
    stop("Fit did not use the expected binomial trial counts.", call. = FALSE)
  }
  if (long &&
      (!identical(as.numeric(tmb$cens_limit), expected$censor_limits) ||
       !identical(as.integer(tmb$cens_limit > 0), expected$censor_flags))) {
    stop("Fit did not use the expected right-censoring indicators and limits.", call. = FALSE)
  }
  family_id <- expected[["family_id"]]
  link_id <- expected[["link_id"]] %||% 0L
  if (!is.null(family_id) &&
      (!identical(as.integer(tmb$family_id_vec), rep.int(family_id, length(observed))) ||
       !identical(as.integer(tmb$link_id_vec), rep.int(link_id, length(observed))))) {
    stop("Fit did not use the expected response family and link.", call. = FALSE)
  }
}

.lv_mixed_rank_families <- function(family, responses) {
  mapping <- attr(family, "family_var", exact = TRUE)
  if ((!is.null(mapping) && !identical(mapping, "trait")) ||
      anyDuplicated(names(family)) || !setequal(names(family), responses)) {
    stop(paste("Mixed rank selection requires a family list named by every response trait.",
               "If supplied, family_var must be 'trait'."), call. = FALSE)
  }
  ids <- vapply(family[responses], function(spec) {
    if (!inherits(spec, "family") || isTRUE(spec$delta)) return(NA_integer_)
    if (identical(spec$family, "gaussian") && identical(spec$link, "identity")) return(0L)
    if (identical(spec$family, "binomial") && identical(spec$link, "logit")) return(1L)
    if (identical(spec$family, "poisson") && identical(spec$link, "log")) return(2L)
    if (identical(spec$family, "Gamma") && identical(spec$link, "log")) return(4L)
    if (identical(spec$family, "nbinom2") && identical(spec$link, "log")) return(5L)
    NA_integer_
  }, integer(1L))
  if (anyNA(ids)) {
    stop(paste("Mixed rank selection supports Gaussian identity, Poisson log,",
               "Exponential log and Bernoulli logit. Gamma log can be mixed with",
               "Gaussian identity, Poisson log, or both. NB2 log can be paired with Gaussian identity, Poisson log, or both."),
         call. = FALSE)
  }
  gamma <- ids == 4L & !vapply(family[responses], inherits, logical(1L), what = "gllvmTMB_exponential")
  gaussian_gamma_nb2 <- any(ids == 0L) && any(gamma) && any(ids == 5L) &&
    all(gamma | ids %in% c(0L, 1L, 5L))
  if (!gaussian_gamma_nb2 && any(gamma) && !all(gamma | ids %in% c(0L, 2L))) {
    stop("Mixed Gamma rank selection requires Gamma log paired with Gaussian identity, Poisson log, or both.",
         call. = FALSE)
  }
  if (!gaussian_gamma_nb2 && any(ids == 5L) && !all(ids %in% c(0L, 2L, 5L))) {
    stop("Mixed NB2 rank selection requires NB2 log paired with Gaussian identity, Poisson log, or both.", call. = FALSE)
  }
  if (all(ids == 0L)) {
    stop("Supply a single Gaussian family for homogeneous response traits.", call. = FALSE)
  }
  if (length(unique(ids)) == 1L) {
    stop("Supply a single family for homogeneous response traits.", call. = FALSE)
  }
  ids
}

.lv_mixed_rank_label <- function(gaussian, exponential, bernoulli, poisson,
                                 gamma = FALSE, nb2 = FALSE) {
  families <- c("Gaussian", "Poisson", "Exponential", "Bernoulli", "Gamma", "NB2")[
    c(any(gaussian), any(poisson), any(exponential), any(bernoulli), any(gamma), any(nb2))]
  last <- length(families)
  if (last <= 2L) return(paste("mixed", paste(families, collapse = "-")))
  paste("mixed", paste(families[-last], collapse = ", "), "and", families[[last]])
}

.lv_mixed_binary_support <- function(data, traits) {
  missing_outcome <- vapply(data[traits], function(y) !all(c(0, 1) %in% y), logical(1L))
  if (any(missing_outcome)) {
    stop("Every Bernoulli trait must have both outcomes in the fitted data. Check ",
         paste(names(missing_outcome)[missing_outcome], collapse = ", "), ".", call. = FALSE)
  }
}

.lv_exponential_shape_diagnostic <- function(fit, traits) {
  shapes <- .gllvmTMB_gamma_shapes(fit)
  if (!all(traits %in% names(shapes)) || !isTRUE(all(shapes[traits] == 1)) ||
      "log_phi_gamma" %in% names(fit$opt$par)) {
    return("Exponential fit did not fix every Exponential trait's shape at one.")
  }
  NULL
}

.lv_mixed_gaussian_replicated <- function(expected) {
  gaussian <- expected$observed & expected$family_ids == 0L
  # Within-unit contrasts remove both group fields but retain observation error.
  cells <- data.frame(unit = expected$groups[gaussian], trait = expected$trait[gaussian])
  anyDuplicated(cells) > 0L
}

.lv_mixed_rank_kernel <- function(formula, terms, data, unit, dots) {
  reject <- function() {
    stop(paste("Mixed rank selection requires trait intercepts, a fixed phylogenetic kernel,",
               "and phylo_latent(vcv = ...) plus latent() at the same unit grouping.",
               "Set cluster to that grouping column."), call. = FALSE)
  }
  if (!identical(dots$cluster, unit) ||
      !all(names(dots) %in% c("cluster", "control", "missing", "silent"))) reject()
  kernel <- .lv_aligned_phy_tip_kernel(formula, terms, unit, unique(as.character(data[[unit]])), reject)
  if (!is.numeric(kernel) || any(!is.finite(kernel)) ||
      !isSymmetric(unname(kernel), tol = 1e-12)) reject()
  kernel
}

.lv_check_mixed_rank_fit <- function(fit, expected) {
  tmb <- fit$tmb_data
  gamma <- expected$trait %in% expected$gamma_traits
  exponential <- expected$family_ids == 4L & !gamma
  bernoulli <- expected$family_ids == 1L
  if (!identical(as.integer(tmb$family_id_vec), expected$family_ids) ||
      !identical(as.integer(tmb$link_id_vec), rep.int(0L, length(expected$family_ids)))) {
    label <- .lv_mixed_rank_label(expected$family_ids == 0L, exponential, bernoulli,
                                 expected$family_ids == 2L, gamma, expected$family_ids == 5L)
    stop("Fit did not use the expected ", label, " responses and links.", call. = FALSE)
  }
  units <- levels(fit$data[[fit$unit_col]])[tmb$site_id + 1L]
  clusters <- levels(fit$data[[fit$cluster_col]])[tmb$species_id + 1L]
  if (!identical(units, expected$groups) || !identical(clusters, expected$groups)) {
    stop("Fit did not use the expected unit grouping for both covariance sources.", call. = FALSE)
  }
  if (!any(expected$family_ids == 0L) && "log_sigma_eps" %in% names(fit$opt$par)) {
    stop("A mixed model without Gaussian traits cannot estimate a Gaussian residual SD.", call. = FALSE)
  }
  if (any(exponential)) {
    diagnostic <- .lv_exponential_shape_diagnostic(fit, unique(expected$trait[exponential]))
    if (!is.null(diagnostic)) stop(diagnostic, call. = FALSE)
  }
  measured_binary <- bernoulli & expected$observed
  if (any(measured_binary) &&
      (length(tmb$n_trials) != length(bernoulli) || !isTRUE(all(tmb$n_trials[measured_binary] == 1L)))) {
    stop("Mixed Bernoulli fits require exactly one trial per measured binary response.", call. = FALSE)
  }
}

.lv_poisson_rate_rank_diagnostic <- function(log_rates, observed, parameter_names, label) {
  if ("log_sigma_eps" %in% parameter_names || any(grepl("^log_phi_", parameter_names))) {
    return(paste(label, "rank selection requires the model without a fitted dispersion."))
  }
  .lv_truncated_rank_rate_diagnostic(log_rates, observed, label)
}

.lv_truncated_rank_rate_diagnostic <- function(log_rates, observed, label) {
  if (length(log_rates) != length(observed)) {
    return(paste(label, "fit did not report a rate for each fitted cell."))
  }
  rates <- exp(log_rates[observed])
  if (any(!is.finite(rates) | rates <= 0)) {
    return(paste(label, "fit reached a zero or nonfinite rate for an observed cell."))
  }
  NULL
}

.lv_nb2_rank_diagnostic <- function(sizes, traits) {
  if (length(sizes) != length(traits) || any(!is.finite(sizes) | sizes <= 0)) {
    return("NB2 fit did not return a finite positive size for every trait.")
  }
  cutoff <- formals(check_gllvmTMB)$phi_nbinom2_ceiling_thresh
  flagged <- sizes >= cutoff
  if (any(flagged)) {
    return(paste0("NB2 size reached the Poisson-limit diagnostic (size >= ", cutoff,
                  ") for ", paste(traits[flagged], collapse = ", "), "."))
  }
  NULL
}

.lv_estimated_dispersion_diagnostic <- function(values, fitted_log, traits, family, parameter) {
  if (length(fitted_log) != length(traits) || any(!is.finite(fitted_log))) {
    return(paste0(family, " rank selection requires one estimated ", parameter, " per trait."))
  }
  if (length(values) != length(traits) || any(!is.finite(values) | values <= 0) ||
      !isTRUE(all.equal(as.numeric(values), exp(as.numeric(fitted_log))))) {
    return(paste0(family, " fit did not report a finite positive ", parameter,
                  " matching the fitted value for every trait."))
  }
  NULL
}

.lv_nb2_blocked_size_diagnostic <- function(sizes, fitted_log, traits) {
  diagnostic <- .lv_estimated_dispersion_diagnostic(sizes, fitted_log, traits, "NB2 blocked CV", "size")
  if (!is.null(diagnostic)) return(diagnostic)
  diagnostic <- .lv_nb2_rank_diagnostic(sizes, traits)
  if (!is.null(diagnostic)) return(diagnostic)
  near_zero <- traits[sizes <= 1e-6]
  if (length(near_zero)) {
    return(paste0("NB2 blocked CV size reached the heavy-tail boundary (size <= 1e-6) for ",
                  paste(near_zero, collapse = ", "), "."))
  }
  NULL
}

.lv_mixed_nb2_sizes <- function(fit) {
  traits <- levels(fit$data[[fit$trait_col]])
  nb2 <- vapply(fit$family_input[traits], function(f) identical(f$family, "nbinom2"), logical(1L))
  stats::setNames(fit$report$phi_nbinom2[which(nb2)], traits[nb2])
}

.lv_nb1_rank_diagnostic <- function(dispersions, fitted_log, traits) {
  diagnostic <- .lv_estimated_dispersion_diagnostic(dispersions, fitted_log, traits, "NB1", "dispersion")
  if (!is.null(diagnostic)) return(diagnostic)
  floor <- 1e-6
  ceiling <- formals(check_gllvmTMB)$phi_nbinom1_ceiling_thresh
  poisson_limit <- traits[dispersions <= floor]
  heavy_tail <- traits[dispersions >= ceiling]
  messages <- c(
    if (length(poisson_limit)) {
      paste0("NB1 dispersion reached the Poisson-limit diagnostic (dispersion <= ", floor,
             ") for ", paste(poisson_limit, collapse = ", "), ".")
    },
    if (length(heavy_tail)) {
      paste0("NB1 dispersion reached the heavy-tail diagnostic (dispersion >= ", ceiling,
             ") for ", paste(heavy_tail, collapse = ", "), ".")
    }
  )
  if (length(messages)) paste(messages, collapse = " ") else NULL
}

.lv_student_rank_diagnostic <- function(report, fitted, traits, fixed_df) {
  log_scale <- fitted[names(fitted) == "log_sigma_student"]
  diagnostic <- .lv_estimated_dispersion_diagnostic(report$sigma_student, log_scale, traits,
                                                    "Student-t", "scale")
  if (!is.null(diagnostic)) return(diagnostic)
  df <- report$df_student
  if (is.null(fixed_df)) {
    fitted_log_df <- fitted[names(fitted) == "log_df_student"]
    if (length(fitted_log_df) != length(traits) || any(!is.finite(fitted_log_df)) ||
        length(df) != length(traits) || any(!is.finite(df) | df <= 1) ||
        !isTRUE(all.equal(as.numeric(df), 1 + exp(as.numeric(fitted_log_df))))) {
      return("Student-t rank selection requires one estimated degree of freedom greater than 1 per trait.")
    }
    ceiling <- formals(check_gllvmTMB)$df_student_ceiling_thresh
    limiting <- traits[df >= ceiling]
    if (length(limiting)) {
      return(paste0("Student-t degrees of freedom reached the Gaussian-limit diagnostic (df >= ",
                    ceiling, ") for ", paste(limiting, collapse = ", "), "."))
    }
    return(NULL)
  }
  if ("log_df_student" %in% names(fitted) || length(df) != length(traits) ||
      any(!is.finite(df) | df <= 1) ||
      !isTRUE(all.equal(as.numeric(df), rep(as.numeric(fixed_df), length(traits))))) {
    return("Student-t fit did not retain the supplied fixed degrees of freedom for every trait.")
  }
  NULL
}

.lv_ordinal_rank_codes <- function(y, trait) {
  declared <- if (is.ordered(y)) nlevels(y)
  if (!is.null(declared)) y <- as.integer(y)
  if (!is.numeric(y) || !is.null(dim(y)) || any(!is.finite(y[!is.na(y)]))) {
    stop("Structured ordinal rank selection requires finite measured numeric codes or an ordered factor for ", trait,
         ".", call. = FALSE)
  }
  observed <- sort(unique(y[!is.na(y)]))
  if (length(observed) < 2L || !all(observed == seq_along(observed)) ||
      (!is.null(declared) && length(observed) != declared)) {
    stop("Ordinal trait ", trait,
         " must have at least two consecutive categories coded from one, with every category observed.",
         call. = FALSE)
  }
  y
}

.lv_ordinal_training_categories <- function(data, declared) {
  categories <- lapply(data, function(y) sort(unique(y[!is.na(y)])))
  counts <- lengths(categories)
  for (trait in names(categories)) {
    count <- counts[[trait]]
    if (count < 2L || !all(categories[[trait]] == seq_len(count)) ||
        (declared[[trait]] > 0L && count != declared[[trait]])) {
      stop("Ordinal training fold does not contain every required category for ", trait, ".",
           call. = FALSE)
    }
  }
  counts
}

.lv_ordinal_rank_diagnostic <- function(fit, expected) {
  tmb <- fit$tmb_data
  traits <- levels(fit$data[[fit$trait_col]])
  categories <- unname(expected$categories[traits])
  free <- categories - 2L
  offsets <- cumsum(c(0L, utils::head(free, -1L)))
  if (!identical(as.integer(tmb$n_ordinal_cuts_per_trait), free) ||
      !identical(as.integer(tmb$ordinal_offset_per_trait), offsets)) {
    return("Ordinal fit changed the category counts or per-trait cutpoint parameter map.")
  }
  log_spacings <- fit$opt$par[names(fit$opt$par) == "ordinal_log_increments"]
  spacings <- exp(as.numeric(log_spacings))
  cutpoints <- as.numeric(fit$report$ordinal_cutpoints)
  if (length(spacings) != sum(free) || any(!is.finite(spacings) | spacings <= 0)) {
    return("Ordinal fit did not return all finite positive cutpoint spacings.")
  }
  rebuilt <- lapply(seq_along(free), function(i) cumsum(spacings[offsets[i] + seq_len(free[i])]))
  if (any(vapply(rebuilt, function(cuts) any(!is.finite(cuts)) || any(diff(c(0, cuts)) <= 0), logical(1L))) ||
      !isTRUE(all.equal(cutpoints, as.numeric(unlist(rebuilt)), tolerance = 1e-12))) {
    return("Ordinal fit did not return strictly ordered cutpoints above the anchored first cutpoint.")
  }
  if (any(tmb$diag_B_skip != 0L) || any(tmb$diag_W_skip != 0L)) {
    return("Ordinal fit could not estimate a requested trait diagonal. Use repeated measurements within units.")
  }
  NULL
}

.lv_truncnb2_size_diagnostic <- function(sizes, fitted_log, traits) {
  diagnostic <- .lv_estimated_dispersion_diagnostic(sizes, fitted_log, traits, "Zero-truncated NB2", "size")
  if (!is.null(diagnostic)) return(diagnostic)
  floor <- 1e-6
  ceiling <- formals(check_gllvmTMB)$phi_truncnb2_ceiling_thresh
  heavy_tail <- traits[sizes <= floor]
  poisson_limit <- traits[sizes >= ceiling]
  messages <- c(
    if (length(heavy_tail)) {
      paste0("Zero-truncated NB2 size reached the heavy-tail diagnostic (size <= ", floor,
             ") for ", paste(heavy_tail, collapse = ", "), ".")
    },
    if (length(poisson_limit)) {
      paste0("Zero-truncated NB2 size reached the zero-truncated Poisson-limit diagnostic (size >= ",
             ceiling, ") for ", paste(poisson_limit, collapse = ", "), ".")
    }
  )
  if (length(messages)) paste(messages, collapse = " ") else NULL
}

.lv_native_laplace_rank_diagnostic <- function(fit, label, prior_floor = NULL) {
  gradient_tol <- formals(check_gllvmTMB)$gradient_thresh
  gradient <- fit$fit_health$max_gradient
  # The relative summary is unavailable if any outer gradient coordinate is nonfinite.
  finite_gradient <- isTRUE(is.finite(fit$fit_health$relative_gradient))
  if (length(gradient) != 1L || !is.finite(gradient) || !finite_gradient) {
    return(paste(label, "fit did not report a finite outer gradient."))
  }
  if (gradient >= gradient_tol) {
    return(paste0(label, " outer gradient reached the diagnostic limit (",
                  signif(gradient, 4), " >= ", gradient_tol, ")."))
  }
  env <- fit$tmb_obj$env
  mode <- env$last.par.best
  random <- as.integer(env$random)
  fixed <- setdiff(seq_along(mode), random)
  if (!length(mode) || any(!is.finite(mode)) || anyNA(random) ||
      any(random < 1L | random > length(mode)) || anyDuplicated(random) ||
      !isTRUE(all.equal(as.numeric(mode[fixed]), as.numeric(fit$opt$par),
                       tolerance = 64 * .Machine$double.eps))) {
    return(paste(label, "fit did not retain a conditional mode at the selected parameters."))
  }
  if (!length(random)) return(NULL)
  gradient <- tryCatch(env$f(mode, order = 0L, type = "ADGrad"), error = function(e) NULL)
  if (length(gradient) != length(mode) || any(!is.finite(gradient[random]))) {
    return(paste(label, "conditional gradient is unavailable or nonfinite."))
  }
  conditional_gradient <- max(abs(gradient[random]))
  if (conditional_gradient >= gradient_tol) {
    return(paste0(label, " conditional gradient reached the diagnostic limit (",
                  signif(conditional_gradient, 4), " >= ", gradient_tol, ")."))
  }
  # This is the signed conditional Hessian in native TMB random-effect coordinates.
  hessian <- tryCatch(env$spHess(mode, random = TRUE), error = function(e) NULL)
  if (!inherits(hessian, "sparseMatrix") || !inherits(hessian, "dMatrix") ||
      any(dim(hessian) != length(random)) ||
      any(!is.finite(hessian@x)) || !isTRUE(Matrix::isSymmetric(hessian, tol = 1e-10))) {
    return(paste(label, "conditional Hessian is unavailable, nonfinite, or nonsymmetric."))
  }
  positive <- tryCatch({
    Matrix::Cholesky(hessian, LDL = FALSE, perm = TRUE)
    TRUE
  }, warning = function(w) FALSE, error = function(e) FALSE)
  if (!positive) return(paste(label, "conditional Hessian is not positive-definite."))
  if (!is.null(prior_floor)) {
    prior_data <- fit$tmb_data
    prior_data$is_y_observed[] <- 0L
    prior <- tryCatch({
      prior_tape <- TMB::MakeADFun(prior_data, fit$tmb_params, map = fit$tmb_map,
        random = unique(names(mode)[random]), DLL = "gllvmTMB", silent = TRUE)
      if (!identical(prior_tape$env$random, random)) {
        stop("The prior and conditional random-effect coordinates differ.")
      }
      prior_tape$env$spHess(mode, random = TRUE)
    }, error = function(e) NULL)
    if (!inherits(prior, "dMatrix") || !inherits(prior, "sparseMatrix") ||
        !identical(dim(prior), dim(hessian)) || any(!is.finite(prior@x)) ||
        !isTRUE(Matrix::isSymmetric(prior, tol = 1e-10))) {
      return(paste(label, "could not verify the Gaussian prior precision."))
    }
    # H - floor * Q is positive definite exactly when the minimum
    # conditional eigenvalue after whitening by the prior Q exceeds floor.
    above_floor <- tryCatch({
      Matrix::Cholesky(hessian - prior_floor * prior, LDL = FALSE, perm = TRUE)
      TRUE
    }, warning = function(w) FALSE, error = function(e) FALSE)
    if (!above_floor) {
      return(paste(label, "prior-standardized conditional precision is at or below", prior_floor))
    }
  }
  NULL
}

.lv_zip_has_both_outcomes <- function(responses) {
  all(vapply(responses, function(y) {
    any(y == 0L, na.rm = TRUE) && any(y > 0L, na.rm = TRUE)
  }, logical(1L)))
}

.lv_zero_inflation_rank_diagnostic <- function(fit, expected, loglik, label) {
  if (!is.finite(loglik) || loglik > 0) {
    return(paste(label, "fit did not return a finite nonpositive joint log mass."))
  }
  logits <- fit$opt$par[names(fit$opt$par) == "logit_zi"]
  probabilities <- fit$report$zi
  if (length(logits) != length(expected$traits) || any(!is.finite(logits)) ||
      length(probabilities) != length(logits) ||
      any(!is.finite(probabilities) | probabilities <= 0 | probabilities >= 1) ||
      !isTRUE(all.equal(as.numeric(probabilities), stats::plogis(unname(logits))))) {
    return(paste(label, "fit did not estimate one interior structural-zero probability per trait."))
  }
  tmb <- fit$tmb_data
  if (any(tmb$diag_B_skip != 0L) || any(tmb$diag_W_skip != 0L)) {
    return(paste(label, "fit could not estimate a requested trait diagonal. Use repeated measurements within units."))
  }
  NULL
}

.lv_zip_rank_diagnostic <- function(fit, expected, loglik, nb2 = FALSE) {
  label <- if (nb2) "Zero-inflated NB2" else "Zero-inflated Poisson"
  diagnostic <- .lv_zero_inflation_rank_diagnostic(fit, expected, loglik, label)
  if (!is.null(diagnostic)) return(diagnostic)
  if (nb2) {
    size <- fit$report$phi_nbinom2
    log_size <- fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"]
    traits <- levels(fit$data[[fit$trait_col]])
    diagnostic <- .lv_estimated_dispersion_diagnostic(size, log_size, traits, label, "size")
    if (!is.null(diagnostic)) return(diagnostic)
    diagnostic <- .lv_nb2_rank_diagnostic(size, traits)
    if (!is.null(diagnostic)) return(diagnostic)
    if (any(size <= 1e-6)) return(paste(label, "size reached the heavy-tail boundary (size <= 1e-6)."))
  }
  rate <- if (nb2) .lv_truncated_rank_rate_diagnostic(fit$report$eta, expected$observed, label) else
    .lv_poisson_rate_rank_diagnostic(fit$report$eta, expected$observed, names(fit$opt$par), label)
  if (!is.null(rate)) return(rate)
  .lv_native_laplace_rank_diagnostic(fit, label, prior_floor = 0.11)
}

.lv_zib_terms <- function(y, trials, eta, zero_logit) {
  zero <- y == 0L
  count <- lchoose(trials, y) + y * plogis(eta, log.p = TRUE) +
    (trials - y) * plogis(eta, lower.tail = FALSE, log.p = TRUE)
  logmass <- plogis(zero_logit, lower.tail = FALSE, log.p = TRUE) + count
  logstructural <- plogis(zero_logit[zero], log.p = TRUE)
  logmass[zero] <- pmax(logstructural, logmass[zero]) +
    log1p(exp(-abs(logstructural - logmass[zero])))
  structural_odds <- zero_logit[zero] - count[zero]
  share <- plogis(-structural_odds)
  success <- plogis(eta)
  score <- y - trials * success
  weight <- trials * success * plogis(-eta)
  weight[zero] <- share * (weight[zero] - plogis(structural_odds) * score[zero]^2)
  score[zero] <- share * score[zero]
  list(logmass = logmass, score = score, weight = weight)
}

.lv_zib_kernel_components <- function(kernel) {
  # A small nonzero coupling still links the two groups.
  component <- integer(nrow(kernel))
  for (g in seq_len(nrow(kernel))) {
    if (component[g] != 0L) next
    component[g] <- g
    frontier <- g
    while (length(frontier)) {
      here <- frontier[1L]
      linked <- which(kernel[here, ] != 0 & component == 0L)
      component[linked] <- g
      frontier <- c(frontier[-1L], linked)
    }
  }
  component
}

.lv_zib_blocks <- function(fit, kernel, group, trait) {
  blocks <- .lv_zib_kernel_components(kernel)[group]
  if (isTRUE(fit$use$phylo_indep) && isTRUE(fit$use$indep_B)) {
    blocks <- blocks + (trait - 1L) * nrow(kernel)
  }
  blocks
}

.lv_zib_block_mass <- function(terms, deviation, cell, covariance) {
  # Replicates share a latent predictor. Accumulate curvature in that
  # predictor basis and use the prior factor for the log determinant.
  weight <- drop(rowsum(terms$weight, cell, reorder = FALSE))
  values <- eigen(covariance, symmetric = TRUE)
  tol <- 64 * .Machine$double.eps * max(abs(values$values))
  if (any(values$values < -tol)) stop("independent block covariance is indefinite")
  factor <- sweep(values$vectors, 2L, sqrt(pmax(values$values, 0)), "*")
  precision <- diag(length(weight)) + crossprod(factor, weight * factor)
  sum(terms$logmass) - sum(terms$score * deviation) / 2 - sum(log(diag(chol(precision))))
}

.lv_zib_block_diagnostic <- function(fit, kernel, loglik) {
  label <- "Zero-inflated binomial"
  tmb <- fit$tmb_data
  observed <- which(tmb$is_y_observed == 1L)
  groups <- levels(fit$data[[fit$species_col]])
  group <- tmb$species_id[observed] + 1L
  unit <- levels(fit$data[[fit$unit_col]])[tmb$site_id[observed] + 1L]
  if (!identical(groups[group], unit)) return(NULL)
  kernel <- kernel[groups, groups, drop = FALSE]
  trait_names <- levels(fit$data[[fit$trait_col]])
  trait <- tmb$trait_id[observed] + 1L
  blocks <- .lv_zib_blocks(fit, kernel, group, trait)
  if (length(unique(blocks)) < 2L) return(NULL)
  values <- tryCatch({
    effective <- solve(as.matrix(tmb$Ainv_phy_rr))
    ridge <- mean(diag(effective - kernel))
    if (any(!is.finite(effective)) || ridge < -1e-12 ||
        max(abs(effective - kernel - diag(ridge, length(groups)))) > 1e-12) {
      stop("effective phylogenetic kernel did not match its supported blocks")
    }
    phy <- extract_Sigma(fit, level = "phy", part = "total", link_residual = "none")$Sigma[
      trait_names, trait_names, drop = FALSE
    ]
    tip <- extract_Sigma(fit, level = "unit", part = "total", link_residual = "none")$Sigma[
      trait_names, trait_names, drop = FALSE
    ]
    theta <- fit$opt$par
    logits <- theta[names(theta) == "logit_zi"]
    eta <- as.numeric(fit$report$eta[observed])
    deviation <- eta - drop(tmb$X_fix[observed, , drop = FALSE] %*% theta[names(theta) == "b_fix"])
    vapply(split(seq_along(blocks), blocks), function(i) {
      cells <- group[i] + (trait[i] - 1L) * length(groups)
      distinct <- i[!duplicated(cells)]
      g <- group[distinct]
      t <- trait[distinct]
      covariance <- effective[g, g, drop = FALSE] * phy[t, t, drop = FALSE] +
        outer(g, g, "==") * tip[t, t, drop = FALSE]
      terms <- .lv_zib_terms(tmb$y[observed[i]], tmb$n_trials[observed[i]], eta[i], logits[trait[i]])
      .lv_zib_block_mass(terms, deviation[i], cells, covariance)
    }, numeric(1L))
  }, error = function(e) e)
  if (inherits(values, "error")) return(paste(label, "independent block score failed:", conditionMessage(values)))
  if (any(!is.finite(values)) || abs(sum(values) - loglik) > 1e-6) {
    return(paste(label, "independent block scores did not reproduce the joint likelihood."))
  }
  if (any(values > 0)) return(paste(label, "independent block Laplace log mass is positive."))
  NULL
}

.lv_zib_rank_diagnostic <- function(fit, expected, loglik, kernel) {
  label <- "Zero-inflated binomial"
  diagnostic <- .lv_zero_inflation_rank_diagnostic(fit, expected, loglik, label) %||%
    .lv_native_laplace_rank_diagnostic(fit, label, prior_floor = 0.11)
  if (is.null(diagnostic) && !is.null(kernel)) {
    diagnostic <- .lv_zib_block_diagnostic(fit, kernel, loglik)
  }
  diagnostic
}

.lv_binomial_diagonal_sd_diagnostic <- function(fit, traits = NULL) {
  kernel <- solve(as.matrix(fit$tmb_data$Ainv_phy_rr))
  phy <- extract_Sigma(fit, level = "phy", part = "total", link_residual = "none")$Sigma
  tip <- extract_Sigma(fit, level = "unit", part = "total", link_residual = "none")$Sigma
  variance <- max(diag(kernel)) * diag(phy) + diag(tip)
  if (!is.null(traits)) variance <- variance[traits]
  if (any(!is.finite(variance) | variance < 0)) {
    return("Binomial fit did not report finite nonnegative link-scale variances.")
  }
  if (any(variance >= 8^2)) {
    return("Binomial latent link-scale SD reached 8 in a rank-zero fit.")
  }
  NULL
}

.lv_truncnb2_laplace_diagnostic <- function(fit) {
  .lv_native_laplace_rank_diagnostic(fit, "Zero-truncated NB2")
}

.lv_betabinomial_rank_diagnostic <- function(precisions, fitted_log_precisions, traits) {
  diagnostic <- .lv_estimated_dispersion_diagnostic(
    precisions, fitted_log_precisions, traits, "Beta-binomial", "precision"
  )
  if (!is.null(diagnostic)) return(diagnostic)
  cutoff <- formals(check_gllvmTMB)$phi_betabinom_ceiling_thresh
  flagged <- precisions >= cutoff
  if (any(flagged)) {
    return(paste0("Beta-binomial precision reached the binomial-limit diagnostic (precision >= ", cutoff,
                  ") for ", paste(traits[flagged], collapse = ", "), "."))
  }
  NULL
}

.lv_gamma_rank_diagnostic <- function(shapes, traits) {
  if (!identical(names(shapes), traits) || any(!is.finite(shapes) | shapes <= 0)) {
    return("Gamma fit did not return a finite positive shape for every trait.")
  }
  floor <- 1e-6
  ceiling <- 1e5
  flagged <- shapes <= floor | shapes >= ceiling
  if (any(flagged)) {
    return(sprintf("Gamma shape reached the selector boundary (shape <= %g or shape >= %g) for %s.",
                   floor, ceiling, paste(traits[flagged], collapse = ", ")))
  }
  NULL
}

.lv_gamma_blocked_shape_diagnostic <- function(shapes, fitted_log, traits, label = "Gamma blocked CV") {
  diagnostic <- .lv_estimated_dispersion_diagnostic(shapes, fitted_log, traits, label, "shape")
  if (!is.null(diagnostic)) return(diagnostic)
  .lv_gamma_rank_diagnostic(shapes, traits)
}

.lv_beta_score_support <- function(y) {
  # Keep the blocked density within the native TMB response support.
  is.finite(y) & y >= 1e-12 & y <= 1 - 1e-12
}

.lv_beta_rank_diagnostic <- function(precisions, traits) {
  if (length(precisions) != length(traits) || any(!is.finite(precisions) | precisions <= 0)) {
    return("Beta fit did not return a finite positive precision for every trait.")
  }
  flagged <- precisions <= 1e-6
  if (any(flagged)) {
    return(paste0("Beta precision reached the lower selector boundary (precision <= 1e-6) for ",
                  paste(traits[flagged], collapse = ", "), "."))
  }
  NULL
}

.lv_residual_rank_diagnostic <- function(residual_sd, fitted_log_sd, family) {
  sd_label <- if (identical(family, "Lognormal")) "residual SD" else "Gaussian residual SD"
  estimate_label <- if (identical(family, "Lognormal")) paste(sd_label, "on the log scale") else sd_label
  if (length(fitted_log_sd) != 1L || !is.finite(fitted_log_sd)) {
    return(paste0(family, " rank selection requires one estimated ", estimate_label, "."))
  }
  if (length(residual_sd) != 1L || !is.finite(residual_sd) || residual_sd <= 0 ||
      !isTRUE(all.equal(as.numeric(residual_sd), exp(as.numeric(fitted_log_sd))))) {
    return(paste0(family, " fit did not report a finite positive ", sd_label,
                  " matching the fitted value."))
  }
  NULL
}

.lv_delta_amounts_vary <- function(y) {
  y <- y[!is.na(y)]
  any(y == 0) && length(unique(y[y > 0])) >= 2L
}

.lv_tweedie_amounts_vary <- function(y) {
  length(unique(y[!is.na(y) & y > 0])) >= 2L
}

.lv_distinct_group_kernels <- function(kernel) {
  coordinates <- cbind(as.numeric(kernel), as.numeric(diag(nrow(kernel))))
  singular <- svd(coordinates, nu = 0L, nv = 0L)$d
  singular[2L] > singular[1L] * nrow(coordinates) * .Machine$double.eps
}

.lv_check_observed_rank_diagonals <- function(measured, groups, kernel, common, label) {
  distinct <- vapply(seq_len(ncol(measured)), function(trait) {
    observed_units <- unique(groups[measured[, trait]])
    length(observed_units) >= 2L &&
      .lv_distinct_group_kernels(kernel[observed_units, observed_units, drop = FALSE])
  }, logical(1L))
  names(distinct) <- colnames(measured)
  if (common && !any(distinct)) {
    stop(label, " cannot distinguish the common ordinary variance from the phylogenetic variances.",
         call. = FALSE)
  }
  if (!common && !all(distinct)) {
    stop(label, " needs distinct phylogenetic and ordinary kernels for trait ",
         paste(names(distinct)[!distinct], collapse = ", "), " on its observed units.", call. = FALSE)
  }
}

.lv_replicated_rank_kernel <- function(formula, terms, unit, groups, dots, label) {
  reject <- function() stop(paste(
    label, "rank selection needs repeated measurements within units, trait intercepts,",
    "and distinct fixed phylogenetic and ordinary kernels at the same unit grouping.",
    "Use trait-specific source diagonals and set cluster to the unit column."
  ), call. = FALSE)
  if (!identical(dots$cluster, unit) || any(table(groups) < 2L) ||
      !all(names(dots) %in% c("cluster", "control", "missing", "silent"))) reject()
  kernel <- .lv_aligned_phy_tip_kernel(formula, terms, unit, unique(groups), reject)
  if (!terms$phy$unique || !terms$tip$unique || terms$tip$common ||
      !is.numeric(kernel) || any(!is.finite(kernel)) ||
      !isSymmetric(unname(kernel), tol = 1e-12) || !.lv_distinct_group_kernels(kernel)) reject()
  kernel
}

.lv_replicated_rank_diagnostic <- function(fit, expected, label) {
  parameters <- fit$opt$par
  traits <- expected$traits
  coordinates <- function(name) unname(parameters[names(parameters) == name])
  # The diagonal-only phylogenetic tape uses signed diagonal loadings.
  phy_sd <- if (isTRUE(fit$use$phylo_indep)) {
    abs(coordinates("theta_rr_phy"))
  } else {
    exp(coordinates("log_sd_phy_diag"))
  }
  tip_sd <- exp(coordinates("theta_diag_B"))
  if (length(phy_sd) != length(traits) || length(tip_sd) != length(traits) ||
      any(!is.finite(c(phy_sd, tip_sd))) || any(c(phy_sd, tip_sd) <= 0)) {
    return(paste(label, "fit did not retain both trait-specific source diagonals."))
  }
  tmb <- fit$tmb_data
  units <- levels(fit$data[[fit$unit_col]])[tmb$site_id + 1L]
  groups <- levels(fit$data[[fit$species_col]])[tmb$species_id + 1L]
  if (!identical(units, expected$groups) || !identical(groups, expected$groups)) {
    return(paste(label, "fit did not use the expected grouping for both covariance sources."))
  }
  eta <- fit$report$eta[expected$observed]
  if (length(eta) != length(expected$values) || any(!is.finite(eta))) {
    return(paste(label, "fit did not report a finite predictor at every observed cell."))
  }
  NULL
}

.lv_delta_rank_diagnostic <- function(fit, expected, label, gamma) {
  diagnostic <- .lv_replicated_rank_diagnostic(fit, expected, label)
  if (!is.null(diagnostic)) return(diagnostic)
  parameters <- fit$opt$par
  dispersion <- if (gamma) fit$report$phi_gamma_delta else fit$report$sigma_lognormal_delta
  dispersion_coordinate <- if (gamma) "log_phi_gamma_delta" else "log_sigma_lognormal_delta"
  log_dispersion <- parameters[names(parameters) == dispersion_coordinate]
  diagnostic <- .lv_estimated_dispersion_diagnostic(
    dispersion, log_dispersion, expected$traits, label, if (gamma) "coefficient of variation" else "log-scale SD"
  )
  if (!is.null(diagnostic)) return(diagnostic)
  .lv_native_laplace_rank_diagnostic(fit, label)
}

.lv_tweedie_rank_diagnostic <- function(fit, expected, fixed_power) {
  diagnostic <- .lv_replicated_rank_diagnostic(fit, expected, "Tweedie")
  if (!is.null(diagnostic)) return(diagnostic)
  parameters <- fit$opt$par
  traits <- expected$traits
  phi <- fit$report$phi_tweedie
  log_phi <- parameters[names(parameters) == "log_phi_tweedie"]
  diagnostic <- .lv_estimated_dispersion_diagnostic(phi, log_phi, traits, "Tweedie", "dispersion")
  if (!is.null(diagnostic)) return(diagnostic)
  if (any(phi < 0.1)) return("A Tweedie dispersion is below the native density accuracy threshold of 0.1.")
  coordinates <- parameters[names(parameters) == "logit_p_tweedie"]
  reported <- as.numeric(fit$report$p_tweedie)
  if (is.null(fixed_power)) {
    if (length(coordinates) != length(traits) || any(!is.finite(coordinates))) {
      return("Tweedie rank selection requires one estimated power per trait.")
    }
    powers <- .gllvmTMB_tweedie_p(coordinates)
    bounds <- .gllvmTMB_tweedie_p_bounds()
    margin <- .gllvmTMB_tweedie_p_boundary_distance()
    if (any(powers <= bounds[["lo"]] + margin | powers >= bounds[["hi"]] - margin)) {
      return("A fitted Tweedie power is near a native power bound. Consider fixing an interior power.")
    }
  } else {
    if (length(coordinates)) return("Tweedie fit unexpectedly estimated a fixed power.")
    powers <- rep(fixed_power, length(traits))
  }
  if (!isTRUE(all.equal(reported, powers, tolerance = 1e-12))) {
    return("Tweedie fit did not report the expected power for every trait.")
  }
  .lv_native_laplace_rank_diagnostic(fit, "Tweedie")
}

.lv_select_structured <- function(formula, data, ranks, criterion, unit, ...,
                                  family = stats::gaussian(), tie_atol = 1e-8, folds = NULL,
                                  max_candidates = Inf, gaussian_restarts = FALSE,
                                  nb1_restarts = FALSE, count_restarts = FALSE, site_groups = NULL,
                                  delta_restarts = FALSE) {
  .lv_check_rank_selection(criterion, tie_atol, allow_blocked = TRUE)
  .lv_check_rank_limit(max_candidates)
  if (!is.null(site_groups) && criterion != "bic_sites") {
    stop("site_groups requires crossed kernels with criterion = 'bic_sites'.", call. = FALSE)
  }
  family <- .gllvmTMB_resolve_family_constructors(family)
  if (gaussian_restarts &&
      (!inherits(family, "family") || !identical(family$family, "gaussian") ||
       !identical(family$link, "identity"))) {
    stop("Gaussian kernel restarts require an identity-link Gaussian response.", call. = FALSE)
  }
  zinb2_restarts <- count_restarts && inherits(family, "family") &&
    identical(family$family, "zi_nbinom2") && identical(family$link, "log")
  if (count_restarts && (criterion != "blocked_cv" ||
      !(zinb2_restarts || (inherits(family, "family") &&
       identical(family$family, "nbinom1") && identical(family$link, "log"))))) {
    stop("count_restarts requires log-link NB1 or ZINB2 with blocked CV.", call. = FALSE)
  }
  # The public name is mapped here, so renaming the option changes this line only.
  delta_restart <- delta_restarts
  if (delta_restart &&
      (criterion != "blocked_cv" || !.lv_is_delta_gamma_family(family))) {
    stop("delta_restarts requires delta Gamma with blocked CV.", call. = FALSE)
  }
  nb1_restarts <- nb1_restarts || (count_restarts && !zinb2_restarts)
  if (nb1_restarts &&
      (criterion != "blocked_cv" || !inherits(family, "family") ||
       !identical(family$family, "nbinom1") || !identical(family$link, "log"))) {
    stop("NB1 kernel restarts require log-link NB1 with blocked CV.", call. = FALSE)
  }
  if (inherits(family, "gllvmTMB_compoisson_rank_family")) {
    if ("animal_latent" %in% .gllvmTMB_scan_auto_d(formula)$source_latent_found) {
      stop("Animal rank selection requires Gaussian BIC.", call. = FALSE)
    }
    return(.lv_compoisson_rank_selection(formula, data, ranks, criterion, unit, list(...),
                                          tie_atol, folds, max_candidates))
  }
  mixed <- is.list(family) && !inherits(family, "family")
  hurdle_beta <- .lv_hurdle_is_beta(family)
  hurdle <- hurdle_beta || .lv_is_hurdle_rank_family(family)
  if (hurdle_beta && !identical(family$link, c("logit", "logit"))) {
    stop("Hurdle Beta rank selection requires a logit occurrence link and a logit positive mean link.",
         call. = FALSE)
  }
  if (mixed && any(vapply(family, function(f) {
    .lv_is_hurdle_rank_family(f) || .lv_hurdle_is_beta(f)
  }, logical(1L)))) {
    stop("Hurdle rank selection requires a single family specification.", call. = FALSE)
  }
  hurdle_family <- if (hurdle) family
  if (hurdle_beta) {
    family <- Beta()
  } else if (hurdle) {
    family <- if (.lv_hurdle_is_nb2(family)) truncated_nbinom2() else truncated_poisson()
  }
  hurdle_cv <- hurdle && criterion == "blocked_cv"
  mixed_cv <- mixed && criterion == "blocked_cv"
  bernoulli_traits <- character()
  mixed_gamma_traits <- mixed_nb2_traits <- character()
  gaussian <- inherits(family, "family") && identical(family$family, "gaussian") &&
    identical(family$link, "identity")
  poisson <- inherits(family, "family") && identical(family$family, "poisson") &&
    identical(family$link, "log")
  zip <- inherits(family, "family") && identical(family$family, "zi_poisson") &&
    identical(family$link, "log")
  zinb2 <- inherits(family, "family") && identical(family$family, "zi_nbinom2") &&
    identical(family$link, "log")
  zi_count <- zip || zinb2
  censored_poisson <- inherits(family, "family") && identical(family$family, "censored_poisson") &&
    identical(family$link, "log") && !isTRUE(family$delta)
  truncated_poisson <- inherits(family, "family") && identical(family$family, "truncated_poisson") &&
    identical(family$link, "log") && !isTRUE(family$delta)
  truncated_nb2 <- inherits(family, "family") && identical(family$family, "truncated_nbinom2") &&
    identical(family$link, "log") && !isTRUE(family$delta)
  truncated_count <- truncated_poisson || truncated_nb2
  nbinom1 <- inherits(family, "family") && identical(family$family, "nbinom1") &&
    identical(family$link, "log")
  nbinom2 <- inherits(family, "family") && identical(family$family, "nbinom2") &&
    identical(family$link, "log")
  negative_binomial <- nbinom1 || nbinom2
  gamma <- inherits(family, "family") && identical(family$family, "Gamma") &&
    identical(family$link, "log")
  exponential_model <- gamma && inherits(family, "gllvmTMB_exponential")
  tweedie <- inherits(family, "family") && identical(family$family, "tweedie")
  if (tweedie && !identical(family$link, "log")) {
    stop("Structured Tweedie rank selection requires the log link.", call. = FALSE)
  }
  fixed_power <- if (tweedie) family[["p"]]
  if (!is.null(fixed_power)) {
    bounds <- .gllvmTMB_tweedie_p_bounds()
    if (!is.numeric(fixed_power) || length(fixed_power) != 1L || !is.finite(fixed_power) ||
        fixed_power <= bounds[["lo"]] || fixed_power >= bounds[["hi"]]) {
      stop("Supply one fixed Tweedie power strictly inside the native power interval.", call. = FALSE)
    }
  }
  delta <- inherits(family, "family") && isTRUE(family$delta) &&
    (identical(family$family, c("binomial", "Gamma")) ||
     identical(family$family, c("binomial", "lognormal")))
  delta_gamma <- delta && identical(family$family[[2L]], "Gamma")
  if (delta && (!identical(family$type, "standard") || !identical(family$link, c("logit", "log")))) {
    stop("Structured delta rank selection requires the standard shared predictor with logit and log links.",
         call. = FALSE)
  }
  beta <- inherits(family, "family") && isTRUE(family$family %in% c("Beta", "beta")) &&
    identical(family$link, "logit")
  lognormal <- inherits(family, "family") && identical(family$family, "lognormal") &&
    identical(family$link, "log") && !isTRUE(family$delta)
  student <- inherits(family, "family") && identical(family$family, "student") &&
    identical(family$link, "identity")
  ordinal_probit <- inherits(family, "family") && identical(family$family, "ordinal_probit") &&
    identical(family$link, "probit")
  ordinal_logit <- inherits(family, "family") && identical(family$family, "ordinal_logit") &&
    identical(family$link, "logit")
  ordinal <- ordinal_probit || ordinal_logit
  binomial <- inherits(family, "family") && identical(family$family, "binomial") &&
    isTRUE(family$link %in% c("logit", "probit", "cloglog"))
  zib <- inherits(family, "family") && identical(family$family, "zi_binomial") &&
    identical(family$link, "logit")
  binomial_nonlogit <- binomial && !identical(family$link, "logit")
  beta_binomial <- inherits(family, "family") && identical(family$family, "betabinomial") &&
    identical(family$link, "logit")
  poisson_cv <- poisson && criterion == "blocked_cv"
  zi_count_cv <- zi_count && criterion == "blocked_cv"
  censored_poisson_cv <- censored_poisson && criterion == "blocked_cv"
  truncated_poisson_cv <- truncated_poisson && criterion == "blocked_cv"
  truncated_nb2_cv <- truncated_nb2 && criterion == "blocked_cv"
  truncated_cv <- truncated_poisson_cv || truncated_nb2_cv
  nbinom1_cv <- nbinom1 && criterion == "blocked_cv"
  nbinom2_cv <- nbinom2 && criterion == "blocked_cv"
  gamma_cv <- gamma && criterion == "blocked_cv"
  delta_cv <- delta && criterion == "blocked_cv"
  tweedie_cv <- tweedie && criterion == "blocked_cv"
  beta_cv <- beta && criterion == "blocked_cv"
  student_cv <- student && criterion == "blocked_cv"
  ordinal_cv <- ordinal && criterion == "blocked_cv"
  binomial_cv <- (binomial || beta_binomial || zib) && criterion == "blocked_cv"
  count_cv <- poisson_cv || zi_count_cv || nbinom1_cv || nbinom2_cv || truncated_cv
  count_label <- if (truncated_cv) {
    if (truncated_nb2) "Zero-truncated NB2" else "Zero-truncated Poisson"
  } else if (binomial_cv) {
    if (zib) "Zero-inflated binomial" else if (beta_binomial) "Beta-binomial" else "Binomial"
  } else if (zi_count_cv) {
    if (zinb2) "Zero-inflated NB2" else "Zero-inflated Poisson"
  } else if (negative_binomial) {
    if (nbinom1) "NB1" else "NB2"
  } else "Poisson"
  if (!mixed && !gaussian && !poisson && !zi_count && !censored_poisson && !truncated_count &&
      !binomial && !zib && !beta_binomial && !negative_binomial && !gamma && !delta && !tweedie &&
      !beta && !lognormal && !student && !ordinal) {
    requested <- if (inherits(family, "family")) {
      paste0(paste(family$family, collapse = " + "), " (link ",
             paste(family$link, collapse = " + "), ")")
    } else {
      class(family)[[1L]]
    }
    stop(paste(sprintf("Named rank selection cannot score %s by %s.", requested, criterion),
               "Structured rank selection supports Gaussian identity, Poisson log, zero-inflated Poisson log,",
               "zero-inflated NB2 log, censored Poisson log, zero-truncated Poisson log, zero-truncated NB2 log,",
               "Bernoulli and multi-trial binomial with logit, probit or cloglog, zero-inflated binomial logit, NB1 log, NB2 log,",
               "Gamma log, shared-predictor delta lognormal and Gamma, Tweedie log, Beta logit, lognormal log,",
               "multi-trial beta-binomial logit, Student-t identity, ordinal probit and logit,",
               "and named mixtures of Gaussian identity, Poisson log, Exponential log and Bernoulli logit."),
         call. = FALSE)
  }
  fixed_df <- if (student) family[["df"]]
  if (student && !is.null(fixed_df) &&
      (!is.numeric(fixed_df) || length(fixed_df) != 1L || !is.null(dim(fixed_df)) ||
       !is.finite(fixed_df) || fixed_df <= 1)) {
    stop("For fixed Student-t degrees of freedom, supply one finite number greater than 1 with student(df = ...).",
         call. = FALSE)
  }
  if (criterion == "blocked_cv" && !gaussian && !lognormal && !count_cv && !censored_poisson_cv && !binomial_cv &&
      !gamma_cv && !delta_cv && !tweedie_cv && !beta_cv && !student_cv && !ordinal_cv && !mixed_cv) {
    stop(paste("Blocked CV currently requires Gaussian identity, lognormal log, Poisson log, zero-inflated Poisson log,",
               "zero-inflated NB2 log, right-censored Poisson log, zero-truncated Poisson log, zero-truncated NB2 log,",
               "NB1 log, NB2 log, Gamma log, shared-predictor delta lognormal and Gamma, Tweedie log,",
               "Student-t identity, ordinal probit or logit,",
               "Beta logit, Bernoulli or grouped binomial with logit, probit or cloglog,",
               "grouped beta-binomial or zero-inflated binomial logit,",
               "or a supported mixture of Gaussian identity, Poisson log, Exponential log and Bernoulli logit."),
         call. = FALSE)
  }
  wide <- inherits(formula, "formula") && length(formula) == 3L &&
    is.call(formula[[2L]]) && identical(formula[[2L]][[1L]], quote(traits))
  if (censored_poisson) {
    if (!inherits(formula, "formula") || length(formula) != 3L || wide) {
      stop("Censored Poisson rank selection requires a long-format cbind(y, censored) formula.",
           call. = FALSE)
    }
  } else if (!wide) {
    stop("Structured rank selection requires a wide traits() formula.", call. = FALSE)
  }
  if (nb1_restarts || zinb2_restarts || delta_restart) {
    explicit_intercept <- FALSE
    .lv_map_terms(formula[[3L]], function(term) {
      if (identical(term, 1)) explicit_intercept <<- TRUE
      term
    })
    if (!explicit_intercept || !identical(attr(stats::terms(formula), "intercept"), 1L)) {
      stop(if (delta_restart) "Delta Gamma restarts" else "Count kernel restarts",
           " require trait intercepts. Include an explicit 1 + before the kernel terms.",
           call. = FALSE)
    }
  }
  if (!is.character(unit) || length(unit) != 1L || !unit %in% names(data) || anyNA(data[[unit]])) {
    stop("Supply distinct response columns and a nonmissing unit column.", call. = FALSE)
  }
  dots <- list(...)
  if (delta_restart && !is.null(dots$control) &&
      !identical(dots$control$optimizer %||% "nlminb", "nlminb")) {
    stop("delta_restarts requires the default nlminb optimizer.", call. = FALSE)
  }
  if (isTRUE(gaussian_restarts)) {
    default_control <- is.null(dots$control) ||
      identical(dots$control, gllvmTMBcontrol(se = dots$control$se))
    if (!gaussian || criterion != "blocked_cv" || is.null(dots$known_sigma_eps) ||
        anyDuplicated(data[[unit]]) || !default_control) {
      stop("Gaussian kernel restarts require blocked CV with fixed residual SD and default optimizer controls.",
           call. = FALSE)
    }
  }
  if (ordinal || delta) {
    dots$control <- dots$control %||% gllvmTMBcontrol()
    dots$control$.structured_rank_keep_diagonals <- TRUE
  }
  label <- if (hurdle) {
    .lv_hurdle_label(hurdle_family)
  } else if (mixed) {
    "Mixed response"
  } else if (binomial_nonlogit) {
    paste("Binomial", family$link)
  } else if (delta) {
    if (delta_gamma) "Delta Gamma" else "Delta lognormal"
  } else if (exponential_model) {
    "Exponential"
  } else {
    switch(family$family, nbinom1 = "NB1", betabinomial = "Beta-binomial",
           zi_poisson = "Zero-inflated Poisson", zi_nbinom2 = "Zero-inflated NB2",
           zi_binomial = "Zero-inflated binomial",
           censored_poisson = "Censored Poisson", truncated_poisson = "Zero-truncated Poisson",
           truncated_nbinom2 = "Zero-truncated NB2",
           Gamma = "Gamma", tweedie = "Tweedie", Beta = "Beta", beta = "Beta", lognormal = "Lognormal", student = "Student-t",
           ordinal_probit = "Ordinal probit", ordinal_logit = "Ordinal logit",
           "Count-response")
  }
  if (!gaussian && !is.null(dots[["known_sigma_eps"]])) {
    stop(label, " rank selection cannot use known_sigma_eps.", call. = FALSE)
  }
  protected <- c("formula", "data", "unit", "site", "family", "REML", "estimator",
                 "weights", "engine", "rank_candidates", "rank_criterion")
  legal <- setdiff(names(formals(gllvmTMB)), protected)
  if (length(dots) && (is.null(names(dots)) || anyDuplicated(names(dots)) ||
                      !all(names(dots) %in% legal))) {
    stop("Supply exact named fit arguments for unweighted TMB maximum likelihood.", call. = FALSE)
  }
  settings <- dots$control
  restart_budget <- if (nb1_restarts || zinb2_restarts) {
    .lv_nb1_restart_budget(settings, if (zinb2_restarts) 3L else 4L)
  }
  prior_keys <- c("prior_table", "loading_ridge", "fixed_effect_priors",
                  "kernel_psi_sd_prior", "residual_sd_prior")
  if (any(vapply(settings[intersect(names(settings), prior_keys)],
                 Negate(is.null), logical(1L)))) {
    stop("Structured rank selection requires unpenalized fits.", call. = FALSE)
  }
  if (!is.null(settings$integration) && !identical(settings$integration, "laplace") ||
      !is.null(settings$aghq) && !identical(settings$aghq, FALSE)) {
    stop("Structured rank selection requires Laplace integration.", call. = FALSE)
  }
  binomial_trials <- binomial || beta_binomial || zib
  if (censored_poisson) {
    expected <- .lv_censored_poisson_rank_data(formula, data, unit, dots, blocked = censored_poisson_cv)
    ntraits <- length(expected$traits)
    cells <- length(expected$values)
    sites <- length(unique(expected$groups[expected$observed]))
    if (censored_poisson_cv) {
      measured <- matrix(FALSE, nrow(data), ntraits, dimnames = list(NULL, expected$traits))
      index <- cbind(expected$rows[expected$observed],
                     match(expected$trait[expected$observed], expected$traits))
      measured[index] <- TRUE
    }
  } else if (binomial_trials) {
    trial_family <- if (zib) "zero-inflated binomial" else if (beta_binomial) "beta-binomial" else "binomial"
    allow_missing_binomial <- binomial || beta_binomial || zib
    expected <- .lv_binomial_rank_data(formula, data, dots$column_data, dots$missing, trial_family,
                                       blocked = binomial_cv, allow_missing = allow_missing_binomial)
    ntraits <- length(expected$traits)
    cells <- length(expected$trials)
    sites <- length(unique(data[[unit]][expected$source_rows]))
    responses <- matrix(NA_real_, nrow(data), ntraits, dimnames = list(NULL, expected$traits))
    trials <- responses
    index <- cbind(expected$source_rows, match(expected$trait[expected$observed], expected$traits))
    responses[index] <- expected$values
    trials[index] <- expected$trials
    measured <- !is.na(responses)
    if (beta_binomial && !all(measured)) expected$family_id <- 8L
    if (binomial_nonlogit) {
      expected$family_id <- 1L
      expected$link_id <- if (identical(family$link, "probit")) 1L else 2L
    }
  } else {
    responses <- as.list(formula[[2L]])[-1L]
    if (!length(responses) || !all(vapply(responses, is.symbol, logical(1L)))) {
      stop("traits() must name the response columns.", call. = FALSE)
    }
    responses <- vapply(responses, as.character, character(1L))
    if (anyDuplicated(responses) || !all(responses %in% names(data))) {
      stop("Supply distinct response columns and a nonmissing unit column.", call. = FALSE)
    }
    if (ordinal) {
      if (ordinal_cv) {
        ordinal_declared <- vapply(data[responses], function(y) if (is.ordered(y)) nlevels(y) else 0L,
                                   integer(1L))
      }
      for (response in responses) {
        data[[response]] <- .lv_ordinal_rank_codes(data[[response]], response)
      }
    }
    count_traits <- if (poisson || zi_count || truncated_count || negative_binomial) responses else character()
    if (mixed) {
      if (any(nzchar(names(responses)) & names(responses) != responses)) {
        stop("Mixed rank selection requires response columns without renaming in traits().", call. = FALSE)
      }
      family_ids <- .lv_mixed_rank_families(family, responses)
      count_traits <- responses[family_ids %in% c(2L, 5L)]
      mixed_nb2_traits <- responses[family_ids == 5L]
      bernoulli_traits <- responses[family_ids == 1L]
      exponential <- family_ids == 4L &
        vapply(family[responses], inherits, logical(1L), what = "gllvmTMB_exponential")
      regular_gamma <- family_ids == 4L & !exponential
      mixed_gamma_traits <- responses[regular_gamma]
      mixed_label <- .lv_mixed_rank_label(family_ids == 0L, exponential,
                                        family_ids == 1L, family_ids == 2L, regular_gamma,
                                        family_ids == 5L)
      label <- paste0("M", substring(mixed_label, 2L))
      if (!all(vapply(data[bernoulli_traits], function(y) {
        is.numeric(y) && is.null(dim(y)) && all(y[!is.na(y)] %in% c(0, 1))
      }, logical(1L)))) {
        stop("Bernoulli responses must be numeric zero or one on measured cells.", call. = FALSE)
      }
      if (!mixed_cv) .lv_mixed_binary_support(data, bernoulli_traits)
      for (response in responses[family_ids == 4L]) {
        values <- data[[response]]
        values <- values[!is.na(values)]
        if (!is.numeric(values) || !all(is.finite(values) & values > 0)) {
          amount <- if (response %in% mixed_gamma_traits) "Gamma" else "Exponential"
          stop(amount, " responses must be finite and strictly positive in trait ", response, ".", call. = FALSE)
        }
      }
      valid <- vapply(data[responses], function(y) {
        is.numeric(y) && is.null(dim(y)) && all(is.finite(y[!is.na(y)]))
      }, logical(1L))
      if (!all(valid)) stop("Mixed responses must be numeric with finite observed values.", call. = FALSE)
    }
    if (length(count_traits)) {
      minimum <- if (truncated_count && !hurdle) 1L else 0L
      valid <- vapply(data[count_traits], function(y) {
        observed <- y[!is.na(y)]
        is.numeric(y) && (!(zi_count || truncated_cv || nbinom1_cv || hurdle) || is.null(dim(y))) &&
          all(is.finite(observed) & observed >= minimum & observed == floor(observed))
      }, logical(1L))
      if (!all(valid)) {
        if (hurdle) stop(label, " responses must be finite nonnegative integer counts.", call. = FALSE)
        if (truncated_count) {
          stop(label, " responses must be finite positive integer counts.", call. = FALSE)
        }
        stop("Responses must be finite nonnegative counts.", call. = FALSE)
      }
    }
    if (student && !all(vapply(data[responses], function(y) {
      is.numeric(y) && is.null(dim(y)) && all(is.finite(y[!is.na(y)]))
    }, logical(1L)))) {
      stop("Student-t responses must be numeric with finite observed values.", call. = FALSE)
    }
    if (hurdle_beta) {
      valid <- vapply(data[responses], function(y) {
        observed <- y[!is.na(y)]
        is.numeric(y) && is.null(dim(y)) && all(observed == 0 | .lv_beta_score_support(observed))
      }, logical(1L))
      if (!all(valid)) {
        stop("Hurdle Beta responses must be zero or supported interior proportions between 1e-12 and 1 - 1e-12.",
             call. = FALSE)
      }
    } else if (gamma || beta || lognormal) {
      upper <- if (beta) 1 else Inf
      valid <- vapply(data[responses], function(y) {
        observed <- y[!is.na(y)]
        is.numeric(y) && (!(gamma_cv || beta_cv) || is.null(dim(y))) &&
          all(is.finite(observed) & observed > 0 & observed < upper)
      }, logical(1L))
      if (!all(valid)) {
        range_message <- if (beta) "finite and strictly between zero and one" else "finite and strictly positive"
        stop(label, " responses must be ", range_message, ".", call. = FALSE)
      }
    }
    if (hurdle) {
      if (any(nzchar(names(responses)) & names(responses) != responses) || unit %in% responses) {
        stop(label, " needs separate unit and response columns and no renaming in traits().",
             call. = FALSE)
      }
      hurdle_y <- as.matrix(data[responses])
      hurdle_measured <- !is.na(hurdle_y)
      hurdle_occurrence <- if (!hurdle_cv) .lv_hurdle_occurrence(hurdle_y, label, count = !hurdle_beta)
      for (response in responses) {
        y <- data[[response]]
        y[which(y == 0L)] <- NA
        data[[response]] <- y
      }
    }
    measured <- !is.na(data[responses])
    if (delta) {
      valid <- vapply(data[responses], function(y) {
        observed <- y[!is.na(y)]
        is.numeric(y) && is.null(dim(y)) && all(is.finite(observed) & observed >= 0) &&
          .lv_delta_amounts_vary(y)
      }, logical(1L))
      if (!all(valid)) {
        stop(label, " rank selection needs nonnegative measured responses, with zeros and at least two distinct positive amounts per trait.",
             call. = FALSE)
      }
    }
    if (tweedie) {
      valid <- vapply(data[responses], function(y) {
        observed <- y[!is.na(y)]
        is.numeric(y) && is.null(dim(y)) && all(is.finite(observed) & observed >= 0) &&
          .lv_tweedie_amounts_vary(y)
      }, logical(1L))
      if (!all(valid)) {
        stop("Tweedie rank selection needs nonnegative measured responses and at least two distinct positive amounts per trait.",
             call. = FALSE)
      }
    }
    if (zi_count) {
      if (!zi_count_cv && !.lv_zip_has_both_outcomes(data[responses])) {
        stop(label, " rank selection requires zeros and positive counts for every trait.",
             call. = FALSE)
      }
    }
    if (beta_cv && !all(.lv_beta_score_support(as.matrix(data[responses])[measured]))) {
      stop("Beta blocked CV requires responses between 1e-12 and 1 - 1e-12, inclusive.",
           call. = FALSE)
    }
    measured_for_criterion <- if (hurdle) hurdle_measured else measured
    if (any(colSums(measured_for_criterion) == 0L) && !hurdle_cv) {
      stop("Observe every response trait and at least two units.", call. = FALSE)
    }
    if (poisson || (mixed && !mixed_cv)) {
      positive <- vapply(data[count_traits], function(y) any(y > 0, na.rm = TRUE), logical(1L))
      if (!all(positive)) {
        family_label <- if (length(mixed_nb2_traits)) "Poisson or NB2" else "Poisson"
        stop("Every ", family_label, " trait must have at least one observed positive count. Check ",
             paste(names(positive)[!positive], collapse = ", "), ".", call. = FALSE)
      }
    }
    if (truncated_count && !truncated_cv && !hurdle) {
      above_one <- vapply(data[responses], function(y) any(y > 1L, na.rm = TRUE), logical(1L))
      if (!all(above_one)) {
        name <- if (truncated_poisson) "zero-truncated Poisson" else "zero-truncated NB2"
        stop(paste0("Every ", name, " trait requires an observed count above one ",
                    "to distinguish the zero-rate limit. Check ",
                    paste(names(above_one)[!above_one], collapse = ", "), "."), call. = FALSE)
      }
    }
    ntraits <- length(responses)
    cells <- sum(measured_for_criterion)
    sites <- length(unique(data[[unit]][rowSums(measured_for_criterion) > 0L]))
    if (mixed || poisson || zi_count || truncated_count || negative_binomial || gamma || delta || tweedie ||
        beta || lognormal || student || ordinal) {
      rewrite <- rewrite_traits_lhs(formula, data, column_data = dots$column_data,
                                    missing = dots$missing %||% miss_control())
      y <- rewrite$data_long$.y_wide_
      expected <- .lv_rank_cells(rewrite, !is.na(y), y)
      if (mixed) {
        expected$family_ids <- unname(family_ids[expected$trait])
        expected$gamma_traits <- mixed_gamma_traits
        expected$groups <- as.character(data[[unit]][expected$rows])
      }
      if (negative_binomial && !nbinom1_cv &&
          any(table(rewrite$data_long$trait[!is.na(y) & y > 0]) == 0)) {
        name <- if (nbinom1) "NB1" else "NB2"
        stop("Every ", name, " trait must have positive total count.", call. = FALSE)
      }
      if (poisson) expected$family_id <- 2L
      if (nbinom1) expected$family_id <- 15L
      if (zi_count) {
        expected$family_id <- if (zinb2) 18L else 17L
        expected$link_id <- 0L
      }
      if (nbinom2_cv) expected$family_id <- 5L
      if (gamma_cv || (gamma && !all(measured))) expected$family_id <- 4L
      if (delta || tweedie) {
        expected$family_id <- if (tweedie) 6L else if (delta_gamma) 13L else 12L
        expected$groups <- as.character(data[[unit]][expected$rows])
      }
      if (beta_cv || (beta && !all(measured))) expected$family_id <- 7L
      if (truncated_poisson) expected$family_id <- 10L
      if (truncated_nb2) expected$family_id <- 11L
      if (student) expected$family_id <- 9L
      if (ordinal) {
        expected$family_id <- if (ordinal_probit) 14L else 20L
        observed_traits <- expected$trait[expected$observed]
        expected$categories <- stats::setNames(
          vapply(expected$traits, function(trait) as.integer(max(expected$values[observed_traits == trait])),
                 integer(1L)), expected$traits
        )
      }
    }
  }
  if (sites < 2L) {
    stop("Observe every response trait and at least two units.", call. = FALSE)
  }
  crossed_terms <- (gaussian || poisson || nbinom1 || nbinom2 || beta_binomial) &&
    length(unique(.gllvmTMB_kernel_bare_groups(formula)$group)) > 1L
  if (crossed_terms && (nbinom1 || nbinom2 || beta_binomial) && !all(measured)) {
    stop("Crossed NB1, NB2 and beta-binomial rank selection requires complete responses.", call. = FALSE)
  }
  if (!is.null(site_groups) && !crossed_terms) {
    stop("site_groups requires crossed kernels with criterion = 'bic_sites'.", call. = FALSE)
  }
  if (crossed_terms && criterion == "bic_sites") {
    if (is.null(site_groups)) {
      stop("Crossed kernels have no shared site count for BIC. Supply site_groups or use 'bic' or 'aic'.",
           call. = FALSE)
    }
    if (!(is.factor(site_groups) || is.character(site_groups) || is.numeric(site_groups)) ||
        !is.null(dim(site_groups)) || length(site_groups) != nrow(data) ||
        anyNA(as.character(site_groups)) || any(!nzchar(trimws(as.character(site_groups)))) ||
        (is.numeric(site_groups) && any(!is.finite(site_groups)))) {
      stop("site_groups must supply one valid group label per input row.", call. = FALSE)
    }
    sites <- length(unique(site_groups[rowSums(measured) > 0L]))
    if (sites < 2L) stop("site_groups must identify at least two observed groups.", call. = FALSE)
  }
  repeated_poisson_cv <- poisson_cv && anyDuplicated(data[[unit]]) > 0L
  grouped_gaussian_cv <- gaussian && criterion == "blocked_cv" && !crossed_terms &&
    (anyDuplicated(data[[unit]]) > 0L || is.null(dots$known_sigma_eps))
  terms <- .lv_rank_terms(formula, ntraits,
                          fixed_kernel_diagonals = (gaussian && criterion != "blocked_cv") || crossed_terms || nbinom1_cv || nbinom2_cv ||
                            repeated_poisson_cv || grouped_gaussian_cv)
  animal_pair <- identical(terms$animal$matched[[1L]], quote(animal_latent))
  animal_mixed <- animal_pair && mixed &&
    (setequal(family_ids, c(0L, 5L)) ||
       (setequal(family_ids, c(0L, 4L, 5L)) &&
          length(mixed_gamma_traits) == sum(family_ids == 4L)))
  fixed_animal_ranks <- list()
  if (animal_pair) {
    animal <- terms$animal$matched
    group <- call("|", quote(0 + trait), as.name(unit))
    groups <- as.character(data[[unit]])
    labels <- unique(groups)
    rhs <- list()
    .lv_map_terms(formula[[3L]], function(term) {
      rhs[[length(rhs) + 1L]] <<- term
      term
    })
    noise <- dots$known_sigma_eps
    rho <- if ("rho" %in% names(animal)) eval(animal$rho, environment(formula)) else 1
    animal_cv <- animal_mixed && mixed_cv
    if (gaussian && !all(measured)) {
      stop("Gaussian animal rank selection requires complete responses.", call. = FALSE)
    }
    if ((!gaussian && !animal_mixed) || (!identical(criterion, "bic") && !animal_cv) ||
        !identical(sort(names(terms)), c("animal", "tip")) ||
        length(rhs) != 3L || !any(vapply(rhs, identical, logical(1L), 1)) ||
        isTRUE(terms$tip$common) || "lv" %in% names(terms$tip$matched) ||
        !identical(animal$id, group) || !identical(terms$tip$matched$formula, group) ||
        !identical(dots$cluster %||% unit, unit) ||
        anyNA(groups) ||
        !all(names(animal)[-1L] %in% c("id", "d", "A", "unique", "rho")) ||
        !is.numeric(rho) || !isTRUE(rho == 1)) {
      stop(paste("Animal rank selection requires complete Gaussian BIC or Gaussian\u2013NB2 or Gaussian\u2013Gamma\u2013NB2 BIC or blocked CV,",
                 "trait intercepts, and animal_latent(A = ...) plus latent(common = FALSE) at the same grouping."),
           call. = FALSE)
    }
    if (animal_mixed) {
      if (!terms$animal$unique || !terms$tip$unique ||
          !all(names(dots) %in% c("cluster", "control", "missing", "silent"))) {
        stop("Mixed animal rank selection requires trait-specific variance in both sources and native ML with no extra fit arguments.",
             call. = FALSE)
      }
    } else if (is.null(noise)) {
      if (!anyDuplicated(groups)) {
        stop("Animal rank selection requires known positive observation SD without within-unit replication.",
             call. = FALSE)
      }
    } else if (!is.numeric(noise) || length(noise) != 1L || !is.finite(noise) || noise <= 0) {
      stop("Animal rank selection requires a positive finite observation SD when supplied.",
           call. = FALSE)
    }
    A <- eval(animal$A, environment(formula))
    if (!(is.matrix(A) || inherits(A, "Matrix")) || !all(labels %in% rownames(A)) ||
        !all(labels %in% colnames(A)) || anyDuplicated(rownames(A)) || anyDuplicated(colnames(A))) {
      stop("Animal rank selection requires A with unique row and column labels covering the fitted units.",
           call. = FALSE)
    }
    A <- as.matrix(A[labels, labels, drop = FALSE])
    if (!is.numeric(A) || any(!is.finite(A)) || !isSymmetric(A) ||
        inherits(tryCatch(chol(A), error = identity), "error")) {
      stop("Animal rank selection requires A to be finite, symmetric and positive definite.",
           call. = FALSE)
    }
    # Group counts give the Frobenius geometry of the observed covariance
    # without materializing the observation-by-observation matrices.
    counts <- tabulate(match(groups, labels), nbins = length(labels))
    root_counts <- sqrt(counts)
    projected_A <- (A / max(abs(A))) * tcrossprod(root_counts)
    projected_I <- diag(counts, nrow = length(counts))
    distance <- norm(projected_A / norm(projected_A, "F") -
                     projected_I / norm(projected_I, "F"), "F")
    if (distance <= 1e-10) {
      stop("Animal rank selection cannot distinguish proportional animal and ordinary kernels or matrices close to proportional.",
           call. = FALSE)
    }
    terms$animal$matched$A <- A
    terms$animal$matched$rho <- 1
  }
  masked_binomial <- binomial && !all(measured)
  masked_binomial_rank_zero_screen <- masked_binomial &&
    (!binomial_nonlogit || all(expected$trials == 1L))
  masked_beta_binomial <- beta_binomial && !all(measured)
  masked_zib <- zib && !all(measured)
  masked_truncated <- truncated_count && !all(measured)
  masked_zi_count <- zi_count && !all(measured)
  masked_amounts <- (delta || tweedie) && !all(measured)
  masked_censored <- censored_poisson_cv && cells < nrow(data)
  masked_counts <- masked_binomial || masked_beta_binomial || masked_zib ||
    masked_truncated || masked_zi_count ||
    ((poisson || negative_binomial) && !all(measured))
  masked_gamma <- gamma && !all(measured)
  masked_beta <- beta && !all(measured)
  masked_lognormal <- lognormal && !all(measured)
  masked_mixed <- mixed && !all(measured)
  mixed_gaussian <- mixed && any(family_ids == 0L)
  masked_ordinal <- ordinal && !all(measured)
  masked_student_cv <- student_cv && !all(measured)
  diagonal_label <- if (mixed || gamma || beta || masked_truncated || masked_zi_count || masked_amounts ||
                        masked_ordinal || masked_student_cv) {
    label
  } else if (masked_binomial) "Binomial" else count_label
  # An omitted grouping follows the aligned phylogenetic term in the native fit.
  diagonal_cluster <- if (gamma || beta || masked_beta_binomial || masked_zib ||
                           masked_truncated || masked_zi_count || masked_ordinal) {
    dots$species %||% dots$cluster %||% unit
  } else dots$cluster
  free_diagonals <- (masked_counts || masked_amounts || gamma || beta || mixed || masked_ordinal ||
                       masked_student_cv) &&
    isTRUE((if (animal_mixed) terms$animal else terms$phy)$unique) && isTRUE(terms$tip$unique)
  if (delta || tweedie || hurdle) {
    replicated_kernel <- .lv_replicated_rank_kernel(formula, terms, unit, as.character(data[[unit]]), dots, label)
  }
  zib_kernel <- NULL
  if (zib && identical(dots$cluster %||% unit, unit)) {
    groups <- unique(as.character(data[[unit]]))
    zib_kernel <- tryCatch(
      .lv_aligned_phy_tip_kernel(formula, terms, unit, groups, function() stop("source structure"),
                                trait = dots$trait %||% "trait"),
      error = function(e) NULL
    )
  }
  if (mixed) {
    if (mixed_gaussian && !mixed_cv && !.lv_mixed_gaussian_replicated(expected)) {
      stop(paste("Mixed rank selection requires repeated observed responses for a Gaussian trait",
                 "within a unit to identify the residual SD."), call. = FALSE)
    }
    mixed_kernel <- if (animal_mixed) terms$animal$matched$A else
      .lv_mixed_rank_kernel(formula, terms, data, unit, dots)
  }
  diagonal_ic_kernel <- if (free_diagonals && criterion != "blocked_cv") {
    if (hurdle) {
      replicated_kernel
    } else if (mixed) {
      mixed_kernel
    } else if (masked_amounts) {
      replicated_kernel
    } else if (identical(diagonal_cluster, unit) && (!poisson || !anyDuplicated(data[[unit]]))) {
      labels <- unique(as.character(data[[unit]]))
      tryCatch(
        .lv_aligned_phy_tip_kernel(formula, terms, unit, labels, function() stop("different source layout"),
                                  intercepts_only = !(gamma || beta || masked_beta_binomial || masked_zib ||
                                                      masked_truncated || masked_zi_count)),
        error = function(err) NULL
      )
    }
  }
  grid <- .lv_rank_grid(ranks, terms, ntraits, max_candidates)
  if (animal_pair) {
    fixed_ranks <- lapply(terms, function(term) {
      if ("d" %in% names(term$matched)) eval(term$matched$d, environment(formula)) else 1
    })
    marked <- vapply(fixed_ranks, identical, logical(1L), "auto")
    if (any(marked) && !setequal(names(grid), names(terms)[marked])) {
      stop("Supply candidates only for terms marked d = 'auto'; numeric ranks stay fixed.",
           call. = FALSE)
    }
    for (name in setdiff(names(terms), names(grid))) {
      rank <- fixed_ranks[[name]]
      if (!is.numeric(rank) || length(rank) != 1L || !is.finite(rank) ||
          rank != floor(rank) || rank < 0 || rank > ntraits) {
        stop("A fixed animal-pair term needs an integer rank from zero to the number of traits.",
             call. = FALSE)
      }
      .lv_rank_grid(stats::setNames(list(rank), name), terms[name], ntraits)
      fixed_animal_ranks[[name]] <- as.integer(rank)
    }
  }
  fixed_restart_ranks <- list()
  for (name in setdiff(names(terms), names(grid))) {
    term <- terms[[name]]
    rank_expr <- term$matched[["d"]]
    rank <- tryCatch(eval(rank_expr, environment(formula)), error = function(e) rank_expr)
    if (identical(rank, "auto")) {
      stop("Supply candidate ranks for the d = 'auto' source ", name, ".", call. = FALSE)
    }
    if (gaussian_restarts && identical(term$matched[[1L]], quote(kernel_latent))) {
      rank <- if (is.null(rank_expr)) 1L else rank
      fixed_grid <- .lv_rank_grid(stats::setNames(list(rank), name), terms[name], ntraits, 1L)
      fixed_restart_ranks[[name]] <- fixed_grid[[name]][[1L]]
    }
  }
  crossed <- NULL
  if (crossed_terms) {
    columns <- vapply(terms, function(term) {
      if (as.character(term$matched[[1L]]) %in% c("kernel_latent", "kernel_indep") &&
          is.symbol(term$matched$unit)) {
        as.character(term$matched$unit)
      } else NA_character_
    }, character(1L))
    if ((!(poisson || nbinom2) && length(terms) != 2L) || length(terms) < 2L ||
        anyNA(columns) || anyDuplicated(columns)) {
      stop("Crossed rank selection needs separately named kernel sources on distinct grouping columns.",
           call. = FALSE)
    }
    if (is.null(site_groups)) sites <- NA_integer_
    crossed <- .lv_crossed_gaussian_layout(formula, terms, grid, data, unit, dots, columns,
                                          poisson = poisson || nbinom1 || nbinom2 || beta_binomial)
  }
  copy_state <- new.env(parent = emptyenv())
  restart_attempts <- list()
  fit_candidate <- function(configuration, fit_data = data, fit_expected = expected, phy_kernel = NULL,
                            fit_args = dots, occurrence = hurdle_occurrence, original = hurdle_y,
                            restart_fold = NULL) {
    if (!is.null(diagonal_ic_kernel)) {
      .lv_check_observed_rank_diagonals(measured, as.character(data[[unit]]), diagonal_ic_kernel,
                                       terms$tip$common, paste(diagonal_label, "rank comparison"))
    }
    fit_terms <- terms
    if (animal_pair && !is.null(phy_kernel)) {
      fit_terms$animal$matched[["A"]] <- phy_kernel
      phy_kernel <- NULL
    }
    rewritten <- .lv_rank_formula(formula, fit_terms, c(configuration, fixed_animal_ranks),
                                  phy_kernel, censored_cv = censored_poisson_cv)
    paired_rank_zero <- isTRUE(configuration$phy == 0L) && isTRUE(configuration$tip == 0L)
    mixed_binary_diagonal <- mixed && length(bernoulli_traits) > 0L &&
      free_diagonals && paired_rank_zero
    if (mixed_binary_diagonal ||
        (masked_binomial_rank_zero_screen && (binomial_cv || !is.null(diagonal_ic_kernel)) &&
         paired_rank_zero)) {
      # The native warning compares sizes as loadings. This paired rank-zero
      # model has only trait SDs, which the selector checks on the link scale.
      fit_args$control <- fit_args$control %||% gllvmTMBcontrol()
      fit_args$control$warn_runaway <- FALSE
    }
    fit_model <- function(arguments) {
      ## One warning about exact copies of rows for the whole selection.
      .gllvmTMB_copy_warning_once(
        do.call(gllvmTMB, c(list(formula = rewritten, data = fit_data, unit = unit,
          family = family, REML = FALSE, estimator = "ml", engine = "tmb"), arguments)),
        copy_state
      )
    }
    fit <- if (isTRUE(gaussian_restarts)) {
      result <- .lv_fit_two_kernel_gaussian_restarts(
        fit_model, fit_args, fit_data[responses], c(configuration, fixed_restart_ranks)[names(terms)],
        refit = nrow(fit_data) == nrow(data)
      )
      restart_attempts[[length(restart_attempts) + 1L]] <<-
        list(ranks = configuration, fold = restart_fold,
             observations = sum(!is.na(fit_data[responses])),
             chosen_start = result$chosen_start, attempts = result$attempts)
      if (is.null(result$fit)) stop("No eligible Gaussian kernel fit after three starts.", call. = FALSE)
      result$fit
    } else if ((nb1_restarts && all(unlist(configuration) == 1L)) ||
               (zinb2_restarts && isTRUE(configuration$phy == 1L) && isTRUE(configuration$tip == 0L))) {
      result <- .lv_fit_two_kernel_nb1_restarts(fit_model, fit_args, fit_data[responses],
                                               fit_data[[unit]], fit_expected, restart_budget, names(terms),
                                               zinb2 = zinb2_restarts)
      restart_attempts[[length(restart_attempts) + 1L]] <<-
        list(ranks = configuration, fold = restart_fold, observations = sum(!is.na(fit_data[responses])),
             chosen_start = result$chosen_start, attempts = result$attempts)
      if (is.null(result$fit)) stop("No eligible count kernel fit after bounded restarts.", call. = FALSE)
      result$fit
    } else if (delta_restart && !is.null(restart_fold) &&
               isTRUE(configuration$phy == 1L) && isTRUE(configuration$tip == 0L)) {
      fit_rank <- function(ranks, arguments) {
        .gllvmTMB_copy_warning_once(
          do.call(gllvmTMB, c(list(
            formula = .lv_rank_formula(formula, fit_terms, c(ranks, fixed_animal_ranks), phy_kernel,
                                       censored_cv = censored_poisson_cv),
            data = fit_data, unit = unit, family = family, REML = FALSE, estimator = "ml", engine = "tmb"
          ), arguments)),
          copy_state
        )
      }
      result <- .lv_fit_delta_gamma_restarts(fit_model, fit_rank, fit_args, fit_expected, phy_kernel)
      restart_attempts[[length(restart_attempts) + 1L]] <<-
        list(ranks = configuration, fold = restart_fold, observations = sum(!is.na(fit_data[responses])),
             chosen_start = result$chosen_start, attempts = result$attempts)
      if (is.null(result$fit)) stop("No eligible delta Gamma fit after bounded restarts.", call. = FALSE)
      result$fit
    } else fit_model(fit_args)
    if (beta_binomial && crossed_terms &&
        identical(fit$opt$convergence, 1L) &&
        grepl("singular convergence", fit$opt$message %||% "", fixed = TRUE) &&
        !isTRUE(settings$optimizer_explicit) && !length(settings$optArgs) &&
        is.null(settings$start_from)) {
      retry <- fit_args
      retry$control <- fit_args$control %||% gllvmTMBcontrol()
      retry$control$start_from <- fit
      retry$control$optimizer <- "optim"
      retry$control$optArgs <- list(method = "BFGS", control = list(reltol = 1e-12, maxit = 300L))
      restarted <- tryCatch(fit_model(retry), error = function(err) NULL)
      if (!is.null(restarted) && isTRUE(restarted$opt$convergence == 0L) &&
          isTRUE(stats::logLik(restarted) >= stats::logLik(fit) - 1e-7) &&
          is.null(.lv_native_laplace_rank_diagnostic(restarted, label))) {
        restarted$betabinomial_rank_restart <- list(loglik = as.numeric(stats::logLik(fit)),
                                                   message = fit$opt$message)
        fit <- restarted
      }
    }
    if (tweedie && identical(fit$opt$convergence, 1L) &&
        grepl("singular convergence", fit$opt$message %||% "", fixed = TRUE) &&
        !isTRUE(settings$optimizer_explicit) && !length(settings$optArgs) &&
        is.null(settings$start_from) && is.null(.lv_native_laplace_rank_diagnostic(fit, label))) {
      # A variance on the boundary can stop nlminb at an otherwise stationary point.
      retry <- fit_args
      retry$control <- retry$control %||% gllvmTMBcontrol()
      retry$control$start_from <- fit
      retry$control$optArgs <- list(control = list(iter.max = 200L, eval.max = 240L, rel.tol = 1e-10))
      restarted <- tryCatch(fit_model(retry), error = function(err) NULL)
      if (!is.null(restarted) && isTRUE(restarted$opt$convergence == 0L) &&
          isTRUE(stats::logLik(restarted) >= stats::logLik(fit) - 1e-7)) {
        restarted$tweedie_rank_restart <- list(loglik = as.numeric(stats::logLik(fit)),
                                             message = fit$opt$message)
        fit <- restarted
      }
    }
    # Before logLik(), which would warn about a fit that is not used.
    if (isTRUE(fit$laplace_auto_refit$triggered)) .lv_stop_not_laplace(fit)
    ll <- stats::logLik(fit)
    if (!isTRUE(attr(ll, "at_maximum")) || !identical(tolower(attr(ll, "estimator")), "ml") ||
        !identical(attr(ll, "engine"), "Laplace")) {
      .lv_stop_not_laplace(fit)
    }
    diagnostic <- NULL
    if (mixed || poisson || zi_count || censored_poisson || truncated_count || binomial_trials ||
        negative_binomial || gamma || delta || tweedie || beta || lognormal || student || ordinal) {
      .lv_check_rank_cells(fit, fit_expected)
    }
    if (mixed) .lv_check_mixed_rank_fit(fit, fit_expected)
    if (binomial) {
      # These independent sources retain separate trait SDs at rank zero.
      # Their relative sizes do not measure a shared loading running away.
      diagonal_only <- (masked_binomial_rank_zero_screen ||
        (binomial_cv && binomial_nonlogit && all(fit_expected$trials == 1L))) &&
        isTRUE(fit$use$phylo_indep) && isTRUE(fit$use$indep_B)
      screen <- if (diagonal_only) {
        .gllvmTMB_binomial_prevalence_loading_row(fit, loading_relative_thresh = Inf,
                                               loading_runaway_thresh = Inf)
      } else {
        .gllvmTMB_binomial_prevalence_loading_row(fit)
      }
      if (!identical(as.character(screen$status), "PASS")) {
        diagnostic <- paste(c("Binomial prevalence, loading and saturation screen did not pass.",
                              as.character(screen$message),
                              as.character(screen$value)), collapse = " ")
      } else if (diagonal_only && isTRUE(fit$opt$convergence == 0L)) {
        diagnostic <- .lv_binomial_diagonal_sd_diagnostic(fit)
      }
    }
    if (binomial_nonlogit && is.null(diagnostic)) {
      tmb <- fit$tmb_data
      if (any(tmb$diag_B_skip != 0L) || any(tmb$diag_W_skip != 0L)) {
        diagnostic <- "Binomial fit could not estimate a requested trait diagonal. Use repeated measurements within units."
      } else if (identical(family$link, "cloglog") &&
                 isTRUE(any(fit$report$eta[fit_expected$observed] > 700))) {
        diagnostic <- "Binomial cloglog fit reached the native likelihood cap at a predictor above 700."
      } else if (isTRUE(fit$opt$convergence == 0L)) {
        diagnostic <- .lv_native_laplace_rank_diagnostic(fit, label)
      }
    }
    if (zip && isTRUE(fit$opt$convergence == 0L)) {
      diagnostic <- .lv_zip_rank_diagnostic(fit, fit_expected, as.numeric(ll))
    } else if (zinb2 && isTRUE(fit$opt$convergence == 0L)) {
      diagnostic <- .lv_zip_rank_diagnostic(fit, fit_expected, as.numeric(ll), nb2 = TRUE)
    } else if (zib && isTRUE(fit$opt$convergence == 0L)) {
      diagnostic <- .lv_zib_rank_diagnostic(fit, fit_expected, as.numeric(ll), zib_kernel)
    } else if (censored_poisson || truncated_poisson) {
      diagnostic <- .lv_poisson_rate_rank_diagnostic(
        fit$report$eta, fit_expected$observed, names(fit$opt$par), label
      )
    } else if (truncated_nb2) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_truncnb2"]
      diagnostic <- .lv_truncnb2_size_diagnostic(fit$report$phi_truncnb2, fitted_log, fitted_traits)
      if (is.null(diagnostic)) {
        diagnostic <- .lv_truncated_rank_rate_diagnostic(fit$report$eta, fit_expected$observed, label)
      }
      if (is.null(diagnostic) && isTRUE(fit$opt$convergence == 0L)) {
        diagnostic <- .lv_truncnb2_laplace_diagnostic(fit)
      }
    } else if (nbinom1) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_nbinom1"]
      diagnostic <- .lv_nb1_rank_diagnostic(fit$report$phi_nbinom1, fitted_log, fitted_traits)
      if (!is.null(crossed) && is.null(diagnostic) && isTRUE(fit$opt$convergence == 0L)) {
        diagnostic <- .lv_native_laplace_rank_diagnostic(fit, "Crossed NB1")
      }
    } else if (nbinom2) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      sizes <- fit$report$phi_nbinom2
      diagnostic <- if (nbinom2_cv) {
        fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"]
        .lv_nb2_blocked_size_diagnostic(sizes, fitted_log, fitted_traits)
      } else {
        .lv_nb2_rank_diagnostic(sizes, fitted_traits)
      }
    } else if (beta_binomial) {
      if (binomial_cv && is.null(crossed)) {
        tmb <- fit$tmb_data
        units <- levels(fit$data[[fit$unit_col]])[tmb$site_id + 1L]
        groups <- levels(fit$data[[fit$species_col]])[tmb$species_id + 1L]
        expected_groups <- as.character(fit_data[[unit]][fit_expected$rows])
        if (!identical(units, expected_groups) || !identical(groups, expected_groups)) {
          stop("Fit did not use the expected Beta-binomial unit grouping for both covariance sources.",
               call. = FALSE)
        }
      }
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      fitted_log_precisions <- fit$opt$par[names(fit$opt$par) == "log_phi_betabinom"]
      diagnostic <- .lv_betabinomial_rank_diagnostic(fit$report$phi_betabinom, fitted_log_precisions,
                                                    fitted_traits)
    } else if (ordinal) {
      diagnostic <- .lv_ordinal_rank_diagnostic(fit, fit_expected)
      if (is.null(diagnostic) && isTRUE(fit$opt$convergence == 0L)) {
        diagnostic <- .lv_native_laplace_rank_diagnostic(fit, label)
      }
    } else if (student) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      diagnostic <- .lv_student_rank_diagnostic(fit$report, fit$opt$par, fitted_traits, fixed_df)
      if (is.null(diagnostic) && isTRUE(fit$opt$convergence == 0L)) {
        diagnostic <- .lv_native_laplace_rank_diagnostic(fit, "Student-t")
      }
    } else if (delta && isTRUE(fit$opt$convergence == 0L)) {
      diagnostic <- .lv_delta_rank_diagnostic(fit, fit_expected, label, delta_gamma)
    } else if (tweedie) {
      diagnostic <- if (isTRUE(fit$opt$convergence == 0L)) {
        .lv_tweedie_rank_diagnostic(fit, fit_expected, fixed_power)
      } else {
        paste("Tweedie optimization did not converge.", fit$opt$message %||% "")
      }
    } else if (gamma) {
      diagnostic <- if (exponential_model) {
        shape_diagnostic <- .lv_exponential_shape_diagnostic(fit, fit_expected$traits)
        if (is.null(shape_diagnostic) && isTRUE(fit$opt$convergence == 0L)) {
          shape_diagnostic <- .lv_native_laplace_rank_diagnostic(fit, "Exponential")
        }
        shape_diagnostic
      } else if (gamma_cv || masked_gamma) {
        shapes <- .gllvmTMB_gamma_shapes(fit)
        fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_gamma"]
        shape_label <- if (gamma_cv) "Gamma blocked CV" else label
        .lv_gamma_blocked_shape_diagnostic(shapes, fitted_log, fit_expected$traits, shape_label)
      } else {
        .lv_gamma_rank_diagnostic(.gllvmTMB_gamma_shapes(fit), fit_expected$traits)
      }
    } else if (beta) {
      fitted_traits <- levels(fit$data[[fit$trait_col]])
      precisions <- fit$report$phi_beta
      if (beta_cv) {
        tmb <- fit$tmb_data
        units <- levels(fit$data[[fit$unit_col]])[tmb$site_id + 1L]
        groups <- levels(fit$data[[fit$species_col]])[tmb$species_id + 1L]
        expected_groups <- as.character(fit_data[[unit]][fit_expected$rows])
        if (!identical(units, expected_groups) || !identical(groups, expected_groups)) {
          stop("Fit did not use the expected Beta unit grouping for both covariance sources.",
               call. = FALSE)
        }
      }
      if (beta_cv || masked_beta) {
        fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_beta"]
        precision_label <- if (beta_cv) "Beta blocked CV" else label
        diagnostic <- .lv_estimated_dispersion_diagnostic(precisions, fitted_log, fit_expected$traits,
                                                          precision_label, "precision")
      }
      if (is.null(diagnostic)) diagnostic <- .lv_beta_rank_diagnostic(precisions, fitted_traits)
    } else if (lognormal || mixed) {
      if (lognormal || mixed_gaussian) {
        fitted_log_sd <- fit$opt$par[names(fit$opt$par) == "log_sigma_eps"]
        diagnostic <- .lv_residual_rank_diagnostic(fit$report$sigma_eps, fitted_log_sd, label)
      }
      if (mixed && length(bernoulli_traits) && is.null(diagnostic)) {
        if (mixed_binary_diagonal && !(isTRUE(fit$use$phylo_indep) && isTRUE(fit$use$indep_B))) {
          diagnostic <- "Mixed Bernoulli rank-zero fit did not retain both diagonal covariance sources."
        } else {
          screen <- if (mixed_binary_diagonal) {
            .gllvmTMB_binomial_prevalence_loading_row(fit, loading_relative_thresh = Inf,
                                                     loading_runaway_thresh = Inf)
          } else .gllvmTMB_binomial_prevalence_loading_row(fit)
          if (!identical(as.character(screen$status), "PASS")) {
            diagnostic <- paste("Mixed Bernoulli prevalence, loading and saturation screen did not pass.",
                                screen$message, screen$value)
          } else if (mixed_binary_diagonal) {
            diagnostic <- .lv_binomial_diagonal_sd_diagnostic(fit, bernoulli_traits)
          }
        }
      }
      if (length(mixed_gamma_traits) && is.null(diagnostic)) {
        shapes <- .gllvmTMB_gamma_shapes(fit)
        fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_gamma"]
        diagnostic <- .lv_gamma_blocked_shape_diagnostic(shapes, fitted_log, mixed_gamma_traits, label)
      }
      if (length(mixed_nb2_traits) && is.null(diagnostic)) {
        sizes <- .lv_mixed_nb2_sizes(fit)
        fitted_log <- fit$opt$par[names(fit$opt$par) == "log_phi_nbinom2"]
        if (!setequal(names(sizes), mixed_nb2_traits)) {
          diagnostic <- "The mixed fit did not report one NB2 size for every NB2 trait."
        } else {
          diagnostic <- .lv_nb2_blocked_size_diagnostic(sizes, fitted_log, names(sizes))
        }
        if (is.null(diagnostic)) diagnostic <- .lv_truncated_rank_rate_diagnostic(
          fit$report$eta, fit_expected$observed, label
        )
      }
      if (mixed && any(family_ids %in% c(1L, 4L, 5L)) &&
          is.null(diagnostic) && isTRUE(fit$opt$convergence == 0L)) {
        diagnostic <- .lv_native_laplace_rank_diagnostic(fit, label)
      }
    }
    converged <- fit$opt$convergence == 0L
    if (hurdle) {
      if (is.null(diagnostic)) {
        fit_expected$groups <- as.character(fit_data[[unit]][fit_expected$rows])
        diagnostic <- .lv_replicated_rank_diagnostic(fit, fit_expected, label)
      }
      fit <- .lv_hurdle_fit(hurdle_family, fit, occurrence, original, as.character(fit_data[[unit]]))
      ll <- stats::logLik(fit)
    }
    result <- list(loglik = as.numeric(ll), npar = attr(ll, "df"), nobs = stats::nobs(fit),
                   converged = converged, diagnostic = diagnostic, fit = fit)
    if (!is.null(crossed) && criterion != "blocked_cv" && converged && is.null(diagnostic)) {
      training <- as.character(data[[unit]]) %in% as.character(fit_data[[unit]])
      values <- if (beta_binomial) responses else as.matrix(data[responses])
      .lv_named_blocked_distribution(result, values, training,
                                     crossed$kernels, dots$known_sigma_eps, crossed,
                                     nbinom1 = nbinom1, nbinom2 = nbinom2, trials = if (beta_binomial) trials)
    }
    result
  }
  if (criterion == "blocked_cv") {
    if (!is.null(settings$start_from)) {
      stop("Blocked CV cannot use start_from. Fit each fold from training data only.", call. = FALSE)
    }
    has_named_kernel <- any(vapply(terms, function(term) {
      identical(term$matched[[1L]], quote(kernel_latent))
    }, logical(1L)))
    crossed_nb1_cv <- nbinom1_cv && !is.null(crossed)
    crossed_nb2_cv <- nbinom2_cv && !is.null(crossed)
    crossed_beta_binomial_cv <- beta_binomial && binomial_cv && !is.null(crossed)
    named_count_cv <- has_named_kernel && ((nbinom1_cv && !crossed_nb1_cv) || (nbinom2_cv && !crossed_nb2_cv) || repeated_poisson_cv)
    if (zinb2_restarts &&
        (!zi_count_cv || !any(!measured) || !setequal(names(terms), c("phy", "tip")) ||
         !anyDuplicated(data[[unit]]) ||
         !isTRUE(terms$phy$unique) || !isTRUE(terms$tip$unique) ||
         isTRUE(terms$phy$common) || isTRUE(terms$tip$common) ||
         !setequal(names(grid), c("phy", "tip")) ||
         !all(vapply(grid, function(rank) all(rank %in% 0:1), logical(1L))))) {
      stop("ZINB2 count restarts require masked repeated phylo_latent() and latent() with trait-specific diagonals and ranks zero or one.",
           call. = FALSE)
    }
    if (delta_restart &&
        (!delta_cv || !delta_gamma || !any(!measured) || !setequal(names(terms), c("phy", "tip")) ||
         !isTRUE(terms$phy$unique) || !isTRUE(terms$tip$unique) ||
         isTRUE(terms$phy$common) || isTRUE(terms$tip$common) ||
         !setequal(names(grid), c("phy", "tip")) ||
         !all(vapply(grid, function(rank) all(rank %in% 0:1), logical(1L))))) {
      stop("Delta Gamma restarts require at least one missing response cell, phylo_latent() and latent() with trait-specific diagonals, and ranks zero or one.",
           call. = FALSE)
    }
    if (nb1_restarts &&
        (!named_count_cv || !any(!measured) || length(terms) != 2L || any(!names(terms) %in% names(grid)) ||
         !anyDuplicated(data[[unit]]) ||
         !all(vapply(terms, function(term) {
           identical(term$matched[[1L]], quote(kernel_latent)) && term$unique && !term$common
         }, logical(1L))) ||
         !all(vapply(grid[names(terms)], function(rank) all(rank %in% 0:1), logical(1L))))) {
      stop("NB1 kernel restarts require two named kernel_latent() terms with trait-specific variances, repeated measurements at their shared grouping, at least one missing response cell, and candidate ranks zero or one.",
           call. = FALSE)
    }
    if (isTRUE(gaussian_restarts) &&
        (!has_named_kernel || length(terms) != 2L || !is.null(crossed) ||
         !all(names(terms) %in% c(names(grid), names(fixed_restart_ranks))) ||
         any(as.matrix(grid) <= 0L) || any(unlist(fixed_restart_ranks) <= 0L) ||
         !all(vapply(terms, function(term) {
           identical(term$matched[[1L]], quote(kernel_latent)) && term$unique && !term$common
         }, logical(1L))))) {
      stop("Gaussian kernel restarts require two positive-rank latent sources with one measurement per shared group.",
           call. = FALSE)
    }
    if (has_named_kernel && (gaussian || poisson_cv || crossed_nb1_cv || crossed_nb2_cv || crossed_beta_binomial_cv) &&
        !named_count_cv) {
      kernels <- if (is.null(crossed)) {
        .lv_named_blocked_kernels(formula, terms, grid, data, unit, dots, poisson = poisson_cv,
                                  grouped_gaussian = grouped_gaussian_cv)
      } else crossed$kernels
      values <- if (crossed_beta_binomial_cv) responses else as.matrix(data[responses])
      if (gaussian && (!is.numeric(values) || any(!is.finite(values[measured])))) {
        stop("Gaussian blocked CV requires finite numeric measured responses.", call. = FALSE)
      }
      groups <- if (is.null(crossed)) as.character(data[[unit]]) else {
        blocked <- .lv_crossed_gaussian_folds(folds, crossed$groups)
        crossed$groups[[blocked]]
      }
      sigma <- dots$known_sigma_eps
      distribution_for <- function(result, training) {
        .lv_named_blocked_distribution(result, values, training, kernels, sigma, crossed,
                                         groups = if (grouped_gaussian_cv) groups, nbinom1 = crossed_nb1_cv, nbinom2 = crossed_nb2_cv,
                                         trials = if (crossed_beta_binomial_cv) trials)
      }
      score <- function(configuration, training) {
        if (!is.null(crossed)) {
          observed_units <- rowSums(measured) > 0L
          covered <- vapply(crossed$groups[-blocked], function(companion) {
            all(companion[!training & observed_units] %in% companion[training & observed_units])
          }, logical(1L))
          if (!all(covered)) {
            stop("Each held companion-source group must have measured responses in training.", call. = FALSE)
          }
        }
        train_data <- droplevels(data[training, , drop = FALSE])
        result <- if (crossed_beta_binomial_cv) {
          fit_expected <- .lv_binomial_rank_data(formula, train_data, NULL, dots$missing,
                                                 trial_family, blocked = TRUE, training_fold = TRUE)
          index <- cbind(which(training)[fit_expected$source_rows],
                         match(fit_expected$trait[fit_expected$observed], expected$traits))
          if (!identical(responses[index], fit_expected$values) ||
              !identical(trials[index], fit_expected$trials)) {
            stop("Beta-binomial successes or trial counts changed in training.", call. = FALSE)
          }
          fit_candidate(configuration, train_data, fit_expected)
        } else if (poisson_cv || crossed_nb1_cv || crossed_nb2_cv) {
          if (sum(rowSums(measured[training, , drop = FALSE]) > 0L) < 2L ||
              any(colSums(train_data[responses], na.rm = TRUE) == 0)) {
            stop("Each named-kernel ", count_label,
                 " training fold requires at least two units and a positive count for every trait.", call. = FALSE)
          }
          rewrite <- rewrite_traits_lhs(formula, train_data, missing = dots$missing %||% miss_control())
          y <- rewrite$data_long$.y_wide_
          fit_expected <- .lv_rank_cells(rewrite, !is.na(y), y)
          fit_expected$family_id <- if (crossed_nb1_cv) 15L else if (crossed_nb2_cv) 5L else 2L
          fit_candidate(configuration, train_data, fit_expected)
        } else {
          fit_candidate(configuration, train_data,
                        restart_fold = if (isTRUE(gaussian_restarts)) unique(folds[!training]))
        }
        if (!isTRUE(result$converged)) {
          stop("Training fit did not converge. ", result$fit$opt$message, call. = FALSE)
        }
        if (!is.null(result$diagnostic)) stop(result$diagnostic, call. = FALSE)
        distribution <- distribution_for(result, training)
        if (crossed_beta_binomial_cv) {
          joint <- .lv_betabinomial_laplace(distribution$y, distribution$trials, distribution$mean,
                                            distribution$covariance, distribution$precision)
          held <- joint - distribution$train_loglik
          if (!is.finite(held) || held > 0) {
            stop("Named-kernel Beta-binomial held-group log probability is nonfinite or positive.", call. = FALSE)
          }
          return(held)
        }
        if (poisson_cv || crossed_nb1_cv || crossed_nb2_cv) {
          joint_ll <- if (crossed_nb1_cv) {
            .lv_nb1_laplace(distribution$y, distribution$mean, distribution$covariance,
                            distribution$dispersion)
          } else {
            .lv_count_laplace(distribution$y, distribution$mean, distribution$covariance,
                              size = distribution$sizes)
          }
          held <- joint_ll - distribution$train_loglik
          if (!is.finite(held) || held > 0) {
            stop("Named-kernel ", count_label, " held-group log probability is nonfinite or positive.", call. = FALSE)
          }
          return(held)
        }
        train <- distribution$train_cells
        V <- distribution$covariance
        U <- chol(V[train, train, drop = FALSE])
        cross <- backsolve(U, V[train, !train, drop = FALSE], transpose = TRUE)
        residual <- backsolve(U, distribution$centered[train], transpose = TRUE)
        .lv_blocked_log_density(V[!train, !train, drop = FALSE] - crossprod(cross),
                                distribution$centered[!train] - drop(crossprod(cross, residual)))
      }
      refit <- function(configuration) {
        full <- fit_candidate(configuration)
        if (isTRUE(full$converged) && is.null(full$diagnostic)) {
          distribution_for(full, rep(TRUE, nrow(data)))
        }
        full
      }
      selection <- .lv_select_blocked_grid(grid, folds, measured, score, refit, tie_atol,
                                          groups, audit_support = TRUE)
      if (isTRUE(gaussian_restarts)) selection$restart_attempts <- restart_attempts
      return(selection)
    }
    kernel <- if (named_count_cv) {
      .lv_named_blocked_kernels(formula, terms, grid, data, unit, dots, poisson = poisson_cv,
                                grouped_counts = TRUE, grouped_count_family = count_label)
    } else if (delta_cv || tweedie_cv || hurdle) {
      replicated_kernel
    } else if (mixed_cv) {
      mixed_kernel
    } else {
      .lv_blocked_kernel(formula, terms, data, unit, dots,
                         if (exponential_model) "exponential" else family$family)
    }
    if (lognormal || count_cv || censored_poisson_cv || binomial_cv || gamma_cv || beta_cv ||
        delta_cv || tweedie_cv || student_cv || ordinal_cv || mixed_cv) {
      groups <- as.character(data[[unit]])
      score <- function(configuration, training) {
        train_data <- droplevels(data[training, , drop = FALSE])
        train_groups <- unique(groups[training])
        if (hurdle) {
          train_hurdle_y <- hurdle_y[training, , drop = FALSE]
          train_occurrence <- .lv_hurdle_occurrence(train_hurdle_y, paste("Each", label, "training fold"),
                                                   count = !hurdle_beta)
        }
        if (truncated_cv) {
          observed_groups <- unique(groups[training & rowSums(measured) > 0L])
          above_one <- vapply(train_data[responses], function(y) any(y > 1L, na.rm = TRUE), logical(1L))
          if (length(observed_groups) < 2L || !all(above_one)) {
            family_name <- if (truncated_nb2) "zero-truncated NB2" else "zero-truncated Poisson"
            stop("Each ", family_name,
                 " training fold requires at least two units and a count above one for every trait.", call. = FALSE)
          }
        } else if (zi_count_cv) {
          observed_groups <- unique(groups[training & rowSums(measured) > 0L])
          if (length(observed_groups) < 2L || !.lv_zip_has_both_outcomes(train_data[responses])) {
            family_name <- if (zinb2) "zero-inflated NB2" else "zero-inflated Poisson"
            stop("Each ", family_name, " training fold requires at least two units",
                 " and zeros and positive counts for every trait.", call. = FALSE)
          }
        } else if (count_cv) {
          observed_groups <- unique(groups[training & rowSums(measured) > 0L])
          positive <- colSums(train_data[responses], na.rm = TRUE) > 0
          if (length(observed_groups) < 2L || !all(positive)) {
            stop("Each ", count_label, " training fold requires at least two units and a positive count for every trait.",
                 call. = FALSE)
          }
        }
        if (masked_lognormal && length(unique(groups[training & rowSums(measured) > 0L])) < 2L) {
          stop("Each masked Lognormal training fold requires at least two observed groups.", call. = FALSE)
        }
        if (mixed_cv) {
          .lv_mixed_binary_support(train_data, bernoulli_traits)
          observed_groups <- unique(groups[training & rowSums(measured) > 0L])
          positive <- colSums(train_data[count_traits], na.rm = TRUE) > 0
          if (length(observed_groups) < 2L || !all(positive)) {
            stop("Each ", mixed_label,
                 " training fold requires at least two units with observed responses",
                 " and a positive count for every ",
                 if (length(mixed_nb2_traits)) "Poisson or NB2 trait." else "Poisson trait.",
                 call. = FALSE)
          }
        }
        if (student_cv) {
          observed_groups <- unique(groups[training & rowSums(measured) > 0L])
          nonconstant <- vapply(train_data[responses], function(y) {
            observed <- y[!is.na(y)]
            length(observed) >= 2L && any(observed != observed[1L])
          }, logical(1L))
          if (length(observed_groups) < 2L || !all(nonconstant)) {
            stop(paste("Each Student-t training fold requires at least two observed units",
                       "and a nonconstant measured response for every trait."), call. = FALSE)
          }
        }
        if (ordinal_cv && length(unique(groups[training & rowSums(measured) > 0L])) < 2L) {
          stop("Each ordinal training fold requires at least two observed units.", call. = FALSE)
        }
        if (delta_cv) {
          observed_groups <- unique(groups[training & rowSums(measured) > 0L])
          if (length(observed_groups) < 2L ||
              !all(vapply(train_data[responses], .lv_delta_amounts_vary, logical(1L)))) {
            stop("Each ", label, " training fold requires at least two observed units, zeros and two distinct positive amounts per trait.",
                 call. = FALSE)
          }
        }
        if (tweedie_cv) {
          observed_groups <- unique(groups[training & rowSums(measured) > 0L])
          if (length(observed_groups) < 2L ||
              !all(vapply(train_data[responses], .lv_tweedie_amounts_vary, logical(1L)))) {
            stop("Each Tweedie training fold requires at least two observed units and two distinct positive amounts per trait.",
                 call. = FALSE)
          }
        }
        train_kernel <- if (!named_count_cv) kernel[train_groups, train_groups, drop = FALSE]
        if ((delta_cv || tweedie_cv) && !.lv_distinct_group_kernels(train_kernel)) {
          stop("Each ", label, " training fold requires distinct phylogenetic and ordinary group kernels.",
               call. = FALSE)
        }
        groups_for_support <- if (censored_poisson_cv || masked_binomial ||
                                  masked_beta_binomial || masked_zib || masked_gamma || masked_beta) {
          unique(groups[training & rowSums(measured) > 0L])
        } else train_groups
        if ((binomial_cv || gamma_cv || beta_cv || censored_poisson_cv) && length(groups_for_support) < 2L) {
          stop("Each ", if (gamma_cv || beta_cv || censored_poisson_cv) label else count_label,
               " training fold requires at least two units.", call. = FALSE)
        }
        if (free_diagonals && !mixed_cv && !named_count_cv) {
          .lv_check_observed_rank_diagonals(measured[training, , drop = FALSE], groups[training],
                                           train_kernel, terms$tip$common, paste(diagonal_label, "training fold"))
        }
        if (censored_poisson_cv) {
          expected_train <- .lv_censored_poisson_rank_data(formula, train_data, unit, dots, blocked = TRUE)
          measured_traits <- expected_train$trait[expected_train$observed]
          flags <- expected_train$censor_flags[expected_train$observed]
          if (!all(expected$traits %in% measured_traits[flags == 0L]) ||
              !all(expected$traits %in% measured_traits[expected_train$values > 0])) {
            stop(paste("Each Censored Poisson training fold requires an exact count and",
                       "a positive count or censoring limit for every trait."), call. = FALSE)
          }
          if (masked_censored) {
            .lv_check_observed_rank_diagonals(measured[training, , drop = FALSE], groups[training],
                                             train_kernel, FALSE, "Censored Poisson training fold")
          }
        } else if (binomial_cv) {
          expected_train <- .lv_binomial_rank_data(formula, train_data, NULL, dots$missing, trial_family,
                                                   blocked = TRUE, training_fold = TRUE,
                                                   allow_missing = allow_missing_binomial)
          if (binomial_nonlogit) expected_train$link_id <- expected$link_id
          index <- cbind(which(training)[expected_train$source_rows],
                         match(expected_train$trait[expected_train$observed], expected$traits))
          if (!identical(responses[index], expected_train$values) ||
              !identical(trials[index], expected_train$trials)) {
            stop(count_label, " successes or trial counts changed when subsetting the training rows.",
                 call. = FALSE)
          }
        } else {
          rewrite <- rewrite_traits_lhs(formula, train_data, missing = dots$missing %||% miss_control())
          y <- rewrite$data_long$.y_wide_
          expected_train <- .lv_rank_cells(rewrite, !is.na(y), y)
          if (zi_count_cv) {
            expected_train$family_id <- expected$family_id
            expected_train$link_id <- expected$link_id
          }
          if (poisson_cv) expected_train$family_id <- 2L
          if (nbinom1_cv) expected_train$family_id <- 15L
          if (nbinom2_cv) expected_train$family_id <- 5L
          if (gamma_cv) expected_train$family_id <- 4L
          if (delta_cv || tweedie_cv) {
            expected_train$family_id <- expected$family_id
            expected_train$groups <- as.character(train_data[[unit]][expected_train$rows])
          }
          if (beta_cv) expected_train$family_id <- 7L
          if (truncated_poisson_cv) expected_train$family_id <- 10L
          if (truncated_nb2_cv) expected_train$family_id <- 11L
          if (student_cv) expected_train$family_id <- 9L
          if (ordinal_cv) {
            expected_train$family_id <- expected$family_id
            expected_train$categories <- stats::setNames(
              .lv_ordinal_training_categories(train_data[responses], ordinal_declared), expected_train$traits
            )
          }
          if (mixed_cv) {
            expected_train$family_ids <- unname(family_ids[expected_train$trait])
            expected_train$gamma_traits <- mixed_gamma_traits
            expected_train$groups <- as.character(train_data[[unit]][expected_train$rows])
            if (mixed_gaussian && !.lv_mixed_gaussian_replicated(expected_train)) {
              stop("Each ", mixed_label,
                   " training fold requires repeated observed responses for a Gaussian trait",
                   " within a unit to identify the residual SD.",
                   call. = FALSE)
            }
            if (free_diagonals) {
              .lv_check_observed_rank_diagonals(measured[training, , drop = FALSE], groups[training],
                                               train_kernel, terms$tip$common, paste(label, "training fold"))
            }
          }
        }
        result <- if (hurdle) {
          fit_candidate(configuration, train_data, expected_train, train_kernel,
                        occurrence = train_occurrence, original = train_hurdle_y)
        } else {
          fit_candidate(configuration, train_data, expected_train, train_kernel,
                        restart_fold = if (nb1_restarts || zinb2_restarts || delta_restart) unique(folds[!training]))
        }
        retry_default <- !isTRUE(result$converged) && !isTRUE(settings$optimizer_explicit) &&
          !length(settings$optArgs)
        retry_mixed_nb2 <- retry_default && length(mixed_nb2_traits) > 0L &&
          is.null(settings$start_from) && is.null(result$diagnostic) &&
          identical(result$fit$opt$convergence, 1L) &&
          grepl("singular convergence", result$fit$opt$message %||% "", fixed = TRUE) &&
          is.null(.lv_native_laplace_rank_diagnostic(result$fit, label))
        if (retry_default && (ordinal_cv || retry_mixed_nb2)) {
          retry <- dots
          retry$control$optimizer <- "optim"
          retry$control$optimizer_explicit <- TRUE
          retry$control$optArgs <- list(method = "BFGS", control = list(reltol = 1e-12, maxit = 500L))
          if (retry_mixed_nb2) retry$control$start_from <- result$fit
          restarted <- fit_candidate(configuration, train_data, expected_train, train_kernel, retry)
          if (!retry_mixed_nb2 || (isTRUE(restarted$converged) && is.null(restarted$diagnostic) &&
              is.finite(restarted$loglik) && restarted$loglik >= result$loglik - 1e-7)) {
            result <- restarted
          }
        }
        if (!isTRUE(result$converged)) stop("Training fit did not converge.", call. = FALSE)
        if (!is.null(result$diagnostic)) stop(result$diagnostic, call. = FALSE)
        if (hurdle) {
          .lv_hurdle_blocked_score(result$fit, hurdle_y, data[responses], training, groups, kernel)
        } else if (censored_poisson_cv) {
          .lv_censored_poisson_blocked_log_score(result, expected, training, kernel)
        } else if (binomial_cv && binomial_nonlogit) {
          .lv_count_blocked_log_score(result, responses, training, groups, kernel, count_label, trials,
                                      binomial_link = family$link)
        } else if (binomial_cv) {
          .lv_count_blocked_log_score(result, responses, training, groups, kernel, count_label, trials)
        } else if (named_count_cv) {
          .lv_count_blocked_log_score(result, data[responses], training, groups, kernel, count_label,
                                      named_counts = TRUE)
        } else if (count_cv) {
          count_responses <- data[responses]
          if (zi_count_cv || nbinom1_cv || truncated_cv) names(count_responses) <- expected$traits
          .lv_count_blocked_log_score(result, count_responses, training, groups, kernel, count_label)
        } else if (gamma_cv) {
          .lv_gamma_blocked_log_score(result, stats::setNames(data[responses], expected$traits),
                                      training, groups, kernel)
        } else if (delta_cv) {
          .lv_delta_blocked_log_score(result, stats::setNames(data[responses], expected$traits),
                                      training, groups, kernel, delta_gamma)
        } else if (tweedie_cv) {
          .lv_tweedie_blocked_log_score(result, stats::setNames(data[responses], expected$traits),
                                        training, groups, kernel)
        } else if (beta_cv) {
          .lv_beta_blocked_log_score(result, stats::setNames(data[responses], expected$traits),
                                     training, groups, kernel)
        } else if (student_cv) {
          .lv_student_blocked_log_score(result, stats::setNames(data[responses], expected$traits),
                                        training, groups, kernel)
        } else if (ordinal_cv) {
          .lv_ordinal_blocked_log_score(result, stats::setNames(data[responses], expected$traits),
                                        training, groups, kernel, expected_train$categories,
                                        probit = ordinal_probit)
        } else if (mixed_cv) {
          .lv_mixed_blocked_log_score(result, data[responses], training, groups, kernel, family_ids == 0L)
        } else {
          .lv_lognormal_blocked_log_score(result, data[responses], training, groups, kernel)
        }
      }
      refit <- function(configuration) {
        full <- if (hurdle) {
          .lv_check_observed_rank_diagonals(measured, groups, kernel, FALSE, label)
          fit_candidate(configuration, phy_kernel = kernel,
                        occurrence = .lv_hurdle_occurrence(hurdle_y, label, count = !hurdle_beta))
        } else {
          fit_candidate(configuration, phy_kernel = if (!named_count_cv) kernel)
        }
        if ((negative_binomial || binomial_cv || gamma_cv || delta_cv || tweedie_cv || beta_cv || student_cv ||
             ordinal_cv || mixed_cv ||
             truncated_cv || censored_poisson_cv || zi_count_cv || poisson_cv) &&
            (!is.finite(full$loglik) || !isTRUE(full$nobs == cells))) {
          stop("Full-data ", if (gamma_cv || delta_cv || tweedie_cv || beta_cv || student_cv || ordinal_cv ||
                                  mixed_cv || censored_poisson_cv) label else count_label,
               " refit did not return a comparable likelihood and observation count.",
               call. = FALSE)
        }
        full
      }
      # Each long row is one cell. Check trait support inside the fold audit.
      fold_measurements <- if (hurdle) {
        hurdle_measured
      } else if (censored_poisson_cv) {
        matrix(rowSums(measured) > 0L, ncol = 1L)
      } else measured
      selection <- .lv_select_blocked_grid(grid, folds, fold_measurements, score, refit, tie_atol, groups,
                                     audit_support = named_count_cv || hurdle || masked_censored || masked_counts || masked_gamma || masked_beta ||
                                       masked_lognormal || masked_mixed || masked_amounts || masked_ordinal ||
                                       masked_student_cv,
                                     cell_counts = if (hurdle) {
                                       list(positive = measured, zeros = hurdle_y == 0L, missing = !hurdle_measured)
                                     } else if (masked_binomial || masked_beta_binomial || masked_zib) {
                                       list(trials = trials, successes = responses)
                                     } else if (masked_amounts) {
                                       list(zeros = as.matrix(data[responses]) == 0)
                                     })
      if (nb1_restarts || zinb2_restarts || delta_restart) selection$restart_attempts <- restart_attempts
      return(selection)
    }
    score <- function(configuration, training) {
      train_data <- data
      train_data[!training, responses] <- NA
      result <- fit_candidate(configuration, train_data)
      if (!isTRUE(result$converged)) stop("Training fit did not converge.", call. = FALSE)
      .lv_blocked_log_score(result, data[responses], training, kernel, dots$known_sigma_eps)
    }
    return(.lv_select_blocked_grid(grid, folds, measured, score, fit_candidate, tie_atol,
                                   audit_support = !all(measured)))
  }
  if (!is.null(folds)) stop("Fold assignments require criterion = 'blocked_cv'.", call. = FALSE)
  result <- .lv_select_rank_grid(grid, fit_candidate, cells, sites, criterion, tie_atol)
  result$sample_size <- list(
    measured_cells = cells, observed_groups = sites,
    bic_basis = switch(criterion, bic = "measured_cells", bic_sites = "observed_groups", NULL)
  )
  result
}

.lv_blocked_kernel <- function(formula, terms, data, unit, dots, family = "gaussian") {
  lognormal <- identical(family, "lognormal")
  poisson <- identical(family, "poisson")
  zi_count <- family %in% c("zi_poisson", "zi_nbinom2")
  negative_binomial <- family %in% c("nbinom1", "nbinom2", "truncated_nbinom2")
  binomial <- family %in% c("binomial", "betabinomial", "zi_binomial")
  gamma <- family %in% c("Gamma", "exponential")
  beta <- family %in% c("Beta", "beta")
  student <- identical(family, "student")
  ordinal <- family %in% c("ordinal_probit", "ordinal_logit")
  censored_poisson <- identical(family, "censored_poisson")
  truncated_poisson <- identical(family, "truncated_poisson")
  replicated <- lognormal || zi_count || negative_binomial || binomial || gamma || beta || student || ordinal ||
    truncated_poisson || censored_poisson
  reject <- function() {
    if (replicated) {
      label <- switch(family, binomial = "Binomial", betabinomial = "Beta-binomial",
                      zi_binomial = "Zero-inflated binomial",
                      nbinom1 = "NB1", nbinom2 = "NB2", truncated_nbinom2 = "Zero-truncated NB2",
                      zi_poisson = "Zero-inflated Poisson", zi_nbinom2 = "Zero-inflated NB2",
                      Gamma = "Gamma", exponential = "Exponential", Beta = "Beta", beta = "Beta",
                      student = "Student-t", ordinal_probit = "Ordinal probit", ordinal_logit = "Ordinal logit",
                      censored_poisson = "Censored Poisson", truncated_poisson = "Zero-truncated Poisson",
                      "Lognormal")
      stop(paste(label, "blocked CV currently requires trait intercepts,",
                 "a fixed phylogenetic kernel, and phylo_latent(vcv = ...) plus latent()",
                 "at the same unit grouping."), call. = FALSE)
    }
    if (poisson) {
      stop(paste("Poisson blocked CV requires one row per unit, trait intercepts,",
                 "and phylo_latent(vcv = ...) plus latent() at the same unit grouping."),
           call. = FALSE)
    }
    stop(paste("Blocked CV currently requires one row per unit, trait intercepts, a fixed",
               "positive observation SD, and phylo_latent(vcv = ...) plus latent()."),
         call. = FALSE)
  }
  allowed <- c("cluster", "known_sigma_eps", "control", "missing", "silent")
  if (censored_poisson) allowed <- c(allowed, "trait")
  if ((!replicated && anyDuplicated(data[[unit]])) || !identical(dots$cluster, unit) ||
      !all(names(dots) %in% allowed)) reject()
  sigma <- dots$known_sigma_eps
  if (!replicated && !poisson &&
      (!is.numeric(sigma) || length(sigma) != 1L || !is.finite(sigma) || sigma <= 0)) reject()
  labels <- as.character(data[[unit]])
  if (replicated) labels <- unique(labels)
  trait <- if (censored_poisson) dots[["trait"]] %||% "trait" else "trait"
  K <- .lv_aligned_phy_tip_kernel(formula, terms, unit, labels, reject, trait,
                                 long = censored_poisson)
  if ((replicated || poisson) &&
      (!is.numeric(K) || any(!is.finite(K)) || !isSymmetric(unname(K), tol = 1e-12))) reject()
  K
}

.lv_aligned_phy_tip_kernel <- function(formula, terms, unit, labels, reject, trait = "trait",
                                       long = FALSE, intercepts_only = TRUE) {
  if (!identical(sort(names(terms)), c("phy", "tip"))) reject()
  phy <- terms$phy$matched
  tip <- terms$tip$matched
  group <- call("|", call("+", 0, as.name(trait)), as.name(unit))
  matrix_aliases <- !long && !intercepts_only
  phy_options <- c("species", "d", "vcv", "unique")
  if (matrix_aliases) phy_options <- c(phy_options, "A", "rho")
  phy_group <- identical(phy[["species"]], group) ||
    (matrix_aliases && identical(phy[["species"]], as.name(unit)))
  if (!phy_group || !identical(tip[["formula"]], group) ||
      !all(names(phy)[-1L] %in% phy_options) ||
      !all(names(tip)[-1L] %in% c("formula", "d", "unique", "common"))) reject()
  rhs <- list()
  .lv_map_terms(formula[[3L]], function(term) {
    rhs[[length(rhs) + 1L]] <<- term
    term
  })
  if (long) {
    if (length(rhs) != 4L || !any(vapply(rhs, identical, logical(1L), 0)) ||
        !any(vapply(rhs, identical, logical(1L), as.name(trait))) ||
        !terms$phy$unique || !terms$tip$unique || terms$tip$common) reject()
  } else if (intercepts_only && (length(rhs) != 3L || !any(vapply(rhs, identical, logical(1L), 1)))) {
    reject()
  }
  env <- environment(formula)
  K <- eval(phy[["vcv"]], env)
  if (matrix_aliases) {
    A <- eval(phy[["A"]], env)
    if (!is.null(K) && !is.null(A)) reject()
    K <- K %||% A
    if (is.matrix(K) && "rho" %in% names(phy)) {
      K <- .structured_rho_covariance(K, eval(phy[["rho"]], env))
    }
  }
  if (!is.matrix(K) || !all(labels %in% rownames(K)) || !all(labels %in% colnames(K))) reject()
  K[labels, labels, drop = FALSE]
}

.lv_blocked_log_density <- function(covariance, y) {
  U <- chol(covariance)
  z <- backsolve(U, y, transpose = TRUE)
  -(length(y) * log(2 * pi) + 2 * sum(log(diag(U))) + sum(z^2)) / 2
}

.lv_blocked_trait_means <- function(fit, observed, fitted_traits, ntraits) {
  beta <- fit$opt$par[names(fit$opt$par) == "b_fix"]
  means <- drop(fit$tmb_data$X_fix[observed, , drop = FALSE] %*% beta)
  vapply(seq_len(ntraits), function(j) {
    values <- unique(means[fitted_traits == j])
    if (length(values) != 1L) stop("Expected an intercept for each trait.", call. = FALSE)
    values
  }, numeric(1L))
}

.lv_crossed_gaussian_layout <- function(formula, terms, grid, data, unit, dots, columns, poisson = FALSE) {
  if (!all(columns %in% names(data))) {
    stop("Crossed-kernel rank selection needs both kernel grouping columns in data.", call. = FALSE)
  }
  pair <- data[unname(columns)]
  if (anyNA(pair) || anyDuplicated(pair) || anyDuplicated(data[[unit]]) ||
      !all(vapply(pair, function(x) is.factor(x) || is.character(x), logical(1L)))) {
    stop("Crossed-kernel rank selection needs complete factor or character groupings, unique units, and one row per source-group pair.",
         call. = FALSE)
  }
  crossing <- utils::combn(seq_along(pair), 2L, function(columns) {
    jointly <- unique(pair[columns])
    all(vapply(jointly, anyDuplicated, integer(1L)) > 0L)
  })
  if (!all(crossing)) {
    stop("Each pair of kernel groupings must cross in the supplied data.", call. = FALSE)
  }
  groups <- stats::setNames(lapply(pair, as.character), names(columns))
  for (i in names(terms)) {
    ranks <- if (identical(terms[[i]]$matched[[1L]], quote(kernel_indep))) {
      0L
    } else if (i %in% names(grid)) grid[[i]] else {
      eval(terms[[i]]$matched$d %||% 1L, environment(formula))
    }
    if (!isTRUE(all(ranks %in% 0:1)) || !isTRUE(terms[[i]]$unique) || terms[[i]]$common) {
      stop("Crossed-kernel rank selection supports ranks zero and one with trait-specific variances for both sources.",
           call. = FALSE)
    }
  }
  kernels <- .lv_named_blocked_kernels(formula, terms, grid, data, unit, dots, columns, poisson = poisson)
  list(kernels = kernels, groups = groups, columns = columns)
}

.lv_crossed_gaussian_folds <- function(folds, groups) {
  if (length(folds) != length(groups[[1L]]) || anyNA(folds) || length(unique(folds)) < 2L) {
    stop("Supply one nonmissing fold label per data row and at least two folds.", call. = FALSE)
  }
  held <- which(vapply(groups, function(x) {
    all(vapply(split(folds, x), function(fold) length(unique(fold)) == 1L, logical(1L)))
  }, logical(1L)))
  if (length(held) != 1L) {
    stop("Crossed-kernel blocked CV must hold out whole groups of exactly one source.",
         call. = FALSE)
  }
  held
}

.lv_validate_count_restarts <- function(enabled, nb1_restarts) {
  .lv_validate_nb1_restarts(nb1_restarts)
  if (!is.logical(enabled) || length(enabled) != 1L || is.na(enabled)) {
    stop("count_restarts must be TRUE or FALSE.", call. = FALSE)
  }
  if (enabled && nb1_restarts) {
    stop("Supply only one of count_restarts and nb1_restarts.", call. = FALSE)
  }
}

.lv_validate_delta_restarts <- function(enabled, count_restarts, nb1_restarts) {
  if (!is.logical(enabled) || length(enabled) != 1L || is.na(enabled)) {
    stop("delta_restarts must be TRUE or FALSE.", call. = FALSE)
  }
  if (enabled && (isTRUE(count_restarts) || isTRUE(nb1_restarts))) {
    stop("Supply only one of delta_restarts and the count restart options.", call. = FALSE)
  }
}

.lv_is_delta_gamma_family <- function(family) {
  inherits(family, "family") && isTRUE(family$delta) &&
    identical(family$family, c("binomial", "Gamma")) &&
    identical(family$type, "standard") && identical(family$link, c("logit", "log"))
}

# Training-only restart for a rank (1, 0) delta Gamma fold. The native fit is
# compared with two fits started from the lower-rank training fits (rank (0, 0)
# and rank (0, 1)), whose ordinary tier is converted into a phylogenetic
# loading and a smaller diagonal. An attempt wins only if it is eligible and its
# training likelihood is higher by more than 1e-8. Every attempt is recorded.
.lv_fit_delta_gamma_restarts <- function(fit_model, fit_rank, fit_args, expected, kernel) {
  budget <- list(iter.max = 250L, eval.max = 1000L)
  assess <- function(fit) {
    if (inherits(fit, "error")) {
      return(list(loglik = NA_real_, eligible = FALSE, message = conditionMessage(fit)))
    }
    tryCatch({
      .lv_check_rank_cells(fit, expected)
      ll <- stats::logLik(fit)
      diagnostic <- if (isTRUE(fit$opt$convergence == 0L)) {
        .lv_delta_rank_diagnostic(fit, expected, "Delta Gamma", gamma = TRUE)
      } else paste("Delta Gamma optimization did not converge.", fit$opt$message %||% "")
      comparable <- isTRUE(attr(ll, "at_maximum")) && identical(attr(ll, "engine"), "Laplace") &&
        identical(tolower(attr(ll, "estimator")), "ml")
      list(loglik = as.numeric(ll),
           eligible = isTRUE(fit$opt$convergence == 0L) && is.finite(ll) && comparable &&
             is.null(diagnostic),
           message = diagnostic %||% fit$opt$message)
    }, error = function(err) list(loglik = NA_real_, eligible = FALSE, message = conditionMessage(err)))
  }
  skipped <- function(message) {
    list(budget = budget, optimizer = "nlminb", started = FALSE, start_loglik = NA_real_,
         loglik = NA_real_, eligible = FALSE, message = message)
  }
  native <- tryCatch(fit_model(fit_args), error = identity)
  if (inherits(native, "error")) stop(native)
  attempts <- list(native = c(list(budget = NA_integer_, optimizer = "default", started = TRUE,
                                   start_loglik = NA_real_), assess(native)))
  best <- if (attempts$native$eligible) native
  chosen <- if (attempts$native$eligible) "native"
  best_ll <- if (attempts$native$eligible) attempts$native$loglik else -Inf
  labels <- c("transferred_0.7", "transferred_1")
  starts <- tryCatch(.lv_delta_gamma_transfer_starts(native, fit_rank, fit_args, expected, kernel),
                     error = function(err) list(message = conditionMessage(err)))
  if (!is.null(starts$message)) {
    for (label in labels) attempts[[label]] <- skipped(starts$message)
    return(list(fit = best, chosen_start = chosen, attempts = attempts))
  }
  start_objective <- function(x) {
    obj <- native$tmb_obj
    checkpoint <- .gllvmTMB_warm_restart_checkpoint(native, obj)
    on.exit(.gllvmTMB_restore_warm_restart_checkpoint(native, obj, checkpoint))
    -obj$fn(x)
  }
  for (label in labels) {
    theta <- starts[[label]]
    start_value <- tryCatch(start_objective(theta), error = function(err) NA_real_)
    if (!is.finite(start_value)) {
      attempts[[label]] <- skipped("Nonfinite transferred start or training likelihood.")
      next
    }
    initial <- native
    initial$opt$par <- theta
    args <- fit_args
    # Keep the selector's own controls (they retain the trait-specific diagonals).
    args$control <- utils::modifyList(fit_args$control, gllvmTMBcontrol(
      se = fit_args$control$se %||% TRUE, aghq = FALSE, n_init = 1L, svd_start = FALSE,
      start_from = initial, optimizer = "nlminb", optimizer_passes = 1L,
      optArgs = list(control = c(budget, list(sing.tol = 1e-14)))
    ))
    args$control$.internal_continuation <- FALSE
    candidate <- tryCatch(fit_model(args), error = identity)
    evidence <- assess(candidate)
    attempts[[label]] <- c(list(budget = budget, optimizer = "nlminb", started = TRUE,
                                start_loglik = start_value), evidence)
    if (evidence$eligible && evidence$loglik > best_ll + 1e-8) {
      best <- candidate
      best_ll <- evidence$loglik
      chosen <- label
    }
  }
  list(fit = best, chosen_start = chosen, attempts = attempts)
}

.lv_delta_gamma_transfer_starts <- function(native, fit_rank, fit_args, expected, kernel) {
  theta <- native$opt$par
  blocks <- split(seq_along(theta), names(theta))
  traits <- expected$traits
  p <- length(traits)
  required <- c("b_fix", "theta_rr_phy", "log_sd_phy_diag", "theta_diag_B", "log_phi_gamma_delta")
  if (isTRUE(native$use$phylo_indep) || !isTRUE(native$use$indep_B) ||
      !isTRUE(native$tmb_data$d_phy == 1L) || !setequal(names(blocks), required) ||
      !all(lengths(blocks[required]) == p)) {
    stop("Unexpected delta Gamma restart ranks or parameter layout.", call. = FALSE)
  }
  lower <- function(tip_rank) {
    fit <- fit_rank(list(phy = 0L, tip = tip_rank), fit_args)
    if (!isTRUE(attr(stats::logLik(fit), "at_maximum")) ||
        sum(fit$tmb_data$is_y_observed) != sum(native$tmb_data$is_y_observed)) {
      stop("A lower-rank training fit was not comparable.", call. = FALSE)
    }
    fit
  }
  diagonal <- lower(0L)
  tip_rank_one <- lower(1L)
  covariance <- function(fit, level) {
    extract_Sigma(fit, level = level, part = "total", link_residual = "none")$Sigma[traits, traits]
  }
  phy_variance <- diag(covariance(diagonal, "phy"))
  tip_covariance <- covariance(tip_rank_one, "unit")
  tip_factor <- unname(tip_rank_one$opt$par[names(tip_rank_one$opt$par) == "theta_rr_B"])
  if (length(tip_factor) != p || !all(is.finite(tip_factor))) {
    stop("The rank-one training fit returned no loading for every trait.", call. = FALSE)
  }
  off_diagonal <- row(tip_covariance) != col(tip_covariance)
  if (max(abs((tip_covariance - tcrossprod(tip_factor))[off_diagonal])) >= 1e-7) {
    stop("The rank-one training covariance is not a single loading.", call. = FALSE)
  }
  measured <- which(tip_rank_one$tmb_data$is_y_observed == 1L)
  beta <- .lv_blocked_trait_means(tip_rank_one, measured, tip_rank_one$tmb_data$trait_id[measured] + 1L, p)
  scale <- tip_rank_one$report$phi_gamma_delta
  kernel_diagonal <- mean(diag(kernel))
  if (!all(is.finite(phy_variance)) || any(phy_variance < 0) || !all(scale > 0) ||
      !is.finite(kernel_diagonal) || kernel_diagonal <= 0) {
    stop("The lower-rank training fits did not give a usable start.", call. = FALSE)
  }
  theta[blocks$b_fix] <- beta
  theta[blocks$log_sd_phy_diag] <- log(sqrt(pmax(phy_variance, 1e-4)))
  theta[blocks$log_phi_gamma_delta] <- log(scale)
  start <- function(fraction) {
    loading <- fraction * tip_factor / sqrt(kernel_diagonal)
    if (loading[1L] < 0) loading <- -loading
    out <- theta
    out[blocks$theta_rr_phy] <- loading
    out[blocks$theta_diag_B] <- log(sqrt(pmax(diag(tip_covariance) - kernel_diagonal * loading^2, 1e-4)))
    out
  }
  list(`transferred_0.7` = start(0.7), transferred_1 = start(1))
}

.lv_validate_nb1_restarts <- function(enabled) {
  if (!is.logical(enabled) || length(enabled) != 1L || is.na(enabled)) {
    stop("nb1_restarts must be TRUE or FALSE.", call. = FALSE)
  }
}

.lv_nb1_restart_budget <- function(control, attempts = 4L) {
  control <- control %||% gllvmTMBcontrol()
  args <- control$optArgs %||% list()
  named_subset <- function(x, allowed) {
    is.list(x) && (!length(x) || (!is.null(names(x)) && !anyNA(names(x)) &&
      !anyDuplicated(names(x)) && all(names(x) %in% allowed)))
  }
  if (!named_subset(args, "control")) {
    stop("Count restart optArgs must be empty or contain one named control list.", call. = FALSE)
  }
  limits <- if ("control" %in% names(args)) args[["control"]] else list()
  if (!named_subset(limits, c("iter.max", "eval.max"))) {
    stop("Count restart optimizer control must be a list with uniquely named limits.", call. = FALSE)
  }
  # A different optimiser, user starts, or other altered controls have a
  # different fitting policy and may evade the restart budget.
  baseline <- gllvmTMBcontrol(se = control$se)
  same <- setdiff(names(baseline), c("optArgs", "optimizer", "optimizer_explicit"))
  if (!identical(control[same], baseline[same]) ||
      !identical(control$optimizer, "nlminb")) {
    stop("Count kernel restarts require default fit controls except for se and nlminb iteration and evaluation limits.",
         call. = FALSE)
  }
  budget <- list(iter.max = limits$iter.max %||% 1500L, eval.max = limits$eval.max %||% 2000L)
  valid <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x) &&
    x >= attempts && x <= .Machine$integer.max && x == floor(x)
  if (!all(vapply(budget, valid, logical(1L)))) {
    stop("Count kernel restarts require whole iteration and evaluation limits of at least ",
         if (attempts == 4L) "four" else "three", ".",
         call. = FALSE)
  }
  lapply(budget, function(x) as.integer(x %/% attempts))
}

.lv_count_pca <- function(transformed, groups) {
  p <- ncol(transformed)
  groups <- as.character(groups)
  labels <- unique(groups)
  if (p < 2L || length(labels) < 3L) {
    return(list(message = "PCA requires at least three training groups and two traits."))
  }
  means <- vapply(labels, function(g) {
    colMeans(transformed[groups == g, , drop = FALSE], na.rm = TRUE)
  }, numeric(p))
  if (!all(is.finite(means))) {
    return(list(message = "Empty training group by trait cell."))
  }
  directions <- eigen(stats::cov(t(means)), symmetric = TRUE)
  threshold <- 64 * .Machine$double.eps * max(1, abs(directions$values[1L]))
  if (directions$values[2L] <= threshold ||
      any(abs(diff(directions$values)[seq_len(min(2L, p - 1L))]) <= threshold)) {
    return(list(message = "The training covariance has too few distinct principal directions."))
  }
  loadings <- .55 * directions$vectors[, 1:2, drop = FALSE]
  for (j in 1:2) {
    sign_index <- which(abs(loadings[, j]) > threshold)[1L]
    if (loadings[sign_index, j] < 0) loadings[, j] <- -loadings[, j]
  }
  list(loadings = loadings)
}

.lv_nb1_pca_starts <- function(fit, responses, groups, terms) {
  tmb <- fit$tmb_data
  traits <- levels(fit$data[[fit$trait_col]])
  p <- length(traits)
  transformed <- log(as.matrix(responses[traits]) + .5)
  pca <- .lv_count_pca(transformed, groups)
  if (!is.null(pca$message)) return(pca)
  loadings <- pca$loadings
  theta <- fit$opt$par
  blocks <- split(seq_along(theta), names(theta))
  sources <- as.character(fit$kernel_levels$name)
  observed <- as.logical(tmb$is_y_observed)
  if (length(sources) != 2L || anyDuplicated(sources) ||
      sum(observed) != sum(is.finite(transformed)) ||
      length(blocks$b_fix) != p || length(blocks$theta_rr_kernel) != 2L*p ||
      length(blocks$log_sd_kernel_diag) != 2L*p || length(blocks$log_phi_nbinom1) != p) {
    return(list(message = "Unexpected NB1 native parameter layout."))
  }
  theta[blocks$b_fix] <- qr.solve(tmb$X_fix[observed, , drop = FALSE],
                                 log(tmb$y[observed] + .5))
  theta[blocks$log_sd_kernel_diag] <- log(.4)
  theta[blocks$log_phi_nbinom1] <- 0
  # PCA starts are assigned in model-term order, using fit slots by name.
  order_fit <- match(terms, sources)
  if (length(order_fit) != 2L || anyNA(order_fit)) {
    return(list(message = "NB1 kernel slots did not match the two formula terms."))
  }
  start <- function(directions_in_order) {
    out <- theta
    out[blocks$theta_rr_kernel] <- as.numeric(loadings[, directions_in_order[order(order_fit)], drop = FALSE])
    out
  }
  list(PC12 = start(c(1L, 2L)), PC21 = start(c(2L, 1L)))
}

.lv_zinb2_restart_diagonal <- function(blocks) {
  intersect(c("theta_diag_B", "theta_diag_species", "log_sd_B_diag"), names(blocks))
}

.lv_check_zinb2_restart_layout <- function(fit, expected) {
  blocks <- split(seq_along(fit$opt$par), names(fit$opt$par))
  diagonal <- .lv_zinb2_restart_diagonal(blocks)
  required <- c("b_fix", "logit_zi", "log_phi_nbinom2", "theta_rr_phy", "log_sd_phy_diag", diagonal)
  if (!isTRUE(fit$tmb_data$d_phy == 1L) || !isTRUE(fit$use$indep_B) ||
      length(diagonal) != 1L || !setequal(names(blocks), required) ||
      !all(lengths(blocks[required]) == length(expected$traits))) {
    stop("Unexpected ZINB2 restart ranks or parameter layout.", call. = FALSE)
  }
}

.lv_zinb2_pca_starts <- function(fit, response, groups) {
  traits <- levels(fit$data[[fit$trait_col]])
  y <- as.matrix(response[traits])
  p <- ncol(y)
  pca <- .lv_count_pca(log(y + .5), groups)
  if (!is.null(pca$message)) return(pca)
  theta <- fit$opt$par
  blocks <- split(seq_along(theta), names(theta))
  diagonal <- .lv_zinb2_restart_diagonal(blocks)
  required <- c("b_fix", "logit_zi", "log_phi_nbinom2", "theta_rr_phy", "log_sd_phy_diag", diagonal)
  if (length(diagonal) != 1L || !setequal(names(blocks), required) ||
      !all(lengths(blocks[required]) == p) ||
      sum(as.logical(fit$tmb_data$is_y_observed)) != sum(!is.na(y))) {
    return(list(message = "Unexpected ZINB2 native parameter layout."))
  }
  initialization <- vapply(seq_len(p), function(j) {
    counts <- y[!is.na(y[, j]), j]
    positives <- counts[counts > 0]
    mu <- mean(positives)
    q0 <- 1 / (1 + mean(counts))
    zi <- min(max((mean(counts == 0) - q0) / max(1 - q0, 1e-6), .02), .8)
    size <- if (length(positives) < 2L) 1 else
      min(max(mu^2 / max(stats::var(positives) - mu, 1e-3 * mu), .2), 20)
    c(log(mu), stats::qlogis(zi), log(size))
  }, numeric(3L))
  theta[blocks$b_fix] <- initialization[1L, ]
  theta[blocks$logit_zi] <- initialization[2L, ]
  theta[blocks$log_phi_nbinom2] <- initialization[3L, ]
  theta[c(blocks$log_sd_phy_diag, blocks[[diagonal]])] <- log(.4)
  start <- function(j) {
    theta[blocks$theta_rr_phy] <- pca$loadings[, j]
    theta
  }
  list(PC1 = start(1L), PC2 = start(2L))
}

.lv_fit_two_kernel_nb1_restarts <- function(fit_model, fit_args, response, groups, expected, budget, terms, zinb2 = FALSE) {
  fit_at <- function(initial = NULL, theta = NULL) {
    args <- fit_args
    if (!is.null(initial)) initial$opt$par <- theta
    args$control <- gllvmTMBcontrol(
      se = fit_args$control$se %||% TRUE, aghq = FALSE, n_init = 1L, svd_start = FALSE,
      optimizer = "nlminb", start_from = initial,
      optArgs = list(control = c(budget, list(sing.tol = 1e-14)))
    )
    args$control$.internal_continuation <- FALSE
    if (!zinb2) return(tryCatch(fit_model(args), error = identity))
    args$control$optimizer_passes <- 1L
    warnings <- character()
    fit <- tryCatch(withCallingHandlers(fit_model(args), gllvmTMB_zi_nonconvergence = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    }), error = identity)
    attr(fit, "restart_warnings") <- warnings
    fit
  }
  skipped <- function(message) {
    list(budget = budget, optimizer = "nlminb", started = FALSE, loglik = NA_real_,
         iterations = NA_integer_, objective_evaluations = NA_integer_,
         eligible = FALSE, message = message)
  }
  receipt <- function(candidate) {
    iterations <- objective_evaluations <- NA_integer_
    evaluation <- tryCatch({
      if (inherits(candidate, "error")) stop(conditionMessage(candidate), call. = FALSE)
      history <- candidate$opt$pass_history
      # The native one-pass history expands nlminb's function and gradient
      # counts to two rows. eval.max limits the objective count, the first row.
      if (isTRUE(candidate$opt$passes_requested == 1L) && nrow(history) == 2L) {
        iterations <- history$iterations[1L]
        objective_evaluations <- history$evaluations[1L]
      }
      bounded <- is.finite(iterations) && iterations <= budget$iter.max &&
        is.finite(objective_evaluations) && objective_evaluations <= budget$eval.max
      if (!bounded) stop("Native nlminb counts are unavailable or exceed the attempt budget.", call. = FALSE)
      .lv_check_rank_cells(candidate, expected)
      ll <- stats::logLik(candidate)
      diagnostic <- if (zinb2) {
        .lv_check_zinb2_restart_layout(candidate, expected)
        .lv_zip_rank_diagnostic(candidate, expected, as.numeric(ll), nb2 = TRUE)
      } else {
        dispersion <- candidate$opt$par[names(candidate$opt$par) == "log_phi_nbinom1"]
        .lv_nb1_rank_diagnostic(candidate$report$phi_nbinom1, dispersion,
                               levels(candidate$data[[candidate$trait_col]])) %||%
          .lv_native_laplace_rank_diagnostic(candidate, "NB1")
      }
      comparable <- isTRUE(attr(ll, "at_maximum")) &&
        identical(tolower(attr(ll, "estimator")), "ml") && identical(attr(ll, "engine"), "Laplace")
      list(loglik = as.numeric(ll), eligible = isTRUE(candidate$opt$convergence == 0L) &&
             all(is.finite(candidate$opt$par)) && is.finite(ll) && comparable && is.null(diagnostic),
           message = diagnostic %||% candidate$opt$message)
    }, error = function(err) list(loglik = NA_real_, eligible = FALSE, message = conditionMessage(err)))
    if (zinb2) evaluation$warnings <- attr(candidate, "restart_warnings")
    c(list(budget = budget, optimizer = "nlminb", started = TRUE,
           iterations = iterations, objective_evaluations = objective_evaluations), evaluation)
  }

  native <- fit_at()
  attempts <- list(native = receipt(native))
  best <- if (attempts$native$eligible) native
  chosen <- if (attempts$native$eligible) "native"
  best_ll <- if (attempts$native$eligible) attempts$native$loglik else -Inf
  consider <- function(candidate, label) {
    evidence <- receipt(candidate)
    attempts[[label]] <<- evidence
    if (evidence$eligible && evidence$loglik > best_ll + 1e-8) {
      best <<- candidate
      best_ll <<- evidence$loglik
      chosen <<- label
    }
  }

  starts <- if (inherits(native, "error")) {
    list(message = "Native fit did not return a start template.")
  } else tryCatch(if (zinb2) .lv_zinb2_pca_starts(native, response, groups) else
                    .lv_nb1_pca_starts(native, response, groups, terms),
                  error = function(err) list(message = conditionMessage(err)))
  if (!is.null(starts$message)) {
    labels <- if (zinb2) c("PC1", "PC2") else c("PC12", "PC21", "variance_release")
    for (label in labels) {
      attempts[[label]] <- skipped(starts$message)
    }
  } else {
    objective <- function(fit, x) {
      obj <- fit$tmb_obj
      checkpoint <- .gllvmTMB_warm_restart_checkpoint(fit, obj)
      on.exit(.gllvmTMB_restore_warm_restart_checkpoint(fit, obj, checkpoint))
      tryCatch(obj$fn(x), error = function(err) Inf)
    }
    variance_start <- function(fit) {
      theta <- fit$opt$par
      near_zero <- which(names(theta) == "log_sd_kernel_diag" & theta < log(.05))
      if (!length(near_zero)) return(list(theta = NULL))
      endpoint <- objective(fit, theta)
      if (!is.finite(endpoint)) return(list(message = "Could not evaluate the training variance baseline."))
      proposals <- lapply(near_zero, function(i) {
        x <- theta
        x[i] <- log(.05)
        x
      })
      values <- vapply(proposals, function(x) objective(fit, x), numeric(1L))
      improving <- which(is.finite(values) & values < endpoint - 1e-8)
      list(theta = if (length(improving)) proposals[[improving[which.min(values[improving])]]])
    }
    for (label in names(starts)) {
      theta <- starts[[label]]
      if (!all(is.finite(theta)) || !is.finite(objective(native, theta))) {
        attempts[[label]] <- skipped("Nonfinite PCA start or training likelihood.")
      } else {
        consider(fit_at(native, theta), label)
      }
    }
    if (zinb2) return(list(fit = best, chosen_start = chosen, attempts = attempts))
    attempts$variance_release <- skipped("No eligible training fit to check for a variance release.")
    if (!is.null(best)) {
      release <- variance_start(best)
      if (!is.null(release$theta)) {
        consider(fit_at(best, release$theta), "variance_release")
        release_check <- if (identical(chosen, "variance_release")) variance_start(best) else release
        if (!is.null(release_check$theta) || !is.null(release_check$message)) {
          attempts$variance_release$eligible <- FALSE
          attempts$variance_release$message <- paste(attempts$variance_release$message,
            release_check$message %||% "An improving training variance probe remains unresolved.")
          best <- chosen <- NULL
        }
      } else if (!is.null(release$message)) {
        attempts$variance_release <- skipped(release$message)
        best <- chosen <- NULL
      } else {
        attempts$variance_release <- skipped("No single variance release improved the training likelihood.")
      }
    }
  }
  list(fit = best, chosen_start = chosen, attempts = attempts)
}

.lv_fit_two_kernel_gaussian_restarts <- function(fit_model, fit_args, response, ranks, refit) {
  p <- ncol(response)
  fit_at <- function(iterations, initial = NULL) {
    args <- fit_args
    args$control <- gllvmTMBcontrol(
      se = fit_args$control$se %||% TRUE, aghq = FALSE, n_init = 1L, svd_start = FALSE,
      optimizer = "nlminb", start_from = initial,
      optArgs = list(control = list(iter.max = iterations, eval.max = 4L * iterations,
                                     sing.tol = 1e-14))
    )
    args$control$.internal_continuation <- FALSE
    if (refit && !is.null(initial)) {
      args$control$optimizer <- "optim"
      args$control$optArgs <- list(method = "BFGS",
        control = list(maxit = iterations, reltol = 1e-13))
    }
    tryCatch(fit_model(args), error = identity)
  }
  pack <- function(rank, scale) {
    loadings <- matrix(.05, p, rank)
    loadings[upper.tri(loadings)] <- 0
    diag(loadings) <- .5
    c(diag(loadings), loadings[lower.tri(loadings)]) * scale
  }
  primary <- fit_at(210L)
  template <- if (inherits(primary, "error")) fit_at(0L) else primary
  restart <- function(scale) {
    if (inherits(template, "error")) return(NULL)
    initial <- template
    theta <- initial$opt$par
    parameter_names <- names(theta)
    theta[parameter_names == "b_fix"] <- colMeans(response, na.rm = TRUE)
    theta[parameter_names == "theta_rr_kernel"] <-
      c(pack(ranks[[1L]], scale), pack(ranks[[2L]], 1 / scale))
    if ("psi_kernel_variance" %in% parameter_names) {
      theta[parameter_names == "psi_kernel_variance"] <- .25^2
    } else {
      theta[parameter_names == "log_sd_kernel_diag"] <- log(.25)
    }
    initial$opt$par <- theta
    fit_at(145L, initial)
  }
  fits <- list(primary = primary, first_source_smaller = restart(.5),
               first_source_larger = restart(2))
  receipts <- lapply(seq_along(fits), function(i) {
    fit <- fits[[i]]
    budget <- c(210L, 145L, 145L)[[i]]
    optimizer <- if (refit && i != 1L) "BFGS" else "nlminb"
    if (is.null(fit)) {
      return(list(budget = budget, optimizer = optimizer, started = FALSE, loglik = NA_real_,
                  eligible = FALSE, message = conditionMessage(template)))
    }
    if (inherits(fit, "error")) {
      return(list(budget = budget, optimizer = optimizer, started = TRUE, loglik = NA_real_,
                  eligible = FALSE, message = conditionMessage(fit)))
    }
    diagnostic <- .lv_native_laplace_rank_diagnostic(fit, "Gaussian kernel restart")
    loglik <- as.numeric(stats::logLik(fit))
    list(budget = budget, optimizer = optimizer, started = TRUE, loglik = loglik,
         eligible = isTRUE(fit$opt$convergence == 0L) && is.finite(loglik) && is.null(diagnostic),
         message = diagnostic %||% fit$opt$message)
  })
  names(receipts) <- names(fits)
  eligible <- Filter(function(receipt) receipt$eligible, receipts)
  if (!length(eligible)) return(list(fit = NULL, chosen_start = NULL, attempts = receipts))
  winner <- names(eligible)[[which.max(vapply(eligible, function(x) x$loglik, numeric(1L)))]]
  list(fit = fits[[winner]], chosen_start = winner, attempts = receipts)
}

.lv_named_blocked_kernels <- function(formula, terms, grid, data, unit, dots,
                                      crossed_columns = NULL, poisson = FALSE, grouped_counts = FALSE,
                                      grouped_count_family = if (poisson) "Poisson" else "NB2",
                                      grouped_gaussian = FALSE, kernel_jitter = 1e-8) {
  grouped <- grouped_counts || grouped_gaussian
  reject <- function() {
    if (grouped) {
      family <- if (grouped_gaussian) "Gaussian" else grouped_count_family
      stop(paste("Named-kernel", family, "blocked CV requires exactly two fixed named kernel terms",
                 "at the same unit grouping, trait intercepts, and ranks zero or one",
                 "with trait-specific variances."), call. = FALSE)
    }
    if (poisson && !is.null(crossed_columns)) {
      stop(paste("Crossed count rank selection requires distinct fixed named kernels, trait intercepts,",
                 "and ranks zero or one with trait-specific variances.",
                 "Omit cluster and supply a separate unit column."), call. = FALSE)
    }
    if (poisson) {
      stop(paste("Named-kernel Poisson blocked CV requires exactly two fixed kernel_latent() terms",
                 "at the same unit grouping, one row per unit, trait intercepts,",
                 "and ranks zero or one with trait-specific variances."), call. = FALSE)
    }
    if (is.null(crossed_columns)) {
      stop(paste("Named-kernel Gaussian blocked CV requires exactly two fixed kernel_latent() terms",
                 "at the same unit grouping, one row per unit, trait intercepts, and a fixed positive observation SD."),
           call. = FALSE)
    }
    stop(paste("Crossed-kernel rank selection requires exactly two named fixed kernel sources",
               "on separate grouping columns, trait intercepts, and a fixed positive observation SD.",
               "Omit cluster and supply a separate unit column."), call. = FALSE)
  }
  sigma <- dots$known_sigma_eps
  grouping_ok <- if (is.null(crossed_columns)) identical(dots$cluster %||% unit, unit) else {
    is.null(dots$cluster) && !unit %in% crossed_columns
  }
  sigma_ok <- if (poisson || grouped_counts) {
    is.null(sigma)
  } else {
    (grouped_gaussian && is.null(sigma)) ||
      (is.numeric(sigma) && length(sigma) == 1L && is.null(dim(sigma)) && is.finite(sigma) && sigma > 0)
  }
  if ((length(terms) != 2L && !(poisson && !is.null(crossed_columns) && length(terms) >= 2L)) ||
      (!grouped && anyDuplicated(data[[unit]])) || !grouping_ok || !sigma_ok ||
      !all(names(dots) %in% c("cluster", "known_sigma_eps", "control", "missing", "silent"))) reject()
  rhs <- list()
  .lv_map_terms(formula[[3L]], function(term) {
    if (!identical(term, 1)) rhs[[length(rhs) + 1L]] <<- term
    term
  })
  if (!identical(rhs, unname(lapply(terms, function(term) term$original)))) reject()

  unit_labels <- as.character(data[[unit]])
  env <- environment(formula)
  kernels <- lapply(names(terms), function(name) {
    term <- terms[[name]]$matched
    column <- if (is.null(crossed_columns)) unit else crossed_columns[[name]]
    diagonal <- (grouped || !is.null(crossed_columns)) && identical(term[[1L]], quote(kernel_indep))
    if ((!diagonal && !identical(term[[1L]], quote(kernel_latent))) ||
        !identical(term$unit, as.name(column)) ||
        ("rho" %in% names(term) && !isTRUE(eval(term$rho, env) == 1))) reject()
    if ((poisson || grouped) && (!terms[[name]]$unique || any(grid[[name]] > 1L))) reject()
    if (grouped && terms[[name]]$common) reject()
    # Candidate ranks have already been checked by .lv_rank_grid() and a
    # candidate zero is rewritten to kernel_indep(). Fixed latent terms
    # retain their native positive-rank constraint.
    if (!diagonal && !name %in% names(grid)) {
      rank <- eval(term$d %||% 1L, env)
      if (!is.numeric(rank) || length(rank) != 1L || !is.finite(rank) ||
          rank < 1L || rank != floor(rank)) {
        stop("A fixed kernel_latent() rank must be a positive integer.", call. = FALSE)
      }
      if ((poisson || grouped) && rank != 1L) reject()
    }

    labels <- as.character(data[[column]])
    levels <- unique(labels)
    K <- eval(term$K, env)
    if (!is.matrix(K) || !is.numeric(K) || nrow(K) != ncol(K) || any(!is.finite(K)) ||
        anyDuplicated(rownames(K)) || anyDuplicated(colnames(K)) ||
        !all(levels %in% rownames(K)) || !all(levels %in% colnames(K))) reject()
    K <- K[levels, levels, drop = FALSE]
    if (max(abs(K - t(K))) > 1e-8) reject()
    K <- (K + t(K)) / 2
    # Mirror the covariance factored by the native kernel path.
    diag(K) <- diag(K) + kernel_jitter
    if (grouped) return(K)
    K <- K[labels, labels, drop = FALSE]
    dimnames(K) <- list(unit_labels, unit_labels)
    K
  })
  stats::setNames(kernels, names(terms))
}

.lv_named_blocked_distribution <- function(result, responses, training, kernels, sigma,
                                           crossed = NULL, groups = NULL, nbinom1 = FALSE, nbinom2 = FALSE, trials = NULL) {
  if (!is.null(groups)) {
    fit <- result$fit
    fitted_sd <- as.numeric(fit$report$sigma_eps)
    if (length(fitted_sd) != 1L || !is.finite(fitted_sd) || fitted_sd <= 0 ||
        any(fit$tmb_data$family_id_vec != 0L | fit$tmb_data$link_id_vec != 0L) ||
        (!is.null(sigma) && !isTRUE(all.equal(fitted_sd, sigma, tolerance = 1e-12)))) {
      stop("Training fit did not use the requested Gaussian observation SD.", call. = FALSE)
    }
    distribution <- .lv_named_group_distribution(fit, responses, training, groups, kernels,
                                                   "Gaussian", fitted_sd)
    train <- distribution$train_cells
    centered <- distribution$y - distribution$mean
    likelihood <- .lv_blocked_log_density(distribution$covariance[train, train, drop = FALSE], centered[train])
    if (result$nobs != sum(train) || !is.finite(result$loglik) ||
        !is.finite(likelihood) || abs(result$loglik - likelihood) > 1e-6) {
      stop("Training fit and joint predictive model have different Gaussian likelihoods.", call. = FALSE)
    }
    return(list(covariance = distribution$covariance, centered = centered, train_cells = train))
  }
  is_non_gaussian <- is.null(sigma)
  beta_binomial <- !is.null(trials)
  fit <- result$fit
  cells <- which(!is.na(responses), arr.ind = TRUE)
  unit <- cells[, 1L]
  trait <- cells[, 2L]
  train <- training[unit]
  tmb <- fit$tmb_data
  observed <- which(tmb$is_y_observed == 1L)
  group_names <- rownames(kernels[[1L]])
  trait_names <- colnames(responses)
  fitted_traits <- levels(fit$data[[fit$trait_col]])
  fitted_groups <- if (is.null(crossed)) levels(fit$data[[fit$species_col]]) else {
    levels(fit$data[[fit$unit_col]])
  }
  fitted_index <- if (is.null(crossed)) tmb$kernel_group_id else tmb$site_id
  fitted_cells <- cbind(match(fitted_groups[fitted_index[observed] + 1L], group_names),
                        match(fitted_traits[tmb$trait_id[observed] + 1L], trait_names))
  cell_id <- function(x) as.integer(x[, 1L] + nrow(responses) * (x[, 2L] - 1L))
  if (!isTRUE(result$nobs == sum(train)) || !all(fitted_groups %in% group_names[training]) ||
      !identical(sort(cell_id(fitted_cells)), sort(cell_id(cells[train, , drop = FALSE]))) ||
      !identical(as.numeric(tmb$y[observed]), as.numeric(responses[fitted_cells]))) {
    stop("Training response mask did not match the intended fold.", call. = FALSE)
  }
  if (!setequal(names(fit$kernel_matrices), names(kernels)) ||
      (!is_non_gaussian && !isTRUE(all.equal(as.numeric(fit$report$sigma_eps), sigma, tolerance = 1e-12)))) {
    stop("Training fit did not use the expected named kernels and observation SD.", call. = FALSE)
  }
  count_family_id <- if (beta_binomial) 8L else if (nbinom1) 15L else if (nbinom2) 5L else 2L
  if (is_non_gaussian && (any(tmb$family_id_vec != count_family_id | tmb$link_id_vec != 0L) ||
      "log_sigma_eps" %in% names(fit$opt$par))) {
    stop("Named-kernel count scores require the expected likelihood and no observation SD.", call. = FALSE)
  }
  if (beta_binomial && !identical(as.numeric(tmb$n_trials[observed]), as.numeric(trials[fitted_cells]))) {
    stop("Training trial counts did not match the intended fold.", call. = FALSE)
  }
  means <- .lv_blocked_trait_means(fit, observed, fitted_cells[, 2L], length(trait_names))
  covariance <- diag((sigma %||% 0)^2, length(unit))
  if (!is.null(crossed)) {
    registry <- fit$kernel_levels
    tier_groups <- unname(crossed$columns[registry$name])
    if (anyNA(tier_groups) || !identical(as.character(registry$group), tier_groups) ||
        length(tmb$kernel_levels_by_tier) != length(kernels) ||
        length(tmb$kernel_group_id) != length(tmb$site_id) * length(kernels)) {
      stop("Training fit did not retain both crossed source mappings.", call. = FALSE)
    }
    source_index <- matrix(tmb$kernel_group_id + 1L, ncol = length(kernels))
  }
  for (name in names(kernels)) {
    K <- kernels[[name]]
    fitted_K <- fit$kernel_matrices[[name]]
    diag(fitted_K) <- diag(fitted_K) + 1e-8
    native_order <- if (is.null(crossed)) fitted_groups else {
      source <- match(name, registry$name)
      labels <- rownames(fitted_K)
      groups <- crossed$groups[[name]]
      if (!identical(tmb$kernel_levels_by_tier[[source]], length(labels)) ||
          anyNA(match(labels, groups)) ||
          !identical(unname(labels[source_index[observed, source]]), unname(groups[fitted_cells[, 1L]]))) {
        stop("Training fit did not retain the expected group map for ", name, ".", call. = FALSE)
      }
      group_names[match(labels, groups)]
    }
    if (!identical(as.numeric(fitted_K), as.numeric(K[native_order, native_order]))) {
      stop("Training kernel did not match the supplied kernel for ", name, ".", call. = FALSE)
    }
    # Count link-scale reporting variance is outside the latent covariance.
    B <- extract_Sigma(fit, level = name, part = "total",
                       link_residual = if (is_non_gaussian) "none" else "auto")$Sigma[trait_names, trait_names]
    covariance <- covariance + K[unit, unit] * B[trait, trait]
  }
  y <- responses[cells]
  mean <- means[trait]
  centered <- y - mean
  train_cov <- covariance[train, train, drop = FALSE]
  sizes <- if (nbinom2) fit$report$phi_nbinom2[match(trait_names, fitted_traits)][trait] else NULL
  dispersion <- if (nbinom1) fit$report$phi_nbinom1[match(trait_names, fitted_traits)][trait] else NULL
  cell_trials <- if (beta_binomial) trials[cells] else NULL
  precision <- if (beta_binomial) fit$report$phi_betabinom[match(trait_names, fitted_traits)][trait] else NULL
  train_ll <- if (beta_binomial) {
    .lv_betabinomial_laplace(y[train], cell_trials[train], mean[train], train_cov, precision[train])
  } else if (nbinom1) {
    .lv_nb1_laplace(y[train], mean[train], train_cov, dispersion[train])
  } else if (is_non_gaussian) {
    .lv_count_laplace(y[train], mean[train], train_cov, size = sizes[train])
  } else {
    .lv_blocked_log_density(train_cov, centered[train])
  }
  if (!is.finite(result$loglik) || !is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    family <- if (beta_binomial) "Beta-binomial" else if (nbinom1) "NB1" else if (nbinom2) "NB2" else if (is_non_gaussian) "Poisson" else "Gaussian"
    stop("Training fit and joint predictive model have different ", family, " likelihoods.", call. = FALSE)
  }
  list(covariance = covariance, centered = centered, train_cells = train,
       y = y, mean = mean, sizes = sizes, train_loglik = train_ll, trials = cell_trials, precision = precision,
       dispersion = dispersion)
}

.lv_blocked_log_score <- function(result, responses, training, kernel, sigma) {
  fit <- result$fit
  units_and_traits <- which(!is.na(as.matrix(responses)), arr.ind = TRUE)
  unit <- units_and_traits[, 1L]
  trait <- units_and_traits[, 2L]
  train_cells <- training[unit]
  traits <- names(responses)
  phy <- extract_Sigma(fit, level = "phy", part = "total")$Sigma[traits, traits]
  tip <- extract_Sigma(fit, level = "unit", part = "total")$Sigma[traits, traits]
  tmb <- fit$tmb_data
  observed <- which(tmb$is_y_observed == 1L)
  unit_names <- levels(fit$data[[fit$species_col]])
  trait_names <- levels(fit$data[[fit$trait_col]])
  fitted_cells <- cbind(
    match(unit_names[tmb$species_id[observed] + 1L], rownames(kernel)),
    match(trait_names[tmb$trait_id[observed] + 1L], traits)
  )
  expected <- units_and_traits[train_cells, , drop = FALSE]
  cell_id <- function(x) as.integer(x[, 1L] + nrow(responses) * (x[, 2L] - 1L))
  if (!identical(sort(cell_id(fitted_cells)), sort(cell_id(expected))) ||
      !isTRUE(all.equal(tmb$y[observed], unname(as.matrix(responses)[fitted_cells]), tolerance = 1e-12))) {
    stop("Training response mask did not match the intended fold.", call. = FALSE)
  }
  trait_means <- .lv_blocked_trait_means(fit, observed, fitted_cells[, 2L], length(traits))
  covariance <- kernel[unit, unit] * phy[trait, trait] +
    outer(unit, unit, "==") * tip[trait, trait]
  diag(covariance) <- diag(covariance) + sigma^2
  centered <- as.matrix(responses)[units_and_traits] - trait_means[trait]
  train_ll <- .lv_blocked_log_density(covariance[train_cells, train_cells], centered[train_cells])
  if (abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different likelihoods.", call. = FALSE)
  }
  .lv_blocked_log_density(covariance, centered) - train_ll
}

.lv_blocked_group_distribution <- function(fit, responses, training, groups, kernel) {
  tmb <- fit$tmb_data
  observed <- which(tmb$is_y_observed == 1L)
  fitted_groups <- levels(fit$data[[fit$species_col]])
  source_rows <- fit$traits_meta$source_row[observed]
  if (!all(fitted_groups %in% groups[training]) ||
      !identical(fitted_groups[tmb$species_id[observed] + 1L], groups[training][source_rows])) {
    stop("Training groups did not match the intended fold.", call. = FALSE)
  }

  values <- as.matrix(responses)
  observed_cells <- which(!is.na(values), arr.ind = TRUE)
  rows <- observed_cells[, 1L]
  trait <- observed_cells[, 2L]
  train_cells <- training[rows]
  geometry <- .lv_blocked_group_geometry(fit, groups[rows], trait, colnames(responses), kernel)
  list(y = values[observed_cells], mean = geometry$mean,
       covariance = geometry$covariance, train_cells = train_cells,
       trait = trait, group = groups[rows])
}

.lv_blocked_group_geometry <- function(fit, group, trait, trait_names, kernel) {
  tmb <- fit$tmb_data
  fitted_groups <- levels(fit$data[[fit$species_col]])
  precision <- as.matrix(tmb$Ainv_phy_rr %||% numeric())
  train_kernel <- kernel[fitted_groups, fitted_groups, drop = FALSE]
  if (!identical(dim(precision), dim(train_kernel))) {
    stop("Training fit did not return the phylogenetic group precision.", call. = FALSE)
  }
  delta <- solve(precision) - train_kernel
  ridge <- mean(diag(delta))
  if (any(!is.finite(delta)) || ridge < -1e-12 ||
      max(abs(delta - diag(ridge, nrow(delta)))) > 1e-12) {
    stop("Training phylogenetic kernel did not match the supplied kernel plus a group diagonal ridge.",
         call. = FALSE)
  }
  diag(kernel) <- diag(kernel) + ridge

  observed <- which(tmb$is_y_observed == 1L)
  fitted_traits <- match(levels(fit$data[[fit$trait_col]])[tmb$trait_id[observed] + 1L], trait_names)
  trait_means <- .lv_blocked_trait_means(fit, observed, fitted_traits, length(trait_names))
  source_cov <- function(level) {
    extract_Sigma(fit, level = level, part = "total", link_residual = "none")$Sigma[trait_names, trait_names]
  }
  phy <- source_cov("phy")
  tip <- source_cov("unit")
  covariance <- kernel[group, group] * phy[trait, trait] +
    outer(group, group, "==") * tip[trait, trait]
  list(mean = trait_means[trait], covariance = covariance)
}

.lv_lognormal_blocked_log_score <- function(result, responses, training, groups, kernel) {
  distribution <- .lv_blocked_group_distribution(result$fit, responses, training, groups, kernel)
  covariance <- distribution$covariance
  diag(covariance) <- diag(covariance) + as.numeric(result$fit$report$sigma_eps)^2
  train_cells <- distribution$train_cells
  log_response <- log(distribution$y)
  centered <- log_response - distribution$mean
  train_ll <- .lv_blocked_log_density(covariance[train_cells, train_cells, drop = FALSE],
                                     centered[train_cells]) - sum(log_response[train_cells])
  if (!isTRUE(result$nobs == sum(train_cells)) || !is.finite(train_ll) ||
      !is.finite(result$loglik) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different original-scale likelihoods.",
         call. = FALSE)
  }
  .lv_blocked_log_density(covariance, centered) - sum(log_response) - train_ll
}

.lv_poisson_laplace <- function(y, mean, covariance) {
  .lv_count_laplace(y, mean, covariance)
}

.lv_nb2_cell_terms <- function(y, eta, size, log_size) {
  p <- stats::plogis(eta - log_size)
  q <- stats::plogis(log_size - eta)
  # Observed curvature depends on the realized count.
  list(density = stats::dnbinom(y, size = size, mu = exp(eta), log = TRUE),
       score = y * q - size * p, curvature = (y + size) * p * q)
}

.lv_count_laplace <- function(y, mean, covariance, size = NULL, trials = NULL,
                              truncated = FALSE) {
  n <- length(y)
  nbinom2 <- !is.null(size)
  binomial <- !is.null(trials)
  label <- if (truncated) {
    "Zero-truncated Poisson"
  } else if (binomial) "Binomial" else if (nbinom2) "NB2" else "Poisson"
  minimum <- if (truncated) 1L else 0L
  if (length(mean) != n || any(!is.finite(y) | y < minimum | y != floor(y))) {
    stop("Invalid counts or means for the joint ", label, " score.", call. = FALSE)
  }
  if (nbinom2 && (length(size) != n || any(!is.finite(size) | size <= 0))) {
    stop("The joint NB2 score requires a finite positive size for every cell.", call. = FALSE)
  }
  # The response parser distinguishes one-trial columns from grouped trial pairs.
  if (binomial && (nbinom2 || length(trials) != n ||
      any(!is.finite(trials) | trials < 1 | trials > 2^53 | trials != floor(trials) | y > trials))) {
    stop("The joint Binomial score requires valid success and trial counts for every cell.", call. = FALSE)
  }
  if (binomial) {
    failures <- trials - y
    normalizer <- lchoose(trials, y)
  } else if (nbinom2) {
    log_size <- log(size)
  } else {
    normalizer <- lgamma(y + 1)
  }
  log_kernel <- function(eta) {
    if (binomial) {
      if (any(!is.finite(eta))) return(list(loglik = -Inf))
      log_p <- stats::plogis(eta, log.p = TRUE)
      log_q <- stats::plogis(-eta, log.p = TRUE)
      p <- exp(log_p)
      q <- exp(log_q)
      ll <- sum(normalizer + y * log_p + failures * log_q)
      score <- y * q - failures * p
      curvature <- trials * p * q
    } else if (nbinom2) {
      if (any(!is.finite(exp(eta)))) return(list(loglik = -Inf))
      terms <- .lv_nb2_cell_terms(y, eta, size, log_size)
      ll <- sum(terms$density)
      score <- terms$score
      curvature <- terms$curvature
    } else if (truncated) {
      rate <- exp(eta)
      if (any(!is.finite(eta) | !is.finite(rate))) return(list(loglik = -Inf))
      small <- rate < 0.01
      x <- rate[small]
      x2 <- x^2
      # Expand the truncated log normalizer, mean minus one, and variance
      # to avoid cancellation at the zero-rate limit, including when y = 1.
      log_mass <- excess_mean <- curvature <- numeric(n)
      log_mass[small] <- (y[small] - 1) * eta[small] - normalizer[small] -
        x / 2 - x2 * (1 / 24 - x2 / 2880)
      excess_mean[small] <- x / 2 + x2 * (1 / 12 - x2 / 720)
      curvature[small] <- x / 2 + x2 * (1 / 6 - x2 / 180)
      x <- rate[!small]
      positive <- -expm1(-x)
      truncated_mean <- x / positive
      log_mass[!small] <- stats::dpois(y[!small], x, log = TRUE) - log(positive)
      excess_mean[!small] <- truncated_mean - 1
      curvature[!small] <- truncated_mean * (1 - exp(-x) * truncated_mean)
      ll <- sum(log_mass)
      score <- (y - 1) - excess_mean
    } else {
      rate <- exp(eta)
      ll <- sum(y * eta - rate - normalizer)
      score <- y - rate
      curvature <- rate
    }
    list(loglik = ll, score = score, curvature = curvature)
  }
  .lv_joint_laplace(mean, covariance, label, log_kernel)
}

.lv_truncnb2_laplace <- function(y, mean, covariance, size) {
  n <- length(y)
  if (length(mean) != n || any(!is.finite(y) | y < 1 | y > 2^53 | y != floor(y))) {
    stop("Invalid counts or means for the joint Zero-truncated NB2 score.", call. = FALSE)
  }
  if (length(size) != n || any(!is.finite(size) | size <= 0)) {
    stop("The joint Zero-truncated NB2 score requires a finite positive size for every cell.", call. = FALSE)
  }
  log_size <- log(size)
  extra <- y - 1
  log_coefficient <- numeric(n)
  above_one <- extra > 0
  log_coefficient[above_one] <- -lbeta(size[above_one] + 1, y[above_one]) -
    log(y[above_one]) - log(size[above_one] + y[above_one])
  kernel <- function(eta) {
    if (any(!is.finite(eta))) return(list(loglik = -Inf))
    rate <- exp(eta)
    if (any(!is.finite(rate))) return(list(loglik = -Inf))
    log_q <- stats::plogis(eta - log_size, log.p = TRUE)
    q <- exp(log_q)
    log_p <- stats::plogis(log_size - eta, log.p = TRUE)
    p <- exp(log_p)
    x <- -size * log_p
    dx <- size * q
    small <- x < 1e-4 & q < 1e-4
    regular <- !small
    log_mass <- score <- curvature <- numeric(n)
    positive <- -expm1(-x[regular])
    adjustment <- dx[regular] * (exp(-x[regular]) / positive)
    log_mass[regular] <- stats::dnbinom(y[regular], size = size[regular], mu = rate[regular], log = TRUE) -
      log(positive)
    score[regular] <- y[regular] * p[regular] - dx[regular] - adjustment
    curvature[regular] <- (y[regular] * q[regular] + dx[regular] + adjustment) * p[regular] -
      adjustment * (dx[regular] / positive)

    # At small rates, expand the count-independent terms after cancelling
    # the leading first-success mass against the positive-count normalizer.
    s <- q[small] / p[small]
    x <- x[small]
    dx <- dx[small]
    extra_term <- extra[small] * p[small]
    log_mass[small] <- log_coefficient[small] + extra[small] * log_q[small] -
      s / 2 + 7 * s^2 / 24 - x / 2 - x^2 / 24
    score[small] <- extra_term - s / 2 + 7 * s^2 / 12 - (1 / 2 + x / 12) * dx
    curvature[small] <- extra_term * q[small] + s / 2 - 7 * s^2 / 6 +
      (1 / 2 + x / 12) * dx * p[small] + dx^2 / 12
    list(loglik = sum(log_mass), score = score, curvature = curvature)
  }
  .lv_joint_laplace(mean, covariance, "Zero-truncated NB2", kernel, signed_curvature = TRUE)
}

.lv_nb1_laplace <- function(y, mean, covariance, dispersion) {
  n <- length(y)
  if (length(mean) != n || any(!is.finite(y) | y < 0 | y != floor(y))) {
    stop("Invalid counts or means for the joint NB1 score.", call. = FALSE)
  }
  if (length(dispersion) != n || any(!is.finite(dispersion) | dispersion <= 0)) {
    stop("The joint NB1 score requires a finite positive dispersion for every cell.", call. = FALSE)
  }
  log_dispersion <- log(dispersion)
  log_one_plus_dispersion <- log1p(dispersion)
  positive <- y > 0
  log_kernel <- function(eta) {
    rate <- exp(eta)
    log_size <- eta - log_dispersion
    size <- exp(log_size)
    if (any(!is.finite(eta) | !is.finite(rate) | !is.finite(size))) return(list(loglik = -Inf))
    # NB1 has size exp(eta) / dispersion and probability 1 / (1 + dispersion).
    # Peel off the first rising-factorial term for positive counts. This keeps
    # the derivatives finite as size tends to zero.
    k <- size[positive]
    upper <- k + y[positive]
    first <- -size * log_one_plus_dispersion
    first[positive] <- first[positive] + k * (digamma(upper) - digamma(k + 1))
    score <- first + positive
    curvature <- -first
    curvature[positive] <- curvature[positive] + k * (k * (trigamma(k + 1) - trigamma(upper)))
    log_mass <- numeric(n)
    regular <- size > 0 & rate > 0
    log_mass[regular] <- stats::dnbinom(y[regular], size = size[regular], mu = rate[regular], log = TRUE)
    tiny <- positive & !regular
    log_mass[tiny] <- log_size[tiny] + y[tiny] * (log_dispersion[tiny] - log_one_plus_dispersion[tiny]) -
      log(y[tiny])
    if (any(!is.finite(score) | !is.finite(curvature))) return(list(loglik = -Inf))
    list(loglik = sum(log_mass), score = score, curvature = curvature)
  }
  .lv_joint_laplace(mean, covariance, "NB1", log_kernel, signed_curvature = TRUE)
}

.lv_censored_poisson_tail <- function(limit, eta, rate) {
  series <- rate <= limit / 2
  log_survival <- score <- curvature <- numeric(length(limit))

  # Sum the upper tail relative to the mass at the censoring limit. The
  # conditional excess E[Y - limit | Y >= limit] avoids subtracting
  # nearly equal quantities in the observed curvature at very small rates.
  if (any(series)) {
    c <- limit[series]
    mu <- rate[series]
    term <- rep(1, length(c))
    correction <- excess <- numeric(length(c))
    for (k in seq_len(64L)) {
      term <- term * (mu / (c + k))
      correction <- correction + term
      excess <- excess + k * term
    }
    mass <- stats::dpois(c, mu, log = TRUE)
    underflow <- mu < .Machine$double.xmin
    mass[underflow] <- c[underflow] * eta[series][underflow] - mu[underflow] -
      lgamma(c[underflow] + 1)
    log_survival[series] <- mass + log1p(correction)
    score[series] <- c / (1 + correction)
    curvature[series] <- score[series] * (excess / (1 + correction))
  }

  # P(Y >= limit) is the lower-tail Gamma CDF evaluated at the Poisson rate.
  c <- limit[!series]
  mu <- rate[!series]
  log_survival[!series] <- stats::pgamma(mu, shape = c, log.p = TRUE)
  score[!series] <- exp(log(c) + stats::dpois(c, mu, log = TRUE) - log_survival[!series])
  curvature[!series] <- score[!series] * pmax(0, score[!series] + mu - c)
  list(log_survival = log_survival, score = score, curvature = curvature)
}

.lv_censored_poisson_laplace <- function(y, limits, mean, covariance) {
  if (length(y) != length(mean) || length(limits) != length(y) ||
      any(!is.finite(y) | y < 0 | y != floor(y) | y > 2^53) ||
      any(!is.finite(limits) | (limits != 0 & limits != y))) {
    stop("Invalid counts or limits for the joint censored Poisson score.", call. = FALSE)
  }
  right <- limits > 0
  exact <- !right
  normalizer <- lgamma(y[exact] + 1)
  log_kernel <- function(eta) {
    rate <- exp(eta)
    if (any(!is.finite(eta) | !is.finite(rate))) return(list(loglik = -Inf))
    tail <- .lv_censored_poisson_tail(limits[right], eta[right], rate[right])
    score <- curvature <- numeric(length(y))
    score[exact] <- y[exact] - rate[exact]
    score[right] <- tail$score
    curvature[exact] <- rate[exact]
    curvature[right] <- tail$curvature
    loglik <- sum(y[exact] * eta[exact] - rate[exact] - normalizer) + sum(tail$log_survival)
    list(loglik = loglik, score = score, curvature = curvature)
  }
  .lv_joint_laplace(mean, covariance, "censored Poisson", log_kernel)
}

.lv_gamma_cell_terms <- function(eta, shape, log_y, constant) {
  log_ratio <- log_y - eta
  ratio_minus_one <- expm1(log_ratio)
  list(density = constant - shape * (ratio_minus_one - log_ratio),
       score = shape * ratio_minus_one, curvature = shape * exp(log_ratio))
}

.lv_gamma_laplace <- function(y, mean, covariance, shape) {
  if (length(y) != length(mean) || any(!is.finite(y) | y <= 0)) {
    stop("The joint Gamma score requires finite positive responses.", call. = FALSE)
  }
  if (length(shape) != length(y) || any(!is.finite(shape) | shape <= 0)) {
    stop("The joint Gamma score requires a finite positive shape for every cell.", call. = FALSE)
  }
  log_y <- log(y)
  # On the response scale, log p(y | eta) = S(shape) - log(y) - shape * (r - 1 - log(r)),
  # where r = y / exp(eta) and S(shape) is the log density at the unit mean.
  constant <- stats::dgamma(1, shape = shape, rate = shape, log = TRUE) - log_y
  log_kernel <- function(eta) {
    if (any(!is.finite(eta))) return(list(loglik = -Inf))
    terms <- .lv_gamma_cell_terms(eta, shape, log_y, constant)
    list(loglik = sum(terms$density), score = terms$score, curvature = terms$curvature)
  }
  .lv_joint_laplace(mean, covariance, "Gamma", log_kernel)
}

.lv_beta_laplace <- function(y, mean, covariance, precision) {
  if (length(y) != length(mean) || any(!.lv_beta_score_support(y))) {
    stop("The joint Beta score requires responses between 1e-12 and 1 - 1e-12, inclusive.",
         call. = FALSE)
  }
  if (length(precision) != length(y) || any(!is.finite(precision) | precision <= 0)) {
    stop("The joint Beta score requires a finite positive precision for every cell.", call. = FALSE)
  }
  log_odds_y <- stats::qlogis(y)
  log_kernel <- function(eta) {
    if (any(!is.finite(eta))) return(list(loglik = -Inf))
    mu <- stats::plogis(eta)
    complement <- stats::plogis(-eta)
    a <- precision * mu
    b <- precision * complement
    if (any(a <= 0 | b <= 0)) return(list(loglik = -Inf))
    slope <- a * complement
    score <- slope * (log_odds_y - digamma(a) + digamma(b))
    # Negative second derivative with respect to eta. It can have either sign.
    curvature <- slope^2 * (trigamma(a) + trigamma(b)) - (complement - mu) * score
    loglik <- sum(stats::dbeta(y, a, b, log = TRUE))
    if (any(!is.finite(score) | !is.finite(curvature))) return(list(loglik = -Inf))
    list(loglik = loglik, score = score, curvature = curvature)
  }
  .lv_joint_laplace(mean, covariance, "Beta", log_kernel, signed_curvature = TRUE)
}

.lv_betabinomial_laplace <- function(y, trials, mean, covariance, precision) {
  n <- length(mean)
  if (length(y) != n || length(trials) != n ||
      any(!is.finite(y) | !is.finite(trials) | y < 0 | trials < 2 | y > trials |
          y != floor(y) | trials != floor(trials))) {
    stop("The joint Beta-binomial score requires valid success and trial counts.", call. = FALSE)
  }
  if (length(precision) != n || any(!is.finite(precision) | precision <= 0)) {
    stop("The joint Beta-binomial score requires a finite positive precision for every cell.",
         call. = FALSE)
  }
  failures <- trials - y
  log_choose <- lchoose(trials, y)
  # For positive counts use the recurrences at x + 1. They keep the
  # derivatives scaled by x and x^2 finite for small positive shapes.
  derivatives <- function(x, count) {
    score <- weight <- numeric(length(x))
    active <- count > 0
    shape <- x[active]
    shifted <- shape + count[active]
    score[active] <- 1 + shape * (digamma(shifted) - digamma(shape + 1))
    weight[active] <- 1 + shape^2 * (trigamma(shape + 1) - trigamma(shifted))
    list(score = score, weight = weight)
  }
  log_kernel <- function(eta) {
    if (any(!is.finite(eta))) return(list(loglik = -Inf))
    mu <- stats::plogis(eta)
    complement <- stats::plogis(-eta)
    a <- precision * mu
    b <- precision * complement
    if (any(a <= 0 | b <= 0)) return(list(loglik = -Inf))
    success <- derivatives(a, y)
    failure <- derivatives(b, failures)
    score <- complement * success$score - mu * failure$score
    curvature <- complement^2 * success$weight + mu^2 * failure$weight -
      (complement - mu) * score
    loglik <- sum(log_choose + lbeta(a + y, b + failures) - lbeta(a, b))
    if (any(!is.finite(score) | !is.finite(curvature))) return(list(loglik = -Inf))
    list(loglik = loglik, score = score, curvature = curvature)
  }
  .lv_joint_laplace(mean, covariance, "Beta-binomial", log_kernel, signed_curvature = TRUE)
}

.lv_mixed_laplace <- function(y, mean, covariance, gaussian, sigma,
                             exponential = rep(FALSE, length(y)),
                             bernoulli = rep(FALSE, length(y)),
                             gamma_shape = rep(NA_real_, length(y)),
                             nb2_size = rep(NA_real_, length(y))) {
  gamma <- !is.na(gamma_shape)
  nb2 <- !is.na(nb2_size)
  sizes <- nb2_size[nb2]
  if (!is.numeric(nb2_size) || length(nb2_size) != length(y) ||
      any(!is.finite(sizes) | sizes <= 0)) {
    stop("The joint mixed score requires a finite positive size for each NB2 cell.", call. = FALSE)
  }
  if (!is.numeric(gamma_shape) || length(gamma_shape) != length(y) ||
      any(!is.finite(gamma_shape[gamma]) | gamma_shape[gamma] <= 0)) {
    stop("The joint mixed score requires a finite positive shape for each Gamma cell.", call. = FALSE)
  }
  if (!is.logical(gaussian) || length(gaussian) != length(y) || anyNA(gaussian) ||
      !is.logical(exponential) || length(exponential) != length(y) || anyNA(exponential) ||
      !is.logical(bernoulli) || length(bernoulli) != length(y) || anyNA(bernoulli) ||
      any(gaussian & exponential) || any(bernoulli & (gaussian | exponential)) ||
      any(gamma & (gaussian | exponential | bernoulli)) ||
      any(nb2 & (gaussian | exponential | bernoulli | gamma)) ||
      length(mean) != length(y) || any(!is.finite(y))) {
    stop("Invalid responses, families, or means for the joint mixed score.", call. = FALSE)
  }
  poisson <- !(gaussian | exponential | bernoulli | gamma | nb2)
  label <- .lv_mixed_rank_label(gaussian, exponential, bernoulli, poisson, gamma, nb2)
  counts <- y[poisson]
  amounts <- y[exponential]
  binary <- y[bernoulli]
  if (any(counts < 0 | counts != floor(counts))) {
    stop("The joint ", label, " score requires nonnegative integer Poisson counts.", call. = FALSE)
  }
  nb2_counts <- y[nb2]
  if (any(nb2_counts < 0 | nb2_counts != floor(nb2_counts))) {
    stop("The joint ", label, " score requires nonnegative integer NB2 counts.", call. = FALSE)
  }
  if (any(amounts <= 0)) {
    stop("The joint ", label, " score requires strictly positive Exponential responses.", call. = FALSE)
  }
  if (!all(binary %in% c(0, 1))) {
    stop("The joint ", label, " score requires Bernoulli responses of zero or one.", call. = FALSE)
  }
  if (any(y[gamma] <= 0)) {
    stop("The joint ", label, " score requires strictly positive Gamma responses.", call. = FALSE)
  }
  has_gaussian <- any(gaussian)
  if (has_gaussian && (length(sigma) != 1L || !is.finite(sigma) || sigma <= 0)) {
    stop("The joint ", label, " score requires one finite positive Gaussian residual SD.",
         call. = FALSE)
  }
  precision <- if (has_gaussian) 1 / sigma^2 else numeric()
  normalizer <- lgamma(counts + 1)
  log_amounts <- log(amounts)
  log_gamma <- log(y[gamma])
  shape <- gamma_shape[gamma]
  gamma_constant <- stats::dgamma(1, shape = shape, rate = shape, log = TRUE) - log_gamma
  log_size <- log(sizes)
  log_kernel <- function(eta) {
    if (any(!is.finite(eta))) return(list(loglik = -Inf))
    log_rate <- eta[poisson]
    rate <- exp(log_rate)
    log_mean <- eta[exponential]
    amount_weight <- exp(log_amounts - log_mean)
    logit <- eta[bernoulli]
    probability <- stats::plogis(logit)
    residual <- y[gaussian] - eta[gaussian]
    gaussian_ll <- if (has_gaussian) sum(stats::dnorm(residual, sd = sigma, log = TRUE)) else 0
    gamma_terms <- .lv_gamma_cell_terms(eta[gamma], shape, log_gamma, gamma_constant)
    if (any(eta[nb2] > log(.Machine$double.xmax))) return(list(loglik = -Inf))
    nb2_terms <- .lv_nb2_cell_terms(nb2_counts, eta[nb2], sizes, log_size)
    ll <- gaussian_ll + sum(gamma_terms$density) + sum(nb2_terms$density) +
      sum(counts * log_rate - rate - normalizer) - sum(log_mean + amount_weight) +
      sum(ifelse(binary == 1, stats::plogis(logit, log.p = TRUE),
                 stats::plogis(logit, lower.tail = FALSE, log.p = TRUE)))
    score <- curvature <- numeric(length(y))
    score[gaussian] <- residual * precision
    curvature[gaussian] <- precision
    score[poisson] <- counts - rate
    curvature[poisson] <- rate
    score[exponential] <- amount_weight - 1
    curvature[exponential] <- amount_weight
    score[bernoulli] <- binary - probability
    curvature[bernoulli] <- probability * stats::plogis(logit, lower.tail = FALSE)
    score[gamma] <- gamma_terms$score
    curvature[gamma] <- gamma_terms$curvature
    score[nb2] <- nb2_terms$score
    curvature[nb2] <- nb2_terms$curvature
    list(loglik = ll, score = score, curvature = curvature)
  }
  .lv_joint_laplace(mean, covariance, label, log_kernel)
}

.lv_joint_laplace <- function(mean, covariance, label, log_kernel, signed_curvature = FALSE,
                              probe_directions = NULL, prior_floor = NULL, validate_mode = NULL) {
  n <- length(mean)
  if (!n || any(!is.finite(mean)) || !identical(dim(covariance), c(n, n)) ||
      any(!is.finite(covariance)) || !isSymmetric(unname(covariance), tol = 1e-12)) {
    stop("Invalid means or covariance for the joint ", label, " score.", call. = FALSE)
  }
  basis <- eigen(covariance, symmetric = TRUE)
  roundoff <- 64 * .Machine$double.eps * n * max(abs(basis$values))
  if (any(basis$values < -roundoff)) {
    stop("The joint ", label, " score requires a positive semidefinite covariance.", call. = FALSE)
  }
  keep <- basis$values > 0
  loading <- sweep(basis$vectors[, keep, drop = FALSE], 2L, sqrt(basis$values[keep]), "*")
  z <- numeric(ncol(loading))
  identity <- diag(length(z))
  evaluate <- function(z) {
    at <- log_kernel(mean + drop(loading %*% z))
    at$joint <- at$loglik - sum(z^2) / 2
    at
  }
  at <- evaluate(z)
  if (!length(z) && is.finite(at$joint)) {
    if (!is.null(validate_mode)) validate_mode(at, numeric(n), at$joint)
    return(at$joint)
  }
  strict_mode <- !is.null(probe_directions)
  gradient_tolerance <- if (strict_mode) 1e-12 else 1e-10
  for (iteration in seq_len(100L)) {
    if (!is.finite(at$joint)) break
    gradient <- drop(crossprod(loading, at$score)) - z
    factor <- if (signed_curvature || strict_mode) {
      precision <- identity + crossprod(loading, at$curvature * loading)
      tryCatch(chol(precision), error = function(err) NULL)
    } else {
      chol(identity + crossprod(sqrt(at$curvature) * loading))
    }
    gradient_norm <- max(abs(gradient))
    if (gradient_norm <= gradient_tolerance) {
      if (is.null(factor)) {
        stop("The conditional Hessian for the joint ", label, " score is not positive definite.",
             call. = FALSE)
      }
      if (!is.null(prior_floor)) {
        above_floor <- tryCatch({
          chol(precision - prior_floor * identity)
          TRUE
        }, error = function(err) FALSE)
        if (!above_floor) {
          stop("Prior-standardized conditional precision for the joint ", label,
               " score is at or below ", prior_floor, ".", call. = FALSE)
        }
      }
      if (strict_mode) {
        resolution <- sqrt(.Machine$double.eps) * max(1, norm(precision, "I"))
        resolved <- tryCatch({
          chol(precision - resolution * identity)
          TRUE
        }, error = function(err) FALSE)
        if (!resolved) {
          stop("The conditional precision for the joint ", label, " score is numerically unresolved.",
               call. = FALSE)
        }
        refined <- evaluate(z + backsolve(factor, forwardsolve(t(factor), gradient)))
        updated <- tryCatch(chol(identity + crossprod(loading, refined$curvature * loading)),
                            error = function(err) NULL)
        if (is.null(updated) || 2 * abs(sum(log(diag(updated)) - log(diag(factor)))) > 1e-7) {
          stop("The conditional log determinant for the joint ", label, " score is unstable.", call. = FALSE)
        }
        probe_roundoff <- 64 * .Machine$double.eps * max(1, abs(at$joint))
        for (direction in probe_directions(mean + drop(loading %*% z), loading)) {
          for (fraction in c(1, 0.5)) {
            if (evaluate(z + fraction * direction)$joint > at$joint + probe_roundoff) {
              stop("A residual probe found a higher conditional log joint for the ", label,
                   " score.", call. = FALSE)
            }
          }
        }
      }
      value <- at$joint - sum(log(diag(factor)))
      if (!is.null(validate_mode)) validate_mode(at, drop(loading %*% z), value)
      return(value)
    }
    # A positive-curvature step can recover from an indefinite Hessian during
    # mode search. Only the observed Hessian above enters the final determinant.
    if (is.null(factor)) factor <- chol(identity + crossprod(sqrt(pmax(at$curvature, 0)) * loading))
    step <- backsolve(factor, forwardsolve(t(factor), gradient))
    increase <- sum(gradient * step)
    objective_roundoff <- 8 * .Machine$double.eps * max(1, abs(at$joint))
    accepted <- FALSE
    for (fraction in 2^-(0:30)) {
      proposal <- z + fraction * step
      candidate <- evaluate(proposal)
      accepted <- is.finite(candidate$joint) &&
        if (strict_mode) {
          candidate$joint > at$joint ||
            (candidate$joint >= at$joint - objective_roundoff &&
               max(abs(drop(crossprod(loading, candidate$score)) - proposal)) < gradient_norm)
        } else {
          candidate$joint >= at$joint + 1e-4 * fraction * increase - objective_roundoff
        }
      if (accepted) {
        z <- proposal
        at <- candidate
        break
      }
    }
    if (!accepted) break
  }
  stop("The conditional mode for the joint ", label, " score did not converge.", call. = FALSE)
}

.lv_student_laplace <- function(y, mean, covariance, scale, df) {
  n <- length(y)
  if (length(mean) != n || length(scale) != n || length(df) != n ||
      any(!is.finite(y)) || any(!is.finite(scale) | scale <= 0) || any(!is.finite(df) | df <= 1)) {
    stop("The joint Student-t score requires a finite response, positive scale and df above one for each cell.",
         call. = FALSE)
  }
  a <- df * scale^2
  kernel <- function(eta) {
    residual <- y - eta
    squared <- residual^2
    denominator <- a + squared
    if (any(!is.finite(denominator) | denominator <= 0)) return(list(loglik = -Inf))
    list(loglik = sum(stats::dt(residual / scale, df, log = TRUE) - log(scale)),
         score = (df + 1) * (residual / denominator),
         curvature = (df + 1) / denominator * (a / denominator - squared / denominator))
  }
  probe_directions <- function(eta, loading) {
    residual <- y - eta
    standardized <- residual / scale
    row_norm_squared <- rowSums(loading^2)
    directions <- list()
    # Move toward fitting the largest outlier on each side of the mode.
    for (sign in c(-1, 1)) {
      outliers <- which(sign * standardized > sqrt(df) & row_norm_squared > 0)
      if (length(outliers)) {
        i <- outliers[which.max(sign * standardized[outliers])]
        directions[[length(directions) + 1L]] <- residual[i] * loading[i, ] / row_norm_squared[i]
      }
    }
    directions
  }
  .lv_joint_laplace(mean, covariance, "Student-t", kernel, probe_directions = probe_directions)
}

.lv_student_blocked_log_score <- function(result, responses, training, groups, kernel) {
  fit <- result$fit
  tmb <- fit$tmb_data
  observed <- which(tmb$is_y_observed == 1L)
  units <- levels(fit$data[[fit$unit_col]])[tmb$site_id[observed] + 1L]
  if (!identical(units, groups[training][fit$traits_meta$source_row[observed]])) {
    stop("Training fit did not use the expected Student-t unit groups.", call. = FALSE)
  }
  distribution <- .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  fitted_traits <- levels(fit$data[[fit$trait_col]])
  trait <- match(colnames(responses), fitted_traits)[distribution$trait]
  scale <- fit$report$sigma_student[trait]
  df <- fit$report$df_student[trait]
  training_cells <- which(distribution$train_cells)
  density <- function(i) {
    .lv_student_laplace(distribution$y[i], distribution$mean[i],
                        distribution$covariance[i, i, drop = FALSE], scale[i], df[i])
  }
  training_score <- density(training_cells)
  if (!isTRUE(result$nobs == length(training_cells)) || !is.finite(result$loglik) ||
      !is.finite(training_score) || abs(training_score - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different Student-t likelihoods.", call. = FALSE)
  }
  density(seq_along(distribution$y)) - training_score
}

.lv_ordinal_laplace <- function(mean, covariance, lower, upper, probit) {
  log_floor <- -690.7755278982137
  log_ceiling <- -1.2e-16
  kernel <- function(eta) {
    lo <- lower - eta
    hi <- upper - eta
    if (any(!is.finite(eta) | lo >= hi)) return(list(loglik = -Inf))
    if (!probit) {
      log_prob <- stats::plogis(hi, log.p = TRUE) + stats::plogis(lo, lower.tail = FALSE, log.p = TRUE) +
        log(-expm1(pmin(lo - hi, log_ceiling)))
      active <- log_prob >= log_floor
      score <- stats::plogis(lo) - stats::plogis(hi, lower.tail = FALSE)
      weight <- stats::dlogis(lo) + stats::dlogis(hi)
      return(list(loglik = sum(pmax(log_prob, log_floor)), score = score * active,
                  curvature = weight * active))
    }

    right <- lo > -hi
    leading <- stats::pnorm(ifelse(right, -lo, hi), log.p = TRUE)
    other <- stats::pnorm(ifelse(right, -hi, lo), log.p = TRUE)
    difference <- other - leading
    difference[!is.finite(leading)] <- -Inf
    clipped <- difference > log_ceiling
    log_prob <- leading + log(-expm1(pmin(difference, log_ceiling)))
    active <- log_prob >= log_floor
    denominator <- ifelse(clipped, leading, log_prob)
    lo[clipped & !right] <- -Inf
    hi[clipped & right] <- Inf
    a <- b <- first_difference <- numeric(length(eta))
    finite_lower <- active & is.finite(lo)
    finite_upper <- active & is.finite(hi)
    a[finite_lower] <- exp(stats::dnorm(lo[finite_lower], log = TRUE) - denominator[finite_lower])
    b[finite_upper] <- exp(stats::dnorm(hi[finite_upper], log = TRUE) - denominator[finite_upper])
    score <- a - b
    first_difference[finite_lower] <- -lo[finite_lower] * a[finite_lower]
    first_difference[finite_upper] <- first_difference[finite_upper] + hi[finite_upper] * b[finite_upper]

    # Factor the density difference for narrow finite intervals.
    finite <- which(finite_lower & finite_upper)
    width <- hi[finite] - lo[finite]
    log_ratio <- -width * (hi[finite] + lo[finite]) / 2
    left_larger <- log_ratio <= 0
    score[finite[left_larger]] <- -a[finite[left_larger]] * expm1(log_ratio[left_larger])
    score[finite[!left_larger]] <- b[finite[!left_larger]] * expm1(-log_ratio[!left_larger])
    first_difference[finite] <- -lo[finite] * score[finite] + width * b[finite]
    list(loglik = sum(pmax(log_prob, log_floor)), score = score,
         curvature = score^2 + first_difference)
  }
  .lv_joint_laplace(mean, covariance, "ordinal", kernel, signed_curvature = TRUE)
}

.lv_ordinal_blocked_log_score <- function(result, responses, training, groups, kernel, categories, probit) {
  fit <- result$fit
  tmb <- fit$tmb_data
  observed <- which(tmb$is_y_observed == 1L)
  units <- levels(fit$data[[fit$unit_col]])[tmb$site_id[observed] + 1L]
  if (!identical(units, groups[training][fit$traits_meta$source_row[observed]])) {
    stop("Training fit did not use the expected ordinal unit groups.", call. = FALSE)
  }
  distribution <- .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  trait_names <- colnames(responses)
  fitted_traits <- match(trait_names, levels(fit$data[[fit$trait_col]]))
  if (any(distribution$y > categories[trait_names][distribution$trait])) {
    stop("Held ordinal category is outside the training category map.", call. = FALSE)
  }
  cuts <- lapply(fitted_traits, function(trait) {
    indices <- tmb$ordinal_offset_per_trait[trait] + seq_len(tmb$n_ordinal_cuts_per_trait[trait])
    c(-Inf, 0, fit$report$ordinal_cutpoints[indices], Inf)
  })
  bounds <- vapply(seq_along(distribution$y), function(i) {
    cuts[[distribution$trait[i]]][distribution$y[i] + 0:1]
  }, numeric(2L))
  density <- function(i) {
    .lv_ordinal_laplace(distribution$mean[i], distribution$covariance[i, i, drop = FALSE],
                        bounds[1L, i], bounds[2L, i], probit)
  }
  training_cells <- which(distribution$train_cells)
  training_score <- density(training_cells)
  if (!isTRUE(result$nobs == length(training_cells)) || !is.finite(result$loglik) ||
      !is.finite(training_score) || abs(training_score - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different ordinal likelihoods.", call. = FALSE)
  }
  score <- density(seq_along(distribution$y)) - training_score
  if (!is.finite(score) || score > 0) {
    stop("Ordinal held-group log probability is nonfinite or positive.", call. = FALSE)
  }
  score
}

.lv_binomial_link_laplace <- function(y, trials, mean, covariance, link) {
  failures <- trials - y
  normalizer <- sum(lchoose(trials, y))
  a <- which(y > 0L)
  b <- which(failures > 0L)
  probit_leg <- function(eta) {
    logp <- stats::pnorm(eta, log.p = TRUE)
    score <- exp(stats::dnorm(eta, log = TRUE) - logp)
    weight <- score * (eta + score)
    # The inverse Mills ratio and its derivative avoid subtracting
    # quantities that approach the same magnitude in the left tail.
    tail <- which(eta <= -32)
    t <- 1 / eta[tail]^2
    score[tail] <- -eta[tail] - (1 + t * (-2 + t * (10 + t * (-74 + 706 * t)))) / eta[tail]
    weight[tail] <- 1 + t * (-1 + t * (6 + t * (-50 + t * (518 - 6354 * t))))
    list(logp = logp, score = score, weight = weight)
  }
  terms <- function(eta) {
    if (any(!is.finite(eta))) return(list(loglik = -Inf))
    score <- weight <- numeric(length(y))
    if (identical(link, "probit")) {
      yes <- probit_leg(eta[a])
      no <- probit_leg(-eta[b])
      score[a] <- y[a] * yes$score
      score[b] <- score[b] - failures[b] * no$score
      weight[a] <- y[a] * yes$weight
      weight[b] <- weight[b] + failures[b] * no$weight
      loglik <- normalizer + sum(y[a] * yes$logp) + sum(failures[b] * no$logp)
    } else {
      if (any(eta > 700)) return(list(loglik = -Inf))
      rate <- exp(eta)
      success_rate <- rate[a]
      small <- success_rate < 0.01
      upper <- success_rate > log(2)
      logp <- log(-expm1(-success_rate))
      logp[upper] <- log1p(-exp(-success_rate[upper]))
      t <- success_rate[small]
      logp[small] <- eta[a][small] + log1p(t * (-1/2 + t * (1/6 + t * (-1/24 +
                                                      t * (1/120 + t * (-1/720 + t/5040))))))
      log_score <- eta[a] - success_rate - logp
      yes_score <- exp(log_score)
      yes_weight <- exp(log_score + log(ifelse(small, 1, success_rate + yes_score - 1)))
      yes_score[small] <- 1 - t / 2 + t^2 * (1/12 + t^2 * (-1/720 + t^2/30240))
      yes_weight[small] <- t / 2 + t^2 * (-1/6 + t^2 * (1/180 - t^2/5040))
      score[a] <- y[a] * yes_score
      score[b] <- score[b] - failures[b] * rate[b]
      weight[a] <- y[a] * yes_weight
      weight[b] <- weight[b] + failures[b] * rate[b]
      loglik <- normalizer + sum(y[a] * logp) - sum(failures[b] * rate[b])
    }
    list(loglik = loglik, score = score, curvature = weight)
  }
  .lv_joint_laplace(mean, covariance, paste("binomial", link), terms, signed_curvature = TRUE)
}

.lv_zip_laplace <- function(y, mean, covariance, zero_logit, size = NULL) {
  zero <- y == 0L
  nb2 <- !is.null(size)
  label <- if (nb2) "Zero-inflated NB2" else "Zero-inflated Poisson"
  log_structural <- stats::plogis(zero_logit[zero], log.p = TRUE)
  log_count <- stats::plogis(zero_logit, lower.tail = FALSE, log.p = TRUE)
  kernel <- function(eta) {
    rate <- exp(eta)
    if (any(!is.finite(rate))) return(list(loglik = -Inf))
    if (nb2) {
      count_mass <- stats::dnbinom(y, mu = rate, size = size, log = TRUE)
      log_mass <- log_count + count_mass
      count_zero <- log_mass[zero]
      log_mass[zero] <- pmax(log_structural, count_zero) + log1p(exp(-abs(log_structural - count_zero)))
      fraction <- stats::plogis(eta - log(size))
      complement <- stats::plogis(log(size) - eta)
      score <- y * complement - size * fraction
      curvature <- (y + size) * fraction * complement
      structural_log_odds <- zero_logit[zero] - count_mass[zero]
      share <- stats::plogis(-structural_log_odds)
      curvature[zero] <- share * (curvature[zero] - stats::plogis(structural_log_odds) * score[zero]^2)
      score[zero] <- share * score[zero]
      return(list(loglik = sum(log_mass), score = score, curvature = curvature))
    }
    log_mass <- log_count + stats::dpois(y, rate, log = TRUE)
    count_zero <- log_count[zero] - rate[zero]
    log_mass[zero] <- pmax(log_structural, count_zero) + log1p(exp(-abs(log_structural - count_zero)))
    structural_log_odds <- zero_logit[zero] + rate[zero]
    count_rate <- rate[zero] * stats::plogis(-structural_log_odds)
    score <- y - rate
    score[zero] <- -count_rate
    curvature <- rate
    curvature[zero] <- count_rate * (1 - rate[zero] * stats::plogis(structural_log_odds))
    list(loglik = sum(log_mass), score = score, curvature = curvature)
  }
  density <- .lv_joint_laplace(mean, covariance, label, kernel,
                               signed_curvature = TRUE, prior_floor = 0.1)
  if (density > 0) stop(label, " joint Laplace log mass is positive.", call. = FALSE)
  density
}

.lv_zib_predictive_loglik <- function(y, mean, covariance, trials, zero_logit, cells, blocks) {
  # Replicate counts share a group-by-trait predictor but have their own trials.
  distinct <- which(!duplicated(cells))
  index <- match(cells, cells[distinct])
  covariance <- covariance[distinct, distinct, drop = FALSE]
  blocks <- blocks[distinct]
  terms <- function(eta) {
    by_cell <- .lv_zib_terms(y, trials, eta[index], zero_logit)
    totals <- rowsum(do.call(cbind, by_cell), index, reorder = FALSE)
    list(loglik = sum(totals[, "logmass"]), logmass = totals[, "logmass"],
         score = totals[, "score"], curvature = totals[, "weight"])
  }
  validate <- NULL
  if (length(unique(blocks)) > 1L) {
    groups <- split(seq_along(blocks), blocks)
    validate <- function(at, deviation, value) {
      masses <- vapply(groups, function(i) {
        component <- list(logmass = at$logmass[i], score = at$score[i], weight = at$curvature[i])
        .lv_zib_block_mass(component, deviation[i], i, covariance[i, i, drop = FALSE])
      }, numeric(1L))
      if (any(!is.finite(masses)) || abs(sum(masses) - value) > 1e-6) {
        stop("Zero-inflated binomial independent block scores did not reproduce the joint likelihood.",
             call. = FALSE)
      }
      if (any(masses > 0)) {
        stop("Zero-inflated binomial independent block Laplace log mass is positive.", call. = FALSE)
      }
    }
  }
  loglik <- .lv_joint_laplace(mean[distinct], covariance, "zero-inflated binomial",
                              terms, signed_curvature = TRUE, prior_floor = 0.1,
                              validate_mode = validate)
  if (loglik > 0) stop("Zero-inflated binomial joint Laplace log mass is positive.", call. = FALSE)
  loglik
}

.lv_named_group_distribution <- function(fit, responses, training, groups, kernels, label, sigma = 0) {
  tmb <- fit$tmb_data
  if ((sigma == 0 && "log_sigma_eps" %in% names(fit$opt$par)) ||
      !setequal(names(fit$kernel_matrices), names(kernels))) {
    stop("Training ", label, " fit did not retain both named latent kernels.", call. = FALSE)
  }
  values <- as.matrix(responses)
  traits <- colnames(values)
  observed <- which(tmb$is_y_observed == 1L)
  fitted_groups <- levels(fit$data[[fit$species_col]])
  native_group <- fitted_groups[tmb$kernel_group_id[observed] + 1L]
  native_row <- which(training)[fit$traits_meta$source_row[observed]]
  native_trait <- match(levels(fit$data[[fit$trait_col]])[tmb$trait_id[observed] + 1L], traits)

  cells <- which(!is.na(values), arr.ind = TRUE)
  rows <- cells[, 1L]
  trait <- cells[, 2L]
  train <- training[rows]
  cell_id <- function(row, trait) unname(row + nrow(values) * (trait - 1L))
  if (anyNA(native_row) || anyNA(native_trait) || anyNA(native_group) ||
      !identical(unname(native_group), unname(groups[native_row])) ||
      !identical(sort(cell_id(native_row, native_trait)), sort(cell_id(rows[train], trait[train]))) ||
      !identical(as.numeric(tmb$y[observed]), as.numeric(values[cbind(native_row, native_trait)]))) {
    stop("Training ", label, " response mask or repeated-group map did not match the intended fold.",
         call. = FALSE)
  }

  group <- groups[rows]
  covariance <- diag(sigma^2, length(rows))
  for (name in names(kernels)) {
    K <- kernels[[name]]
    fitted <- fit$kernel_matrices[[name]]
    diag(fitted) <- diag(fitted) + 1e-8
    if (!identical(as.numeric(fitted), as.numeric(K[fitted_groups, fitted_groups, drop = FALSE]))) {
      stop("Training ", label, " kernel did not match the supplied kernel for ", name, ".", call. = FALSE)
    }
    B <- extract_Sigma(fit, level = name, part = "total", link_residual = "none")$Sigma[traits, traits]
    covariance <- covariance + K[group, group, drop = FALSE] * B[trait, trait, drop = FALSE]
  }
  means <- .lv_blocked_trait_means(fit, observed, native_trait, length(traits))
  list(y = values[cells], mean = means[trait], covariance = covariance, train_cells = train,
       trait = trait, group = group)
}

.lv_count_blocked_log_score <- function(result, responses, training, groups, kernel, label,
                                        trials = NULL, binomial_link = "logit", named_counts = FALSE) {
  fit <- result$fit
  tmb <- fit$tmb_data
  units <- levels(fit$data[[fit$unit_col]])[tmb$site_id + 1L]
  source_rows <- fit$traits_meta$source_row
  nbinom1 <- identical(label, "NB1")
  nbinom2 <- identical(label, "NB2")
  truncated_nb2 <- identical(label, "Zero-truncated NB2")
  truncated <- identical(label, "Zero-truncated Poisson")
  beta_binomial <- identical(label, "Beta-binomial")
  zinb2 <- identical(label, "Zero-inflated NB2")
  zib <- identical(label, "Zero-inflated binomial")
  zero_inflated <- identical(label, "Zero-inflated Poisson") || zinb2 || zib
  family_id <- switch(label, Binomial = 1L, `Beta-binomial` = 8L, NB1 = 15L, NB2 = 5L,
                      Poisson = 2L, `Zero-inflated Poisson` = 17L, `Zero-inflated NB2` = 18L,
                      `Zero-inflated binomial` = 19L,
                      `Zero-truncated Poisson` = 10L, `Zero-truncated NB2` = 11L)
  link_id <- switch(binomial_link, logit = 0L, probit = 1L, cloglog = 2L)
  if (!identical(as.integer(tmb$family_id_vec), rep.int(family_id, length(units))) ||
      !identical(as.integer(tmb$link_id_vec), rep.int(link_id, length(units))) ||
      !identical(units, groups[training][source_rows])) {
    link <- if (identical(label, "Binomial") || beta_binomial || zib) binomial_link else "log"
    stop("Training fit did not use the expected ", label, " ", link, " model and unit groups.",
         call. = FALSE)
  }
  distribution <- if (named_counts) {
    .lv_named_group_distribution(fit, responses, training, groups, kernel, label)
  } else {
    .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  }
  train <- distribution$train_cells
  if (!isTRUE(result$nobs == sum(train)) || !is.finite(result$loglik)) {
    stop("Training fit did not return a comparable ", label, " likelihood and observation count.", call. = FALSE)
  }
  y <- distribution$y
  covariance <- distribution$covariance
  dispersion <- NULL
  size <- NULL
  fitted_traits <- levels(fit$data[[fit$trait_col]])
  if (zib) {
    observed <- which(tmb$is_y_observed == 1L)
    native_cells <- cbind(which(training)[source_rows[observed]],
                          match(fitted_traits[tmb$trait_id[observed] + 1L], colnames(responses)))
    if (!identical(as.numeric(tmb$y[observed]), as.numeric(responses[native_cells])) ||
        !identical(as.numeric(tmb$n_trials[observed]), as.numeric(trials[native_cells]))) {
      stop("Zero-inflated binomial training fit did not preserve the expected successes and trial counts.",
           call. = FALSE)
    }
    group <- match(distribution$group, rownames(kernel))
    cells <- group + (distribution$trait - 1L) * nrow(kernel)
    blocks <- .lv_zib_blocks(fit, kernel, group, distribution$trait)
  }
  if (nbinom1 || nbinom2 || truncated_nb2 || beta_binomial || zero_inflated) {
    trait <- match(colnames(responses), fitted_traits)[distribution$trait]
    if (nbinom1) dispersion <- fit$report$phi_nbinom1[trait]
    if (nbinom2 || zinb2) size <- fit$report$phi_nbinom2[trait]
    if (truncated_nb2) size <- fit$report$phi_truncnb2[trait]
    if (beta_binomial) precision <- fit$report$phi_betabinom[trait]
    if (zero_inflated) zero_logit <- fit$opt$par[names(fit$opt$par) == "logit_zi"][trait]
  }
  # The distribution extracts observed cells in column order.
  trials <- trials[!is.na(as.matrix(responses))]
  density <- function(i) {
    eta <- distribution$mean[i]
    cov <- covariance[i, i, drop = FALSE]
    if (nbinom1) return(.lv_nb1_laplace(y[i], eta, cov, dispersion[i]))
    if (truncated_nb2) return(.lv_truncnb2_laplace(y[i], eta, cov, size[i]))
    if (beta_binomial) return(.lv_betabinomial_laplace(y[i], trials[i], eta, cov, precision[i]))
    if (zib) {
      return(.lv_zib_predictive_loglik(y[i], eta, cov, trials[i], zero_logit[i], cells[i], blocks[i]))
    }
    if (zero_inflated) return(.lv_zip_laplace(y[i], eta, cov, zero_logit[i], size = size[i]))
    if (link_id != 0L) return(.lv_binomial_link_laplace(y[i], trials[i], eta, cov, binomial_link))
    .lv_count_laplace(y[i], eta, cov, size[i], trials[i], truncated)
  }
  train_ll <- density(which(train))
  if (!is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different ", label, " likelihoods.", call. = FALSE)
  }
  # Reintegrate the full data at the same fitted parameters with its own mode.
  score <- density(seq_along(y)) - train_ll
  masked_counts <- (label %in% c("Poisson", "Binomial", "Beta-binomial", "NB1", "NB2") ||
                      truncated || truncated_nb2) && anyNA(responses)
  if ((zero_inflated || link_id != 0L || masked_counts || named_counts) && (!is.finite(score) || score > 0)) {
    stop(if (zero_inflated || masked_counts || named_counts) label else "Binomial",
         " held-group log probability is nonfinite or positive.", call. = FALSE)
  }
  score
}

.lv_censored_poisson_blocked_log_score <- function(result, expected, training, kernel) {
  fit <- result$fit
  tmb <- fit$tmb_data
  fit_observed <- tmb$is_y_observed == 1L
  fit_rows <- which(training)[fit$missing_data$original_row[fit_observed]]
  observed_rows <- expected$rows[expected$observed]
  train_cells <- which(training[observed_rows])
  groups <- expected$groups[expected$observed]
  traits <- expected$trait[expected$observed]
  limits <- expected$censor_limits[expected$observed]
  fitted_groups <- levels(fit$data[[fit$species_col]])
  fitted_traits <- levels(fit$data[[fit$trait_col]])[tmb$trait_id + 1L]
  if (!identical(fit_rows, observed_rows[train_cells]) ||
      !identical(fitted_groups[tmb$species_id[fit_observed] + 1L], groups[train_cells]) ||
      !identical(fitted_traits[fit_observed], traits[train_cells]) ||
      !identical(as.numeric(tmb$y[fit_observed]), expected$values[train_cells]) ||
      !identical(as.numeric(tmb$cens_limit[fit_observed]), limits[train_cells])) {
    stop("Training rows did not match the intended counts, limits, traits, and groups.",
         call. = FALSE)
  }
  if (!isTRUE(result$nobs == length(train_cells)) || !is.finite(result$loglik)) {
    stop("Training fit did not return a comparable censored Poisson likelihood and observation count.",
         call. = FALSE)
  }
  geometry <- .lv_blocked_group_geometry(fit, groups, match(traits, expected$traits),
                                         expected$traits, kernel)
  covariance <- geometry$covariance
  train_ll <- .lv_censored_poisson_laplace(
    expected$values[train_cells], limits[train_cells], geometry$mean[train_cells],
    covariance[train_cells, train_cells, drop = FALSE]
  )
  if (!is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different censored Poisson likelihoods.",
         call. = FALSE)
  }
  score <- .lv_censored_poisson_laplace(expected$values, limits, geometry$mean, covariance) - train_ll
  if (!is.finite(score) || score > 0) {
    stop("Censored Poisson held-group log probability is nonfinite or positive.", call. = FALSE)
  }
  score
}

.lv_gamma_blocked_log_score <- function(result, responses, training, groups, kernel) {
  fit <- result$fit
  label <- if (inherits(fit$family, "gllvmTMB_exponential")) "Exponential" else "Gamma"
  tmb <- fit$tmb_data
  units <- levels(fit$data[[fit$unit_col]])[tmb$site_id + 1L]
  if (!identical(units, groups[training][fit$traits_meta$source_row])) {
    stop("Training units did not match the intended ", label, " fold.", call. = FALSE)
  }
  distribution <- .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  train <- distribution$train_cells
  if (!isTRUE(result$nobs == sum(train)) || !is.finite(result$loglik)) {
    stop("Training fit did not return a comparable ", label, " likelihood and observation count.", call. = FALSE)
  }
  y <- distribution$y
  mean <- distribution$mean
  covariance <- distribution$covariance
  shapes <- .gllvmTMB_gamma_shapes(fit)
  shape <- unname(shapes[colnames(responses)[distribution$trait]])
  train_ll <- .lv_gamma_laplace(y[train], mean[train], covariance[train, train, drop = FALSE], shape[train])
  if (!is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different ", label, " likelihoods.", call. = FALSE)
  }
  # Held responses enter only this evaluation, at a separately solved conditional mode.
  .lv_gamma_laplace(y, mean, covariance, shape) - train_ll
}

.lv_delta_predictive_loglik <- function(y, mean, covariance, dispersion, cells, gamma) {
  # Replicates share a predictor while each observation contributes its own likelihood.
  distinct <- which(!duplicated(cells))
  index <- match(cells, cells[distinct])
  positive <- y > 0
  log_y <- log(y[positive])
  amount_dispersion <- dispersion[positive]
  amount_precision <- amount_dispersion^-2
  gamma_constant <- if (gamma) {
    amount_precision * (log(amount_precision) - 1) - lgamma(amount_precision) - log_y
  }
  log_kernel <- function(predictor) {
    eta <- predictor[index]
    p <- stats::plogis(eta)
    absence <- stats::plogis(-eta)
    loglik <- stats::plogis(ifelse(positive, eta, -eta), log.p = TRUE)
    score <- ifelse(positive, absence, -p)
    curvature <- p * absence
    log_ratio <- log_y - eta[positive]
    if (gamma) {
      excess <- expm1(log_ratio)
      loglik[positive] <- loglik[positive] + gamma_constant + amount_precision * (log_ratio - excess)
      score[positive] <- score[positive] + amount_precision * excess
      curvature[positive] <- curvature[positive] + amount_precision * exp(log_ratio)
    } else {
      loglik[positive] <- loglik[positive] +
        stats::dnorm(log_ratio, sd = amount_dispersion, log = TRUE) - log_y
      score[positive] <- score[positive] + log_ratio * amount_precision
      curvature[positive] <- curvature[positive] + amount_precision
    }
    totals <- rowsum(cbind(score, curvature), index, reorder = FALSE)
    list(loglik = sum(loglik), score = totals[, "score"], curvature = totals[, "curvature"])
  }
  .lv_joint_laplace(mean[distinct], covariance[distinct, distinct, drop = FALSE],
                    if (gamma) "delta Gamma" else "delta lognormal", log_kernel)
}

.lv_delta_blocked_log_score <- function(result, responses, training, groups, kernel, gamma) {
  fit <- result$fit
  distribution <- .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  train <- distribution$train_cells
  if (!isTRUE(result$nobs == sum(train)) || !is.finite(result$loglik)) {
    stop("Training fit did not return a comparable delta likelihood and observation count.", call. = FALSE)
  }
  dispersion <- if (gamma) fit$report$phi_gamma_delta else fit$report$sigma_lognormal_delta
  dispersion <- dispersion[distribution$trait]
  cells <- match(distribution$group, rownames(kernel)) + nrow(kernel) * (distribution$trait - 1L)
  at <- function(use) {
    .lv_delta_predictive_loglik(distribution$y[use], distribution$mean[use],
      distribution$covariance[use, use, drop = FALSE], dispersion[use], cells[use], gamma)
  }
  train_ll <- at(train)
  if (!is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different delta likelihoods.", call. = FALSE)
  }
  at(rep(TRUE, length(train))) - train_ll
}

.lv_tweedie_log_normalizer <- function(y, phi, power) {
  if (y == 0) return(0)
  # The positive-response series is independent of the conditional mean.
  nu <- (2 - power) / (power - 1)
  coefficient <- nu * (log(y) - log(power - 1) - log(phi)) - log(phi) - log(2 - power)
  log_term <- function(j) j * coefficient - lgamma(j + 1) - lgamma(j * nu)
  peak <- max(1, round(exp((2 - power) * log(y) - log(phi) - log(2 - power))))
  if (!is.finite(peak) || peak >= 2^52) stop("The Tweedie density series is out of range.", call. = FALSE)
  height <- log_term(peak)
  limit <- 5000L
  for (step in seq_len(limit)) {
    above <- log_term(peak + 1)
    below <- if (peak > 1) log_term(peak - 1) else -Inf
    if (max(above, below) <= height) break
    peak <- peak + if (above >= below) 1 else -1
    height <- max(above, below)
  }
  if (step == limit) stop("Could not locate the mode of the Tweedie density series.", call. = FALSE)
  total <- 1
  for (direction in c(-1, 1)) {
    for (step in seq_len(limit)) {
      j <- peak + direction * step
      if (j < 1) break
      relative <- log_term(j) - height
      total <- total + exp(relative)
      if (relative < -37) break
    }
    if (step == limit) stop("Could not resolve a tail of the Tweedie density series.", call. = FALSE)
  }
  height + log(total) - log(y)
}

.lv_tweedie_predictive_loglik <- function(y, mean, covariance, phi, power, cells, normalizer) {
  distinct <- which(!duplicated(cells))
  index <- match(cells, cells[distinct])
  log_kernel <- function(predictor) {
    eta <- predictor[index]
    mu <- exp(eta)
    scale <- exp((1 - power) * eta) / phi
    loglik <- normalizer + scale * (y / (1 - power) - mu / (2 - power))
    score <- scale * (y - mu)
    curvature <- scale * ((power - 1) * y + (2 - power) * mu)
    totals <- rowsum(cbind(score, curvature), index, reorder = FALSE)
    list(loglik = sum(loglik), score = totals[, "score"], curvature = totals[, "curvature"])
  }
  .lv_joint_laplace(mean[distinct], covariance[distinct, distinct, drop = FALSE], "Tweedie", log_kernel)
}

.lv_tweedie_blocked_log_score <- function(result, responses, training, groups, kernel) {
  fit <- result$fit
  distribution <- .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  train <- distribution$train_cells
  if (!isTRUE(result$nobs == sum(train)) || !is.finite(result$loglik)) {
    stop("Training fit did not return a comparable Tweedie likelihood and observation count.", call. = FALSE)
  }
  phi <- fit$report$phi_tweedie[distribution$trait]
  power <- fit$report$p_tweedie[distribution$trait]
  cells <- match(distribution$group, rownames(kernel)) + nrow(kernel) * (distribution$trait - 1L)
  normalizer <- mapply(.lv_tweedie_log_normalizer, distribution$y, phi, power)
  at <- function(use) {
    .lv_tweedie_predictive_loglik(distribution$y[use], distribution$mean[use],
      distribution$covariance[use, use, drop = FALSE], phi[use], power[use], cells[use], normalizer[use])
  }
  train_ll <- at(train)
  if (!is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different Tweedie likelihoods.", call. = FALSE)
  }
  at(rep(TRUE, length(train))) - train_ll
}

.lv_beta_blocked_log_score <- function(result, responses, training, groups, kernel) {
  fit <- result$fit
  distribution <- .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  train <- distribution$train_cells
  if (!isTRUE(result$nobs == sum(train)) || !is.finite(result$loglik)) {
    stop("Training fit did not return a comparable Beta likelihood and observation count.", call. = FALSE)
  }
  fitted_traits <- levels(fit$data[[fit$trait_col]])
  trait <- match(colnames(responses), fitted_traits)[distribution$trait]
  precision <- fit$report$phi_beta[trait]
  density <- function(i) {
    .lv_beta_laplace(distribution$y[i], distribution$mean[i],
                     distribution$covariance[i, i, drop = FALSE], precision[i])
  }
  train_ll <- density(which(train))
  if (!is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different Beta likelihoods.", call. = FALSE)
  }
  density(seq_along(distribution$y)) - train_ll
}

.lv_mixed_blocked_log_score <- function(result, responses, training, groups, kernel, gaussian) {
  fit <- result$fit
  families <- fit$family_input[colnames(responses)]
  exponential <- vapply(families, inherits, logical(1), what = "gllvmTMB_exponential")
  bernoulli <- vapply(families, function(f) identical(f$family, "binomial"), logical(1L))
  poisson <- vapply(families, function(f) identical(f$family, "poisson"), logical(1L))
  gamma <- !exponential & vapply(families, function(f) identical(f$family, "Gamma"), logical(1L))
  nb2 <- vapply(families, function(f) identical(f$family, "nbinom2"), logical(1L))
  label <- .lv_mixed_rank_label(gaussian, exponential, bernoulli, poisson, gamma, nb2)
  shape <- rep(NA_real_, length(families))
  size <- rep(NA_real_, length(families))
  if (any(nb2)) size[nb2] <- .lv_mixed_nb2_sizes(fit)[names(families)[nb2]]
  if (any(gamma)) {
    shapes <- .gllvmTMB_gamma_shapes(fit)
    diagnostic <- .lv_gamma_rank_diagnostic(shapes, names(families)[gamma])
    if (!is.null(diagnostic)) stop(diagnostic, call. = FALSE)
    shape[gamma] <- shapes
  }
  distribution <- .lv_blocked_group_distribution(fit, responses, training, groups, kernel)
  train <- distribution$train_cells
  held_discrete <- (poisson | bernoulli | nb2)[distribution$trait[!train]]
  if (!isTRUE(result$nobs == sum(train)) || !is.finite(result$loglik)) {
    stop("Training fit did not return a comparable ", label, " likelihood and observation count.",
         call. = FALSE)
  }
  y <- distribution$y
  mean <- distribution$mean
  covariance <- distribution$covariance
  gaussian <- gaussian[distribution$trait]
  exponential <- exponential[distribution$trait]
  bernoulli <- bernoulli[distribution$trait]
  shape <- shape[distribution$trait]
  size <- size[distribution$trait]
  sigma <- if (any(gaussian)) as.numeric(fit$report$sigma_eps)
  train_ll <- .lv_mixed_laplace(y[train], mean[train], covariance[train, train, drop = FALSE],
                               gaussian[train], sigma, exponential[train], bernoulli[train],
                               shape[train], size[train])
  if (!is.finite(train_ll) || abs(train_ll - result$loglik) > 1e-6) {
    stop("Training fit and joint predictive model have different ", label, " likelihoods.",
         call. = FALSE)
  }
  score <- .lv_mixed_laplace(y, mean, covariance, gaussian, sigma, exponential, bernoulli, shape, size) -
    train_ll
  if (all(held_discrete) && is.finite(score) && score > 0) {
    stop("The joint held log mass is positive for the measured discrete responses.", call. = FALSE)
  }
  score
}

.lv_select_blocked_grid <- function(grid, folds, measured, score, refit, tie_atol, groups = NULL,
                                   audit_support = FALSE, cell_counts = NULL) {
  .lv_check_rank_selection("blocked_cv", tie_atol, allow_blocked = TRUE)
  fold_fields <- c("fold", "log_score", "message")
  if (audit_support) {
    fold_fields <- c(fold_fields, "n_train", "n_held", "groups_train", "groups_held",
                     as.vector(outer(names(cell_counts), c("_train", "_held"), paste0)))
  }
  conflicts <- intersect(names(grid), fold_fields)
  if (length(conflicts)) {
    stop("Latent source name conflicts with a blocked CV fold field: ",
         paste(conflicts, collapse = ", "), ".", call. = FALSE)
  }
  .lv_check_rank_grid(grid)
  if (length(folds) != nrow(measured) || anyNA(folds) || length(unique(folds)) < 2L) {
    label_for <- if (is.null(groups)) "unit" else "data row"
    stop("Supply one nonmissing fold label per ", label_for, " and at least two folds.", call. = FALSE)
  }
  if (!is.null(groups) && any(vapply(split(folds, groups), function(x) length(unique(x)) != 1L, logical(1L)))) {
    stop("Assign every row of a unit group to the same fold.", call. = FALSE)
  }
  labels <- unique(folds)
  training <- lapply(labels, function(label) folds != label)
  supported <- vapply(training, function(train) {
    all(colSums(measured[train, , drop = FALSE]) > 0L) && any(measured[!train, ])
  }, logical(1L))
  support_message <- "Each fold must retain every training trait and hold out observed responses."
  if (!audit_support && !all(supported)) stop(support_message, call. = FALSE)
  if (audit_support) {
    observed_unit <- rowSums(measured) > 0L
    group_labels <- groups %||% seq_len(nrow(measured))
    fold_sizes <- lapply(training, function(train) {
      counts <- data.frame(n_train = sum(measured[train, , drop = FALSE]),
                           n_held = sum(measured[!train, , drop = FALSE]),
                           groups_train = length(unique(group_labels[train & observed_unit])),
                           groups_held = length(unique(group_labels[!train & observed_unit])))
      for (name in names(cell_counts)) {
        values <- cell_counts[[name]]
        counts[[paste0(name, "_train")]] <- sum(values[train, , drop = FALSE], na.rm = TRUE)
        counts[[paste0(name, "_held")]] <- sum(values[!train, , drop = FALSE], na.rm = TRUE)
      }
      counts
    })
  }
  audit <- lapply(seq_len(nrow(grid)), function(i) {
    configuration <- as.list(grid[i, , drop = FALSE])
    rows <- lapply(seq_along(training), function(j) {
      row <- tryCatch({
        if (!supported[j]) stop(support_message, call. = FALSE)
        value <- score(configuration, training[[j]])
        if (!is.finite(value)) stop("Prediction score was not finite.", call. = FALSE)
        data.frame(fold = labels[j], log_score = value, message = NA_character_)
      }, error = function(err) {
        data.frame(fold = labels[j], log_score = NA_real_, message = conditionMessage(err))
      })
      if (audit_support) cbind(row, fold_sizes[[j]]) else row
    })
    cbind(grid[rep(i, length(training)), , drop = FALSE], do.call(rbind, rows))
  })
  loss <- vapply(audit, function(fold_table) -sum(fold_table$log_score), numeric(1L))
  table <- cbind(grid, blocked_cv = loss, status = ifelse(is.finite(loss), "ok", "incomplete"))
  complete <- all(is.finite(loss))
  fits <- do.call(rbind, audit)
  rownames(fits) <- NULL
  result <- list(table = table, folds = fits, criterion = "blocked_cv", winner = NULL,
                 ties = integer(), complete = complete, provisional = FALSE,
                 selected_fit = NULL, selected_ranks = NULL, refit_message = NULL)
  if (!complete) return(result)
  ties <- which(loss - min(loss) <= tie_atol)
  winner <- .lv_rank_winner(grid, ties)
  result$ties <- ties
  result$winner <- winner
  result$selected_ranks <- as.list(grid[winner, , drop = FALSE])
  result$selected_fit <- tryCatch({
    full <- refit(result$selected_ranks)
    if (!isTRUE(full$converged)) stop("Full-data refit did not converge.", call. = FALSE)
    if (!is.null(full$diagnostic)) stop(full$diagnostic, call. = FALSE)
    full$fit
  }, error = function(err) {
    result$refit_message <<- conditionMessage(err)
    NULL
  })
  result
}
