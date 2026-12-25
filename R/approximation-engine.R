## Private adapter for the sealed VA-R3 and EVA Gate-1 research engines.
##
## This is deliberately not connected to gllvmTMB(), its fitted-object class,
## or likelihood-based model-comparison methods.  The result is a small common
## research contract, not a package fitting API.

## Shared predicates deliberately check the original values before coercion:
## as.integer() truncates fractions and turns overflow into NA with a warning.
.approximation_whole <- function(x, lower = 1, upper = .Machine$integer.max) {
  is.numeric(x) && is.null(dim(x)) && length(x) == 1L &&
    is.finite(x) && x >= lower && x <= upper && x == floor(x)
}

.approximation_flag <- function(x) {
  is.logical(x) && is.null(dim(x)) && length(x) == 1L && !is.na(x)
}

.approximation_named_list <- function(x) {
  is.list(x) && !is.data.frame(x) && is.null(dim(x)) &&
    (!length(x) || (!is.null(names(x)) && !anyNA(names(x)) &&
      all(nzchar(trimws(names(x)))) && !anyDuplicated(names(x))))
}

.approximation_ids <- function(x, size) {
  is.numeric(x) && is.null(dim(x)) && length(x) > 0L &&
    all(is.finite(x)) && all(x == floor(x)) && all(x >= 0 & x < size)
}

.approximation_choice <- function(x, choices, name) {
  x <- .approximation_engine_scalar_character(x, name)
  index <- pmatch(x, choices, duplicates.ok = TRUE)
  if (is.na(index)) {
    rlang::abort(c(
      sprintf("%s must identify one supported choice.", name),
      ">" = paste("Choose one of:", paste(choices, collapse = ", "))
    ))
  }
  choices[[index]]
}

.approximation_engine_regime <- function(engine) {
  engine <- .approximation_choice(engine, c("va_r3", "eva"), "engine")
  switch(engine,
    va_r3 = list(
      family = "binomial or Poisson",
      trials = "complete cells (binomial: integer n_trials >= 1; Poisson: no trials)",
      link = "logit or log",
      ## Stage 6: `unique = TRUE` is admitted as a trait-diagonal Psi tier,
      ## which Design 106 Proposition 2 makes exact rather than approximate.
      ## The description is a string rather than FALSE because the honest
      ## answer is no longer a single flag.
      unique = "FALSE, or TRUE as an exact trait-diagonal Psi tier (Design 106 Prop. 2)",
      ## Stage 7: an extra tier may carry a STRUCTURED prior through a shared
      ## sparse precision (`structured = list(Ainv = ...)`), which is the
      ## phylogenetic / pedigree / dense-kernel case. Tier 1 stays the ordinary
      ## latent tier, and the SPDE case is NOT admitted: its precision depends
      ## on an estimated kappa, so its log-determinant is not a data constant
      ## (Design 106 s3.4) and a node-factorised q is a poor approximation
      ## under the multi-node A_proj loading (s3.6).
      covariance = paste(
        "ordinary latent loadings, optionally plus dense or trait-diagonal",
        "extra tiers; an extra tier may take a structured prior from one",
        "shared fixed sparse precision (phylo/pedigree/kernel); no SPDE"
      )
    ),
    eva = list(
      family = "binomial, Poisson, or Gaussian (identity, test-only)",
      trials = "complete cells (binomial: integer n_trials >= 1; Poisson: no trials)",
      link = "logit, log, or identity (Gaussian test anchor)",
      unique = FALSE,
      covariance = "ordinary latent loadings only",
      fixture_only = FALSE,
      legacy_fixture_evaluation_available = TRUE
    )
  )
}

.approximation_engine_result <- function(engine, objective_type, diagnostics,
                                         provenance, score, fixed = list(),
                                         fitted = list(), status = NA_character_,
                                         evaluation = list(),
                                         engine_result = NULL) {
  structure(list(
    engine = engine,
    objective_type = objective_type,
    research_only = TRUE,
    admitted_regime = .approximation_engine_regime(engine),
    diagnostics = diagnostics,
    provenance = provenance,
    score = score,
    fixed = fixed,
    fitted = fitted,
    status = status,
    evaluation = evaluation,
    engine_result = engine_result
  ), class = "gllvmTMB_approximation_result")
}

.approximation_engine_scalar_character <- function(x, name) {
  if (!is.character(x) || !is.null(dim(x)) || length(x) != 1L ||
      is.na(x) || !nzchar(trimws(x))) {
    rlang::abort(c(
      paste0(name, " must be one non-missing character string."),
      ">" = paste0("Supply a single non-empty string for ", name, ".")
    ))
  }
  x
}

## Check only the common data contract here. Family-specific response domains,
## optional tiers and likelihood details remain the native validators' job.
.approximation_validate_rows <- function(y, X, unit_id, trait_id, q,
                                         N = NULL, T = NULL, n_trials = NULL,
                                         is_y_observed = NULL) {
  n <- length(y)
  if (!is.numeric(y) || !is.null(dim(y)) || !n ||
      !is.matrix(X) || !is.numeric(X) || nrow(X) != n ||
      any(!is.finite(X)) || length(unit_id) != n || length(trait_id) != n) {
    rlang::abort(c(
      "The response, design matrix, unit_id and trait_id must have matching non-empty rows.",
      ">" = "Supply a numeric response vector, a finite numeric X matrix and one pair of IDs per response."
    ))
  }
  if (!.approximation_whole(q) ||
      (!is.null(N) && !.approximation_whole(N)) ||
      (!is.null(T) && !.approximation_whole(T))) {
    rlang::abort(c(
      "q, N and T must be positive finite integer dimensions.",
      ">" = "Supply one positive integer rank and positive integer dimensions, or omit N and T."
    ))
  }
  if (!.approximation_ids(unit_id, N %||% .Machine$integer.max) ||
      !.approximation_ids(trait_id, T %||% .Machine$integer.max)) {
    rlang::abort(c(
      "unit_id and trait_id must contain valid zero-based integer indices.",
      ">" = "Use one finite integer ID per row in 0:(N - 1) and 0:(T - 1), respectively."
    ))
  }
  n_units <- N %||% (max(unit_id) + 1)
  n_traits <- T %||% (max(trait_id) + 1)
  if (q > n_traits) {
    rlang::abort(c(
      "The latent rank q exceeds the number of traits.",
      ">" = "Choose a positive integer q no larger than T."
    ))
  }
  if (as.double(n_units) * n_traits != n ||
      anyDuplicated(as.double(unit_id) * n_traits + trait_id)) {
    rlang::abort(c(
      "The design requires exactly one observation per unit-trait cell.",
      ">" = "Supply a complete crossed design with no duplicate or missing cells."
    ))
  }
  observed <- rep.int(TRUE, n)
  if (!is.null(is_y_observed)) {
    if (!(is.logical(is_y_observed) || is.numeric(is_y_observed)) ||
        !is.null(dim(is_y_observed)) || length(is_y_observed) != n ||
        anyNA(is_y_observed) || any(!is_y_observed %in% 0:1)) {
      rlang::abort(c(
        "is_y_observed must be a complete binary mask aligned with y.",
        ">" = "Supply one TRUE/FALSE or 0/1 observation indicator per response."
      ))
    }
    observed <- as.logical(is_y_observed)
  }
  if (any(!is.finite(y[observed]))) {
    rlang::abort(c(
      "Observed responses must be finite.",
      ">" = "Correct non-finite observations or mark missing responses in is_y_observed."
    ))
  }
  if (!is.null(n_trials) && (!is.numeric(n_trials) || !is.null(dim(n_trials)) ||
      length(n_trials) != n)) {
    rlang::abort(c(
      "n_trials must be a numeric vector aligned with y.",
      ">" = "Supply one trial count per response, or NULL for a family without trials."
    ))
  }
  invisible(TRUE)
}

.approximation_validate_controls <- function(control, rebuild, silent) {
  if (!.approximation_named_list(control)) {
    rlang::abort(c(
      "The approximation-engine control must be a uniquely named list.",
      ">" = "Supply list() or a list of uniquely named native optimizer controls."
    ))
  }
  if (!.approximation_flag(rebuild) || !.approximation_flag(silent)) {
    rlang::abort(c(
      "rebuild and silent must each be one non-missing logical value.",
      ">" = "Set each flag to TRUE or FALSE."
    ))
  }
  for (key in intersect(names(control), c("eval.max", "iter.max", "maxit", "trace"))) {
    if (!.approximation_whole(control[[key]], lower = 0)) {
      rlang::abort(c(
        sprintf("Native optimizer control %s must be one non-negative integer.", key),
        ">" = "Use a finite whole number within the R integer range."
      ))
    }
  }
  invisible(TRUE)
}

.approximation_engine_va_r3_fit <- function(
    y, n_trials, X, unit_id, trait_id, q,
    N = NULL, T = NULL, family = "binomial", link = "logit",
    unique = FALSE, psi = FALSE, structured = FALSE, provider = NULL,
    lv = FALSE, missing = FALSE, H = 7L,
    rank_source = c("fixed_fixture", "ml_bic"), fixed_global = NULL,
    source = NULL, rebuild = FALSE,
    control = list(eval.max = 2000L, iter.max = 2000L), silent = TRUE,
    eval_method = c("auto", "jj", "gh"),
    match_laplace_residual_sd = FALSE,
    is_y_observed = NULL,
    family_codes = NULL,
    link_ids = NULL,
    n_ordinal_cuts_per_trait = NULL,
    ordinal_offset_per_trait = NULL,
    ordinal_log_increments_start = NULL,
    fixed_tweedie_power = NULL,
    fixed_student_df = NULL,
    extra_tiers = NULL,
    optimizer = "auto", optimizer_args = list(),
    optimizer_request = NULL, va_polish = TRUE) {
  eval_method <- if (base::missing(eval_method)) "auto" else
    .approximation_choice(eval_method, c("auto", "jj", "gh"), "eval_method")
  rank_source <- if (base::missing(rank_source)) "fixed_fixture" else
    .approximation_choice(rank_source, c("fixed_fixture", "ml_bic"), "rank_source")
  family <- .approximation_engine_scalar_character(family, "family")
  link <- .approximation_engine_scalar_character(link, "link")
  optimizer <- .approximation_engine_scalar_character(optimizer, "optimizer")
  if (!is.null(optimizer_request)) {
    optimizer_request <- .approximation_engine_scalar_character(optimizer_request, "optimizer_request")
  }
  if (!optimizer %in% c("auto", "nlminb", "bfgs", "lbfgsb") ||
      !.approximation_named_list(optimizer_args) || !.approximation_flag(va_polish)) {
    rlang::abort(c(
      "Invalid VA-R3 optimizer, optimizer_args or va_polish specification.",
      ">" = "Choose auto, nlminb, bfgs or lbfgsb; use a uniquely named argument list and a logical polish flag."
    ))
  }
  if (!.approximation_whole(H)) {
    rlang::abort(c(
      "H must be one positive finite integer quadrature order.",
      ">" = "Supply a positive whole number of quadrature nodes."
    ))
  }
  .approximation_validate_controls(control, rebuild, silent)
  ## Design 108 Gate A Stage 6 lifted the `unique` refusal here IN LOCKSTEP
  ## with .va_r3_validate_data() (R/va-r3-proto.R), and Stage 7 lifts the
  ## `structured` one the same way. Two copies of one gate that disagree is
  ## worse than either: this adapter would refuse a model the engine admits,
  ## or -- after the engine relaxed -- admit one silently by a different route.
  ## `unique`/`psi` travel through to the validator, which turns them into a
  ## trait-diagonal Psi tier; `structured` now travels through as the shared
  ## sparse precision a `structured = TRUE` extra tier attaches to. `provider`,
  ## `lv` and `missing` are still refused there, unchanged.
  ##
  ## This does NOT open the public route. R/integration-fence.R still refuses
  ## `unique = TRUE` and every phylo/spatial term under `integration = "va"`,
  ## and nothing in this arc touched it: there is no VA recovery evidence for a
  ## multi-tier, diag(psi) or phylogenetic model, and the fence is where that
  ## evidence gate lives.
  if (is.null(family_codes)) {
    if (!is.null(link_ids)) {
      rlang::abort(c(
        "link_ids cannot be supplied without family_codes.",
        ">" = "Supply both row-level code vectors or use scalar family and link arguments."
      ))
    }
    expected_link <- switch(family,
      binomial = "logit", poisson = "log",
      gaussian = "identity", gaussian_anchor = "identity",
      NA_character_
    )
    if (is.na(expected_link) || !identical(link, expected_link)) {
      rlang::abort(c(
        "VA-R3 admits dense binomial-logit, Poisson-log, or Gaussian-identity data.",
        ">" = "Select a supported family and its corresponding link."
      ))
    }
    if (identical(eval_method, "jj") && !identical(family, "binomial")) {
      rlang::abort(c(
        "eval_method = \"jj\" (Jaakkola-Jordan/PG bound) is only defined for the binomial family.",
        ">" = "Use eval_method = 'gh' for this family."
      ))
    }
  } else {
    link_ids <- link_ids %||% rep.int(0L, length(family_codes))
    if (length(link_ids) != length(family_codes)) {
      rlang::abort(c(
        "link_ids must have the same length as family_codes.",
        ">" = "Supply one link ID for each family code."
      ))
    }
    if (length(family_codes) != length(y) ||
        !.approximation_ids(family_codes, 16L) || !.approximation_ids(link_ids, 3L) ||
        any(family_codes != 1L & link_ids != 0L)) {
      rlang::abort(c(
        "Invalid VA-R3 family_codes or link_ids for the response rows.",
        ">" = "Use one family ID 0 through 15 per row; only binomial admits nonzero link IDs 1 and 2."
      ))
    }
    family_codes <- as.integer(family_codes)
    link_ids <- as.integer(link_ids)
    if (identical(eval_method, "jj") &&
        !(all(family_codes == 1L) && all(link_ids == 0L))) {
      rlang::abort(c(
        "eval_method = \"jj\" (Jaakkola-Jordan/PG bound) is only defined for pure binomial-logit VA fits.",
        ">" = "Use eval_method = 'gh' for mixed families or other links."
      ))
    }
  }

  .approximation_validate_rows(y, X, unit_id, trait_id, q, N, T, n_trials, is_y_observed)
  n_traits <- T %||% (max(trait_id) + 1)
  for (field in c("fixed_tweedie_power", "fixed_student_df")) {
    value <- if (field == "fixed_tweedie_power") fixed_tweedie_power else fixed_student_df
    if (is.null(value)) next
    ## Bare NA and rep(NA, n_traits) are logical all-free specifications.
    if (is.logical(value) && is.null(dim(value)) && all(is.na(value))) {
      value <- as.numeric(value)
      if (field == "fixed_tweedie_power") {
        fixed_tweedie_power <- value
      } else {
        fixed_student_df <- value
      }
    }
    upper <- if (field == "fixed_tweedie_power") 2 else Inf
    if (!is.numeric(value) || !is.null(dim(value)) || length(value) != n_traits ||
        any(is.nan(value)) || any(!is.na(value) &
          (!is.finite(value) | value <= 1 | value >= upper))) {
      rlang::abort(c(
        sprintf("Invalid per-trait %s values.", field),
        ">" = "Supply one NA for each free parameter or a finite fixed value in its family domain (1 < power < 2; df > 1)."
      ))
    }
  }
  ## Validate before .va_r3_fit() can construct a quadrature objective.
  .va_r3_validate_data(
    y = y, n_trials = n_trials, X = X, unit_id = unit_id,
    trait_id = trait_id, q = q, N = N, T = T,
    family = family, link = link, unique = unique,
    psi = psi, structured = structured, provider = provider, lv = lv,
    missing = missing, is_y_observed = is_y_observed,
    family_codes = family_codes, link_ids = link_ids,
    n_ordinal_cuts_per_trait = n_ordinal_cuts_per_trait,
    ordinal_offset_per_trait = ordinal_offset_per_trait,
    ordinal_log_increments_start = ordinal_log_increments_start,
    extra_tiers = extra_tiers
  )
  started <- proc.time()[["elapsed"]]
  raw <- .va_r3_fit(
    y = y, n_trials = n_trials, X = X, unit_id = unit_id,
    trait_id = trait_id, q = q, N = N, T = T,
    family = family, link = link, unique = unique,
    psi = psi, structured = structured, provider = provider, lv = lv,
    missing = missing, H = H, rank_source = rank_source,
    fixed_global = fixed_global, source = source, rebuild = rebuild,
    control = control, silent = silent, eval_method = eval_method,
    match_laplace_residual_sd = match_laplace_residual_sd,
    is_y_observed = is_y_observed, family_codes = family_codes,
    link_ids = link_ids,
    n_ordinal_cuts_per_trait = n_ordinal_cuts_per_trait,
    ordinal_offset_per_trait = ordinal_offset_per_trait,
    ordinal_log_increments_start = ordinal_log_increments_start,
    fixed_tweedie_power = fixed_tweedie_power,
    fixed_student_df = fixed_student_df,
    extra_tiers = extra_tiers,
    optimizer = optimizer,
    optimizer_args = optimizer_args,
    optimizer_request = optimizer_request,
    va_polish = va_polish
  )
  elapsed <- proc.time()[["elapsed"]] - started
  best <- raw$best %||% list()

  .approximation_engine_result(
    engine = "va_r3",
    objective_type = raw$objective_type %||% "ELBO_GH",
    diagnostics = list(
      status = raw$status %||% NA_character_,
      convergence = best$convergence %||% NA_integer_,
      max_abs_gradient = best$max_abs_gradient %||% NA_real_,
      runtime_seconds = elapsed,
      health = raw$health %||% NULL
    ),
    provenance = list(
      implementation = "R/va-r3-proto.R",
      source_commit = raw$source_commit %||% NA_character_,
      source_checksum = raw$source_checksum %||% NA_character_,
      rank_source = raw$rank_source %||% NA_character_,
      eval_method = raw$eval_method %||% NA_character_
    ),
    score = list(
      negative_elbo_gh = best$objective %||% NA_real_,
      direction = "minimize",
      model_selection_comparable = FALSE
    ),
    fixed = list(global = raw$fixed_global %||% FALSE),
    fitted = list(
      q = raw$q %||% q,
      parameters = best$par %||% NULL,
      objective_constructed = raw$objective_constructed %||% !is.null(raw$objective)
    ),
    status = raw$status %||% NA_character_,
    engine_result = raw
  )
}

.approximation_engine_eva_helpers <- function() {
  required <- c(".eva_fixture", ".eva_make_objective", ".eva_evaluate")
  present <- vapply(required, exists, logical(1), envir = environment(),
                    inherits = TRUE)
  if (!all(present)) {
    rlang::abort(c(
      "The sealed EVA Gate-1 helpers are unavailable; EVA cannot construct an objective.",
      ">" = "Install a package build containing the sealed EVA Gate-1 helpers."
    ))
  }
  mget(required, envir = environment(), inherits = TRUE)
}

.approximation_engine_validate_eva_fixture <- function(x) {
  required <- c("y", "X", "unit_id", "trait_id", "N", "T", "q")
  if (!.approximation_named_list(x) || !all(required %in% names(x))) {
    rlang::abort(c(
      "EVA requires a complete sealed Gate-1 fixture.",
      ">" = "Supply a uniquely named list containing y, X, unit_id, trait_id, N, T and q."
    ))
  }
  N <- x$N
  T <- x$T
  if (!.approximation_whole(N) || !.approximation_whole(T) ||
      !.approximation_whole(x$q, upper = T) ||
      !is.numeric(x$y) || !is.null(dim(x$y)) || !length(x$y) ||
      any(!is.finite(x$y)) || any(!(x$y %in% c(0, 1))) ||
      !is.matrix(x$X) || !is.numeric(x$X) || any(!is.finite(x$X)) ||
      nrow(x$X) != length(x$y) || length(x$unit_id) != length(x$y) ||
      length(x$trait_id) != length(x$y)) {
    rlang::abort(c(
      "EVA admits only complete Bernoulli-logit Gate-1 fixture data.",
      ">" = "Use positive integer N and T, integer rank 1 <= q <= T, binary y and a finite numeric X with matching rows."
    ))
  }
  ## Bounds must be checked separately: (-1, T) aliases (0, 0) in a
  ## flattened index. Double arithmetic also avoids integer overflow.
  if (length(x$y) != as.double(N) * T ||
      !.approximation_ids(x$unit_id, N) || !.approximation_ids(x$trait_id, T) ||
      anyDuplicated(as.double(x$unit_id) * T + x$trait_id)) {
    rlang::abort(c(
      "EVA admits only one complete Bernoulli observation per unit-trait cell.",
      ">" = "Use each zero-based unit/trait pair exactly once, with no fractional or out-of-range IDs."
    ))
  }
  invisible(x)
}

.approximation_engine_eva_fit_fixture <- function(
    fixture = c("bernoulli", "bernoulli_q2"), family = "bernoulli",
    link = "logit", unique = FALSE, rebuild = FALSE, silent = TRUE) {
  fixture <- if (missing(fixture)) "bernoulli" else
    .approximation_choice(fixture, c("bernoulli", "bernoulli_q2"), "fixture")
  .approximation_validate_controls(list(), rebuild, silent)
  family <- .approximation_engine_scalar_character(family, "family")
  link <- .approximation_engine_scalar_character(link, "link")
  if (!identical(family, "bernoulli") || !identical(link, "logit") ||
      !identical(unique, FALSE)) {
    rlang::abort(c(
      "EVA admits only complete Bernoulli-logit data with unique = FALSE.",
      ">" = "Use family = 'bernoulli', link = 'logit' and unique = FALSE for sealed fixtures."
    ))
  }
  helpers <- .approximation_engine_eva_helpers()
  x <- helpers[[".eva_fixture"]](fixture)
  .approximation_engine_validate_eva_fixture(x)

  ## The sealed Gate-1 driver is evaluation-only: no optimisation or Gate-2R.
  started <- proc.time()[["elapsed"]]
  objective <- helpers[[".eva_make_objective"]](
    fixture = fixture, rebuild = rebuild, silent = silent
  )
  evaluated <- helpers[[".eva_evaluate"]](objective, gradient = TRUE)
  elapsed <- proc.time()[["elapsed"]] - started
  provenance <- attr(objective, "eva_provenance") %||% list()
  report <- objective$report(objective$par)

  .approximation_engine_result(
    engine = "eva",
    objective_type = provenance$objective_type %||% "EVA_TAYLOR2",
    diagnostics = list(
      status = "evaluated_fixed_gate1_fixture",
      convergence = NA_integer_,
      max_abs_gradient = max(abs(evaluated$gradient)),
      runtime_seconds = elapsed
    ),
    provenance = c(
      list(implementation = "R/eva-proto.R", fixture = fixture),
      provenance
    ),
    score = list(
      negative_ell_eva_taylor2 = evaluated$value,
      direction = "minimize",
      model_selection_comparable = FALSE
    ),
    fixed = list(parameters = objective$par, fixture = x),
    fitted = list(
      available = FALSE,
      reason = "EVA Gate-1 is a fixed-coordinate evaluation, not a fitted result."
    ),
    status = "evaluated_fixed_gate1_fixture",
    evaluation = list(
      negative_ell_eva_taylor2 = evaluated$value,
      max_abs_gradient = max(abs(evaluated$gradient)),
      report = report
    ),
    engine_result = list(objective = objective, evaluation = evaluated)
  )
}

## Data-accepting EVA fit, mirroring .approximation_engine_va_r3_fit()'s
## contract shape. Dispatch on `fixture`: when a fixture name is supplied,
## the legacy fixed-coordinate Gate-1 evaluation path above still runs
## unchanged; otherwise this constructs and optimises an EVA objective from
## caller-supplied data via R/eva-proto.R's .eva_fit().
.approximation_engine_eva_fit <- function(
    y = NULL, n_trials = NULL, X = NULL, unit_id = NULL, trait_id = NULL,
    q = NULL, N = NULL, T = NULL, family = NULL, link = NULL,
    unique = FALSE, gaussian_sd = 1, fixture = NULL, source = NULL,
    rebuild = FALSE, control = list(eval.max = 2000L, iter.max = 2000L),
    silent = TRUE) {
  if (!is.null(fixture)) {
    if (any(!vapply(list(y, n_trials, X, unit_id, trait_id, q, N, T), is.null, logical(1L)))) {
      rlang::abort(c(
        "A sealed EVA fixture cannot be combined with caller-supplied data or dimensions.",
        ">" = "Specify the fixture alone, or omit fixture to fit the supplied data."
      ))
    }
    return(.approximation_engine_eva_fit_fixture(
      fixture = fixture, family = family %||% "bernoulli",
      link = link %||% "logit", unique = unique, rebuild = rebuild,
      silent = silent
    ))
  }

  family <- .approximation_engine_scalar_character(family %||% "binomial", "family")
  link <- .approximation_engine_scalar_character(
    link %||% switch(family, binomial = "logit", poisson = "log",
                     gaussian_anchor = "identity", "logit"),
    "link"
  )
  expected_link <- switch(family, binomial = "logit", poisson = "log",
                          gaussian_anchor = "identity", NA_character_)
  if (is.na(expected_link) || !identical(link, expected_link) ||
      !identical(unique, FALSE)) {
    rlang::abort(c(
      "EVA admits only complete binomial-logit, Poisson-log, or Gaussian-identity data with unique = FALSE.",
      ">" = "Choose a supported family/link pair and set unique = FALSE."
    ))
  }
  if (!is.numeric(gaussian_sd) || !is.null(dim(gaussian_sd)) ||
      length(gaussian_sd) != 1L || !is.finite(gaussian_sd) || gaussian_sd <= 0) {
    rlang::abort(c(
      "gaussian_sd must be one positive finite number.",
      ">" = "Supply a strictly positive Gaussian standard deviation."
    ))
  }
  .approximation_validate_controls(control, rebuild, silent)
  .approximation_validate_rows(y, X, unit_id, trait_id, q, N, T, n_trials)

  started <- proc.time()[["elapsed"]]
  raw <- .eva_fit(
    y = y, n_trials = n_trials, X = X, unit_id = unit_id, trait_id = trait_id,
    q = q, N = N, T = T, family = family, link = link, unique = FALSE,
    gaussian_sd = gaussian_sd, source = source, rebuild = rebuild,
    control = control, silent = silent
  )
  elapsed <- proc.time()[["elapsed"]] - started
  best <- raw$best %||% list()

  .approximation_engine_result(
    engine = "eva",
    objective_type = raw$objective_type %||% "EVA_TAYLOR2",
    diagnostics = list(
      status = raw$status %||% NA_character_,
      convergence = best$convergence %||% NA_integer_,
      max_abs_gradient = best$max_abs_gradient %||% NA_real_,
      runtime_seconds = elapsed
    ),
    provenance = list(
      implementation = "R/eva-proto.R",
      source_commit = raw$source_commit %||% NA_character_,
      source_checksum = raw$source_checksum %||% NA_character_
    ),
    score = list(
      negative_ell_eva_taylor2 = best$objective %||% NA_real_,
      direction = "minimize",
      model_selection_comparable = FALSE
    ),
    fixed = list(),
    fitted = list(
      q = raw$q %||% q,
      parameters = best$par %||% NULL,
      objective_constructed = !is.null(raw$objective)
    ),
    status = raw$status %||% NA_character_,
    engine_result = raw
  )
}

.approximation_engine_fit <- function(engine = c("va_r3", "eva"), ...) {
  engine <- if (missing(engine)) "va_r3" else
    .approximation_choice(engine, c("va_r3", "eva"), "engine")
  switch(engine,
    va_r3 = .approximation_engine_va_r3_fit(...),
    eva = .approximation_engine_eva_fit(...)
  )
}
