## #1759 / #1768. Attaching gllvm can mask the five plain accessors below,
## stats::simulate and gllvmTMB::ordiplot. Forward calls from gllvm's S3
## generics (first formal `object`) without changing the native signatures.
##
## Registration is delayed, in the style of vctrs::s3_register: .onLoad
## registers immediately when gllvm is already loaded, and a package-load
## hook registers if gllvm is loaded later. gllvm is not imported.

.gllvm_mask_hook_installed <- FALSE

.gllvm_mask_classes <- c(
  "gllvmTMB",
  "gllvmTMB_multi",
  "gllvmTMB_mspl",
  "gllvmTMB_va",
  "gllvmTMB_julia"
)

.gllvm_mask_call <- function(fn, object, ...) {
  ## UseMethod can dispatch on a named fit in ... while object is missing.
  ## Leave that argument in place so the target matches it exactly once.
  if (missing(object) && "fit" %in% ...names()) {
    return(fn(...))
  }
  fn(fit = object, ...)
}

## Name both helper arguments so arguments in ... cannot rebind the target.
.gllvm_mask_getLoadings <- function(object, ...) {
  .gllvm_mask_call(fn = getLoadings, object = object, ...)
}

.gllvm_mask_getLV <- function(object, ...) {
  .gllvm_mask_call(fn = getLV, object = object, ...)
}

.gllvm_mask_getResidualCov <- function(object, ...) {
  .gllvm_mask_call(fn = getResidualCov, object = object, ...)
}

.gllvm_mask_getResidualCor <- function(object, ...) {
  .gllvm_mask_call(fn = getResidualCor, object = object, ...)
}

.gllvm_mask_VP <- function(object, ...) {
  .gllvm_mask_call(fn = VP, object = object, ...)
}

.gllvm_mask_ordiplot <- function(object, ...) {
  .gllvm_mask_call(fn = ordiplot.gllvmTMB_multi, object = object, ...)
}

.gllvm_mask_simulate <- function(object, ...) {
  stats::simulate(object, ...)
}

.gllvm_mask_methods <- list(
  getLoadings = .gllvm_mask_getLoadings,
  getLV = .gllvm_mask_getLV,
  getResidualCov = .gllvm_mask_getResidualCov,
  getResidualCor = .gllvm_mask_getResidualCor,
  VP = .gllvm_mask_VP,
  simulate = .gllvm_mask_simulate
)

.gllvm_mask_body_calls_usemethod <- function(fn, generic = NULL) {
  walk <- function(e) {
    if (!is.call(e)) {
      return(FALSE)
    }
    head <- e[[1L]]
    if (is.call(head) && length(head) == 3L &&
        identical(head[[2L]], quote(base)) &&
        (identical(head[[1L]], quote(`::`)) || identical(head[[1L]], quote(`:::`)))) {
      head <- head[[3L]]
    }
    if (identical(head, quote(UseMethod))) {
      ## Inspect the literal name without evaluating code from the generic.
      matched <- tryCatch(
        match.call(function(generic, object) NULL, e),
        error = function(err) NULL
      )
      name <- matched[["generic"]]
      return(is.character(name) && length(name) == 1L && !is.na(name) &&
        nzchar(name) && (is.null(generic) || identical(name, generic)))
    }
    ## Quoted calls and bodies of inner functions do not dispatch here.
    if (is.symbol(head) && as.character(head) %in%
        c("function", "quote", "substitute", "expression", "alist", "bquote", "~")) {
      return(FALSE)
    }
    ## Index directly to tolerate empty arguments such as x[, 1].
    for (i in seq_along(e)[-1L]) {
      if (!identical(e[[i]], quote(expr = )) && walk(e[[i]])) {
        return(TRUE)
      }
    }
    FALSE
  }
  walk(body(fn))
}

.gllvm_mask_is_generic <- function(fn, generic = NULL) {
  is.function(fn) && !is.primitive(fn) &&
    .gllvm_mask_body_calls_usemethod(fn, generic)
}

.register_gllvm_masking_methods <- function() {
  if (!isNamespaceLoaded("gllvm")) {
    return(invisible(FALSE))
  }
  ns <- asNamespace("gllvm")
  register <- function(genname, method, classes) {
    gen <- get0(genname, envir = ns, mode = "function", inherits = FALSE)
    ## registerS3method writes to the generic's defining environment. A
    ## re-export of stats::simulate would overwrite our native methods there.
    if (is.null(gen) || !identical(environment(gen), ns) ||
        !.gllvm_mask_is_generic(gen, genname)) {
      return(invisible(NULL))
    }
    for (cls in classes) {
      key <- paste(genname, cls, sep = ".")
      if (!identical(ns$.__S3MethodsTable__.[[key]], method)) {
        registerS3method(genname, cls, method, envir = ns)
      }
    }
  }
  for (genname in names(.gllvm_mask_methods)) {
    register(genname, .gllvm_mask_methods[[genname]], .gllvm_mask_classes)
  }
  ## Upgrade the optional NAMESPACE registration to accept gllvm's object =
  ## as well as the native fit = argument. Only multi fits have this method.
  register("ordiplot", .gllvm_mask_ordiplot, "gllvmTMB_multi")
  invisible(TRUE)
}

.gllvm_mask_on_gllvm_load <- function(...) {
  ## The session can retain this callback after .onUnload clears the flag.
  if (!isTRUE(.gllvm_mask_hook_installed)) {
    return(invisible(FALSE))
  }
  .register_gllvm_masking_methods()
}
