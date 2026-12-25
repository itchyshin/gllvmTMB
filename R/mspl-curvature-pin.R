## Internal LA-MSPL curvature pin (availability only).
##
## Names two numerical Hessians at the MSPL point:
##   Q_P = fit$tmb_obj              (estimator_id = 1, active penalised tape)
##   Q_0 = fit$mspl$unpenalized_tmb_obj (estimator_id = 2, evaluate only)
##
## Paper alignment (Sterzinger & Kosmidis 2023; Sterzinger et al. 2026;
## Ranga 2026-08-16): if/when an SE is ever formed, the reporting target
## is unpenalized observed information at theta_tilde = Q_0. Q_P is the
## companion availability / interiority gate only. Soft c_n + Laplace
## error + CI calibration remain separate programmes. Not public se.
##
## This is not TMB::sdreport(), not I_LA(beta), and not a public SE.
## Non-PD Hessians stay typed. No pseudoinverse, clip, or nearest-PD.
## Do not copy Codex lane-b helpers. Do not export.
##
## Family fence (availability pin only; not admission):
##   binomial + logit, poisson + log, gaussian + identity,
##   nbinom1 + log, nbinom2 + log, tweedie + log, Beta + logit.
## Tweedie in the fence is not a public prepare door (family 6 closed).

## Exact extraction avoids partial matches (e.g. family_id for family)
## and makes malformed nested metadata safe to inspect. TMB uses both
## lists and environments for its objective and evaluation state.
.gllvmTMB_mspl_pin_field <- function(x, name) {
  if ((!is.list(x) && !is.environment(x)) || is.data.frame(x)) {
    return(NULL)
  }
  tryCatch(x[[name]], error = function(e) NULL)
}

.gllvmTMB_mspl_pin_label <- function(x) {
  ## Never flatten a factor matrix into apparently scalar metadata.
  if (!is.null(dim(x))) {
    return(NA_character_)
  }
  if (is.factor(x)) {
    x <- as.character(x)
  }
  if (!is.character(x) || !is.null(dim(x))) {
    return(NA_character_)
  }
  ## Family fences compare plain strings with identical(). unname()
  ## alone would retain AsIs and other non-name attributes.
  attributes(x) <- NULL
  if (length(x) != 1L || is.na(x) || !nzchar(trimws(x))) {
    return(NA_character_)
  }
  x
}

.gllvmTMB_mspl_pin_family_link <- function(fit) {
  fam <- .gllvmTMB_mspl_pin_field(fit, "family")
  if (inherits(fam, "family")) {
    family_name <- .gllvmTMB_mspl_pin_label(
      .gllvmTMB_mspl_pin_field(fam, "family")
    )
    link_name <- .gllvmTMB_mspl_pin_label(
      .gllvmTMB_mspl_pin_field(fam, "link")
    )
  } else {
    mspl <- .gllvmTMB_mspl_pin_field(fit, "mspl")
    family_name <- .gllvmTMB_mspl_pin_label(
      .gllvmTMB_mspl_pin_field(mspl, "family")
    )
    ## Never infer a permitted link from a family name alone.
    link_name <- NA_character_
  }
  list(family = family_name, link = link_name)
}

.gllvmTMB_mspl_tape_estimator_id <- function(obj) {
  env <- .gllvmTMB_mspl_pin_field(obj, "env")
  data <- .gllvmTMB_mspl_pin_field(env, "data")
  id <- .gllvmTMB_mspl_pin_field(data, "estimator_id")
  if (length(id) != 1L || !is.null(dim(id))) {
    return(NA_integer_)
  }
  .gllvmTMB_mspl_first_id(id)
}

.gllvmTMB_mspl_pin_fit_ok <- function(fit) {
  if ((!is.list(fit) && !is.environment(fit)) || is.data.frame(fit)) {
    return(FALSE)
  }
  mspl <- .gllvmTMB_mspl_pin_field(fit, "mspl")
  if (!is.null(mspl) && ((!is.list(mspl) && !is.environment(mspl)) ||
                         is.data.frame(mspl))) {
    return(FALSE)
  }
  isTRUE(tryCatch(.gllvmTMB_is_mspl(fit), error = function(e) FALSE))
}

.gllvmTMB_mspl_pin_par_ok <- function(par) {
  is.numeric(par) && !is.complex(par) && is.null(dim(par)) &&
    length(par) > 0L && all(is.finite(par))
}

.gllvmTMB_mspl_numerical_hessian_status <- function(obj, par) {
  empty <- function(status, nll = NA_real_, min_ev = NA_real_,
                    se = rep(NA_real_, length(par)), message = NA_character_) {
    list(
      status = status,
      nll = nll,
      hessian_pd = identical(status, "available"),
      se_finite = identical(status, "available"),
      se = as.numeric(se),
      minimum_eigenvalue = min_ev,
      repaired = FALSE,
      message = message
    )
  }
  fn <- .gllvmTMB_mspl_pin_field(obj, "fn")
  gr <- .gllvmTMB_mspl_pin_field(obj, "gr")
  if (!is.function(fn) || !is.function(gr)) {
    return(empty("error", message = "TMB objective is missing fn or gr; supply both objective and gradient functions"))
  }
  if (!.gllvmTMB_mspl_pin_par_ok(par)) {
    return(empty("nonfinite", message = "MSPL point is not a finite parameter vector; supply a non-empty real numeric vector"))
  }
  tape_par <- .gllvmTMB_mspl_pin_field(obj, "par")
  if (!is.null(tape_par) &&
      (!is.numeric(tape_par) || is.complex(tape_par) ||
       !is.null(dim(tape_par)) || length(tape_par) != length(par))) {
    return(empty("error", message = "TMB parameter dimension mismatch; use a point matching the tape parameter vector"))
  }

  ## A plain functional mock need not have mutable TMB state. An actual
  ## tape must be checkpointed before any objective or gradient evaluation.
  env <- .gllvmTMB_mspl_pin_field(obj, "env")
  if (!is.null(env)) {
    if (!is.environment(env) && (!is.list(env) || is.data.frame(env))) {
      return(empty("error", message = "Invalid TMB environment; supply a valid objective and evaluation state"))
    }
    checkpoint <- tryCatch(
      .gllvmTMB_profile_tmb_checkpoint(obj),
      error = function(e) e
    )
    if (inherits(checkpoint, "error")) {
      return(empty("error", message = paste(
        "TMB checkpoint failed; check the objective environment:",
        conditionMessage(checkpoint)
      )))
    }
  }

  ## Keep all early numerical returns inside this function. Its exit
  ## handler runs before the outer function commits an availability record,
  ## so a failed restoration can invalidate even a successful calculation.
  restore_error <- NULL
  evaluate <- function() {
    if (!is.null(env)) {
      on.exit({
        tryCatch(
          .gllvmTMB_restore_profile_tmb_checkpoint(obj, checkpoint),
          error = function(e) {
            restore_error <<- e
            invisible(NULL)
          }
        )
      }, add = TRUE)
    }

    nll <- tryCatch(fn(par), error = function(e) NA_real_)
    if (!is.numeric(nll) || is.complex(nll) || !is.null(dim(nll)) ||
        length(nll) != 1L) {
      return(empty("nonfinite", message = "tape NLL is non-finite or not scalar at the MSPL point; return one real numeric value"))
    }
    nll <- as.numeric(nll)
    if (!is.finite(nll)) {
      return(empty("nonfinite", nll = nll, message = "tape NLL is non-finite at the MSPL point; check the objective and parameter values"))
    }

    ## optimHess expects one derivative per parameter. TMB can return a
    ## row or column matrix; accept these without accepting arbitrary arrays.
    ## Check both the point and every perturbation: optimHess need not
    ## evaluate the gradient at the unperturbed point itself.
    gradient_problem <- NULL
    checked_gr <- function(p, ...) {
      value <- gr(p, ...)
      valid_shape <- is.null(dim(value)) ||
        (is.matrix(value) && (nrow(value) == 1L || ncol(value) == 1L))
      if (!is.numeric(value) || is.complex(value) || !valid_shape ||
          length(value) != length(p)) {
        gradient_problem <<- "error"
        cli::cli_abort(c(
          "Invalid TMB gradient dimension or type.",
          "x" = "The gradient must have one real numeric derivative per parameter.",
          ">" = "Use a gradient vector or a single-row or single-column matrix matching the MSPL point."
        ))
      }
      if (any(!is.finite(value))) {
        gradient_problem <<- "nonfinite"
        cli::cli_abort(c(
          "The TMB gradient is non-finite.",
          "x" = "The MSPL point or a numerical Hessian perturbation produced a non-finite derivative.",
          ">" = "Check the gradient domain and parameter scaling near the MSPL point."
        ))
      }
      as.numeric(value)
    }
    hess <- tryCatch({
      checked_gr(par)
      stats::optimHess(par, fn = fn, gr = checked_gr)
    }, error = function(e) e)
    if (inherits(hess, "error")) {
      status <- if (identical(gradient_problem, "nonfinite")) "nonfinite" else "error"
      return(empty(status, nll = nll, message = conditionMessage(hess)))
    }
    if (!is.matrix(hess) || !is.numeric(hess) || is.complex(hess) ||
        !identical(as.integer(dim(hess)), c(length(par), length(par))) ||
        any(!is.finite(hess))) {
      return(empty("nonfinite", nll = nll, message = "numerical Hessian is non-finite or has invalid dimensions; check the gradient"))
    }
    hess <- (hess + t(hess)) / 2
    if (any(!is.finite(hess))) {
      return(empty("nonfinite", nll = nll, message = "numerical Hessian is non-finite after symmetrisation; check parameter scaling"))
    }

    ev <- tryCatch(
      eigen(hess, symmetric = TRUE, only.values = TRUE)$values,
      error = function(e) NA_real_
    )
    if (length(ev) != length(par) || any(!is.finite(ev))) {
      return(empty("nonfinite", nll = nll, message = "Hessian eigenvalues are non-finite; check parameter scaling"))
    }
    min_ev <- min(ev)
    if (min_ev <= 0) {
      return(empty("non_pd", nll = nll, min_ev = min_ev))
    }
    chol_ok <- tryCatch({
      chol(hess)
      TRUE
    }, error = function(e) FALSE)
    if (!isTRUE(chol_ok)) {
      return(empty("non_pd", nll = nll, min_ev = min_ev))
    }
    inv <- tryCatch(solve(hess), error = function(e) e)
    if (inherits(inv, "error") || !is.matrix(inv) ||
        !identical(dim(inv), dim(hess)) || any(!is.finite(inv))) {
      return(empty("nonfinite", nll = nll, min_ev = min_ev,
                   message = "Hessian inverse is non-finite; check numerical conditioning"))
    }
    variances <- diag(inv)
    if (any(!is.finite(variances)) || any(variances < 0)) {
      return(empty("nonfinite", nll = nll, min_ev = min_ev,
                   message = "at least one SE is non-finite; check the Hessian inverse diagonal"))
    }
    se <- sqrt(variances)
    if (any(!is.finite(se))) {
      return(empty("nonfinite", nll = nll, min_ev = min_ev, se = se,
                   message = "at least one SE is non-finite; check the Hessian inverse"))
    }
    empty("available", nll = nll, min_ev = min_ev, se = se)
  }

  result <- tryCatch(
    evaluate(),
    error = function(e) empty("error", message = paste(
      "TMB curvature evaluation failed; check the objective and gradient:",
      conditionMessage(e)
    ))
  )
  if (!is.null(restore_error)) {
    return(empty("error", nll = result$nll, message = paste(
      "TMB checkpoint restoration failed; check the objective environment before reuse:",
      conditionMessage(restore_error)
    )))
  }
  result
}

.gllvmTMB_mspl_curvature_pin <- function(fit) {
  if (!.gllvmTMB_mspl_pin_fit_ok(fit)) {
    .gllvmTMB_mspl_abort(
      c(
        "The internal MSPL curvature pin requires an {.code estimator = \"mspl\"} fit.",
        "x" = "The supplied object is not a valid MSPL fit.",
        ">" = "Use an existing MSPL point fit with its original fit metadata."
      ),
      class = "gllvmTMB_mspl_curvature_input"
    )
  }
  fl <- .gllvmTMB_mspl_pin_family_link(fit)
  allowed <- (identical(fl$family, "binomial") && identical(fl$link, "logit")) ||
    (identical(fl$family, "poisson") && identical(fl$link, "log")) ||
    (identical(fl$family, "gaussian") && identical(fl$link, "identity")) ||
    (identical(fl$family, "nbinom1") && identical(fl$link, "log")) ||
    (identical(fl$family, "nbinom2") && identical(fl$link, "log")) ||
    (identical(fl$family, "tweedie") && identical(fl$link, "log")) ||
    (identical(fl$family, "Beta") && identical(fl$link, "logit"))
  if (!isTRUE(allowed)) {
    .gllvmTMB_mspl_abort(
      c(
        "The internal MSPL curvature pin is fenced to Bernoulli logit, Poisson log, Gaussian identity, nbinom1/nbinom2 log, Tweedie log, and Beta logit.",
        "x" = "Resolved family {.val {fl$family}}, link {.val {fl$link}}.",
        ">" = "Use a supported MSPL family/link pair with intact family metadata."
      ),
      class = "gllvmTMB_mspl_curvature_family"
    )
  }
  mspl <- .gllvmTMB_mspl_pin_field(fit, "mspl")
  penalised <- .gllvmTMB_mspl_pin_field(fit, "tmb_obj")
  penalty_off <- .gllvmTMB_mspl_pin_field(mspl, "unpenalized_tmb_obj")
  if (is.null(penalised) || is.null(penalty_off)) {
    .gllvmTMB_mspl_abort(
      c(
        "The internal MSPL curvature pin needs both the penalised and penalty-off TMB tapes.",
        "x" = "At least one required TMB objective is missing.",
        ">" = "Use the original MSPL point fit retaining both TMB objectives."
      ),
      class = "gllvmTMB_mspl_curvature_tape"
    )
  }

  ## Missing estimator metadata remains an NA diagnostic for lightweight
  ## objectives. Explicit metadata must not silently swap Q_P and Q_0.
  qp_id <- .gllvmTMB_mspl_tape_estimator_id(penalised)
  q0_id <- .gllvmTMB_mspl_tape_estimator_id(penalty_off)
  raw_id <- function(obj) {
    env <- .gllvmTMB_mspl_pin_field(obj, "env")
    data <- .gllvmTMB_mspl_pin_field(env, "data")
    .gllvmTMB_mspl_pin_field(data, "estimator_id")
  }
  if ((!is.null(raw_id(penalised)) && !identical(qp_id, 1L)) ||
      (!is.null(raw_id(penalty_off)) && !identical(q0_id, 2L))) {
    .gllvmTMB_mspl_abort(
      c(
        "The internal MSPL curvature pin has invalid TMB tape estimator_id metadata.",
        "x" = "The penalised Q_P tape requires estimator_id 1 and the penalty-off Q_0 tape requires estimator_id 2.",
        ">" = "Use the original paired MSPL tapes without modifying or swapping their estimator IDs."
      ),
      class = "gllvmTMB_mspl_curvature_tape"
    )
  }

  opt <- .gllvmTMB_mspl_pin_field(fit, "opt")
  par <- .gllvmTMB_mspl_pin_field(opt, "par")
  ## Keep numerical failures typed, including an absent or malformed
  ## parameter vector; the pin is an availability diagnostic, not a fit.
  qp <- .gllvmTMB_mspl_numerical_hessian_status(penalised, par)
  q0 <- .gllvmTMB_mspl_numerical_hessian_status(penalty_off, par)

  list(
    family = fl$family,
    link = fl$link,
    public_se_withheld = is.null(.gllvmTMB_mspl_pin_field(fit, "sd_report")),
    ## Paper-aligned eventual reporting target (not a public SE tonight).
    paper_reporting_target = "Q_0",
    paper_reporting_rationale = paste(
      "Sterzinger & Kosmidis (2023) report SEs from the negative Hessian",
      "of the approximate / unpenalized log-likelihood at the MSPL point;",
      "Q_P/Q_0 positive definiteness establishes availability only."
    ),
    penalised = c(
      list(
        tape = "Q_P",
        role = "availability_only",
        paper_reporting_target = FALSE,
        estimator_id = qp_id,
        hessian_method = "stats::optimHess on the active penalised tape"
      ),
      qp
    ),
    penalty_off = c(
      list(
        tape = "Q_0",
        role = "paper_reporting_target",
        paper_reporting_target = TRUE,
        estimator_id = q0_id,
        hessian_method = "stats::optimHess on the penalty-off tape at the MSPL point",
        evaluated_not_optimised = TRUE
      ),
      q0
    )
  )
}
