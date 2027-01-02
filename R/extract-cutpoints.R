## Extractor for ordinal_probit() / ordinal_logit() cutpoints.
##
## Implements Hadfield's (2015) convention: tau_1 = 0 fixed for
## identifiability, K - 2 free cutpoints {tau_2, ..., tau_{K-1}} estimated
## per ordinal trait. Returns one row per (trait, cutpoint) pair. fid 14
## (ordinal_probit) and fid 20 (ordinal_logit) share this extractor
## unchanged -- the cutpoint metadata is family-agnostic; only the link
## scale the tau's live on differs (probit vs logit).

#' Extract ordinal cutpoints from a fitted gllvmTMB model
#'
#' For traits fitted with [ordinal_probit()] or [ordinal_logit()], returns
#' a tidy data frame with the K - 2 estimated cutpoints
#' \eqn{\tau_2, \ldots, \tau_{K-1}} per trait, with optional standard
#' errors from the joint sdreport.
#'
#' Convention: `gllvmTMB` follows Hadfield (2015) — \eqn{\tau_1 = 0} is
#' fixed for identifiability and the K - 2 free cutpoints are reported
#' as `cutpoint_2`, `cutpoint_3`, etc. This differs from `brms`, which
#' reports K - 1 cutpoints as `Intercept[1..K-1]`.
#'
#' This extractor includes Wald standard errors, so it refuses fits made with
#' non-unit likelihood weights. The fitted cutpoint parameters remain point
#' estimates, but weighted-objective uncertainty is not calibrated.
#'
#' @param fit A fit returned by [gllvmTMB()] with at least one
#'   [ordinal_probit()] or [ordinal_logit()] trait.
#'
#' @return A data frame with columns
#'   \describe{
#'     \item{`trait`}{Trait label (factor level from `data[[trait]]`).}
#'     \item{`cutpoint_index`}{Integer index \eqn{k \in \{2, \ldots, K-1\}}.}
#'     \item{`cutpoint_label`}{Character label `"cutpoint_<k>"`.}
#'     \item{`tau_estimate`}{Estimated \eqn{\tau_k} on the trait's own
#'       latent scale (probit for an [ordinal_probit()] trait, logit for
#'       an [ordinal_logit()] trait).}
#'     \item{`tau_se`}{Standard error from the joint sdreport, or `NA` if
#'       the report is unavailable.}
#'   }
#'
#'   If the fit contains no `ordinal_probit()` or `ordinal_logit()`
#'   traits, returns a zero-row data frame with the same columns.
#'
#' @references
#' Hadfield, J. D. (2015). Increasing the efficiency of MCMC for
#'   hierarchical phylogenetic models of categorical traits using
#'   reduced mixed models. *Methods Ecol. Evol.* 6:706-714.
#'   \doi{10.1111/2041-210X.12354}
#'
#' @seealso [ordinal_probit()] for the family constructor and the
#'   threshold-trait theory reference list.
#'
#' @examples
#' ## Three ordinal traits scored on 5 plants at each of 30 sites: vigour
#' ## (3 categories), leaf damage (4) and flowering (3). Each score comes
#' ## from a hidden continuous "liability" -- the trait mean, plus a site
#' ## effect, plus noise with standard deviation 1 -- cut at thresholds
#' ## (stored in cuts, starting at tau_1 = 0): score 1 if the liability is
#' ## below tau_1, score 2 if it lies between tau_1 and tau_2, and so on.
#' set.seed(1)
#' cuts <- list(vigour = c(0, 0.8), damage = c(0, 0.6, 1.4),
#'              flower = c(0, 1))
#' mu <- c(vigour = 0.3, damage = 0.2, flower = -0.2)
#' n_site <- 30
#' dat <- expand.grid(plant = 1:5, site = seq_len(n_site),
#'                    trait = names(cuts))
#' site_eff <- matrix(rnorm(n_site * 3, sd = 0.8), n_site, 3)
#' liability <- mu[as.character(dat$trait)] +
#'   site_eff[cbind(dat$site, as.integer(dat$trait))] + rnorm(nrow(dat))
#' dat$value <- NA_integer_
#' for (tr in names(cuts)) {
#'   rows <- dat$trait == tr
#'   dat$value[rows] <- findInterval(liability[rows], cuts[[tr]]) + 1L
#' }
#' dat$site <- factor(dat$site)
#'
#' ## Ordinal responses are coded 1, 2, ..., K. indep() gives each trait
#' ## its own between-site variance; the 5 plants per site make it
#' ## estimable.
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + indep(0 + trait | site),
#'   data   = dat,
#'   trait  = "trait",
#'   unit   = "site",
#'   family = ordinal_probit()
#' )
#'
#' ## The cutpoints are the thresholds on the liability (probit) scale.
#' ## The first threshold is fixed at tau_1 = 0 to identify the model, so
#' ## a trait with K categories has K - 2 estimated cutpoints: one each
#' ## for vigour and flowering, two for damage. tau_se is a large-sample
#' ## (Wald) standard error.
#' cp <- extract_cutpoints(fit)
#' ## Add the thresholds used to simulate the data, for comparison
#' cp$tau_true <- c(cuts$vigour[2], cuts$damage[2:3], cuts$flower[2])
#' cp
#'
#' ## Standard errors are optional. A fit made with se = FALSE skips them
#' ## and gives the same cutpoints, with tau_se = NA. extract_cutpoints()
#' ## then prints a note saying so; quiet = TRUE turns the note off.
#' fit_no_se <- gllvmTMB(
#'   value ~ 0 + trait + indep(0 + trait | site),
#'   data    = dat,
#'   trait   = "trait",
#'   unit    = "site",
#'   family  = ordinal_probit(),
#'   control = gllvmTMBcontrol(se = FALSE)
#' )
#' extract_cutpoints(fit_no_se, quiet = TRUE)
#'
#' @param quiet Suppress the note emitted when `tau_se` cannot be filled in
#'   because the fit has no `sd_report`. Internal callers that display only the
#'   cutpoint *estimates* (`print()`, `tidy()`) pass `TRUE`: a note explaining
#'   an absent standard-error column is noise when no such column is shown.
#' @export
extract_cutpoints <- function(fit, quiet = FALSE) {
  out_empty <- data.frame(
    trait = character(0),
    cutpoint_index = integer(0),
    cutpoint_label = character(0),
    tau_estimate = numeric(0),
    tau_se = numeric(0),
    stringsAsFactors = FALSE
  )
  if (!inherits(fit, "gllvmTMB_multi")) {
    .gllvmTMB_abort_not_multi_fit(fit)
  }
  .gllvmTMB_require_unweighted_inference(fit, "extract_cutpoints()")
  fids <- fit$tmb_data$family_id_vec
  if (!any(fids %in% c(14L, 20L))) {
    return(out_empty)
  }
  n_cuts_pt <- fit$tmb_data$n_ordinal_cuts_per_trait
  off_pt <- fit$tmb_data$ordinal_offset_per_trait
  trait_lab <- levels(fit$data[[fit$trait_col]])
  taus <- fit$report$ordinal_cutpoints %||% numeric(0)
  valid_index <- function(x) {
    is.numeric(x) && all(is.finite(x)) && all(x == trunc(x)) &&
      all(x >= 0 & x <= .Machine$integer.max)
  }
  if (!length(trait_lab) || anyNA(trait_lab) || anyDuplicated(trait_lab) ||
      length(n_cuts_pt) != length(trait_lab) ||
      length(off_pt) != length(trait_lab) || !valid_index(n_cuts_pt) ||
      !is.numeric(off_pt) || !valid_index(off_pt[n_cuts_pt > 0]) ||
      !is.numeric(taus) || any(!is.finite(taus)) ||
      ## With only binary ordinal traits the report keeps an unused entry.
      (sum(n_cuts_pt) > 0 && sum(n_cuts_pt) != length(taus))) {
    cli::cli_abort(c(
      "Inconsistent ordinal cutpoint counts, offsets, trait labels, or estimates.",
      ">" = "Supply an intact fitted model with finite cutpoints and one count and offset per trait."
    ))
  }
  ## Only active offsets index the flat vector; unused offsets may be sentinels.
  active <- which(n_cuts_pt > 0)
  active <- active[order(off_pt[active])]
  if (length(active) && any(off_pt[active] !=
      c(0, utils::head(cumsum(as.double(n_cuts_pt[active])), -1L)))) {
    cli::cli_abort(c(
      "Ordinal cutpoint offsets overlap or leave gaps in the reported estimates.",
      ">" = "Supply the original fit with its matching zero-based ordinal offsets and report."
    ))
  }
  n_cuts_pt <- as.integer(n_cuts_pt)
  taus <- as.numeric(taus)
  ## Try to pull SEs from the sdreport (ADREPORT(ordinal_cutpoints)).
  ## The cutpoint ESTIMATES remain useful without standard errors, so this
  ## reports rather than aborting -- but it must report, or an all-NA `tau_se`
  ## column reads as "the standard error is unknown" when the truth is "nobody
  ## computed one" (D-33).
  ses <- rep(NA_real_, length(taus))
  if (is.null(fit$sd_report) && length(taus) > 0L && !isTRUE(quiet)) {
    cli::cli_inform(c(
      "i" = "{.field tau_se} is {.code NA}: this fit has no {.field sd_report}.",
      ">" = if (.gllvmTMB_standard_errors_refused(fit)) {
        paste0("Standard errors cannot be computed for this fit.",
             .gllvmTMB_no_standard_errors_advice(fit))
      } else {
        "Compute standard errors without refitting:
             {.code fit <- standard_errors(fit)}"
      }
    ))
  }
  if (!is.null(fit$sd_report)) {
    adr <- summary(fit$sd_report, "report")
    rows <- grep("^ordinal_cutpoints$", rownames(adr))
    if (length(rows) == length(taus) && length(rows) > 0L &&
        "Std. Error" %in% colnames(adr)) {
      candidate <- adr[rows, "Std. Error"]
      if (is.numeric(candidate)) {
        ok <- is.finite(candidate) & candidate >= 0
        ses[ok] <- candidate[ok]
      }
    }
  }
  rows <- list()
  for (t in seq_along(n_cuts_pt)) {
    Kt_minus_2 <- n_cuts_pt[t]
    if (Kt_minus_2 == 0L) {
      next
    }
    base <- off_pt[t]
    for (j in seq_len(Kt_minus_2)) {
      idx <- base + j # 1-based position in the flat vector
      cp_index <- j + 1L # tau_2 corresponds to j = 1
      rows[[length(rows) + 1L]] <- data.frame(
        trait = trait_lab[t],
        cutpoint_index = cp_index,
        cutpoint_label = sprintf("cutpoint_%d", cp_index),
        tau_estimate = taus[idx],
        tau_se = ses[idx],
        stringsAsFactors = FALSE
      )
    }
  }
  if (length(rows) == 0L) {
    return(out_empty)
  }
  do.call(rbind, rows)
}
