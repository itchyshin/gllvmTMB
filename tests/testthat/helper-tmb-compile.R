# Compile a copied TMB fixture from its own directory.  On Windows, passing an
# absolute temporary path to `TMB::compile()` can lose path separators in the
# Rtools command line.  The DLL remains beside the fixture in either case.
#
# On Linux with GCC, fixtures are built with -fno-gnu-unique (refs #1833).
# GCC emits the static locals of inline/template code as STB_GNU_UNIQUE
# (CppAD's atomic-function registry `atomic_base<>::class_object()::list_`,
# TMB's `afunD_lgamma` and friends, and their guard variables), and glibc
# coalesces those once per process even under dyn.load()'s RTLD_LOCAL. On
# PR #1833 (R-CMD-check run 44637491417, shard 3, 10/10 attempts) the order
# test-fix-1365-free-p.R (loads gllvmTMB_va_r3) -> test-isdm-developer-fit.R
# (fixture DLL, then on.exit(dyn.unload())) -> test-va-mixed-family.R
# segfaulted with "memory not mapped" in the next VA MakeADFun. Locally the
# fault is in CppAD::atomic_base<double>::operator() under lgamma() in
# gllvmTMB_va_r3.so, after the fixture image is gone from the process maps:
# most likely a shared atomic object the fixture initialised, still pointing
# into the unloaded fixture. The flag stops GNU-unique coalescing of the
# fixture's definitions, so unloading it no longer breaks the VA DLL (same
# three files: segfault without it, 255 pass with it). The fixtures' code and
# every assertion are unchanged. The flag is added only when a compile probe
# with R's configured C++ compiler accepts it, so other toolchains build the
# fixtures exactly as before.
.tmb_fixture_isolation_flags <- function() {
  if (!identical(Sys.info()[["sysname"]], "Linux")) return("")
  cxx <- tryCatch(
    suppressWarnings(system2(file.path(R.home("bin"), "R"),
                             c("CMD", "config", "CXX"),
                             stdout = TRUE, stderr = FALSE)),
    error = function(e) character(0)
  )
  cxx <- strsplit(trimws(paste(cxx, collapse = " ")), "[[:space:]]+")[[1L]]
  if (length(cxx) == 0L || !nzchar(cxx[[1L]])) return("")
  probe <- tempfile("tmb-fixture-probe-")
  dir.create(probe)
  on.exit(unlink(probe, recursive = TRUE), add = TRUE)
  src <- file.path(probe, "probe.cpp")
  writeLines(c("inline int &gllvm_probe() { static int x = 0; return x; }",
               "int gllvm_probe_use() { return gllvm_probe(); }"), src)
  status <- tryCatch(
    suppressWarnings(system2(cxx[[1L]],
                             c(cxx[-1L], "-fno-gnu-unique", "-Werror", "-c",
                               shQuote(src), "-o",
                               shQuote(file.path(probe, "probe.o"))),
                             stdout = FALSE, stderr = FALSE)),
    error = function(e) 1L
  )
  if (!identical(as.integer(status), 0L)) return("")
  # TMB::compile(flags = ) replaces the CXXFLAGS R is configured with, so a
  # non-empty value must carry them (for example -O2, or -fsanitize=address
  # from ~/.R/Makevars) rather than silently dropping them.
  configured <- tryCatch(
    suppressWarnings(system2(file.path(R.home("bin"), "R"),
                             c("CMD", "config", "CXXFLAGS"),
                             stdout = TRUE, stderr = FALSE)),
    error = function(e) character(0)
  )
  trimws(paste(c(configured, "-fno-gnu-unique"), collapse = " "))
}

.compile_tmb_fixture <- function(cpp) {
  old_wd <- getwd()
  on.exit(setwd(old_wd), add = TRUE)
  setwd(dirname(cpp))
  TMB::compile(basename(cpp), flags = .tmb_fixture_isolation_flags())
}

# Unload a compiled fixture DLL without leaving a live ADFun behind.  Calling
# `dyn.unload()` while the test's `obj` / `tmb_obj` still holds external
# pointers prints "N external pointers will be removed" and leaves the process
# heap in a state where a later MakeADFun can segfault (shard 3/4 of the suite,
# test-va-mixed-family.R).  Free the ADFun objects first, then collect, then
# unload.
.unload_tmb_fixture <- function(dll, env = parent.frame(),
                                free = TMB::FreeADFun,
                                unload = dyn.unload) {
  freed_ok <- TRUE
  for (nm in c("obj", "tmb_obj")) {
    if (exists(nm, envir = env, inherits = FALSE)) {
      o <- get(nm, envir = env, inherits = FALSE)
      if (is.list(o) && is.environment(o$env)) {
        res <- tryCatch(free(o), error = function(e) e)
        if (inherits(res, "error")) {
          freed_ok <- FALSE
          warning("FreeADFun failed for `", nm, "`: ",
                  conditionMessage(res),
                  "; leaving the DLL loaded rather than unloading under a ",
                  "live ADFun pointer.", call. = FALSE)
        }
      }
    }
  }
  invisible(gc(verbose = FALSE))
  # Leaking a loaded DLL in a test process is safe; unloading under a live
  # ADFun external pointer is not.
  if (freed_ok) unload(dll)
  invisible(freed_ok)
}
