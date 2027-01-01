# gllvmTMB family constructors are deliberately small data objects. Likelihood
# behaviour belongs to the TMB engine; this file records names, links, and the
# few constructor-specific controls that the engine consumes.

.gllvm_link <- function(expr, value, unquoted, caller) {
  if (is.character(expr)) {
    candidate <- expr
  } else {
    written <- deparse1(expr)
    candidate <- if (written %in% unquoted) written else value
  }
  if (!is.character(candidate) || length(candidate) != 1L || is.na(candidate) ||
      !nzchar(candidate)) {
    cli::cli_abort(c(
      "{.fn {caller}} requires one link name.",
      ">" = "Pass a single unquoted or quoted link name, e.g. {.code {caller}(link = \"log\")}."
    ))
  }
  tryCatch(
    stats::make.link(candidate),
    error = function(e) {
      cli::cli_abort(c(
        "{.fn {caller}} does not recognise link {.val {candidate}}.",
        "i" = .gllvmTMB_cli_escape(conditionMessage(e))
      ))
    }
  )
}

.gllvm_family <- function(family, expr, value, unquoted, extra = list(),
                          full = TRUE, class = "family") {
  link <- .gllvm_link(expr, value, unquoted, paste0(family, "()"))
  out <- c(list(family = family, link = link$name), extra,
           link[c("linkfun", "linkinv")])
  if (full) {
    out <- c(out, link[c("mu.eta", "valideta", "name")], list(
      aic = function(...) NA_real_,
      initialize = expression({
        mustart <- 0.1 + y
      }),
      dev.resids = function(y, mu, wt) rep.int(0, length(y))
    ))
  }
  structure(out, class = class)
}

.gllvm_probability <- function(x, argument, caller) {
  if (is.null(x)) return(NULL)
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x) || x <= 0 || x >= 1) {
    cli::cli_abort(c(
      "{.fn {caller}} requires {.arg {argument}} to be NULL or one number strictly between 0 and 1.",
      ">" = "Omit {.arg {argument}} to use the default, or pass a single value like {.code 0.5}."
    ))
  }
  as.numeric(x)
}

.gllvm_delta <- function(caller, first, second, family, link, type = NULL,
                         p_extreme = NULL, include_p = FALSE) {
  suffix <- if (identical(type, "poisson_link_delta"))
    ", type = 'poisson-link'" else ""
  out <- list(first, second, delta = TRUE, link = link, family = family)
  if (!is.null(type)) out$type <- type
  if (include_p) out["p_extreme"] <- list(p_extreme)
  out$clean_name <- sprintf(
    "%s(link1 = '%s', link2 = '%s'%s)", caller, link[[1L]], link[[2L]], suffix
  )
  structure(out, class = "family")
}

#' Response-family constructors used by gllvmTMB
#'
#' Build family descriptors for likelihoods that are not supplied directly by
#' [stats::family()]. The descriptor records the family name, link functions,
#' and any fixed shape control consumed by [gllvmTMB()].
#'
#' @param link A single link name. The fitting engine applies the narrower
#'   family-specific link restrictions documented in [gllvmTMB()].
#' @param p_extreme `NULL` to estimate the mixture probability, or one finite
#'   number strictly between zero and one to fix it.
#' @param df `NULL` to estimate Student-t degrees of freedom, or one finite
#'   number greater than one to fix it.
#' @param p `NULL` to estimate the Tweedie power, or one finite number strictly
#'   between one and two to fix it. An estimated power stays inside about
#'   1.000006 and 1.999994. A free fit that ends within 1e-5 of either end
#'   warns (class `gllvmTMB_tweedie_p_boundary`) and names the estimate and
#'   that end. If the fitted dispersion is below 0.1, that warning also says
#'   TMB's Tweedie density accuracy degrades there. A fixed power inside that
#'   interval is stored on the same map and comes back unchanged. A fixed
#'   power outside it, and still strictly between 1 and 2, is kept at the
#'   nearer end and warns (class `gllvmTMB_tweedie_p_clamp`) with the
#'   requested power and the power used. Powers of 1 or below, or of 2 or
#'   above, are refused. The stored parameter is not a logit: a value saved
#'   before this map is reinterpreted.
#' @param link1 Link for the occurrence component of a delta model.
#' @param link2 Link for the positive component of a delta model.
#' @param type Delta construction: `"standard"` uses a binary occurrence
#'   component, while `"poisson-link"` requests the alternative Poisson-link
#'   parameterisation.
#' @export
#' @rdname families
#' @name Families
#'
#' @return
#' A `family` object. One-part descriptors contain `family`, `link`, `linkfun`,
#' and `linkinv`, plus constructor-specific metadata where applicable. Delta
#' descriptors contain their two component families and `delta = TRUE`.
#'
#' @details
#' These functions construct descriptors; successful construction does not by
#' itself mean that a route is in the dependable release core. Ordinary
#' Gaussian, Poisson, NB2, and binomial Laplace routes have the strongest
#' first-release evidence. Other families and delta, mixture, truncated,
#' ordinal, or mixed-family routes have narrower evidence. Read
#' `vignette("current-limits", package = "gllvmTMB")` before relying on one of
#' those routes.
#'
#' ## Mixed-family input
#'
#' Supply a list of descriptors when response traits use different families.
#' The data column `family` selects an element for each row. Set
#' `attr(families, "family_var")` to select a differently named column.
#'
#' **Ordering contract.** Name the list to match the selector column's
#' values, e.g. `list(gaussian = gaussian(), student = student())` --
#' matching by name is unambiguous and always accepted. An *unnamed* list is
#' matched positionally to the selector column's levels (`levels()` for a
#' factor, alphabetical `sort(unique(...))` otherwise); this is validated,
#' not merely assumed, by checking that reading against each family's own
#' name (e.g. a `"student"` level naturally means `student()`) agrees with
#' where the list put it. When the two readings agree -- which is true
#' whenever the list is already written in level order -- the fit proceeds
#' silently. When they disagree, that disagreement is precisely the
#' silent-swap failure mode: `list(student(), gaussian())` against
#' `family = rep(c("student","gaussian"), each = n)` previously paired
#' the student rows with `gaussian()` and vice versa, with no warning and a
#' converged fit; the list is refused with an error showing both
#' readings. A selector column whose values carry no name evidence at all
#' (arbitrary labels such as `"count"`/`"binary"`) still uses list order,
#' but the resolved pairing is reported once so it stays auditable.
#'
#' Ordinarily the family may vary *between* traits but not *within* one: all
#' rows of a given trait must share one family and link, and a fit that mixes
#' them stops with an error. Poisson-log with binomial-logit, for instance, is
#' not a coherent common scale merely because it converges.
#'
#' ## Integrated multi-source models (experimental)
#'
#' To integrate more than two sources -- a portal stream, digitised
#' literature records, checklists, a structured survey -- declare every
#' source and its observation law with [isdm_sources()]. The two-source
#' contract below is the two-source case of the same rule and keeps working
#' unchanged.
#'
#' ## Integrated two-source models (experimental)
#'
#' There is one admitted exception, for combining opportunistic
#' presence-only records with a structured detection/non-detection survey of
#' the same species. Here the family genuinely does vary within a trait: the
#' portal rows are Poisson-log counts and the survey rows are Bernoulli with
#' a complementary log-log link, which is what makes both arms consistent with
#' one shared underlying intensity. Poisson and Bernoulli carry no dispersion
#' parameter, so nothing per-trait becomes ambiguous.
#'
#' To reach it, the fit must match this contract exactly:
#'
#' * `family = list(gbif = poisson(), survey_pa = binomial("cloglog"))`,
#'   with `attr(family, "family_var") <- "isdm_family"`;
#' * a `source` column holding only `"gbif"` and `"survey"`, with both present;
#' * an `isdm_family` column equal to `"gbif"` on portal rows and
#'   `"survey_pa"` on survey rows.
#'
#' Within that contract an `offset()` is admitted on the cloglog arm, where it
#' is a known change-of-support (sampled area or visit effort) rather than an
#' ordinary log-rate exposure. Anything short of the full contract keeps the
#' ordinary one-family-per-trait refusal.
#'
#' Everything such a fit reports is **relative intensity**. Presence-only data
#' cannot identify absolute abundance, occupancy, or detectability, so those
#' quantities are not estimated and must not be read off the output. This
#' interface is experimental and may change.
#'
#' ## Delta defaults and compatibility wrappers
#'
#' When `link1` is omitted, standard delta constructors use `"logit"` and
#' Poisson-link constructors use `"log"`. The older
#' `delta_poisson_link_gamma()` and `delta_poisson_link_lognormal()` names remain
#' as deprecated wrappers.
#'
#' @examples
#' Beta(link = "logit")
#' ## Mixed-family example: per-row family chosen by a `family` column. Trait 1
#' ## stays Gaussian; trait 2 is recorded as presence/absence.
#' sim <- simulate_site_trait(n_sites = 40, n_species = 10, n_traits = 2,
#'                            mean_species_per_site = 5,
#'                            Lambda_B = matrix(c(0.8, 0.6), 2, 1), seed = 1)
#' dat <- sim$data
#' is_bin <- dat$trait == levels(dat$trait)[2]
#' dat$value[is_bin] <- as.integer(dat$value[is_bin] > 0)
#' dat$family <- factor(ifelse(is_bin, "binomial", "gaussian"),
#'                      levels = c("gaussian", "binomial"))
#' fit <- gllvmTMB(
#'   value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = TRUE),
#'   data   = dat,
#'   family = list(gaussian = gaussian(), binomial = binomial()),
#'   trait  = "trait",
#'   unit   = "site"
#' )
#' fit
#'
#' ## Integrated two-source model: portal counts + survey detections, one
#' ## shared ecological predictor. `dat` is long, one row per
#' ## (cell, species, source); `log_support` is log sampled area or effort,
#' ## `bias` a portal-only recording-effort covariate.
#' set.seed(1)
#' dat <- expand.grid(
#'   cell_id = factor(paste0("c", 1:60)),
#'   trait   = factor(c("sp1", "sp2")),
#'   source  = c("gbif", "survey")
#' )
#' env <- rnorm(60)  # one value per cell
#' u <- rnorm(60)    # unmeasured cell effect shared by both species
#' dat$env <- env[as.integer(dat$cell_id)]
#' dat$isdm_gbif <- as.integer(dat$source == "gbif")
#' dat$bias <- ifelse(dat$source == "gbif", rnorm(nrow(dat)), 0)
#' dat$log_support <- ifelse(dat$source == "gbif", log(2), log(0.5))
#' eta <- c(0.2, -0.1)[dat$trait] + c(0.5, -0.4)[dat$trait] * dat$env +
#'   c(0.6, 0.4)[dat$trait] * u[as.integer(dat$cell_id)] +
#'   dat$log_support + dat$isdm_gbif * (-0.3 + 0.4 * dat$bias)
#' dat$value <- ifelse(dat$source == "gbif",
#'                     rpois(nrow(dat), exp(eta)),
#'                     rbinom(nrow(dat), 1, 1 - exp(-exp(eta))))
#' dat$isdm_family <- factor(
#'   ifelse(dat$source == "gbif", "gbif", "survey_pa"),
#'   levels = c("gbif", "survey_pa")
#' )
#' isdm_fam <- list(gbif = poisson(), survey_pa = binomial(link = "cloglog"))
#' attr(isdm_fam, "family_var") <- "isdm_family"
#' fit_isdm <- gllvmTMB(
#'   value ~ 0 + trait + trait:env + trait:isdm_gbif + trait:bias +
#'     offset(log_support) + latent(0 + trait | cell_id, d = 1, unique = FALSE),
#'   data   = dat,
#'   family = isdm_fam,
#'   trait  = "trait",
#'   unit   = "cell_id"
#' )
Beta <- function(link = "logit") {
  .gllvm_family("Beta", substitute(link), link, "logit")
}

#' @export
#' @rdname families
#' @examples
#' lognormal(link = "log")
lognormal <- function(link = "log") {
  .gllvm_family("lognormal", substitute(link), link,
                c("identity", "log", "inverse"))
}

#' @export
#' @rdname families
#' @details
#' `exponential()` uses a log mean and requires finite positive measured
#' responses. In native TMB maximum likelihood with Laplace integration,
#' it uses the Gamma likelihood with the shape fixed at one. The fitted
#' family object inherits from `family`.
#' @return `exponential()` returns a family object for [gllvmTMB()].
#' @examples
#' exponential()
exponential <- function() {
  structure(stats::Gamma(link = "log"), class = c("gllvmTMB_exponential", "family"))
}

#' @keywords internal
#' @export
#' @rdname families
#' @details
#' `gengamma()` uses the Prentice parameterisation. Its fitted `gengamma_Q`
#' value controls shape; the limiting case at zero is lognormal.
#'
#' @references
#'
#' Prentice, R.L. 1974. A log gamma model and its maximum likelihood estimation.
#' Biometrika 61(3): 539–544. \doi{10.1093/biomet/61.3.539}
#'
#' @details Several constructors remain exported for compatibility although the
#' current multivariate fitter rejects them. In particular, this applies to
#' generalized-gamma, mixture, censored Poisson, truncated NB1, and most delta
#' variants. A rejected constructor is not silently mapped to another family.

gengamma <- function(link = "log") {
  .gllvm_family("gengamma", substitute(link), link,
                c("identity", "log", "inverse"))
}

#' @details Names ending in `_mix()` describe two mean components that share a
#' scale parameter. `p_extreme` is the probability assigned to the component
#' with the larger mean; leave it `NULL` to estimate that probability.
#' @references
#'
#' Thorson, J.T., Stewart, I.J., and Punt, A.E. 2011. Accounting for fish shoals
#' in single- and multi-species survey data using mixture distribution models.
#' Can. J. Fish. Aquat. Sci. 68(9): 1681–1693. \doi{10.1139/f2011-086}.

#' @export
#' @rdname families
#' @examples
#' gamma_mix(link = "log")
gamma_mix <- function(link = "log", p_extreme = NULL) {
  p_extreme <- .gllvm_probability(p_extreme, "p_extreme", "gamma_mix()")
  .gllvm_family("gamma_mix", substitute(link), link,
                c("identity", "log", "inverse"), list(p_extreme = p_extreme))
}

#' @export
#' @rdname families
#' @examples
#' lognormal_mix(link = "log")
lognormal_mix <- function(link = "log", p_extreme = NULL) {
  p_extreme <- .gllvm_probability(p_extreme, "p_extreme", "lognormal_mix()")
  .gllvm_family("lognormal_mix", substitute(link), link,
                c("identity", "log", "inverse"), list(p_extreme = p_extreme))
}

#' @export
#' @rdname families
#' @examples
#' nbinom2_mix(link = "log")
nbinom2_mix <- function(link = "log", p_extreme = NULL) {
  p_extreme <- .gllvm_probability(p_extreme, "p_extreme", "nbinom2_mix()")
  .gllvm_family("nbinom2_mix", substitute(link), link,
                c("identity", "log", "inverse"), list(p_extreme = p_extreme))
}

#' @details
#' NB2 has variance \eqn{\mu + \mu^2 / \phi}; its extra variance therefore grows
#' quadratically with the mean. As \eqn{\phi} grows the NB2 collapses to the
#' Poisson. A fit can report convergence with a trait's \eqn{\phi} pushed out
#' towards that Poisson boundary; the trait's overdispersion is then absorbed
#' by the latent loadings, inflating the shared covariance
#' \eqn{\Lambda\Lambda^\top}. Check the fitted dispersion of each trait before
#' reading the shared covariance.
#' @references
#'
#' Hilbe, J. M. 2011. Negative binomial regression. Cambridge University Press.
#' @export
#' @examples
#' nbinom2(link = "log")
#' @rdname families
nbinom2 <- function(link = "log") {
  .gllvm_family("nbinom2", substitute(link), link, "log")
}

#' @details
#' NB1 has variance \eqn{\mu(1 + \phi)}, so its extra variance grows linearly
#' with the mean.
#' @export
#' @examples
#' nbinom1(link = "log")
#' @rdname families
nbinom1 <- function(link = "log") {
  .gllvm_family("nbinom1", substitute(link), link, "log")
}

utils::globalVariables(".phi") ## avoid R CMD check NOTE

#' @export
#' @examples
#' truncated_poisson(link = "log")
#' @rdname families
truncated_poisson <- function(link = "log") {
  out <- .gllvm_family("truncated_poisson", substitute(link), link, "log",
                       full = FALSE)
  out$linkinv <- function(eta) {
    mu <- exp(eta)
    mu / (-expm1(-mu))
  }
  out
}

#' @export
#' @examples
#' truncated_nbinom2(link = "log")
#' @rdname families
truncated_nbinom2 <- function(link = "log") {
  out <- .gllvm_family("truncated_nbinom2", substitute(link), link, "log",
                       full = FALSE)
  out$linkinv <- function(eta, phi = NULL) {
    if (is.null(phi)) phi <- .phi
    mu <- exp(eta)
    log_p_zero <- -phi * log1p(mu / phi)
    mu / (-expm1(log_p_zero))
  }
  out
}

#' @export
#' @examples
#' truncated_nbinom1(link = "log")
#' @rdname families
truncated_nbinom1 <- function(link = "log") {
  out <- .gllvm_family("truncated_nbinom1", substitute(link), link, "log",
                       full = FALSE)
  out$linkinv <- function(eta, phi = NULL) {
    if (is.null(phi)) phi <- .phi
    mu <- exp(eta)
    log_p_zero <- -(mu / phi) * log1p(phi)
    mu / (-expm1(log_p_zero))
  }
  out
}

#' @export
#' @details
#' `student()` estimates degrees of freedom unless `df` is supplied.
#' @rdname families
#' @examples
#' student(link = "identity") # estimate df
#' student(link = "identity", df = 3) # fix df at 3
student <- function(link = "identity", df = NULL) {
  if (!is.null(df) &&
      (!is.numeric(df) || length(df) != 1L || !is.finite(df) || df <= 1)) {
    cli::cli_abort(c(
      "student(): {.code df} must be one finite number greater than 1 (got {df}).",
      ">" = "Pass e.g. {.code df = 3}, or omit {.arg df} to estimate it."
    ))
  }

  if (is.null(df)) {
    cli::cli_inform("Student-t degrees of freedom parameter will be estimated. This used to be fixed at 3 by default. To fix it, supply a value to `df` (e.g., `df = 3`).")
  } else {
    cli::cli_inform("Student-t degrees of freedom parameter fixed at {df}. To estimate it, set `df = NULL`.")
  }

  .gllvm_family("student", substitute(link), link,
                c("identity", "log", "inverse"), list(df = df))
}

#' @export
#' @examples
#' tweedie(link = "log")
#' @rdname families
tweedie <- function(link = "log", p = NULL) {
  if (!is.null(p) &&
      (!is.numeric(p) || length(p) != 1L || !is.finite(p) || p <= 1 || p >= 2)) {
    cli::cli_abort(c(
      "tweedie(): {.code p} (the power) must be a single number strictly between 1 and 2 (got {p}).",
      ">" = "Pass e.g. {.code p = 1.5}, or omit {.arg p} to estimate it."
    ))
  }
  .gllvm_family("tweedie", substitute(link), link, c("log", "identity"),
                list(p = p))
}

## Smooth bound on an estimated Tweedie power (#1365).
##
## p = p_lo + (p_hi - p_lo) * s(theta),
## s(theta) = 1/2 * (1 + t),
## t = theta / sqrt(1 + theta^2).
## t is computed as (theta/m) / sqrt((1/m)^2 + (theta/m)^2) with
## m = max(1, |theta|). The unscaled product theta^2 overflows once
## |theta| exceeds about 1e154, and theta/Inf is then 0, which sends p
## to the middle of the interval.
## p_lo = 1 + plogis(-12), p_hi = 1 + plogis(12).
##
## The same expression is gll_tweedie_p in src/gllvmTMB.cpp and
## va_r3_tweedie_p in inst/tmb/gllvmTMB_va_r3.cpp. s(theta) is in (0, 1)
## for every finite theta and its derivative does not reach 0 in exact
## arithmetic, so there is no flat region. Logit 12 is the largest
## symmetric limit at which TMB's dtweedie stayed within relative error
## 1e-6 of tweedie::dtweedie on the declared grid (phi >= 0.1, mu up to
## 50, y up to 100).
.gllvmTMB_tweedie_p_logit_limit <- function() 12

.gllvmTMB_tweedie_p_bounds <- function() {
  L <- .gllvmTMB_tweedie_p_logit_limit()
  c(lo = 1 + stats::plogis(-L), hi = 1 + stats::plogis(L))
}

.gllvmTMB_tweedie_p_boundary_distance <- function() 1e-5

## Finite stand-in for a pin that sits on an endpoint. The forward map
## reaches the endpoint only as |theta| goes to infinity. 1e8 lands
## within 1e-16 of the endpoint, inside the 1e-8 comparison used for a
## clamped pin.
.gllvmTMB_tweedie_bound_theta <- function(upper) {
  if (isTRUE(upper)) 1e8 else -1e8
}

.gllvmTMB_tweedie_p_frac <- function(theta) {
  u <- as.numeric(theta)
  a <- abs(u)
  m <- ifelse(a > 1, a, 1)
  uu <- u / m
  v <- 1 / m
  uu / sqrt(v * v + uu * uu)
}

.gllvmTMB_tweedie_p <- function(theta) {
  b <- .gllvmTMB_tweedie_p_bounds()
  t <- .gllvmTMB_tweedie_p_frac(theta)
  b[["lo"]] + (b[["hi"]] - b[["lo"]]) * 0.5 * (1 + t)
}

## Inverse of .gllvmTMB_tweedie_p on the open interval (p_lo, p_hi).
## There is no clip. A power outside that interval is not representable
## and this returns a non-finite value. A user pin is clamped, and
## warned, before this is called.
.gllvmTMB_tweedie_theta <- function(p) {
  b <- .gllvmTMB_tweedie_p_bounds()
  width <- b[["hi"]] - b[["lo"]]
  s <- (as.numeric(p) - b[["lo"]]) / width
  out <- rep(NA_real_, length(s))
  ok <- is.finite(s) & s > 0 & s < 1
  if (any(ok)) {
    out[ok] <- (2 * s[ok] - 1) / (2 * sqrt(s[ok] * (1 - s[ok])))
  }
  ## The endpoints are not a finite theta. Outside the interval is NA,
  ## not a clipped interior value.
  out[is.finite(s) & s == 0] <- -Inf
  out[is.finite(s) & s == 1] <- Inf
  out
}

.tweedie_warn_p_clamped <- function(p_requested, p_used) {
  b <- .gllvmTMB_tweedie_p_bounds()
  p_req <- sprintf("%.6f", p_requested)
  p_got <- sprintf("%.6f", p_used)
  p_lo <- sprintf("%.6f", b[["lo"]])
  p_hi <- sprintf("%.6f", b[["hi"]])
  cli::cli_warn(
    c(
      "Requested Tweedie power {.code p = {p_req}} is outside [{p_lo}, {p_hi}].",
      "i" = "The fit uses {.code p = {p_got}}.",
      "i" = "Pass a power inside that range, or omit {.arg p} to estimate it."
    ),
    class = "gllvmTMB_tweedie_p_clamp"
  )
  invisible(p_used)
}

## `p` may contain NA for traits that are not pinned. One warning per
## distinct requested power. The accepted fixed range is the same pair
## .gllvmTMB_tweedie_p_bounds() uses for an estimated power. An in-range
## power is stored with .gllvmTMB_tweedie_theta, so the reported power
## equals the request. qlogis(p - 1) is not the storage: under this map
## that value turns a fixed 1.7 into about 1.823. A power outside the
## interval is stored at the nearer end. There is no silent clip.
## Laplace, MSPL and VA read this same vector.
.tweedie_pinned_theta <- function(p, warn = TRUE) {
  theta <- p
  warned_p <- character()
  b <- .gllvmTMB_tweedie_p_bounds()
  for (t in which(!is.na(p))) {
    p_t <- p[[t]]
    outside <- is.finite(p_t) && (p_t < b[["lo"]] || p_t > b[["hi"]])
    if (outside) {
      upper <- p_t > b[["hi"]]
      p_used <- if (upper) unname(b[["hi"]]) else unname(b[["lo"]])
      theta[[t]] <- .gllvmTMB_tweedie_bound_theta(upper)
      if (isTRUE(warn)) {
        key <- sprintf("%.10f", p_t)
        if (!key %in% warned_p) {
          .tweedie_warn_p_clamped(p_t, p_used)
          warned_p <- c(warned_p, key)
        }
      }
    } else {
      th <- .gllvmTMB_tweedie_theta(p_t)
      if (!is.finite(th)) th <- .gllvmTMB_tweedie_bound_theta(p_t > 1.5)
      theta[[t]] <- th
    }
  }
  theta
}

## Warn when a free Tweedie power ends within 1e-5 of either smooth bound.
## A mapped-off entry (factor NA), including a user-pinned p, is not free.
## A missing map means every entry is free.
.gllvmTMB_warn_tweedie_p_boundary <- function(fit) {
  p <- fit$report$p_tweedie
  if (is.null(p)) return(invisible(integer(0)))
  p <- as.numeric(p)
  map <- fit$tmb_map$logit_p_tweedie
  free <- if (is.null(map)) {
    rep(TRUE, length(p))
  } else {
    !is.na(suppressWarnings(as.integer(map)))
  }
  if (length(free) != length(p)) free <- rep(TRUE, length(p))
  b <- .gllvmTMB_tweedie_p_bounds()
  dist <- .gllvmTMB_tweedie_p_boundary_distance()
  hit <- which(free & is.finite(p) & (p <= b[["lo"]] + dist | p >= b[["hi"]] - dist))
  if (length(hit) == 0L) return(invisible(integer(0)))
  lines <- vapply(hit, function(i) {
    upper <- p[[i]] >= b[["hi"]] - dist
    sprintf(
      "trait %d: estimated Tweedie power p = %.12f is within 1e-05 of the %s bound %.12f",
      i, p[[i]], if (upper) "upper" else "lower",
      if (upper) b[["hi"]] else b[["lo"]]
    )
  }, character(1))
  phi <- fit$report$phi_tweedie
  low_phi <- FALSE
  if (!is.null(phi)) {
    phi <- suppressWarnings(as.numeric(phi))
    checked <- if (length(phi) == 1L) phi else phi[hit]
    low_phi <- any(is.finite(checked) & checked < 0.1)
  }
  msg <- c(
    "An estimated Tweedie power ended at the smooth bound.",
    stats::setNames(lines, rep("i", length(lines))),
    "i" = "TMB's density is not reliable closer to 1 or 2. The estimate is the bound the fit reached, not a power of 1 or 2."
  )
  if (isTRUE(low_phi)) {
    msg <- c(
      msg,
      "i" = "Fitted dispersion is below 0.1. TMB's Tweedie density accuracy degrades there."
    )
  }
  msg <- c(
    msg,
    ">" = "Fix {.code p} with {.code tweedie(p = ...)} when a power in the interior is known, or treat this fit as a boundary fit."
  )
  cli::cli_warn(msg, class = "gllvmTMB_tweedie_p_boundary")
  invisible(hit)
}


#' @details
#' \code{censored_poisson()} is a right-censored Poisson family (log link
#' only): each row is either an ordinary observed count, or is only known
#' to satisfy \code{Y >= C} for some censoring limit \code{C} (e.g. a
#' detection ceiling). Supply the response as \code{cbind(y, censored) ~
#' ...}, where column 1 is the observed count (uncensored rows) or the
#' censoring limit \code{C} (censored rows; a whole number of at least 1),
#' and column 2 is a strict
#' \code{\{0, 1\}} right-censoring indicator per row. A plain \code{y ~
#' ...} response is also accepted and treats every row as uncensored
#' (identical to \code{\link{poisson}()}). Left-censoring and
#' interval-censoring are \strong{not} supported -- right-censoring only.
#' \code{fitted()}/\code{predict(type = "response")} report the mean of
#' the underlying uncensored Poisson process (\code{exp(eta)}), not a
#' censoring-adjusted expectation, matching how \code{\link{truncated_poisson}()}
#' reports its untruncated mean.
#' @export
#' @examples
#' censored_poisson(link = "log")
#' ## A small simulated rank-1 GLLVM fit with one right-censored trait
#' ## (censoring limit C = 6).
#' set.seed(1)
#' n_site <- 100L
#' n_trait <- 3L
#' u <- rnorm(n_site)
#' lambda <- c(0.6, -0.5, 0.4)
#' beta <- c(1.2, 0.9, 1.4)
#' C <- 6
#' eta <- outer(u, lambda) + matrix(beta, n_site, n_trait, byrow = TRUE)
#' mu <- exp(eta)
#' y_true <- matrix(rpois(n_site * n_trait, mu), n_site, n_trait)
#' censored <- y_true >= C
#' y_obs <- ifelse(censored, C, y_true)
#' dat <- data.frame(
#'   site     = factor(rep(seq_len(n_site), n_trait)),
#'   trait    = factor(rep(seq_len(n_trait), each = n_site)),
#'   y        = as.vector(y_obs),
#'   censored = as.integer(as.vector(censored))
#' )
#' fit <- gllvmTMB(
#'   cbind(y, censored) ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
#'   data = dat, family = censored_poisson(), trait = "trait", unit = "site"
#' )
#' fit
#' @rdname families
censored_poisson <- function(link = "log") {
  .gllvm_family("censored_poisson", substitute(link), link, "log", full = FALSE)
}

#' @details
#' \code{zi_poisson()}, \code{zi_nbinom2()}, and \code{zi_binomial()} are
#' TRUE zero-inflation mixtures: the count process (log-link mean, or
#' logit-link probability for \code{zi_binomial()}) is active at every
#' observation, including \code{y = 0}, on top of a per-trait,
#' intercept-only structural-zero probability \code{zi} (logit link, no
#' covariates and no random effects on the zero part). This is different
#' from \code{\link{delta_lognormal}()}/\code{\link{delta_gamma}()}, which
#' are hurdle models -- a strictly positive component conditional on
#' presence, with no second zero-generating process (see
#' \code{vignette("current-limits", package = "gllvmTMB")} for guidance on
#' choosing between these models). \strong{Boundary:} the count process (its fixed
#' effects, \code{\link{latent}()} structure, and every correlation gllvmTMB
#' reports) is conditional on the non-structural component; \code{zi} itself
#' carries no covariates, no random effects, and no reported interval.
#' \code{zi_nbinom2()} reuses the ordinary \code{\link{nbinom2}()} per-trait
#' dispersion convention (not a shared scalar across traits).
#' \code{zi_binomial()} requires multi-trial data (\code{cbind(successes,
#' failures)} or a trials column) with at least one row per trait carrying
#' \code{n_trials >= 2}; single-trial (0/1) responses do not identify the
#' mixture and are refused with \code{\link{binomial}()} named as the
#' working alternative.
#' @export
#' @examples
#' ## A small simulated rank-1 GLLVM fit in which a quarter of the counts are
#' ## structural zeros.
#' set.seed(1)
#' n_site <- 100L
#' n_trait <- 3L
#' u <- rnorm(n_site)
#' lambda <- c(0.6, -0.5, 0.4)
#' beta <- c(1.2, 0.9, 1.4)
#' pi_true <- 0.25
#' eta <- outer(u, lambda) + matrix(beta, n_site, n_trait, byrow = TRUE)
#' mu <- exp(eta)
#' z <- matrix(rbinom(n_site * n_trait, 1L, 1 - pi_true), n_site, n_trait)
#' y <- matrix(rpois(n_site * n_trait, mu), n_site, n_trait) * z
#' dat <- data.frame(
#'   site  = factor(rep(seq_len(n_site), n_trait)),
#'   trait = factor(rep(seq_len(n_trait), each = n_site)),
#'   y     = as.vector(y)
#' )
#' fit <- gllvmTMB(
#'   y ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE),
#'   data = dat, family = zi_poisson(), trait = "trait", unit = "site"
#' )
#' fit$report$zi  # per-trait fitted structural-zero probability
#' @rdname families
zi_poisson <- function(link = "log") {
  .gllvm_family("zi_poisson", substitute(link), link, "log", full = FALSE)
}

#' @export
#' @rdname families
zi_nbinom2 <- function(link = "log") {
  .gllvm_family("zi_nbinom2", substitute(link), link, "log", full = FALSE)
}

#' @export
#' @rdname families
zi_binomial <- function(link = "logit") {
  .gllvm_family("zi_binomial", substitute(link), link, "logit", full = FALSE)
}

#' @export
#' @importFrom stats Gamma binomial
#' @examples
#' delta_gamma()
#' @rdname families
#' @references
#' Thorson, J.T. 2018. Three problems with the conventional delta-model for
#' biomass sampling data, and a computationally efficient alternative. Canadian
#' Journal of Fisheries and Aquatic Sciences, 75(9), 1369-1382.
#' \doi{10.1139/cjfas-2017-0266}

delta_gamma <- function(link1,
  link2 = "log", type = c("standard", "poisson-link")) {
  type <- match.arg(type)
  l1 <- if (missing(link1)) if (type == "standard") "logit" else "log" else
    .gllvm_link(substitute(link1), link1,
                c("logit", "probit", "cloglog", "cauchit", "log"),
                "delta_gamma()")$name
  l2 <- .gllvm_link(substitute(link2), link2,
                    c("identity", "log", "inverse"), "delta_gamma()")$name
  .gllvm_delta(
    "delta_gamma", stats::binomial(link = l1), stats::Gamma(link = l2),
    c("binomial", "Gamma"), c(l1, l2),
    if (type == "standard") "standard" else "poisson_link_delta"
  )
}

#' @export
#' @examples
#' delta_gamma_mix()
#' @rdname families
delta_gamma_mix <- function(link1 = "logit", link2 = "log", p_extreme = NULL) {
  l1 <- .gllvm_link(substitute(link1), link1,
                    c("logit", "probit", "cloglog", "cauchit"),
                    "delta_gamma_mix()")$name
  l2 <- .gllvm_link(substitute(link2), link2,
                    c("identity", "log", "inverse"),
                    "delta_gamma_mix()")$name
  p_extreme <- .gllvm_probability(p_extreme, "p_extreme", "delta_gamma_mix()")
  .gllvm_delta(
    "delta_gamma_mix", stats::binomial(link = l1),
    gamma_mix(link = l2), c("binomial", "gamma_mix"), c(l1, l2),
    p_extreme = p_extreme, include_p = TRUE
  )
}

#' @export
#' @examples
#' delta_gengamma()
#' @rdname families
delta_gengamma <- function(link1,
  link2 = "log", type = c("standard", "poisson-link")) {
  type <- match.arg(type)
  l1 <- if (missing(link1)) if (type == "standard") "logit" else "log" else
    .gllvm_link(substitute(link1), link1,
                c("logit", "probit", "cloglog", "cauchit", "log"),
                "delta_gengamma()")$name
  l2 <- .gllvm_link(substitute(link2), link2,
                    c("identity", "log", "inverse"), "delta_gengamma()")$name
  .gllvm_delta(
    "delta_gengamma", stats::binomial(link = l1), gengamma(link = l2),
    c("binomial", "gengamma"), c(l1, l2),
    if (type == "standard") "standard" else "poisson_link_delta"
  )
}

#' @export
#' @examples
#' delta_lognormal()
#' @rdname families
delta_lognormal <- function(link1,
  link2 = "log", type = c("standard", "poisson-link")) {
  type <- match.arg(type)
  l1 <- if (missing(link1)) if (type == "standard") "logit" else "log" else
    .gllvm_link(substitute(link1), link1,
                c("logit", "probit", "cloglog", "cauchit", "log"),
                "delta_lognormal()")$name
  l2 <- .gllvm_link(substitute(link2), link2,
                    c("identity", "log", "inverse"), "delta_lognormal()")$name
  .gllvm_delta(
    "delta_lognormal", stats::binomial(link = l1), lognormal(link = l2),
    c("binomial", "lognormal"), c(l1, l2),
    if (type == "standard") "standard" else "poisson_link_delta"
  )
}

#' @export
#' @examples
#' delta_lognormal_mix()
#' @rdname families
delta_lognormal_mix <- function(link1, link2 = "log", type = c("standard", "poisson-link"), p_extreme = NULL) {
  type <- match.arg(type)
  l1 <- if (missing(link1)) if (type == "standard") "logit" else "log" else
    .gllvm_link(substitute(link1), link1,
                c("logit", "probit", "cloglog", "cauchit", "log"),
                "delta_lognormal_mix()")$name
  l2 <- .gllvm_link(substitute(link2), link2,
                    c("identity", "log", "inverse"),
                    "delta_lognormal_mix()")$name
  p_extreme <- .gllvm_probability(
    p_extreme, "p_extreme", "delta_lognormal_mix()"
  )
  .gllvm_delta(
    "delta_lognormal_mix", stats::binomial(link = l1), lognormal(link = l2),
    c("binomial", "lognormal_mix"), c(l1, l2),
    if (type == "standard") "standard" else "poisson_link_delta",
    p_extreme, TRUE
  )
}

#' @export
#' @examples
#' delta_truncated_nbinom2()
#' @rdname families
delta_truncated_nbinom2 <- function(link1 = "logit", link2 = "log") {
  l1 <- .gllvm_link(substitute(link1), link1,
                    c("logit", "probit", "cloglog", "cauchit"),
                    "delta_truncated_nbinom2()")$name
  l2 <- .gllvm_link(substitute(link2), link2, "log",
                    "delta_truncated_nbinom2()")$name
  .gllvm_delta(
    "delta_truncated_nbinom2", stats::binomial(link = l1),
    truncated_nbinom2(link = l2), c("binomial", "truncated_nbinom2"),
    c(l1, l2)
  )
}

#' @export
#' @examples
#' delta_truncated_nbinom1()
#' @rdname families
delta_truncated_nbinom1 <- function(link1 = "logit", link2 = "log") {
  l1 <- .gllvm_link(substitute(link1), link1,
                    c("logit", "probit", "cloglog", "cauchit"),
                    "delta_truncated_nbinom1()")$name
  l2 <- .gllvm_link(substitute(link2), link2, "log",
                    "delta_truncated_nbinom1()")$name
  .gllvm_delta(
    "delta_truncated_nbinom1", stats::binomial(link = l1),
    truncated_nbinom1(link = l2), c("binomial", "truncated_nbinom1"),
    c(l1, l2)
  )
}

#' @rdname families
#' @export
#' @keywords internal
delta_poisson_link_gamma <- function(link1 = "log", link2 = "log") {
  if (!identical(link1, "log") || !identical(link2, "log")) {
    cli::cli_abort(c(
      "The deprecated Poisson-link wrapper accepts only log links.",
      ">" = "Use {.code delta_gamma(link1 = \"logit\", link2 = \"log\", type = \"poisson-link\")} directly instead."
    ))
  }
  lifecycle::deprecate_warn("0.4.2.9000", "delta_poisson_link_gamma()", "delta_gamma(type)")
  delta_gamma(link1 = "logit", link2 = "log", type = "poisson-link")
}

#' @rdname families
#' @export
#' @keywords internal
delta_poisson_link_lognormal <- function(link1 = "log", link2 = "log") {
  if (!identical(link1, "log") || !identical(link2, "log")) {
    cli::cli_abort(c(
      "The deprecated Poisson-link wrapper accepts only log links.",
      ">" = "Use {.code delta_lognormal(link1 = \"logit\", link2 = \"log\", type = \"poisson-link\")} directly instead."
    ))
  }
  lifecycle::deprecate_warn("0.4.2.9000", "delta_poisson_link_lognormal()", "delta_lognormal(type)")
  delta_lognormal(link1 = "logit", link2 = "log", type = "poisson-link")
}

#' @export
#' @examples
#' betabinomial(link = "logit")
#' @rdname families
betabinomial <- function(link = "logit") {
  # The compiled likelihood (family id 8) forms the mean with invlogit.
  # Recognise cloglog so an unquoted name still reaches this refusal,
  # rather than being offered as a link the fitter can fit.
  link_name <- .gllvm_link(substitute(link), link, c("logit", "cloglog"),
                           "betabinomial()")$name
  if (!identical(link_name, "logit")) {
    cli::cli_abort(c(
      "{.fn betabinomial} supports only the logit link.",
      "i" = "Received {.val {link_name}}.",
      ">" = "Pass {.code link = \"logit\"} (the default)."
    ))
  }
  .gllvm_family("betabinomial", "logit", "logit", "logit")
}


#' @export
#' @examples
#' delta_beta()
#' @rdname families
delta_beta <- function(link1 = "logit", link2 = "logit") {
  l1 <- .gllvm_link(substitute(link1), link1,
                    c("logit", "probit", "cloglog", "cauchit"),
                    "delta_beta()")$name
  l2 <- .gllvm_link(substitute(link2), link2, "logit", "delta_beta()")$name
  .gllvm_delta(
    "delta_beta", stats::binomial(link = l1), Beta(link = l2),
    c("binomial", "Beta"), c(l1, l2)
  )
}

#' Ordinal-probit threshold family for the multivariate engine
#'
#' The Wright/Falconer/Dempster-Lerner threshold model for K-category
#' ordinal data with K >= 3, fitted on the latent (probit) scale. The
#' latent variable representation is \eqn{y^* = \eta + \varepsilon},
#' with \eqn{\varepsilon \sim N(0, 1)} and the observed category
#' \eqn{y = k} iff \eqn{\tau_{k-1} < y^* \le \tau_k}, using cutpoints
#' \eqn{\tau_0 = -\infty}, \eqn{\tau_1 = 0} (fixed for identifiability),
#' \eqn{\tau_2, \ldots, \tau_{K-1}}, \eqn{\tau_K = +\infty}. A
#' K-category trait therefore estimates K - 2 free cutpoints.
#'
#' Because \eqn{\varepsilon} has unit variance by construction, the
#' link-residual variance \eqn{\sigma^2_d = 1} *exactly* (no trigamma
#' correction needed). This fixes the ordinal liability scale; it does not make
#' an ordinal response directly comparable with an observed continuous response
#' without an explicit scale definition. In the special two-component model
#' containing only phylogenetic variance plus the unit probit residual, the
#' liability-scale ratio is
#' \eqn{H^2 = \sigma^2_{\text{phy}} / (\sigma^2_{\text{phy}} + 1)}.
#' Any additional fitted variance component belongs in the denominator, so do
#' not use that shortcut for richer models.
#'
#' Hadfield (2015) eqn 10 shows that the K = 2 case reduces exactly to
#' `binomial(link = "probit")`, so use `binomial()` for binary outcomes
#' and `ordinal_probit()` for K >= 3.
#'
#' Convention: the engine follows Hadfield's notation (\eqn{\tau_1 = 0}
#' fixed, K - 2 free cutpoints reported as `cutpoint_2`, ...,
#' `cutpoint_{K-1}`). This differs from `brms::cumulative()`, which
#' reports K - 1 cutpoints as `Intercept[1..K-1]`.
#'
#' Cross-engine note: `gllvmTMB`'s `ordinal_probit()` is a probit
#' threshold model (unit latent variance; Hadfield 2015), whereas
#' `GLLVModels.jl`'s ordinal family is a cumulative-*logit* model. Cutpoints
#' and loadings therefore live on different link scales (differing by a
#' factor of roughly \eqn{\pi / \sqrt{3}}) and must not be compared
#' across engines at machine tolerance; the `engine = "julia"` bridge
#' maps probit to probit and does not route a logit ordinal response.
#'
#' @details
#' The per-cell log-probability is floored at `log(1e-300)` only to avoid
#' `-Inf` from underflow; this does not change fits in the ordinary range.
#'
#' **Order of the categories.** The categories of a factor response are its
#' `levels()`, in that order, for ordered and unordered factors alike. In wide
#' [traits()] data each trait uses the levels of its own column. In long data
#' all traits share one response column, so its `levels()` must be in the right
#' order for every trait; combining factors with different levels (for example
#' with [c()] or `pivot_longer()`) can change the order, so check it with
#' `levels()`. Text that is not made of numbers has no known order and stops
#' with an error.
#'
#' **Unobserved top category.** For each ordinal trait the engine sets K from
#' the largest observed response (masked rows do not count). If the highest
#' category in your coding never appears, the fit uses a smaller K and
#' estimates nothing for that category. When the response is a factor, the fit
#' warns (class `gllvmTMB_ordinal_unused_top_level`) and names the unused top
#' levels, and [check_gllvmTMB()] shows an `ordinal_unused_top_level_<trait>`
#' row. Integer codes do not say how many categories were intended, so for an
#' integer response the smaller K is used without a warning: this remains a
#' known limitation. Empty *intermediate* categories are warned at fit time for
#' both. Before fitting, merge an unused top level into a neighbour or recode
#' to consecutive integers `1..K` so every level you intend to model has at
#' least one observation. The `boundary_ordinal_cutpoint` flag in
#' [check_gllvmTMB()] covers a collapsed intermediate cutpoint only.
#'
#' @param link Always `"probit"`; provided for API symmetry with the
#'   other family constructors.
#'
#' @return A family object with class `c("ordinal_probit", "family")`.
#'   The cutpoints are estimated as part of the model fit; recover them
#'   with [extract_cutpoints()].
#'
#' @references
#' Dempster, E. R. and Lerner, I. M. (1950). Heritability of threshold
#'   characters. *Genetics* 35:212-236.
#'
#' Falconer, D. S. and Mackay, T. F. C. (1996). *Introduction to
#'   Quantitative Genetics*, 4th ed. Longman.
#'
#' Felsenstein, J. (2005). Using the quantitative genetic threshold
#'   model for inferences between and within species. *Phil. Trans. R.
#'   Soc. B* 360:1427-1434.
#'
#' Felsenstein, J. (2012). A comparative method for both discrete and
#'   continuous characters using the threshold model. *Am. Nat.*
#'   179:145-156.
#'
#' Hadfield, J. D. (2015). Increasing the efficiency of MCMC for
#'   hierarchical phylogenetic models of categorical traits using
#'   reduced mixed models. *Methods Ecol. Evol.* 6:706-714.
#'   \doi{10.1111/2041-210X.12354}
#'
#' Mizuno, A. *et al.* (2025). Phylogenetic comparative methods for
#'   threshold traits. *J. Evol. Biol.* 38(12):1699-1712.
#'
#' @seealso [extract_cutpoints()] to recover \eqn{\tau_2, \ldots,
#'   \tau_{K-1}} after fitting.
#'
#' @export
#' @examples
#' ordinal_probit()
ordinal_probit <- function(link = "probit") {
  link_name <- .gllvm_link(substitute(link), link, "probit",
                           "ordinal_probit()")$name
  if (!identical(link_name, "probit")) {
    cli::cli_abort(c(
      "{.fn ordinal_probit} supports only the probit link.",
      ">" = "Omit {.arg link} to use the default {.code \"probit\"}."
    ))
  }
  .gllvm_family("ordinal_probit", "probit", "probit", "probit",
                full = FALSE, class = c("ordinal_probit", "family"))
}

#' Ordinal-logit threshold family for the multivariate engine
#'
#' The cumulative-**logit** analogue of [ordinal_probit()]: the same
#' Wright/Falconer/Dempster-Lerner threshold model for K-category ordinal
#' data with K >= 3, fitted on the latent (logistic) scale instead of the
#' probit scale. The latent variable representation is
#' \eqn{y^* = \eta + \varepsilon}, with \eqn{\varepsilon \sim
#' \text{Logistic}(0, 1)} and the observed category \eqn{y = k} iff
#' \eqn{\tau_{k-1} < y^* \le \tau_k}, using cutpoints \eqn{\tau_0 =
#' -\infty}, \eqn{\tau_1 = 0} (fixed for identifiability), \eqn{\tau_2,
#' \ldots, \tau_{K-1}}, \eqn{\tau_K = +\infty}. A K-category trait
#' therefore estimates K - 2 free cutpoints, reconstructed and reported
#' via the SAME [extract_cutpoints()] convention as `ordinal_probit()`.
#'
#' Because the standard logistic distribution has variance
#' \eqn{\pi^2 / 3}, the link-residual variance
#' \eqn{\sigma^2_d = \pi^2 / 3} *exactly* -- the logit analogue of
#' `ordinal_probit()`'s \eqn{\sigma^2_d = 1}. As with `ordinal_probit()`,
#' this fixes the ordinal liability scale; it does not by itself make
#' estimates directly comparable with an observed continuous response.
#'
#' The K = 2 case reduces exactly to `binomial(link = "logit")`, the
#' logit analogue of the probit family's Hadfield (2015) eqn 10 reduction
#' (`ordinal_probit()` with K = 2 reduces to `binomial(link = "probit")`).
#' Use `binomial()` for binary outcomes and `ordinal_logit()` for K >= 3.
#'
#' \strong{Not to be confused with `cumulative_logit()`.}
#' [cumulative_logit()] is an unrelated \emph{predictor}-model family tag
#' consumed by `impute_model(family = cumulative_logit())` for an ORDERED
#' CATEGORICAL missing covariate inside `mi()`; it declares no response
#' family and never appears in the top-level `family = ` argument of
#' [gllvmTMB()]. `ordinal_logit()`, declared here, is a RESPONSE family
#' for [gllvmTMB()]'s `family = ` argument, exactly parallel to
#' `ordinal_probit()`. Both happen to use a cumulative-logit cell
#' probability, but one models a missing predictor's marginal distribution
#' and the other models the observed multivariate response; they are not
#' interchangeable and share no code path.
#'
#' Cross-engine note: `GLLVModels.jl`'s ordinal family is a cumulative-logit
#' model, so `ordinal_logit()` is the gllvmTMB family that is directly
#' comparable to it on the link scale (unlike `ordinal_probit()`, which
#' differs by a factor of roughly \eqn{\pi / \sqrt{3}}; see the
#' cross-engine note on [ordinal_probit()]).
#'
#' @details
#' The per-cell log-probability is floored at `log(1e-300)` only to avoid
#' `-Inf` from underflow; this does not change fits in the ordinary range.
#'
#' **Order of the categories.** The categories of a factor response are its
#' `levels()`, in that order, for ordered and unordered factors alike. In wide
#' [traits()] data each trait uses the levels of its own column. In long data
#' all traits share one response column, so its `levels()` must be in the right
#' order for every trait; combining factors with different levels (for example
#' with [c()] or `pivot_longer()`) can change the order, so check it with
#' `levels()`. Text that is not made of numbers has no known order and stops
#' with an error.
#'
#' **Unobserved top category.** For each ordinal trait the engine sets K from
#' the largest observed response (masked rows do not count). If the highest
#' category in your coding never appears, the fit uses a smaller K and
#' estimates nothing for that category. When the response is a factor, the fit
#' warns (class `gllvmTMB_ordinal_unused_top_level`) and names the unused top
#' levels, and [check_gllvmTMB()] shows an `ordinal_unused_top_level_<trait>`
#' row. Integer codes do not say how many categories were intended, so for an
#' integer response the smaller K is used without a warning: this remains a
#' known limitation. Empty *intermediate* categories are warned at fit time for
#' both. Before fitting, merge an unused top level into a neighbour or recode
#' to consecutive integers `1..K` so every level you intend to model has at
#' least one observation. The `boundary_ordinal_cutpoint` flag in
#' [check_gllvmTMB()] covers a collapsed intermediate cutpoint only.
#'
#' @param link Always `"logit"`; provided for API symmetry with the
#'   other family constructors.
#'
#' @return A family object with class `c("ordinal_logit", "family")`.
#'   The cutpoints are estimated as part of the model fit; recover them
#'   with [extract_cutpoints()].
#'
#' @references
#' Hadfield, J. D. (2015). Increasing the efficiency of MCMC for
#'   hierarchical phylogenetic models of categorical traits using
#'   reduced mixed models. *Methods Ecol. Evol.* 6:706-714.
#'   \doi{10.1111/2041-210X.12354}
#'
#' @seealso [ordinal_probit()] for the probit threshold family;
#'   [extract_cutpoints()] to recover \eqn{\tau_2, \ldots, \tau_{K-1}}
#'   after fitting; [cumulative_logit()] for the UNRELATED
#'   missing-predictor family of the same name shape.
#'
#' @export
#' @examples
#' ordinal_logit()
ordinal_logit <- function(link = "logit") {
  link_name <- .gllvm_link(substitute(link), link, "logit",
                           "ordinal_logit()")$name
  if (!identical(link_name, "logit")) {
    cli::cli_abort(c(
      "{.fn ordinal_logit} supports only the logit link.",
      "i" = "Use {.fn ordinal_probit} for the probit link."
    ))
  }
  .gllvm_family("ordinal_logit", "logit", "logit", "logit",
                full = FALSE, class = c("ordinal_logit", "family"))
}

#' Multinomial (baseline-category logit) family
#'
#' Baseline-category logit / softmax family for a single \strong{unordered}
#' categorical response with \eqn{K \ge 3} categories. For a categorical trait
#' with categories \eqn{1, \ldots, K} and reference category 1, the model is
#' \eqn{\eta_{k} = \beta_{0k} + x^\top \beta_k} for \eqn{k = 2, \ldots, K} with
#' \eqn{\eta_1 \equiv 0}, and
#' \eqn{\Pr(y = k) = \exp(\eta_k) / \sum_j \exp(\eta_j)} (softmax). It recovers
#' the \eqn{(K-1)} per-category intercepts and slopes as contrasts against the
#' reference category.
#'
#' @details
#' This is a \strong{response} family and must not be confused with the
#' \code{\link{categorical}()} constructor, which is a missing-\emph{predictor}
#' imputation family. Because an unordered categorical response spans
#' \eqn{K-1} latent liability dimensions rather than one, the admitted
#' structured-term surface is bounded and every cell below was decided by a
#' signed recovery campaign, not construction alone.
#'
#' \strong{Admitted:} fixed effects always; an ordinary
#' shared \code{latent(0 + trait | unit, d = k)} ordination, which connects
#' a multinomial trait to other-family traits through its \eqn{K-1}
#' contrast pseudo-traits (the default \code{unique = TRUE} works, with the
#' categorical contrast \eqn{\Psi} mapped off); the intercept-only
#' phylogenetic-machinery tier in all three modes -- \code{phylo_latent(species,
#' d = k)} (reduced-rank), \code{phylo_dep()} (full unstructured \eqn{V};
#' the identical \code{phylo_rr} parameterisation as
#' \code{phylo_latent(d = K - 1)}), and \code{phylo_indep()} (diagonal
#' \eqn{V}; standalone \code{phylo_unique()} is its deprecated alias) --
#' together with their \code{animal_*()} (pedigree/\code{A}) and single-name
#' \code{kernel_*()} (dense \code{K}) twins, which run the same engine;
#' and the analogous spatial (SPDE) mode axis -- \code{spatial_latent(0 +
#' trait | coords, d = k)} (loadings-only), \code{spatial_indep()}
#' (per-contrast independent fields), and \code{spatial_dep()} (verified
#' identical to \code{spatial_latent(d = n_traits)}). All of the
#' phylogenetic/relatedness cells are loadings-only: none emits a
#' \eqn{\Psi} companion, and \code{unique = TRUE} (a free phylogenetic
#' \eqn{\Psi}) is NOT admitted.
#'
#' \strong{The honest evidence, not softened:} on the phylogenetic/
#' relatedness surface, the one-categorical-draw-per-species recovery gate
#' FAILED (rail rate 8/20 against a 6/20 threshold, identically for
#' \code{phylo_latent()}/\code{animal_latent()}/\code{kernel_latent()} by
#' proven engine identity; \code{phylo_dep()} rails 8/20 separately). A
#' pre-registered replication rescue -- five categorical draws per species
#' rather than one -- PASSED for the loadings-only and full-\eqn{V} cells
#' (rail rate 4/20, median \eqn{\hat\rho} 0.680 against a true 0.6) but has
#' NOT been tested for \code{phylo_indep()}'s diagonal-\eqn{V} mode, whose
#' own corrected rerun independently FAILED (small contrast variances
#' collapse; a planted-zero check fails). The spatial mode axis and the
#' \code{(1 | group)} route below both PASSED their signed recovery gates
#' outright, with no replication rescue needed. In the tested phylogenetic
#' designs, five draws passed for the loadings-only and full-\eqn{V} cells;
#' these results do not establish recovery for the diagonal-\eqn{V} cell.
#'
#' A generic \code{(1 | group)}
#' random intercept is also admitted, but its semantics are
#' \strong{baseline-vs-rest}, not per-category: the engine adds one draw per
#' group level to EVERY one of a multinomial observation's \eqn{K-1}
#' baseline-contrast rows, which shifts \eqn{P(y = \text{baseline})} versus
#' \eqn{P(y \ne \text{baseline})} without changing the odds between any two
#' NON-baseline categories (within one fit, across groups). \code{sigma_re}'s
#' substantive interpretation is therefore \strong{reference-category-
#' specific}, and re-labelling the \code{baseline} is \strong{not} a
#' reparameterisation of the same model: under \code{baseline = 1} the shared
#' draw constrains the log-odds between the two non-baseline categories to be
#' constant across groups, while under a different \code{baseline} the SAME
#' engine shares a (new) draw between a different pair of categories instead
#' -- a different parametric restriction, not the same distribution
#' relabelled. Re-fitting under a different \code{baseline} therefore changes
#' the fitted response-scale probabilities too, not only \code{sigma_re}.
#' The non-phylogenetic \code{cluster} /
#' \code{cluster2} diagonal tier (\code{indep(0 + trait | g)} via the
#' \code{cluster}/\code{cluster2} arguments to \code{\link{gllvmTMB}}, and its
#' soft-deprecated standalone \code{unique()} alias) is admitted as
#' per-contrast independent variances -- the per-category random intercept
#' most users want -- but \code{common = TRUE} (the \code{scalar()} modifier)
#' at that tier is NOT admitted. Both the \code{(1 | group)} and cluster/
#' cluster2 routes abort typed if every level of the grouping factor covers
#' exactly one categorical observation: that is an observation-level random
#' effect (OLRE) in disguise, unidentifiable because the softmax latent scale
#' is fixed.
#'
#' \strong{Refused, not merely deferred:} \code{phylo_scalar()} /
#' \code{animal_scalar()} / \code{kernel_scalar()} / \code{spatial_scalar()}
#' and \code{common = TRUE} at the cluster/cluster2 tier -- a single shared
#' level across the \eqn{K-1} contrasts has no interpretable null on the
#' \eqn{(I+J)} contrast geometry; a null-generating simulation found no
#' interpretable shared variance on this geometry.
#'
#' \strong{Everything else is still deferred} and is rejected with an
#' explicit error rather than reaching an untested
#' categorical path: \code{dep()}, explicit \code{unique()} /
#' \code{indep()} at the unit tier, \code{latent()}/\code{dep()} at the
#' \code{cluster}/\code{cluster2} tiers, and the \code{unit_obs} grouping
#' tier; augmented (intercept + slope) forms of every admitted keyword above;
#' \code{unique = TRUE} on \code{phylo_latent()}/\code{animal_latent()}/
#' \code{kernel_latent()} (a free phylogenetic \eqn{\Psi}) and
#' \code{spatial_latent()}'s paired diagonal companion; standalone
#' \code{spatial_unique()}/deprecated bare \code{spatial()} (a
#' paired-companion alias mechanism, unlike the phylogenetic mode axis's
#' \code{*_unique()}, which IS admitted); multi-kernel (more than one
#' \code{kernel_latent()}/\code{kernel_dep()}/\code{kernel_indep()} name in
#' one fit); \code{meta_V()} / \code{equalto()} (confirmed Gaussian-only, no
#' route on a categorical-contrast pseudo-trait); and \code{mi()} predictor
#' terms.
#' A two-category response is exactly \code{binomial(link = "logit")} and is
#' redirected there. See also \code{\link{ordinal_probit}()} for \emph{ordered}
#' categories.
#'
#' \strong{Data expanded by hand:} \code{gllvmTMB()} makes the \eqn{K-1} contrast
#' rows itself, so supply the original categorical response where you can. Data
#' that already hold these rows (response 0 or 1) need the columns
#' \code{.multinom_group_} (a whole number from 0 for each observation, \code{-1}
#' for rows of other traits) and \code{.multinom_L_} (\eqn{K-1}, and 0 for other
#' traits). The rows of an observation must be adjacent, complete, in one unit and
#' equally weighted; otherwise the fit stops.
#'
#' @param link Character; only the baseline-category \code{"logit"} link is
#'   supported (present for API symmetry).
#' @param baseline Optional reference category (level of the response factor)
#'   pinned at \eqn{\eta = 0}. \code{NULL} (default) uses the first factor level.
#'
#' @return A family object with class \code{c("multinomial", "family")}.
#' @seealso [ordinal_probit()] for ordered categories; [categorical()] for the
#'   missing-predictor imputation namesake.
#' @export
#' @examples
#' multinomial()
multinomial <- function(link = "logit", baseline = NULL) {
  link_name <- .gllvm_link(substitute(link), link, "logit", "multinomial()")$name
  if (!identical(link_name, "logit")) {
    cli::cli_abort(c(
      "{.fn multinomial} supports only the baseline-category logit link.",
      ">" = "Omit {.arg link} to use the default {.code \"logit\"}."
    ))
  }
  if (!is.null(baseline) && (length(baseline) != 1L || is.na(baseline))) {
    cli::cli_abort(c(
      "{.fn multinomial} requires {.arg baseline} to be NULL or one category value.",
      ">" = "Omit {.arg baseline} to use the first factor level, or pass one existing category, e.g. {.code baseline = \"a\"}."
    ))
  }
  out <- .gllvm_family(
    "multinomial", "logit", "logit", "logit", full = FALSE,
    class = c("multinomial", "family")
  )
  out["baseline"] <- list(baseline)
  out
}
