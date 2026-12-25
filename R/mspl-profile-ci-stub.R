## Fenced LA-MSPL interval scaffolding (D-157 new construction).
##
## Not exported. Not a Design. Not public confint / vcov / se=TRUE.
## Coordinates with the same-sitting triad note:
##   docs/dev-log/research/2026-08-17-mspl-ci-wald-plus-profile.md
##
## Roles (Shinichi 2026-08-17; D-12 hero restated as "signature"):
##   Profile  = signature / primary claim path — NOT constructed here
##   Wald Q_0 = quickest baseline / availability check (D-149 pin)
##   Bootstrap = asymmetry — NOT constructed here
##
## This file must never be wired into R/z-confint-gllvmTMB.R.
## Public confint() stays refused by .gllvmTMB_mspl_assert_inference.
## Do not reopen Design 118. Do not call TMB::sdreport(). Do not export.

.gllvmTMB_mspl_ci_triad <- function() {
  list(
    profile = list(
      role = "signature",
      public = FALSE,
      status = "not_constructed",
      doctrine = "signature interval; primary claim path; not constructed here"
    ),
    wald_q0 = list(
      role = "quickest_baseline",
      tape = "Q_0",
      public = FALSE,
      status = "availability_check_only",
      doctrine = "quickest baseline and paper Wald target"
    ),
    bootstrap = list(
      role = "asymmetry",
      public = FALSE,
      status = "not_constructed",
      doctrine = "non-symmetric sampling; not a Wald-undercoverage repair"
    ),
    design_118 = "parked",
    sibling_triad_note = "see the dev-log research note on the Wald plus profile triad"
  )
}

.gllvmTMB_mspl_profile_ci_family_ok <- function(fit) {
  fl <- .gllvmTMB_mspl_pin_family_link(fit)
  ok <- (identical(fl$family, "gaussian") && identical(fl$link, "identity")) ||
    (identical(fl$family, "poisson") && identical(fl$link, "log"))
  c(fl, list(ok = isTRUE(ok)))
}

## Internal stub: accept a toy MSPL point fit (gaussian identity or
## poisson log, se=FALSE) and return a fenced scaffold.
##
## Wording (reconciled 2026-08-17 after #1090): binomial profile
## *bounds can be computed* on main via
## `.gllvmTMB_mspl_profile_feasibility()` (internal, calibrated=FALSE,
## public_confint refused). This scaffold is a separate toy door for
## gaussian/poisson point fits and still does NOT construct a
## calibrated / public profile CI — profile$status stays
## "not_constructed". Optional Wald Q_0 pin is the quick check only.
.gllvmTMB_mspl_profile_ci_scaffold <- function(fit, run_wald_q0 = FALSE) {
  if (!.gllvmTMB_mspl_pin_fit_ok(fit)) {
    .gllvmTMB_mspl_abort(
      c(
        "The MSPL profile-CI scaffold requires an {.code estimator = \"mspl\"} fit.",
        "x" = "The supplied object is not a valid MSPL fit.",
        ">" = "Use an existing Gaussian identity or Poisson log MSPL point fit."
      ),
      class = "gllvmTMB_mspl_profile_ci_input"
    )
  }
  if (!is.logical(run_wald_q0) || length(run_wald_q0) != 1L ||
      !is.null(dim(run_wald_q0)) || is.na(run_wald_q0)) {
    .gllvmTMB_mspl_abort(
      c(
        "Invalid {.arg run_wald_q0} for the MSPL profile-CI scaffold.",
        "x" = "run_wald_q0 must be a single non-missing logical value.",
        ">" = "Use FALSE to skip the Wald pin or TRUE to run the Q_0 availability check."
      ),
      class = "gllvmTMB_mspl_profile_ci_input"
    )
  }
  fl <- .gllvmTMB_mspl_profile_ci_family_ok(fit)
  if (!isTRUE(fl$ok)) {
    .gllvmTMB_mspl_abort(
      c(
        "The MSPL profile-CI scaffold is fenced to Gaussian identity or Poisson log point fits.",
        "x" = "Resolved family {.val {fl$family}}, link {.val {fl$link}}.",
        "i" = "This is a toy construction stub, not a public interval route.",
        ">" = "Use a Gaussian identity or Poisson log MSPL point fit with intact family metadata."
      ),
      class = "gllvmTMB_mspl_profile_ci_family"
    )
  }

  ## Inference metadata is optional on a lightweight point fit. Missing
  ## fields remain FALSE; malformed metadata cannot imply availability.
  mspl <- .gllvmTMB_mspl_pin_field(fit, "mspl")
  inference <- .gllvmTMB_mspl_pin_field(mspl, "inference")
  if (!is.null(inference) &&
      ((!is.list(inference) && !is.environment(inference)) ||
       is.data.frame(inference))) {
    .gllvmTMB_mspl_abort(
      c(
        "Invalid MSPL inference metadata for the profile-CI scaffold.",
        "x" = "The inference field must be a list or environment when supplied.",
        ">" = "Use the original MSPL inference metadata or omit the optional inference field."
      ),
      class = "gllvmTMB_mspl_profile_ci_input"
    )
  }
  inference_flag <- function(name) {
    value <- .gllvmTMB_mspl_pin_field(inference, name)
    if (is.null(value)) {
      return(FALSE)
    }
    if (!is.logical(value) || length(value) != 1L || !is.null(dim(value)) ||
        is.na(value)) {
      .gllvmTMB_mspl_abort(
        c(
          "Invalid MSPL inference metadata for the profile-CI scaffold.",
          "x" = "The inference field {.val {name}} must be a single non-missing logical value.",
          ">" = "Use TRUE or FALSE for each supplied inference flag, or omit the optional flag."
        ),
        class = "gllvmTMB_mspl_profile_ci_input"
      )
    }
    isTRUE(value)
  }
  inference_available <- inference_flag("available")
  inference_calibrated <- inference_flag("calibrated")

  wald <- list(
    role = "quickest_baseline",
    tape = "Q_0",
    run = isTRUE(run_wald_q0),
    public_interval = FALSE,
    repaired = FALSE
  )
  if (isTRUE(run_wald_q0)) {
    pin <- .gllvmTMB_mspl_curvature_pin(fit)
    wald$pin_status <- pin$penalty_off$status
    wald$hessian_pd <- pin$penalty_off$hessian_pd
    wald$minimum_eigenvalue <- pin$penalty_off$minimum_eigenvalue
    wald$note <- paste(
      "Q_0 availability / paper Wald target.",
      "Not the signature CI. Non-PD stays typed; no repair."
    )
  } else {
    wald$status <- "not_run"
    wald$note <- paste(
      "Set run_wald_q0=TRUE to attach the existing Q_0 pin.",
      "That pin is a quick baseline, not a public Wald interval."
    )
  }

  list(
    public_confint = "refused",
    public_vcov = "refused",
    public_se = "refused",
    triad = .gllvmTMB_mspl_ci_triad(),
    family = fl$family,
    link = fl$link,
    se_false_point = is.null(.gllvmTMB_mspl_pin_field(fit, "sd_report")),
    inference_available = inference_available,
    inference_calibrated = inference_calibrated,
    profile = list(
      role = "signature",
      status = "not_constructed",
      public_confint = "refused",
      reason = paste(
        "This scaffold does not construct a calibrated / public profile CI.",
        "Binomial profile *computability* exists on main (#1090",
        ".gllvmTMB_mspl_profile_feasibility; calibrated=FALSE); that probe",
        "is binomial-fenced and is not this toy gaussian/poisson stub.",
        "Any claim path still requires a new construction;",
        "Design 118 stays parked; public confint remains refused."
      ),
      objective_fork_unpicked = c(
        "A_penalised_Q_P",
        "B_unpenalized_Q_0_at_mspl_point",
        "C_hybrid"
      ),
      related_binomial_probe = ".gllvmTMB_mspl_profile_feasibility"
    ),
    wald_q0 = wald,
    bootstrap = list(
      role = "asymmetry",
      status = "not_constructed",
      public_interval = FALSE
    )
  )
}
