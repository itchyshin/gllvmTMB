#' Generic dense-kernel covariance keywords
#'
#' @description
#' `kernel_latent()` fits a named random-effect tier with a user-supplied
#' between-unit covariance matrix `K`. For one named tier,
#' `unique = TRUE` adds a kernel-structured diagonal
#' \eqn{\boldsymbol\Psi} companion; the default `FALSE` is loadings-only.
#' Two or more named `kernel_latent()` tiers may share the same grouping levels,
#' each with its own `K`, loading matrix, and latent field. On the TMB engine,
#' two named Gaussian tiers can each use `unique = TRUE` with a known common
#' observation-error SD supplied through `known_sigma_eps` to [gllvmTMB()],
#' positive weights, and observed same-trait kernel patterns that pass a
#' separation check. Each declared trait needs at least two observed rows.
#' Passing that check does not guarantee precise component estimates: recovery
#' has been poor in some known-truth settings, and intervals remain unvalidated.
#' Mixed-family and Julia-engine requests, as well as separate `kernel_dep()`
#' tiers, are not supported. Similar kernels can be
#' weakly separable, so use [diagnose_kernel_separability()] before assigning a
#' distinct interpretation to each component.
#'
#' A matrix returned by [make_cross_kernel()] is treated as a fixed supplied
#' covariance. The model does not estimate its association structure or bridge
#' strength. [extract_Gamma()] returns descriptive point summaries; it does not
#' provide calibrated intervals or establish a causal evolutionary process.
#'
#' @param unit Unquoted grouping column whose levels align with `rownames(K)`.
#'   When `cluster` is omitted, [gllvmTMB()] uses this column, so `K` is
#'   checked against it. An explicit `cluster` is unchanged.
#' @param K Numeric dense positive-semidefinite covariance or correlation
#'   matrix aligned to the grouping levels.
#' @param name Character scalar used as the extractor level, e.g.
#'   `extract_Sigma(fit, level = "cross")`.
#' @param d Integer latent rank for `kernel_latent()`.
#' @param unique Logical; `TRUE` auto-includes the kernel-structured diagonal
#'   trait-specific \eqn{\boldsymbol\Psi} companion. Two named tiers may each
#'   use it under the Gaussian fixed-error conditions described above. The
#'   default `FALSE` preserves the loadings-only subset.
#'
#' @return A formula marker; never evaluated as a regular R function.
#'
#' @examples
#' set.seed(1)
#' ## A known similarity among 30 sites along an environmental gradient; any
#' ## dense positive-semidefinite covariance or correlation matrix can be K.
#' x <- seq(0, 1, length.out = 30)
#' K <- exp(-abs(outer(x, x, "-")) / 0.1)
#' dimnames(K) <- list(paste0("s", 1:30), paste0("s", 1:30))
#' ## Four traits load on one K-correlated latent field and carry their own
#' ## K-correlated deviations, so the site-level trait covariance is
#' ## lambda lambda^T + diag(0.2).
#' L <- t(chol(K))
#' lambda <- c(0.8, 0.6, -0.5, 0.4)
#' site_eff <- outer(drop(L %*% rnorm(30)), lambda) +
#'   L %*% matrix(rnorm(30 * 4, sd = sqrt(0.2)), 30, 4)
#' ## Long format: four replicate visits per site, one row per (visit, trait).
#' dat <- expand.grid(trait = factor(paste0("y", 1:4)), visit = 1:4,
#'                    site = factor(rownames(K), levels = rownames(K)))
#' dat$obs <- factor(paste(dat$site, dat$visit, sep = "_"))
#' dat$value <- site_eff[cbind(as.integer(dat$site), as.integer(dat$trait))] +
#'   rnorm(nrow(dat), sd = 0.4)
#' fit <- gllvmTMB(
#'   value ~ 0 + trait +
#'     kernel_latent(site, K = K, d = 1, name = "gradient", unique = TRUE),
#'   data = dat, trait = "trait", unit = "obs", cluster = "site"
#' )
#' extract_Sigma(fit, level = "gradient")$Sigma
#' ## kernel_indep(): trait-specific variances only, on the same K:
#' fit_indep <- gllvmTMB(
#'   value ~ 0 + trait + kernel_indep(site, K = K, name = "gradient"),
#'   data = dat, trait = "trait", unit = "obs", cluster = "site"
#' )
#' extract_Sigma(fit_indep, level = "gradient")$Sigma
#'
#' @export
#' @param rho Source strength: a number in `[0,1]` fixes
#'   `rho * K + (1-rho) * diag(diag(K))` on the legacy-resolved source scale.
#'   Omitted or explicit `1` preserves the existing model. `NULL` estimates
#'   strength for one Gaussian structured trait-intercept block with complete
#'   replicated multivariate observations and no competing ordinary covariance.
#'   Estimated latent terms require rank one and at least four traits. The same
#'   strength applies to the entire latent-plus-Psi covariance. This parameter
#'   is not a variance-share summary. Fixed attenuation and the admitted
#'   Gaussian estimator have implementation checks; recovery is regime-specific.
kernel_latent <- function(unit, K, d = 1, name = "kernel", unique = FALSE, rho = 1) {
  invisible(NULL)
}

#' Deprecated alias: `kernel_unique()`
#'
#' `r lifecycle::badge("deprecated")`
#'
#' Only `kernel_unique()` is deprecated; dense-kernel modelling and
#' [kernel_latent()], [kernel_indep()], and [kernel_dep()] remain current.
#' This alias is retained for old formulas. Use [kernel_indep()] for a
#' standalone diagonal kernel covariance, or `kernel_latent(..., unique = TRUE)`
#' when a single latent kernel tier should include its diagonal
#' \eqn{\boldsymbol\Psi} companion.
#'
#' @inheritParams kernel_latent
#' @return A formula marker; never evaluated as a regular R function.
#' @export
kernel_unique <- function(unit, K, name = "kernel") {
  ## Fire-on-use notice when this marker is called directly. The formula
  ## parser already warns on `kernel_unique(...)` used inside a `~` formula
  ## via the shared `.gllvmTMB_warn_unique_family_deprecated()` cli_warn
  ## tracker (R/brms-sugar.R) -- that path is unaffected. This function's own
  ## BODY, though, is never evaluated when the keyword appears inside a
  ## formula (only its name is matched), so a direct call to
  ## `kernel_unique()` -- outside a formula, e.g. in a script or test -- was
  ## previously silent. Mirrors the once-per-session tracker
  ## `.gllvmTMB_warn_scalar_family_deprecated()` /
  ## `.gllvmTMB_warn_latent_residual_alias()` use in R/brms-sugar.R.
  if (!isTRUE(getOption("gllvmTMB.quiet_grammar_notes", FALSE))) {
    if (!isTRUE(.gllvmTMB_deprecation_seen[["kernel_unique_direct_call"]])) {
      lifecycle::deprecate_soft(
        "0.2.0",
        "kernel_unique()",
        "kernel_indep()"
      )
      .gllvmTMB_deprecation_seen[["kernel_unique_direct_call"]] <- TRUE
    }
  }
  invisible(NULL)
}

#' @rdname kernel_latent
#' @param common `FALSE` (default) for a separate dense-kernel variance per
#'   trait (`kernel_indep`); `TRUE` ties all traits to one shared variance,
#'   the canonical spelling for the soft-deprecated [kernel_scalar()].
#' @export
kernel_indep <- function(unit, K, name = "kernel", common = FALSE, rho = 1) {
  invisible(NULL)
}

#' @rdname kernel_latent
#' @export
kernel_dep <- function(unit, K, name = "kernel", rho = 1) {
  invisible(NULL)
}

#' Dense-kernel one-shared-variance covariance: `kernel_scalar()`
#'
#' `kernel_scalar()` is the dense-kernel analogue of [scalar()] /
#' [phylo_scalar()]: **one variance shared by every trait**, coupled between
#' grouping levels by the supplied dense matrix `K`
#' (\eqn{\boldsymbol\Sigma = \sigma^2\,\mathbf I_T},
#' \eqn{\operatorname{Cov}(b_{gt}, b_{g't}) = \sigma^2 K_{gg'}}). It uses the
#' same phylo-equivalent diagonal engine path as [kernel_indep()], with the
#' per-trait variances tied to a single shared parameter, so
#' [extract_Sigma()] exposes it under `level = name`.
#'
#' @inheritParams kernel_latent
#' @return A formula marker; never evaluated as a regular R function.
#' @seealso [kernel_indep()], [kernel_dep()], [kernel_latent()], [scalar()],
#'   [phylo_scalar()], [extract_Sigma()].
#' @export
kernel_scalar <- function(unit, K, name = "kernel") {
  invisible(NULL)
}

## Bare grouping columns named by kernel_*() intercept terms.
## `kernel_indep(unit, K = K)` stores `unit` as the first argument.
## `kernel_indep(K = K, unit = g)` names that argument later, and
## positional or partially matched `unit` must bind too; use match.call()
## on the keyword, then fall back to the second subexpression (#1805).
## A bar (`1 + x | g`) is a slope and keeps its own group; it is not
## collected here. Returns a zero-row data.frame when no bare kernel
## grouping is present.
.gllvmTMB_lme4_bar_rhs <- function(expr) {
  if (!is.call(expr) || length(expr) != 3L ||
      !identical(expr[[1L]], as.symbol("|")) ||
      identical(expr[[2L]], quote(expr = )) ||
      identical(expr[[3L]], quote(expr = ))) {
    return(NA_character_)
  }
  rhs <- expr[[3L]]
  if (is.symbol(rhs)) rhs <- as.character(rhs)
  if (is.character(rhs) && is.null(dim(rhs)) && length(rhs) == 1L &&
      !is.na(rhs) && nzchar(trimws(rhs))) {
    return(unname(rhs))
  }
  NA_character_
}

## `bar_fallback = TRUE` also reads the group from a bar first argument of
## a non-bar phylo keyword, as in `phylo_latent(0 + trait | taxon, ...)`
## (#1766). Only `phylo_*` opts in; `kernel_*` and `animal_*` bars are slopes.
.gllvmTMB_keyword_bare_groups <- function(formula, keywords, bar_keywords,
                                          bar_fallback = FALSE) {
  found <- list()
  walk <- function(e) {
    if (!is.call(e)) return(invisible(NULL))
    fn <- if (is.symbol(e[[1L]])) as.character(e[[1L]]) else NA_character_
    if (!is.na(fn) && fn %in% keywords && length(e) >= 2L) {
      matched <- tryCatch(match.call(get(fn, mode = "function"), e),
                          error = function(err) NULL)
      group <- NA_character_
      fields <- if (fn %in% bar_keywords) "formula" else c("unit", "species", "id")
      field <- intersect(fields, names(matched))
      ## A successfully matched call without a grouping argument must not
      ## turn K, A, tree, d or name into a grouping column.
      arg <- if (length(field)) {
        matched[[field[[1L]]]]
      } else if (is.null(matched) &&
                 (is.null(names(e)) || !nzchar(names(e)[2L])) &&
                 !identical(e[[2L]], quote(expr = ))) {
        e[[2L]]
      } else {
        NULL
      }
      if (fn %in% bar_keywords) {
        group <- .gllvmTMB_lme4_bar_rhs(arg)
      } else if (is.symbol(arg)) {
        group <- as.character(arg)
      } else if (is.character(arg) && is.null(dim(arg)) && length(arg) == 1L) {
        group <- unname(arg)
      } else if (bar_fallback && is.call(arg)) {
        group <- .gllvmTMB_lme4_bar_rhs(arg)
      }
      if (!is.na(group) && nzchar(trimws(group))) {
        found[[length(found) + 1L]] <<- list(fn = fn, group = group)
      }
    }
    for (i in seq_along(e)[-1L]) {
      if (!identical(e[[i]], quote(expr = ))) walk(e[[i]])
    }
    invisible(NULL)
  }
  if (is.call(formula)) walk(formula)
  if (!length(found)) {
    return(data.frame(
      fn = character(), group = character(), stringsAsFactors = FALSE
    ))
  }
  data.frame(
    fn = vapply(found, `[[`, character(1L), "fn"),
    group = vapply(found, `[[`, character(1L), "group"),
    stringsAsFactors = FALSE
  )
}

.gllvmTMB_kernel_bare_groups <- function(formula) {
  kernels <- c(
    "kernel_latent", "kernel_unique", "kernel_indep",
    "kernel_dep", "kernel_scalar"
  )
  .gllvmTMB_keyword_bare_groups(formula, kernels, character())
}

.gllvmTMB_animal_bare_groups <- function(formula) {
  keywords <- c(
    "animal_latent", "animal_unique", "animal_indep",
    "animal_dep", "animal_scalar"
  )
  .gllvmTMB_keyword_bare_groups(
    formula, keywords, c("animal_indep", "animal_dep")
  )
}

.gllvmTMB_phylo_bare_groups <- function(formula) {
  keywords <- c(
    "phylo_latent", "phylo_unique", "phylo_indep",
    "phylo_dep", "phylo_scalar"
  )
  .gllvmTMB_keyword_bare_groups(
    formula, keywords, c("phylo_indep", "phylo_dep"),
    bar_fallback = TRUE
  )
}

## Phylogenetic, animal and kernel keywords as the user wrote them, in formula
## order. Argument values such as `tree = phylo` are variables, not keywords.
.structured_keywords_written <- function(formula) {
  modes <- c("scalar", "unique", "indep", "latent", "dep", "slope")
  keywords <- c(
    outer(c("phylo_", "animal_", "kernel_"), modes, paste0),
    "phylo", "gr", "propto"
  )
  if (!is.call(formula) || length(formula) < 2L) return(character())
  ## Inspect call heads, not the difference between all.names and all.vars:
  ## a variable named phylo must not hide an actual phylo() call.
  found <- character()
  walk <- function(e) {
    if (!is.call(e)) return(invisible(NULL))
    head <- e[[1L]]
    if (is.symbol(head)) {
      fn <- as.character(head)
      if (fn %in% keywords) found <<- c(found, fn)
    } else if (is.call(head) && length(head) == 3L &&
               (identical(head[[1L]], as.symbol("::")) ||
                identical(head[[1L]], as.symbol(":::"))) &&
               is.symbol(head[[3L]])) {
      fn <- as.character(head[[3L]])
      if (fn %in% keywords) found <<- c(found, fn)
    }
    for (i in seq_along(e)[-1L]) {
      if (!identical(e[[i]], quote(expr = ))) walk(e[[i]])
    }
    invisible(NULL)
  }
  if (!identical(formula[[length(formula)]], quote(expr = ))) {
    walk(formula[[length(formula)]])
  }
  unique(found)
}

## Public keyword behind a harvested kernel mode. A folded
## `kernel_latent(..., unique = TRUE)` carries both "latent" and "unique".
.gllvmTMB_kernel_fn_from_modes <- function(modes) {
  modes <- unique(as.character(modes[!is.na(modes)]))
  if ("latent" %in% modes) return("kernel_latent")
  if ("dep" %in% modes) return("kernel_dep")
  if ("scalar" %in% modes) return("kernel_scalar")
  if ("indep" %in% modes) return("kernel_indep")
  if ("unique" %in% modes) return("kernel_unique")
  "kernel_indep"
}
