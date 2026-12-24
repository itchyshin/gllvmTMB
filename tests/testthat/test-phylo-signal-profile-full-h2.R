## The "profile" interval for phylogenetic signal must be an interval for the
## reported H^2 = (shared + psi_phy) / (shared + psi_phy + nonphylo).
##
## The former shortcut profiled psi_phy / (psi_phy + nonphylo) whenever
## `use$phylo_diag` was TRUE. That flag is TRUE only when the fit ALSO has
## shared phylogenetic loadings, so the shortcut always left a variance out
## and its interval could exclude the reported H^2.

phylo_h2_profile_data <- function(seed, n_sp = 50L, n_sites = 8L,
                                  sd_phy = c(1.4, 0.9, 0)) {
  set.seed(seed)
  n_tr <- length(sd_phy)
  tree <- ape::rcoal(n_sp)
  tree$tip.label <- paste0("sp", seq_len(n_sp))
  half <- t(chol(ape::vcv(tree, corr = TRUE)))
  species <- matrix(0, n_sp, n_tr)
  for (t in seq_len(n_tr)) {
    species[, t] <- sd_phy[t] * as.numeric(half %*% stats::rnorm(n_sp)) +
      0.7 * stats::rnorm(n_sp)
  }
  grid <- expand.grid(
    site = seq_len(n_sites), sp = seq_len(n_sp), tr = seq_len(n_tr)
  )
  df <- data.frame(
    site = factor(grid$site),
    species = factor(tree$tip.label[grid$sp], levels = tree$tip.label),
    trait = factor(paste0("trait_", grid$tr)),
    value = species[cbind(grid$sp, grid$tr)] +
      stats::rnorm(nrow(grid), sd = 0.5)
  )
  list(df = df, tree = tree)
}

## Constrained deviance at H^2_t = h2, by an independent route: eliminate the
## non-phylogenetic log-SD in the ORIGINAL parameters and minimise without
## gradients.
## `non` names the species-level non-phylogenetic log-SD; a single fitted value
## (`common = TRUE`) is shared by every trait.
phylo_h2_constrained_deviance <- function(fit, t, h2,
                                          non = "theta_diag_species") {
  obj <- fit$tmb_obj
  keep <- obj$env$last.par.best
  on.exit(obj$env$last.par.best <- keep, add = TRUE)
  par_hat <- fit$opt$par
  i_phy <- which(names(par_hat) == "theta_rr_phy")[t]
  i_non <- which(names(par_hat) == non)
  if (length(i_non) > 1L) i_non <- i_non[t]
  total <- par_hat[i_phy]^2 + exp(2 * par_hat[i_non])
  expand <- function(free) {
    par <- par_hat
    par[-i_non] <- free
    par[i_non] <- log(abs(par[i_phy])) - stats::qlogis(h2) / 2
    par
  }
  start <- par_hat
  start[i_phy] <- sqrt(h2 * total)
  opt <- stats::nlminb(
    start[-i_non],
    function(free) obj$fn(expand(free)),
    control = list(eval.max = 4000, iter.max = 2000)
  )
  2 * (opt$objective - fit$opt$objective)
}

test_that("phylo_latent(unique = TRUE) + indep(): the default interval is for the reported H2", {
  skip_on_cran()
  skip_if_not_installed("ape")
  set.seed(11)
  n_sp <- 40L
  n_tr <- 3L
  tree <- ape::rcoal(n_sp)
  tree$tip.label <- paste0("sp", seq_len(n_sp))
  Cphy <- ape::vcv(tree, corr = TRUE)
  sim <- simulate_site_trait(
    n_sites = 25, n_species = n_sp, n_traits = n_tr,
    mean_species_per_site = n_sp, Cphy = Cphy,
    sigma2_phy = rep(0.5, n_tr), sigma2_sp = rep(0.7, n_tr),
    Lambda_B = matrix(0, n_tr, 1L), psi_B = rep(0, n_tr),
    sigma2_eps = 0.3, seed = 11
  )
  df <- sim$data
  levels(df$species) <- tree$tip.label
  ## A shared phylogenetic factor, so the shared loadings carry real variance.
  shared <- as.numeric(t(chol(Cphy)) %*% stats::rnorm(n_sp))
  df$value <- df$value +
    c(1.2, 0.8, -0.6)[as.integer(df$trait)] * shared[as.integer(df$species)]
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_latent(species, d = 1, unique = TRUE, tree = tree) +
      indep(0 + trait | species),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  skip_if_not(isTRUE(fit$sd_report$pdHess), "Hessian not PD on this platform")
  expect_true(isTRUE(fit$use$phylo_rr))
  expect_true(isTRUE(fit$use$phylo_diag))
  expect_true(isTRUE(fit$use$diag_species))

  ## The documented H2, by hand from the reported components.
  rep <- fit$tmb_obj$report(fit$tmb_obj$env$last.par.best)
  phy <- rowSums(as.matrix(rep$Lambda_phy)^2) + as.numeric(rep$sd_phy_diag)^2
  H2 <- phy / (phy + as.numeric(rep$sd_q)^2)
  expect_gt(min(rowSums(as.matrix(rep$Lambda_phy)^2)), 0.05)
  pe <- extract_phylo_signal(fit)
  expect_equal(pe$H2, H2, tolerance = 1e-8)

  expect_message(
    ci <- profile_ci_phylo_signal(fit),
    "Wald"
  )
  expect_equal(ci$H2, H2, tolerance = 1e-8)
  expect_true(all(ci$method == "wald(numeric)"))
  expect_true(all(ci$lower < H2 & H2 < ci$upper))

  ex <- suppressMessages(extract_phylo_signal(fit, ci = TRUE))
  expect_true(all(ex$H2_lower < ex$H2 & ex$H2 < ex$H2_upper))
  expect_true(all(ex$H2_method == "wald(numeric)"))

  cf <- suppressMessages(confint(fit, parm = "phylo_signal", method = "profile"))
  expect_true(all(cf[, 1] < H2 & H2 < cf[, 2]))
  expect_equal(unname(cf[, 1]), ci$lower)
  expect_equal(unname(cf[, 2]), ci$upper)

  ## No curve for this model: an error with a next step, never a wrong curve.
  err <- expect_error(
    profile_phylo_signal(fit, trait_idx = 1L, n_grid = 5L),
    class = "gllvmTMB_phylo_signal_profile_unavailable"
  )
  expect_match(conditionMessage(err), "confint", fixed = TRUE)
})

test_that("phylo_indep() + indep(): the profile interval is the exact likelihood interval for H2", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_profile_data(3)
  df <- d$df
  tree <- d$tree
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  expect_equal(fit$opt$convergence, 0L)
  ## A lone phylo_indep() is stored in the phylo_rr slot with a diagonal
  ## loading matrix, so `use$phylo_diag` is FALSE here.
  expect_true(isTRUE(fit$use$phylo_rr))
  expect_false(isTRUE(fit$use$phylo_diag))
  best_before <- fit$tmb_obj$env$last.par.best

  pe <- extract_phylo_signal(fit)
  ci <- profile_ci_phylo_signal(fit)
  expect_true(all(ci$method == "profile"))
  expect_equal(ci$H2, pe$H2, tolerance = 1e-8)
  expect_true(all(ci$lower <= ci$H2 & ci$H2 <= ci$upper))
  expect_true(all(ci$lower >= 0 & ci$upper <= 1))
  ## Profiling leaves the fitted object as it found it.
  expect_identical(fit$tmb_obj$env$last.par.best, best_before)

  ## Every bound strictly inside (0, 1) sits where the constrained deviance
  ## equals the chi-square cutoff, checked by an independent optimisation.
  cutoff <- stats::qchisq(0.95, df = 1)
  bounds <- rbind(
    data.frame(t = seq_len(nrow(ci)), b = ci$lower),
    data.frame(t = seq_len(nrow(ci)), b = ci$upper)
  )
  bounds <- bounds[bounds$b > 0 & bounds$b < 1, ]
  ## Trait 1 has clear signal (both bounds inside); trait 3 has none (its
  ## lower bound is the boundary 0 and its upper bound is inside).
  expect_true(sum(bounds$t == 1L) == 2L)
  expect_equal(ci$lower[3], 0)
  expect_true(ci$upper[3] > 0 && ci$upper[3] < 1)
  for (i in seq_len(nrow(bounds))) {
    dev <- phylo_h2_constrained_deviance(fit, bounds$t[i], bounds$b[i])
    expect_equal(dev, cutoff, tolerance = 0.02)
  }

  ## All entry points agree.
  ex <- extract_phylo_signal(fit, ci = TRUE)
  expect_equal(ex$H2_lower, ci$lower, tolerance = 1e-6)
  expect_equal(ex$H2_upper, ci$upper, tolerance = 1e-6)
  expect_true(all(ex$H2_method == "profile"))
  cf <- confint(fit, parm = "phylo_signal:trait_1", method = "profile")
  expect_equal(unname(cf[1, ]), c(ci$lower[1], ci$upper[1]), tolerance = 1e-6)

  ## The curve is the same profile.
  cu <- profile_phylo_signal(fit, trait_idx = 1L, n_grid = 5L)
  expect_s3_class(cu, "profile_phylo_signal")
  expect_equal(unique(cu$estimate), pe$H2[1], tolerance = 1e-8)
  expect_true(all(is.finite(cu$delta_deviance)))
  expect_true(all(cu$delta_deviance > -1e-4))
  mid <- 3L
  expect_equal(
    cu$delta_deviance[mid],
    phylo_h2_constrained_deviance(fit, 1L, cu$profile_value[mid]),
    tolerance = 1e-3
  )
  rb <- attr(cu, "refit_bounds")
  expect_equal(c(rb$lower, rb$upper), c(ci$lower[1], ci$upper[1]),
               tolerance = 1e-6)
})

## The profile must also be given, and be exact, in the other set-ups where
## phylo_indep() and indep() are the only species-level terms.
expect_exact_phylo_h2_profile <- function(fit, non, traits = 1L) {
  expect_equal(fit$opt$convergence, 0L)
  pe <- extract_phylo_signal(fit)
  expect_no_message(ci <- profile_ci_phylo_signal(fit))
  expect_true(all(ci$method == "profile"))
  expect_equal(ci$H2, pe$H2, tolerance = 1e-8)
  expect_true(all(ci$lower <= ci$H2 & ci$H2 <= ci$upper))
  cutoff <- stats::qchisq(0.95, df = 1)
  n_checked <- 0L
  for (t in traits) {
    for (b in c(ci$lower[t], ci$upper[t])) {
      if (b > 0 && b < 1) {
        dev <- phylo_h2_constrained_deviance(fit, t, b, non = non)
        expect_equal(dev, cutoff, tolerance = 0.02)
        n_checked <- n_checked + 1L
      }
    }
  }
  expect_gt(n_checked, 0L)
  cu <- profile_phylo_signal(fit, trait_idx = traits[1L], n_grid = 3L)
  expect_s3_class(cu, "profile_phylo_signal")
  expect_true(all(is.finite(cu$delta_deviance)))
  invisible(ci)
}

test_that("phylo_indep() + indep(): a site-level term does not remove the profile", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_profile_data(5, n_sp = 40L, n_sites = 6L, sd_phy = c(1.2, 0.8))
  df <- d$df
  tree <- d$tree
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species) + indep(0 + trait | site),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  expect_true(isTRUE(fit$use$diag_species))
  expect_true(isTRUE(fit$use$diag_B))
  expect_exact_phylo_h2_profile(fit, non = "theta_diag_species")

  fit_lv <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species) + latent(0 + trait | site, d = 1),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  expect_true(isTRUE(fit_lv$use$rr_B))
  ci <- suppressMessages(suppressWarnings(profile_ci_phylo_signal(fit_lv)))
  expect_true(all(ci$method == "profile"))
  expect_true(all(ci$lower <= ci$H2 & ci$H2 <= ci$upper))
})

test_that("phylo_indep() + indep(): unit = species gets the same exact profile", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_profile_data(6, n_sp = 40L, n_sites = 6L, sd_phy = c(1.2, 0.8))
  df <- d$df
  tree <- d$tree
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species),
    data = df, trait = "trait", unit = "species", cluster = "species"
  )))
  ## The species variance sits in the unit slot here.
  expect_false(isTRUE(fit$use$diag_species))
  expect_true(isTRUE(fit$use$diag_B))
  ci <- expect_exact_phylo_h2_profile(fit, non = "theta_diag_B", traits = 1:2)

  ## Same model and data with the species column as `cluster` only: the same
  ## likelihood, so the same interval.
  fit_cl <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  ci_cl <- profile_ci_phylo_signal(fit_cl)
  expect_equal(ci$H2, ci_cl$H2, tolerance = 1e-4)
  expect_equal(ci$lower, ci_cl$lower, tolerance = 1e-3)
  expect_equal(ci$upper, ci_cl$upper, tolerance = 1e-3)

  ## A species-level latent() is in H2, so no profile there.
  fit_lv <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      latent(0 + trait | species, d = 1),
    data = df, trait = "trait", unit = "species", cluster = "species"
  )))
  ci_lv <- suppressMessages(suppressWarnings(profile_ci_phylo_signal(fit_lv)))
  expect_true(all(ci_lv$method == "wald(numeric)"))
})

test_that("phylo_indep() + indep(common = TRUE): one shared species variance is profiled exactly", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_profile_data(7, n_sp = 40L, n_sites = 6L, sd_phy = c(1.2, 0.8))
  df <- d$df
  tree <- d$tree
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species, common = TRUE),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  expect_equal(sum(names(fit$opt$par) == "theta_diag_species"), 1L)
  expect_exact_phylo_h2_profile(fit, non = "theta_diag_species", traits = 1:2)
})

## ---- unit = species with an observation-level latent() --------------------
## The residual SD is held near zero in this model, so the likelihood carries
## numerical noise and nlminb often reports "false convergence" at a true
## minimum. Those refits used to be dropped, and the limit was then a straight
## line between two distant points, or NA where the answer is 0.

## Balanced data: 3 traits, every species at every site, one shared
## observation-level factor.
phylo_h2_obs_data <- function(seed, n_sp, n_sites, phy, non, load) {
  set.seed(seed)
  tree <- ape::rcoal(n_sp)
  tree$tip.label <- paste0("sp", seq_len(n_sp))
  half <- t(chol(ape::vcv(tree, corr = TRUE)))
  species <- sapply(seq_along(phy), function(t) {
    sqrt(phy[t]) * half %*% stats::rnorm(n_sp) +
      sqrt(non[t]) * stats::rnorm(n_sp)
  })
  grid <- expand.grid(
    site = seq_len(n_sites), sp = seq_len(n_sp), tr = seq_along(phy)
  )
  score <- matrix(stats::rnorm(n_sites * n_sp), n_sites)
  df <- data.frame(
    site = factor(grid$site),
    species = factor(tree$tip.label[grid$sp], levels = tree$tip.label),
    trait = factor(paste0("t", grid$tr)),
    value = species[cbind(grid$sp, grid$tr)] +
      load[grid$tr] * score[cbind(grid$site, grid$sp)] +
      stats::rnorm(nrow(grid), sd = 0.5)
  )
  df$obs <- factor(paste(df$site, df$species))
  list(df = df, tree = tree, n_sp = n_sp, n_sites = n_sites)
}

## The exact multivariate-normal likelihood of that model, written without the
## package: rotate the species means by the eigenvectors of the phylogenetic
## correlation, and maximise over everything else with numerical gradients.
## Returns the maximised log-likelihood and a function giving the deviance at a
## fixed H^2.
phylo_h2_exact_profile <- function(d) {
  n <- d$n_sp
  ns <- d$n_sites
  eig <- eigen(ape::vcv(d$tree, corr = TRUE), symmetric = TRUE)
  y <- array(d$df$value, c(ns, n, 3L))
  means <- apply(y, 2:3, mean)
  within <- Reduce(`+`, lapply(seq_len(n), function(i) {
    crossprod(sweep(y[, i, ], 2, means[i, ]))
  }))
  u <- crossprod(eig$vectors, means)
  one <- colSums(eig$vectors)
  nll <- function(phy, non, resid) {
    ch_r <- tryCatch(chol(resid), error = function(e) NULL)
    if (is.null(ch_r)) return(1e10)
    logdet <- quad <- 0
    xx <- matrix(0, 3, 3)
    xy <- numeric(3)
    for (j in seq_len(n)) {
      ch <- tryCatch(
        chol(resid / ns + diag(phy * max(eig$values[j], 0) + non)),
        error = function(e) NULL
      )
      if (is.null(ch)) return(1e10)
      inv <- chol2inv(ch)
      logdet <- logdet + 2 * sum(log(diag(ch)))
      quad <- quad + sum(u[j, ] * (inv %*% u[j, ]))
      xx <- xx + one[j]^2 * inv
      xy <- xy + one[j] * as.numeric(inv %*% u[j, ])
    }
    out <- 0.5 * (
      logdet + quad - sum(xy * solve(xx, xy)) +
        n * (ns - 1) * 2 * sum(log(diag(ch_r))) +
        sum(chol2inv(ch_r) * within) +
        3 * n * log(ns) + 3 * n * ns * log(2 * pi)
    )
    if (is.finite(out)) out else 1e10
  }
  variance <- function(x) exp(pmin(pmax(x, -25), 8))
  resid_of <- function(p) tcrossprod(p[7:9]) + diag(variance(p[10:12]))
  minimise <- function(f, starts) {
    min_par <- NULL
    value <- Inf
    for (start in starts) {
      for (k in 1:2) {
        opt <- stats::nlminb(
          start, f,
          control = list(eval.max = 6000, iter.max = 800, rel.tol = 1e-12)
        )
        start <- opt$par
        if (opt$objective < value) {
          value <- opt$objective
          min_par <- opt$par
        }
      }
    }
    list(par = min_par, value = value)
  }
  r_hat <- within / (n * (ns - 1))
  s_hat <- log(pmax(apply(u, 2, stats::var) - diag(r_hat) / ns, 0.02))
  r_start <- c(
    sqrt(0.6 * diag(r_hat)) * sign(eigen(r_hat)$vectors[, 1]),
    log(0.6 * diag(r_hat))
  )
  full <- minimise(
    function(p) nll(variance(p[1:3]), variance(p[4:6]), resid_of(p)),
    list(
      c(s_hat - 0.7, s_hat - 0.7, r_start),
      c(s_hat, s_hat - 3, r_start),
      c(s_hat - 3, s_hat, r_start)
    )
  )
  deviance <- function(t, h2) {
    f <- function(p) {
      phy <- variance(p[1:3])
      non <- variance(p[4:6])
      total <- phy[t]
      phy[t] <- h2 * total
      non[t] <- (1 - h2) * total
      nll(phy, non, resid_of(p))
    }
    start <- full$par
    start[t] <- log(sum(variance(full$par[c(t, 3 + t)])))
    start[1:6] <- pmax(start[1:6], -3)
    start[3 + t] <- 0
    high <- low <- start
    high[t] <- start[t] + 1.5
    low[t] <- start[t] - 1.5
    2 * (minimise(f, list(start, high, low))$value - full$value)
  }
  list(nll = full$value, deviance = deviance)
}

expect_bounds_match_exact_likelihood <- function(d) {
  df <- d$df
  tree <- d$tree
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species) + latent(0 + trait | obs, d = 1),
    data = df, trait = "trait", unit = "species", unit_obs = "obs",
    cluster = "species"
  )))
  expect_equal(fit$opt$convergence, 0L)
  exact <- phylo_h2_exact_profile(d)
  expect_equal(fit$opt$objective, exact$nll, tolerance = 1e-7)
  expect_no_warning(ci <- profile_ci_phylo_signal(fit))
  expect_true(all(ci$method == "profile"))
  expect_false(anyNA(ci[, c("lower", "upper")]))
  cutoff <- stats::qchisq(0.95, df = 1)
  for (t in 1:3) {
    for (b in c(ci$lower[t], ci$upper[t])) {
      dev <- exact$deviance(t, min(max(b, 1e-4), 1 - 1e-4))
      if (b > 0 && b < 1) {
        expect_equal(dev, cutoff, tolerance = 0.005)
      } else {
        expect_lte(dev, cutoff)
      }
    }
  }
  list(fit = fit, ci = ci)
}

test_that("unit = species with an observation-level latent(): limits match an exact likelihood", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## Two limits were interpolated here (0.291 for 0.327, 0.534 for 0.512).
  r <- expect_bounds_match_exact_likelihood(phylo_h2_obs_data(
    21, n_sp = 45L, n_sites = 10L,
    phy = c(1, 0, 0.3), non = c(0.5, 1, 0.05), load = c(0.8, 0.4, -0.3)
  ))
  ex <- extract_phylo_signal(r$fit, ci = TRUE)
  expect_equal(ex$H2_lower, r$ci$lower)
  expect_equal(ex$H2_upper, r$ci$upper)
  cu <- profile_phylo_signal(r$fit, trait_idx = 1L, n_grid = 7L)
  expect_false(anyNA(cu$delta_deviance))
})

test_that("unit = species with an observation-level latent(): the lower limit is 0 when H2 is near 0", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## Both lower limits were NA here.
  r <- expect_bounds_match_exact_likelihood(phylo_h2_obs_data(
    16, n_sp = 30L, n_sites = 10L,
    phy = c(1, 0.5, 0.2), non = c(0.4, 0.4, 0.6), load = c(0.8, 0.4, -0.3)
  ))
  expect_true(all(r$ci$H2[2:3] < 1e-4))
  expect_equal(r$ci$lower[2:3], c(0, 0))
})

test_that("a limit is found exactly or is NA, never interpolated over failed refits", {
  cutoff <- stats::qchisq(0.95, df = 1)
  floor <- .phylo_signal_profile_floor
  find <- function(dev, limit) {
    .phylo_signal_profile_bound(dev, 0.5, 0, limit, cutoff)
  }
  curve <- function(q) 8 * stats::qlogis(q)^2
  root <- stats::plogis(-sqrt(cutoff / 8))
  clean <- function(q, thorough = FALSE) curve(q)
  expect_equal(find(clean, floor), root, tolerance = 1e-3)
  expect_equal(find(clean, 1 - floor), 1 - root, tolerance = 1e-3)
  ## Failed refits away from the crossing, at the limit itself included.
  holes <- function(q, thorough = FALSE) {
    if (q < 0.01 || (q > 0.4 && q < 0.45)) NA_real_ else curve(q)
  }
  expect_equal(find(holes, floor), root, tolerance = 1e-3)
  ## Failed refits all around the crossing.
  gap <- function(q, thorough = FALSE) {
    if (q > root - 0.1 && q < root + 0.1) NA_real_ else curve(q)
  }
  expect_true(is.na(find(gap, floor)))
  ## Refits fail before the deviance reaches the cutoff: not the boundary 0.
  cut_off <- function(q, thorough = FALSE) if (q < 0.45) NA_real_ else curve(q)
  expect_true(is.na(find(cut_off, floor)))
  ## The deviance jumps over the cutoff.
  jump <- function(q, thorough = FALSE) if (q < 0.3) 10 else 0
  expect_true(is.na(find(jump, floor)))
  ## The deviance never reaches the cutoff.
  flat <- function(q, thorough = FALSE) 0.1 * curve(q) / curve(floor)
  expect_equal(find(flat, floor), floor)
  ## One start gives a value that is too high; the thorough refit corrects it.
  poor <- function(q, thorough = FALSE) curve(q) + if (thorough) 0 else 1
  expect_equal(find(poor, floor), root, tolerance = 1e-3)
})

test_that("a fit that is not at its maximum gets NA limits and a reason", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_profile_data(6, n_sp = 40L, n_sites = 6L, sd_phy = c(1.2, 0.8))
  df <- d$df
  tree <- d$tree
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  i <- which(names(fit$opt$par) == "b_fix")[1L]
  fit$opt$par[i] <- fit$opt$par[i] + 1
  fit$opt$objective <- as.numeric(fit$tmb_obj$fn(fit$opt$par))
  w <- expect_warning(
    ci <- profile_ci_phylo_signal(fit),
    class = "gllvmTMB_phylo_signal_profile_incomplete"
  )
  expect_match(conditionMessage(w), "not at its maximum")
  expect_true(all(is.na(ci$lower)) && all(is.na(ci$upper)))
  expect_true(all(is.finite(ci$H2)))
  w <- expect_warning(
    profile_phylo_signal(fit, trait_idx = 1L, n_grid = 3L),
    class = "gllvmTMB_phylo_signal_profile_incomplete"
  )
})

## The two cases below add a site effect that the model leaves out.
phylo_h2_common_fit <- function(d) {
  df <- d$df
  df$value <- df$value + stats::rnorm(10, sd = 0.5)[as.integer(df$site)]
  tree <- d$tree
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species, common = TRUE),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
}

test_that("a fit caught in a poor solution gives no limits, whichever trait is asked for", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## The fit keeps H2 = 0.158 for trait 3, but the likelihood is higher at 0.
  fit <- phylo_h2_common_fit(phylo_h2_obs_data(
    16, n_sp = 30L, n_sites = 10L,
    phy = c(1, 0.5, 0.2), non = c(0.4, 0.4, 0.6), load = c(0.8, 0.4, -0.3)
  ))
  skip_if(extract_phylo_signal(fit)$H2[3] < 0.01, "the fit found its maximum")
  for (idx in list(1:3, 1L, 3L)) {
    expect_warning(
      ci <- profile_ci_phylo_signal(fit, trait_idx = idx),
      class = "gllvmTMB_phylo_signal_profile_incomplete"
    )
    expect_true(all(is.na(ci$lower)) && all(is.na(ci$upper)))
  }
})

test_that("common = TRUE: another trait's collapsed loading is freed in the refits", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## The upper limit for trait 3 was 0.494, where the best refit has deviance
  ## 3.48: refits stayed at zero loadings for traits 1 and 2.
  fit <- phylo_h2_common_fit(phylo_h2_obs_data(
    5, n_sp = 45L, n_sites = 10L,
    phy = c(1, 0, 0.3), non = c(0.5, 1, 0.05), load = c(0.6, 0.6, 0.6)
  ))
  ci <- profile_ci_phylo_signal(fit)
  ## Best of several gradient-free refits, with every trait given phylogenetic
  ## variance.
  obj <- fit$tmb_obj
  par_hat <- fit$opt$par
  i_phy <- which(names(par_hat) == "theta_rr_phy")
  i_non <- which(names(par_hat) == "theta_diag_species")
  best <- min(vapply(c(0.5, 1, 2), function(size) {
    start <- par_hat
    start[i_phy] <- size
    stats::nlminb(start[-i_non], function(free) {
      par <- par_hat
      par[-i_non] <- free
      par[i_non] <- log(abs(par[i_phy[3]])) - stats::qlogis(ci$upper[3]) / 2
      obj$fn(par)
    }, control = list(eval.max = 4000, iter.max = 2000))$objective
  }, numeric(1)))
  expect_equal(
    2 * (best - fit$opt$objective), stats::qchisq(0.95, df = 1),
    tolerance = 0.005
  )
})

test_that("common = TRUE: no refit stops in a poor split of the shared variance", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## The lower limit for trait 1 was 0.116, where the best refit has a deviance
  ## below the cutoff: the refits near it kept a poor solution for other traits.
  fit <- phylo_h2_common_fit(phylo_h2_obs_data(
    1, n_sp = 30L, n_sites = 5L,
    phy = c(1, 0, 0.3), non = c(0.5, 1, 0.05), load = c(0.8, 0.4, -0.3)
  ))
  ci <- profile_ci_phylo_signal(fit, trait_idx = 1L)
  obj <- fit$tmb_obj
  par_hat <- fit$opt$par
  i_phy <- which(names(par_hat) == "theta_rr_phy")
  i_non <- which(names(par_hat) == "theta_diag_species")
  ## Every split of the other two traits, at several sizes of trait 1.
  starts <- expand.grid(a = c(0.3, 1, 2), b = c(0.05, 1), c = c(0.05, 1))
  best <- min(apply(starts, 1, function(size) {
    start <- par_hat
    start[i_phy] <- size
    stats::nlminb(start[-i_non], function(free) {
      par <- par_hat
      par[-i_non] <- free
      par[i_non] <- log(abs(par[i_phy[1]])) - stats::qlogis(ci$lower) / 2
      obj$fn(par)
    }, control = list(eval.max = 4000, iter.max = 2000))$objective
  }))
  expect_equal(
    2 * (best - fit$opt$objective), stats::qchisq(0.95, df = 1),
    tolerance = 0.005
  )
})

test_that("common = TRUE: refits that switch between two solutions still give the limit", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## The upper limit for trait 3 was NA: the search from one start closed in on
  ## a false jump and used up its steps.
  fit <- phylo_h2_common_fit(phylo_h2_obs_data(
    41, n_sp = 30L, n_sites = 5L,
    phy = c(0.3, 1, 2), non = c(1, 0.02, 0.1), load = c(0.8, 0.4, -0.3)
  ))
  expect_no_warning(ci <- profile_ci_phylo_signal(fit, trait_idx = 3L))
  expect_equal(ci$upper, 0.959, tolerance = 2e-3)
})

## ---- Units of the response -------------------------------------------------

test_that("a fit that never left its starting values gives no limits", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## Every trait had H2 = 0.2 and an interval from 0 to 1, without a warning.
  d <- phylo_h2_profile_data(6, n_sp = 40L, n_sites = 6L, sd_phy = c(1.2, 0.8))
  df <- d$df
  df$value <- 1e6 * df$value
  tree <- d$tree
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
      indep(0 + trait | species),
    data = df, trait = "trait", unit = "site", cluster = "species"
  )))
  skip_if(
    max(abs(extract_phylo_signal(fit)$H2 - 0.2)) > 1e-3,
    "the fit left its starting values"
  )
  for (idx in list(1:2, 2L)) {
    expect_warning(
      ci <- profile_ci_phylo_signal(fit, trait_idx = idx),
      class = "gllvmTMB_phylo_signal_profile_incomplete"
    )
    expect_true(all(is.na(ci$lower)) && all(is.na(ci$upper)))
  }
})

test_that("a likelihood that does not depend on H2 gives no limits, a wide interval stays", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_profile_data(6, n_sp = 30L, n_sites = 5L, sd_phy = c(1, 1))
  df <- d$df
  fit_tree <- function(tree) {
    suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
        indep(0 + trait | species),
      data = df, trait = "trait", unit = "site", cluster = "species"
    )))
  }
  ## With a star tree the two species variances cannot be told apart.
  star <- ape::stree(30L, "star")
  star$tip.label <- d$tree$tip.label
  star$edge.length <- rep(1, 30L)
  w <- expect_warning(
    ci <- profile_ci_phylo_signal(fit_tree(star)),
    class = "gllvmTMB_phylo_signal_profile_incomplete"
  )
  expect_match(conditionMessage(w), "same at every value")
  expect_true(all(is.na(ci$lower)) && all(is.na(ci$upper)))
  ## A tree that is almost a star says very little, but not nothing.
  near <- d$tree
  tip <- near$edge[, 2] <= 30L
  near$edge.length[!tip] <- near$edge.length[!tip] * 0.1
  near$edge.length[tip] <- near$edge.length[tip] +
    max(ape::node.depth.edgelength(near)) -
    ape::node.depth.edgelength(near)[near$edge[tip, 2]] +
    5 * max(d$tree$edge.length)
  expect_no_warning(ci <- profile_ci_phylo_signal(fit_tree(near)))
  expect_equal(ci$lower, c(0, 0))
  expect_equal(ci$upper, c(1, 1))
})

test_that("limits do not depend on the units of the response", {
  skip_on_cran()
  skip_if_not_installed("ape")
  ## In units 1000 times larger both limits for trait 3 were NA.
  d <- phylo_h2_obs_data(
    10, n_sp = 30L, n_sites = 5L,
    phy = c(1, 0, 0.3), non = c(0.5, 1, 0.05), load = c(0.8, 0.4, -0.3)
  )
  tree <- d$tree
  limits <- lapply(c(1, 1e-3), function(unit) {
    df <- d$df
    df$value <- unit * df$value
    fit <- suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
        indep(0 + trait | species) + latent(0 + trait | obs, d = 1),
      data = df, trait = "trait", unit = "species", unit_obs = "obs",
      cluster = "species"
    )))
    expect_no_warning(ci <- profile_ci_phylo_signal(fit))
    c(ci$lower, ci$upper)
  })
  expect_false(anyNA(unlist(limits)))
  expect_equal(limits[[1]], limits[[2]], tolerance = 1e-3)
})

test_that("a response near the residual SD floor gives a warning", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_obs_data(
    10, n_sp = 30L, n_sites = 5L,
    phy = c(1, 0, 0.3), non = c(0.5, 1, 0.05), load = c(0.8, 0.4, -0.3)
  )
  tree <- d$tree
  floor_warnings <- function(unit, f) {
    df <- d$df
    df$value <- unit * df$value
    fit <- suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +
        indep(0 + trait | species) + latent(0 + trait | obs, d = 1),
      data = df, trait = "trait", unit = "species", unit_obs = "obs",
      cluster = "species"
    )))
    n <- 0L
    withCallingHandlers(suppressMessages(f(fit)), warning = function(w) {
      if (inherits(w, "gllvmTMB_phylo_signal_residual_floor")) n <<- n + 1L
      invokeRestart("muffleWarning")
    })
    n
  }
  uses <- list(
    extract_phylo_signal,
    function(fit) extract_phylo_signal(fit, ci = TRUE),
    function(fit) profile_phylo_signal(fit, trait_idx = 1L, n_grid = 3L)
  )
  for (f in uses) expect_equal(floor_warnings(1e-6, f), 1L)
  for (unit in c(1, 1e-3)) {
    expect_equal(floor_warnings(unit, extract_phylo_signal), 0L)
  }
})

## ---- Species-level terms that H2 leaves out --------------------------------

test_that("other species-level terms refuse the profile and warn that H2 leaves them out", {
  skip_on_cran()
  skip_if_not_installed("ape")
  d <- phylo_h2_profile_data(6, n_sp = 40L, n_sites = 6L, sd_phy = c(1.2, 0.8))
  df <- d$df
  tree <- d$tree
  set.seed(1)
  df$x <- stats::rnorm(nrow(df))
  df$grp <- factor(sample(letters[1:8], nrow(df), TRUE))
  df$species_id <- factor(as.integer(df$species))
  fit_with <- function(term) {
    f <- stats::as.formula(paste(
      "value ~ 0 + trait + phylo_indep(0 + trait | species, tree = tree) +",
      "indep(0 + trait | species) +", term
    ))
    suppressMessages(suppressWarnings(gllvmTMB(
      f, data = df, trait = "trait", unit = "site", cluster = "species"
    )))
  }
  cases <- c(
    "phylo_scalar(species, tree = tree)" = "phylo_scalar()",
    "(1 | species)" = "(1 | species)",
    "(1 | species_id)" = "(1 | species_id)",
    "phylo_slope(x | species, tree = tree)" = "phylogenetic random slope"
  )
  for (term in names(cases)) {
    fit <- fit_with(term)
    expect_null(.phylo_signal_profile_route(fit))
    w <- expect_warning(
      extract_phylo_signal(fit),
      class = "gllvmTMB_phylo_signal_omitted_term"
    )
    expect_match(conditionMessage(w), cases[[term]], fixed = TRUE)
    err <- expect_error(
      suppressWarnings(profile_phylo_signal(fit, trait_idx = 1L, n_grid = 3L)),
      class = "gllvmTMB_phylo_signal_profile_unavailable"
    )
    expect_match(
      gsub("\\s+", " ", conditionMessage(err)), cases[[term]], fixed = TRUE
    )
  }
  ## The interval request falls back, labelled, with the same warning.
  fit <- fit_with("(1 | species)")
  expect_warning(
    ci <- suppressMessages(profile_ci_phylo_signal(fit)),
    class = "gllvmTMB_phylo_signal_omitted_term"
  )
  expect_true(all(ci$method == "wald(numeric)"))
  ## An intercept for another grouping is not a species-level term.
  fit <- fit_with("(1 | grp)")
  expect_no_warning(ci <- profile_ci_phylo_signal(fit))
  expect_true(all(ci$method == "profile"))
})
