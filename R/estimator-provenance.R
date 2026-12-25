## Internal estimator provenance (Arc 1A)
##
## Separates resolved integration, outer criterion, numerical kernel, and
## penalty-eval without changing accepted calls or the TMB tape contract.
## `estimator_id` remains the existing DATA integer 0/1/2; this file only
## *derives* it. Unexported. Do not advertise on print/summary/NEWS.

## Shared scalar guards for the integration fence, provenance and audit.
## Test the storage type before doing comparisons or integer conversion. In
## particular, logical values, factors and one-cell matrices are not numbers
## at the R/Julia boundary, even where R would silently coerce them.
.gllvmTMB_provenance_string <- function(x) {
  is.character(x) && !is.object(x) && is.null(dim(x)) &&
    length(x) == 1L && !is.na(x) && nzchar(trimws(x))
}

.gllvmTMB_provenance_flag <- function(x) {
  is.logical(x) && !is.object(x) && is.null(dim(x)) &&
    length(x) == 1L && !is.na(x)
}

.gllvmTMB_guard_number <- function(x) {
  typeof(x) %in% c("integer", "double") && !is.object(x) &&
    is.null(dim(x)) && length(x) == 1L && is.finite(x)
}

.gllvmTMB_guard_count <- function(x, minimum = 1L) {
  .gllvmTMB_guard_number(x) && x >= minimum &&
    x <= .Machine$integer.max && x == floor(x)
}

.gllvmTMB_estimator_compatibility_table <- function() {
  data.frame(
    public_estimator = c("ml", "ml", "ml", "ml", "mspl", "mspl"),
    reml = c(FALSE, FALSE, FALSE, TRUE, FALSE, FALSE),
    integration = c("laplace", "va", "aghq", "laplace", "laplace", "laplace"),
    tape_role = c(
      "primary", "primary", "primary", "primary",
      "primary", "penalty_off_provenance"
    ),
    criterion_id = c("la_ml", "va_elbo", "la_ml", "reml", "la_mspl", "la_mspl"),
    numeric_kernel_id = c(
      "legacy_ml", "va", "legacy_ml", "legacy_ml",
      "audited_stable_mspl", "audited_stable_mspl"
    ),
    penalty_eval_id = c("off", "off", "off", "off", "on", "provenance_off"),
    estimator_id = c(0L, NA_integer_, 0L, 0L, 1L, 2L),
    public_label = c("ML", "ML", "ML", "REML", "MSPL", "MSPL"),
    public_estimator_is_coarse = c(FALSE, TRUE, TRUE, FALSE, FALSE, FALSE),
    accepted = c(TRUE, TRUE, TRUE, TRUE, TRUE, TRUE),
    stringsAsFactors = FALSE
  )
}

.gllvmTMB_resolve_estimator_provenance <- function(estimator = "ml",
                                                  reml = FALSE,
                                                  integration = "laplace",
                                                  tape_role = "primary") {
  ## This is a descriptive resolver, not an admission fence. Preserve the
  ## historical defaults for NULL and unknown scalar route names. Reject
  ## malformed inputs before normalisation rather than taking their first
  ## element or coercing them to an executable estimator selector.
  if (is.null(estimator)) estimator <- "ml"
  if (!.gllvmTMB_provenance_string(estimator)) {
    cli::cli_abort(c(
      "Invalid {.arg estimator}: expected a single non-empty estimator string.",
      ">" = "Supply {.code estimator = \"ml\"} or {.code estimator = \"mspl\"}."
    ), call = NULL)
  }
  estimator <- unname(tolower(estimator))
  if (!estimator %in% c("ml", "mspl")) estimator <- "ml"
  if (!.gllvmTMB_provenance_flag(reml)) {
    cli::cli_abort(c(
      "Invalid {.arg reml}: expected a single non-missing logical value.",
      ">" = "Supply {.code reml = TRUE} or {.code reml = FALSE}."
    ), call = NULL)
  }
  reml <- isTRUE(reml)
  if (is.null(integration)) integration <- "laplace"
  if (!.gllvmTMB_provenance_string(integration)) {
    cli::cli_abort(c(
      "Invalid {.arg integration}: expected a single non-empty integration string.",
      ">" = "Supply {.val laplace}, {.val va}, or {.val aghq}."
    ), call = NULL)
  }
  integration <- unname(integration)
  if (!integration %in% c("laplace", "va", "aghq")) integration <- "laplace"
  if (is.null(tape_role)) tape_role <- "primary"
  if (!.gllvmTMB_provenance_string(tape_role)) {
    cli::cli_abort(c(
      "Invalid {.arg tape_role}: expected a single non-empty estimator tape role.",
      ">" = "Supply {.val primary} or {.val penalty_off_provenance}."
    ), call = NULL)
  }
  tape_role <- unname(tape_role)
  if (!tape_role %in% c("primary", "penalty_off_provenance") ||
      !identical(estimator, "mspl") || !identical(integration, "laplace")) {
    tape_role <- "primary"
  }

  tbl <- .gllvmTMB_estimator_compatibility_table()
  row <- tbl[
    tbl$public_estimator == estimator &
      tbl$reml == reml &
      tbl$integration == integration &
      tbl$tape_role == tape_role,
    ,
    drop = FALSE
  ]
  if (nrow(row) != 1L) {
    ## REML is only a Laplace-row in the table. An explicit REML+VA/AGHQ
    ## combination is not a current admitted route; record the resolved
    ## integration and keep the REML public label without inventing a TMB id.
    if (isTRUE(reml)) {
      row <- tbl[tbl$public_estimator == "ml" & tbl$reml & tbl$tape_role == "primary", , drop = FALSE]
      row$integration <- integration
      row$public_estimator_is_coarse <- !identical(integration, "laplace")
      row$criterion_id <- "reml"
      row$numeric_kernel_id <- if (identical(integration, "va")) "va" else "legacy_ml"
      row$estimator_id <- if (identical(integration, "va")) NA_integer_ else 0L
    } else {
      ## Last-resort descriptive row: never abort an accepted call.
      row <- tbl[tbl$public_estimator == "ml" & !tbl$reml & tbl$integration == "laplace" & tbl$tape_role == "primary", , drop = FALSE]
      row$integration <- integration
      row$criterion_id <- if (identical(integration, "va")) "va_elbo" else "la_ml"
      row$numeric_kernel_id <- if (identical(integration, "va")) "va" else "legacy_ml"
      row$estimator_id <- if (identical(integration, "va")) NA_integer_ else 0L
      row$public_estimator_is_coarse <- !identical(integration, "laplace")
    }
  }

  notes <- character()
  if (isTRUE(row$public_estimator_is_coarse) && identical(row$integration, "va")) {
    notes <- c(
      notes,
      "public label ML is coarse: this fit optimises a variational objective, not LA-ML"
    )
  }
  if (isTRUE(row$public_estimator_is_coarse) && identical(row$integration, "aghq")) {
    notes <- c(
      notes,
      "public label ML is coarse: this fit uses AGHQ, not Laplace"
    )
  }
  if (identical(row$penalty_eval_id, "provenance_off")) {
    notes <- c(
      notes,
      "estimator_id = 2 is the penalty-off stable kernel at the MSPL point, not public ML"
    )
  }

  penalty_off_tape <- NULL
  if (identical(estimator, "mspl") && identical(integration, "laplace") &&
      identical(tape_role, "primary")) {
    off <- .gllvmTMB_resolve_estimator_provenance(
      estimator = "mspl",
      reml = FALSE,
      integration = "laplace",
      tape_role = "penalty_off_provenance"
    )
    penalty_off_tape <- list(
      estimator_id = off$estimator_id,
      numeric_kernel_id = off$numeric_kernel_id,
      penalty_eval_id = off$penalty_eval_id,
      notes = off$notes
    )
  }

  list(
    criterion_id = as.character(row$criterion_id[[1L]]),
    numeric_kernel_id = as.character(row$numeric_kernel_id[[1L]]),
    penalty_eval_id = as.character(row$penalty_eval_id[[1L]]),
    integration = as.character(row$integration[[1L]]),
    estimator_id = as.integer(row$estimator_id[[1L]]),
    public_estimator = as.character(row$public_label[[1L]]),
    public_estimator_is_coarse = isTRUE(row$public_estimator_is_coarse[[1L]]),
    tape_role = tape_role,
    accepted = isTRUE(row$accepted[[1L]]),
    notes = notes,
    penalty_off_tape = penalty_off_tape
  )
}

.gllvmTMB_estimator_id_for_tape <- function(provenance) {
  ## Exact extraction prevents partial matching of estimator_id_* fields.
  ## VA deliberately has no TMB estimator id. Never coerce a flag, factor,
  ## character digit or fractional value into an executable tape selector.
  id <- NULL
  if (is.list(provenance) && !is.data.frame(provenance) &&
      is.null(dim(provenance)) &&
      sum(names(provenance) %in% "estimator_id") == 1L) {
    id <- provenance[["estimator_id"]]
  }
  if (!.gllvmTMB_guard_count(id, minimum = 0L) || id > 2L) {
    cli::cli_abort(c(
      "internal: provenance has no TMB estimator_id in {{0,1,2}}",
      ">" = "Resolve the estimator provenance again and select a TMB-backed tape with integer id 0, 1 or 2."
    ), call = NULL)
  }
  as.integer(id)
}

.gllvmTMB_resolved_integration <- function(fit) {
  if (!is.list(fit) || is.data.frame(fit) || !is.null(dim(fit))) {
    cli::cli_abort(c(
      "Invalid {.arg fit}: expected a list-like fitted model.",
      ">" = "Supply the fitted gllvmTMB object, not its parameters or summary."
    ), call = NULL)
  }
  route <- fit[["integration"]]
  if (!is.null(route) &&
      (!.gllvmTMB_provenance_string(route) ||
       !route %in% c("laplace", "va", "aghq"))) {
    cli::cli_abort(c(
      "Invalid fit integration: expected one supported integration string.",
      ">" = "Check the fitted object's integration field or refit with laplace, va or aghq."
    ), call = NULL)
  }
  aghq <- fit[["aghq"]]
  if (!is.null(aghq) &&
      (!is.list(aghq) || is.data.frame(aghq) || !is.null(dim(aghq)))) {
    cli::cli_abort(c(
      "Invalid fit aghq metadata: expected a list.",
      ">" = "Supply an intact fit with its original AGHQ metadata."
    ), call = NULL)
  }
  used <- aghq[["used"]]
  if (!is.null(used) && !.gllvmTMB_provenance_flag(used)) {
    cli::cli_abort(c(
      "Invalid fit aghq$used: expected a single non-missing logical value.",
      ">" = "Restore the fitted object's logical AGHQ usage flag or refit the model."
    ), call = NULL)
  }
  if (inherits(fit, "gllvmTMB_va") || identical(unname(route), "va")) {
    return("va")
  }
  ## The actual usage flag takes precedence over a requested AGHQ route
  ## when a fit fell back to Laplace. Older fits may store only the route.
  if (isTRUE(used) || (is.null(used) && identical(unname(route), "aghq"))) {
    return("aghq")
  }
  "laplace"
}

.gllvmTMB_attach_estimator_provenance <- function(fit,
                                                 estimator = "ml",
                                                 reml = FALSE,
                                                 integration = NULL,
                                                 tape_role = "primary") {
  ## Validate the fit even when the caller supplies a resolved route.
  resolved <- .gllvmTMB_resolved_integration(fit)
  if (is.null(integration)) integration <- resolved
  fit$estimator_provenance <- .gllvmTMB_resolve_estimator_provenance(
    estimator = estimator,
    reml = reml,
    integration = integration,
    tape_role = tape_role
  )
  fit
}
