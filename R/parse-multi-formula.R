## Parse a glmmTMB-style formula into a fixed-effects formula plus a list of
## covariance-structure (rr / diag / propto / equalto / spde) terms. Stages
## 2-4 of gllvmTMB use this to assemble TMB inputs.

.gllvmTMB_formula_function_heads <- function(expr) {
  if (!is.call(expr)) return(character())
  ## For a namespace-qualified head (`pkg::fn`) the function name is `fn`, so
  ## `mgcv::s()` and `survival::strata()` meet the same refusals as `s()` and
  ## `strata()`, and a package name such as `cluster` is not read as a helper.
  head <- expr[[1L]]
  if (is.call(head) && as.character(head[[1L]])[[1L]] %in% c("::", ":::")) {
    head <- head[[3L]]
  }
  head <- as.character(head)
  nested <- unlist(
    lapply(as.list(expr)[-1L], .gllvmTMB_formula_function_heads),
    use.names = FALSE
  )
  unique(c(head, nested))
}

## The symbol in `gllvmTMB::symbol`, or NULL. Another package's prefix does not
## count: base::diag() is not a covariance keyword.
.gllvmTMB_namespace_qualified_symbol <- function(head) {
  if (!is.call(head)) return(NULL)
  op <- head[[1L]]
  if (!(is.name(op) && as.character(op) %in% c("::", ":::"))) return(NULL)
  if (length(head) < 3L || !identical(as.character(head[[2L]]), "gllvmTMB")) return(NULL)
  sym <- head[[3L]]
  if (is.name(sym)) as.character(sym) else NULL
}

.gllvmTMB_abort_namespaced_covstruct_call <- function(e) {
  ns_fn <- .gllvmTMB_namespace_qualified_symbol(e[[1L]])
  ## scalar() is a keyword too, but the shared traits() list leaves it out.
  if (!is.null(ns_fn) && ns_fn %in% c(.traits_covstruct_keywords, "scalar")) {
    cli::cli_abort(c(
      "Covariance keywords must not be namespace-qualified in the formula.",
      "x" = "Found {.code {deparse(e)}}.",
      ">" = "Write {.code {ns_fn}(...)} without the {.code gllvmTMB::} prefix; qualification inside arguments is still fine."
    ), class = "gllvmTMB_namespaced_covstruct_keyword")
  }
  invisible(TRUE)
}

.gllvmTMB_reject_namespaced_covstruct_keywords <- function(e) {
  if (!is.call(e)) return(invisible(NULL))
  .gllvmTMB_abort_namespaced_covstruct_call(e)
  fn <- as.character(e[[1L]])
  if (length(fn) == 1L && fn %in% c("+")) {
    for (i in seq_along(e)[-1L]) .gllvmTMB_reject_namespaced_covstruct_keywords(e[[i]])
    return(invisible(NULL))
  }
  if (length(fn) == 1L && fn %in% c("-")) {
    if (length(e) == 3L) {
      .gllvmTMB_reject_namespaced_covstruct_keywords(e[[2L]])
      .gllvmTMB_reject_namespaced_covstruct_keywords(e[[3L]])
    } else {
      .gllvmTMB_reject_namespaced_covstruct_keywords(e[[2L]])
    }
    return(invisible(NULL))
  }
  if (length(fn) == 1L && fn == "(" && length(e) == 2L) {
    .gllvmTMB_reject_namespaced_covstruct_keywords(e[[2L]])
  }
  invisible(NULL)
}

.gllvmTMB_reject_unsupported_formula_helpers <- function(expr) {
  heads <- .gllvmTMB_formula_function_heads(expr)
  unsupported <- intersect(c("s", "te", "strata", "cluster", "weights"), heads)
  if (length(unsupported) == 0L) return(invisible(TRUE))

  helper <- unsupported[[1L]]
  guidance <- switch(
    helper,
    s = "Smooth terms are not part of the gllvmTMB formula grammar. Precompute the intended basis columns and include those columns as fixed effects, or use a package that supports smooth terms directly.",
    te = "Tensor-product smooths are not part of the gllvmTMB formula grammar. Precompute the intended basis columns and include those columns as fixed effects, or use a package that supports tensor smooths directly.",
    strata = "strata() is a survival-model helper, not a gllvmTMB covariance term. Use the documented grouping and covariance keywords instead.",
    cluster = "cluster() is a survival or robust-SE helper, not a gllvmTMB covariance term. Use the documented grouping and covariance keywords instead.",
    weights = "Formula-level weights() is not supported. Supply observation weights through the top-level weights = argument."
  )
  cli::cli_abort(c(
    "Unsupported formula helper {.fn {helper}}.",
    "x" = "Found it inside {.code {deparse(expr)}}.",
    ">" = guidance
  ), class = "gllvmTMB_unsupported_formula_helper")
}

#' Parse a multivariate gllvmTMB formula
#'
#' Walks the RHS of a glmmTMB-style formula, splits it into fixed-effect
#' terms and covariance-structure terms (`rr()`, `diag()`, `propto()`,
#' `equalto()`, `spde()`, `phylo_rr()`, and bar-syntax `(1 | group)`
#' random intercepts), and returns both pieces.
#'
#' @param formula A formula object.
#'
#' @return A list with components:
#' \describe{
#'   \item{fixed}{A formula containing only the fixed-effect part.}
#'   \item{covstructs}{A list of covariance-structure terms, each a list
#'     with `kind` (one of `"rr"`, `"diag"`, `"propto"`, `"equalto"`,
#'     `"spde"`, `"phylo_rr"`, `"re_int"`), `lhs` (the LHS of the bar —
#'     usually the trait factor; for `re_int` it is the literal `1`),
#'     `group` (the RHS of the bar — site or site_species or species or
#'     a generic grouping factor), and `extra` (term-specific arguments
#'     such as `d` for `rr`).}
#'   \item{offset_expr}{The inner expression of a top-level `offset(...)`
#'     term, or `NULL`. Kept out of `fixed` because an offset carries no
#'     coefficient and `model.matrix()` would drop it.}
#' }
#'
#' @keywords internal
#' @noRd
parse_multi_formula <- function(formula, trait_col = "trait") {
  rhs <- formula[[length(formula)]]
  lhs <- if (length(formula) == 3L) formula[[2L]] else NULL
  ## Capture the formula's environment so per-term in-keyword args
  ## (`tree = ...`, `coords = ...`, `vcv = ...`, etc.) can be resolved
  ## against the user's calling frame rather than the parser's.
  formula_env <- environment(formula)

  covstructs <- list()
  fixed_terms <- list()
  ## Missing-predictor mi() terms (design 67). We strip the mi() wrapper so the
  ## bare predictor enters the fixed design as an ordinary broadcast column; the
  ## variable name is recorded for the missing-predictor layer. The full mi()
  ## call expressions are also captured so the fit can validate them (exactly
  ## one, bare predictor, additive) downstream.
  mi_vars <- character(0)
  mi_calls <- list()
  ## The inner expression of a top-level `offset(...)` term, or NULL. Held
  ## separately from fixed_terms because an offset carries no coefficient and
  ## must never reach model.matrix().
  offset_expr <- NULL

  abort_subtracted_covstruct <- function(e) {
    cli::cli_abort(c(
      "A subtracted random-effect or covariance-structure term is not supported.",
      "x" = "Found {.code {deparse(e)}}.",
      ">" = "Use {.code +} to include the term, or omit it entirely."
    ), class = "gllvmTMB_subtracted_covstruct")
  }

  walk <- function(e, sign = 1L) {
    if (is.call(e)) {
      .gllvmTMB_abort_namespaced_covstruct_call(e)
      ## Only a bare-symbol head names an operator or covstruct keyword; a
      ## `pkg::fn` head is itself a call (#1966).
      fn <- if (is.name(e[[1L]])) as.character(e[[1L]]) else ""
      if (fn %in% c("+")) {
        for (i in seq_along(e)[-1L]) walk(e[[i]], sign)
        return(invisible())
      }
      if (fn %in% c("-")) {
        if (length(e) == 3L) {
          walk(e[[2L]], sign)
          walk(e[[3L]], -sign)
        } else {
          walk(e[[2L]], -sign)
        }
        return(invisible())
      }
      if (fn %in% c("rr", "diag", "propto", "equalto", "spde", "phylo_rr",
                    "phylo_slope")) {
        if (sign < 0) abort_subtracted_covstruct(e)
        cs <- parse_covstruct_call(e, fn, eval_env = formula_env,
          trait_col = trait_col)
        covstructs[[length(covstructs) + 1L]] <<- cs
        return(invisible())
      }
      ## glmmTMB / lme4 bar syntax `(lhs | group)`. Currently we only
      ## implement `(1 | group)` as a per-row random intercept indexed
      ## by `group` (Gaussian, single variance component). Random slopes
      ## `(0 + x | group)` and correlated intercept+slope `(1 + x | g)`
      ## are not yet supported — see ?re_int.
      if (fn == "(" && length(e) == 2L && is.call(e[[2L]])
          && identical(e[[2L]][[1L]], as.name("|"))) {
        if (sign < 0) abort_subtracted_covstruct(e)
        cs <- parse_re_int_call(e[[2L]], trait_col = trait_col)
        covstructs[[length(covstructs) + 1L]] <<- cs
        return(invisible())
      }
      ## A non-bar parenthesized term, e.g. `(mi(x))` or `(a + b)`. Strip one
      ## paren level and re-walk the content with the same sign (issue #399
      ## GAP-5). Without this the parens survived into fixed_terms, leaving the
      ## `mi()` wrapper intact so model.matrix raised the opaque "could not find
      ## function 'mi'". Parentheses are semantically transparent in an additive
      ## RHS, so unwrapping is safe (a bare `(mi(x))` then hits the mi() branch
      ## below and is stripped to its bare predictor).
      if (fn == "(" && length(e) == 2L) {
        walk(e[[2L]], sign)
        return(invisible())
      }
      ## Missing-predictor token mi(var): a top-level mi() term marks `var` as
      ## a UNIT-level missing predictor. Strip the wrapper so the bare `var`
      ## enters the fixed design as a single broadcast column (one shared
      ## slope across traits, NOT a trait interaction). The variable + the call
      ## are recorded for the missing-predictor layer's validation. A mi() that
      ## is NOT a bare top-level additive term (e.g. mi(x):z, mi(log(x))) does
      ## not reach here as a recognised term -- it stays inside `e`, the call
      ## is still recorded for the loud "additive"/"bare predictor" guards, and
      ## the term passes through to fixed_terms (where the guards fire).
      if (fn == "mi") {
        mi_calls[[length(mi_calls) + 1L]] <<- e
        if (length(e) == 2L && is.symbol(e[[2L]])) {
          mi_vars <<- c(mi_vars, as.character(e[[2L]]))
          fixed_terms[[length(fixed_terms) + 1L]] <<-
            list(expr = e[[2L]], sign = sign)
          return(invisible())
        }
        ## Non-bare mi(): keep the term verbatim so the downstream guard sees
        ## the offending expression and errors with a precise message.
        fixed_terms[[length(fixed_terms) + 1L]] <<- list(expr = e, sign = sign)
        return(invisible())
      }
      ## offset(): a KNOWN per-row addition to the linear predictor, carrying
      ## no coefficient. It must NOT reach fixed_terms -- model.matrix() treats
      ## offsets specially and drops them, which is exactly how a varying
      ## offset came to be silently ignored before #807. Capture the inner
      ## expression here and let the fit evaluate it against the data.
      if (fn == "offset") {
        if (length(e) != 2L)
          cli::cli_abort(c(
            "{.fn offset} takes one expression in a long-format formula.",
            "x" = "Got {.code {deparse(e)}}.",
            "i" = "The per-trait form {.code offset(e1, e2, ...)} is wide-format only; in long format each row already names its trait, so one column carries the whole offset.",
            ">" = "Write {.code offset(one_column)}, e.g. {.code offset(log_effort)}."
          ))
        if (!is.null(offset_expr))
          cli::cli_abort(c(
            "At most one {.fn offset} term is allowed.",
            "x" = "Found {.code {deparse(offset_expr)}} and {.code {deparse(e[[2L]])}}.",
            ">" = "Combine them into a single column."
          ))
        if (sign < 0)
          cli::cli_abort(c(
            "A subtracted {.fn offset} term is not supported.",
            ">" = "Negate the column itself, e.g. {.code offset(-log_effort)}."
          ))
        offset_expr <<- e[[2L]]
        return(invisible())
      }
    }
    ## An offset() that is not a bare additive term -- e.g. `(0 + trait):
    ## offset(w)` or `I(offset(w))`. The supported shape is a top-level
    ## additive `offset(...)`, handled above. Anything else would be dropped by
    ## model.matrix() and silently ignored -- the exact failure #807 fixed --
    ## so it must fail loud. The check is on the whole term, not just its head,
    ## because the traits() expander rewrites ordinary predictors to
    ## `(0 + trait):x`; that is why the head-only version of this guard caught
    ## long format and missed wide.
    ##
    ## walk() returns early on covstruct calls, so `lv = ~ offset(x)` never
    ## reaches here and keeps its own, more specific message
    ## (R/lv-predictor.R:156).
    if ("offset" %in% all.names(e, functions = TRUE)) {
      cli::cli_abort(c(
        "{.fn offset} must be its own additive term.",
        "x" = "Found {.fn offset} inside {.code {deparse(e)}}.",
        "i" = "An offset enters the linear predictor directly and is shared across traits, so it is not interacted with {.code trait}.",
        ">" = "Write it as a separate term, e.g. {.code ... + offset(log_effort)}."
      ))
    }
    ## Record any nested mi() calls (e.g. mi(x):z) so the validator can count
    ## and reject them, even when the term itself is an interaction.
    nested_mi <- gll_find_mi_calls(e)
    if (length(nested_mi) > 0L) {
      mi_calls[[length(mi_calls) + 1L]] <<- nested_mi[[1L]]
    }
    .gllvmTMB_reject_unsupported_formula_helpers(e)
    fixed_terms[[length(fixed_terms) + 1L]] <<- list(expr = e, sign = sign)
  }
  walk(rhs)

  if (length(fixed_terms) == 0L) {
    fixed_rhs <- quote(1)
  } else {
    fixed_rhs <- fixed_terms[[1L]]$expr
    if (fixed_terms[[1L]]$sign < 0)
      fixed_rhs <- call("-", fixed_rhs)
    if (length(fixed_terms) > 1L) {
      for (i in seq_along(fixed_terms)[-1L]) {
        op <- if (fixed_terms[[i]]$sign > 0) "+" else "-"
        fixed_rhs <- call(op, fixed_rhs, fixed_terms[[i]]$expr)
      }
    }
  }
  ## Build the fixed formula from the call itself, without turning it into text
  ## and back (#1967), and in the user's formula environment so downstream
  ## fixed-effect evaluation resolves variables in the caller's frame rather
  ## than the parser's (#688).
  fixed <- if (is.null(lhs)) {
    stats::as.formula(call("~", fixed_rhs), env = formula_env)
  } else {
    stats::as.formula(call("~", lhs, fixed_rhs), env = formula_env)
  }
  ## The raw RHS (mi() wrapper intact) is needed by the missing-predictor layer
  ## to verify that mi() appears only as a simple additive term.
  mi_rhs <- rhs

  list(
    fixed = fixed,
    covstructs = covstructs,
    mi_vars = mi_vars,
    mi_calls = mi_calls,
    mi_rhs = mi_rhs,
    offset_expr = offset_expr
  )
}

## `pedigree = ped` is rewritten to `gllvmTMB::pedigree_to_Ainv_sparse(ped)`.
.gllvm_is_pedigree_to_ainv_call <- function(expr) {
  is.call(expr) &&
    identical(expr[[1L]], quote(gllvmTMB::pedigree_to_Ainv_sparse))
}

## Raise the first pedigree error kept by parse_covstruct_call(). The fit calls
## this only when nothing else supplies the relationship matrix (#1981).
.gllvm_raise_pedigree_error <- function(covstructs) {
  for (cs in covstructs) {
    if (!is.null(cs$extra$.pedigree_error)) stop(cs$extra$.pedigree_error)
  }
  invisible(NULL)
}

#' Parse a single covstruct call expression
#'
#' Recognises the glmmTMB syntax `rr(0 + trait | site, d = 2)`,
#' `diag(0 + trait | site)`, etc. Returns a structured list.
#'
#' @keywords internal
#' @noRd
parse_covstruct_call <- function(e, fn, eval_env = parent.frame(),
                                 trait_col = "trait") {
  ## phylo_rr is the only covstruct that takes a bare species column instead
  ## of an lhs | group bar — the bar form would be redundant since species
  ## is implicitly the random-effect dimension. Translate to a synthetic bar.
  if (fn == "phylo_rr") {
    species_arg <- e[[2L]]
    bar <- call("|", call("+", 0, species_arg), as.name("trait"))
    e <- as.call(c(list(e[[1L]]), list(bar), as.list(e)[-c(1L, 2L)]))
  }
  ## First positional arg is always a `lhs | group` formula.
  if (length(e) < 2L)
    stop(sprintf("%s() requires at least one argument", fn))
  bar <- e[[2L]]
  if (!(is.call(bar) && identical(bar[[1L]], as.name("|"))))
    stop(sprintf("%s() argument must be of the form 'lhs | group'", fn))
  cov_lhs   <- bar[[2L]]
  cov_group <- bar[[3L]]
  lhs_info <- .gllvmTMB_lhs_form(cov_lhs, trait_col = trait_col)
  ## Remaining named args. Evaluate each in `eval_env` (the formula's
  ## environment, i.e. the user's calling frame) so that per-term args
  ## like `tree = my_tree`, `coords = c("lon", "lat")`, `vcv = Cphy`
  ## resolve against user-defined objects.
  extra <- list()
  if (length(e) > 2L) {
    extra_args <- as.list(e)[-c(1L, 2L)]
    extra_names <- names(extra_args)
    for (i in seq_along(extra_args)) {
      nm <- if (is.null(extra_names) || nchar(extra_names[i]) == 0L) NULL else extra_names[i]
      val <- tryCatch(
        eval(extra_args[[i]], envir = eval_env),
        error = function(err) {
          ## Keep a pedigree error for the fit, which may not need this matrix.
          if (.gllvm_is_pedigree_to_ainv_call(extra_args[[i]])) {
            extra$.pedigree_error <<- err
          }
          extra_args[[i]]
        }
      )
      if (is.null(nm)) {
        ## Positional — for rr() this is the rank d
        if (fn == "rr") nm <- "d"
        else if (fn %in% c("propto", "equalto")) nm <- "vcv"
      }
      if (is.null(nm)) {
        ## A positional argument to a covstruct that has no positional slot
        ## used to hit `extra[[NULL]] <- val` ('attempt to select less than
        ## one element'); raise a clear, actionable error instead (#649).
        cli::cli_abort(c(
          "{.fn {fn}} received an unnamed argument it cannot interpret positionally.",
          "x" = "Positional argument {.code {deparse(extra_args[[i]])}}.",
          ">" = "Name it explicitly, e.g. {.code d = ...}, {.code tree = ...}, or {.code vcv = ...}."
        ))
      }
      extra[[nm]] <- val
    }
  }
  if (!identical(lhs_info$lhs_form, "unsupported")) {
    if (is.null(extra$lhs_form)) {
      extra$lhs_form <- lhs_info$lhs_form
    }
    if (!is.null(lhs_info$slope_col) && is.null(extra$slope_col)) {
      extra$slope_col <- lhs_info$slope_col
    }
    if (!is.null(lhs_info$slope_cols) && is.null(extra$slope_cols)) {
      extra$slope_cols <- lhs_info$slope_cols
    }
  }
  list(kind = fn, lhs = cov_lhs, group = cov_group, extra = extra)
}

#' Parse a `(lhs | group)` bar expression as a random-intercept covstruct
#'
#' Currently only `lhs == 1` (random intercepts) is implemented. Random
#' slopes (`0 + x | g`) and correlated intercept+slope (`1 + x | g`)
#' return a structured "not yet implemented" error so the user knows
#' what they tried.
#'
#' @keywords internal
#' @noRd
parse_re_int_call <- function(bar, trait_col = "trait") {
  cov_lhs   <- bar[[2L]]
  cov_group <- bar[[3L]]
  ## Accept only `1 | group` for now. A LHS that is anything other than
  ## the literal numeric 1 means the user is asking for a random slope
  ## or an intercept+slope correlation — not yet implemented.
  is_one <- (is.numeric(cov_lhs) && length(cov_lhs) == 1L && cov_lhs == 1) ||
            (is.call(cov_lhs) && identical(cov_lhs[[1L]], as.name("(")) &&
             length(cov_lhs) == 2L && is.numeric(cov_lhs[[2L]]) && cov_lhs[[2L]] == 1)
  if (!is_one) {
    ## Point at a route that actually fits, mirroring the #1196 branching
    ## used for the sibling *_indep/*_latent/*_dep slope-LHS guard
    ## (R/brms-sugar.R): grouping by the trait column itself is the
    ## response-column coefficient helpers; grouping by an ordinary column with
    ## a single intercept+slope LHS is the augmented latent()/unique()
    ## random-regression grammar; anything else has no supported route.
    rhs_is_trait <- is.name(cov_group) && as.character(cov_group) %in% c(trait_col, "trait")
    is_single_slope <- .gllvmTMB_lhs_form(cov_lhs, trait_col = trait_col)$lhs_form %in%
      c("wide_intercept_slope", "long_intercept_slope")
    next_step <- if (rhs_is_trait) {
      "Use a response-column coefficient helper instead: {.fn column_coef}, {.fn phylo_coef}, or {.fn animal_coef}, e.g. {.code phylo_coef(0 + x | trait, tree = tree, rho = 1)}."
    } else if (is_single_slope) {
      "Use {.code latent(1 + x | {deparse(cov_group)}, d = K)} instead."
    } else if (!is.null(slope_only_cov <- .slope_only_covariate(cov_lhs, trait_col))) {
      .slope_only_next_step(slope_only_cov)
    } else {
      "There is no supported route for a bare slope-only term; fit separate models, one covariate per group."
    }
    cli::cli_abort(c(
      "Bar-syntax {.code ({deparse(cov_lhs)} | {deparse(cov_group)})} is not yet implemented.",
      "i" = "Currently only random intercepts {.code (1 | group)} are supported.",
      ">" = next_step
    ))
  }
  if (!is.name(cov_group))
    cli::cli_abort(c(
      "Right-hand side of {.code (1 | group)} must be a single column name.",
      ">" = "Build a combined column first, e.g. {.code interaction(a, b)} or {.code paste(a, b)}, and group by that column instead."
    ))
  list(kind = "re_int", lhs = cov_lhs, group = cov_group, extra = list())
}
