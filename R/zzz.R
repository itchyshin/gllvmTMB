## Package-level roxygen block for the auto-generated NAMESPACE entry
## that registers the compiled TMB engine (src/gllvmTMB.cpp).
#' @useDynLib gllvmTMB, .registration = TRUE
#' @section Current limitations and boundaries:
#' Before choosing a family, covariance source, estimator, or interval method,
#' read the
#' [current limitations and boundaries](https://itchyshin.github.io/gllvmTMB/articles/current-limits.html).
#' @keywords internal
"_PACKAGE"

## Session-scoped package state (one-shot advisories, keyed by dataset,
## loading shape and level).
.gllvmTMB_state <- new.env(parent = emptyenv())
.gllvmTMB_state$rotation_hints <- new.env(parent = emptyenv())

.onAttach <- function(libname, pkgname) {
  packageStartupMessage(
    "gllvmTMB is experimental. Use a documented tutorial, inspect fit ",
    "diagnostics, and read Current limitations and boundaries before treating ",
    "an estimate or interval as a scientific result. Convergence alone is not ",
    "enough. Broad package-wide interval coverage is not yet confirmed. A ",
    "handful of interval calculations for standardized factor loadings have been checked ",
    "for one Gaussian model, in a few fixed sample-size and rank combinations, ",
    "and for one fixed simulated dataset with known true values. The checks ",
    "apply only for fits that converge cleanly and do not carry over to other ",
    "sample sizes, ranks, models, or datasets. Total-variance penalty profiles ",
    "remain approximate; agreement with the exact answer has not been confirmed."
  )
}

.onLoad <- function(libname, pkgname) {
  ## #1759 / #1768. gllvm's generics mask getLoadings/getLV/getResidualCov/
  ## getResidualCor/simulate when that package is attached. Register on gllvm's
  ## S3 table at load, and again if gllvm is attached later in the session.
  if (isTRUE(.gllvm_mask_hook_installed)) {
    hooks <- getHook(packageEvent("gllvm", "onLoad"))
    hooked <- length(hooks) > 0L && any(vapply(
      hooks,
      function(h) identical(h, .gllvm_mask_on_gllvm_load),
      logical(1L)
    ))
    if (!hooked) {
      utils::assignInMyNamespace(".gllvm_mask_hook_installed", FALSE)
    }
  }
  if (!isTRUE(.gllvm_mask_hook_installed)) {
    setHook(
      packageEvent("gllvm", "onLoad"),
      .gllvm_mask_on_gllvm_load,
      action = "append"
    )
    utils::assignInMyNamespace(".gllvm_mask_hook_installed", TRUE)
  }
  if (isNamespaceLoaded("gllvm")) {
    .register_gllvm_masking_methods()
  }
}

.onUnload <- function(libpath) {
  if (exists(".gllvm_mask_hook_installed", envir = asNamespace("gllvmTMB"), inherits = FALSE)) {
    utils::assignInMyNamespace(".gllvm_mask_hook_installed", FALSE)
  }
  library.dynam.unload("gllvmTMB", libpath)
}
