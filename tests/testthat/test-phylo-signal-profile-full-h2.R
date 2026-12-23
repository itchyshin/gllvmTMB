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
