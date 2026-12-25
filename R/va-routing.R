## Translation layer: the formula/data API -> the variational (VA-R3) engine.
##
## `gllvmTMB(control = gllvmTMBcontrol(integration = "va"))` is an opt-in
## research route. This file is the ONLY connection between the package's
## formula API and `.approximation_engine_fit()`. It is R-side only: Design 72
## s7 keeps TMB / likelihood changes with the maintainer and Codex, never here.
##
## The governing property is NO SILENT FALLBACK. Every path below either
## returns a variational fit or aborts. None returns a Laplace fit, and none
## quietly drops model structure the engine cannot represent -- a dropped
## phylo / spatial / random-intercept term would still report a healthy status
## while fitting a different model than the one the user wrote.


## Which covstruct is the ordinary latent (low-rank) term the engine fits?
##
## `latent()` is desugared to `rr()` before the parser sees it (R/brms-sugar.R).
## Two other things also produce `kind == "rr"` and are NOT what the engine's
## scalar-`q` signature represents:
##   * `.dep = TRUE` -- dep() / animal_dep(): a FULL-RANK unstructured Cholesky
##     with `d` resolved to n_traits, not a low-rank factor model.
##   * `.latent_augmented = TRUE` -- latent(1 + x | g): the B-tier
##     reaction-norm engine, whose loadings are over the augmented
##     (intercept, slope) x trait vector rather than the intercept-only Lambda.
.va_route_ordinary_rr_idx <- function(covstructs) {
  which(vapply(covstructs, function(cs) {
    identical(cs$kind, "rr") &&
      !isTRUE(cs$extra$.dep) &&
      !isTRUE(cs$extra$.latent_augmented)
  }, logical(1L)))
}

## `.envir` defaults to the CALLER's frame so that cli's `{}` interpolation
## resolves against the variables the message actually refers to, rather than
## against this function's own (empty) frame.
.va_route_abort <- function(msg, hint, .envir = parent.frame()) {
  cli::cli_abort(c(
    "{.code integration = \"va\"} does not admit this model.",
    "x" = msg,
    "i" = hint,
    ">" = "Use {.code integration = \"laplace\"} (the default) for this fit."
  ), call = NULL, .envir = .envir)
}

## Translate the package's existing optimiser controls to the VA primary
## solver. Omitted `optimizer` is deliberately distinct from explicit
## `optimizer = "nlminb"`: the former keeps the VA family registry's `auto`
## policy, while the latter pins nlminb.
.va_route_optimizer_spec <- function(control) {
  if (!.approximation_named_list(control)) {
    rlang::abort(c(
      "VA optimizer controls must be a uniquely named list.",
      ">" = "Supply a control list with distinct, non-empty field names."
    ))
  }
  optimizer <- control[["optimizer"]] %||% "nlminb"
  if (is.character(optimizer) && is.null(dim(optimizer))) optimizer <- unname(optimizer)
  explicit <- control[["optimizer_explicit"]] %||% FALSE
  opt_args <- control[["optArgs"]] %||% list()
  va_polish <- control[["va_polish"]] %||% TRUE

  if (!.approximation_flag(va_polish)) {
    rlang::abort(c(
      "`va_polish` must be one non-missing logical value.",
      ">" = "Set va_polish to TRUE or FALSE."
    ))
  }
  if (!.approximation_flag(explicit)) {
    rlang::abort(c(
      "optimizer_explicit must be one non-missing logical value.",
      ">" = "Set optimizer_explicit to TRUE for an explicitly selected solver or FALSE for auto."
    ))
  }
  if (!identical(optimizer, "nlminb") && !identical(optimizer, "optim")) {
    rlang::abort(c(
      "VA `optimizer` must be \"nlminb\" or \"optim\".",
      ">" = "Choose one supported optimizer or omit optimizer to retain the automatic policy."
    ))
  }
  if (!.approximation_named_list(opt_args)) {
    rlang::abort(c(
      "`optArgs` must be a uniquely named list for VA optimisation.",
      ">" = "Use list() or give each optimizer argument a distinct non-empty name."
    ))
  }
  if (!explicit) {
    if (length(opt_args)) {
      cli::cli_abort(c(
        "VA optimiser controls in {.arg optArgs} require an explicit {.arg optimizer}.",
        ">" = "Name {.code optimizer = \"nlminb\"} or {.code optimizer = \"optim\"} to select a native solver."
      ))
    }
    return(list(requested = "auto", primary = "auto", opt_args = list(),
                control = list(eval.max = 2000L, iter.max = 2000L),
                va_polish = va_polish))
  }

  ## Validate before modifyList() can silently discard unnamed entries or
  ## collapse duplicated names. Exact extraction avoids partial matching.
  supplied_control <- opt_args[["control"]] %||% list()
  if (!.approximation_named_list(supplied_control)) {
    rlang::abort(c(
      "The native optimiser `control` must be a uniquely named list.",
      ">" = "Supply optArgs = list(control = list(...)) with distinct non-empty control names."
    ))
  }
  if (identical(optimizer, "nlminb")) {
    allowed <- c("control", "lower", "upper", "scale")
    if (length(setdiff(names(opt_args), allowed))) {
      cli::cli_abort(c(
        "VA {.val nlminb} does not accept these {.arg optArgs}: {.val {paste(setdiff(names(opt_args), allowed), collapse = ', ')}}.",
        "i" = "Use only {.code control}, {.code lower}, {.code upper}, and {.code scale}."
      ))
    }
    native_control <- utils::modifyList(
      list(eval.max = 2000L, iter.max = 2000L), supplied_control
    )
    allowed_control <- c("eval.max", "iter.max", "trace", "abs.tol", "rel.tol",
                         "x.tol", "xf.tol", "step.min", "diff.g")
    method <- "nlminb"
  } else if (identical(optimizer, "optim")) {
    method <- opt_args[["method"]] %||% "BFGS"
    if (is.character(method) && is.null(dim(method))) method <- unname(method)
    if (!identical(method, "BFGS") && !identical(method, "L-BFGS-B")) {
      rlang::abort(c(
        "VA \"optim\" supports only \"BFGS\" or \"L-BFGS-B\".",
        ">" = "Supply one method string in optArgs, either 'BFGS' or 'L-BFGS-B'."
      ))
    }
    allowed <- c("method", "control", if (identical(method, "L-BFGS-B")) c("lower", "upper"))
    if (length(setdiff(names(opt_args), allowed))) {
      cli::cli_abort(c(
        "VA {.val optim} does not accept these {.arg optArgs}: {.val {paste(setdiff(names(opt_args), allowed), collapse = ', ')}}.",
        "i" = "The primary solver does not use a Hessian argument; L-BFGS-B alone accepts bounds."
      ))
    }
    native_control <- utils::modifyList(
      list(maxit = 2000L), supplied_control
    )
    allowed_control <- if (identical(method, "BFGS")) {
      c("trace", "fnscale", "parscale", "ndeps", "maxit", "abstol", "reltol",
        "alpha", "beta", "gamma", "REPORT", "type")
    } else {
      c("trace", "fnscale", "parscale", "ndeps", "maxit", "abstol", "factr",
        "pgtol", "lmm", "REPORT")
    }
  } else {
    cli::cli_abort("VA {.arg optimizer} must be {.val nlminb} or {.val optim}.")
  }

  if (!is.list(native_control) || (length(native_control) &&
      (is.null(names(native_control)) || any(!nzchar(names(native_control))) ||
       anyDuplicated(names(native_control))))) {
    cli::cli_abort("The native optimiser {.arg control} must be a uniquely named list.")
  }
  bad_control <- setdiff(names(native_control), allowed_control)
  if (length(bad_control)) {
    cli::cli_abort(c(
      "Unsupported native control for {.val {method}}: {.val {paste(bad_control, collapse = ', ')}}.",
      ">" = "Use controls accepted by the selected native R optimiser."
    ))
  }
  for (name in names(native_control)) {
    value <- native_control[[name]]
    vector_control <- name %in% c("parscale", "ndeps")
    malformed <- if (vector_control) {
      !is.numeric(value) || !length(value) || anyNA(value) || any(!is.finite(value))
    } else {
      !(is.numeric(value) || is.logical(value)) || length(value) != 1L ||
        is.na(value) || (is.numeric(value) && !is.finite(value))
    }
    if (malformed || !is.null(dim(value))) {
      rlang::abort(c(
        sprintf("Native optimiser control `%s` has an invalid type, length, or non-finite value.", name),
        ">" = "Supply finite scalar controls, or finite numeric vectors for parscale and ndeps."
      ))
    }
    if (name %in% c("eval.max", "iter.max", "maxit", "trace", "REPORT", "type", "lmm") &&
        !.approximation_whole(value, lower = 0)) {
      rlang::abort(c(
        sprintf("Native optimiser control `%s` must be one non-negative integer.", name),
        ">" = "Use a whole number between zero and the R integer maximum."
      ))
    }
    if (name %in% c("REPORT", "lmm") && value == 0) {
      rlang::abort(c(
        sprintf("Native optimiser control `%s` must be positive.", name),
        ">" = "Supply an integer of at least one."
      ))
    }
    if (name %in% c("abs.tol", "rel.tol", "x.tol", "xf.tol", "step.min", "diff.g",
                    "reltol", "factr", "pgtol") && (!is.numeric(value) || value < 0)) {
      rlang::abort(c(
        sprintf("Native optimiser control `%s` must be a non-negative finite number.", name),
        ">" = "Supply a numeric tolerance greater than or equal to zero."
      ))
    }
  }
  for (name in intersect(c("lower", "upper", "scale"), names(opt_args))) {
    value <- opt_args[[name]]
    if (!is.numeric(value) || !is.null(dim(value)) || !length(value) || anyNA(value) ||
        (name == "scale" && any(!is.finite(value))) ||
        (name == "lower" && any(value == Inf)) ||
        (name == "upper" && any(value == -Inf))) {
      rlang::abort(c(
        paste0("VA optArgs$", name, " must be a non-empty numeric vector with valid bounds/scale values."),
        ">" = "Use finite positive scales, finite bounds, -Inf for open lower bounds or Inf for open upper bounds."
      ))
    }
  }
  if ("scale" %in% names(opt_args) && any(opt_args$scale <= 0)) {
    rlang::abort(c(
      "VA `optArgs$scale` entries must be positive.",
      ">" = "Use strictly positive finite scale values."
    ))
  }
  if (all(c("lower", "upper") %in% names(opt_args))) {
    lower <- opt_args[["lower"]]
    upper <- opt_args[["upper"]]
    if ((length(lower) != length(upper) && min(length(lower), length(upper)) != 1L) ||
        any(lower > upper)) {
      rlang::abort(c(
        "VA optimizer bounds have incompatible lengths or lower exceeds upper.",
        ">" = "Use scalar or equally sized bounds, with lower <= upper at every coordinate."
      ))
    }
  }
  if (identical(optimizer, "optim")) {
    for (name in intersect(c("fnscale", "parscale", "ndeps"), names(native_control))) {
      value <- native_control[[name]]
      if (!is.numeric(value) || !length(value) || anyNA(value) ||
          any(!is.finite(value)) || any(value <= 0)) {
        cli::cli_abort("Native optimiser control {.arg {name}} must contain positive finite numeric values.")
      }
    }
  }

  list(requested = if (identical(optimizer, "optim")) method else "nlminb",
       primary = if (identical(optimizer, "optim")) {
         if (identical(method, "BFGS")) "bfgs" else "lbfgsb"
       } else "nlminb",
       opt_args = opt_args, control = native_control, va_polish = va_polish)
}

## Resolve family / link vectors for the fence and VA engine (Design 108 Stage 2).
## Mixed families are admitted when every row maps to a fenced VA family/link.
.va_route_family_link <- function(family_per_row, family_id_vec, link_id_vec) {
  if (!length(family_id_vec) || length(family_id_vec) != length(link_id_vec) ||
      length(family_id_vec) != length(family_per_row)) {
    .va_route_abort(
      "The family/link vectors do not align with the response rows.",
      "This is an internal routing error; no variational objective was built."
    )
  }
  if (!.approximation_ids(family_id_vec, 16L)) {
    .va_route_abort(
      "The model uses a non-scalar or unknown response family.",
      "The scalar VA programme admits Laplace family IDs 0 through 15; multinomial (16) is a separate coupled-softmax design."
    )
  }
  if (!.approximation_ids(link_id_vec, 3L)) {
    .va_route_abort(
      "A response uses a family/link pair the scalar variational engine does not recognise.",
      "Supply finite integer link IDs 0 through 2 without fractional or missing values."
    )
  }
  family_id_vec <- as.integer(family_id_vec)
  link_id_vec <- as.integer(link_id_vec)

  ## Design 110 uses the SAME family_id/link_id registry as the Laplace
  ## template. This removes the old VA-only enum where 3 meant NB2 and 4 meant
  ## binomial-probit. Link validity has already been checked by family_to_id()
  ## in fit-multi.R, but repeat the compact fail-closed check at this boundary
  ## because a direct internal caller can bypass that parser.
  expected_link_id <- ifelse(family_id_vec == 1L, link_id_vec, 0L)
  ok_link <- ifelse(family_id_vec == 1L, link_id_vec %in% 0:2L,
                    link_id_vec == expected_link_id)
  if (any(!ok_link)) {
    .va_route_abort(
      "A response uses a family/link pair the scalar variational engine does not recognise.",
      "Binomial uses link IDs 0=logit, 1=probit, 2=cloglog; every other admitted family uses its registered link ID 0."
    )
  }

  family_names <- c(
    "gaussian", "binomial", "poisson", "lognormal", "Gamma", "nbinom2",
    "tweedie", "Beta", "betabinomial", "student", "truncated_poisson",
    "truncated_nbinom2", "delta_lognormal", "delta_gamma",
    "ordinal_probit", "nbinom1"
  )
  fixed_links <- c(
    "identity", NA_character_, "log", "log", "log", "log", "log",
    "logit", "logit", "identity", "log", "log", "log", "log",
    "probit", "log"
  )
  fam_names <- family_names[family_id_vec + 1L]
  link_names <- fixed_links[family_id_vec + 1L]
  is_binomial <- family_id_vec == 1L
  link_names[is_binomial] <- c("logit", "probit", "cloglog")[
    link_id_vec[is_binomial] + 1L
  ]
  list(
    family = fam_names,
    link = link_names,
    family_codes = family_id_vec,
    link_ids = link_id_vec,
    is_mixed = length(unique(paste(family_id_vec, link_id_vec, sep = ":"))) > 1L
  )
}

## Preserve fixed family metadata carried by constructor objects. The Laplace
## route pins these same per-trait coordinates; dropping them here would make
## `integration = "va"` fit a different model without warning.
.va_route_fixed_family_parameters <- function(family_per_row, family_codes,
                                              trait_id, n_traits) {
  if (!.approximation_whole(n_traits) || !.approximation_ids(trait_id, n_traits) ||
      !.approximation_ids(family_codes, 16L) ||
      length(family_per_row) != length(trait_id) || length(family_codes) != length(trait_id)) {
    .va_route_abort(
      "Fixed family metadata does not align with the response traits.",
      "Supply one family constructor, family code and valid zero-based trait ID per row."
    )
  }
  collect <- function(code, field, label, lower, upper = Inf) {
    out <- rep(NA_real_, n_traits)
    for (t in seq_len(n_traits)) {
      rows <- which(trait_id == (t - 1L) & family_codes == code)
      if (!length(rows)) next
      if (!is.list(family_per_row) ||
          !all(vapply(family_per_row[rows], is.list, logical(1L)))) {
        .va_route_abort(
          "The fixed {.arg {field}} metadata for {label} is inconsistent within response {t}.",
          "Supply family constructor objects for every row of the response."
        )
      }
      raw <- lapply(family_per_row[rows], `[[`, field)
      supplied <- !vapply(raw, is.null, logical(1L))
      if (!any(supplied)) next
      malformed <- vapply(raw, function(value) {
        !is.null(value) && (!is.numeric(value) || !is.null(dim(value)) || length(value) != 1L)
      }, logical(1L))
      if (!all(supplied) || any(malformed)) {
        .va_route_abort(
          "The fixed {.arg {field}} metadata for {label} is inconsistent within response {t}.",
          "Use one common family constructor for every row of a response."
        )
      }
      values <- vapply(raw, as.numeric, numeric(1L))
      if (length(unique(values)) != 1L) {
        .va_route_abort(
          "The fixed {.arg {field}} metadata for {label} is inconsistent within response {t}.",
          "Use one common family constructor for every row of a response."
        )
      }
      value <- values[[1L]]
      if (!is.finite(value) || value <= lower || value >= upper) {
        .va_route_abort(
          "The fixed {.arg {field}} value for {label} is outside its parameter domain.",
          "Supply a finite value in ({lower}, {upper})."
        )
      }
      out[[t]] <- value
    }
    out
  }
  list(
    tweedie_power = collect(6L, "p", "tweedie()", 1, 2),
    student_df = collect(9L, "df", "student()", 1)
  )
}

.va_route_ordinal_metadata <- function(y, trait_id, family_codes,
                                       is_y_observed, n_traits) {
  if (!.approximation_whole(n_traits) || !is.numeric(y) || !is.null(dim(y)) ||
      !.approximation_ids(trait_id, n_traits) || !.approximation_ids(family_codes, 16L) ||
      length(trait_id) != length(y) || length(family_codes) != length(y)) {
    .va_route_abort(
      "Ordinal metadata does not align with the response rows.",
      "Supply one family code and one valid zero-based trait ID for every numeric response."
    )
  }
  if (!is.null(is_y_observed) &&
      (!(is.logical(is_y_observed) || is.numeric(is_y_observed)) ||
       !is.null(dim(is_y_observed)) || length(is_y_observed) != length(y) ||
       anyNA(is_y_observed) || any(!is_y_observed %in% 0:1))) {
    .va_route_abort(
      "The response observation mask does not align with y.",
      "Supply one non-missing logical or binary observation indicator per row."
    )
  }
  n_cuts <- integer(n_traits)
  offsets <- integer(n_traits)
  starts <- numeric(0)
  running <- 0L
  observed <- if (is.null(is_y_observed)) rep.int(TRUE, length(y)) else as.logical(is_y_observed)

  for (t in seq_len(n_traits)) {
    rows <- which(trait_id == (t - 1L))
    ordinal_rows <- rows[family_codes[rows] == 14L]
    offsets[t] <- running
    if (!length(ordinal_rows)) next
    if (length(ordinal_rows) != length(rows)) {
      .va_route_abort(
        "An ordinal-probit trait is mixed with another family within the same response.",
        "Ordinal cutpoints are trait-specific, so ordinal_probit must own every row of that trait."
      )
    }
    values <- y[ordinal_rows[observed[ordinal_rows]]]
    if (!length(values) || any(!is.finite(values)) ||
        any(values != round(values)) || any(values < 1)) {
      .va_route_abort(
        "An ordinal-probit response has no valid observed category set.",
        "Observed ordinal categories must be integers starting at 1."
      )
    }
    K <- max(values)
    if (K < 2L || length(unique(values)) < 2L) {
      .va_route_abort(
        "An ordinal-probit response has fewer than two observed categories.",
        "At least two categories are required to define an ordinal likelihood."
      )
    }
    if (K > .Machine$integer.max || K != length(unique(values))) {
      .va_route_abort(
        "An ordinal-probit response has no valid observed category set.",
        "Encode observed ordinal categories as consecutive integers starting at 1."
      )
    }
    K <- as.integer(K)
    n_cuts[t] <- K - 2L
    if (K > 2L) starts <- c(starts, rep(log(0.5), K - 2L))
    running <- running + K - 2L
  }
  list(
    n_ordinal_cuts_per_trait = n_cuts,
    ordinal_offset_per_trait = offsets,
    ordinal_log_increments_start = starts
  )
}

## The engine requires a DENSE crossed unit x trait design -- exactly one
## row per (unit, trait) cell (`.va_r3_validate_data()`, R/va-r3-proto.R). Long-
## format community data is frequently ragged, so this is checked here to give
## one clear message rather than a deep internal stop(). Design 107 keeps this
## dense layout under response="include" (masked cells remain as rows).
.va_route_check_complete_design <- function(unit_id, trait_id, n_units, n_traits) {
  if (!.approximation_whole(n_units) || !.approximation_whole(n_traits) ||
      length(unit_id) != length(trait_id) ||
      !.approximation_ids(unit_id, n_units) || !.approximation_ids(trait_id, n_traits)) {
    .va_route_abort(
      "The unit x response design is not complete: invalid unit or trait indices.",
      "Supply equally sized zero-based integer ID vectors within positive unit and response dimensions."
    )
  }
  cell <- as.double(unit_id) * n_traits + trait_id
  expected <- as.double(n_units) * n_traits
  ## With bounded IDs, cardinality and uniqueness prove completeness without
  ## allocating or sorting a second vector of all possible cells.
  if (length(cell) != expected || anyDuplicated(cell) != 0L) {
    ## `n_units` is `nlevels()`, which counts levels with no rows. When that is
    ## the cause, the count in the message above looks wrong to the user, so
    ## name the real problem instead of leaving them to find it.
    n_present <- length(unique(unit_id))
    hint <- if (n_present < n_units) {
      "The unit factor has {n_units - n_present} level{?s} with no rows at all.
       {.code droplevels()} on the data will remove them; note this also
       changes the unit count the {.code n >= 100} admission check sees."
    } else {
      "Ragged designs (a response not measured at every unit) are outside the
       evidenced region. This is a data-shape limit of the engine, not a
       missing-data model."
    }
    .va_route_abort(
      "The unit x response design is not complete: the variational route needs
       exactly one row for every combination of {n_units} unit{?s} and
       {n_traits} response{?s} ({expected} rows), but the data supply
       {length(cell)}.",
      hint
    )
  }
  invisible(TRUE)
}

## The route proper. Called from `gllvmTMB_multi_fit()` once the design matrix
## and the id vectors exist, and BEFORE any TMB data assembly -- the
## variational route must not build the Laplace objective at all.
.gllvmTMB_va_route <- function(parsed, y, n_trials, X, unit_id, trait_id,
                               n_units, n_traits, unit_col, family_per_row,
                               family_id_vec, link_id_vec,
                               is_y_observed, weights_i, mi_enabled,
                               offset_expr, REML = FALSE,
                               lambda_constraint = NULL, Xcoef_fixed = NULL,
                               engine = "tmb", call = NULL,
                               va_H = 7L, va_eval_method = "auto",
                               optimizer = "nlminb", optimizer_explicit = FALSE,
                               optArgs = list(), va_polish = TRUE) {
  optimizer_spec <- .va_route_optimizer_spec(list(
    optimizer = optimizer, optimizer_explicit = optimizer_explicit,
    optArgs = optArgs, va_polish = va_polish
  ))
  if (!is.list(parsed) || !is.list(parsed[["covstructs"]]) ||
      !all(vapply(parsed[["covstructs"]], function(cs) {
        is.list(cs) && is.character(cs[["kind"]]) && length(cs[["kind"]]) == 1L &&
          !is.na(cs[["kind"]]) && nzchar(cs[["kind"]]) &&
          (is.null(cs[["extra"]]) || is.list(cs[["extra"]]))
      }, logical(1L)))) {
    .va_route_abort(
      "The parsed covariance structure is malformed.",
      "Rebuild the model from a formula containing an ordinary latent term."
    )
  }
  covstructs <- parsed$covstructs
  rr_idx <- .va_route_ordinary_rr_idx(covstructs)

  if (length(rr_idx) == 0L) {
    .va_route_abort(
      "The model has no ordinary {.fn latent} term.",
      "There is no latent structure for a variational approximation to
       integrate over. Add a {.fn latent} term, or fit with Laplace."
    )
  }
  if (length(rr_idx) > 1L) {
    .va_route_abort(
      "The model has {length(rr_idx)} ordinary {.fn latent} terms.",
      "The variational engine represents one latent tier: one rank {.arg d} and
       one grouping. Fit a single {.fn latent} term, or use Laplace."
    )
  }

  cs <- covstructs[[rr_idx]]
  q <- cs[["extra"]][["d"]] %||% 1L
  if (!.approximation_whole(q)) {
    .va_route_abort(
      "The latent rank d must be one positive finite integer.",
      "Choose a whole-number rank supported by the variational integration fence."
    )
  }
  q <- as.integer(q)
  lv_group <- deparse(cs$group)
  .approximation_engine_scalar_character(unit_col, "unit_col")
  .approximation_engine_scalar_character(engine, "engine")
  .approximation_engine_scalar_character(va_eval_method, "va_eval_method")
  if (!va_eval_method %in% c("auto", "gh", "jj") || !.approximation_whole(va_H)) {
    .va_route_abort(
      "The variational evaluation method or quadrature order is invalid.",
      "Choose auto, gh or jj and supply a positive integer va_H."
    )
  }

  ## The engine is handed ONE `unit_id` vector -- the fit's unit column. A
  ## latent term at any other admitted grouping (`site_species`, `species`,
  ## `cluster2`) would therefore be refitted at the unit level: a different
  ## model, reported healthy. Refuse instead of substituting.
  if (!identical(lv_group, unit_col)) {
    .va_route_abort(
      "The {.fn latent} term is grouped by {.val {lv_group}}, not by the unit
       column {.val {unit_col}}.",
      "The variational route fits latent scores at the unit level only. Fitting
       this term at {.val {unit_col}} instead would silently be a different
       model, so it is refused."
    )
  }

  ## Whitelist, not blacklist. The route honours exactly the latent options
  ## listed here; anything else present on the term would be SILENTLY DROPPED,
  ## which is the failure this file exists to prevent. Keeping it a whitelist
  ## means a latent option added later fails loudly here instead of being
  ## quietly ignored until someone notices the fit was wrong.
  ##   `d`        -- the rank, honoured (passed as `q`).
  ##   `lhs_form` -- the parsed left-hand side; carries no structure the engine
  ##                 needs beyond `X`, which is built from `parsed$fixed`.
  ## The `.` markers are the exclusion flags read by
  ## `.va_route_ordinary_rr_idx()` and by the Psi companion test.
  ##
  ## Measured, not assumed -- `names(cs$extra)` on the selected `rr` covstruct:
  ##   latent(unique = FALSE)          -> [d, lhs_form]
  ##   latent(unique = TRUE) / bare    -> [d, lhs_form]  (+ a `diag` companion)
  ##   latent() + explicit unique()    -> [d, lhs_form]
  ##   latent(..., lv = ~ x)           -> [d, lv_formula, lhs_form]  <- aborts
  ## so no supported form is refused, and the constrained ordination is.
  honoured_extra <- c("d", "lhs_form", ".dep", ".latent_augmented",
                      ".latent_augmented_unique", ".auto_unique")
  unhonoured <- setdiff(names(cs$extra), honoured_extra)
  if (length(unhonoured) > 0L) {
    hint <- if ("lv_formula" %in% unhonoured) {
      "A constrained ordination ({.code latent(..., lv = ~ x)}) needs a
       unit-level predictor channel the variational engine does not have; the
       constraint would be dropped and an UNCONSTRAINED ordination fitted."
    } else {
      "The variational route would silently ignore it and fit a different
       model."
    }
    .va_route_abort(
      "The {.fn latent} term carries {.arg {unhonoured}}, which the variational
       route cannot honour.",
      hint
    )
  }

  ## Psi is not stored as a flag. `latent(unique = TRUE)` folds in a paired
  ## `diag()` companion at the SAME group (R/brms-sugar.R), and the explicit
  ## `latent() + unique()` compatibility pair produces the same shape -- so the
  ## question "does this model carry Psi" is answered by co-occurrence.
  is_companion_diag <- vapply(covstructs, function(z) {
    identical(z$kind, "diag") && identical(deparse(z$group), lv_group)
  }, logical(1L))
  unique_flag <- any(is_companion_diag)

  ## Anything else in the formula would be SILENTLY DROPPED by a route that
  ## only wires (X, unit_id, trait_id, q). Refuse instead.
  accounted <- seq_along(covstructs) %in% rr_idx | is_companion_diag
  if (!all(accounted)) {
    ## Report the USER's keyword, not the parser's `kind`: dep() and augmented
    ## latent() both desugar to "rr", so naming the kind would tell the user
    ## their `dep()` term is an "rr" term.
    other <- vapply(covstructs[!accounted], function(z) {
      if (isTRUE(z$extra$.dep)) "dep"
      else if (isTRUE(z$extra$.latent_augmented)) "latent(1 + x | g)"
      else z$kind
    }, character(1L))
    .va_route_abort(
      "The model carries structure the variational route cannot represent:
       {.val {unique(other)}}.",
      "The route fits the ordinary {.fn latent} term only. Any phylogenetic,
       spatial, or additional random-effect structure would be dropped rather
       than fitted, so it is refused."
    )
  }

  fl <- .va_route_family_link(family_per_row, family_id_vec, link_id_vec)
  if (!.approximation_whole(n_units) || !.approximation_whole(n_traits) ||
      length(fl$family_codes) != length(y) || length(unit_id) != length(y) ||
      length(trait_id) != length(y) || !is.matrix(X) || !is.numeric(X) ||
      nrow(X) != length(y) || any(!is.finite(X)) ||
      (!is.null(n_trials) && length(n_trials) != length(y)) ||
      (!is.null(weights_i) && length(weights_i) != length(y))) {
    .va_route_abort(
      "The variational response, family, design and observation vectors do not align.",
      "Supply positive dimensions, a finite numeric X matrix and one entry per response in each row-level vector."
    )
  }
  ordinal <- .va_route_ordinal_metadata(
    y = y, trait_id = trait_id, family_codes = fl$family_codes,
    is_y_observed = is_y_observed, n_traits = n_traits
  )
  fixed_family <- .va_route_fixed_family_parameters(
    family_per_row = family_per_row, family_codes = fl$family_codes,
    trait_id = trait_id, n_traits = n_traits
  )

  ## The fence, now with every value it was written to check. Until routing
  ## landed only `engine` was knowable, so `n`/`q`/`p`/family/link were
  ## implemented and tested but unreachable from `gllvmTMB()`.
  fam_link <- unique(data.frame(
    family = fl$family, link = fl$link, stringsAsFactors = FALSE
  ))
  .gllvmTMB_check_integration_fence(
    "va",
    family = fam_link$family, link = fam_link$link,
    q = q, p = n_traits, n = n_units,
    unique = unique_flag, engine = engine
  )
  ## Design 107 Gate A Stage 1: dense response masks travel as is_y_observed
  ## into the VA template (term-skip). Predictor missingness (mi) stays refused.
  if (isTRUE(mi_enabled)) {
    .va_route_abort(
      "The model has {.fn mi} missing predictors.",
      "The variational route has no latent covariate model."
    )
  }
  if (!is.null(offset_expr)) {
    .va_route_abort(
      "The model has an {.fn offset} term.",
      "The variational route has no offset channel; the offset would be
       dropped from the linear predictor."
    )
  }
  ## These three are consumed FURTHER DOWN `gllvmTMB_multi_fit()`, i.e. after
  ## this branch returns, so without an explicit refusal each would be accepted
  ## and then silently ignored.
  if (isTRUE(REML)) {
    .va_route_abort(
      "{.arg REML} is not available for the variational route.",
      "The variational objective has no restricted-likelihood form here; the
       request would be ignored rather than honoured."
    )
  }
  ## `length() > 0` rather than `!is.null()`: an empty list is a no-op under
  ## Laplace, so refusing it here would reject a fit that asks for nothing.
  if (length(lambda_constraint) > 0L) {
    .va_route_abort(
      "{.arg lambda_constraint} is not available for the variational route.",
      "The loading constraints would be dropped, fitting a confirmatory model
       as an exploratory one."
    )
  }
  if (length(Xcoef_fixed) > 0L) {
    .va_route_abort(
      "{.arg Xcoef_fixed} is not available for the variational route.",
      "The fixed coefficient values would be dropped and estimated freely."
    )
  }
  if (!is.null(weights_i) && !isTRUE(all.equal(unname(weights_i),
                                               rep(1, length(weights_i))))) {
    .va_route_abort(
      "The model has per-observation {.arg weights}.",
      "The variational route has no likelihood-weight channel. Binomial trial
       counts are supported and travel separately as {.arg n_trials}."
    )
  }
  .va_route_check_complete_design(unit_id, trait_id, n_units, n_traits)

  ## CURRENT (Design 110 Gate E, 2026-08-06): public `auto` selects GH for every
  ## admitted scalar family/link cell. Explicit JJ remains available only for
  ## pure binomial-logit comparisons. The Gate-3 narrative immediately below
  ## records the superseded historical reason for the old JJ default.
  ## SETTLED by Gate 3 (2026-07-31), maintainer decision the same day. This was
  ## provisionally "gh" while the campaign ran; the campaign chose "jj".
  ##
  ## Under the paired-exclusion rule, va_jj passes the RMSE criterion in EVERY
  ## cell of the design (50/50; 54/54 raw), with a worst-case gap of 0.0393
  ## against a 0.05 tolerance. Ignoring the Laplace comparator entirely, it has
  ## the lower Sigma_B error in 52 of 54 cells (sign test p = 1.7e-13), and that
  ## holds in all eleven leave-one-out subsets over truth, q, p and n -- it is
  ## not carried by any single factor. va_gh passes 13/50, and 26 of its 35
  ## apparent raw-rule passes rest on a Laplace comparator that was itself
  ## degenerate.
  ##
  ## Still named EXPLICITLY rather than inherited from `default_tier` (which is
  ## also "jj", R/va-r3-proto.R): the choice is evidence, so it should be
  ## visible here and on the fit, not implied by a default that could move.
  ##
  ## Binomial only. The Jaakkola-Jordan bound is defined for the logistic term
  ## and nothing else -- poisson-log implements the single tier "gh", where the
  ## expectation is EXACT in closed form, so there is no estimator choice to
  ## make and no Gate 3 evidence to carry (the campaign was Bernoulli). Asking
  ## for "jj" there would simply error. "auto" resolves through the family
  ## registry, which is the right behaviour when the family admits one tier.
  ## Pure binomial keeps JJ (Gate 3); any mixed or non-binomial admitted set
  ## uses GH (Design 108 Stage 2). Named explicitly — "auto" would also resolve
  ## to GH for non-binomial registry entries, but mixed has no single registry
  ## default_tier, so the route pins "gh" rather than relying on that path.
  ## The routing above is what `va_eval_method = "auto"` resolves to, and "auto"
  ## is the default -- so this block is byte-equivalent to the previous hard-wire
  ## for every caller who does not opt out. A caller may now name the tier
  ## explicitly via `gllvmTMBcontrol(va_eval_method = )`; the engine
  ## (`.approximation_engine_va_r3_fit`) validates the family/tier pairing and
  ## refuses "jj" outside pure binomial-logit, so an impossible request errors
  ## there with a family-specific message rather than being silently re-routed.
  ##
  ## HISTORICAL REASON FOR THE OPT-OUT. The old "auto" sent pure
  ## binomial-logit to "jj" (Gate 3,
  ## 2026-07-31, chosen on Sigma_B RMSE). But `jj`'s recovered loading scale is
  ## asymptotically biased -- trace 0.777/0.600/0.538/0.535 at n = 150...2000,
  ## a plateau, not a small-sample effect -- while `gh` converges (1.583 ->
  ## 1.132 -> 1.014). A user who needs loading MAGNITUDES rather than an
  ## ordination had no way to ask for the convergent route. Now they do.
  eval_method <- if (identical(va_eval_method, "auto")) {
    "gh"
  } else {
    va_eval_method
  }

  ## The VA route keeps its four-start agreement policy, but the primary
  ## optimiser is selectable through the existing package controls. Omission
  ## preserves the family registry's auto choice. Secondary solver polishing
  ## remains on by default for compatibility and can be disabled for direct
  ## comparisons.

  fit <- tryCatch(
    .approximation_engine_fit(
      engine = "va_r3",
      y = y, n_trials = n_trials, X = X,
      unit_id = unit_id, trait_id = trait_id,
      q = q, N = n_units, T = n_traits,
      family = if (isTRUE(fl$is_mixed)) "binomial" else fl$family[[1L]],
      link = if (isTRUE(fl$is_mixed)) "logit" else fl$link[[1L]],
      eval_method = eval_method,
      H = va_H,
      is_y_observed = is_y_observed,
      family_codes = fl$family_codes,
      link_ids = fl$link_ids,
      n_ordinal_cuts_per_trait = ordinal$n_ordinal_cuts_per_trait,
      ordinal_offset_per_trait = ordinal$ordinal_offset_per_trait,
      ordinal_log_increments_start = ordinal$ordinal_log_increments_start,
      fixed_tweedie_power = fixed_family$tweedie_power,
      fixed_student_df = fixed_family$student_df,
      optimizer = optimizer_spec$primary,
      optimizer_args = optimizer_spec$opt_args,
      optimizer_request = optimizer_spec$requested,
      va_polish = optimizer_spec$va_polish,
      control = optimizer_spec$control
    ),
    error = function(e) {
      cli::cli_abort(c(
        "The variational engine rejected this model.",
        "x" = conditionMessage(e),
        ">" = "Use {.code integration = \"laplace\"} (the default) for this fit."
      ), call = NULL)
    }
  )

  ## Health is recovery-shaped, not convergence-shaped: both engines report
  ## convergence == 0 on degenerate fits, which is why the engine computes its
  ## own multi-start / variance-domain status. A non-healthy status must abort
  ## rather than return an object whose problem is buried in $diagnostics.
  if (!is.list(fit) || !is.list(fit[["engine_result"]]) ||
      !is.character(fit[["status"]]) || length(fit[["status"]]) != 1L ||
      is.na(fit[["status"]]) || !nzchar(trimws(fit[["status"]]))) {
    rlang::abort(c(
      "The variational fit did not pass its own health gate.",
      ">" = "Refit with a supported variational engine returning a status and retained engine result, or use Laplace."
    ))
  }
  if (!identical(fit$status, "healthy")) {
    reason <- fit$engine_result$reason %||% NULL
    cli::cli_abort(c(
      "The variational fit did not pass its own health gate.",
      "x" = "Engine status: {.val {fit$status}}.",
      if (!is.null(reason)) c("i" = reason) else NULL,
      "i" = "Status, not the optimiser's convergence code, is the health signal
             for this engine.",
      ">" = "Use {.code integration = \"laplace\"} (the default) for this fit."
    ), call = NULL)
  }

  .va_route_build_fit(
    fit, call = call, q = q, p = n_traits, n = n_units,
    eval_method = eval_method,
    family = if (isTRUE(fl$is_mixed)) "mixed" else fl$family[[1L]],
    link = if (isTRUE(fl$is_mixed)) "mixed" else fl$link[[1L]],
    beta_names = colnames(X)
  )
}

## Wrap the research-shaped engine result as a fitted object.
##
## The field vocabulary is deliberately kept DISJOINT from an ordinary fit --
## no `opt`, `report`, `sdr`, or `tmb_data`. That is a second, structural layer
## of the same protection the class choice gives: code written for a
## `gllvmTMB_multi` fit cannot accidentally find something plausible here.
.va_route_build_fit <- function(fit, call, q, p, n, eval_method, family, link,
                                beta_names = NULL) {
  fit$call <- call
  fit$integration <- "va"
  fit$eval_method <- eval_method
  fit$family <- family
  fit$link <- link
  fit$q <- q
  fit$p <- p
  fit$n <- n
  fit$beta_names <- beta_names
  fit$fence_limits <- .gllvmTMB_integration_fence_limits()
  ## Explicit and load-bearing: the inverse VA Hessian is NOT calibrated
  ## frequentist uncertainty (Design 85 s10). The bounded public exception is
  ## fixed-effect VA-Wald uncertainty from the profiled Schur information;
  ## it remains labelled uncalibrated, and loading/covariance intervals remain
  ## unavailable.
  fit$calibrated <- FALSE
  fit$package_version <- utils::packageVersion("gllvmTMB")
  class(fit) <- c("gllvmTMB_va", "gllvmTMB")
  ## Same free-power boundary warning as the Laplace return. A pinned
  ## power is not free. The VA object has no TMB map; the fixed-power
  ## vector is the pin.
  p_tw <- if (is.list(fit$report)) fit$report$p_tweedie else NULL
  if (!is.null(p_tw)) {
    pin <- fit$fixed_family_parameters$tweedie_power
    map <- if (is.null(pin)) {
      NULL
    } else {
      factor(ifelse(is.na(as.numeric(pin)), seq_along(as.numeric(pin)), NA_integer_))
    }
    .gllvmTMB_warn_tweedie_p_boundary(list(
      report = list(
        p_tweedie = p_tw,
        phi_tweedie = if (is.list(fit$report)) fit$report$phi_tweedie else NULL
      ),
      tmb_map = list(logit_p_tweedie = map)
    ))
  }
  fit
}
