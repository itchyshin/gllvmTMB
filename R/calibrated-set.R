#' Experimental calibrated confidence set for a Gaussian covariance target
#'
#' Inverts candidate-specific parametric bootstrap likelihood-ratio tests for
#' a complete Gaussian response with a supplied kernel and two fixed ranks.
#' The returned components are numerical approximations on the specified grid.
#' Set membership between grid points and coverage after rank selection require
#' separate validation. A partial set reports only its resolved components.
#'
#' @param Y Numeric response matrix with units in rows and traits in columns.
#' @param X Numeric fixed-effect design, with the same rows as `Y`. When names
#'   are supplied, align the row names of `Y`, `X` and both dimensions of `K`.
#' @param K Known unit kernel for the structured variance.
#' @param noise Known nonnegative observation variances, one per trait.
#' @param trait Focal trait column index.
#' @param ranks Two fixed latent ranks.
#' @param grid Increasing candidate values. Include 0 and 1 for communality
#'   or repeatability, and -1 and 1 for correlation. For variance supply a
#'   finite grid starting at 0. Larger variances remain untested.
#' @param level Nominal test-inversion level.
#' @param nsim Number of bootstrap draws per candidate.
#' @param seed Integer simulation seed.
#' @param draws Optional explicit response panels for reproducibility checks.
#' @param target One of `"communality"`, `"variance"`, `"repeatability"`,
#'   or `"correlation"`.
#' @param other_trait Second trait column index for correlation.
#' @return The fields `status`, `components`, `estimate`, `fitted_total`,
#'   `tests`, `fit_status`, `grid_resolution`, `target`, `experimental`,
#'   and `upper_tail_unresolved`. Each candidate row includes `candidate`,
#'   `lr`, `status`, `lower`, `upper`, `fit_status`, `failed` and `skipped`.
#' @export
calibrated_confset <- function(Y, X, K, noise, trait, ranks,
                               grid = NULL,
                               level = .95, nsim = 399L, seed = 1L, draws = NULL,
                               target = "communality", other_trait = NULL) {
  target <- match.arg(target, c("communality", "variance", "repeatability", "correlation"))
  if (is.null(grid)) {
    if (target == "variance") stop("Supply a finite variance grid beginning at zero.")
    grid <- seq(if (target == "correlation") -1 else 0, 1, length.out = 41)
  }
  stopifnot(is.numeric(trait), length(trait)==1L, is.finite(trait), trait==trunc(trait),
            is.numeric(level), length(level)==1L, is.finite(level), level>0, level<1)
  if (target != "communality") {
    other <- if (target == "correlation") other_trait else trait
    return(.calibrated_target(Y, X, K, noise, trait, ranks, target, other, grid,
                              level, nsim, seed, draws))
  }
  .calibrated_check_grid(grid)
  fit <- tryCatch(
    .quartet_inference(Y, X, K, noise, as.integer(trait), grid,
                      level=level, B=nsim, seed=seed, draws=draws, ranks=ranks),
    error=function(e) {
      msg <- conditionMessage(e)
      if (!startsWith(msg,"Unqualified baseline: ")) stop(e)
      list(baseline_problem=substring(msg,nchar("Unqualified baseline: ")+1L))
    }
  )
  if (!is.null(fit$baseline_problem)) {
    return(list(status="unresolved_fit", estimate=NA_real_, fitted_total=NA_real_,
                components=.calibrated_empty(), tests=NULL, fit_status=fit$baseline_problem,
                grid_resolution=max(diff(grid)), experimental=TRUE, target=target,
                upper_tail_unresolved=FALSE))
  }
  tests <- fit$tests
  tests$status <- ifelse(!is.finite(tests$lr), "invalid",
                         ifelse(is.na(tests$retain), "unresolved",
                                ifelse(tests$retain, "retain", "reject")))
  tests$fit_status <- fit$observed$fit_status
  total <- fit$observed$free_total
  status <- .calibrated_fit_status(total,fit$fraction_status)
  s <- if (is.null(status)) .calibrated_components(grid,tests$retain) else
    list(status=status,components=.calibrated_empty())
  c(s,list(estimate=if (is.null(status)) fit$estimate else NA_real_,fitted_total=total,
           tests=tests,fit_status=fit$fraction_status,
           grid_resolution=max(diff(grid)),experimental=TRUE,target=target,
           upper_tail_unresolved=FALSE))
}

.calibrated_check_grid <- function(grid) {
  if (!is.numeric(grid) || length(grid)<2L || any(!is.finite(grid)) ||
      grid[1L]!=0 || utils::tail(grid,1L)!=1 || any(diff(grid)<=0)) {
    stop("Supply an increasing finite grid including 0 and 1.")
  }
}
.calibrated_empty <- function() matrix(numeric(),0,2,dimnames=list(NULL,c("lower","upper")))
.calibrated_components <- function(grid, keep, check = TRUE) {
  if (check) .calibrated_check_grid(grid)
  stopifnot(is.logical(keep),length(grid)==length(keep))
  boundaries <- c(grid[1L], utils::head(grid, -1L) + diff(grid)/2, utils::tail(grid, 1L))
  retained <- which(keep %in% TRUE)
  if (length(retained)) {
    lower <- retained[c(TRUE,diff(retained)>1)]
    upper <- retained[c(diff(retained)>1,TRUE)]
    pieces <- cbind(lower=boundaries[lower],upper=boundaries[upper+1L])
  } else pieces <- .calibrated_empty()
  status <- if (anyNA(keep)) "partial_set" else if (!length(retained)) "empty_set" else
    if (all(keep)) "full_range" else "resolved_set"
  list(status=status,components=pieces)
}

.calibrated_fit_status <- function(total, status) {
  if (!is.finite(total) || total<0) return("unresolved_fit")
  if (total==0) return("undefined_fraction")
  if (status!="ok") return("unresolved_fit")
  NULL
}
