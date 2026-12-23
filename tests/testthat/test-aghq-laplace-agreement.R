# Where theory says Laplace and the nested AGHQ engine must agree, they do;
# where it says they differ, they differ the right way; and both answer in the
# same shape. Fixed-parameter objectives are compared first (they isolate the
# integral), fits second.
#
# Laplace error. At fixed parameters the Laplace objective is wrong by O(1/m),
# m being the information a cell carries about its own random effect (the count
# or the number of trials). A maximised log-likelihood can therefore differ
# between the two methods by no more than the larger of the two pointwise gaps,
# one taken at each method's own optimum:
#   L(thL) - A(thA) <= L(thL) - A(thL)   because A(thA) >= A(thL),
#   L(thL) - A(thA) >= L(thA) - A(thA)   because L(thL) >= L(thA).
# So the log-likelihood tolerance below is measured, not chosen.

agree_cache <- new.env(parent = emptyenv())
agree_once <- function(key, expr) {
  if (is.null(agree_cache[[key]])) agree_cache[[key]] <- expr
  agree_cache[[key]]
}

agree_long <- function(site, trait, y, size, x = NULL, off = NULL) {
  out <- data.frame(y = y, size = size,
                    trait = factor(paste0("t", trait), levels = paste0("t", sort(unique(trait)))),
                    site = factor(site))
  if (!is.null(x)) out$x <- x
  if (!is.null(off)) out$off <- off
  out
}

# Draw counts or successes from the panel's own parameters. `shift` moves every
# intercept (more counts); `size` is the number of trials.
agree_y <- function(panel, site, trait, size, shift = 0, seed = 1, x = NULL,
                    slope = 0, off = NULL) {
  withr::local_seed(seed)
  n <- max(site)
  p <- ncol(panel$Lam)
  d <- ncol(panel$Lam)
  Z <- matrix(stats::rnorm(n * d), n)
  U <- matrix(stats::rnorm(n * length(panel$beta)), n)
  eta <- (panel$beta + shift)[trait] +
    rowSums(Z[site, , drop = FALSE] * panel$Lam[trait, , drop = FALSE]) +
    U[cbind(site, trait)] * panel$sd[trait]
  if (!is.null(x)) eta <- eta + slope * x
  if (!is.null(off)) eta <- eta + off
  if (panel$family == "poisson") stats::rpois(length(eta), exp(eta)) else
    stats::rbinom(length(eta), size, stats::plogis(eta))
}

agree_formula <- function(family, d, extra = "") {
  rhs <- sprintf("0 + trait%s + latent(0 + trait | site, d = %d)", extra, d)
  f <- stats::as.formula(if (family == "poisson") paste("y ~", rhs) else
    paste("cbind(y, size - y) ~", rhs))
  environment(f) <- globalenv()
  f
}

agree_fit <- function(data, family, d, aghq = 9L, extra = "", ...) {
  fam <- if (family == "poisson") stats::poisson() else stats::binomial()
  suppressMessages(suppressWarnings(gllvmTMB(
    agree_formula(family, d, extra), data, unit = "site", family = fam,
    control = gllvmTMBcontrol(aghq = aghq, se = FALSE, aghq_multistart = FALSE, ...))))
}

# A data-rich panel: 25 sites, 5 traits. Counts near 100 or 200 trials.
agree_rich <- function(family, d, seed) {
  n <- 25L
  p <- 5L
  panel <- nested_panel(seed, n, p, d, family)
  site <- rep(seq_len(n), p)
  trait <- rep(seq_len(p), each = n)
  size <- if (family == "poisson") 1 else 200
  y <- agree_y(panel, site, trait, size, shift = if (family == "poisson") 4 else 0, seed = seed)
  list(panel = panel, data = agree_long(site, trait, y, size), d = d, family = family)
}

# Both methods at fixed parameters, on the data held by a fitted object.
# `par` is on the SD scale for the diagonal.
agree_objectives <- function(fit, par, family = fit$family$family) {
  lpar <- par
  lpar[names(lpar) == "theta_diag_B"] <- log(lpar[names(lpar) == "theta_diag_B"])
  kernel <- if (family == "poisson") .aghq_nested_kernel_for(2L, 0L) else
    .aghq_nested_kernel_for(1L, 0L)
  list(
    laplace = function(td = fit$tmb_data) {
      obj <- TMB::MakeADFun(data = td, parameters = fit$tmb_params, map = fit$tmb_map,
                            random = fit$random, DLL = fit$tmb_obj$env$DLL, silent = TRUE)
      as.numeric(obj$fn(lpar))
    },
    nested = function(td = fit$tmb_data, k = 15L) {
      .aghq_nested_problem(td, names(par), fit$d_B, k, kernel)$evaluate(par)$value
    })
}

# The fit's own parameters on the SD scale.
agree_sd_par <- function(fit) {
  par <- fit$opt$par
  par[names(par) == "theta_diag_B"] <- exp(par[names(par) == "theta_diag_B"])
  par
}

agree_pair <- function(case) {
  agree_once(paste(case$family, case$d), {
    list(laplace = agree_fit(case$data, case$family, case$d, aghq = NULL),
         aghq = agree_fit(case$data, case$family, case$d, aghq = 9L))
  })
}

agree_cases <- list(
  poisson2 = function() agree_rich("poisson", 2L, 101),
  binomial1 = function() agree_rich("binomial", 1L, 102),
  binomial2 = function() agree_rich("binomial", 2L, 103))
agree_case <- function(name) agree_once(paste0("case_", name), agree_cases[[name]]())

test_that("a data-rich panel gives the same log-likelihood and estimates under both methods", {
  skip_on_cran()
  for (name in names(agree_cases)) {
    case <- agree_case(name)
    pair <- agree_pair(case)
    expect_true(pair$aghq$aghq$used, info = name)
    expect_true(pair$aghq$aghq$converged, info = name)
    expect_false(pair$laplace$aghq$used, info = name)
    # Pointwise Laplace error at each method's own optimum (see the header).
    at_laplace <- agree_objectives(pair$laplace, agree_sd_par(pair$laplace))
    at_aghq <- agree_objectives(pair$laplace, agree_sd_par(pair$aghq))
    gap <- max(abs(at_laplace$laplace() - at_laplace$nested()),
               abs(at_aghq$laplace() - at_aghq$nested()))
    ll <- c(laplace = as.numeric(logLik(pair$laplace)), aghq = as.numeric(logLik(pair$aghq)))
    # Slack: the optimisers stop at a gradient of about 1e-4.
    expect_lt(abs(diff(ll)), gap + 1e-3, label = name)
    # Measured: the two maxima differ by the gap itself (0.12 to 0.17 here),
    # with AGHQ the higher, because both optima sit close together.
    expect_lt(abs(unname(ll[["aghq"]] - ll[["laplace"]]) -
                    (at_laplace$laplace() - at_laplace$nested())), 0.005, label = name)
    # The gap itself is small next to the log-likelihood: the premise of "data-rich".
    expect_lt(gap, 0.01 * abs(ll[["aghq"]]), label = name)
    # Same answer to the questions a user asks.
    S <- function(f) extract_Sigma(f, level = "unit", part = "total", link_residual = "none")$Sigma
    expect_lt(max(abs(S(pair$laplace) - S(pair$aghq))) / max(abs(S(pair$aghq))), 0.01,
              label = name)
    b <- function(f) unname(f$opt$par[names(f$opt$par) == "b_fix"])
    expect_lt(max(abs(b(pair$laplace) - b(pair$aghq))), 0.005, label = name)
  }
})

test_that("the Laplace objective approaches the nested objective at rate 1 / m", {
  skip_on_cran()
  # Truth parameters, fixed; only the information per cell (m) grows. The same
  # latent draws are reused, so the gap is a smooth function of m.
  rate <- function(name, sizes, shift = FALSE) {
    case <- agree_case(name)
    fit <- agree_pair(case)$laplace
    td <- fit$tmb_data
    both <- agree_objectives(fit, case$panel$par)
    gap <- vapply(sizes, function(m) {
      td$y <- agree_y(case$panel, td$site_id + 1L, td$trait_id + 1L, m,
                      shift = if (shift) log(m) else 0, seed = 7)
      td$n_trials <- rep(if (shift) 1 else m, length(td$y))
      both$laplace(td) - both$nested(td)
    }, numeric(1L))

    list(gap = gap, slope = unname(stats::coef(stats::lm(log(abs(gap)) ~ log(sizes)))[2L]))
  }
  sizes <- c(160, 640, 2560, 10240)
  for (name in c("binomial1", "binomial2")) {
    out <- rate(name, sizes)
    expect_true(all(out$gap > 0), info = name)
    expect_true(all(diff(out$gap) < 0), info = name)
    expect_gt(out$slope, -1.15)
    expect_lt(out$slope, -0.8)
  }
  # Poisson: the mean count is exp(shift), the same m.
  out <- rate("poisson2", exp(c(4, 6, 8, 10)), shift = TRUE)
  expect_true(all(out$gap > 0))
  expect_true(all(diff(out$gap) < 0))
  expect_gt(out$slope, -1.15)
  expect_lt(out$slope, -0.8)
})

# A few sites, so that the fixed-grid reference stays quick. One cheap Poisson
# Laplace fit carries the data layout; the binomial case swaps in its own family
# id, successes and trials. Its estimates are never used.
agree_small <- function(family, seed) {
  agree_once(paste("small", family), {
    n <- 5L
    panel <- nested_panel(seed, n, 5L, 2L, family)
    site <- rep(seq_len(n), 5L)
    trait <- rep(1:5, each = n)
    size <- if (family == "poisson") 1 else 2
    y <- agree_y(panel, site, trait, size, shift = if (family == "poisson") -1 else 0, seed = seed)
    carrier <- agree_once("small carrier", agree_fit(
      agree_long(site, trait, rpois(25L, 1), 1), "poisson", 2L, aghq = NULL,
      n_init = 1L, optArgs = list(iter.max = 3L)))
    td <- carrier$tmb_data
    cell <- cbind(td$site_id + 1L, td$trait_id + 1L)
    Y <- matrix(y, n)
    td$y <- Y[cell]
    td$n_trials <- rep(size, length(y))
    if (family == "binomial") td$family_id_vec[] <- 1L
    list(panel = panel, Y = Y, carrier = carrier, td = td, size = size)
  })
}

test_that("at small counts Laplace is off and an independent integral sides with AGHQ", {
  skip_on_cran()
  for (family in c("poisson", "binomial")) {
    one <- agree_small(family, 201)
    panel <- one$panel
    ref <- function(...) nested_reference(one$Y, panel$beta, panel$Lam, panel$sd, one$size, family, ...)
    # First: the reference grid is fine enough. Finer grids move it by less than
    # a hundredth of the AGHQ error asked of it below.
    coarse <- ref()
    fine <- ref(n_z = 111L, n_u = 161L)
    expect_lt(abs(coarse - fine), 1e-8, label = family)
    both <- agree_objectives(one$carrier, panel$par, family)
    truth <- -fine
    nested <- both$nested(one$td)
    laplace <- both$laplace(one$td)
    expect_lt(abs(nested - truth), 1e-6, label = family)
    # Laplace is wrong here, and by far more than AGHQ is.
    expect_gt(abs(laplace - truth), 0.05, label = family)
    expect_gt(abs(laplace - truth), 1e4 * abs(nested - truth), label = family)
    # Laplace is not simply worse at k = 9: more nodes close in on the same value.
    expect_lt(abs(both$nested(one$td, k = 25L) - truth), abs(both$nested(one$td, k = 9L) - truth) + 1e-9,
              label = family)
  }
})

test_that("an AGHQ fit answers in the same shape as a Laplace fit", {
  skip_on_cran()
  for (name in names(agree_cases)) {
    pair <- agree_pair(agree_case(name))
    la <- pair$laplace
    ag <- pair$aghq
    expect_identical(class(ag), class(la), info = name)
    expect_identical(sort(names(ag)), sort(names(la)), info = name)
    expect_identical(names(ag$opt$par), names(la$opt$par), info = name)
    expect_identical(names(coef(ag)), names(coef(la)), info = name)
    expect_identical(ag$fixef, la$fixef, info = name)
    expect_identical(dimnames(suppressMessages(getLoadings(ag))), dimnames(suppressMessages(getLoadings(la))), info = name)
    S <- function(f, part) extract_Sigma(f, level = "unit", part = part, link_residual = "none")$Sigma
    for (part in c("total", "shared", "unique")) {
      expect_identical(dimnames(S(ag, part)), dimnames(S(la, part)), info = name)
    }
    R <- function(f) extract_Sigma(f, level = "unit", part = "total", link_residual = "none")$R
    expect_identical(dimnames(R(ag)), dimnames(R(la)), info = name)
    expect_equal(diag(R(ag)), diag(R(la)), tolerance = 1e-12, ignore_attr = TRUE)
    cors <- function(f) suppressWarnings(extract_correlations(f))
    expect_identical(names(cors(ag)), names(cors(la)), info = name)
    expect_identical(nrow(cors(ag)), nrow(cors(la)), info = name)
    expect_identical(names(extract_ordination(ag)), names(extract_ordination(la)), info = name)
    expect_identical(dim(extract_ordination(ag)$scores), dim(extract_ordination(la)$scores),
                     info = name)
    expect_identical(names(predict(ag)), names(predict(la)), info = name)
    expect_identical(dim(predict(ag)), dim(predict(la)), info = name)
    expect_identical(predict(ag)$site, predict(la)$site, info = name)
    expect_identical(names(fitted(ag)), names(fitted(la)), info = name)
    expect_identical(attr(logLik(ag), "df"), attr(logLik(la), "df"), info = name)
    expect_identical(attr(logLik(ag), "nobs"), attr(logLik(la), "nobs"), info = name)
    expect_identical(class(logLik(ag)), class(logLik(la)), info = name)
    expect_identical(nobs(ag), nobs(la), info = name)
    expect_identical(names(residuals(ag)), names(residuals(la)), info = name)
    # Predictions at the two optima are the same quantity on the same scale.
    expect_lt(max(abs(predict(ag)$est - predict(la)$est)) / max(abs(predict(la)$est)), 0.01,
              label = name)
  }
})

test_that("the nested objective does not depend on how the data are ordered or labelled", {
  skip_on_cran()
  case <- agree_case("poisson2")
  fit <- agree_pair(case)$laplace
  par <- case$panel$par
  both <- agree_objectives(fit, par)
  td <- fit$tmb_data
  base <- both$nested(td)
  # (1) Row order and (2) a relabelling of the sites.
  withr::local_seed(5)
  rows <- sample(length(td$y))
  shuffled <- td
  for (nm in c("site_id", "trait_id", "y", "n_trials", "offset_vec")) shuffled[[nm]] <- td[[nm]][rows]
  shuffled$X_fix <- td$X_fix[rows, , drop = FALSE]
  expect_equal(both$nested(shuffled), base, tolerance = 1e-10)
  relabel <- sample(td$n_sites) - 1L
  moved <- td
  moved$site_id <- relabel[td$site_id + 1L]
  expect_equal(both$nested(moved), base, tolerance = 1e-10)
  # The Laplace objective has the same invariances, so they are a property of the model.
  expect_equal(both$laplace(moved), both$laplace(td), tolerance = 1e-8)
  # (3) A trait permutation at rank one, where Lambda has no triangular shape to break.
  one <- agree_case("binomial1")
  f1 <- agree_pair(one)$laplace
  p1 <- one$panel
  perm <- c(3L, 5L, 1L, 4L, 2L)
  b1 <- agree_objectives(f1, p1$par)$nested(f1$tmb_data)
  td1 <- f1$tmb_data
  td1$trait_id <- match(td1$trait_id + 1L, perm) - 1L
  td1$X_fix <- td1$X_fix[, perm, drop = FALSE]
  q1 <- p1$par
  q1[names(q1) == "b_fix"] <- p1$par[names(q1) == "b_fix"][perm]
  q1[names(q1) == "theta_rr_B"] <- p1$par[names(q1) == "theta_rr_B"][perm]
  q1[names(q1) == "theta_diag_B"] <- p1$par[names(q1) == "theta_diag_B"][perm]
  expect_equal(agree_objectives(f1, q1)$nested(td1), b1, tolerance = 1e-10)
  # The same, through fits: shuffled rows, relabelled sites and permuted traits
  # give the same log-likelihood and, after undoing the permutation, the same Sigma.
  d <- one$data
  d <- d[sample(nrow(d)), ]
  d$site <- factor(paste0("s", as.integer(d$site) * 7L))
  d$trait <- factor(d$trait, levels = paste0("t", perm))
  fit_perm <- agree_fit(d, "binomial", 1L)
  fit_ref <- agree_pair(one)$aghq
  expect_equal(as.numeric(logLik(fit_perm)), as.numeric(logLik(fit_ref)), tolerance = 1e-4)
  S <- function(f) extract_Sigma(f, level = "unit", part = "total", link_residual = "none")$Sigma
  back <- S(fit_perm)[paste0("t", 1:5), paste0("t", 1:5)]
  expect_lt(max(abs(back - S(fit_ref))), 5e-3)
})

test_that("wide and long calls agree under AGHQ", {
  skip_on_cran()
  case <- agree_case("poisson2")
  long <- case$data
  wide <- data.frame(site = factor(seq_len(25L)),
                     do.call(cbind, lapply(split(long$y, long$trait), identity)))
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    traits(t1, t2, t3, t4, t5) ~ 1 + latent(1 | site, d = 2), wide, unit = "site",
    family = stats::poisson(),
    control = gllvmTMBcontrol(aghq = 9L, se = FALSE, aghq_multistart = FALSE))))
  ref <- agree_pair(case)$aghq
  expect_true(fit$aghq$used)
  expect_equal(as.numeric(logLik(fit)), as.numeric(logLik(ref)), tolerance = 1e-4)
  expect_identical(attr(logLik(fit), "nobs"), attr(logLik(ref), "nobs"))
})

test_that("an offset and a covariate agree between the methods when data are rich", {
  skip_on_cran()
  # Offsets exist for count families, so this is Poisson rank two.
  fits <- agree_once("offset", {
    n <- 15L
    panel <- nested_panel(104, n, 5L, 2L)
    site <- rep(seq_len(n), 5L)
    trait <- rep(1:5, each = n)
    withr::local_seed(14)
    x <- stats::rnorm(n * 5L)
    off <- stats::runif(n * 5L, -0.6, 0.6)
    y <- agree_y(panel, site, trait, 1, shift = 4, seed = 104, x = x, slope = 0.5, off = off)
    d <- agree_long(site, trait, y, 1, x = x, off = off)
    list(data = d, panel = panel,
         laplace = agree_fit(d, "poisson", 2L, aghq = NULL, extra = " + x + offset(off)"),
         aghq = agree_fit(d, "poisson", 2L, aghq = 9L, extra = " + x + offset(off)"))
  })
  expect_true(fits$aghq$aghq$used)
  b <- function(f) unname(f$opt$par[names(f$opt$par) == "b_fix"])
  expect_length(b(fits$aghq), 6L)
  expect_lt(max(abs(b(fits$aghq) - b(fits$laplace))), 0.005)
  # The covariate slope lands near its truth (0.5), so neither method drops it.
  expect_lt(abs(b(fits$aghq)[6L] - 0.5), 0.15)
  # At fixed parameters the two objectives agree to the Laplace error, which
  # is small next to what a dropped offset costs.
  par <- agree_sd_par(fits$aghq)
  both <- agree_objectives(fits$laplace, par)
  expect_lt(abs(both$laplace() - both$nested()), 0.5)
  td <- fits$laplace$tmb_data
  expect_gt(max(abs(td$offset_vec)), 0.3)
  td$offset_vec[] <- 0
  expect_gt(abs(both$nested(td) - both$nested()), 10)
})

test_that("edge inputs: empty traits and sites, all successes, missing and duplicate rows", {
  skip_on_cran()
  # Fixed-grid integration is exact for these, whatever the data look like.
  gap <- function(panel, y, ...) {
    data <- panel$data
    data$y <- y
    cell <- 1L + data$site_id + nrow(panel$Y) * data$trait_id
    Y <- matrix(0, nrow(panel$Y), ncol(panel$Y))
    Y[cell] <- y
    problem <- .aghq_nested_problem(data, names(panel$par), ncol(panel$Lam), 15L,
      .aghq_nested_kernel_for(if (panel$family == "poisson") 2L else 1L, 0L))
    value <- problem$evaluate(panel$par)$value
    c(value = value, gap = abs(value + nested_reference(Y, panel$beta, panel$Lam, panel$sd,
                                                         panel$size, panel$family)))
  }
  pois <- nested_panel(301, 5L, 5L, 2L)
  zero_trait <- pois$data$y
  zero_trait[pois$data$trait_id == 2L] <- 0
  zero_site <- pois$data$y
  zero_site[pois$data$site_id == 1L] <- 0
  bin <- nested_panel(302, 5L, 5L, 2L, "binomial")
  full_trait <- bin$data$y
  full_trait[bin$data$trait_id == 0L] <- bin$size
  all_full <- rep(bin$size, length(bin$data$y))
  for (case in list(list(pois, zero_trait), list(pois, zero_site),
                    list(bin, full_trait), list(bin, all_full))) {
    out <- gap(case[[1L]], case[[2L]])
    expect_true(is.finite(out[["value"]]))
    expect_lt(out[["gap"]], 1e-6)
  }
  # Missing cells are admitted for Poisson with two factors. Repeated rows, and
  # gaps in any other panel, are declined with a reason and never fitted.
  p <- nested_panel(303, 6L, 5L, 2L)
  tmb <- c(p$data, list(is_y_observed = rep(1L, 30L), weights_i = rep(1, 30L),
    diag_B_skip = integer(5L), family_id_vec = rep(2L, 30L), link_id_vec = integer(30L)))
  admit <- function(tmb) .aghq_nested_admission(9L, TRUE, 2L, tmb, list(), names(p$par),
                                              c("z_B", "s_B"), TRUE)
  expect_null(admit(tmb)$reason)
  missing <- tmb
  missing$is_y_observed[4L] <- 0L
  expect_identical(admit(missing)$kernel$name, "poisson_log")
  missing$family_id_vec[] <- 1L
  missing$n_trials[] <- 4
  expect_match(admit(missing)$reason, "missing cells only for Poisson")
  duplicated <- tmb
  duplicated$site_id[2L] <- duplicated$site_id[1L]
  duplicated$trait_id[2L] <- duplicated$trait_id[1L]
  expect_match(admit(duplicated)$reason, "every site and trait")
  # A fit with a missing response keeps Laplace and says so.
  case <- agree_case("binomial1")
  fit <- agree_fit(case$data[-3L, ], "binomial", 1L, aghq = 9L)
  expect_false(fit$aghq$used)
  expect_match(fit$aghq$reason, "missing cells only for Poisson")
  expect_true(is.finite(as.numeric(logLik(fit))))
})
