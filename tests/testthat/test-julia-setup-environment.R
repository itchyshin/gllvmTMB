# gllvm_julia_setup(): Linux libunwind preload check and the one resolved
# Julia environment. The unit tests below need neither Julia nor JuliaCall;
# the last test is a live end-to-end check, run only when
# GLLVMTMB_TEST_JULIA_SETUP=true.

maps_fixture <- function(paths) {
  f <- withr::local_tempfile(.local_envir = parent.frame())
  writeLines(
    c(
      "55d0c-55d0d r--p 00000000 08:02 1 /usr/lib/R/bin/exec/R",
      "7f00-7f01 rw-p 00000000 00:00 0 ",
      "7ffd-7ffe rw-p 00000000 00:00 0 [stack]",
      paste0("7f10-7f11 r-xp 00000000 08:02 2 ", paths)
    ),
    f
  )
  f
}

test_that("mapped library paths are read from a maps file", {
  f <- maps_fixture("/opt/julia-1.12.6/lib/julia/libunwind.so.8")
  libs <- .gllvm_julia_mapped_libs(f)
  expect_true("/opt/julia-1.12.6/lib/julia/libunwind.so.8" %in% libs)
  expect_true("/usr/lib/R/bin/exec/R" %in% libs)
  expect_false(any(libs == "" | libs == "[stack]"))
  expect_identical(.gllvm_julia_mapped_libs(tempfile()), character())
})

test_that("libunwind status distinguishes platform, preload and running Julia", {
  julia_unwind <- "/home/u/.julia/juliaup/julia-1.12.6/lib/julia/libunwind.so.8"
  system_unwind <- "/usr/lib/x86_64-linux-gnu/libunwind.so.8"
  expect_identical(
    .gllvm_julia_libunwind_status("Darwin", character()),
    "not_linux"
  )
  expect_identical(
    .gllvm_julia_libunwind_status("Windows", character()),
    "not_linux"
  )
  expect_identical(
    .gllvm_julia_libunwind_status("Linux", "/usr/lib/R/lib/libR.so"),
    "missing"
  )
  expect_identical(
    .gllvm_julia_libunwind_status("Linux", system_unwind),
    "missing"
  )
  expect_identical(
    .gllvm_julia_libunwind_status("Linux", julia_unwind),
    "ok"
  )
  expect_identical(
    .gllvm_julia_libunwind_status(
      "Linux",
      c(system_unwind, "/opt/julia/lib/libjulia.so.1.12")
    ),
    "julia_running"
  )
})

test_that("missing preload stops with the exact export line", {
  withr::local_options(gllvmTMB.julia_check_libunwind = NULL)
  withr::local_envvar(LD_PRELOAD = "")
  err <- expect_error(
    .gllvm_julia_check_libunwind(
      julia_home = "/opt/julia-1.12.6/bin",
      status = "missing"
    ),
    "segmentation fault"
  )
  expect_match(
    conditionMessage(err),
    "export LD_PRELOAD=/opt/julia-1.12.6/lib/julia/libunwind.so.8\n",
    fixed = TRUE
  )
  expect_match(conditionMessage(err), "cannot be set from inside R", fixed = TRUE)
  expect_match(
    conditionMessage(err),
    "options(gllvmTMB.julia_check_libunwind = FALSE)",
    fixed = TRUE
  )
})

test_that("the export line keeps an existing LD_PRELOAD and has a fallback path", {
  msg <- .gllvm_julia_libunwind_message("/opt/j/bin", preload = "/lib/other.so")
  expect_match(
    msg,
    "export LD_PRELOAD=/opt/j/lib/julia/libunwind.so.8:/lib/other.so\n",
    fixed = TRUE
  )
  msg <- .gllvm_julia_libunwind_message("", preload = "")
  expect_match(
    msg,
    "export LD_PRELOAD=<Julia's Sys.BINDIR>/../lib/julia/libunwind.so.8",
    fixed = TRUE
  )
})

test_that("the libunwind check passes, can be switched off, and asks Julia for BINDIR", {
  expect_identical(.gllvm_julia_check_libunwind(status = "ok"), "ok")
  expect_identical(.gllvm_julia_check_libunwind(status = "not_linux"), "not_linux")
  expect_identical(
    .gllvm_julia_check_libunwind(status = "julia_running"),
    "julia_running"
  )
  withr::local_options(gllvmTMB.julia_check_libunwind = FALSE)
  expect_identical(.gllvm_julia_check_libunwind(status = "missing"), "missing")

  withr::local_options(gllvmTMB.julia_check_libunwind = TRUE)
  local_mocked_bindings(
    .gllvm_julia_binary = function(julia_home = "") "/usr/local/bin/julia",
    .gllvm_julia_run = function(julia_bin, args) {
      structure("/srv/julia-1.12.6/bin", status = 0L)
    }
  )
  expect_error(
    .gllvm_julia_check_libunwind(julia_home = "", status = "missing"),
    "export LD_PRELOAD=/srv/julia-1.12.6/lib/julia/libunwind.so.8",
    fixed = TRUE
  )
})

test_that("BINDIR lookup returns empty when Julia cannot be run", {
  local_mocked_bindings(.gllvm_julia_binary = function(julia_home = "") "")
  expect_identical(.gllvm_julia_bindir(""), "")
  local_mocked_bindings(
    .gllvm_julia_binary = function(julia_home = "") "/usr/bin/julia",
    .gllvm_julia_run = function(julia_bin, args) structure("boom", status = 1L)
  )
  expect_identical(.gllvm_julia_bindir(""), "")
  expect_identical(.gllvm_julia_bindir("/given/bin"), "/given/bin")
})

test_that("the managed environment path is stable and keyed on the checkout", {
  withr::local_envvar(R_USER_CACHE_DIR = withr::local_tempdir())
  a1 <- .gllvm_julia_env_dir("/x/GLLVModels.jl", "/usr/bin/julia")
  a2 <- .gllvm_julia_env_dir("/x/GLLVModels.jl", "/usr/bin/julia")
  b <- .gllvm_julia_env_dir("/y/GLLVModels.jl", "/usr/bin/julia")
  d <- .gllvm_julia_env_dir("/x/GLLVModels.jl", "/opt/julia/bin/julia")
  expect_identical(a1, a2)
  expect_false(identical(a1, b))
  expect_false(identical(a1, d))
  v1 <- .gllvm_julia_env_dir("/x/GLLVModels.jl", "/usr/bin/julia", "1.12.6")
  v2 <- .gllvm_julia_env_dir("/x/GLLVModels.jl", "/usr/bin/julia", "1.13.5")
  expect_false(identical(v1, v2))
  expect_match(a1, "julia-env", fixed = TRUE)
})

test_that("the environment is rebuilt only when missing or older than the checkout", {
  env <- withr::local_tempdir()
  chk <- withr::local_tempdir()
  writeLines("name = \"GLLVModels\"", file.path(chk, "Project.toml"))
  expect_true(.gllvm_julia_env_stale(env, chk))
  # A manifest alone is not a complete build.
  writeLines("# manifest", file.path(env, "Manifest.toml"))
  expect_true(.gllvm_julia_env_stale(env, chk))
  marker <- .gllvm_julia_env_marker(env)
  writeLines("complete", marker)
  Sys.setFileTime(file.path(chk, "Project.toml"), Sys.time() - 3600)
  # An old manifest that Pkg left untouched does not force another build.
  Sys.setFileTime(file.path(env, "Manifest.toml"), Sys.time() - 7200)
  Sys.setFileTime(marker, Sys.time())
  expect_false(.gllvm_julia_env_stale(env, chk))
  Sys.setFileTime(file.path(chk, "Project.toml"), Sys.time() + 60)
  expect_true(.gllvm_julia_env_stale(env, chk))
})

test_that("building the environment adds GLLVModels, RCall and Suppressor", {
  calls <- list()
  local_mocked_bindings(
    .gllvm_julia_run = function(julia_bin, args) {
      calls[[length(calls) + 1L]] <<- list(bin = julia_bin, args = args)
      structure(character(), status = 0L)
    }
  )
  env <- file.path(withr::local_tempdir(), "env")
  expect_message(
    .gllvm_julia_env_build(env, "/x/GLLVModels.jl", "/usr/bin/julia"),
    "building the Julia environment"
  )
  expect_true(dir.exists(env))
  expect_length(calls, 1L)
  args <- paste(calls[[1]]$args, collapse = " ")
  expect_identical(calls[[1]]$bin, "/usr/bin/julia")
  expect_match(args, "--project=", fixed = TRUE)
  expect_match(args, "Pkg.develop(path = ARGS[1])", fixed = TRUE)
  expect_match(args, "\"RCall\", \"Suppressor\"", fixed = TRUE)
  expect_match(args, "GLLVModels.jl", fixed = TRUE)
})

test_that("a failed build or a missing Julia binary stops with a clear message", {
  local_mocked_bindings(
    .gllvm_julia_run = function(julia_bin, args) {
      structure(c("ERROR: Unsatisfiable requirements"), status = 1L)
    }
  )
  env <- file.path(withr::local_tempdir(), "env")
  expect_error(
    suppressMessages(.gllvm_julia_env_build(env, "/x", "/usr/bin/julia")),
    "Unsatisfiable requirements"
  )
  expect_error(
    .gllvm_julia_env_build(env, "/x", ""),
    "julia_home"
  )
})

test_that("a failed build shows the first Julia error and keeps the whole log", {
  output <- c(
    "   Resolving package versions...",
    "ERROR: failed to unpack the registry",
    "Stacktrace:",
    sprintf(" [%d] frame", 1:40)
  )
  local_mocked_bindings(
    .gllvm_julia_run = function(julia_bin, args) structure(output, status = 1L)
  )
  env <- file.path(withr::local_tempdir(), "env")
  msg <- conditionMessage(expect_error(
    suppressMessages(.gllvm_julia_env_build(env, "/x", "/usr/bin/julia"))
  ))
  expect_match(msg, "ERROR: failed to unpack the registry", fixed = TRUE)
  expect_no_match(msg, "Resolving package versions", fixed = TRUE)
  log_file <- file.path(env, "gllvmTMB-build.log")
  expect_match(msg, log_file, fixed = TRUE)
  expect_identical(readLines(log_file), output)

  ## If the log cannot be written, the Julia error is still shown.
  log_dir <- file.path(withr::local_tempdir(), "env")
  dir.create(file.path(log_dir, "gllvmTMB-build.log"), recursive = TRUE)
  msg <- conditionMessage(expect_error(
    suppressMessages(.gllvm_julia_env_build(log_dir, "/x", "/usr/bin/julia"))
  ))
  expect_match(msg, "ERROR: failed to unpack the registry", fixed = TRUE)
  expect_no_match(msg, "full Julia output", fixed = TRUE)

  ## Without an ERROR line the end of the output is shown.
  output <- sprintf("line %d", 1:40)
  msg <- conditionMessage(expect_error(
    suppressMessages(.gllvm_julia_env_build(env, "/x", "/usr/bin/julia"))
  ))
  expect_match(msg, "line 40", fixed = TRUE)
  expect_no_match(msg, "line 20\n", fixed = TRUE)
})

test_that("the Julia child does not see folders with a system libzstd (Linux)", {
  skip_on_os("windows")
  zstd <- withr::local_tempdir()
  other <- withr::local_tempdir()
  file.create(file.path(zstd, "libzstd.so.1"))
  both <- paste(other, zstd, sep = ":")
  ## A stand-in for Julia that prints the variable it was given.
  fake <- file.path(withr::local_tempdir(), "julia")
  writeLines(c("#!/bin/sh", "echo \"LD=${LD_LIBRARY_PATH-unset}\""), fake)
  Sys.chmod(fake, "755")
  child <- function(...) as.character(.gllvm_julia_run(fake, "--version", ...))

  withr::local_envvar(LD_LIBRARY_PATH = both)
  expect_identical(child(sysname = "Linux"), paste0("LD=", other))
  expect_identical(Sys.getenv("LD_LIBRARY_PATH"), both)
  expect_error(.gllvm_julia_run(stop("no path"), "x", sysname = "Linux"), "no path")
  expect_identical(Sys.getenv("LD_LIBRARY_PATH"), both)

  ## Other systems keep the variable, and an unset one stays unset.
  seen <- NULL
  local_mocked_bindings(
    .gllvm_julia_child_ld_path = function(value) {
      seen <<- value
      value
    }
  )
  for (os in c("Darwin", "Windows")) child(sysname = os)
  expect_null(seen)
  withr::local_envvar(LD_LIBRARY_PATH = NA)
  child(sysname = "Linux")
  expect_null(seen)
  expect_identical(Sys.getenv("LD_LIBRARY_PATH", NA), NA_character_)
})

test_that("a user-supplied julia_project is used as is; otherwise the managed one", {
  built <- 0L
  local_mocked_bindings(
    .gllvm_julia_env_build = function(env_dir, jl_path, julia_bin) {
      built <<- built + 1L
      invisible(env_dir)
    },
    .gllvm_julia_binary = function(julia_home = "") "/usr/bin/julia",
    .gllvm_julia_version = function(julia_bin) "1.12.6"
  )
  expect_identical(
    .gllvm_julia_resolve_project("/my/env", "/x/GLLVModels.jl", ""),
    "/my/env"
  )
  expect_identical(built, 0L)
  withr::local_envvar(R_USER_CACHE_DIR = withr::local_tempdir())
  managed <- .gllvm_julia_resolve_project("", "/x/GLLVModels.jl", "")
  expect_identical(built, 1L)
  expect_identical(
    managed,
    .gllvm_julia_env_dir("/x/GLLVModels.jl", "/usr/bin/julia", "1.12.6")
  )
})

test_that("the Julia version is read from julia --version", {
  local_mocked_bindings(
    .gllvm_julia_run = function(julia_bin, args) {
      expect_identical(args, "--version")
      structure(c("a juliaup notice", "julia version 1.12.6"), status = 0L)
    }
  )
  expect_identical(.gllvm_julia_version("/usr/bin/julia"), "1.12.6")
  expect_identical(.gllvm_julia_version(""), "")
  local_mocked_bindings(
    .gllvm_julia_run = function(julia_bin, args) stop("cannot run")
  )
  expect_identical(.gllvm_julia_version("/usr/bin/julia"), "")
})

test_that("a build that fails after writing a manifest is retried, then reused", {
  withr::local_envvar(R_USER_CACHE_DIR = withr::local_tempdir())
  chk <- withr::local_tempdir()
  project <- file.path(chk, "Project.toml")
  writeLines("name = \"GLLVModels\"", project)
  Sys.setFileTime(project, Sys.time() - 3600)
  builds <- 0L
  build_status <- 1L
  local_mocked_bindings(
    .gllvm_julia_binary = function(julia_home = "") "/usr/bin/julia",
    .gllvm_julia_version = function(julia_bin) "1.12.6",
    .gllvm_julia_run = function(julia_bin, args) {
      builds <<- builds + 1L
      env <- .gllvm_julia_env_dir(chk, "/usr/bin/julia", "1.12.6")
      writeLines("# manifest", file.path(env, "Manifest.toml"))
      structure("ERROR: Pkg.add failed", status = build_status)
    }
  )
  resolve <- function() suppressMessages(.gllvm_julia_resolve_project("", chk, ""))
  expect_error(resolve(), "Pkg.add failed")
  expect_error(resolve(), "Pkg.add failed")
  expect_identical(builds, 2L)
  build_status <- 0L
  env <- resolve()
  expect_identical(builds, 3L)
  expect_identical(resolve(), env)
  expect_identical(builds, 3L)

  # A failed rebuild of a once complete environment is retried too.
  Sys.setFileTime(project, Sys.time() + 60)
  build_status <- 1L
  expect_error(resolve(), "Pkg.add failed")
  Sys.setFileTime(project, Sys.time() - 3600)
  build_status <- 0L
  resolve()
  expect_identical(builds, 5L)
})

test_that("setup checks the preload before Julia starts and starts Julia in the environment", {
  skip_if_not_installed("JuliaCall")
  withr::local_envvar(JULIA_PROJECT = "/previous")
  old_ready <- .gllvm_jl_env$ready
  .gllvm_jl_env$ready <- FALSE
  withr::defer(.gllvm_jl_env$ready <- old_ready)
  started <- FALSE
  local_mocked_bindings(
    .gllvm_julia_check_libunwind = function(julia_home = "", status = NULL) {
      stop("preload missing (mock)", call. = FALSE)
    }
  )
  local_mocked_bindings(
    julia_setup = function(...) started <<- TRUE,
    .package = "JuliaCall"
  )
  expect_error(gllvm_julia_setup(jl_path = "/x"), "preload missing")
  expect_false(started)

  seen <- list()
  local_mocked_bindings(
    .gllvm_julia_check_libunwind = function(julia_home = "", status = NULL) {
      invisible("ok")
    },
    .gllvm_julia_resolve_project = function(julia_project, jl_path, julia_home) {
      "/managed/env"
    }
  )
  local_mocked_bindings(
    julia_setup = function(...) {
      seen$project_at_start <<- Sys.getenv("JULIA_PROJECT")
      invisible(NULL)
    },
    julia_command = function(cmd) {
      seen$cmd <<- cmd
      invisible(NULL)
    },
    .package = "JuliaCall"
  )
  expect_true(gllvm_julia_setup(jl_path = "/x"))
  .gllvm_jl_env$ready <- FALSE
  expect_identical(seen$project_at_start, "/managed/env")
  expect_match(seen$cmd, 'Pkg.activate("/managed/env")', fixed = TRUE)
  expect_identical(Sys.getenv("JULIA_PROJECT"), "/previous")
})

test_that("live: setup builds one environment and a Gaussian bridge fit runs", {
  skip_if_not(
    identical(Sys.getenv("GLLVMTMB_TEST_JULIA_SETUP"), "true"),
    "Set GLLVMTMB_TEST_JULIA_SETUP=true (and GLLVMODELS_JL_PATH) to run."
  )
  skip_if_not_installed("JuliaCall")
  skip_if(!nzchar(.gllvm_julia_project_path()), "GLLVModels.jl path not set.")
  status <- .gllvm_julia_libunwind_status()
  expect_true(status %in% c("ok", "not_linux", "julia_running"))
  expect_true(gllvm_julia_setup())
  project <- JuliaCall::julia_eval("Base.active_project()")
  if (!nzchar(getOption("gllvmTMB.julia_project", ""))) {
    expect_match(project, "julia-env", fixed = TRUE)
  }
  expect_true(JuliaCall::julia_eval("Base.find_package(\"RCall\") !== nothing"))
  set.seed(20261221)
  y <- matrix(stats::rnorm(5 * 60), nrow = 5)
  fit <- gllvm_julia_fit(y, family = "gaussian", num.lv = 1)
  expect_true(is.finite(fit$loglik))
})
