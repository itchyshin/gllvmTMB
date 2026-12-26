# ---------------------------------------------------------------------------
# R -> Julia bridge: run the experimental GLLVModels.jl bridge fitting path from R.
#
# `gllvmTMB(..., engine = "julia")` routes here: we marshal the response matrix +
# model spec to GLLVModels.jl's flat `bridge_fit` contract, run the Julia fitter, and
# unmarshal the result into a gllvmTMB-compatible list. JuliaCall is a SUGGESTED
# dependency — everything here errors cleanly if it (or the GLLVModels.jl path) is absent.
#
# Contract + family mapping: GLLVModels.jl bridge contract.
# ---------------------------------------------------------------------------

# session cache so JuliaCall + GLLVModels.jl load only once
.gllvm_jl_env <- new.env(parent = emptyenv())

# Bridge family strings admitted by the lean R bridge. Keep this conservative:
# the paired Julia checkout may expose broader low-level rows before R-side
# labels, scale maps, CI status, and parity evidence are ready (gllvmTMB#488).
.GLLVM_JULIA_BRIDGE_FAMILIES <- c(
  "gaussian",
  "poisson",
  "binomial",
  "binomial_probit",
  "binomial_cloglog",
  "negbinomial",
  "nb1",
  "beta",
  "gamma",
  "ordinal",
  "ordinal_probit"
)
.GLLVM_JULIA_BINOMIAL_FAMILIES <- c(
  "binomial",
  "binomial_probit",
  "binomial_cloglog"
)
.GLLVM_JULIA_GROUPED_DISPERSION_FAMILIES <- c(
  "negbinomial",
  "nb1",
  "beta",
  "gamma"
)
.GLLVM_JULIA_PERTRAIT_GROUPED_DISPERSION_FAMILIES <- c(
  "negbinomial",
  "nb1",
  "beta"
)
.GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES <- c(
  "ordinal",
  "ordinal_probit"
)
.GLLVM_JULIA_SCORE_POSTFIT_FAMILIES <- c(
  "gaussian",
  "poisson",
  .GLLVM_JULIA_BINOMIAL_FAMILIES,
  "negbinomial",
  "nb1",
  "beta",
  "gamma"
)
.GLLVM_JULIA_PREDICT_FAMILIES <- c(
  .GLLVM_JULIA_SCORE_POSTFIT_FAMILIES,
  .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES
)
.GLLVM_JULIA_RESIDUAL_FAMILIES <- .GLLVM_JULIA_SCORE_POSTFIT_FAMILIES
.GLLVM_JULIA_SIMULATE_FAMILIES <- .GLLVM_JULIA_SCORE_POSTFIT_FAMILIES
.GLLVM_JULIA_ORDINATION_FAMILIES <- .GLLVM_JULIA_BRIDGE_FAMILIES
.GLLVM_JULIA_MASK_FAMILIES <- c(
  "poisson",
  .GLLVM_JULIA_BINOMIAL_FAMILIES,
  "negbinomial",
  "nb1",
  "beta",
  "gamma",
  .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES
)
.GLLVM_JULIA_X_FAMILIES <- c(
  "gaussian",
  "poisson",
  "binomial",
  "negbinomial",
  "nb1",
  "beta",
  "gamma",
  .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES
)
.GLLVM_JULIA_XLV_FAMILIES <- c(
  "gaussian",
  "poisson",
  .GLLVM_JULIA_BINOMIAL_FAMILIES,
  "negbinomial",
  "beta",
  "gamma"
)
.GLLVM_JULIA_MIXED_FAMILY <- "mixed-family vector"
.GLLVM_JULIA_MIXED_COMPONENT_FAMILIES <- c(
  "gaussian",
  "poisson",
  "binomial"
)
.GLLVM_JULIA_CI_NO_X_FAMILIES <- setdiff(
  .GLLVM_JULIA_BRIDGE_FAMILIES,
  .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES
)
.GLLVM_JULIA_MASK_CI_FAMILIES <- setdiff(
  .GLLVM_JULIA_MASK_FAMILIES,
  .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES
)
## nb1 X point fits are routed (#488 step 2) and ordinal X point fits (#488
## step 3); their CI under X stays gated until each has its own parity evidence.
.GLLVM_JULIA_X_CI_FAMILIES <- setdiff(
  .GLLVM_JULIA_X_FAMILIES,
  c("nb1", .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES)
)
## NB1-X and ordinal-X point fits (#488 steps 2–3) stay off the default Julia
## bridge until twin CI has Julia; opt in with control$julia_bridge = TRUE.
.GLLVM_JULIA_X_FAMILIES_BRIDGE_OPTIN <- c(
  "nb1",
  .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES
)

.gllvm_julia_x_families_admitted <- function(julia_bridge = FALSE) {
  if (isTRUE(julia_bridge)) {
    .GLLVM_JULIA_X_FAMILIES
  } else {
    setdiff(.GLLVM_JULIA_X_FAMILIES, .GLLVM_JULIA_X_FAMILIES_BRIDGE_OPTIN)
  }
}
.GLLVM_JULIA_CAPABILITY_LOGICAL_COLUMNS <- c(
  "fit_no_x",
  "fixed_effect_X",
  "missing_response",
  "cbind_binomial",
  "predictor_informed_lv",
  "ci_no_x_wald",
  "ci_no_x_profile",
  "ci_no_x_bootstrap",
  "ci_mask_wald",
  "ci_mask_profile",
  "ci_mask_bootstrap",
  "ci_x_wald",
  "ci_x_profile",
  "ci_x_bootstrap",
  "postfit_coef",
  "postfit_fit_stats",
  "postfit_summary",
  "postfit_predict",
  "postfit_residuals",
  "postfit_simulate",
  "postfit_ordination"
)

.gllvm_julia_gate_registry <- function() {
  data.frame(
    gate_id = c(
      "GJL-GATE-FAMILY",
      "GJL-GATE-MIXED-CI",
      "GJL-GATE-ORDINAL-CI",
      "GJL-GATE-MASK-X-CI",
      "GJL-GATE-X-CI",
      "GJL-GATE-NEWDATA-PREDICT",
      "GJL-GATE-PROB-CLASS-NONORDINAL",
      "GJL-GATE-ORDINAL-RESIDUAL",
      "GJL-GATE-NEWDATA-SIMULATE",
      "GJL-GATE-UNCONDITIONAL-SIMULATE",
      "GJL-GATE-ORDINAL-SIMULATE",
      "GJL-GATE-NO-CI-PAYLOAD",
      "GJL-GATE-CORRELATION-INTERVALS",
      "GJL-GATE-STRUCTURED-TERMS",
      "GJL-GATE-MULTI-RR",
      "GJL-GATE-MASK-X",
      "GJL-GATE-X-FAMILY",
      "GJL-GATE-X-DESIGN",
      "GJL-GATE-XLV-FAMILY",
      "GJL-GATE-XLV-CI",
      "GJL-GATE-MASK-XLV",
      "GJL-GATE-X-XLV"
    ),
    status = "gated",
    source = c(
      "family mapping",
      "direct wrapper CI",
      "direct wrapper CI",
      "direct wrapper CI",
      "direct wrapper CI",
      "postfit prediction",
      "postfit prediction",
      "postfit residuals",
      "postfit simulation",
      "postfit simulation",
      "postfit simulation",
      "postfit confint",
      "correlation extractor",
      "main dispatch",
      "main dispatch",
      "main dispatch",
      "main dispatch",
      "main dispatch",
      "direct wrapper / main dispatch",
      "direct wrapper / main dispatch",
      "direct wrapper / main dispatch",
      "direct wrapper / main dispatch"
    ),
    reason = c(
      "R bridge lacks payload labels, scale maps, or tests for the family.",
      "Mixed-family CI/status payloads are not specified.",
      "Per-trait ordinal CI endpoints are not routed.",
      "Masks combined with fixed-effect X have no CI/status contract.",
      "Fixed-effect-X CI endpoints are admitted for a smaller family set.",
      "Only retained in-sample score/fitted payloads are routed.",
      "Probability/class output is ordinal-only.",
      "Ordinal residual semantics are not specified.",
      "Only retained in-sample fitted payloads are simulated.",
      "Unconditional random-effect redraws are not routed.",
      "Ordinal simulation semantics are not specified.",
      "The object has no stored or recomputable CI payload.",
      "Correlation interval helpers need endpoint/status semantics.",
      "Structured covariance terms need Julia structured-fit payloads.",
      "Multiple reduced-rank latent blocks are not routed.",
      "Response masks plus fixed-effect X are not routed.",
      "Fixed-effect X is admitted for complete one-part rows only.",
      "Non-Gaussian X rows require the canonical 0 + trait design.",
      "Predictor-informed latent-score covariates are admitted only for Gaussian, Poisson, NB2, Gamma, Beta, and binomial standard-link bridge rows.",
      "Profile/bootstrap confidence intervals for predictor-informed latent-score bridge rows are not admitted; Wald X_lv CI payloads are routed as reader plumbing only.",
      "Response masks plus predictor-informed latent-score covariates are not routed.",
      "Fixed-effect X plus predictor-informed latent-score covariates are not routed."
    ),
    representative_test = "tests/testthat/test-julia-bridge.R",
    issue = "gllvmTMB#488",
    validation_row = c(
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge covariance/ordination extractor (partial)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)",
      "Julia-bridge point-estimate route (partial evidence)"
    ),
    stringsAsFactors = FALSE
  )
}

#' Current R-side gate registry for the Julia bridge
#'
#' `gllvm_julia_gate_registry()` reports the deliberate `engine = "julia"`
#' refusals that are part of the R bridge contract. It is a read-only audit
#' table for interpreting `GJL-GATE-*` error IDs; it does not widen the bridge
#' or load Julia.
#'
#' @return A data frame with gate id, status, source, reason, representative
#'   test file, GitHub issue, and validation-row linkage. The `validation_row`
#'   column links each row to an internal validation-register entry: rows
#'   tied to the lean bridge admission surface are distinguished from rows
#'   tied to raw unit-tier covariance/extractor boundaries.
#' @examples
#' head(gllvm_julia_gate_registry())
#' @keywords internal
#' @noRd
gllvm_julia_gate_registry <- function() {
  .gllvm_julia_gate_registry()
}

.gllvm_julia_gate_message <- function(gate_id, ...) {
  registry <- .gllvm_julia_gate_registry()
  if (!gate_id %in% registry$gate_id) {
    stop("Unknown Julia bridge gate id: ", gate_id, call. = FALSE)
  }
  paste0("[", gate_id, "] ", paste0(...))
}

# Set up JuliaCall and load the GLLVModels.jl engine (once per R session).
#
# The GLLVModels path names are canonical. Earlier path names are retained as
# compatibility aliases so existing local configurations continue to locate the
# renamed checkout.
.gllvm_julia_project_path <- function() {
  candidates <- c(
    getOption("gllvmTMB.GLLVModels.jl.path", ""),
    Sys.getenv("GLLVMODELS_JL_PATH", ""),
    getOption("gllvmTMB.GLLVM.jl.path", ""),
    Sys.getenv("GLLVM_JL_PATH", "")
  )
  candidates <- as.character(candidates)
  candidates <- candidates[!is.na(candidates) & nzchar(candidates)]
  if (length(candidates)) candidates[[1L]] else ""
}

.gllvm_julia_quote <- function(path) {
  chars <- strsplit(path, "", fixed = TRUE)[[1L]]
  paste0(
    vapply(
      chars,
      function(ch) if (ch %in% c("\\", '"')) paste0("\\", ch) else ch,
      character(1)
    ),
    collapse = ""
  )
}
# --- Linux: Julia's own libunwind must be preloaded before R starts ----------
#
# Embedding Julia in R on Linux can crash R (segmentation fault inside
# JuliaCall::julia_setup()) when the system libunwind is used instead of the
# copy shipped with Julia. LD_PRELOAD is read by the dynamic loader at process
# start, so it cannot be repaired from inside R; the honest fix is to detect the
# missing preload before Julia starts and say exactly what to add.

# Shared libraries mapped into this process ("" when the maps file is absent).
.gllvm_julia_mapped_libs <- function(maps_file = "/proc/self/maps") {
  if (!file.exists(maps_file)) {
    return(character())
  }
  lines <- tryCatch(readLines(maps_file, warn = FALSE), error = function(e) character())
  paths <- sub("^[^/]*", "", lines)
  unique(paths[nzchar(paths)])
}

# "not_linux", "julia_running", "ok" or "missing".
.gllvm_julia_libunwind_status <- function(
  sysname = Sys.info()[["sysname"]],
  mapped = .gllvm_julia_mapped_libs()
) {
  if (!identical(sysname, "Linux")) {
    return("not_linux")
  }
  if (any(grepl("libjulia", basename(mapped), fixed = TRUE))) {
    return("julia_running")
  }
  unwind <- mapped[grepl("libunwind", basename(mapped), fixed = TRUE)]
  if (any(grepl("/julia/", unwind, fixed = TRUE))) "ok" else "missing"
}

# Path to a Julia binary: `julia_home/julia` when given, else `julia` on PATH.
.gllvm_julia_binary <- function(julia_home = "") {
  if (nzchar(julia_home)) {
    return(file.path(julia_home, "julia"))
  }
  unname(Sys.which("julia"))
}

# LD_LIBRARY_PATH for a Julia child process. On Linux, R puts system library
# folders on it, and they win over the libraries bundled with Julia. Julia 1.13
# then loads an older system libzstd and cannot unpack its package registry
# (#2159). Folders that hold a libzstd are left out; the others stay, because
# RCall may need them to load libR.
.gllvm_julia_child_ld_path <- function(value = Sys.getenv("LD_LIBRARY_PATH")) {
  dirs <- strsplit(value, ":", fixed = TRUE)[[1L]]
  has_zstd <- vapply(
    dirs,
    function(d) length(Sys.glob(file.path(d, "libzstd.so*"))) > 0L,
    logical(1)
  )
  paste(dirs[!has_zstd], collapse = ":")
}

# Run Julia as a child process; returns stdout lines with attribute "status".
.gllvm_julia_run <- function(julia_bin, args, sysname = Sys.info()[["sysname"]]) {
  old <- Sys.getenv("LD_LIBRARY_PATH", NA)
  if (identical(sysname, "Linux") && !is.na(old)) {
    on.exit(Sys.setenv(LD_LIBRARY_PATH = old), add = TRUE)
    Sys.setenv(LD_LIBRARY_PATH = .gllvm_julia_child_ld_path(old))
  }
  out <- suppressWarnings(system2(julia_bin, args, stdout = TRUE, stderr = TRUE))
  if (is.null(attr(out, "status"))) attr(out, "status") <- 0L
  out
}

# Julia's Sys.BINDIR ("" when Julia cannot be run).
.gllvm_julia_bindir <- function(julia_home = "") {
  if (nzchar(julia_home)) {
    return(julia_home)
  }
  julia_bin <- .gllvm_julia_binary()
  if (!nzchar(julia_bin)) {
    return("")
  }
  out <- tryCatch(
    .gllvm_julia_run(julia_bin, c("--startup-file=no", "-e", shQuote("print(Sys.BINDIR)"))),
    error = function(e) structure(character(), status = 1L)
  )
  if (!identical(as.integer(attr(out, "status")), 0L) || !length(out)) {
    return("")
  }
  out[[length(out)]]
}

.gllvm_julia_libunwind_message <- function(bindir, preload = Sys.getenv("LD_PRELOAD", "")) {
  lib <- if (nzchar(bindir)) {
    file.path(dirname(bindir), "lib", "julia", "libunwind.so.8")
  } else {
    "<Julia's Sys.BINDIR>/../lib/julia/libunwind.so.8"
  }
  value <- if (nzchar(preload)) paste0(lib, ":", preload) else lib
  paste0(
    "engine = 'julia' on Linux needs Julia's own libunwind preloaded into R; ",
    "without it R crashes (segmentation fault) when Julia starts. ",
    "LD_PRELOAD is read only when a process starts, so it cannot be set from inside R. ",
    "Quit R and start it again from a shell where this line has been run ",
    "(for example, add it to ~/.bashrc):\n",
    "  export LD_PRELOAD=", value, "\n",
    "To skip this check, set options(gllvmTMB.julia_check_libunwind = FALSE)."
  )
}

.gllvm_julia_check_libunwind <- function(
  julia_home = "",
  status = .gllvm_julia_libunwind_status()
) {
  if (isFALSE(getOption("gllvmTMB.julia_check_libunwind", TRUE))) {
    return(invisible(status))
  }
  if (identical(status, "missing")) {
    stop(.gllvm_julia_libunwind_message(.gllvm_julia_bindir(julia_home)), call. = FALSE)
  }
  invisible(status)
}

# --- one resolved Julia environment for JuliaCall and GLLVModels -----------
#
# JuliaCall loads RCall and Suppressor when Julia starts. If that happens in the
# default environment and GLLVModels is then activated from its own checkout,
# shared dependencies can resolve to different versions and precompilation
# fails (for example `UndefVarError: laplacecdf`). Starting Julia in one
# environment that holds GLLVModels, RCall and Suppressor avoids the clash.

# "1.12.6" for the Julia at `julia_bin` ("" when it cannot be run). The path
# alone does not identify Julia: juliaup keeps it when the version changes.
.gllvm_julia_version <- function(julia_bin) {
  if (!nzchar(julia_bin)) {
    return("")
  }
  out <- tryCatch(.gllvm_julia_run(julia_bin, "--version"), error = function(e) character())
  version <- grep("^julia version ", out, value = TRUE)
  if (length(version)) sub("^julia version ", "", version[[1L]]) else ""
}

.gllvm_julia_env_dir <- function(jl_path, julia_bin = "", julia_version = "") {
  key_file <- tempfile()
  on.exit(unlink(key_file), add = TRUE)
  writeLines(c(normalizePath(jl_path, mustWork = FALSE), julia_bin, julia_version), key_file)
  key <- substr(unname(tools::md5sum(key_file)), 1L, 12L)
  file.path(tools::R_user_dir("gllvmTMB", "cache"), "julia-env", key)
}

# Written only after a complete build. Manifest.toml cannot serve as the marker:
# Pkg.develop() writes it before the later build steps, which may still fail.
.gllvm_julia_env_marker <- function(env_dir) {
  file.path(env_dir, "gllvmTMB-build-complete")
}

# TRUE when the environment must be (re)built: no complete build yet, or the
# checkout's Project.toml is newer than the last complete build.
.gllvm_julia_env_stale <- function(env_dir, jl_path) {
  marker <- .gllvm_julia_env_marker(env_dir)
  if (!file.exists(marker)) {
    return(TRUE)
  }
  project <- file.path(jl_path, "Project.toml")
  file.exists(project) && isTRUE(file.mtime(project) > file.mtime(marker))
}

.gllvm_julia_env_build <- function(env_dir, jl_path, julia_bin) {
  if (!nzchar(julia_bin)) {
    stop(
      "engine = 'julia': cannot find a Julia binary to build the bridge environment. ",
      "Put `julia` on PATH, or pass julia_home = '<Julia bin directory>'.",
      call. = FALSE
    )
  }
  dir.create(env_dir, recursive = TRUE, showWarnings = FALSE)
  marker <- .gllvm_julia_env_marker(env_dir)
  unlink(marker)
  message(
    "gllvmTMB: building the Julia environment for engine = 'julia' in ", env_dir,
    " (GLLVModels.jl from ", jl_path, ", RCall, Suppressor). This is done once ",
    "and can take several minutes."
  )
  code <- paste0(
    "import Pkg; Pkg.develop(path = ARGS[1]); ",
    "Pkg.add([\"RCall\", \"Suppressor\"]); Pkg.precompile()"
  )
  out <- .gllvm_julia_run(
    julia_bin,
    c(
      "--startup-file=no",
      paste0("--project=", shQuote(env_dir)),
      "-e", shQuote(code),
      shQuote(normalizePath(jl_path, mustWork = FALSE))
    )
  )
  if (!identical(as.integer(attr(out, "status")), 0L)) {
    log_file <- file.path(env_dir, "gllvmTMB-build.log")
    ## The folder may be the thing that failed, so do not rely on writing to it.
    logged <- tryCatch(
      {
        suppressWarnings(writeLines(out, log_file))
        TRUE
      },
      error = function(e) FALSE
    )
    ## The cause is on the first ERROR line; the last lines are stack frames.
    first <- grep("ERROR:", out, fixed = TRUE)
    shown <- if (length(first)) {
      utils::head(out[first[[1L]]:length(out)], 20L)
    } else {
      utils::tail(out, 20L)
    }
    stop(
      "engine = 'julia': building the Julia environment in ", env_dir, " failed. ",
      if (logged) paste0("The full Julia output is in ", log_file, "."),
      "\n",
      if (length(first)) "From the first error:\n" else "Last Julia output:\n",
      paste(shown, collapse = "\n"),
      call. = FALSE
    )
  }
  writeLines("complete", marker)
  invisible(env_dir)
}

# Return the Julia project to start in, building the managed one if needed.
.gllvm_julia_resolve_project <- function(julia_project, jl_path, julia_home) {
  if (nzchar(julia_project)) {
    return(julia_project)
  }
  julia_bin <- .gllvm_julia_binary(julia_home)
  env_dir <- .gllvm_julia_env_dir(jl_path, julia_bin, .gllvm_julia_version(julia_bin))
  if (.gllvm_julia_env_stale(env_dir, jl_path)) {
    .gllvm_julia_env_build(env_dir, jl_path, julia_bin)
  }
  env_dir
}

#' Set up JuliaCall and load the GLLVModels.jl engine (once per R session).
#'
#' Julia is started in one resolved Julia environment that holds GLLVModels.jl
#' (developed from `jl_path`) together with RCall and Suppressor, the packages
#' JuliaCall loads. Unless `julia_project` names such an environment, the first
#' call builds one under `tools::R_user_dir("gllvmTMB", "cache")` (this runs
#' Julia once and can take several minutes) and reuses it afterwards. Building
#' needs `julia` on `PATH` or `julia_home`. Each Julia version has its own
#' environment. It is rebuilt when the last build did not finish or when the
#' checkout's `Project.toml` is newer than the last complete build.
#' Starting Julia in the default environment and switching to the checkout later
#' can fail to precompile shared dependencies.
#'
#' On Linux, Julia's own `libunwind` must be preloaded into R, or R crashes when
#' Julia starts. `LD_PRELOAD` cannot be set once R is running, so before
#' starting Julia this function checks for the preload and, if it is missing,
#' stops with the exact `export LD_PRELOAD=...` line to run before starting R.
#' Set `options(gllvmTMB.julia_check_libunwind = FALSE)` to skip the check.
#'
#' @param jl_path Path to the GLLVModels.jl project that provides `bridge_fit`
#'   (default: option `gllvmTMB.GLLVModels.jl.path` or env
#'   `GLLVMODELS_JL_PATH`). Earlier path settings remain accepted as
#'   compatibility aliases.
#' @param julia_home Julia `bin` directory (default: option `gllvmTMB.julia_home`
#'   or env `JULIA_HOME`; if unset, `julia` must be on `PATH`, unless
#'   `julia_project` is given).
#' @param julia_project A resolved Julia environment that already holds
#'   GLLVModels, RCall and Suppressor (default: option
#'   `gllvmTMB.julia_project`). If empty, gllvmTMB builds and manages one.
#' @return Invisibly `TRUE` once ready.
#' @export
gllvm_julia_setup <- function(
  jl_path = .gllvm_julia_project_path(),
  julia_home = getOption("gllvmTMB.julia_home", Sys.getenv("JULIA_HOME", "")),
  julia_project = getOption("gllvmTMB.julia_project", "")
) {
  if (isTRUE(.gllvm_jl_env$ready)) {
    return(invisible(TRUE))
  }
  if (!requireNamespace("JuliaCall", quietly = TRUE)) {
    stop(
      "engine = 'julia' requires the 'JuliaCall' package. Install it with install.packages('JuliaCall').",
      call. = FALSE
    )
  }
  if (identical(jl_path, "")) {
    stop(
      "engine = 'julia': set the GLLVModels.jl project path via ",
      "options(gllvmTMB.GLLVModels.jl.path = '/path/to/GLLVModels.jl') or the GLLVMODELS_JL_PATH env var. ",
      "Earlier path settings remain accepted as compatibility aliases.",
      call. = FALSE
    )
  }
  .gllvm_julia_check_libunwind(julia_home)
  project <- .gllvm_julia_resolve_project(julia_project, jl_path, julia_home)
  old_project <- Sys.getenv("JULIA_PROJECT", NA_character_)
  on.exit(
    if (is.na(old_project)) Sys.unsetenv("JULIA_PROJECT") else Sys.setenv(JULIA_PROJECT = old_project),
    add = TRUE
  )
  Sys.setenv(JULIA_PROJECT = project)
  if (identical(julia_home, "")) {
    JuliaCall::julia_setup(installJulia = FALSE, verbose = FALSE)
  } else {
    JuliaCall::julia_setup(
      JULIA_HOME = julia_home,
      installJulia = FALSE,
      verbose = FALSE
    )
  }
  JuliaCall::julia_command(sprintf(
    paste0(
      'import Pkg; Pkg.activate("%s"); ',
      'try; @eval using GLLVModels; ',
      'catch err; error("gllvmTMB now loads GLLVModels.jl. Update the checkout at this path to GLLVModels.jl; ',
      'earlier path aliases select a path only and cannot load the current module. Original error: $(sprint(showerror, err))"); end'
    ),
    .gllvm_julia_quote(project)
  ))
  .gllvm_jl_env$ready <- TRUE
  invisible(TRUE)
}

#' Current R-side capability ledger for the Julia bridge
#'
#' `gllvm_julia_capabilities()` reports the rows currently admitted by the lean
#' R `engine = "julia"` bridge before any JuliaCall setup. It is deliberately
#' conservative: the paired `GLLVModels.jl` checkout may expose broader engine rows
#' before R-side payload labels, public-scale maps, confidence-interval status,
#' and native `gllvmTMB` parity evidence are complete.
#'
#' @param julia_bridge If `TRUE`, include NB1 and per-trait ordinal fixed-effect
#'   `X` rows in the `fixed_effect_X` column. Default `FALSE`.
#' @return A data frame with one row per admitted bridge family plus the narrow
#'   mixed-family vector route. Boolean columns mark the current R-side fit,
#'   transport, predictor-informed latent-score `X_lv`, no-X CI, masked no-X
#'   CI, complete-response fixed-effect-X CI, and post-fit cells. CI columns are
#'   deliberately scoped: `ci_no_x_*` does not imply masked, mixed-family,
#'   fixed-effect-X, or `X_lv` intervals; `ci_mask_*` covers only no-X
#'   response-mask rows; and `ci_x_*` covers only complete-response
#'   fixed-effect-X rows. `status` is `"partial"` for every current row, with
#'   the boundary recorded in `notes`.
#' @examples
#' head(gllvm_julia_capabilities())
#' @keywords internal
#' @noRd
gllvm_julia_capabilities <- function(julia_bridge = FALSE) {
  x_admitted <- .gllvm_julia_x_families_admitted(julia_bridge)
  families <- .GLLVM_JULIA_BRIDGE_FAMILIES
  notes <- vapply(
    families,
    .gllvm_julia_capability_note,
    character(1),
    x_admitted = x_admitted
  )
  out <- data.frame(
    family = families,
    fit_no_x = TRUE,
    fixed_effect_X = families %in% x_admitted,
    missing_response = families %in% .GLLVM_JULIA_MASK_FAMILIES,
    cbind_binomial = families %in% .GLLVM_JULIA_BINOMIAL_FAMILIES,
    predictor_informed_lv = families %in% .GLLVM_JULIA_XLV_FAMILIES,
    ci_no_x_wald = families %in% .GLLVM_JULIA_CI_NO_X_FAMILIES,
    ci_no_x_profile = families %in% .GLLVM_JULIA_CI_NO_X_FAMILIES,
    ci_no_x_bootstrap = families %in% .GLLVM_JULIA_CI_NO_X_FAMILIES,
    ci_mask_wald = families %in% .GLLVM_JULIA_MASK_CI_FAMILIES,
    ci_mask_profile = families %in% .GLLVM_JULIA_MASK_CI_FAMILIES,
    ci_mask_bootstrap = families %in% .GLLVM_JULIA_MASK_CI_FAMILIES,
    ci_x_wald = families %in% .GLLVM_JULIA_X_CI_FAMILIES,
    ci_x_profile = families %in% .GLLVM_JULIA_X_CI_FAMILIES,
    ci_x_bootstrap = families %in% .GLLVM_JULIA_X_CI_FAMILIES,
    postfit_coef = TRUE,
    postfit_fit_stats = TRUE,
    postfit_summary = TRUE,
    postfit_predict = families %in% .GLLVM_JULIA_PREDICT_FAMILIES,
    postfit_residuals = families %in% .GLLVM_JULIA_RESIDUAL_FAMILIES,
    postfit_simulate = families %in% .GLLVM_JULIA_SIMULATE_FAMILIES,
    postfit_ordination = families %in% .GLLVM_JULIA_ORDINATION_FAMILIES,
    status = "partial",
    notes = notes,
    stringsAsFactors = FALSE
  )
  mixed <- data.frame(
    family = .GLLVM_JULIA_MIXED_FAMILY,
    fit_no_x = TRUE,
    fixed_effect_X = FALSE,
    missing_response = FALSE,
    cbind_binomial = FALSE,
    predictor_informed_lv = FALSE,
    ci_no_x_wald = FALSE,
    ci_no_x_profile = FALSE,
    ci_no_x_bootstrap = FALSE,
    ci_mask_wald = FALSE,
    ci_mask_profile = FALSE,
    ci_mask_bootstrap = FALSE,
    ci_x_wald = FALSE,
    ci_x_profile = FALSE,
    ci_x_bootstrap = FALSE,
    postfit_coef = TRUE,
    postfit_fit_stats = TRUE,
    postfit_summary = TRUE,
    postfit_predict = TRUE,
    postfit_residuals = TRUE,
    postfit_simulate = TRUE,
    postfit_ordination = TRUE,
    status = "partial",
    notes = paste(
      "complete balanced no-X/no-mask/no-CI mixed-family route;",
      "coef(), summary(), in-sample predict()/fitted(),",
      "response/Pearson residuals, conditional simulate(), and raw unit-tier",
      "covariance/ordination accessors are routed from retained payloads;",
      "CI, masks, fixed-effect X, newdata, and richer extractor parity remain gated;",
      "component families:",
      paste(.GLLVM_JULIA_MIXED_COMPONENT_FAMILIES, collapse = ", ")
    ),
    stringsAsFactors = FALSE
  )
  rbind(out, mixed)
}

.gllvm_julia_capabilities_df <- function(caps, source = "capability surface") {
  out <- if (is.data.frame(caps)) {
    caps
  } else if (is.list(caps)) {
    as.data.frame(unclass(caps), stringsAsFactors = FALSE)
  } else {
    as.data.frame(caps, stringsAsFactors = FALSE)
  }
  required <- c(
    "family",
    .GLLVM_JULIA_CAPABILITY_LOGICAL_COLUMNS,
    "status",
    "notes"
  )
  missing <- setdiff(required, names(out))
  if (length(missing)) {
    cli::cli_abort(c(
      "{.arg {source}} is missing required bridge capability columns.",
      "x" = "Missing: {paste(missing, collapse = ', ')}"
    ))
  }
  out <- out[, required]
  out$family <- as.character(out$family)
  out$status <- as.character(out$status)
  out$notes <- as.character(out$notes)
  for (col in .GLLVM_JULIA_CAPABILITY_LOGICAL_COLUMNS) {
    out[[col]] <- as.logical(out[[col]])
  }
  out
}

.gllvm_julia_expected_capability_drifts <- function() {
  ## Explicit R-side gates where GLLVModels.jl exposes a broader low-level
  ## capability than the default lean R bridge (julia_bridge = FALSE).
  ## Any divergence not listed here is reported as `status == "unregistered"`.
  data.frame(
    family = c(
      "gaussian",
      "nb1",
      "nb1",
      "nb1",
      "nb1",
      "ordinal",
      "ordinal_probit",
      "lognormal",
      "betabinomial",
      "zip",
      "zinb",
      "zib",
      "truncated_poisson"
    ),
    capability = c(
      "missing_response",
      "fixed_effect_X",
      "ci_x_wald",
      "ci_x_profile",
      "ci_x_bootstrap",
      "fixed_effect_X",
      "fixed_effect_X",
      "family",
      "family",
      "family",
      "family",
      "family",
      "family"
    ),
    direction = "julia_broader_than_r",
    gate_id = c(
      "GJL-GATE-GAUSSIAN-MASK",
      "GJL-GATE-X-FAMILY",
      "GJL-GATE-X-CI",
      "GJL-GATE-X-CI",
      "GJL-GATE-X-CI",
      "GJL-GATE-X-FAMILY",
      "GJL-GATE-X-FAMILY",
      "GJL-GATE-FAMILY",
      "GJL-GATE-FAMILY",
      "GJL-GATE-FAMILY",
      "GJL-GATE-FAMILY",
      "GJL-GATE-FAMILY",
      "GJL-GATE-FAMILY"
    ),
    issue = c(
      "gllvmTMB#2167",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488",
      "gllvmTMB#488"
    ),
    validation_row = "Julia-bridge point-estimate route (partial evidence)",
    reason = c(
      "Masked Gaussian responses are intentionally refused on engine = 'julia' because bridge_fit() centres each trait at its observed mean instead of estimating alpha jointly with the covariance.",
      "NB1 fixed-effect X point fits remain gated on the default bridge (julia_bridge = FALSE) until twin CI runs Julia; opt in via control = gllvmTMBcontrol(julia_bridge = TRUE).",
      "NB1 fixed-effect-X Wald confidence intervals remain gated in R until NB1-X CI parity evidence is complete.",
      "NB1 fixed-effect-X profile confidence intervals remain gated in R until NB1-X CI parity evidence is complete.",
      "NB1 fixed-effect-X bootstrap confidence intervals remain gated in R until NB1-X CI parity evidence is complete.",
      "Ordinal logit fixed-effect X point fits remain gated on the default bridge (julia_bridge = FALSE) until twin CI runs Julia; opt in via control = gllvmTMBcontrol(julia_bridge = TRUE).",
      "Ordinal probit fixed-effect X point fits remain gated on the default bridge (julia_bridge = FALSE) until twin CI runs Julia; opt in via control = gllvmTMBcontrol(julia_bridge = TRUE).",
      "Lognormal responses are exposed by GLLVModels.jl but are not yet marshalled or parity-tested in the R bridge.",
      "Beta-binomial responses are exposed by GLLVModels.jl but are not yet marshalled or parity-tested in the R bridge.",
      "Zero-inflated Poisson (ZIP) responses are exposed by GLLVModels.jl but are not yet marshalled or parity-tested in the R bridge.",
      "Zero-inflated negative binomial (ZINB) responses are exposed by GLLVModels.jl but are not yet marshalled or parity-tested in the R bridge.",
      "Zero-inflated binomial (ZIB) responses are exposed by GLLVModels.jl but are not yet marshalled or parity-tested in the R bridge.",
      "Truncated Poisson responses are exposed by GLLVModels.jl but are not yet marshalled or parity-tested in the R bridge."
    ),
    stringsAsFactors = FALSE
  )
}

.gllvm_julia_capability_drift <- function(
  r_caps = gllvm_julia_capabilities(),
  julia_caps
) {
  r_caps <- .gllvm_julia_capabilities_df(r_caps, source = "r_caps")
  julia_caps <- .gllvm_julia_capabilities_df(julia_caps, source = "julia_caps")
  rows <- list()
  families <- union(r_caps$family, julia_caps$family)
  for (family in families) {
    r_i <- match(family, r_caps$family)
    j_i <- match(family, julia_caps$family)
    if (is.na(r_i) || is.na(j_i)) {
      rows[[length(rows) + 1L]] <- data.frame(
        family = family,
        capability = "family",
        direction = if (is.na(r_i)) {
          "julia_broader_than_r"
        } else {
          "r_broader_than_julia"
        },
        stringsAsFactors = FALSE
      )
      next
    }
    for (capability in .GLLVM_JULIA_CAPABILITY_LOGICAL_COLUMNS) {
      r_value <- isTRUE(r_caps[[capability]][[r_i]])
      j_value <- isTRUE(julia_caps[[capability]][[j_i]])
      if (identical(r_value, j_value)) {
        next
      }
      rows[[length(rows) + 1L]] <- data.frame(
        family = family,
        capability = capability,
        direction = if (j_value) {
          "julia_broader_than_r"
        } else {
          "r_broader_than_julia"
        },
        stringsAsFactors = FALSE
      )
    }
  }
  if (!length(rows)) {
    return(data.frame(
      family = character(0),
      capability = character(0),
      direction = character(0),
      status = character(0),
      gate_id = character(0),
      issue = character(0),
      validation_row = character(0),
      reason = character(0)
    ))
  }
  drift <- do.call(rbind, rows)
  allowed <- .gllvm_julia_expected_capability_drifts()
  drift_key <- paste(
    drift$family,
    drift$capability,
    drift$direction,
    sep = "\r"
  )
  allowed_key <- paste(
    allowed$family,
    allowed$capability,
    allowed$direction,
    sep = "\r"
  )
  m <- match(drift_key, allowed_key)
  drift$status <- ifelse(is.na(m), "unregistered", "gated")
  drift$gate_id <- ifelse(is.na(m), NA_character_, allowed$gate_id[m])
  drift$issue <- ifelse(is.na(m), NA_character_, allowed$issue[m])
  drift$validation_row <- ifelse(
    is.na(m),
    NA_character_,
    allowed$validation_row[m]
  )
  drift$reason <- ifelse(is.na(m), NA_character_, allowed$reason[m])
  drift
}

.gllvm_julia_capability_note <- function(
  family,
  x_admitted = .gllvm_julia_x_families_admitted()
) {
  mask_clause <- if (family %in% .GLLVM_JULIA_MASK_CI_FAMILIES) {
    paste0(
      "response masks and masked no-X Wald/profile/bootstrap CI payloads ",
      "are routed; "
    )
  } else if (family %in% .GLLVM_JULIA_MASK_FAMILIES) {
    "response masks are routed for no-X point fits; ordinal masked CIs remain gated; "
  } else {
    "response masks remain gated; "
  }
  x_clause <- if (family %in% x_admitted) {
    "fixed-effect X point fits are routed for complete responses; "
  } else {
    "fixed-effect X remains gated; "
  }
  xlv_clause <- if (family %in% .GLLVM_JULIA_XLV_FAMILIES) {
    paste0(
      "predictor-informed latent-score X_lv point fits are routed for ",
      "complete Gaussian, Poisson, NB2, Gamma, Beta, and binomial standard-link rows with no fixed-effect ",
      "X and no CIs; "
    )
  } else {
    ""
  }
  x_ci_clause <- if (family %in% .GLLVM_JULIA_X_CI_FAMILIES) {
    paste0(
      "complete-response fixed-effect-X Wald/profile/bootstrap CI payloads ",
      "are routed; "
    )
  } else {
    ""
  }
  ci_x_followup <- if (family %in% .GLLVM_JULIA_X_CI_FAMILIES) {
    "native parity promotion remains a follow-up"
  } else if (
    family %in% .GLLVM_JULIA_CI_NO_X_FAMILIES && family %in% x_admitted
  ) {
    "X-row CI and native parity promotion are follow-ups"
  } else if (family %in% .GLLVM_JULIA_CI_NO_X_FAMILIES) {
    "X, X-row CI, and native parity promotion are follow-ups"
  } else if (family %in% x_admitted) {
    "no-X CI, X-row CI, and native parity promotion are follow-ups"
  } else {
    "CI, X, and native parity promotion are follow-ups"
  }
  ci_clause <- if (family %in% .GLLVM_JULIA_CI_NO_X_FAMILIES) {
    paste0(
      "direct gllvm_julia_fit() and gllvmTMB(..., engine = \"julia\") ",
      "complete-response no-X Wald/profile/bootstrap CI payloads are routed; ",
      "gllvmTMB() fits retain bridge input for post-fit confint() ",
      "recomputation; "
    )
  } else {
    ""
  }
  predict_clause <- if (family %in% .GLLVM_JULIA_SCORE_POSTFIT_FAMILIES) {
    "in-sample predict()/fitted() are routed from retained score payloads; "
  } else if (family %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES) {
    paste0(
      "in-sample ordinal link, probability, and modal-class predictions ",
      "are routed from retained score/cutpoint payloads; "
    )
  } else {
    paste0(
      "predict()/fitted() remain gated until retained score payloads ",
      "are admitted; "
    )
  }
  residual_clause <- if (family %in% .GLLVM_JULIA_RESIDUAL_FAMILIES) {
    paste0(
      "in-sample response/Pearson residuals are routed from retained ",
      "fitted values; "
    )
  } else {
    "response/Pearson residuals remain gated; "
  }
  simulate_clause <- if (family %in% .GLLVM_JULIA_SIMULATE_FAMILIES) {
    "in-sample conditional simulate() is routed from fitted values; "
  } else {
    "simulate() remains gated; "
  }
  extractor_clause <- if (family %in% .GLLVM_JULIA_ORDINATION_FAMILIES) {
    paste0(
      "unit-tier covariance honors native link_residual scale semantics and ",
      "raw ordination accessors are routed; richer extractor parity remains ",
      "gated; "
    )
  } else {
    "extractor parity remains gated; "
  }
  postfit_clause <- if (family %in% .GLLVM_JULIA_CI_NO_X_FAMILIES) {
    paste0(
      "coef(), summary(), and no-X confint() are routed; ",
      predict_clause,
      residual_clause,
      simulate_clause,
      extractor_clause
    )
  } else {
    paste0(
      "coef() and summary() are routed; ",
      predict_clause,
      "confint() remains gated until CI endpoints are admitted; ",
      residual_clause,
      simulate_clause,
      extractor_clause
    )
  }
  if (family %in% .GLLVM_JULIA_PERTRAIT_GROUPED_DISPERSION_FAMILIES) {
    return(paste0(
      "single reduced-rank point route; default no-X Julia payload uses ",
      "per-trait grouped dispersion; ",
      mask_clause,
      x_clause,
      xlv_clause,
      x_ci_clause,
      postfit_clause,
      ci_x_followup
    ))
  }
  if (identical(family, "gamma")) {
    return(paste0(
      "single reduced-rank point route; default no-X Julia payload uses ",
      "shared Gamma grouped dispersion, so multi-trait no-X and X_lv Gamma ",
      "rows are refused unless options(gllvmTMB.julia_gamma_shared_shape = ",
      "TRUE) (engine = 'tmb' fits per-trait shape); fixed-effect-X rows fit ",
      "per-trait shape; ",
      mask_clause,
      x_clause,
      xlv_clause,
      x_ci_clause,
      postfit_clause,
      ci_x_followup
    ))
  }
  if (family %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES) {
    return(paste0(
      "single reduced-rank point route; default no-X Julia payload uses ",
      "per-trait ordinal cutpoints; ",
      mask_clause,
      x_clause,
      xlv_clause,
      postfit_clause,
      "CI, X, and native parity promotion are follow-ups"
    ))
  }
  paste0(
    "single reduced-rank point route; ",
    mask_clause,
    x_clause,
    xlv_clause,
    x_ci_clause,
    ci_clause,
    postfit_clause,
    "broader structures and native parity promotion remain gated"
  )
}

# #1334: the no-X and X_lv Julia bridge routes fit ONE shared Gamma shape for
# every Gamma trait (GLLVModels.jl `bridge_fit` hard-codes a single dispersion
# group there), while engine = "tmb" fits a per-trait shape. That is a different
# model, not an approximation, so it is refused by default. The fixed-effect-X
# route is unaffected: GLLVModels.jl already fits per-trait Gamma shapes there.
# `options(gllvmTMB.julia_gamma_shared_shape = TRUE)` opts in to the shared-shape
# model knowingly; the fit then still warns.
.gllvm_julia_n_gamma <- function(fam, p) {
  if (length(fam) == 1L) {
    if (identical(fam, "gamma")) as.integer(p) else 0L
  } else {
    sum(fam == "gamma")
  }
}

.gllvm_julia_warn_gamma_shared_shape <- function(fam, p) {
  n_gamma <- .gllvm_julia_n_gamma(fam, p)
  if (n_gamma > 1L) {
    cli::cli_warn(c(
      "engine = 'julia' fits one shared Gamma shape for all {n_gamma} Gamma traits.",
      "i" = "engine = 'tmb' fits a per-trait Gamma shape, so the two engines can differ substantially in logLik (155 units on {.code ape::carnivora}).",
      ">" = "Use {.code engine = \"tmb\"} if traits have different coefficients of variation."
    ), class = "gllvmTMB_julia_gamma_shared_shape")
  }
  invisible(n_gamma > 1L)
}

# A fixed-effect X array must carry at least one column. A zero-column X used
# to reach GLLVModels.jl and fail there with a MethodError; stop in R instead.
# Any X with q >= 1 (including an intercept-only column) takes the bridge's
# fixed-effect-X route, which fits per-trait Gamma shapes.
.gllvm_julia_has_covariates <- function(X) {
  if (is.null(X)) {
    return(FALSE)
  }
  d <- dim(X)
  if (length(d) != 3L) {
    cli::cli_abort(c(
      "[GJL-GATE-X-SHAPE] engine = 'julia': the fixed-effect {.arg X} must be a 3-D trait x unit x covariate array.",
      "i" = "Got {if (is.null(d)) 'a vector' else paste0('a ', length(d), '-D object with dim ', paste(d, collapse = ' x '))}. A plain matrix is ambiguous (unit x covariate or trait x unit), so it is not reshaped.",
      ">" = "Build {.code array(..., dim = c(n_traits, n_units, n_covariates))}."
    ), class = c("gllvmTMB_julia_x_shape", "gllvmTMB_julia_gate"))
  }
  q <- d[3L]
  if (!q) {
    cli::cli_abort(c(
      "[GJL-GATE-X-EMPTY] engine = 'julia': the fixed-effect {.arg X} array has no covariate columns.",
      "i" = "Pass {.code X = NULL} for an intercept-only fit, or give {.arg X} at least one column."
    ), class = c("gllvmTMB_julia_x_empty", "gllvmTMB_julia_gate"))
  }
  TRUE
}

# Never hand back a bridge fit that did not converge and has no finite
# log-likelihood: it carries unestimated coefficients and no error (#1562).
.gllvm_julia_check_fit_finite <- function(res) {
  ll <- suppressWarnings(as.numeric(res$loglik)[1L])
  conv <- res$converged
  if (length(ll) == 1L && !is.na(ll) && !is.finite(ll) && !isTRUE(conv)) {
    cli::cli_abort(c(
      "engine = 'julia' returned a non-converged fit with a non-finite log-likelihood ({.val {ll}}).",
      "i" = "The coefficients of such a fit are not estimated, so it is not returned.",
      ">" = "Use {.code engine = \"tmb\"}, or check the model / starting values."
    ), class = c("gllvmTMB_julia_nonfinite_fit", "gllvmTMB_julia_gate"))
  }
  invisible(FALSE)
}

.gllvm_julia_check_gamma_shape <- function(fam, p, has_x = FALSE) {
  n_gamma <- .gllvm_julia_n_gamma(fam, p)
  if (n_gamma <= 1L || isTRUE(has_x)) {
    return(invisible(FALSE))
  }
  if (!isTRUE(getOption("gllvmTMB.julia_gamma_shared_shape", FALSE))) {
    cli::cli_abort(c(
      "[GJL-GATE-GAMMA-SHAPE] engine = 'julia' cannot fit a per-trait Gamma shape for these {n_gamma} Gamma traits.",
      "i" = "Without fixed-effect covariates, the Julia bridge fits one shape shared by every Gamma trait. {.code engine = \"tmb\"} fits one shape per trait, which is a different model; on {.code ape::carnivora} the two differ by 155 log-likelihood units.",
      ">" = "Use {.code engine = \"tmb\"} for per-trait Gamma shapes.",
      ">" = "To fit the shared-shape model on purpose, set {.code options(gllvmTMB.julia_gamma_shared_shape = TRUE)}."
    ), class = c("gllvmTMB_julia_gamma_shape_refused", "gllvmTMB_julia_gate"))
  }
  .gllvm_julia_warn_gamma_shared_shape(fam, p)
}

# #488: bridge_fit() centres each trait at the mean of its observed cells and
# then fits the masked Gaussian likelihood, so alpha is not estimated jointly
# with the covariance. gllvmTMB(engine = "julia") already refuses this case
# before it gets here; direct gllvm_julia_fit() calls are refused by this check.
.gllvm_julia_check_gaussian_mask <- function(fam, mask) {
  if (is.null(mask) || length(fam) != 1L || fam != "gaussian") {
    return(invisible(FALSE))
  }
  n_masked <- sum(!mask, na.rm = TRUE)
  if (n_masked > 0L) {
    cli::cli_abort(c(
      "[GJL-GATE-GAUSSIAN-MASK] engine = 'julia' does not fit Gaussian responses with masked cells ({n_masked} {.code FALSE} cell{?s} in {.arg mask}).",
      "i" = "The Julia bridge fixes each trait intercept (alpha) at the mean of its observed cells instead of estimating alpha jointly with the covariance, so the result is not the maximum-likelihood fit.",
      ">" = "Put the data in long format with {.code NA} for the masked responses and use {.code gllvmTMB(value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE), data = df_long, trait = \"trait\", unit = \"unit\", family = gaussian(), engine = \"tmb\")}, with {.arg d} set to your {.arg num.lv}."
    ), class = c("gllvmTMB_julia_gaussian_mask", "gllvmTMB_julia_gate"))
  }
  invisible(FALSE)
}

# #1562: with no latent block (d = 0) GLLVModels.jl returns loglik = -Inf and
# converged = FALSE for every non-Gaussian family except NB2. Gaussian already
# refuses loudly inside Julia, so only the silent cases are gated here.
.gllvm_julia_check_latent_rank <- function(K, fam_str) {
  if (K >= 1L) {
    return(invisible(FALSE))
  }
  bad <- setdiff(unique(fam_str), c("gaussian", "negbinomial"))
  if (length(bad)) {
    cli::cli_abort(c(
      "[GJL-GATE-NO-LATENT] engine = 'julia' cannot fit a model with no {.code latent()} term for family {.val {bad}}.",
      "i" = "GLLVModels.jl returns a log-likelihood of -Inf for these families when the latent rank is 0, and the fit is not estimated.",
      ">" = "Add a {.code latent()} term, or use {.code engine = \"tmb\"}."
    ), class = c("gllvmTMB_julia_no_latent", "gllvmTMB_julia_gate"))
  }
  invisible(FALSE)
}

# Link name the GLLVModels.jl bridge actually uses for a bridge key, in R's
# spelling ("log", "logit", ...), derived from `.gllvm_julia_default_link()`.
.gllvm_julia_engine_link <- function(key) {
  jl <- .gllvm_julia_default_link(key)
  if (is.na(jl)) {
    return(NA_character_)
  }
  switch(
    jl,
    IdentityLink = "identity",
    LogLink = "log",
    LogitLink = "logit",
    ProbitLink = "probit",
    CLogLogLink = "cloglog",
    NA_character_
  )
}

# Map one R family (a `family` object or a string) to the GLLVModels.jl bridge key.
# A family object's link is checked against the link the bridge really fits
# for that key (#1475): the map below collapses e.g. Gamma() (inverse link)
# and Gamma(link = "log") to the same "gamma" key, which would otherwise fit a
# log-link model silently. Strings carry no link and map as before.
.gllvm_julia_family_scalar <- function(family) {
  if (inherits(family, "family")) {
    if (identical(family$family, "binomial")) {
      link <- tolower(family$link %||% "logit")
      return(switch(
        link,
        logit = "binomial",
        probit = "binomial_probit",
        cloglog = "binomial_cloglog",
        stop(
          .gllvm_julia_gate_message(
            "GJL-GATE-FAMILY",
            "engine = 'julia': unsupported binomial link '",
            link,
            "'. Supported binomial links are logit, probit, and cloglog."
          ),
          call. = FALSE
        )
      ))
    }
    key <- .gllvm_julia_family_scalar(family$family)
    .gllvm_julia_check_link(family, key)
    return(key)
  }
  fam <- tolower(as.character(family))
  if (length(fam) != 1L || is.na(fam)) {
    stop(
      "engine = 'julia': family must resolve to one supported family name.",
      call. = FALSE
    )
  }
  switch(
    fam,
    gaussian = "gaussian",
    normal = "gaussian",
    poisson = "poisson",
    binomial = "binomial",
    binomial_logit = "binomial",
    bernoulli_logit = "binomial",
    binomial_probit = "binomial_probit",
    bernoulli_probit = "binomial_probit",
    binomial_cloglog = "binomial_cloglog",
    bernoulli_cloglog = "binomial_cloglog",
    bernoulli = "binomial",
    negbinomial = "negbinomial",
    nbinom2 = "negbinomial",
    nb2 = "negbinomial",
    nbinom1 = "nb1",
    nb1 = "nb1",
    beta = "beta",
    gamma = "gamma",
    ## #1332: the exported constructor is ordinal_logit(); the bridge key for
    ## the cumulative-logit ordinal fitter is "ordinal".
    ordinal = "ordinal",
    ordinal_logit = "ordinal",
    ordinal_probit = "ordinal_probit",
    {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-FAMILY",
          "engine = 'julia': unsupported family '",
          fam,
          "'. Supported: gaussian(), poisson(), binomial() with logit, ",
          "probit, or cloglog link, nbinom2(), nbinom1(), Beta(), Gamma(), ",
          "ordinal_logit(), and ordinal_probit() ",
          "(or a narrow list for mixed gaussian/poisson/binomial responses). ",
          "Use engine = 'tmb' for other families."
        ),
        call. = FALSE
      )
    }
  )
}

# Map an R family (a `family` object, a string, a character vector, or a list of
# one family per trait) to the GLLVModels.jl bridge family string(s).
.gllvm_julia_check_link <- function(family, key) {
  link <- tolower(as.character(family$link %||% NA_character_))
  want <- .gllvm_julia_engine_link(key)
  if (length(link) != 1L || is.na(link) || is.na(want) || identical(link, want)) {
    return(invisible(TRUE))
  }
  cli::cli_abort(c(
    "[GJL-GATE-LINK] engine = 'julia': {.code {family$family}(link = \"{link}\")} is not supported.",
    "i" = "The Julia bridge fits the {.val {family$family}} family with the {.val {want}} link only.",
    ">" = "Use {.code link = \"{want}\"}, or {.code engine = \"tmb\"} for the {.val {link}} link."
  ), class = c("gllvmTMB_julia_link_unsupported", "gllvmTMB_julia_gate"))
}

.gllvm_julia_family <- function(family) {
  if (is.list(family) && !inherits(family, "family")) {
    fam <- vapply(family, .gllvm_julia_family_scalar, character(1))
    bad <- setdiff(fam, .GLLVM_JULIA_MIXED_COMPONENT_FAMILIES)
    if (length(bad)) {
      stop(
        "engine = 'julia': mixed-family vectors currently support ",
        paste(.GLLVM_JULIA_MIXED_COMPONENT_FAMILIES, collapse = ", "),
        "; unsupported component(s): ",
        paste(unique(bad), collapse = ", "),
        ".",
        call. = FALSE
      )
    }
    return(unname(fam))
  }
  if (is.character(family) && length(family) > 1L) {
    fam <- vapply(family, .gllvm_julia_family_scalar, character(1))
    bad <- setdiff(fam, .GLLVM_JULIA_MIXED_COMPONENT_FAMILIES)
    if (length(bad)) {
      stop(
        "engine = 'julia': mixed-family vectors currently support ",
        paste(.GLLVM_JULIA_MIXED_COMPONENT_FAMILIES, collapse = ", "),
        "; unsupported component(s): ",
        paste(unique(bad), collapse = ", "),
        ".",
        call. = FALSE
      )
    }
    return(unname(fam))
  }
  .gllvm_julia_family_scalar(family)
}

.gllvm_julia_as_vector <- function(
  x,
  mode = c("numeric", "integer", "character")
) {
  mode <- match.arg(mode)
  out <- unlist(x, use.names = FALSE)
  switch(
    mode,
    numeric = as.numeric(out),
    integer = as.integer(out),
    character = as.character(out)
  )
}

.gllvm_julia_n_traits <- function(res) {
  if (!is.null(res$n_traits)) {
    return(as.integer(res$n_traits)[1L])
  }
  if (!is.null(res$trait_names)) {
    return(length(.gllvm_julia_as_vector(res$trait_names, "character")))
  }
  if (!is.null(res$loadings)) {
    return(nrow(as.matrix(res$loadings)))
  }
  if (!is.null(res$Sigma)) {
    return(nrow(as.matrix(res$Sigma)))
  }
  if (!is.null(res$dispersion)) {
    return(length(.gllvm_julia_as_vector(res$dispersion, "numeric")))
  }
  0L
}

.gllvm_julia_trait_names <- function(res, p = .gllvm_julia_n_traits(res)) {
  if (!is.null(res$trait_names)) {
    out <- .gllvm_julia_as_vector(res$trait_names, "character")
    if (length(out) == p) return(out)
  }
  if (!is.null(names(res$dispersion)) && length(names(res$dispersion)) == p) {
    return(names(res$dispersion))
  }
  paste0("trait", seq_len(p))
}

.gllvm_julia_public_dispersion <- function(family, values) {
  if (family == "negbinomial") {
    return(1 / sqrt(values))
  }
  if (family == "nb1") {
    return(values)
  }
  if (family %in% c("beta", "gamma")) {
    return(1 / sqrt(values))
  }
  values
}

.gllvm_julia_public_dispersion_parameter <- function(family) {
  switch(
    family,
    negbinomial = "sigma",
    nb1 = "phi",
    beta = "sigma",
    gamma = "sigma",
    "dispersion"
  )
}

.gllvm_julia_normalise_result <- function(res) {
  p <- .gllvm_julia_n_traits(res)
  if (p > 0L) {
    traits <- .gllvm_julia_trait_names(res, p)
    res$trait_names <- traits
    if (!is.null(res$alpha) && length(res$alpha) == p) {
      res$alpha <- .gllvm_julia_as_vector(res$alpha, "numeric")
      names(res$alpha) <- traits
    }
    if (!is.null(res$communality) && length(res$communality) == p) {
      res$communality <- .gllvm_julia_as_vector(res$communality, "numeric")
      names(res$communality) <- traits
    }
    if (!is.null(res$beta_cov) && length(res$beta_cov) == p) {
      res$beta_cov <- .gllvm_julia_as_vector(res$beta_cov, "numeric")
      names(res$beta_cov) <- traits
    }
    if (!is.null(res$loadings) && nrow(as.matrix(res$loadings)) == p) {
      res$loadings <- as.matrix(res$loadings)
      rownames(res$loadings) <- traits
    }
    if (!is.null(res$Sigma) && nrow(as.matrix(res$Sigma)) == p) {
      res$Sigma <- as.matrix(res$Sigma)
      dimnames(res$Sigma) <- list(traits, traits)
    }
    if (!is.null(res$correlation) && nrow(as.matrix(res$correlation)) == p) {
      res$correlation <- as.matrix(res$correlation)
      dimnames(res$correlation) <- list(traits, traits)
    }
  } else {
    traits <- character()
  }

  if (!is.null(res$unit_names)) {
    res$unit_names <- .gllvm_julia_as_vector(res$unit_names, "character")
  }

  fam <- if (!is.null(res$family)) {
    .gllvm_julia_as_vector(res$family, "character")[1L]
  } else {
    NA_character_
  }
  if (
    !is.na(fam) &&
      fam %in% .GLLVM_JULIA_GROUPED_DISPERSION_FAMILIES &&
      (!is.null(res$dispersion_group) || !is.null(res$dispersion))
  ) {
    dispersion <- if (!is.null(res$dispersion)) {
      .gllvm_julia_as_vector(res$dispersion, "numeric")
    } else {
      numeric()
    }
    if (length(dispersion) == 1L && p > 1L) {
      dispersion <- rep(dispersion, p)
    }
    if (p > 0L && length(dispersion) == p) {
      names(dispersion) <- traits
    }

    if (!is.null(res$dispersion_group)) {
      group <- .gllvm_julia_as_vector(res$dispersion_group, "numeric")
    } else {
      group <- dispersion
    }
    if (!is.null(res$dispersion_group_id)) {
      group_id <- .gllvm_julia_as_vector(res$dispersion_group_id, "integer")
    } else {
      group_id <- seq_along(dispersion)
    }
    if (p > 0L && length(group_id) != p) {
      stop(
        "engine = 'julia': grouped-dispersion payload has ",
        length(group_id),
        " group ids for ",
        p,
        " traits.",
        call. = FALSE
      )
    }
    if (length(group) && any(!is.finite(group) | group <= 0)) {
      stop(
        "engine = 'julia': grouped-dispersion payload must be finite and positive.",
        call. = FALSE
      )
    }
    if (
      length(group_id) && (min(group_id) < 1L || max(group_id) > length(group))
    ) {
      stop(
        "engine = 'julia': grouped-dispersion ids are out of range.",
        call. = FALSE
      )
    }

    group_names <- names(res$dispersion_group)
    if (
      is.null(group_names) ||
        length(group_names) != length(group) ||
        any(!nzchar(group_names))
    ) {
      group_names <- if (
        length(group) == p && identical(group_id, seq_len(p))
      ) {
        traits
      } else {
        paste0("group", seq_along(group))
      }
    }
    names(group) <- group_names
    names(group_id) <- traits

    if (length(group_id) && length(group)) {
      dispersion <- group[group_id]
      names(dispersion) <- traits
    }
    public_group <- .gllvm_julia_public_dispersion(fam, group)
    names(public_group) <- group_names
    public <- .gllvm_julia_public_dispersion(fam, dispersion)
    names(public) <- names(dispersion)

    res$dispersion <- dispersion
    res$dispersion_group <- group
    res$dispersion_group_id <- group_id
    res$dispersion_engine <- dispersion
    res$dispersion_group_engine <- group
    res$dispersion_public <- public
    res$dispersion_group_public <- public_group
    res$dispersion_public_parameter <- .gllvm_julia_public_dispersion_parameter(
      fam
    )
    if (fam == "negbinomial") {
      res$dispersion_gllvm_phi <- 1 / dispersion
      res$dispersion_group_gllvm_phi <- 1 / group
    }
  } else if (!is.null(res$dispersion) && p > 0L) {
    dispersion <- .gllvm_julia_as_vector(res$dispersion, "numeric")
    if (length(dispersion) == 1L && p > 1L) {
      dispersion <- rep(dispersion, p)
    }
    if (length(dispersion) == p) {
      names(dispersion) <- traits
      res$dispersion <- dispersion
    }
  }
  if (
    !is.na(fam) &&
      fam %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES &&
      !is.null(res$cutpoints)
  ) {
    cutpoints <- as.matrix(res$cutpoints)
    storage.mode(cutpoints) <- "numeric"
    if (p > 0L && nrow(cutpoints) != p && ncol(cutpoints) == p) {
      cutpoints <- t(cutpoints)
    }
    if (p > 0L && nrow(cutpoints) != p) {
      stop(
        "engine = 'julia': ordinal cutpoint payload has ",
        nrow(cutpoints),
        " trait row(s) for ",
        p,
        " traits.",
        call. = FALSE
      )
    }
    if (!is.null(res$n_categories)) {
      n_categories <- .gllvm_julia_as_vector(res$n_categories, "integer")
    } else {
      n_categories <- rowSums(!is.na(cutpoints)) + 1L
    }
    if (p > 0L && length(n_categories) != p) {
      stop(
        "engine = 'julia': ordinal category-count payload has ",
        length(n_categories),
        " value(s) for ",
        p,
        " traits.",
        call. = FALSE
      )
    }
    if (any(is.na(n_categories) | n_categories < 2L)) {
      stop(
        "engine = 'julia': ordinal category counts must be integers >= 2.",
        call. = FALSE
      )
    }
    if (ncol(cutpoints) < max(n_categories - 1L)) {
      stop(
        "engine = 'julia': ordinal cutpoint matrix has too few threshold columns.",
        call. = FALSE
      )
    }
    for (i in seq_along(n_categories)) {
      active <- seq_len(n_categories[[i]] - 1L)
      vals <- cutpoints[i, active]
      if (any(!is.finite(vals))) {
        stop(
          "engine = 'julia': active ordinal cutpoints must be finite.",
          call. = FALSE
        )
      }
      if (length(vals) > 1L && any(diff(vals) <= 0)) {
        stop(
          "engine = 'julia': ordinal cutpoints must be strictly increasing by trait.",
          call. = FALSE
        )
      }
      inactive <- setdiff(seq_len(ncol(cutpoints)), active)
      if (length(inactive)) cutpoints[i, inactive] <- NaN
    }
    if (p > 0L) {
      rownames(cutpoints) <- traits
      names(n_categories) <- traits
    }
    colnames(cutpoints) <- paste0("cutpoint", seq_len(ncol(cutpoints)))
    res$cutpoints <- cutpoints
    res$n_categories <- n_categories
    res$cutpoint_mode <- if (!is.null(res$cutpoint_mode)) {
      .gllvm_julia_as_vector(res$cutpoint_mode, "character")[1L]
    } else {
      "per_trait"
    }
    if (!is.null(res$cutpoint_link)) {
      res$cutpoint_link <- .gllvm_julia_as_vector(
        res$cutpoint_link,
        "character"
      )[1L]
    }
  }
  res <- .gllvm_julia_normalise_ci(res)
  res
}

.gllvm_julia_normalise_ci <- function(res) {
  if (is.null(res$ci_method)) {
    return(res)
  }

  res$ci_method <- .gllvm_julia_as_vector(res$ci_method, "character")[1L]
  res$ci_level <- as.numeric(.gllvm_julia_as_vector(
    res$ci_level %||% NA_real_,
    "numeric"
  )[1L])
  res$ci_param_names <- .gllvm_julia_as_vector(
    res$ci_param_names %||% character(),
    "character"
  )
  res$ci_estimate <- .gllvm_julia_as_vector(
    res$ci_estimate %||% numeric(),
    "numeric"
  )
  res$ci_lower <- .gllvm_julia_as_vector(res$ci_lower %||% numeric(), "numeric")
  res$ci_upper <- .gllvm_julia_as_vector(res$ci_upper %||% numeric(), "numeric")
  res$ci_note <- .gllvm_julia_as_vector(res$ci_note %||% "", "character")[1L]
  if (is.na(res$ci_note)) res$ci_note <- ""

  n <- length(res$ci_param_names)
  if (
    !identical(length(res$ci_estimate), n) ||
      !identical(length(res$ci_lower), n) ||
      !identical(length(res$ci_upper), n)
  ) {
    stop(
      "engine = 'julia': CI payload vectors must have matching lengths.",
      call. = FALSE
    )
  }
  if (n > 0L) {
    names(res$ci_estimate) <- res$ci_param_names
    names(res$ci_lower) <- res$ci_param_names
    names(res$ci_upper) <- res$ci_param_names
  }
  finite_endpoints <- all(is.finite(res$ci_lower)) && all(is.finite(res$ci_upper))
  if (n > 0L && !finite_endpoints && !nzchar(res$ci_note)) {
    res$ci_note <- "CI endpoints contain non-finite values"
  }
  res$ci_status <- if (n > 0L && finite_endpoints) {
    "available"
  } else if (n > 0L || nzchar(res$ci_note)) {
    "unavailable"
  } else {
    "empty"
  }
  res
}

.gllvm_julia_mask_placeholder <- function(family) {
  switch(
    family,
    poisson = 0,
    binomial = 0,
    binomial_probit = 0,
    binomial_cloglog = 0,
    negbinomial = 0,
    nb1 = 0,
    beta = 0.5,
    gamma = 1,
    ordinal = 1,
    ordinal_probit = 1,
    stop(
      "engine = 'julia': response masks are not routed for family '",
      family,
      "'.",
      call. = FALSE
    )
  )
}

.gllvm_julia_fill_masked_response <- function(Y, family, mask) {
  if (!any(!mask)) {
    return(Y)
  }
  if (length(family) != 1L) {
    stop(
      "engine = 'julia' does not yet route response masks for mixed-family ",
      "vectors. Use engine = 'tmb'.",
      call. = FALSE
    )
  }
  if (!(family %in% .GLLVM_JULIA_MASK_FAMILIES)) {
    stop(
      "engine = 'julia' response masks are currently routed for ",
      paste(.GLLVM_JULIA_MASK_FAMILIES, collapse = ", "),
      "; family '",
      family,
      "' remains gated. Use engine = 'tmb'.",
      call. = FALSE
    )
  }
  out <- Y
  out[!mask] <- .gllvm_julia_mask_placeholder(family)
  out
}

.gllvm_julia_coef_payload <- function(object) {
  out <- list()
  if (!is.null(object$alpha)) {
    out$alpha <- object$alpha
  }
  if (!is.null(object$mean_coef)) {
    out$mean_coef <- object$mean_coef
  }
  if (!is.null(object$mean_coef_status)) {
    out$mean_coef_status <- object$mean_coef_status
  }
  if (!is.null(object$beta_cov)) {
    out$beta_cov <- object$beta_cov
  }
  if (!is.null(object$gamma)) {
    out$gamma <- object$gamma
  }
  if (!is.null(object$gamma_status)) {
    out$gamma_status <- object$gamma_status
  }
  if (!is.null(object$loadings)) {
    out$loadings <- as.matrix(object$loadings)
  }
  if (!is.null(object$dispersion) && any(is.finite(object$dispersion))) {
    out$dispersion <- object$dispersion
  }
  if (!is.null(object$dispersion_public)) {
    out$dispersion_public <- object$dispersion_public
  }
  if (!is.null(object$dispersion_group)) {
    out$dispersion_group <- object$dispersion_group
  }
  if (!is.null(object$cutpoints)) {
    out$cutpoints <- as.matrix(object$cutpoints)
  }
  out
}

.gllvm_julia_ci_payload <- function(object) {
  if (is.null(object$ci_method)) {
    return(NULL)
  }
  data.frame(
    term = object$ci_param_names %||% character(),
    estimate = object$ci_estimate %||% numeric(),
    conf.low = object$ci_lower %||% numeric(),
    conf.high = object$ci_upper %||% numeric(),
    method = object$ci_method %||% NA_character_,
    level = object$ci_level %||% NA_real_,
    status = object$ci_status %||% NA_character_,
    note = object$ci_note %||% "",
    stringsAsFactors = FALSE
  )
}

.gllvm_julia_refit_ci <- function(object, method, level, ci_nboot, ci_seed) {
  bridge_input <- object$bridge_input
  if (is.null(bridge_input)) {
    stop(
      "This Julia bridge fit does not retain the bridge input needed to ",
      "compute confidence intervals post-fit. Refit with the current ",
      "`gllvmTMB(..., engine = \"julia\")` or call `gllvm_julia_fit(..., ",
      "ci_method = \"",
      method,
      "\")` directly.",
      call. = FALSE
    )
  }
  setup_args <- bridge_input$setup_args %||% list()
  bridge_input$setup_args <- NULL
  args <- bridge_input
  args$ci_method <- method
  args$ci_level <- level
  args$ci_nboot <- ci_nboot
  args$ci_seed <- ci_seed
  for (nm in names(setup_args)) {
    args[[nm]] <- setup_args[[nm]]
  }
  do.call(gllvm_julia_fit, args)
}

.gllvm_julia_training_y <- function(object) {
  y <- object$bridge_input$y %||% NULL
  if (!is.null(y)) {
    y <- as.matrix(y)
    storage.mode(y) <- "numeric"
    return(y)
  }
  p <- .gllvm_julia_n_traits(object)
  n <- if (!is.null(object$n_units)) {
    as.integer(object$n_units)[1L]
  } else if (!is.null(object$scores)) {
    nrow(as.matrix(object$scores))
  } else {
    0L
  }
  matrix(
    NA_real_,
    nrow = p,
    ncol = n,
    dimnames = list(
      .gllvm_julia_trait_names(object, p),
      object$unit_names %||% paste0("unit", seq_len(n))
    )
  )
}

.gllvm_julia_alpha <- function(object, p) {
  alpha <- object$alpha %||% rep(0, p)
  alpha <- as.numeric(alpha)
  if (length(alpha) == 1L && p > 1L) {
    alpha <- rep(alpha, p)
  }
  if (length(alpha) != p) {
    stop(
      "engine = 'julia': alpha payload length does not match the trait count.",
      call. = FALSE
    )
  }
  fam <- object$families %||% object$family %||% character()
  if (length(fam) > 0L && all(fam %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES)) {
    alpha[!is.finite(alpha)] <- 0
  }
  if (any(!is.finite(alpha))) {
    stop(
      "engine = 'julia': alpha payload must be finite for prediction.",
      call. = FALSE
    )
  }
  alpha
}

.gllvm_julia_latent_eta <- function(object, p, n) {
  loadings <- object$loadings %||% matrix(numeric(), nrow = p, ncol = 0L)
  scores <- object$scores %||% matrix(numeric(), nrow = n, ncol = 0L)
  loadings <- as.matrix(loadings)
  scores <- as.matrix(scores)
  storage.mode(loadings) <- "numeric"
  storage.mode(scores) <- "numeric"
  if (nrow(loadings) != p) {
    stop(
      "engine = 'julia': loading payload row count does not match traits.",
      call. = FALSE
    )
  }
  if (ncol(loadings) == 0L) {
    return(matrix(0, nrow = p, ncol = n))
  }
  if (
    nrow(scores) != n && ncol(scores) == n && nrow(scores) == ncol(loadings)
  ) {
    scores <- t(scores)
  }
  if (nrow(scores) != n) {
    stop(
      "engine = 'julia': score payload row count does not match units.",
      call. = FALSE
    )
  }
  if (ncol(loadings) != ncol(scores)) {
    stop(
      "engine = 'julia': loading and score payload dimensions do not match.",
      call. = FALSE
    )
  }
  loadings %*% t(scores)
}

.gllvm_julia_unit_names <- function(object, n) {
  unit_names <- object$unit_names %||% character()
  unit_names <- .gllvm_julia_as_vector(unit_names, "character")
  if (length(unit_names) == n) {
    return(unit_names)
  }
  paste0("unit", seq_len(n))
}

.gllvm_julia_unit_count <- function(object) {
  if (!is.null(object$n_units)) {
    return(as.integer(object$n_units)[1L])
  }
  if (!is.null(object$unit_names)) {
    return(length(.gllvm_julia_as_vector(object$unit_names, "character")))
  }
  if (!is.null(object$scores)) {
    return(nrow(as.matrix(object$scores)))
  }
  0L
}

.gllvm_julia_extractor_family_check <- function(object, p, what) {
  families <- .gllvm_julia_family_vector(object, p)
  invisible(families)
}

.gllvm_julia_extract_sigma <- function(
  fit,
  level,
  part,
  link_residual,
  .skip_warn = FALSE
) {
  source_levels <- as.character(fit$source_names %||% character(0))
  if (length(level) == 1L && level %in% source_levels) {
    part <- match.arg(part, c("total", "shared", "unique"))
    if (part != "total") {
      cli::cli_abort(c(
        "The Julia dense-kernel source extractor exposes source {.val {level}} as its full B covariance only.",
        "i" = "Use {.code extract_Sigma(fit, level = \"{level}\")} for B = Lambda Lambda' + Psi."
      ))
    }
    traits <- .gllvm_julia_trait_names(fit, .gllvm_julia_n_traits(fit))
    B <- as.matrix(fit$source_covariance %||% fit$Sigma)
    if (!identical(dim(B), c(length(traits), length(traits)))) {
      cli::cli_abort(c(
        "engine = 'julia': dense-kernel source covariance dimensions do not match traits.",
        ">" = "Retry with {.code engine = \"tmb\"} and report this bridge consistency error."
      ))
    }
    dimnames(B) <- list(traits, traits)
    R <- .safe_cov2cor(B, traits)
    note <- paste0(
      "engine = 'julia': source ", level,
      " returns B = Lambda Lambda' + Psi; no independent residual variance ",
      "is included in this source covariance."
    )
    return(list(
      Sigma = B,
      R = R,
      level = level,
      part = "total",
      note = note
    ))
  }
  if (length(level) > 1L) {
    level <- match.arg(
      level,
      c(
        "unit",
        "unit_slope",
        "unit_obs",
        "phy",
        "phy_slope",
        "spatial",
        "spde_slope",
        "cluster",
        "cluster2",
        "B",
        "B_slope",
        "W",
        "spde"
      )
    )
  }
  level <- .normalise_level(level, arg_name = "level", .skip_warn = .skip_warn)
  part <- match.arg(part, c("total", "shared", "unique"))
  link_residual <- match.arg(link_residual, c("auto", "none"))

  if (level == "W") {
    return(NULL)
  }
  if (level != "B") {
    cli::cli_abort(c(
      "engine = 'julia': {.fn extract_Sigma} currently routes only the ordinary {.val unit} tier.",
      "i" = "Structured tiers, augmented slopes, and cluster tiers remain on the TMB engine path."
    ))
  }

  p <- .gllvm_julia_n_traits(fit)
  families <- .gllvm_julia_family_vector(fit, p)
  traits <- .gllvm_julia_trait_names(fit, p)

  loadings <- fit$loadings %||% matrix(numeric(), nrow = p, ncol = 0L)
  loadings <- as.matrix(loadings)
  storage.mode(loadings) <- "numeric"
  if (nrow(loadings) != p) {
    cli::cli_abort(
      "engine = 'julia': loading payload row count does not match traits."
    )
  }
  shared <- loadings %*% t(loadings)
  shared <- (shared + t(shared)) / 2
  dimnames(shared) <- list(traits, traits)

  retained_sigma <- fit$Sigma %||% NULL
  has_retained_sigma <- !is.null(retained_sigma)
  if (is.null(retained_sigma)) {
    retained_sigma <- shared
  } else {
    retained_sigma <- as.matrix(retained_sigma)
    storage.mode(retained_sigma) <- "numeric"
    if (!identical(dim(retained_sigma), c(p, p))) {
      cli::cli_abort(
        "engine = 'julia': Sigma payload dimensions do not match traits."
      )
    }
    retained_sigma <- (retained_sigma + t(retained_sigma)) / 2
    dimnames(retained_sigma) <- list(traits, traits)
  }

  retained_R <- fit$correlation %||% NULL
  if (is.null(retained_R)) {
    retained_R <- .safe_cov2cor(retained_sigma, traits)
  } else {
    retained_R <- as.matrix(retained_R)
    storage.mode(retained_R) <- "numeric"
    if (!identical(dim(retained_R), c(p, p))) {
      cli::cli_abort(
        "engine = 'julia': correlation payload dimensions do not match traits."
      )
    }
    dimnames(retained_R) <- list(traits, traits)
    ## The engine can return 0, 1 or NaN for a trait with a degenerate variance;
    ## report NA for that trait's row and column, as .safe_cov2cor() does.
    if (has_retained_sigma) {
      retained_var <- diag(retained_sigma)
      degenerate <- !is.finite(retained_var) | retained_var <= 0
      retained_R[degenerate, ] <- NA_real_
      retained_R[, degenerate] <- NA_real_
    }
  }
  auto_sigma <- retained_sigma
  auto_R <- retained_R
  gaussian_noop <- families %in% c("gaussian", "lognormal")
  if (any(gaussian_noop)) {
    diag(auto_sigma)[gaussian_noop] <- diag(shared)[gaussian_noop]
    auto_R <- .safe_cov2cor(auto_sigma, traits)
  }

  note <- c(
    "engine = 'julia': extract_Sigma() reports the ordinary unit tier only; the diagonal, unit_obs, and structured tiers are not present in this bridge row."
  )
  if (link_residual == "auto") {
    note <- c(
      note,
      if (has_retained_sigma) {
        "engine = 'julia': link_residual = 'auto' uses the retained GLLVModels.jl Sigma/correlation payload on the engine-provided latent or link-residual scale."
      } else {
        "engine = 'julia': link_residual = 'auto' has no retained Sigma payload for this row, so the shared Lambda Lambda^T block is returned."
      }
    )
    if (any(gaussian_noop)) {
      note <- c(
        note,
        "engine = 'julia': Gaussian/lognormal rows follow gllvmTMB's native link-residual no-op, so retained response-scale residual diagonals are not added for those traits."
      )
    }
  } else {
    note <- c(
      note,
      "engine = 'julia': link_residual = 'none' returns Lambda Lambda^T from the retained loadings; any retained link-residual or response-scale diagonal in the raw Julia Sigma payload is not added."
    )
  }
  for (msg in note) {
    cli::cli_inform(msg)
  }

  if (part == "unique") {
    s <- setNames(rep(0, p), traits)
    return(list(s = s, level = "unit", part = "unique", note = note))
  }
  if (part == "shared") {
    return(list(Sigma = shared, level = "unit", part = "shared", note = note))
  }
  if (link_residual == "none") {
    R <- .safe_cov2cor(shared, traits)
    return(list(
      Sigma = shared,
      R = R,
      level = "unit",
      part = "total",
      note = note
    ))
  }
  list(
    Sigma = auto_sigma,
    R = auto_R,
    level = "unit",
    part = "total",
    note = note
  )
}

.gllvm_julia_extract_ordination <- function(
  fit,
  level,
  component = c("total", "innovation", "mean")
) {
  component <- match.arg(component)
  if (length(level) > 1L) {
    level <- match.arg(level, c("unit", "unit_obs", "B", "W"))
  }
  level <- .normalise_level(level, arg_name = "level", .skip_warn = TRUE)
  if (level == "W") {
    return(NULL)
  }
  if (level != "B") {
    cli::cli_abort(c(
      "engine = 'julia': {.fn extract_ordination} currently routes only the ordinary {.val unit} tier.",
      "i" = "Within-unit, structured-tier, and augmented-slope ordinations remain on the TMB engine path."
    ))
  }

  p <- .gllvm_julia_n_traits(fit)
  .gllvm_julia_extractor_family_check(fit, p, "ordination")
  n <- .gllvm_julia_unit_count(fit)
  traits <- .gllvm_julia_trait_names(fit, p)
  units <- .gllvm_julia_unit_names(fit, n)

  loadings <- fit$loadings %||% matrix(numeric(), nrow = p, ncol = 0L)
  loadings <- as.matrix(loadings)
  storage.mode(loadings) <- "numeric"
  if (nrow(loadings) != p) {
    cli::cli_abort(
      "engine = 'julia': loading payload row count does not match traits."
    )
  }
  if (ncol(loadings) == 0L) {
    return(NULL)
  }
  rownames(loadings) <- traits
  colnames(loadings) <- paste0("LV", seq_len(ncol(loadings)))

  score_field <- switch(
    component,
    total = "scores",
    innovation = "scores_innovation",
    mean = "scores_mean"
  )
  scores <- fit[[score_field]] %||% NULL
  if (is.null(scores)) {
    msg <- if (identical(component, "total")) {
      "raw ordination extraction needs a retained score payload."
    } else {
      paste0(
        "component = \"",
        component,
        "\" needs a retained predictor-informed latent-score payload."
      )
    }
    cli::cli_abort("engine = 'julia': {msg}")
  }
  scores <- as.matrix(scores)
  storage.mode(scores) <- "numeric"
  if (
    nrow(scores) != n && ncol(scores) == n && nrow(scores) == ncol(loadings)
  ) {
    scores <- t(scores)
  }
  if (nrow(scores) != n) {
    cli::cli_abort(
      "engine = 'julia': score payload row count does not match units."
    )
  }
  if (ncol(scores) != ncol(loadings)) {
    cli::cli_abort(
      "engine = 'julia': loading and score payload dimensions do not match."
    )
  }
  rownames(scores) <- units
  colnames(scores) <- colnames(loadings)

  list(scores = scores, loadings = loadings, row_id = units)
}

.gllvm_julia_lv_predictor_names <- function(fit, q) {
  X_lv <- fit$bridge_input$X_lv %||% NULL
  if (!is.null(X_lv)) {
    x_names <- colnames(as.matrix(X_lv))
    if (!is.null(x_names) && length(x_names) == q && all(nzchar(x_names))) {
      return(x_names)
    }
  }
  if (!is.null(fit$alpha_lv)) {
    alpha_names <- rownames(as.matrix(fit$alpha_lv))
    if (
      !is.null(alpha_names) &&
        length(alpha_names) == q &&
        all(nzchar(alpha_names))
    ) {
      return(alpha_names)
    }
  }
  if (!is.null(fit$lv_effects)) {
    effect_names <- colnames(as.matrix(fit$lv_effects))
    if (
      !is.null(effect_names) &&
        length(effect_names) == q &&
        all(nzchar(effect_names))
    ) {
      return(effect_names)
    }
  }
  paste0("x", seq_len(q))
}

.gllvm_julia_extract_lv_effects <- function(
  fit,
  level,
  type = c("axis_effect", "trait_effect"),
  conf.level = 0.95
) {
  type <- match.arg(type)
  if (length(level) > 1L) {
    level <- match.arg(level, c("unit", "unit_obs", "B", "W"))
  }
  level <- .normalise_level(level, arg_name = "level", .skip_warn = TRUE)
  if (!identical(level, "B")) {
    cli::cli_abort(c(
      "{.fn extract_lv_effects} currently supports Julia bridge fits only at {.code level = \"unit\"}.",
      "i" = "Within-unit, structured, and source-specific predictor-informed score rows remain gated."
    ))
  }

  p <- .gllvm_julia_n_traits(fit)
  traits <- .gllvm_julia_trait_names(fit, p)
  validation_row <- "experimental route: point estimate only; no coverage evidence"

  if (identical(type, "trait_effect")) {
    B_lv <- fit$lv_effects %||% NULL
    if (is.null(B_lv)) {
      cli::cli_abort(c(
        "Julia bridge fit does not contain retained {.field lv_effects}.",
        "i" = "Fit an admitted Gaussian, Poisson, NB2, Gamma, Beta, or binomial bridge row with {.code latent(..., lv = ~ x)}."
      ))
    }
    B_lv <- as.matrix(B_lv)
    storage.mode(B_lv) <- "numeric"
    if (nrow(B_lv) != p) {
      cli::cli_abort(
        "engine = 'julia': {.field lv_effects} row count does not match traits."
      )
    }
    predictor_names <- .gllvm_julia_lv_predictor_names(fit, ncol(B_lv))
    if (length(predictor_names) != ncol(B_lv)) {
      cli::cli_abort(
        "engine = 'julia': {.field lv_effects} column count does not match predictors."
      )
    }
    dimnames(B_lv) <- list(traits, predictor_names)
    out <- expand.grid(
      trait = traits,
      predictor = predictor_names,
      KEEP.OUT.ATTRS = FALSE,
      stringsAsFactors = FALSE
    )
    se_mat <- fit$lv_effects_se %||% NULL
    lo_mat <- fit$lv_effects_lower %||% NULL
    hi_mat <- fit$lv_effects_upper %||% NULL
    have_ci <- !is.null(se_mat) && !is.null(lo_mat) && !is.null(hi_mat)
    if (have_ci) {
      se_mat <- as.matrix(se_mat)
      lo_mat <- as.matrix(lo_mat)
      hi_mat <- as.matrix(hi_mat)
      storage.mode(se_mat) <- "numeric"
      storage.mode(lo_mat) <- "numeric"
      storage.mode(hi_mat) <- "numeric"
      if (
        !identical(dim(se_mat), dim(B_lv)) ||
          !identical(dim(lo_mat), dim(B_lv)) ||
          !identical(dim(hi_mat), dim(B_lv))
      ) {
        cli::cli_abort(
          "engine = 'julia': {.field lv_effects} CI payload dimensions do not match the point estimate."
        )
      }
    }
    res_df <- data.frame(
      level = "unit",
      trait = out$trait,
      predictor = out$predictor,
      estimate = as.numeric(B_lv),
      std.error = if (have_ci) {
        as.numeric(se_mat)
      } else {
        rep(NA_real_, length(B_lv))
      },
      lower = rep(NA_real_, length(B_lv)),
      upper = rep(NA_real_, length(B_lv)),
      stringsAsFactors = FALSE
    )
    if (have_ci) {
      if (
        is.numeric(fit$lv_effects_ci_level) &&
          length(fit$lv_effects_ci_level) == 1L &&
          isTRUE(all.equal(fit$lv_effects_ci_level, conf.level))
      ) {
        res_df$lower <- as.numeric(lo_mat)
        res_df$upper <- as.numeric(hi_mat)
      } else {
        interval <- .lv_effects_wald_interval(
          estimate = as.numeric(B_lv),
          std.error = as.numeric(se_mat),
          conf.level = conf.level
        )
        res_df$lower <- interval$lower
        res_df$upper <- interval$upper
      }
    }
    res_df$uncertainty_status <- if (have_ci) {
      "julia_bridge_wald_delta_method"
    } else {
      "julia_bridge_point_estimate_only_no_ci_validation"
    }
    res_df$validation_row <- validation_row
    ## `validation_row` is internal provenance, not reader-facing content. The
    ## sibling extractors (extract_Sigma_table(), extract_correlations()) already
    ## route through .reportable_table() so the column stays available
    ## programmatically but never prints. This path did not, so the column
    ## surfaced at the console by default.
    return(.reportable_table(res_df))
  }

  alpha_lv <- fit$alpha_lv %||% NULL
  if (is.null(alpha_lv)) {
    cli::cli_abort(c(
      "Julia bridge fit does not contain retained {.field alpha_lv}.",
      "i" = "Fit an admitted Gaussian, Poisson, NB2, Gamma, Beta, or binomial bridge row with {.code latent(..., lv = ~ x)}."
    ))
  }
  alpha_lv <- as.matrix(alpha_lv)
  storage.mode(alpha_lv) <- "numeric"
  axes <- paste0("LV", seq_len(ncol(alpha_lv)))
  predictor_names <- .gllvm_julia_lv_predictor_names(fit, nrow(alpha_lv))
  if (length(predictor_names) != nrow(alpha_lv)) {
    cli::cli_abort(
      "engine = 'julia': {.field alpha_lv} row count does not match predictors."
    )
  }
  dimnames(alpha_lv) <- list(predictor_names, axes)
  out <- expand.grid(
    predictor = predictor_names,
    axis = axes,
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  se_mat <- fit$alpha_lv_se %||% NULL
  lo_mat <- fit$alpha_lv_lower %||% NULL
  hi_mat <- fit$alpha_lv_upper %||% NULL
  have_se <- !is.null(se_mat)
  if (have_se) {
    se_mat <- as.matrix(se_mat)
    storage.mode(se_mat) <- "numeric"
    if (!identical(dim(se_mat), dim(alpha_lv))) {
      cli::cli_abort(
        "engine = 'julia': {.field alpha_lv_se} dimensions do not match the point estimate."
      )
    }
  }
  have_bounds <- !is.null(lo_mat) && !is.null(hi_mat)
  if (have_bounds) {
    lo_mat <- as.matrix(lo_mat)
    hi_mat <- as.matrix(hi_mat)
    storage.mode(lo_mat) <- "numeric"
    storage.mode(hi_mat) <- "numeric"
    if (
      !identical(dim(lo_mat), dim(alpha_lv)) ||
        !identical(dim(hi_mat), dim(alpha_lv))
    ) {
      cli::cli_abort(
        "engine = 'julia': {.field alpha_lv} CI payload dimensions do not match the point estimate."
      )
    }
  }
  interval <- .lv_effects_wald_interval(
    estimate = as.numeric(alpha_lv),
    std.error = if (have_se) {
      as.numeric(se_mat)
    } else {
      rep(NA_real_, length(alpha_lv))
    },
    conf.level = conf.level
  )
  if (
    have_se &&
      have_bounds &&
      is.numeric(fit$alpha_lv_ci_level) &&
      length(fit$alpha_lv_ci_level) == 1L &&
      isTRUE(all.equal(fit$alpha_lv_ci_level, conf.level))
  ) {
    interval$lower <- as.numeric(lo_mat)
    interval$upper <- as.numeric(hi_mat)
  }
  data.frame(
    level = "unit",
    axis = out$axis,
    predictor = out$predictor,
    estimate = as.numeric(alpha_lv),
    std.error = if (have_se) {
      as.numeric(se_mat)
    } else {
      rep(NA_real_, length(alpha_lv))
    },
    lower = interval$lower,
    upper = interval$upper,
    rotation_status = "axis_scale_rotation_dependent",
    uncertainty_status = if (have_se) {
      "julia_bridge_wald_delta_method"
    } else {
      "julia_bridge_point_estimate_only_no_ci_validation"
    },
    validation_row = validation_row,
    stringsAsFactors = FALSE
  ) |>
    ## Both return branches must suppress `validation_row` from printing, not
    ## just the trait_effect one. This is the DEFAULT branch (`type` defaults to
    ## "axis_effect" via match.arg), so leaving it unwrapped meant the column
    ## still printed on the ordinary call path.
    .reportable_table()
}

.gllvm_julia_x_eta <- function(object, p, n) {
  X <- object$bridge_input$X %||% NULL
  if (is.null(X)) {
    return(NULL)
  }
  X <- as.array(X)
  if (length(dim(X)) != 3L || dim(X)[1L] != p || dim(X)[2L] != n) {
    stop(
      "engine = 'julia': retained X payload dimensions do not match the fit.",
      call. = FALSE
    )
  }
  q <- dim(X)[3L]
  if (!is.null(object$mean_coef)) {
    beta <- as.numeric(object$mean_coef)
    label <- "mean_coef"
  } else if (!is.null(object$gamma)) {
    beta <- as.numeric(object$gamma)
    label <- "gamma"
  } else {
    return(NULL)
  }
  if (length(beta) != q) {
    stop(
      "engine = 'julia': ",
      label,
      " payload length does not match retained X.",
      call. = FALSE
    )
  }
  eta <- matrix(0, nrow = p, ncol = n)
  for (k in seq_len(q)) {
    eta <- eta + X[,, k, drop = TRUE] * beta[[k]]
  }
  eta
}

.gllvm_julia_link_predictor <- function(object) {
  y <- .gllvm_julia_training_y(object)
  p <- nrow(y)
  n <- ncol(y)
  traits <- .gllvm_julia_trait_names(object, p)
  units <- object$unit_names %||% colnames(y) %||% paste0("unit", seq_len(n))
  eta <- .gllvm_julia_latent_eta(object, p, n)
  x_eta <- .gllvm_julia_x_eta(object, p, n)
  if (!is.null(x_eta) && !is.null(object$mean_coef)) {
    eta <- eta + x_eta
  } else {
    alpha <- if (!is.null(object$beta_cov)) {
      as.numeric(object$beta_cov)
    } else {
      .gllvm_julia_alpha(object, p)
    }
    if (length(alpha) == 1L && p > 1L) {
      alpha <- rep(alpha, p)
    }
    if (length(alpha) != p || any(!is.finite(alpha))) {
      stop(
        "engine = 'julia': intercept payload is invalid for prediction.",
        call. = FALSE
      )
    }
    eta <- eta + matrix(alpha, nrow = p, ncol = n)
    if (!is.null(x_eta)) {
      eta <- eta + x_eta
    }
  }
  dimnames(eta) <- list(traits, units)
  eta
}

.gllvm_julia_response_predictor <- function(object, eta) {
  families <- object$families %||% object$family %||% character()
  if (length(families) == 1L && nrow(eta) > 1L) {
    families <- rep(families, nrow(eta))
  }
  links <- object$link %||% rep(NA_character_, nrow(eta))
  if (length(links) == 1L && nrow(eta) > 1L) {
    links <- rep(links, nrow(eta))
  }
  if (length(families) != nrow(eta) || length(links) != nrow(eta)) {
    stop(
      "engine = 'julia': family/link payload length does not match traits.",
      call. = FALSE
    )
  }
  missing_link <- is.na(links) | !nzchar(links)
  if (any(missing_link)) {
    links[missing_link] <- vapply(
      families[missing_link],
      .gllvm_julia_default_link,
      character(1)
    )
  }
  out <- eta
  for (i in seq_len(nrow(eta))) {
    fam <- families[[i]]
    link <- links[[i]]
    if (fam %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES) {
      stop(
        "engine = 'julia': ordinal predictions are category probabilities, ",
        "not scalar inverse-link means; use `predict(type = \"response\")` ",
        "or `fitted(type = \"prob\")`.",
        call. = FALSE
      )
    }
    out[i, ] <- switch(
      link,
      IdentityLink = eta[i, ],
      LogLink = exp(eta[i, ]),
      LogitLink = stats::plogis(eta[i, ]),
      ProbitLink = stats::pnorm(eta[i, ]),
      CLogLogLink = 1 - exp(-exp(eta[i, ])),
      stop(
        "engine = 'julia': unsupported prediction link '",
        link,
        "'.",
        call. = FALSE
      )
    )
  }
  out
}

.gllvm_julia_is_ordinal_fit <- function(object, p = NULL) {
  families <- object$families %||% object$family %||% character()
  families <- .gllvm_julia_as_vector(families, "character")
  if (!is.null(p) && length(families) == 1L && p > 1L) {
    families <- rep(families, p)
  }
  length(families) > 0L &&
    all(families %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES)
}

.gllvm_julia_ordinal_links <- function(object, p) {
  links <- object$link %||% object$cutpoint_link %||% character()
  links <- .gllvm_julia_as_vector(links, "character")
  if (!length(links) || all(is.na(links) | !nzchar(links))) {
    families <- object$families %||% object$family %||% "ordinal_probit"
    families <- .gllvm_julia_as_vector(families, "character")
    if (length(families) == 1L && p > 1L) {
      families <- rep(families, p)
    }
    links <- vapply(families, .gllvm_julia_default_link, character(1))
  }
  if (length(links) == 1L && p > 1L) {
    links <- rep(links, p)
  }
  if (length(links) != p) {
    stop(
      "engine = 'julia': ordinal link payload length does not match traits.",
      call. = FALSE
    )
  }
  links
}

.gllvm_julia_ordinal_cdf <- function(x, link) {
  switch(
    link,
    LogitLink = stats::plogis(x),
    ProbitLink = stats::pnorm(x),
    stop(
      "engine = 'julia': unsupported ordinal prediction link '",
      link,
      "'.",
      call. = FALSE
    )
  )
}

.gllvm_julia_ordinal_probabilities <- function(object, eta) {
  p <- nrow(eta)
  n <- ncol(eta)
  if (!.gllvm_julia_is_ordinal_fit(object, p)) {
    stop(
      "engine = 'julia': ordinal probability prediction needs an ordinal ",
      "bridge fit.",
      call. = FALSE
    )
  }
  cutpoints <- object$cutpoints %||% NULL
  n_categories <- object$n_categories %||% NULL
  if (is.null(cutpoints) || is.null(n_categories)) {
    stop(
      "engine = 'julia': ordinal probability prediction needs retained ",
      "cutpoint and category-count payloads.",
      call. = FALSE
    )
  }
  cutpoints <- as.matrix(cutpoints)
  storage.mode(cutpoints) <- "numeric"
  n_categories <- as.integer(n_categories)
  if (nrow(cutpoints) != p || length(n_categories) != p) {
    stop(
      "engine = 'julia': ordinal cutpoint/category payload dimensions do ",
      "not match fitted values.",
      call. = FALSE
    )
  }
  if (any(n_categories < 2L)) {
    stop(
      "engine = 'julia': ordinal category counts must be at least 2.",
      call. = FALSE
    )
  }
  links <- .gllvm_julia_ordinal_links(object, p)
  max_category <- max(n_categories)
  out <- array(
    NA_real_,
    dim = c(p, n, max_category),
    dimnames = list(
      rownames(eta) %||% paste0("trait", seq_len(p)),
      colnames(eta) %||% paste0("unit", seq_len(n)),
      as.character(seq_len(max_category))
    )
  )
  for (i in seq_len(p)) {
    ncat <- n_categories[[i]]
    tau <- cutpoints[i, seq_len(ncat - 1L), drop = TRUE]
    if (any(!is.finite(tau)) || (length(tau) > 1L && any(diff(tau) <= 0))) {
      stop(
        "engine = 'julia': ordinal cutpoints must be finite and ordered by ",
        "trait for probability prediction.",
        call. = FALSE
      )
    }
    for (j in seq_len(n)) {
      eta_ij <- eta[i, j]
      prob <- numeric(ncat)
      for (category in seq_len(ncat)) {
        upper <- if (category == ncat) {
          1
        } else {
          .gllvm_julia_ordinal_cdf(tau[[category]] - eta_ij, links[[i]])
        }
        lower <- if (category == 1L) {
          0
        } else {
          .gllvm_julia_ordinal_cdf(tau[[category - 1L]] - eta_ij, links[[i]])
        }
        prob[[category]] <- upper - lower
      }
      prob <- pmax(prob, 0)
      total <- sum(prob)
      if (is.finite(total) && total > 0) {
        prob <- prob / total
      } else {
        prob[] <- NA_real_
      }
      out[i, j, seq_len(ncat)] <- prob
    }
  }
  out
}

.gllvm_julia_ordinal_modal_class <- function(prob) {
  out <- apply(prob, c(1L, 2L), function(x) {
    if (all(is.na(x))) {
      return(NA_integer_)
    }
    which.max(replace(x, is.na(x), -Inf))
  })
  dimnames(out) <- dimnames(prob)[1:2]
  out
}

.gllvm_julia_ordinal_probability_frame <- function(prob) {
  idx <- which(!is.na(prob), arr.ind = TRUE)
  data.frame(
    trait = dimnames(prob)[[1L]][idx[, 1L]],
    unit = dimnames(prob)[[2L]][idx[, 2L]],
    category = as.integer(dimnames(prob)[[3L]][idx[, 3L]]),
    prob = prob[idx],
    row.names = NULL,
    stringsAsFactors = FALSE
  )
}

.gllvm_julia_default_link <- function(family) {
  switch(
    family,
    gaussian = "IdentityLink",
    poisson = "LogLink",
    binomial = "LogitLink",
    binomial_probit = "ProbitLink",
    binomial_cloglog = "CLogLogLink",
    negbinomial = "LogLink",
    nb1 = "LogLink",
    beta = "LogitLink",
    gamma = "LogLink",
    ordinal = "LogitLink",
    ordinal_probit = "ProbitLink",
    NA_character_
  )
}

.gllvm_julia_prediction_frame <- function(mat) {
  out <- as.data.frame(as.table(mat), stringsAsFactors = FALSE)
  names(out) <- c("trait", "unit", "est")
  out
}

.gllvm_julia_family_vector <- function(object, p) {
  families <- object$families %||%
    object$bridge_input$family %||%
    object$family %||%
    character()
  families <- .gllvm_julia_as_vector(families, "character")
  if (length(families) == 1L && p > 1L) {
    families <- rep(families, p)
  }
  if (length(families) != p) {
    stop(
      "engine = 'julia': family payload length does not match traits.",
      call. = FALSE
    )
  }
  families
}

.gllvm_julia_response_mask <- function(object, p, n) {
  mask <- object$response_mask %||% object$bridge_input$mask %||% NULL
  if (is.null(mask)) {
    return(matrix(TRUE, nrow = p, ncol = n))
  }
  mask <- as.matrix(mask)
  if (!identical(dim(mask), c(p, n))) {
    stop(
      "engine = 'julia': response-mask payload dimensions do not match the fit.",
      call. = FALSE
    )
  }
  storage.mode(mask) <- "logical"
  mask
}

.gllvm_julia_check_N_dimensions <- function(N, p, n) {
  if (is.null(N)) {
    return(invisible(NULL))
  }
  if (length(N) == 1L) {
    return(invisible(NULL))
  }
  out <- as.matrix(N)
  if (identical(dim(out), c(n, p))) {
    out <- t(out)
  }
  if (!identical(dim(out), c(p, n))) {
    stop(
      "engine = 'julia': `N` must be ",
      p,
      " x ",
      n,
      " (traits x units) after applying `units_are_rows`.",
      call. = FALSE
    )
  }
  invisible(NULL)
}

.gllvm_julia_trials_matrix <- function(object, p, n) {
  trials <- object$bridge_input$N %||% NULL
  if (is.null(trials)) {
    return(matrix(1, nrow = p, ncol = n))
  }
  if (length(trials) == 1L) {
    out <- matrix(as.numeric(trials), nrow = p, ncol = n)
  } else {
    out <- as.matrix(trials)
    if (identical(dim(out), c(n, p))) {
      out <- t(out)
    }
  }
  .gllvm_julia_check_N_dimensions(out, p, n)
  storage.mode(out) <- "numeric"
  if (any(!is.finite(out) | out <= 0)) {
    stop(
      "engine = 'julia': binomial trial counts must be positive and finite.",
      call. = FALSE
    )
  }
  out
}

.gllvm_julia_dispersion_vector <- function(object, p) {
  dispersion <- object$dispersion_engine %||% object$dispersion %||% NA_real_
  dispersion <- as.numeric(dispersion)
  if (length(dispersion) == 1L && p > 1L) {
    dispersion <- rep(dispersion, p)
  }
  if (length(dispersion) != p) {
    stop(
      "engine = 'julia': dispersion payload has length ",
      length(dispersion),
      " but ",
      p,
      " traits were expected; the mixed-family dispersion vector must be ",
      "per-trait (length ",
      p,
      ") or a single scalar.",
      call. = FALSE
    )
  }
  dispersion
}

.gllvm_julia_residual_variance <- function(object, families, mu) {
  p <- nrow(mu)
  n <- ncol(mu)
  dispersion <- .gllvm_julia_dispersion_vector(object, p)
  var <- matrix(NA_real_, nrow = p, ncol = n, dimnames = dimnames(mu))
  for (i in seq_len(p)) {
    fam <- families[[i]]
    var[i, ] <- switch(
      fam,
      gaussian = {
        sigma <- as.numeric(object$sigma_eps %||% NA_real_)[1L]
        if (!is.finite(sigma) || sigma <= 0) {
          sigma <- dispersion[[i]]
        }
        if (!is.finite(sigma) || sigma <= 0) {
          stop(
            "engine = 'julia': Gaussian Pearson residuals need a positive ",
            "`sigma_eps` or per-trait mixed-family dispersion payload.",
            call. = FALSE
          )
        }
        rep(sigma^2, n)
      },
      poisson = mu[i, ],
      binomial = ,
      binomial_probit = ,
      binomial_cloglog = {
        trials <- .gllvm_julia_trials_matrix(object, p, n)
        mu[i, ] * (1 - mu[i, ]) / trials[i, ]
      },
      negbinomial = {
        size <- dispersion[[i]]
        if (!is.finite(size) || size <= 0) {
          stop(
            "engine = 'julia': NB2 Pearson residuals need positive ",
            "per-trait `r` dispersion.",
            call. = FALSE
          )
        }
        mu[i, ] + mu[i, ]^2 / size
      },
      nb1 = {
        phi <- dispersion[[i]]
        if (!is.finite(phi) || phi <= 0) {
          stop(
            "engine = 'julia': NB1 Pearson residuals need positive ",
            "per-trait `phi` dispersion.",
            call. = FALSE
          )
        }
        mu[i, ] * (1 + phi)
      },
      beta = {
        phi <- dispersion[[i]]
        if (!is.finite(phi) || phi <= 0) {
          stop(
            "engine = 'julia': Beta Pearson residuals need positive ",
            "per-trait `phi` dispersion.",
            call. = FALSE
          )
        }
        mu[i, ] * (1 - mu[i, ]) / (phi + 1)
      },
      gamma = {
        alpha <- dispersion[[i]]
        if (!is.finite(alpha) || alpha <= 0) {
          stop(
            "engine = 'julia': Gamma Pearson residuals need positive ",
            "shape dispersion.",
            call. = FALSE
          )
        }
        mu[i, ]^2 / alpha
      },
      stop(
        "engine = 'julia': response/Pearson residuals are not routed for ",
        "family '",
        fam,
        "'.",
        call. = FALSE
      )
    )
  }
  degenerate <- !is.finite(var) | var <= 0
  if (all(degenerate)) {
    stop(
      "engine = 'julia': residual variance is non-positive or non-finite ",
      "for every cell; Pearson residuals cannot be computed.",
      call. = FALSE
    )
  }
  ## A saturated cell (e.g. binomial mu = 1) has a legitimately zero variance;
  ## blank those cells to NA rather than aborting the whole matrix.
  var[degenerate] <- NA_real_
  var
}

.gllvm_julia_observed_response <- function(object, families, y) {
  out <- y
  binomial_rows <- families %in% .GLLVM_JULIA_BINOMIAL_FAMILIES
  if (any(binomial_rows)) {
    trials <- .gllvm_julia_trials_matrix(object, nrow(y), ncol(y))
    out[binomial_rows, ] <- y[binomial_rows, , drop = FALSE] /
      trials[binomial_rows, , drop = FALSE]
  }
  out
}

.gllvm_julia_simulation_draw <- function(object, families, mu) {
  p <- nrow(mu)
  n <- ncol(mu)
  dispersion <- .gllvm_julia_dispersion_vector(object, p)
  trials <- if (any(families %in% .GLLVM_JULIA_BINOMIAL_FAMILIES)) {
    .gllvm_julia_trials_matrix(object, p, n)
  } else {
    NULL
  }
  out <- matrix(NA_real_, nrow = p, ncol = n, dimnames = dimnames(mu))
  for (i in seq_len(p)) {
    fam <- families[[i]]
    m <- mu[i, ]
    out[i, ] <- switch(
      fam,
      gaussian = {
        sigma <- as.numeric(object$sigma_eps %||% NA_real_)[1L]
        if (!is.finite(sigma) || sigma <= 0) {
          sigma <- dispersion[[i]]
        }
        if (!is.finite(sigma) || sigma <= 0) {
          stop(
            "engine = 'julia': Gaussian simulate() needs a positive ",
            "`sigma_eps` or per-trait mixed-family dispersion payload.",
            call. = FALSE
          )
        }
        stats::rnorm(n, mean = m, sd = sigma)
      },
      poisson = stats::rpois(n, lambda = m),
      binomial = ,
      binomial_probit = ,
      binomial_cloglog = {
        size <- trials[i, ]
        if (any(abs(size - round(size)) > sqrt(.Machine$double.eps))) {
          stop(
            "engine = 'julia': binomial simulate() needs integer trial counts.",
            call. = FALSE
          )
        }
        stats::rbinom(n, size = as.integer(round(size)), prob = m)
      },
      negbinomial = {
        size <- dispersion[[i]]
        if (!is.finite(size) || size <= 0) {
          stop(
            "engine = 'julia': NB2 simulate() needs positive per-trait ",
            "`r` dispersion.",
            call. = FALSE
          )
        }
        stats::rnbinom(n, mu = m, size = size)
      },
      nb1 = {
        phi <- dispersion[[i]]
        if (!is.finite(phi) || phi <= 0) {
          stop(
            "engine = 'julia': NB1 simulate() needs positive per-trait ",
            "`phi` dispersion.",
            call. = FALSE
          )
        }
        stats::rnbinom(n, mu = m, size = m / phi)
      },
      beta = {
        phi <- dispersion[[i]]
        if (!is.finite(phi) || phi <= 0) {
          stop(
            "engine = 'julia': Beta simulate() needs positive per-trait ",
            "`phi` dispersion.",
            call. = FALSE
          )
        }
        eps <- sqrt(.Machine$double.eps)
        m <- pmin(pmax(m, eps), 1 - eps)
        stats::rbeta(n, shape1 = m * phi, shape2 = (1 - m) * phi)
      },
      gamma = {
        shape <- dispersion[[i]]
        if (!is.finite(shape) || shape <= 0) {
          stop(
            "engine = 'julia': Gamma simulate() needs positive shape ",
            "dispersion.",
            call. = FALSE
          )
        }
        stats::rgamma(n, shape = shape, scale = m / shape)
      },
      stop(
        "engine = 'julia': simulate() is not routed for family '",
        fam,
        "'.",
        call. = FALSE
      )
    )
  }
  out
}

.gllvm_julia_print_matrix <- function(x, digits = 3) {
  if (is.null(x) || length(x) == 0L) {
    return(invisible(NULL))
  }
  print(round(x, digits))
  invisible(x)
}

#' Fit a GLLVM with the Julia engine (GLLVModels.jl `bridge_fit`).
#'
#' @param y Response matrix, p x n (traits x units), or n x p (set `units_are_rows`).
#' @param family A family object/string, or a list of them (one per trait -> mixed).
#' @param num.lv Number of latent variables (K).
#' @param N Binomial trials (matrix or scalar), or `NULL`.
#' @param X Fixed-effect design (p x n x q array), or `NULL`. Routed for
#'   Gaussian and selected one-part non-Gaussian bridge families.
#' @param X_lv Unit-level predictor-informed latent-score design
#'   (n x q_lv matrix), or `NULL`. Routed only for complete Gaussian, Poisson,
#'   NB2, Gamma, Beta, and binomial logit/probit/cloglog bridge rows with no
#'   fixed-effect `X`, no response mask, and `ci_method` in
#'   `c("none", "wald")`. The returned object
#'   carries point-estimate `alpha_lv`, `lv_effects`, `scores_mean`, and
#'   `scores_innovation` payloads; for `ci_method = "wald"` it additionally
#'   carries `lv_effects_se`, `lv_effects_lower`, and `lv_effects_upper`, which
#'   [extract_lv_effects()] surfaces as finite `std.error`, `lower`, and
#'   `upper` when called with `type = "trait_effect"`. If future bridge payloads include
#'   `alpha_lv_se`, `alpha_lv_lower`, and `alpha_lv_upper`,
#'   [extract_lv_effects()] surfaces those on the default axis-effect table.
#'   These are bridge-reader Wald payloads, not calibrated coverage claims.
#'   Profile/bootstrap `X_lv` confidence intervals, NB1, ordinal, mixed-family,
#'   masked, and fixed-effect-X-plus-`X_lv` rows remain gated.
#' @param coef_fixed Optional logical vector of length `dim(X)[3]`. `TRUE`
#'   entries are fixed at zero by the Julia bridge. Most R users should prefer
#'   the named `Xcoef_fixed` argument to [gllvmTMB()], which is translated to
#'   this positional mask after the expanded fixed-effect design is known.
#' @param mask Optional logical response-observation mask with the same orientation
#'   as `y`; `TRUE` cells contribute to the likelihood and `FALSE` cells are
#'   ignored. Currently routed for one-part no-X non-Gaussian point fits, with
#'   masked no-X CI payloads for Poisson, Bernoulli binomial, NB2, NB1, Beta,
#'   and Gamma. A Gaussian fit with any `FALSE` cell is refused, because the
#'   bridge does not yet estimate the trait intercepts jointly with the
#'   covariance; use [gllvmTMB()] with `engine = "tmb"`. An all-`TRUE` mask is
#'   accepted.
#' @param sources Optional structured-source payload forwarded to the Julia
#'   bridge. This is used by the internal `engine = "julia"` routing layer;
#'   direct users should normally leave it as `NULL`.
#' @param units_are_rows If `TRUE`, `y` is n x p and is transposed to p x n.
#' @param ci_method Confidence-interval route for admitted no-X bridge rows:
#'   Gaussian, Poisson, Bernoulli binomial, and grouped-dispersion NB2, NB1,
#'   Beta, and Gamma. One of `"none"` (default), `"wald"`, `"profile"`, or
#'   `"bootstrap"`. Response-mask CIs are routed for the same non-ordinal
#'   non-Gaussian rows when `X = NULL`; complete-response fixed-effect-X CIs
#'   are routed for Gaussian, Poisson, Bernoulli binomial, NB2, Beta, and
#'   Gamma. Predictor-informed `X_lv` rows admit `"wald"` confidence
#'   intervals. Per-trait ordinal rows, NB1-X rows, mixed-family vectors,
#'   profile/bootstrap `X_lv` rows, and response masks combined with
#'   fixed-effect X remain loud gates.
#' @param ci_level Nominal confidence level when `ci_method != "none"`.
#' @param ci_nboot Number of parametric bootstrap replicates when
#'   `ci_method = "bootstrap"`.
#' @param ci_seed Seed passed to the Julia bootstrap CI route.
#' @param ... Passed to [gllvm_julia_setup()] (`jl_path`, `julia_home`,
#'   `julia_project`).
#' @return A list of class `gllvmTMB_julia` with the bridge contract fields
#'   (`loadings`, `Sigma`, `correlation`, `loglik`, `aic`, `bic`,
#'   `converged`, ...). If `ci_method != "none"` and the row is admitted, the
#'   list also carries flat CI fields consumed by `confint()`. For a nonempty
#'   CI payload, `ci_status` is `"available"` only when every lower and upper
#'   endpoint is finite; otherwise it is `"unavailable"` with a diagnostic in
#'   `ci_note`. Availability does not establish interval calibration or
#'   coverage.
#' @examples
#' \dontrun{
#' # Requires a local GLLVModels.jl install (see [gllvm_julia_setup()]).
#' # `y` is traits x units (p x n): two Gaussian traits, 40 units, K = 2.
#' set.seed(1)
#' y <- matrix(rnorm(2 * 40), nrow = 2)
#' fit <- gllvm_julia_fit(y, family = "gaussian", num.lv = 2)
#' fit$loglik
#' fit$Sigma
#'
#' # Predictor-informed latent-score means are point-only on the bridge.
#' rownames(y) <- paste0("trait", seq_len(nrow(y)))
#' colnames(y) <- paste0("site", seq_len(ncol(y)))
#' x <- seq(-1, 1, length.out = ncol(y))
#' fit_lv <- gllvm_julia_fit(
#'   y,
#'   family = "gaussian",
#'   num.lv = 1,
#'   X_lv = matrix(x, ncol = 1, dimnames = list(colnames(y), "x"))
#' )
#' extract_lv_effects(fit_lv)
#'
#' # Wald confidence intervals need an identifiable fit. This six-trait,
#' # one-LV example has finite bounds in the tested Julia environment.
#' set.seed(3801)
#' latent <- rnorm(60)
#' loading <- c(0.9, 0.7, -0.8, 0.55, -0.65, 0.75)
#' y_ci <- outer(loading, latent) + matrix(rnorm(6 * 60, sd = 0.45), 6, 60)
#' fit_ci <- gllvm_julia_fit(
#'   y_ci, family = "gaussian", num.lv = 1, ci_method = "wald"
#' )
#' ci <- confint(fit_ci)
#' stopifnot(fit_ci$ci_status == "available", all(is.finite(ci)))
#' # Available reports finite bounds; it does not certify interval coverage.
#' }
#' @export
gllvm_julia_fit <- function(
  y,
  family = "gaussian",
  num.lv = 2L,
  N = NULL,
  X = NULL,
  X_lv = NULL,
  coef_fixed = NULL,
  mask = NULL,
  sources = NULL,
  units_are_rows = FALSE,
  ci_method = c("none", "wald", "profile", "bootstrap"),
  ci_level = 0.95,
  ci_nboot = 200L,
  ci_seed = 0L,
  ...
) {
  ci_method <- match.arg(ci_method)
  setup_args <- list(...)
  if (
    !is.numeric(ci_level) ||
      length(ci_level) != 1L ||
      !is.finite(ci_level) ||
      ci_level <= 0 ||
      ci_level >= 1
  ) {
    stop(
      "engine = 'julia': `ci_level` must be a finite number between 0 and 1.",
      call. = FALSE
    )
  }
  if (
    !is.numeric(ci_nboot) ||
      length(ci_nboot) != 1L ||
      !is.finite(ci_nboot) ||
      ci_nboot < 1
  ) {
    stop(
      "engine = 'julia': `ci_nboot` must be a positive integer.",
      call. = FALSE
    )
  }
  if (!is.numeric(ci_seed) || length(ci_seed) != 1L || !is.finite(ci_seed)) {
    stop(
      "engine = 'julia': `ci_seed` must be one finite numeric seed.",
      call. = FALSE
    )
  }
  fam <- .gllvm_julia_family(family)
  if (ci_method != "none") {
    if (length(fam) != 1L) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-MIXED-CI",
          "engine = 'julia': confidence intervals for mixed-family vectors ",
          "are not routed yet. Use `ci_method = \"none\"` or engine = 'tmb'."
        ),
        call. = FALSE
      )
    }
    if (fam %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-ORDINAL-CI",
          "engine = 'julia': confidence intervals for per-trait ordinal ",
          "bridge rows are not routed yet. Use `ci_method = \"none\"` or ",
          "engine = 'tmb'."
        ),
        call. = FALSE
      )
    }
  }
  y <- as.matrix(y)
  if (isTRUE(units_are_rows)) {
    y <- t(y)
    if (!is.null(N) && !is.null(dim(N))) {
      N <- t(N)
    }
  }
  if (!is.null(N)) {
    .gllvm_julia_check_N_dimensions(N, nrow(y), ncol(y))
  }
  has_x <- .gllvm_julia_has_covariates(X)
  .gllvm_julia_check_gamma_shape(fam, nrow(y), has_x = has_x)
  if (!is.null(mask)) {
    mask <- as.matrix(mask)
    if (isTRUE(units_are_rows)) {
      mask <- t(mask)
    }
    if (!identical(dim(mask), dim(y))) {
      stop(
        "engine = 'julia': `mask` must have the same dimensions as `y` ",
        "after applying `units_are_rows`.",
        call. = FALSE
      )
    }
    storage.mode(mask) <- "logical"
  }
  if (!is.null(X_lv)) {
    if (length(fam) != 1L || !(fam %in% .GLLVM_JULIA_XLV_FAMILIES)) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-XLV-FAMILY",
          "engine = 'julia': predictor-informed latent-score covariates ",
          "`X_lv` are admitted only for complete Gaussian, Poisson, NB2, ",
          "Gamma, Beta, and binomial logit/probit/cloglog bridge rows. ",
          "Other `latent(..., lv = ~ x)` families need their own validation rows."
        ),
        call. = FALSE
      )
    }
    if (as.integer(num.lv)[1L] <= 0L) {
      stop(
        "engine = 'julia': `X_lv` requires a positive latent dimension.",
        call. = FALSE
      )
    }
    if (!is.null(X)) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-X-XLV",
          "engine = 'julia': simultaneous fixed-effect `X` and ",
          "latent-score `X_lv` are not routed yet. Fit one mean route at a time ",
          "or use engine = 'tmb'."
        ),
        call. = FALSE
      )
    }
    if (!is.null(mask)) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-MASK-XLV",
          "engine = 'julia': response masks with latent-score `X_lv` are ",
          "not routed yet. Use a complete response table or engine = 'tmb'."
        ),
        call. = FALSE
      )
    }
    if (!ci_method %in% c("none", "wald")) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-XLV-CI",
          "engine = 'julia': profile and bootstrap confidence intervals for ",
          "latent-score `X_lv` bridge rows are not admitted yet. Use ",
          "`ci_method = \"none\"` or `\"wald\"`."
        ),
        call. = FALSE
      )
    }
    X_lv <- as.matrix(X_lv)
    storage.mode(X_lv) <- "numeric"
    if (nrow(X_lv) != ncol(y) || ncol(X_lv) == 0L) {
      stop(
        "engine = 'julia': `X_lv` must be an n_units x n_predictors ",
        "matrix after applying `units_are_rows` to `y`.",
        call. = FALSE
      )
    }
    if (anyNA(X_lv) || any(!is.finite(X_lv))) {
      stop(
        "engine = 'julia': `X_lv` must contain only finite numeric values.",
        call. = FALSE
      )
    }
    if (is.null(colnames(X_lv))) {
      colnames(X_lv) <- paste0("x", seq_len(ncol(X_lv)))
    }
  }
  if (ci_method != "none" && !is.null(X) && !is.null(mask)) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-MASK-X-CI",
        "engine = 'julia': confidence intervals for fixed-effect-X bridge ",
        "fits with response masks are not routed yet. Use `ci_method = ",
        "\"none\"`, drop `X`, or engine = 'tmb'."
      ),
      call. = FALSE
    )
  }
  if (
    ci_method != "none" &&
      !is.null(X) &&
      !(length(fam) == 1L && fam %in% .GLLVM_JULIA_X_CI_FAMILIES)
  ) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-X-CI",
        "engine = 'julia': confidence intervals for fixed-effect-X bridge ",
        "rows are routed only for Gaussian, Poisson, Bernoulli binomial, ",
        "NB2, Beta, and Gamma complete-response fits. NB1-X, ordinal-X, ",
        "mixed-family-X, and masks+X remain gated. Use `ci_method = \"none\"` ",
        "or engine = 'tmb'."
      ),
      call. = FALSE
    )
  }
  .gllvm_julia_check_gaussian_mask(fam, mask)
  if (
    any(
      fam %in%
        c(
          "poisson",
          .GLLVM_JULIA_BINOMIAL_FAMILIES,
          "negbinomial",
          "nb1"
        )
    )
  ) {
    storage.mode(y) <- "integer"
  }
  args <- list("GLLVModels.bridge_fit", y = y, family = fam, d = as.integer(num.lv))
  if (!is.null(rownames(y))) {
    args$trait_names <- rownames(y)
  }
  if (!is.null(colnames(y))) {
    args$unit_names <- colnames(y)
  }
  if (!is.null(N)) {
    args$N <- N
  }
  if (!is.null(X)) {
    args$X <- X
  }
  if (!is.null(X_lv)) {
    args$X_lv <- X_lv
  }
  if (!is.null(sources)) {
    args$sources <- sources
  }
  coef_fixed_option <- NULL
  if (!is.null(coef_fixed)) {
    if (is.null(X)) {
      stop(
        "engine = 'julia': `coef_fixed` can only be used when `X` is supplied.",
        call. = FALSE
      )
    }
    q <- dim(X)[3L]
    if (is.null(q) || length(coef_fixed) != q) {
      stop(
        "engine = 'julia': `coef_fixed` must have one entry per X column.",
        call. = FALSE
      )
    }
    coef_fixed <- as.logical(coef_fixed)
    if (any(is.na(coef_fixed))) {
      stop(
        "engine = 'julia': `coef_fixed` must be TRUE/FALSE with no missing values.",
        call. = FALSE
      )
    }
    fixed_idx <- which(coef_fixed)
    if (length(fixed_idx)) {
      ## JuliaCall simplifies length-1 R vectors to scalar Julia values. Use
      ## GLLVModels.jl's index=>0 dictionary route so one-column masks stay vectors
      ## semantically and multi-column masks use the same transport.
      coef_fixed_option <- stats::setNames(
        as.list(rep(0, length(fixed_idx))),
        as.character(fixed_idx)
      )
    }
  }
  if (!is.null(mask)) {
    args$mask <- mask
  }
  bridge_options <- list()
  if (ci_method != "none") {
    bridge_options <- c(
      bridge_options,
      list(
        ci_method = ci_method,
        ci_level = as.numeric(ci_level),
        ci_nboot = as.integer(ci_nboot),
        ci_seed = as.integer(ci_seed)
      )
    )
  }
  if (!is.null(coef_fixed_option)) {
    bridge_options$coef_fixed <- coef_fixed_option
  }
  if (length(bridge_options)) {
    args$options <- bridge_options
  }
  do.call(gllvm_julia_setup, setup_args)
  res <- do.call(JuliaCall::julia_call, args)
  res <- .gllvm_julia_normalise_result(res)
  .gllvm_julia_check_fit_finite(res)
  if (!is.null(X)) {
    x_names <- dimnames(X)[[3L]]
    if (!is.null(res$gamma) && length(res$gamma) == length(x_names)) {
      res$gamma <- .gllvm_julia_as_vector(res$gamma, "numeric")
      names(res$gamma) <- x_names
    }
    if (
      !is.null(res$gamma_status) &&
        length(res$gamma_status) == length(x_names)
    ) {
      res$gamma_status <- .gllvm_julia_as_vector(res$gamma_status, "character")
      names(res$gamma_status) <- x_names
    }
    if (!is.null(res$mean_coef) && length(res$mean_coef) == length(x_names)) {
      res$mean_coef <- .gllvm_julia_as_vector(res$mean_coef, "numeric")
      names(res$mean_coef) <- x_names
    }
    if (
      !is.null(res$mean_coef_status) &&
        length(res$mean_coef_status) == length(x_names)
    ) {
      res$mean_coef_status <- .gllvm_julia_as_vector(
        res$mean_coef_status,
        "character"
      )
      names(res$mean_coef_status) <- x_names
    }
  }
  if (!is.null(X_lv)) {
    xlv_names <- colnames(X_lv)
    if (is.null(xlv_names) || any(!nzchar(xlv_names))) {
      xlv_names <- paste0("x", seq_len(ncol(X_lv)))
      colnames(X_lv) <- xlv_names
    }
    traits <- res$trait_names %||%
      rownames(y) %||%
      paste0(
        "trait",
        seq_len(nrow(y))
      )
    units <- res$unit_names %||%
      colnames(y) %||%
      paste0(
        "unit",
        seq_len(ncol(y))
      )
    axes <- paste0("LV", seq_len(as.integer(num.lv)))
    if (!is.null(res$lv_effects)) {
      lv_effects <- as.matrix(res$lv_effects)
      if (identical(dim(lv_effects), c(length(traits), length(xlv_names)))) {
        dimnames(lv_effects) <- list(traits, xlv_names)
        res$lv_effects <- lv_effects
      }
    }
    for (ci_name in c(
      "lv_effects_lower",
      "lv_effects_upper",
      "lv_effects_se"
    )) {
      if (is.null(res[[ci_name]])) {
        next
      }
      ci_mat <- as.matrix(res[[ci_name]])
      if (identical(dim(ci_mat), c(length(traits), length(xlv_names)))) {
        dimnames(ci_mat) <- list(traits, xlv_names)
        res[[ci_name]] <- ci_mat
      }
    }
    if (!is.null(res$lv_effects_ci_level)) {
      res$lv_effects_ci_level <- as.numeric(
        .gllvm_julia_as_vector(res$lv_effects_ci_level, "numeric")
      )[1L]
    }
    if (!is.null(res$lv_effects_ci_method)) {
      res$lv_effects_ci_method <- .gllvm_julia_as_vector(
        res$lv_effects_ci_method,
        "character"
      )[1L]
    }
    if (!is.null(res$lv_effects_ci_pd)) {
      res$lv_effects_ci_pd <- as.logical(
        .gllvm_julia_as_vector(res$lv_effects_ci_pd, "numeric")
      )[1L]
    }
    if (!is.null(res$alpha_lv)) {
      alpha_lv <- as.matrix(res$alpha_lv)
      if (identical(dim(alpha_lv), c(length(xlv_names), length(axes)))) {
        dimnames(alpha_lv) <- list(xlv_names, axes)
        res$alpha_lv <- alpha_lv
      }
    }
    for (ci_name in c("alpha_lv_lower", "alpha_lv_upper", "alpha_lv_se")) {
      if (is.null(res[[ci_name]])) {
        next
      }
      ci_mat <- as.matrix(res[[ci_name]])
      if (identical(dim(ci_mat), c(length(xlv_names), length(axes)))) {
        dimnames(ci_mat) <- list(xlv_names, axes)
        res[[ci_name]] <- ci_mat
      }
    }
    if (!is.null(res$alpha_lv_ci_level)) {
      res$alpha_lv_ci_level <- as.numeric(
        .gllvm_julia_as_vector(res$alpha_lv_ci_level, "numeric")
      )[1L]
    }
    if (!is.null(res$alpha_lv_ci_method)) {
      res$alpha_lv_ci_method <- .gllvm_julia_as_vector(
        res$alpha_lv_ci_method,
        "character"
      )[1L]
    }
    if (!is.null(res$alpha_lv_ci_pd)) {
      res$alpha_lv_ci_pd <- as.logical(
        .gllvm_julia_as_vector(res$alpha_lv_ci_pd, "numeric")
      )[1L]
    }
    for (score_name in c("scores_mean", "scores_innovation")) {
      if (is.null(res[[score_name]])) {
        next
      }
      scores <- as.matrix(res[[score_name]])
      if (
        nrow(scores) != length(units) &&
          ncol(scores) == length(units) &&
          nrow(scores) == length(axes)
      ) {
        scores <- t(scores)
      }
      if (identical(dim(scores), c(length(units), length(axes)))) {
        dimnames(scores) <- list(units, axes)
        res[[score_name]] <- scores
      }
    }
  }
  res$engine <- "julia"
  res$missing_response <- !is.null(mask) && any(!mask)
  res$bridge_input <- list(
    y = y,
    family = fam,
    num.lv = as.integer(num.lv),
    N = N,
    X = X,
    X_lv = X_lv,
    mask = mask,
    units_are_rows = FALSE,
    setup_args = setup_args
  )
  if (!is.null(coef_fixed)) {
    res$bridge_input$coef_fixed <- coef_fixed
  }
  if (!is.null(mask)) {
    res$response_mask <- mask
  }
  class(res) <- c("gllvmTMB_julia", "list")
  res
}

#' Methods for Julia bridge fits
#'
#' Small S3 surface for fits returned by `gllvmTMB(..., engine = "julia")` or
#' [gllvm_julia_fit()]. These methods expose the flat bridge payload that has
#' already passed the R admission gates. They are point-estimate summaries:
#' prediction and ordinary response/Pearson residuals are in-sample
#' retained-payload reconstructions only. Simulation is conditional on retained
#' fitted values for admitted one-family rows and complete balanced mixed-family
#' rows. Unit-tier covariance honors native `link_residual` scale semantics,
#' and raw ordination accessors are routed; richer extractor parity remains a
#' separate bridge row.
#' Confidence intervals are
#' routed for admitted no-X Gaussian, Poisson, Bernoulli binomial, NB2, NB1,
#' Beta, and Gamma rows; response-mask CIs are routed for the same non-Gaussian
#' rows when `X = NULL`; complete-response fixed-effect-X CIs are routed for
#' Gaussian, Poisson, Bernoulli binomial, NB2, Beta, and Gamma rows. They may
#' be requested at fit time through
#' `gllvmTMB(ci_method = ...)`, or retrieved and recomputed through `confint()`.
#' Predictor-informed `latent(..., lv = ~ x)` rows admit `ci_method = "wald"`
#' at fit time; retained Wald payloads are surfaced as `std.error`, `lower`,
#' and `upper` through `extract_lv_effects()` rather than `confint()`.
#'
#' @param object,x A fit returned by `gllvmTMB(..., engine = "julia")` or
#'   [gllvm_julia_fit()].
#' @param parm Optional integer or character vector of CI terms for `confint()`.
#' @param nsim Number of replicate response vectors to draw for `simulate()`.
#' @param seed Optional RNG seed for `simulate()`.
#' @param newdata Unsupported for Julia bridge fits; current prediction and
#'   simulation methods return in-sample values from the retained bridge payload.
#' @param condition_on_RE Logical for `simulate()`. The Julia bridge currently
#'   routes only conditional, in-sample simulation from retained fitted values,
#'   so `FALSE` stops with a not-yet-routed message.
#' @param type Prediction or residual scale. For `predict()` and `fitted()`,
#'   `"link"` returns the fitted linear predictor and `"response"` applies the
#'   inverse link for supported non-ordinal bridge families. For per-trait
#'   ordinal bridge fits, `"response"` and `"prob"` return fitted category
#'   probabilities and `"class"` returns the modal category. For `residuals()`,
#'   `"response"` returns observed-minus-fitted residuals on the response scale
#'   and `"pearson"` divides by the family-specific standard deviation.
#'   Binomial rows use the observed proportion, `y / N`, on the response scale.
#'   `"simulation_rank"` returns a long data frame of randomized
#'   simulation-rank residuals (with `observed`, `u`, `residual` and `status`
#'   columns) built from the conditional `simulate()` draws; pass `nsim`
#'   (default 250), `seed`, `scale` (`"normal"` or `"uniform"`) and `trait`
#'   through `...`. For a `gllvmTMB(..., engine = "julia")` fit the rows follow
#'   the input data rows with missing-response rows dropped, as on
#'   `engine = "tmb"`; a direct [gllvm_julia_fit()] fit returns every
#'   trait-unit cell in `simulate()` order with masked cells flagged. Ordinal
#'   rows are refused because `simulate()` does not cover them yet.
#' @param level Confidence level requested by `confint()`. Stored Julia bridge
#'   payloads can only be read at their stored level; post-fit requests recompute
#'   the admitted Julia CI payload at the requested level.
#' @param method CI route for `confint()`. `"stored"` reads an existing payload.
#'   `"wald"`, `"profile"`, and `"bootstrap"` recompute from retained bridge
#'   input for admitted no-X Gaussian, Poisson, Bernoulli binomial, NB2, NB1,
#'   Beta, and Gamma rows, including masked non-Gaussian rows when `X = NULL`.
#'   Complete-response fixed-effect-X recomputation is routed for Gaussian,
#'   Poisson, Bernoulli binomial, NB2, Beta, and Gamma rows.
#'   If omitted, `confint()` reads a stored payload when present and otherwise
#'   uses `"wald"` for current fits that retain their bridge input.
#' @param ci_nboot Number of parametric bootstrap replicates when
#'   `method = "bootstrap"`.
#' @param ci_seed Seed passed to the Julia bootstrap CI route.
#' @param digits Number of digits printed by summary methods.
#' @param ... Unused.
#' @return `logLik()` returns a `"logLik"` object. `coef()` returns a named list
#'   of available point-estimate components. `confint()` returns a conventional
#'   confidence-interval matrix for stored or recomputed Julia CI payloads.
#'   `predict()` returns an in-sample data frame. Non-ordinal rows use
#'   `trait`, `unit`, and `est` columns; ordinal probability rows use `trait`,
#'   `unit`, `category`, and `prob`; ordinal class rows use `trait`, `unit`,
#'   and `est`. `fitted()` returns the in-sample fitted matrix with traits in
#'   rows and units in columns for non-ordinal rows, and an array of
#'   category probabilities or a modal-class matrix for ordinal rows.
#'   `residuals()` returns an in-sample residual matrix with the same shape as
#'   `fitted()` for non-ordinal rows and keeps masked response cells as
#'   `NA`. `simulate()` returns an `n_obs x nsim` matrix in the same trait-major
#'   cell order as `predict()` and keeps masked response cells as `NA`.
#'   `summary()` returns a list with header, coefficients, covariance, and
#'   status fields.
#' @importFrom stats coef fitted setNames
#' @name gllvmTMB_julia-methods
#' @export
logLik.gllvmTMB_julia <- function(object, ...) {
  val <- object$loglik
  attr(val, "df") <- object$df
  attr(val, "nobs") <- object$nobs
  class(val) <- "logLik"
  val
}

#' @rdname gllvmTMB_julia-methods
#' @export
print.gllvmTMB_julia <- function(x, ...) {
  cat("gllvmTMB fit (engine = 'julia', via GLLVModels.jl)\n")
  cat(sprintf(
    "  family: %s | K = %d | %d traits x %d units\n",
    paste(unique(x$family), collapse = ","),
    x$d,
    x$n_traits,
    x$n_units
  ))
  cat(sprintf(
    "  logLik = %.4f | AIC = %.2f | BIC = %.2f | converged = %s\n",
    x$loglik,
    x$aic,
    x$bic,
    x$converged
  ))
  invisible(x)
}

#' @rdname gllvmTMB_julia-methods
#' @export
coef.gllvmTMB_julia <- function(object, ...) {
  .gllvm_julia_coef_payload(object)
}

#' @rdname gllvmTMB_julia-methods
#' @param effects For `tidy()`: one of `"fixed"` (per-trait intercepts and
#'   covariate coefficients), `"ran_pars"` (per-trait shared latent standard
#'   deviations `sqrt(diag(Lambda Lambda^T))` and dispersion parameters), or
#'   `"cutpoint"` (the free ordinal cutpoints `cutpoint_2`, ...,
#'   `cutpoint_{K-1}`, named as on `engine = "tmb"`).
#' @param conf.int,conf.level For `tidy()`: Julia bridge fits carry point
#'   estimates only, so `conf.int = TRUE` is refused with a pointer to
#'   `confint(fit, method = "wald")`.
#' @export
tidy.gllvmTMB_julia <- function(
  x,
  effects = c("fixed", "ran_pars", "cutpoint"),
  conf.int = FALSE,
  conf.level = 0.95,
  ...
) {
  effects <- match.arg(effects)
  if (isTRUE(conf.int)) {
    cli::cli_abort(c(
      "{.code tidy(conf.int = TRUE)} is not available for {.code engine = \"julia\"} fits.",
      "i" = "Julia bridge fits carry point estimates; their intervals come from the Julia engine directly.",
      ">" = "Use {.code confint(fit, method = \"wald\")} on this fit, or refit with {.code engine = \"tmb\"}."
    ), class = "gllvmTMB_julia_gate")
  }
  .gllvm_julia_tidy(x, effects)
}

.gllvm_julia_tidy <- function(x, effects) {
  empty <- data.frame(
    term = character(0),
    estimate = numeric(0),
    stringsAsFactors = FALSE
  )
  p <- .gllvm_julia_n_traits(x)
  traits <- if (p > 0L) .gllvm_julia_trait_names(x, p) else character(0)
  if (identical(effects, "cutpoint")) {
    cuts <- x$cutpoints
    if (is.null(cuts)) {
      return(empty)
    }
    cuts <- as.matrix(cuts)
    if (nrow(cuts) != length(traits)) {
      return(empty)
    }
    ## Julia stores tau_1..tau_{K-1} per trait with tau_1 = 0 fixed for
    ## identifiability (the TMB engine's convention). Report only the free
    ## tau_2..tau_{K-1}, labelled exactly as tidy.gllvmTMB_multi() does.
    free <- is.finite(cuts)
    free[, 1L] <- FALSE
    idx <- which(free, arr.ind = TRUE)
    if (!nrow(idx)) {
      return(empty)
    }
    idx <- idx[order(idx[, "row"], idx[, "col"]), , drop = FALSE]
    return(data.frame(
      term = sprintf(
        "ordinal_cutpoint[%s, cutpoint_%d]",
        traits[idx[, "row"]],
        idx[, "col"]
      ),
      estimate = cuts[idx],
      stringsAsFactors = FALSE
    ))
  }
  if (identical(effects, "ran_pars")) {
    rows <- list()
    ## sd_global is the shared latent SD, sqrt(diag(Lambda Lambda^T)), as on
    ## the TMB engine. The raw Julia Sigma payload can carry a residual
    ## (Gaussian) or link-residual (e.g. pi^2/3 for logit) diagonal, so it is
    ## not used here.
    L <- x$loadings
    if (!is.null(L) && (x$d %||% 0L) > 0L) {
      L <- as.matrix(L)
      if (nrow(L) == length(traits)) {
        rows[[length(rows) + 1L]] <- data.frame(
          term = paste0("sd_global[", traits, "]"),
          estimate = sqrt(rowSums(L^2)),
          stringsAsFactors = FALSE
        )
      }
    }
    disp <- x$dispersion_public %||% x$dispersion
    disp_name <- if (!is.null(x$dispersion_public)) {
      x$dispersion_public_parameter %||% "dispersion"
    } else {
      "dispersion"
    }
    if (!is.null(disp)) {
      disp <- as.numeric(disp)
      if (length(disp) == 1L && length(traits) > 1L) {
        disp <- rep(disp, length(traits))
      }
      keep <- is.finite(disp)
      if (length(disp) == length(traits) && any(keep)) {
        rows[[length(rows) + 1L]] <- data.frame(
          term = paste0(disp_name, "[", traits[keep], "]"),
          estimate = disp[keep],
          stringsAsFactors = FALSE
        )
      }
    }
    if (!length(rows)) {
      return(empty)
    }
    out <- do.call(rbind, rows)
    rownames(out) <- NULL
    return(out)
  }

  ## effects == "fixed": per-trait intercepts (named like the TMB engine's
  ## `0 + trait` columns) followed by covariate coefficients.
  trait_col <- x$trait_col %||% "trait"
  term <- character(0)
  estimate <- numeric(0)
  status <- character(0)
  if (!is.null(x$mean_coef)) {
    mc <- as.numeric(x$mean_coef)
    nm <- names(x$mean_coef) %||% paste0("mean_coef", seq_along(mc))
    term <- nm
    estimate <- mc
    status <- as.character(x$mean_coef_status %||% rep("estimated", length(mc)))
  } else {
    intercept <- x$beta_cov %||% x$alpha
    if (!is.null(intercept)) {
      intercept <- as.numeric(intercept)
      if (length(intercept) == length(traits)) {
        keep <- is.finite(intercept)
        term <- if (any(keep)) paste0(trait_col, traits[keep]) else character(0)
        estimate <- intercept[keep]
        status <- rep("estimated", sum(keep))
      }
    }
    if (!is.null(x$gamma)) {
      g <- as.numeric(x$gamma)
      term <- c(term, names(x$gamma) %||% paste0("gamma", seq_along(g)))
      estimate <- c(estimate, g)
      status <- c(
        status,
        as.character(x$gamma_status %||% rep("estimated", length(g)))
      )
    }
  }
  if (!length(term)) {
    return(empty)
  }
  out <- data.frame(
    term = term,
    estimate = estimate,
    std.error = NA_real_,
    inference_status = "point_estimate_only_julia_bridge",
    stringsAsFactors = FALSE,
    row.names = NULL
  )
  if (any(status == "fixed")) {
    out$status <- status
  }
  out
}

#' @rdname gllvmTMB_julia-methods
#' @export
predict.gllvmTMB_julia <- function(
  object,
  newdata = NULL,
  type = c("link", "response", "prob", "class"),
  ...
) {
  type <- match.arg(type)
  if (!is.null(newdata)) {
    stop(structure(
      class = c("gllvmTMB_julia_predict_newdata", "error", "condition"),
      list(
        message = .gllvm_julia_gate_message(
          "GJL-GATE-NEWDATA-PREDICT",
          "engine = 'julia': `newdata` prediction is not routed yet; current ",
          "`predict.gllvmTMB_julia()` returns in-sample fitted values only."
        ),
        call = NULL
      )
    ))
  }
  eta <- .gllvm_julia_link_predictor(object)
  if (type == "link") {
    return(.gllvm_julia_prediction_frame(eta))
  }
  if (.gllvm_julia_is_ordinal_fit(object, nrow(eta))) {
    prob <- .gllvm_julia_ordinal_probabilities(object, eta)
    if (type %in% c("response", "prob")) {
      return(.gllvm_julia_ordinal_probability_frame(prob))
    }
    return(.gllvm_julia_prediction_frame(
      .gllvm_julia_ordinal_modal_class(prob)
    ))
  }
  if (type %in% c("prob", "class")) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-PROB-CLASS-NONORDINAL",
        "engine = 'julia': `type = \"",
        type,
        "\"` is only routed for ordinal bridge fits."
      ),
      call. = FALSE
    )
  }
  .gllvm_julia_prediction_frame(.gllvm_julia_response_predictor(object, eta))
}

#' @rdname gllvmTMB_julia-methods
#' @export
fitted.gllvmTMB_julia <- function(
  object,
  type = c("response", "link", "prob", "class"),
  ...
) {
  type <- match.arg(type)
  eta <- .gllvm_julia_link_predictor(object)
  if (type == "link") {
    return(eta)
  }
  if (.gllvm_julia_is_ordinal_fit(object, nrow(eta))) {
    prob <- .gllvm_julia_ordinal_probabilities(object, eta)
    if (type %in% c("response", "prob")) {
      return(prob)
    }
    return(.gllvm_julia_ordinal_modal_class(prob))
  }
  if (type %in% c("prob", "class")) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-PROB-CLASS-NONORDINAL",
        "engine = 'julia': `type = \"",
        type,
        "\"` is only routed for ordinal bridge fits."
      ),
      call. = FALSE
    )
  }
  .gllvm_julia_response_predictor(object, eta)
}

#' @rdname gllvmTMB_julia-methods
#' @export
residuals.gllvmTMB_julia <- function(
  object,
  type = c("response", "pearson", "simulation_rank"),
  ...
) {
  type <- match.arg(type)
  if (identical(type, "simulation_rank")) {
    return(.gllvm_julia_simulation_rank_residuals(object, ...))
  }
  y <- .gllvm_julia_training_y(object)
  p <- nrow(y)
  n <- ncol(y)
  families <- .gllvm_julia_family_vector(object, p)
  unsupported <- setdiff(unique(families), .GLLVM_JULIA_RESIDUAL_FAMILIES)
  if (length(unsupported)) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-ORDINAL-RESIDUAL",
        "engine = 'julia': response/Pearson residuals are not routed for ",
        "family '",
        paste(unsupported, collapse = ", "),
        "'. Ordinal bridge fits currently expose link-scale fitted values only."
      ),
      call. = FALSE
    )
  }
  mu <- fitted(object, type = "response")
  if (!identical(dim(mu), c(p, n))) {
    stop(
      "engine = 'julia': fitted-value dimensions do not match the retained ",
      "response payload.",
      call. = FALSE
    )
  }
  observed <- .gllvm_julia_observed_response(object, families, y)
  out <- observed - mu
  dimnames(out) <- dimnames(mu)
  mask <- .gllvm_julia_response_mask(object, p, n)
  out[!mask] <- NA_real_
  if (type == "response") {
    return(out)
  }
  var <- .gllvm_julia_residual_variance(object, families, mu)
  out <- out / sqrt(var)
  out[!mask] <- NA_real_
  out
}

# #1329: simulation-rank residuals for Julia bridge fits. Same randomized
# rank-PIT construction as the TMB engine's
# `.gllvmTMB_simulation_rank_residuals()`, built on the bridge's own
# conditional `simulate.gllvmTMB_julia()` draws, so the family coverage is
# exactly what that simulate method admits (ordinal rows are refused there).
.gllvm_julia_simulation_rank_residuals <- function(
  object,
  nsim = NULL,
  ndraws = NULL,
  seed = NULL,
  trait = NULL,
  condition_on_RE = TRUE,
  scale = c("normal", "uniform"),
  ...
) {
  scale <- match.arg(scale)
  nsim <- nsim %||% ndraws %||% 250L
  if (!is.null(seed)) {
    if (exists(".Random.seed", envir = globalenv(), inherits = FALSE)) {
      old_seed <- get(".Random.seed", envir = globalenv(), inherits = FALSE)
      on.exit(assign(".Random.seed", old_seed, envir = globalenv()), add = TRUE)
    } else {
      on.exit(suppressWarnings(rm(".Random.seed", envir = globalenv())), add = TRUE)
    }
  }
  simulations <- simulate(
    object,
    nsim = nsim,
    seed = seed,
    condition_on_RE = condition_on_RE
  )
  y <- .gllvm_julia_training_y(object)
  p <- nrow(y)
  n <- ncol(y)
  families <- .gllvm_julia_family_vector(object, p)
  ## simulate() returns counts for binomial rows, so rank the raw response
  ## (successes), not the proportion used by response/Pearson residuals.
  observed <- y
  mask <- .gllvm_julia_response_mask(object, p, n)
  traits <- rownames(y) %||% paste0("trait", seq_len(p))
  units <- colnames(y) %||% paste0("unit", seq_len(n))
  row_data <- data.frame(
    .row = seq_len(p * n),
    trait = rep(traits, times = n),
    unit = rep(units, each = p),
    family = rep(families, times = n),
    stringsAsFactors = FALSE
  )
  observed <- as.vector(observed)
  missing_response <- !as.vector(mask)
  .gllvmTMB_local_seed(seed + 1L)
  nsim <- ncol(simulations)
  nonfinite_observed <- !is.finite(observed)
  nonfinite_simulation <- !is.finite(rowSums(simulations))
  ok <- !(nonfinite_observed | nonfinite_simulation | missing_response)
  u <- rep(NA_real_, length(observed))
  residual <- rep(NA_real_, length(observed))
  if (any(ok)) {
    less <- rowSums(simulations[ok, , drop = FALSE] < observed[ok])
    ties <- rowSums(simulations[ok, , drop = FALSE] == observed[ok])
    u_ok <- (less + stats::runif(sum(ok), min = 0, max = ties + 1)) /
      (nsim + 1)
    u_ok <- .gllvmTMB_clip_unit_interval(u_ok)
    u[ok] <- u_ok
    residual[ok] <- if (identical(scale, "normal")) stats::qnorm(u_ok) else u_ok
  }
  status <- rep("ok", length(observed))
  status[missing_response] <- "missing_response"
  status[!missing_response & nonfinite_observed] <- "nonfinite_observed"
  status[!missing_response & !nonfinite_observed & nonfinite_simulation] <-
    "nonfinite_simulation"
  status[!is.finite(residual) & status == "ok"] <- "nonfinite_residual"
  out <- cbind(
    row_data,
    data.frame(
      observed = observed,
      u = u,
      residual = residual,
      status = status,
      scale = scale,
      method = "simulation_rank_residuals",
      nsim = nsim,
      seed = if (is.null(seed)) NA_integer_ else seed,
      condition_on_RE = isTRUE(condition_on_RE),
      stringsAsFactors = FALSE
    )
  )
  ## Routed gllvmTMB() fits: return rows in the input long-data order with
  ## missing-response rows dropped, as the TMB engine does (`.row` is the
  ## input row index). Direct gllvm_julia_fit() fits keep every p x n cell in
  ## simulate()'s order (trait fastest within unit), masked cells flagged.
  long_index <- object$long_index
  if (
    !is.null(long_index) &&
      all(long_index[, "trait"] >= 1L & long_index[, "trait"] <= p) &&
      all(long_index[, "unit"] >= 1L & long_index[, "unit"] <= n)
  ) {
    cell <- (long_index[, "unit"] - 1L) * p + long_index[, "trait"]
    out <- out[cell, , drop = FALSE]
    out$.row <- seq_len(nrow(out))
    ## The TMB engine drops rows with a missing response before fitting, so
    ## its residual table has no row for them; match that row set.
    out <- out[out$status != "missing_response", , drop = FALSE]
  }
  if (!is.null(trait)) {
    unknown <- setdiff(trait, traits)
    if (length(unknown)) {
      cli::cli_abort("Unknown trait name(s): {.val {unknown}}.")
    }
    out <- out[out$trait %in% trait, , drop = FALSE]
  }
  rownames(out) <- NULL
  attr(out, "residual_type") <- "simulation_rank"
  attr(out, "method") <- "simulation_rank_residuals"
  attr(out, "engine") <- "julia"
  out
}

#' @rdname gllvmTMB_julia-methods
#' @export
simulate.gllvmTMB_julia <- function(
  object,
  nsim = 1,
  seed = NULL,
  newdata = NULL,
  condition_on_RE = TRUE,
  ...
) {
  nsim_value <- suppressWarnings(as.numeric(nsim))
  if (
    length(nsim) != 1L ||
      length(nsim_value) != 1L ||
      is.na(nsim_value) ||
      !is.finite(nsim_value) ||
      nsim_value < 1L ||
      nsim_value != floor(nsim_value)
  ) {
    stop("`nsim` must be a positive integer.", call. = FALSE)
  }
  nsim <- as.integer(nsim_value)
  if (!is.null(newdata)) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-NEWDATA-SIMULATE",
        "engine = 'julia': `newdata` simulation is not routed yet; current ",
        "`simulate.gllvmTMB_julia()` draws in-sample values only."
      ),
      call. = FALSE
    )
  }
  if (!isTRUE(condition_on_RE)) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-UNCONDITIONAL-SIMULATE",
        "engine = 'julia': unconditional random-effect redraws are not routed ",
        "yet; current `simulate.gllvmTMB_julia()` is conditional on retained ",
        "score/fitted-value payloads."
      ),
      call. = FALSE
    )
  }
  .gllvmTMB_local_seed(seed)

  y <- .gllvm_julia_training_y(object)
  p <- nrow(y)
  n <- ncol(y)
  families <- .gllvm_julia_family_vector(object, p)
  unsupported <- setdiff(unique(families), .GLLVM_JULIA_SIMULATE_FAMILIES)
  if (length(unsupported)) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-ORDINAL-SIMULATE",
        "engine = 'julia': conditional simulate() is not routed for family '",
        paste(unsupported, collapse = ", "),
        "'. Current Julia bridge simulation covers admitted non-ordinal rows only."
      ),
      call. = FALSE
    )
  }

  mu <- fitted(object, type = "response")
  if (!identical(dim(mu), c(p, n))) {
    stop(
      "engine = 'julia': fitted-value dimensions do not match the retained ",
      "response payload.",
      call. = FALSE
    )
  }
  mask <- .gllvm_julia_response_mask(object, p, n)
  obs_names <- as.vector(outer(
    rownames(mu) %||% paste0("trait", seq_len(p)),
    colnames(mu) %||% paste0("unit", seq_len(n)),
    paste,
    sep = ":"
  ))
  out <- matrix(
    NA_real_,
    nrow = p * n,
    ncol = nsim,
    dimnames = list(obs_names, paste0("sim_", seq_len(nsim)))
  )
  for (j in seq_len(nsim)) {
    draw <- .gllvm_julia_simulation_draw(object, families, mu)
    draw[!mask] <- NA_real_
    out[, j] <- as.vector(draw)
  }
  out
}

#' @rdname gllvmTMB_julia-methods
#' @export
confint.gllvmTMB_julia <- function(
  object,
  parm,
  level = 0.95,
  method = c("stored", "wald", "profile", "bootstrap"),
  ci_nboot = 200L,
  ci_seed = 0L,
  ...
) {
  payload <- .gllvm_julia_ci_payload(object)
  if (missing(method)) {
    method <- if (is.null(payload) && !is.null(object$bridge_input)) {
      "wald"
    } else {
      "stored"
    }
  } else {
    method <- match.arg(method)
  }
  if (method != "stored") {
    object <- .gllvm_julia_refit_ci(
      object,
      method = method,
      level = level,
      ci_nboot = ci_nboot,
      ci_seed = ci_seed
    )
    payload <- .gllvm_julia_ci_payload(object)
  }
  if (is.null(payload)) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-NO-CI-PAYLOAD",
        "No Julia bridge CI payload is present; call `confint(..., ",
        "method = \"wald\")`, `\"profile\"`, or `\"bootstrap\"` on a current ",
        "`gllvmTMB(..., engine = \"julia\")` fit, or refit with ",
        "`gllvm_julia_fit(..., ci_method = \"wald\")` for admitted no-X ",
        "Gaussian, Poisson, Bernoulli binomial, NB2, NB1, Beta, or Gamma rows ",
        "or admitted complete-response fixed-effect-X rows."
      ),
      call. = FALSE
    )
  }
  stored_level <- unique(payload$level)
  if (
    length(stored_level) == 1L &&
      is.finite(stored_level) &&
      !isTRUE(all.equal(level, stored_level))
  ) {
    stop(
      "Julia bridge CI payload was computed at level = ",
      stored_level,
      "; `confint()` cannot recompute a different level from the stored fit.",
      call. = FALSE
    )
  }
  if (!nrow(payload)) {
    note <- object$ci_note %||% "no CI endpoints were returned"
    stop("Julia bridge CI payload has no endpoints: ", note, call. = FALSE)
  }
  if (!missing(parm)) {
    if (is.numeric(parm)) {
      bad <- parm < 1L | parm > nrow(payload) | parm != as.integer(parm)
      if (any(bad, na.rm = TRUE) || anyNA(parm)) {
        stop(
          "Out-of-range `parm` index/indices: ",
          paste(parm[is.na(bad) | bad], collapse = ", "),
          "; the CI payload has ",
          nrow(payload),
          " rows.",
          call. = FALSE
        )
      }
      payload <- payload[parm, , drop = FALSE]
    } else {
      idx <- match(parm, payload$term)
      if (anyNA(idx)) {
        stop(
          "Unknown `parm` value(s): ",
          paste(parm[is.na(idx)], collapse = ", "),
          ". Available terms: ",
          paste(payload$term, collapse = ", "),
          ".",
          call. = FALSE
        )
      }
      payload <- payload[idx, , drop = FALSE]
    }
  }
  out <- as.matrix(payload[, c("conf.low", "conf.high"), drop = FALSE])
  rownames(out) <- payload$term
  colnames(out) <- c(
    sprintf("%.1f %%", 100 * (1 - level) / 2),
    sprintf("%.1f %%", 100 * (1 + level) / 2)
  )
  attr(out, "ci_method") <- unique(payload$method)
  attr(out, "ci_status") <- unique(payload$status)
  attr(out, "ci_note") <- unique(payload$note)
  out
}

#' @rdname gllvmTMB_julia-methods
#' @export
summary.gllvmTMB_julia <- function(object, ...) {
  out <- list(
    header = list(
      engine = object$engine %||% "julia",
      family = object$family %||% NA_character_,
      families = object$families %||% object$family %||% NA_character_,
      model = object$model %||% NA_character_,
      d = object$d %||% NA_integer_,
      n_traits = object$n_traits %||% NA_integer_,
      n_units = object$n_units %||% NA_integer_,
      nobs = object$nobs %||% NA_integer_,
      df = object$df %||% NA_integer_,
      logLik = object$loglik %||% NA_real_,
      AIC = object$aic %||% NA_real_,
      BIC = object$bic %||% NA_real_,
      converged = object$converged %||% NA,
      message = object$message %||% NA_character_,
      missing_response = isTRUE(object$missing_response)
    ),
    coefficients = coef(object),
    covariance = list(
      Sigma = object$Sigma,
      correlation = object$correlation,
      communality = object$communality
    ),
    status = list(
      partial = TRUE,
      note = object$note %||% "",
      ci_status = object$ci_status %||% NULL,
      ci_method = object$ci_method %||% NULL,
      ci_level = object$ci_level %||% NULL,
      ci_note = object$ci_note %||% NULL
    )
  )
  if (!is.null(object$lv_effects)) {
    out$lv_effects <- extract_lv_effects(object, type = "trait_effect")
    if (!is.null(out$coefficients$alpha)) {
      traits <- unique(out$lv_effects$trait)
      baseline <- setNames(as.numeric(out$coefficients$alpha), traits)
      out$lv_effects$trait_intercept <- unname(baseline[out$lv_effects$trait])
    }
  }
  class(out) <- "summary.gllvmTMB_julia"
  out
}

#' @rdname gllvmTMB_julia-methods
#' @export
print.summary.gllvmTMB_julia <- function(x, digits = 3, ...) {
  h <- x$header
  cat("gllvmTMB Julia bridge summary\n")
  cat(sprintf(
    "  family: %s | model: %s | K = %d | %d traits x %d units\n",
    paste(unique(h$families), collapse = ","),
    h$model,
    h$d,
    h$n_traits,
    h$n_units
  ))
  cat(sprintf(
    "  logLik = %.4f | df = %d | nobs = %d | AIC = %.2f | BIC = %.2f\n",
    h$logLik,
    h$df,
    h$nobs,
    h$AIC,
    h$BIC
  ))
  cat(sprintf(
    "  converged = %s | missing response mask = %s\n",
    h$converged,
    h$missing_response
  ))

  co <- x$coefficients
  if (!is.null(co$alpha)) {
    cat("\nTrait intercept / mean parameter:\n")
    alpha <- data.frame(
      trait = names(co$alpha) %||% paste0("trait", seq_along(co$alpha)),
      alpha = as.numeric(co$alpha),
      row.names = NULL
    )
    alpha$alpha <- round(alpha$alpha, digits)
    print(alpha, row.names = FALSE)
  }
  if (!is.null(x$lv_effects)) {
    cat("\nInduced trait effects (loading times score coefficient; response link scale):\n")
    cols <- intersect(c("trait", "trait_intercept", "predictor", "estimate",
                        "std.error", "uncertainty_status"), names(x$lv_effects))
    tbl <- x$lv_effects[, cols, drop = FALSE]
    numeric_cols <- vapply(tbl, is.numeric, logical(1L))
    tbl[numeric_cols] <- lapply(tbl[numeric_cols], round, digits = digits)
    print(tbl, row.names = FALSE)
  }
  if (!is.null(co$loadings) && length(co$loadings) > 0L) {
    cat("\nLoadings:\n")
    .gllvm_julia_print_matrix(co$loadings, digits)
  }
  if (!is.null(co$dispersion)) {
    cat("\nDispersion (engine scale):\n")
    .gllvm_julia_print_matrix(as.matrix(co$dispersion), digits)
  }
  if (!is.null(co$dispersion_public)) {
    cat("\nDispersion (public scale):\n")
    .gllvm_julia_print_matrix(as.matrix(co$dispersion_public), digits)
    note <- x$status$note
    if (!is.null(note) && nzchar(note)) cat("  Note:", note, "\n")
  }
  if (!is.null(co$cutpoints)) {
    cat("\nOrdinal cutpoints:\n")
    .gllvm_julia_print_matrix(co$cutpoints, digits)
  }
  if (!is.null(x$covariance$correlation)) {
    cat("\nTrait correlation:\n")
    .gllvm_julia_print_matrix(x$covariance$correlation, digits)
  }
  invisible(x)
}

# ---------------------------------------------------------------------------
# engine = "julia" dispatch for the main gllvmTMB() entry point.
#
# Called from gllvmTMB() AFTER desugar_brms_sugar() + parse_multi_formula(), so
# the user grammar (latent/dep/indep/unique -> rr/diag/...) is already interpreted
# exactly as the TMB engine interprets it. We map the unconstrained-ordination
# core that GLLVModels.jl's bridge_fit currently exposes (a single reduced-rank latent
# block + per-trait intercepts, every family) and reject anything else loudly with
# a pointer to engine = "tmb" -- never a silent approximation.
# ---------------------------------------------------------------------------
.gllvmTMB_julia_dispatch <- function(
  parsed,
  data,
  trait,
  unit_internal,
  family,
  weights = NULL,
  REML = FALSE,
  Xcoef_fixed = NULL,
  ci_method = "none",
  ci_level = 0.95,
  ci_nboot = 200L,
  ci_seed = 0L,
  julia_bridge = FALSE,
  call = NULL
) {
  cs <- parsed$covstructs

  ## engine = 'julia' is reduced-rank only and cannot carry the trait-specific Psi
  ## that ordinary latent() now adds by default (unique = TRUE). Drop the
  ## AUTO-emitted residual-Psi companion for the Julia path and fit the reduced-rank
  ## latent block the bridge supports; an EXPLICIT diagonal term (indep()/unique())
  ## is not auto-flagged, so it still trips the structured-terms gate below.
  if (length(cs)) {
    is_auto_psi <- vapply(
      cs,
      function(z) {
        identical(z$kind, "diag") && isTRUE(z$extra$.auto_unique)
      },
      logical(1)
    )
    if (any(is_auto_psi)) {
      cli::cli_warn(
        c(
          "engine = 'julia' does not support the trait-specific {.field Psi} that ordinary {.fn latent} now carries by default.",
          "i" = "Fitting the reduced-rank latent block only. Use {.code engine = \"tmb\"} for the {.eq Lambda Lambda^T + Psi} decomposition, or pass {.code latent(..., unique = FALSE)} to silence this note."
        ),
        .frequency = "once",
        .frequency_id = "gllvmTMB-julia-auto-psi-dropped"
      )
      cs <- cs[!is_auto_psi]
      parsed$covstructs <- cs
    }
  }

  kinds <- if (length(cs)) {
    vapply(cs, function(z) z$kind, character(1))
  } else {
    character(0)
  }

  ## --- bounded dense-kernel source route ---------------------------------
  ## Only one fixed Gaussian kernel source is admitted here.  The parser
  ## represents kernel_latent(unique = TRUE) as a latent phylo_rr marker plus
  ## an auto-generated unique companion; retain the pair as one Julia source
  ## with B = Lambda Lambda' + Psi.  Trees, pedigrees, multiple sources, and
  ## the deprecated kernel_unique() marker remain outside this bridge slice.
  structured_source_term <- NULL
  structured_kernel_unique <- FALSE
  fam_str_pre <- tryCatch(.gllvm_julia_family(family), error = function(e) NULL)
  kernel_terms <- which(vapply(
    cs,
    function(z) identical(z$kind, "phylo_rr") &&
      !is.null(z$extra$.kernel_mode),
    logical(1)
  ))
  if (length(kernel_terms) > 0L) {
    if (
      length(cs) == 2L &&
        length(kernel_terms) == 2L &&
        identical(cs[[1L]]$extra$.kernel_mode, "latent") &&
        identical(cs[[2L]]$extra$.kernel_mode, "unique") &&
        isTRUE(cs[[2L]]$extra$.auto_unique)
    ) {
      structured_source_term <- cs[[1L]]
      structured_kernel_unique <- TRUE
    } else {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-STRUCTURED-TERMS",
          "engine = 'julia' admits exactly one kernel_latent(..., ",
          "unique = TRUE) source. The no-Psi unique = FALSE exception, ",
          "multiple kernel sources, kernel_unique(), kernel_indep(), and ",
          "kernel_dep() remain on engine = 'tmb'."
        ),
        call. = FALSE
      )
    }
    identical(fam_str_pre, "gaussian") || stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-STRUCTURED-TERMS",
        "the kernel Julia bridge cell is Gaussian-only; use engine = 'tmb' ",
        "for non-Gaussian kernel terms."
      ),
      call. = FALSE
    )
    kinds <- character(0)
  }

  ## --- capability guard: only the reduced-rank latent block (rr) is mapped ---
  unsupported <- setdiff(unique(kinds), "rr")
  if (length(unsupported) > 0) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-STRUCTURED-TERMS",
        "engine = 'julia' does not yet support covariance term(s): ",
        paste(unsupported, collapse = ", "),
        ". Use engine = 'tmb' for structured / grouped / phylo / spatial terms."
      ),
      call. = FALSE
    )
  }
  rr_terms <- cs[kinds == "rr"]
  if (length(rr_terms) > 1L) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-MULTI-RR",
        "engine = 'julia' supports a single reduced-rank latent block; found ",
        length(rr_terms),
        ". Use engine = 'tmb'."
      ),
      call. = FALSE
    )
  }
  K <- if (length(rr_terms) == 1L) {
    dval <- rr_terms[[1L]]$extra$d
    as.integer(if (is.null(dval)) 1L else dval)
  } else {
    0L
  }
  lv_idx <- gll_lv_covstruct_indices(parsed$covstructs)
  has_lv <- length(lv_idx) > 0L

  ## --- response: pivot long (trait, unit) -> a p x n matrix ---
  mf <- stats::model.frame(
    parsed$fixed,
    data = data,
    na.action = stats::na.pass
  )
  yraw <- stats::model.response(mf)
  fam_str <- .gllvm_julia_family(family)
  .gllvm_julia_check_latent_rank(K, fam_str)
  if (
    has_lv &&
      (length(fam_str) != 1L || !(fam_str %in% .GLLVM_JULIA_XLV_FAMILIES))
  ) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-XLV-FAMILY",
        "engine = 'julia' admits predictor-informed `latent(..., lv = ~ x)` ",
        "only for ordinary Gaussian, Poisson, NB2, Gamma, Beta, and binomial ",
        "logit/probit/cloglog complete-response bridge rows. Other ",
        "predictor-informed latent-score families need their own validation rows."
      ),
      call. = FALSE
    )
  }
  if (has_lv && !ci_method %in% c("none", "wald")) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-XLV-CI",
        "engine = 'julia' does not admit profile or bootstrap confidence ",
        "intervals for `latent(..., lv = ~ x)` bridge rows yet. Use ",
        "`ci_method = \"none\"` or `\"wald\"`."
      ),
      call. = FALSE
    )
  }
  cbind_trials <- NULL
  if (is.matrix(yraw) && ncol(yraw) == 2L) {
    ## #1494: the TMB engine admits mixed-family cbind() fits (column 2 used
    ## only on binomial-type rows); this bridge sums both columns into a trial
    ## count on every row, so it admits only all-binomial two-column fits.
    if (!all(fam_str %in% .GLLVM_JULIA_BINOMIAL_FAMILIES)) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-FAMILY",
          "engine = 'julia' only admits two-column cbind(successes, failures) ",
          "responses with a binomial family; the supplied response has two ",
          "columns but the family maps to '",
          paste(fam_str, collapse = ", "),
          "'. Every family must be binomial; for a mixed-family cbind() fit ",
          "use engine = 'tmb'."
        ),
        call. = FALSE
      )
    }
    ## col 1 = successes, col 2 = failures -> total trials per row = rowSums.
    cbind_trials <- rowSums(yraw)
    yraw <- yraw[, 1L]
  }
  yv <- as.numeric(yraw)
  ft <- factor(data[[trait]])
  fu <- factor(data[[unit_internal]])
  if (length(yv) != length(ft) || length(yv) != length(fu)) {
    stop(
      "engine = 'julia': response / trait / unit length mismatch.",
      call. = FALSE
    )
  }
  traits <- levels(ft)
  units <- levels(fu)
  p <- length(traits)
  n <- length(units)
  if (anyDuplicated(cbind(as.integer(ft), as.integer(fu)))) {
    stop(
      "engine = 'julia': duplicated (trait, unit) cells in the long data; ",
      "the stacked-trait matrix requires exactly one row per trait-unit.",
      call. = FALSE
    )
  }
  Y <- matrix(NA_real_, p, n, dimnames = list(traits, units))
  Y[cbind(as.integer(ft), as.integer(fu))] <- yv
  response_mask <- !is.na(Y)
  has_missing_response <- any(!response_mask)
  if (has_lv && has_missing_response) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-MASK-XLV",
        "engine = 'julia' does not route response masks with ",
        "`latent(..., lv = ~ x)` yet. Use a complete response table or ",
        "engine = 'tmb'."
      ),
      call. = FALSE
    )
  }

  ## --- fixed effects: the per-trait intercept (0 + trait) is always mapped to
  ## the bridge's internal per-trait intercept. Extra fixed-effect covariates
  ## (e.g. `env`) are mapped for admitted X families by pivoting the long
  ## design matrix into a p x n x q array X and passing it to bridge_fit. The
  ## Julia Gaussian fitter carries the full mean structure. The non-Gaussian
  ## covariate fitter already has per-trait intercepts, so R sends only the
  ## fixed-effect columns beyond the canonical `0 + trait` intercept block. ---
  Xfix <- stats::model.matrix(parsed$fixed, mf)
  trait_dummies <- paste0(trait, traits)
  extra_cols <- setdiff(colnames(Xfix), trait_dummies)
  has_only_trait_intercept <- (length(extra_cols) == 0 && ncol(Xfix) == p)
  ## The design matrix comes from a na.pass model frame and the response mask
  ## covers the response only, so an NA predictor would otherwise reach the
  ## bridge inside the p x n x q array (#1371). Same rule and wording as the
  ## native engine: rows with a missing response are dropped or masked, but a
  ## missing predictor on an observed-response row must be removed or imputed.
  if (anyNA(Xfix[!is.na(yv), , drop = FALSE])) {
    cli::cli_abort(
      c(
        "NA in the fixed-effect design matrix.",
        ">" = paste0(
          "Missing response rows are allowed and dropped before fitting; ",
          "missing predictors still need to be removed or imputed before ",
          "fitting."
        )
      ),
      class = "gllvmTMB_julia_na_fixed_effect"
    )
  }
  if (has_lv && !has_only_trait_intercept) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-X-XLV",
        "engine = 'julia' does not route fixed-effect covariates and ",
        "`latent(..., lv = ~ x)` in the same bridge fit yet. Use one mean ",
        "route at a time or engine = 'tmb'."
      ),
      call. = FALSE
    )
  }
  if (has_missing_response && !has_only_trait_intercept) {
    stop(
      .gllvm_julia_gate_message(
        "GJL-GATE-MASK-X",
        "engine = 'julia' does not yet route response masks with fixed-effect ",
        "covariates. Use a complete response table or engine = 'tmb'."
      ),
      call. = FALSE
    )
  }
  if (has_missing_response) {
    Y <- .gllvm_julia_fill_masked_response(Y, fam_str, response_mask)
  }

  Xarg <- NULL
  x_cols <- character(0)
  if (!has_only_trait_intercept) {
    x_admitted <- .gllvm_julia_x_families_admitted(julia_bridge)
    if (length(fam_str) != 1L || !(fam_str %in% x_admitted)) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-X-FAMILY",
          "engine = 'julia' maps fixed-effect covariates for ",
          paste(x_admitted, collapse = ", "),
          " complete one-part rows only; found fixed term(s): ",
          paste(
            c(
              extra_cols,
              if (ncol(Xfix) != p && length(extra_cols) == 0) {
                "(non-per-trait-intercept design)"
              }
            ),
            collapse = ", "
          ),
          ". Use engine = 'tmb' for this fixed-effect design."
        ),
        call. = FALSE
      )
    }
    if (fam_str != "gaussian" && !all(trait_dummies %in% colnames(Xfix))) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-X-DESIGN",
          "engine = 'julia' fixed-effect covariates for non-Gaussian rows ",
          "currently require the canonical `0 + trait + ...` design so the ",
          "Julia bridge can use its internal per-trait intercepts. Use ",
          "`0 + trait` or engine = 'tmb'."
        ),
        call. = FALSE
      )
    }
    ## Pivot the long (N = p*n row) design matrix into a p x n x q array. For each
    ## long row i with (trait ft[i], unit fu[i]), Xarg[ft[i], fu[i], k] = Xfix[i, k].
    ## Gaussian keeps the full model matrix. Non-Gaussian rows drop the trait
    ## dummy columns because GLLVModels.jl's covariate fitter estimates those as beta_cov.
    x_cols <- if (fam_str == "gaussian") colnames(Xfix) else extra_cols
    q <- length(x_cols)
    Xarg <- array(0, dim = c(p, n, q), dimnames = list(traits, units, x_cols))
    Xbridge <- Xfix[, x_cols, drop = FALSE]
    idx3 <- cbind(
      rep(as.integer(ft), times = q),
      rep(as.integer(fu), times = q),
      rep(seq_len(q), each = length(yv))
    )
    Xarg[idx3] <- as.numeric(Xbridge)
  }

  lv_setup <- NULL
  Xlv_arg <- NULL
  if (has_lv) {
    lv_setup <- gll_prepare_lv_predictor_setup(
      parsed = parsed,
      data = data,
      trait = trait,
      site = unit_internal,
      family_id_vec = rep(0L, nrow(data)),
      link_id_vec = rep(0L, nrow(data)),
      REML = REML
    )
    Xlv_arg <- lv_setup$X_lv_B[units, , drop = FALSE]
    rownames(Xlv_arg) <- units
    colnames(Xlv_arg) <- lv_setup$X_lv_B_names
  }

  xcoef_fixed <- .normalise_Xcoef_fixed(NULL, x_cols, REML = REML)
  coef_fixed_arg <- NULL
  if (!is.null(Xcoef_fixed)) {
    if (is.null(Xarg)) {
      cli::cli_abort(c(
        "{.arg Xcoef_fixed} for {.code engine = \"julia\"} currently requires an admitted fixed-effect covariate design.",
        "i" = "Use expanded covariate columns such as {.code traitb:x}. Per-trait intercept pinning remains on the native {.code engine = \"tmb\"} path."
      ))
    }
    xcoef_fixed <- .normalise_Xcoef_fixed(
      Xcoef_fixed,
      x_cols,
      REML = REML
    )
    coef_fixed_arg <- xcoef_fixed$status == "fixed"
  }

  ## --- binomial trials: cbind(successes, failures) totals take precedence, then
  ## per-row n_trials (weights API), else Bernoulli (N = 1). ---
  sources_arg <- NULL
  if (!is.null(structured_source_term)) {
    z <- structured_source_term
    if (!is.null(Xarg) || !is.null(Xlv_arg) || has_missing_response ||
        !is.null(weights) || isTRUE(REML) || ci_method != "none") {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-STRUCTURED-TERMS",
          "the kernel Julia bridge cell admits complete Gaussian data with ",
          "no X, X_lv, mask, weights, REML, intervals, or offsets."
        ),
        call. = FALSE
      )
    }
    ## parse_covstruct_call() rewrites the bare phylo_rr-compatible
    ## kernel term as `(0 + <kernel grouping>) | trait`: the source column
    ## therefore lives in `lhs`, while `group` is deliberately `trait`.
    lhs <- z$lhs
    grp_expr <- if (
      is.call(lhs) &&
        identical(lhs[[1L]], as.name("+")) &&
        is.numeric(lhs[[2L]]) &&
        identical(lhs[[2L]], 0)
    ) {
      lhs[[3L]]
    } else {
      NULL
    }
    grp_var <- if (is.null(grp_expr)) "" else deparse(grp_expr)
    if (length(grp_var) != 1L || !grp_var %in% names(data)) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-STRUCTURED-TERMS",
          "kernel_latent() needs a single grouping column present in `data`."
        ),
        call. = FALSE
      )
    }
    unit_first <- match(levels(fu), as.character(fu))
    grpf <- factor(data[[grp_var]][unit_first])
    Kmat <- z$extra$vcv
    if (
      !is.matrix(Kmat) || !is.numeric(Kmat) ||
        nrow(Kmat) != ncol(Kmat) || is.null(rownames(Kmat)) ||
        is.null(colnames(Kmat)) ||
        !identical(rownames(Kmat), colnames(Kmat)) ||
        any(!is.finite(Kmat))
    ) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-STRUCTURED-TERMS",
          "kernel_latent() needs one finite, square dense K with matching ",
          "row and column names."
        ),
        call. = FALSE
      )
    }
    missing_lv <- setdiff(levels(grpf), rownames(Kmat))
    if (length(missing_lv)) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-STRUCTURED-TERMS",
          "kernel K is missing grouping level(s): ",
          paste(missing_lv, collapse = ", "), "."
        ),
        call. = FALSE
      )
    }
    Kal <- Kmat[levels(grpf), levels(grpf), drop = FALSE]
    ## A kernel symmetric to rounding (e.g. `solve(solve(K))`) is symmetrised
    ## explicitly; no jitter is applied either way. The check is entry by
    ## entry on the levels in the data, scaled by max(1, max|K|). It is not
    ## isSymmetric(): that checks rows 1, 2, n - 1 and n, then the mean
    ## relative difference over the unequal entries, so when rounding leaves
    ## most entries unequal, one bad entry elsewhere in a large K can be
    ## averaged away.
    k_tol <- sqrt(.Machine$double.eps) * max(1, max(abs(Kal)))
    k_asym <- max(abs(Kal - t(Kal)))
    if (k_asym > k_tol) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-STRUCTURED-TERMS",
          "kernel K must be symmetric to rounding; no jitter is applied. ",
          "(On the grouping levels in the data, max|K - t(K)| = ",
          format(k_asym, digits = 3),
          " exceeds the rounding tolerance sqrt(.Machine$double.eps) * ",
          "max(1, max|K|) = ", format(k_tol, digits = 3), ". Pass a ",
          "symmetric kernel, for example (K + t(K)) / 2.)"
        ),
        call. = FALSE
      )
    }
    Kal <- (Kal + t(Kal)) / 2
    if (is.null(tryCatch(chol(Kal), error = function(e) NULL))) {
      stop(
        .gllvm_julia_gate_message(
          "GJL-GATE-STRUCTURED-TERMS",
          "kernel K must be positive-definite; no jitter is applied."
        ),
        call. = FALSE
      )
    }
    kd <- z$extra$d
    source_spec <- list(
      name = as.character(z$extra$.kernel_name %||% "kernel"),
      covariance = unname(Kal),
      groups = as.integer(grpf),
      mode = "latent",
      rank = as.integer(if (is.null(kd)) 1L else kd),
      unique = structured_kernel_unique,
      common = FALSE
    )
    sources_arg <- list(source_spec)
  }
  Narg <- NULL
  if (any(fam_str %in% .GLLVM_JULIA_BINOMIAL_FAMILIES)) {
    if (!is.null(cbind_trials)) {
      Narg <- matrix(1, p, n)
      Narg[cbind(as.integer(ft), as.integer(fu))] <- as.numeric(cbind_trials)
    } else if (
      !is.null(weights) && is.numeric(weights) && length(weights) == length(yv)
    ) {
      Narg <- matrix(1, p, n)
      Narg[cbind(as.integer(ft), as.integer(fu))] <- as.numeric(weights)
    } else {
      Narg <- 1L
    }
  }

  fit <- gllvm_julia_fit(
    Y,
    family = family,
    num.lv = K,
    N = Narg,
    sources = sources_arg,
    X = Xarg,
    X_lv = Xlv_arg,
    coef_fixed = coef_fixed_arg,
    mask = if (has_missing_response) response_mask else NULL,
    ci_method = ci_method,
    ci_level = ci_level,
    ci_nboot = ci_nboot,
    ci_seed = ci_seed
  )
  fit$call <- call
  fit$trait_col <- trait
  ## Input long-data row -> (trait, unit) cell, so row-wise post-fit output
  ## (simulation-rank residuals) can come back in the caller's row order.
  fit$long_index <- cbind(trait = as.integer(ft), unit = as.integer(fu))
  fit$trait_levels <- traits
  fit$unit_levels <- units
  fit$X_fix_names <- x_cols
  fit$Xcoef_fixed <- xcoef_fixed
  fit$missing_response <- has_missing_response
  if (has_lv) {
    fit$use <- fit$use %||% list()
    fit$use$lv_B <- TRUE
    fit$lv <- list(
      formula = lv_setup$formula,
      formula_no_intercept = lv_setup$formula_no_intercept,
      X_lv_B = Xlv_arg,
      X_lv_B_names = lv_setup$X_lv_B_names,
      unit_names = units,
      engine = "julia",
      uncertainty_status = if (identical(ci_method, "wald")) {
        "julia_bridge_wald_delta_method"
      } else {
        "julia_bridge_point_estimate_only_no_ci_validation"
      }
    )
  }
  if (has_missing_response) {
    fit$response_mask <- response_mask
  }
  fit
}
