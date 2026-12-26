## Design 86 Gate-1 EVA prototype.  This is deliberately unexported and
## separate from the shipped Laplace template and fitting API.

.eva_gate1_file <- function(path = NULL) {
  if (!is.null(path)) return(normalizePath(path, mustWork = TRUE))
  root <- normalizePath(getwd(), mustWork = TRUE)
  repeat {
    candidate <- file.path(root, "docs", "design", "86-eva-gate1-parameters.json")
    if (file.exists(candidate)) return(normalizePath(candidate, mustWork = TRUE))
    parent <- dirname(root)
    if (identical(parent, root)) break
    root <- parent
  }
  ## Installed-package fallback. The walk above only finds the file inside a
  ## source checkout, because `docs/` is excluded from the build
  ## (.Rbuildignore). Under `R CMD check` the tests run from a temp directory
  ## against the INSTALLED package, so the walk ran to the filesystem root and
  ## stopped -- surfacing as 7 test failures and the check's only ERROR, while
  ## `devtools::load_all()` stayed green. A copy of the same 3.3 KB fixture is
  ## shipped in inst/extdata/ so the gate tests run from an installed package
  ## too, rather than being skipped.
  installed <- system.file(
    "extdata", "86-eva-gate1-parameters.json",
    package = "gllvmTMB"
  )
  if (nzchar(installed) && file.exists(installed)) {
    return(normalizePath(installed, mustWork = TRUE))
  }
  stop("Cannot find the EVA parameter fixture.", call. = FALSE)
}

.eva_read_gate1_parameters <- function(path = NULL) {
  if (!requireNamespace("jsonlite", quietly = TRUE)) {
    stop("The EVA prototype requires jsonlite to read its frozen fixture.", call. = FALSE)
  }
  x <- jsonlite::fromJSON(.eva_gate1_file(path), simplifyVector = FALSE)
  if (!identical(x$status, "FROZEN_GATE1_ONLY") || !identical(x$schema_version, "1.0.0")) {
    stop("The EVA fixture has an unsupported schema or status.", call. = FALSE)
  }
  x
}

.eva_finite <- function(x) is.numeric(x) && all(is.finite(x))

.eva_positive_integer <- function(x) {
  length(x) == 1L && is.null(dim(x)) && .eva_finite(x) &&
    x >= 1 && x <= .Machine$integer.max && x == trunc(x)
}

.eva_theta_length <- function(T, q) {
  if (!.eva_positive_integer(T) || !.eva_positive_integer(q) || q > T) {
    cli::cli_abort(c(
      "T and q must be positive integers with q <= T.",
      ">" = "Set T to the trait count and choose one rank q from 1 through T."
    ))
  }
  # Use double arithmetic even when the packed length fits in an integer.
  n <- q * (T - (q - 1) / 2)
  if (n > .Machine$integer.max) {
    cli::cli_abort(c(
      "The theta_rr length exceeds the integer limit.",
      ">" = "Reduce T or q before packing the loadings."
    ))
  }
  as.integer(n)
}

.eva_check_theta <- function(theta_rr, T, q) {
  n <- .eva_theta_length(T, q)
  if (length(theta_rr) != n || !is.null(dim(theta_rr)) || !.eva_finite(theta_rr)) {
    cli::cli_abort(c(
      "theta_rr must be a finite numeric vector of length {n}.",
      ">" = "Supply the q diagonal entries first, then the entries below them by column."
    ))
  }
}

.eva_unpack_theta <- function(theta_rr, T, q) {
  .eva_check_theta(theta_rr, T, q)
  Lambda <- matrix(0, T, q)
  Lambda[cbind(seq_len(q), seq_len(q))] <- theta_rr[seq_len(q)]
  cursor <- q + 1L
  for (j in seq_len(q)) {
    if (j < T) {
      rows <- seq.int(j + 1L, T)
      Lambda[rows, j] <- theta_rr[cursor:(cursor + length(rows) - 1L)]
      cursor <- cursor + length(rows)
    }
  }
  Lambda
}

.eva_fixture <- function(name = c("bernoulli", "bernoulli_q2", "gaussian", "d3_marginal_probe"), path = NULL) {
  name <- match.arg(name)
  x <- .eva_read_gate1_parameters(path)$gate1[[name]]
  N <- as.integer(x$N); T <- as.integer(x$T); q <- as.integer(x$q)
  if (N < 1L || T < 1L || q < 1L || q > T) stop("Invalid frozen fixture dimensions.", call. = FALSE)
  ans <- list(
    y = as.numeric(unlist(x$y, use.names = FALSE)),
    X = matrix(as.numeric(unlist(x$X, use.names = FALSE)), nrow = N * T, byrow = TRUE),
    unit_id = as.integer(unlist(x$unit_id, use.names = FALSE)),
    trait_id = as.integer(unlist(x$trait_id, use.names = FALSE)),
    N = N, T = T, q = q,
    beta = as.numeric(unlist(x$beta, use.names = FALSE)),
    theta_rr = as.numeric(unlist(x$theta_rr, use.names = FALSE)),
    a = matrix(as.numeric(unlist(x$a, use.names = FALSE)), nrow = N, byrow = TRUE),
    log_A_diag = matrix(as.numeric(unlist(x$log_A_diag, use.names = FALSE)), nrow = N, byrow = TRUE),
    A_off = matrix(as.numeric(unlist(x$A_off, use.names = FALSE)), nrow = N,
                   ncol = q * (q - 1L) / 2L),
    gaussian_sd = if (is.null(x$gaussian_sd)) 1 else as.numeric(x$gaussian_sd)
  )
  if (length(ans$y) != N * T || nrow(ans$X) != N * T || length(ans$unit_id) != N * T ||
      length(ans$trait_id) != N * T || ncol(ans$X) != length(ans$beta) ||
      length(ans$theta_rr) != .eva_theta_length(T, q) || ncol(ans$a) != q ||
      ncol(ans$log_A_diag) != q || any(ans$unit_id < 0L | ans$unit_id >= N) ||
      any(ans$trait_id < 0L | ans$trait_id >= T)) {
    stop("Frozen fixture fields are inconsistent.", call. = FALSE)
  }
  ans
}

.eva_find_source <- function(source = NULL) {
  if (!is.null(source)) return(normalizePath(source, mustWork = TRUE))
  root <- normalizePath(getwd(), mustWork = TRUE)
  repeat {
    candidate <- file.path(root, "inst", "tmb", "gllvmTMB_eva.cpp")
    if (file.exists(candidate)) return(normalizePath(candidate, mustWork = TRUE))
    parent <- dirname(root)
    if (identical(parent, root)) break
    root <- parent
  }
  ## Installed-package fallback -- the same defect as `.eva_gate1_file()` above,
  ## and found only because fixing that one let R CMD check reach this call.
  ## On install the contents of inst/ move up to the package root, so
  ## "inst/tmb/gllvmTMB_eva.cpp" does not exist in an installed package; the
  ## file is at system.file("tmb", ...). Only the compiled objects are excluded
  ## from the build (.Rbuildignore "^inst/tmb/.*\\.(o|so|dll|dylib)$"), so the
  ## source itself does ship.
  installed <- system.file("tmb", "gllvmTMB_eva.cpp", package = "gllvmTMB")
  if (nzchar(installed) && file.exists(installed)) {
    return(normalizePath(installed, mustWork = TRUE))
  }
  stop("Cannot find inst/tmb/gllvmTMB_eva.cpp.", call. = FALSE)
}

.eva_check_design <- function(x, rows) {
  if (!is.matrix(x$X) || !.eva_finite(x$X) || nrow(x$X) != rows ||
      !.eva_finite(x$beta) || !is.null(dim(x$beta)) || ncol(x$X) != length(x$beta) ||
      !.eva_finite(x$y) || !is.null(dim(x$y)) || length(x$y) != rows) {
    cli::cli_abort(c(
      "The dimensions or values of y, X and beta are invalid.",
      ">" = "Supply finite numeric vectors y and beta and a finite matrix X with {rows} rows and one column per coefficient."
    ))
  }
}

.eva_check_index <- function(x, name, size, zero_based = FALSE) {
  if (!.eva_finite(x) || any(x != trunc(x)) ||
      !(all(x >= 0 & x < size) || (!zero_based && all(x >= 1 & x <= size)))) {
    base <- if (zero_based) "starting at zero" else "starting at zero or one"
    cli::cli_abort(c(
      "{name} must contain finite integer indices.",
      ">" = "Use consecutive indices for {size} levels, {base}."
    ))
  }
}

.eva_validate_fixture <- function(x, family) {
  if (!is.list(x) || !identical(sort(names(x)), sort(c(
    "y", "X", "unit_id", "trait_id", "N", "T", "q", "beta", "theta_rr",
    "a", "log_A_diag", "A_off", "gaussian_sd"
  )))) {
    cli::cli_abort(c(
      "Fixture has unsupported fields.",
      ">" = "Start with a complete fixture from .eva_fixture()."
    ))
  }
  if (length(family) != 1L || !is.null(dim(family)) || !.eva_finite(family) ||
      !family %in% 0:1) {
    cli::cli_abort(c(
      "Invalid Gate-1 family code.",
      ">" = "Use 0 for Gaussian or 1 for Bernoulli."
    ))
  }
  .eva_check_theta(x$theta_rr, x$T, x$q)
  if (!.eva_positive_integer(x$N)) {
    cli::cli_abort(c("Invalid fixture N.", ">" = "Set N to the positive integer unit count."))
  }
  rows <- as.double(x$N) * x$T
  .eva_check_design(x, rows)
  .eva_check_index(x$unit_id, "unit_id", x$N, TRUE)
  .eva_check_index(x$trait_id, "trait_id", x$T, TRUE)
  if (length(x$unit_id) != rows || length(x$trait_id) != rows ||
      anyDuplicated(as.double(x$unit_id) * x$T + x$trait_id)) {
    cli::cli_abort(c(
      "Fixture is not a complete Gate-1 design.",
      ">" = "Provide one unit_id and trait_id per row, with each pair occurring once."
    ))
  }
  for (field in c("a", "log_A_diag", "A_off")) {
    cols <- if (field == "A_off") x$q * (x$q - 1) / 2 else x$q
    m <- x[[field]]
    if (!is.matrix(m) || !.eva_finite(m) || nrow(m) != x$N || ncol(m) != cols) {
      cli::cli_abort(c(
        "Invalid fixture matrix {field}.",
        ">" = "Supply a finite numeric matrix with {x$N} rows and {cols} columns."
      ))
    }
  }
  if (family == 1L && any(!x$y %in% 0:1)) {
    cli::cli_abort(c(
      "Bernoulli Gate-1 fixtures require binary responses.",
      ">" = "Code each response y as 0 or 1."
    ))
  }
  if (length(x$gaussian_sd) != 1L || !.eva_finite(x$gaussian_sd) ||
      (family == 0L && x$gaussian_sd <= 0)) {
    cli::cli_abort(c(
      "Invalid fixture gaussian_sd.",
      ">" = "Supply one finite standard deviation, positive for Gaussian data."
    ))
  }
  invisible(x)
}

.eva_load_dll <- function(source = NULL, rebuild = FALSE, compile_flags = "-O2") {
  if (!requireNamespace("TMB", quietly = TRUE)) stop("TMB is required.", call. = FALSE)
  source <- .eva_find_source(source)
  stamp <- unname(tools::md5sum(source))
  build_dir <- file.path(tempdir(), paste0("gllvmTMB-eva-", stamp))
  cpp <- file.path(build_dir, "gllvmTMB_eva.cpp")
  if (!dir.exists(build_dir)) dir.create(build_dir, recursive = TRUE)
  if (!file.exists(cpp) || isTRUE(rebuild)) {
    if (!file.copy(source, cpp, overwrite = TRUE)) {
      stop("Failed to copy the EVA TMB source into its temporary build directory.",
           call. = FALSE)
    }
  }
  dll <- TMB::dynlib(tools::file_path_sans_ext(cpp))
  ## The build directory is the source checksum, so a loaded copy from
  ## this path is already the current template. dyn.unload while an
  ## earlier ADFun still holds an external pointer frees those pointers
  ## and the next MakeADFun segfaults (the #1803 / #1813 failure, on this
  ## loader: #1815). rebuild=TRUE still compiles when this DLL is not
  ## loaded. A loaded library from a different source build cannot be
  ## swapped in: unloading it is the crash, and two copies cannot share
  ## the DLL name.
  loaded_info <- getLoadedDLLs()[["gllvmTMB_eva"]]
  if (!is.null(loaded_info)) {
    loaded_path <- loaded_info[["path"]]
    same_build <- nzchar(loaded_path) && identical(
      normalizePath(loaded_path, mustWork = FALSE),
      normalizePath(dll, mustWork = FALSE)
    )
    if (!same_build) {
      stop(
        "gllvmTMB_eva is already loaded from a different build. Restart R before rebuilding it.",
        call. = FALSE
      )
    }
    return(list(DLL = "gllvmTMB_eva", source = source, checksum = stamp))
  }
  if (!file.exists(dll) || isTRUE(rebuild)) {
    old <- getwd()
    on.exit(setwd(old), add = TRUE)
    setwd(build_dir)
    status <- TMB::compile(basename(cpp), flags = compile_flags)
    if (!identical(status, 0L) || !file.exists(dll)) {
      stop("EVA prototype compilation failed.", call. = FALSE)
    }
  }
  dyn.load(dll)
  list(DLL = "gllvmTMB_eva", source = source, checksum = stamp)
}

.eva_source_commit <- function(source) {
  root <- dirname(dirname(dirname(normalizePath(source, mustWork = TRUE))))
  relative <- file.path("inst", "tmb", basename(source))
  tracked <- tryCatch(system2("git", c("-C", root, "ls-files", "--error-unmatch", relative),
                              stdout = FALSE, stderr = FALSE), error = function(e) 1L)
  clean <- tryCatch(system2("git", c("-C", root, "diff", "--quiet", "HEAD", "--", relative),
                            stdout = FALSE, stderr = FALSE), error = function(e) 1L)
  if (!identical(tracked, 0L) || !identical(clean, 0L)) return(NA_character_)
  out <- tryCatch(system2("git", c("-C", root, "rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE),
                  error = function(e) character())
  if (length(out) == 1L && grepl("^[0-9a-f]{40}$", out)) out else NA_character_
}

.eva_make_objective <- function(fixture = c("bernoulli", "bernoulli_q2", "gaussian", "d3_marginal_probe"),
                                path = NULL, source = NULL, rebuild = FALSE, silent = TRUE) {
  fixture <- match.arg(fixture)
  x <- .eva_fixture(fixture, path)
  dll <- .eva_load_dll(source, rebuild)
  family <- if (identical(fixture, "gaussian")) 0L else 1L
  .eva_validate_fixture(x, family)
  obj <- TMB::MakeADFun(
    data = c(x[c("y", "X", "unit_id", "trait_id", "N", "T", "q", "gaussian_sd")],
             family = family, n_trials = list(rep(1, length(x$y)))),
    parameters = x[c("beta", "theta_rr", "a", "log_A_diag", "A_off")],
    random = NULL, DLL = dll$DLL, silent = silent
  )
  attr(obj, "eva_fixture") <- x
  attr(obj, "eva_dll") <- dll
  attr(obj, "eva_provenance") <- list(
    research_only = TRUE,
    objective_type = "EVA_TAYLOR2",
    family = if (family == 0L) "gaussian_test_only" else "bernoulli_logit",
    link = if (family == 0L) "identity" else "logit",
    unique = FALSE,
    q = x$q,
    realised_z = mean(x$y == 0),
    parameter_file_sha256 = unname(tools::sha256sum(.eva_gate1_file(path))),
    source_commit = .eva_source_commit(dll$source)
  )
  obj
}

.eva_evaluate <- function(objective, par = objective$par, gradient = FALSE) {
  if (!is.numeric(par) || length(par) != length(objective$par) || any(!is.finite(par))) {
    stop("EVA evaluation received non-finite or malformed coordinates.", call. = FALSE)
  }
  rho <- par[names(par) == "log_A_diag"]
  if (any(rho < -700 | rho > 700)) {
    stop("EVA evaluation rejected a log-Cholesky diagonal outside the finite exponential domain.", call. = FALSE)
  }
  value <- objective$fn(par)
  if (!is.finite(value)) stop("EVA evaluation produced a non-finite objective.", call. = FALSE)
  if (!isTRUE(gradient)) return(value)
  gr <- objective$gr(par)
  if (any(!is.finite(gr))) stop("EVA evaluation produced a non-finite gradient.", call. = FALSE)
  list(value = value, gradient = gr)
}

## Design 86 data-accepting fitting path (Curie). This is the EVA analogue of
## .va_r3_validate_data() / .va_r3_default_parameters() / .va_r3_make_objective()
## / .va_r3_fit() in R/va-r3-proto.R: it lets EVA construct and optimise an
## objective from caller-supplied data, instead of only evaluating a frozen
## Gate-1 fixture by name at a single fixed coordinate. It reuses
## .va_r3_normalise_index() (index normalisation is identical for both
## engines) exactly as this file already reuses .va_r3_gh_rule() in
## .eva_aghq_marginal_q1() above.

.eva_family <- function(family) {
  choices <- c("binomial", "poisson", "gaussian_anchor")
  if (!is.character(family) || length(family) != 1L || !is.null(dim(family)) ||
      is.na(family) || is.na(pmatch(family, choices))) {
    cli::cli_abort(c(
      "Invalid EVA family.",
      ">" = "Choose one of binomial, poisson or gaussian_anchor."
    ))
  }
  match.arg(family, choices)
}

.eva_validate_data <- function(y, n_trials, X, unit_id, trait_id, q,
                               N = NULL, T = NULL,
                               family = c("binomial", "poisson", "gaussian_anchor"),
                               link = switch(family[1L],
                                 gaussian_anchor = "identity",
                                 poisson = "log",
                                 "logit"),
                               unique = FALSE, gaussian_sd = 1) {
  family <- if (missing(family)) "binomial" else .eva_family(family)
  if (!.eva_positive_integer(q) || q > 6L) {
    cli::cli_abort(c("q must be one integer in 1..6.", ">" = "Choose a rank from 1 to 6."))
  }
  q <- as.integer(q)
  if (!.eva_finite(y) || !.eva_finite(n_trials) || !length(y)) {
    cli::cli_abort(c(
      "y and n_trials must be finite numeric values.",
      ">" = "Supply one response and trial count per row, using 1 for non-binomial trials."
    ))
  }
  if (!is.matrix(X) || !.eva_finite(X) || nrow(X) != length(y) || ncol(X) < 1L) {
    cli::cli_abort(c(
      "X must be a finite numeric matrix with one row per response and at least one column.",
      ">" = "Check the predictors for missing values and align the rows with y."
    ))
  }
  if (length(unit_id) != length(y) || length(trait_id) != length(y) ||
      length(n_trials) != length(y)) {
    cli::cli_abort(c(
      "y, n_trials, unit_id, trait_id, and the rows of X must have equal length.",
      ">" = "Supply one trial count and one pair of indices per response."
    ))
  }
  y <- as.numeric(y)
  n_trials <- as.numeric(n_trials)
  if (is.null(N)) N <- length(unique(unit_id))
  if (is.null(T)) T <- length(unique(trait_id))
  if (!.eva_positive_integer(N) || !.eva_positive_integer(T)) {
    cli::cli_abort(c(
      "N and T must be positive integers.",
      ">" = "Supply the unit and trait counts or omit both to infer them from the indices."
    ))
  }
  N <- as.integer(N)
  T <- as.integer(T)
  if (q > T) {
    cli::cli_abort(c("q must not exceed T.", ">" = "Reduce q to at most {T}."))
  }

  .eva_check_index(unit_id, "unit_id", N)
  .eva_check_index(trait_id, "trait_id", T)
  uid <- .va_r3_normalise_index(unit_id, N, "unit_id")
  tid <- .va_r3_normalise_index(trait_id, T, "trait_id")
  if (length(y) != as.double(N) * T || anyDuplicated(as.double(uid) * T + tid)) {
    cli::cli_abort(c(
      "EVA requires exactly one complete observation for every unit-trait cell.",
      ">" = "Remove duplicate pairs and supply any missing pairs."
    ))
  }
  if (qr(X)$rank != ncol(X)) {
    cli::cli_abort(c("X must have full column rank.", ">" = "Remove redundant columns from X."))
  }
  if (!identical(unique, FALSE)) {
    cli::cli_abort(c(
      "EVA admits only ordinary latent(..., unique = FALSE) data.",
      ">" = "Set unique = FALSE."
    ))
  }
  if (length(gaussian_sd) != 1L || !.eva_finite(gaussian_sd) ||
      (family == "gaussian_anchor" && gaussian_sd <= 0)) {
    cli::cli_abort(c(
      "Invalid gaussian_sd for EVA.",
      ">" = "Supply one finite standard deviation, positive for the Gaussian anchor."
    ))
  }

  if (family == "binomial") {
    if (!identical(link, "logit")) {
      cli::cli_abort(c("EVA admits only the binomial logit link.", ">" = "Set link = 'logit'."))
    }
    if (any(y != trunc(y)) || any(n_trials != trunc(n_trials)) ||
        any(n_trials < 1 | n_trials > .Machine$integer.max) ||
        any(y < 0) || any(y > n_trials)) {
      cli::cli_abort(c(
        "Binomial EVA data require integer n_trials >= 1 and integer 0 <= y <= n_trials.",
        ">" = "Keep trial counts within the integer range and check each success count against its total."
      ))
    }
    family_code <- 1L
  } else if (family == "poisson") {
    if (!identical(link, "log")) {
      cli::cli_abort(c("EVA admits only the Poisson log link.", ">" = "Set link = 'log'."))
    }
    if (any(y != trunc(y)) || any(y < 0 | y > .Machine$integer.max)) {
      cli::cli_abort(c(
        "Poisson EVA data require finite non-negative integer y.",
        ">" = "Supply non-negative counts within the R integer range."
      ))
    }
    n_trials <- rep.int(1L, length(y))
    family_code <- 2L
  } else {
    if (!identical(link, "identity")) {
      cli::cli_abort(c(
        "The Gaussian EVA anchor uses the identity link.",
        ">" = "Set link = 'identity'."
      ))
    }
    n_trials <- rep.int(1L, length(y))
    family_code <- 0L
  }

  list(
    y = y,
    n_trials = as.numeric(n_trials),
    X = unname(X),
    unit_id = uid,
    trait_id = tid,
    N = N,
    T = T,
    q = q,
    family = family_code,
    family_name = family,
    link = link,
    gaussian_sd = as.numeric(gaussian_sd)
  )
}

.eva_default_parameters <- function(data) {
  N <- data$N
  T <- data$T
  q <- data$q
  p <- ncol(data$X)
  beta <- rep(0, p)
  if (data$family == 1L) {
    prop <- (data$y + 0.5) / (data$n_trials + 1)
    beta_fit <- tryCatch(stats::lm.fit(data$X, stats::qlogis(prop))$coefficients,
                         error = function(e) rep(0, p))
  } else if (data$family == 2L) {
    ## Poisson uses a log link, so start beta on the log scale; the 0.5
    ## offset keeps zero counts finite.
    beta_fit <- tryCatch(stats::lm.fit(data$X, log(data$y + 0.5))$coefficients,
                         error = function(e) rep(0, p))
  } else {
    beta_fit <- tryCatch(stats::lm.fit(data$X, data$y)$coefficients,
                         error = function(e) rep(0, p))
  }
  if (length(beta_fit) == p && all(is.finite(beta_fit))) beta <- unname(beta_fit)

  theta_rr <- rep(0, .eva_theta_length(T, q))
  diagonal_scale <- 0.10
  theta_rr[seq_len(q)] <- diagonal_scale * rep(c(1, -1), length.out = q)

  list(
    beta = beta,
    theta_rr = theta_rr,
    a = matrix(0, nrow = N, ncol = q),
    log_A_diag = matrix(0, nrow = N, ncol = q),
    A_off = matrix(0, nrow = N, ncol = q * (q - 1L) / 2L)
  )
}

.eva_make_objective_data <- function(validated, source = NULL, rebuild = FALSE,
                                     parameters = NULL, silent = TRUE) {
  dll <- .eva_load_dll(source, rebuild)
  if (is.null(parameters)) parameters <- .eva_default_parameters(validated)
  tmb_data <- validated[c("y", "n_trials", "X", "unit_id", "trait_id",
                          "N", "T", "q", "family", "gaussian_sd")]
  obj <- TMB::MakeADFun(
    data = tmb_data,
    parameters = parameters,
    random = NULL, DLL = dll$DLL, silent = silent
  )
  attr(obj, "eva_dll") <- dll
  obj
}

.eva_fit <- function(y, n_trials, X, unit_id, trait_id, q,
                     N = NULL, T = NULL,
                     family = c("binomial", "poisson", "gaussian_anchor"),
                     link = switch(family[1L],
                       gaussian_anchor = "identity",
                       poisson = "log",
                       "logit"),
                     unique = FALSE, gaussian_sd = 1,
                     source = NULL, rebuild = FALSE,
                     control = list(eval.max = 2000L, iter.max = 2000L),
                     silent = TRUE) {
  family <- if (missing(family)) "binomial" else .eva_family(family)
  validated <- .eva_validate_data(y, n_trials, X, unit_id, trait_id, q, N, T,
                                  family, link, unique, gaussian_sd)
  parameters <- .eva_default_parameters(validated)
  obj <- .eva_make_objective_data(validated, source = source, rebuild = rebuild,
                                  parameters = parameters, silent = silent)
  dll <- attr(obj, "eva_dll")

  opt <- tryCatch(
    stats::nlminb(obj$par, obj$fn, obj$gr, control = control),
    error = function(e) structure(list(message = conditionMessage(e)),
                                  class = "eva_optimizer_error")
  )
  if (inherits(opt, "eva_optimizer_error")) {
    return(list(
      status = "failed_optimizer_error",
      research_only = TRUE,
      objective_type = "EVA_TAYLOR2",
      family = switch(family, gaussian_anchor = "gaussian", poisson = "poisson", "binomial"),
      link = link,
      unique = FALSE,
      q = validated$q,
      source_commit = .eva_source_commit(dll$source),
      source_checksum = dll$checksum,
      optimizer = "nlminb",
      best = list(convergence = NA_integer_, objective = NA_real_,
                  max_abs_gradient = Inf, finite_parameters = FALSE,
                  healthy = FALSE, message = opt$message),
      report = NULL,
      objective = obj
    ))
  }

  ## Mirror .va_r3_fit()'s polish loop exactly: up to two additional nlminb
  ## passes while the gradient has not yet cleared the 1e-4 tolerance, then a
  ## BFGS polish if nlminb alone did not get there. No other optimiser
  ## strategy is introduced.
  polish_passes <- 0L
  polish_optimizer <- "nlminb_only"
  for (polish in seq_len(2L)) {
    current_gradient <- tryCatch(obj$gr(opt$par), error = function(e) NA_real_)
    if (all(is.finite(current_gradient)) && max(abs(current_gradient)) < 1e-4) break
    candidate <- tryCatch(
      stats::nlminb(opt$par, obj$fn, obj$gr, control = control),
      error = function(e) NULL
    )
    if (is.null(candidate) || !is.finite(candidate$objective) ||
        candidate$objective > opt$objective + 1e-8) break
    opt <- candidate
    polish_passes <- polish
  }
  post_nlminb_gradient <- tryCatch(obj$gr(opt$par), error = function(e) NA_real_)
  if (!all(is.finite(post_nlminb_gradient)) ||
      max(abs(post_nlminb_gradient)) >= 1e-4) {
    bfgs <- tryCatch(
      stats::optim(opt$par, obj$fn, obj$gr, method = "BFGS",
                   control = list(maxit = 500L, reltol = 1e-12)),
      error = function(e) NULL
    )
    if (!is.null(bfgs) && identical(bfgs$convergence, 0L) &&
        is.finite(bfgs$value) && bfgs$value <= opt$objective + 1e-8) {
      opt <- list(
        par = bfgs$par, objective = bfgs$value,
        convergence = bfgs$convergence, message = bfgs$message,
        evaluations = bfgs$counts, iterations = NA_integer_
      )
      polish_optimizer <- "nlminb_then_bfgs"
    }
  }

  gradient <- tryCatch(obj$gr(opt$par), error = function(e) rep(NA_real_, length(opt$par)))
  finite_parameters <- all(is.finite(opt$par))
  max_abs_gradient <- if (length(gradient) && all(is.finite(gradient))) {
    max(abs(gradient))
  } else Inf
  healthy <- identical(opt$convergence, 0L) && is.finite(opt$objective) &&
    finite_parameters && max_abs_gradient < 1e-4
  best <- list(
    convergence = opt$convergence,
    objective = unname(opt$objective),
    max_abs_gradient = max_abs_gradient,
    finite_parameters = finite_parameters,
    healthy = healthy,
    message = opt$message,
    par = opt$par,
    evaluations = opt$evaluations,
    iterations = opt$iterations,
    polish_passes = polish_passes,
    polish_optimizer = polish_optimizer
  )
  report <- tryCatch(obj$report(opt$par), error = function(e) {
    list(report_error = conditionMessage(e))
  })

  list(
    status = if (healthy) "healthy" else "failed_health_gate",
    research_only = TRUE,
    objective_type = "EVA_TAYLOR2",
    family = switch(family, gaussian_anchor = "gaussian", poisson = "poisson", "binomial"),
    link = link,
    unique = FALSE,
    q = validated$q,
    source_commit = .eva_source_commit(dll$source),
    source_checksum = dll$checksum,
    optimizer = "nlminb",
    best = best,
    report = report,
    objective = obj
  )
}

.eva_softplus_R <- function(x) pmax(x, 0) + log1p(exp(-abs(x)))

.eva_scalar_bernoulli <- function(x) {
  Lambda <- .eva_unpack_theta(x$theta_rr, x$T, x$q)
  total <- 0
  for (i in seq_len(x$N)) {
    L <- diag(exp(x$log_A_diag[i, ]), x$q)
    if (x$q > 1L) L[lower.tri(L)] <- x$A_off[i, ]
    A <- tcrossprod(L)
    kl <- 0.5 * (sum(diag(A)) + sum(x$a[i, ]^2) - 2 * sum(x$log_A_diag[i, ]) - x$q)
    rows <- which(x$unit_id == i - 1L)
    for (r in rows) {
      lambda <- Lambda[x$trait_id[r] + 1L, ]
      eta <- sum(x$X[r, ] * x$beta) + sum(lambda * x$a[i, ])
      v <- drop(crossprod(lambda, A %*% lambda))
      p <- plogis(eta)
      total <- total + x$y[r] * eta - .eva_softplus_R(eta) - 0.5 * p * (1 - p) * v
    }
    total <- total - kl
  }
  total
}

.eva_scalar_gaussian <- function(x) {
  Lambda <- .eva_unpack_theta(x$theta_rr, x$T, x$q)
  total <- 0
  for (i in seq_len(x$N)) {
    L <- diag(exp(x$log_A_diag[i, ]), x$q)
    if (x$q > 1L) L[lower.tri(L)] <- x$A_off[i, ]
    A <- tcrossprod(L)
    kl <- 0.5 * (sum(diag(A)) + sum(x$a[i, ]^2) - 2 * sum(x$log_A_diag[i, ]) - x$q)
    rows <- which(x$unit_id == i - 1L)
    for (r in rows) {
      lambda <- Lambda[x$trait_id[r] + 1L, ]
      mu <- sum(x$X[r, ] * x$beta) + sum(lambda * x$a[i, ])
      v <- drop(crossprod(lambda, A %*% lambda))
      total <- total - 0.5 * (log(2 * pi) + 2 * log(x$gaussian_sd) +
        ((x$y[r] - mu)^2 + v) / x$gaussian_sd^2)
    }
    total <- total - kl
  }
  total
}

.eva_aghq_marginal_q1 <- function(x, H) {
  if (!.eva_positive_integer(H) || H < 3 || H %% 2 == 0) {
    cli::cli_abort(c(
      "H must be a single odd integer of at least 3.",
      ">" = "Choose an odd quadrature order such as H = 7."
    ))
  }
  required <- c("N", "T", "q", "X", "beta", "theta_rr", "y")
  if (!is.list(x) || !all(required %in% names(x)) || anyDuplicated(names(x)) ||
      !.eva_positive_integer(x$q) || x$q != 1 || !.eva_positive_integer(x$N) || x$N != 1) {
    cli::cli_abort(c(
      "AGHQ requires x with N = 1 and q = 1.",
      ">" = "Supply a named list containing {required} for one unit and one latent variable."
    ))
  }
  if (!.eva_positive_integer(x$T)) {
    cli::cli_abort(c("Invalid AGHQ trait count T.", ">" = "Set T to the number of traits."))
  }
  .eva_check_design(x, x$T)
  if (any(!x$y %in% 0:1)) {
    cli::cli_abort(c("AGHQ requires Bernoulli y.", ">" = "Use 0 or 1 for each trait."))
  }
  lambda <- .eva_unpack_theta(x$theta_rr, x$T, x$q)[, 1L]
  rule <- .va_r3_gh_rule(H)
  log_joint <- function(u) {
    eta <- drop(x$X %*% x$beta) + lambda * u
    sum(x$y * eta - .eva_softplus_R(eta)) + stats::dnorm(u, log = TRUE)
  }
  mode <- stats::optimize(function(u) -log_joint(u), interval = c(-12, 12), tol = 1e-13)$minimum
  eta_mode <- drop(x$X %*% x$beta) + lambda * mode
  hessian <- 1 + sum(lambda^2 * stats::plogis(eta_mode) * (1 - stats::plogis(eta_mode)))
  tau <- 1 / sqrt(hessian)
  u <- mode + sqrt(2) * tau * rule$nodes
  log_terms <- vapply(u, log_joint, numeric(1)) + log(rule$weights) + rule$nodes^2
  top <- max(log_terms)
  log(sqrt(2) * tau) + top + log(sum(exp(log_terms - top)))
}

.eva_d4_remainder <- function(path = NULL) {
  d <- .eva_read_gate1_parameters(path)$gate1$d4_remainder
  mu <- as.numeric(d$mu); v <- as.numeric(d$variance); y <- as.numeric(d$y)
  set.seed(as.integer(d$seed)); u <- stats::rnorm(as.integer(d$draws), mu, sqrt(v)); delta <- u - mu
  ell <- function(z) y * z - .eva_softplus_R(z)
  p <- stats::plogis(mu)
  R <- ell(u) - ell(mu) - (y - p) * delta + 0.5 * p * (1 - p) * delta^2
  list(mean_R = mean(R), se_R = stats::sd(R) / sqrt(length(R)), draws = length(R),
       upper_3se = mean(R) + 3 * stats::sd(R) / sqrt(length(R)))
}
