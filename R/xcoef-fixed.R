.normalise_Xcoef_fixed <- function(Xcoef_fixed, x_names, REML = FALSE) {
  n <- length(x_names)
  out <- list(
    map = factor(seq_len(n)),
    init_fixed = rep(NA_real_, n),
    status = rep("estimated", n),
    terms = character(0),
    has_fixed = FALSE
  )
  ## An empty numeric vector pins nothing, as NULL does.
  if (is.null(Xcoef_fixed) || (is.numeric(Xcoef_fixed) && !length(Xcoef_fixed))) {
    return(out)
  }
  if (!isFALSE(REML) || !is.null(dim(REML))) {
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} is not yet available for {.code REML = TRUE}.",
      ">" = "Fit with {.code REML = FALSE} when pinning fixed-effect coefficients."
    ))
  }
  if (!is.numeric(Xcoef_fixed) || !is.null(dim(Xcoef_fixed)) ||
      !length(Xcoef_fixed) || is.null(names(Xcoef_fixed))) {
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} must be a named numeric vector.",
      ">" = "Supply at least one expanded fixed-effect column, for example {.code c(\"traitB:x\" = 0)}, or use NULL."
    ))
  }
  if (!is.character(x_names) || !is.null(dim(x_names)) || anyNA(x_names) ||
      any(!nzchar(trimws(x_names)))) {
    cli::cli_abort(c(
      "Expanded fixed-effect column names must be nonmissing, nonempty character strings.",
      ">" = "Supply the expanded fixed-effect column names as a character vector."
    ))
  }
  terms <- names(Xcoef_fixed)
  if (anyNA(terms) || any(!nzchar(trimws(terms)))) {
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} entries must all have non-empty names.",
      ">" = "Give every constraint a nonmissing expanded fixed-effect column name."
    ))
  }
  if (anyDuplicated(terms)) {
    dup <- unique(terms[duplicated(terms)])
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} names must be unique.",
      "x" = "Duplicated name(s): {.val {dup}}.",
      ">" = "Supply each fixed-effect column name only once."
    ))
  }
  bad <- setdiff(terms, x_names)
  if (length(bad)) {
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} names must match expanded fixed-effect columns.",
      "x" = "Unknown name(s): {.val {bad}}.",
      "i" = "Available fixed-effect columns include: {.val {head(x_names, 12)}}.",
      ">" = "Use exact expanded fixed-effect column names."
    ))
  }
  ambiguous <- intersect(terms, x_names[duplicated(x_names)])
  if (length(ambiguous)) {
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} names must each match one fixed-effect column.",
      "x" = "Name(s) shared by more than one column: {.val {ambiguous}}.",
      "i" = "A factor contrast and another predictor can expand to the same name.",
      ">" = "Rename one of the variables in {.arg data} and the formula, then refit."
    ), class = "gllvmTMB_xcoef_fixed_ambiguous")
  }
  vals <- as.numeric(Xcoef_fixed)
  if (any(!is.finite(vals))) {
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} values must be finite numbers.",
      ">" = "Supply a finite zero for each constrained coefficient."
    ))
  }
  if (any(vals != 0)) {
    cli::cli_abort(c(
      "{.arg Xcoef_fixed} currently supports only structural-zero constraints.",
      "x" = "Non-zero fixed values are not implemented in this first slice.",
      ">" = "Set each constrained coefficient to zero or omit the constraint."
    ))
  }

  fixed_idx <- match(terms, x_names)
  free_idx <- setdiff(seq_len(n), fixed_idx)
  map <- rep(NA_integer_, n)
  map[free_idx] <- seq_along(free_idx)
  out$map <- factor(map)
  out$init_fixed[fixed_idx] <- 0
  out$status[fixed_idx] <- "fixed"
  out$terms <- terms
  out$has_fixed <- length(fixed_idx) > 0L
  out
}

.gllvmTMB_xcoef_status <- function(fit) {
  n <- length(fit$X_fix_names %||% character(0))
  constraints <- fit$Xcoef_fixed
  status <- if (is.list(constraints) || is.environment(constraints)) constraints$status
  if (!is.character(status) || !is.null(dim(status)) || length(status) != n ||
      anyNA(status) || any(!status %in% c("estimated", "fixed"))) {
    return(rep("estimated", n))
  }
  status
}

## Map each row of `X_fix_names` / the tidy fixed table to the `which`
## argument for `tmbprofile(..., name = "b_fix", which = )`, i.e. the index
## among `b_fix` entries in `opt$par`. NA for aliased / mapped-out columns.
## `confint()` and `vcov()` must share this alignment (#1959).
.gllvmTMB_b_fix_profile_which <- function(fit) {
  n <- length(fit$X_fix_names %||% character(0))
  if (n == 0L) {
    return(integer(0))
  }
  out <- rep(NA_integer_, n)
  constraints <- fit$Xcoef_fixed
  if (!is.null(constraints) && !is.list(constraints) && !is.environment(constraints)) {
    return(out)
  }
  status <- .gllvmTMB_xcoef_status(fit)
  if (!is.null(constraints$status) && !identical(status, constraints$status)) {
    return(out)
  }
  free <- status != "fixed"
  n_free <- sum(free)
  if (n_free == 0L) {
    return(out)
  }
  par_names <- names(fit$opt$par)
  if (anyNA(par_names) || sum(par_names == "b_fix") != n_free) {
    return(out)
  }
  out[free] <- seq_len(n_free)
  out
}

## Wald standard error for one `opt$par` position from `sd_report$cov.fixed`.
.gllvmTMB_sdreport_se_index <- function(fit, idx_par) {
  cv <- fit$sd_report$cov.fixed
  if (!is.matrix(cv) || !is.numeric(cv) || nrow(cv) != ncol(cv)) {
    return(NA_real_)
  }
  if (!is.numeric(idx_par) || !is.null(dim(idx_par)) || length(idx_par) != 1L ||
      !is.finite(idx_par) || idx_par < 1L || idx_par > nrow(cv) ||
      idx_par != floor(idx_par)) {
    return(NA_real_)
  }
  val <- unname(cv[idx_par, idx_par])
  if (!is.finite(val) || val < 0) {
    return(NA_real_)
  }
  sqrt(val)
}
