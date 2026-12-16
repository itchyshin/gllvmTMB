## Wave 7B (W7G-01): the 2-component Wald shortcut for phylogenetic H^2
## (log_sd_phy_diag vs theta_diag_species) ignored the shared phylo_latent
## block. phylo_diag is only populated when phylo_unique is paired with
## phylo_latent, so whenever the shortcut fired its interval was centred on
## sd_phy_diag^2 / (sd_phy_diag^2 + sd_q^2) instead of the reported H^2,
## which also includes diag(Lambda_phy Lambda_phy^T).

test_that("paired phylo_latent + phylo_unique Wald H^2 CI is centred on H^2", {
  skip_on_cran()
  testthat::skip_if_not_installed("ape")
  set.seed(11)
  n_sp <- 40L
  Tn <- 3L
  tree <- ape::rcoal(n_sp)
  tree$tip.label <- paste0("sp", seq_len(n_sp))
  Cphy <- ape::vcv(tree, corr = TRUE)
  sim <- gllvmTMB::simulate_site_trait(
    n_sites = 25, n_species = n_sp, n_traits = Tn,
    mean_species_per_site = n_sp, Cphy = Cphy,
    sigma2_phy = rep(1.5, Tn), sigma2_sp = rep(0.7, Tn),
    Lambda_B = matrix(0, Tn, 1L), psi_B = rep(0, Tn),
    sigma2_eps = 0.3, seed = 11
  )
  df <- sim$data
  levels(df$species) <- tree$tip.label
  ## Add a shared phylogenetic factor so Lambda_phy carries real variance.
  L <- c(1.2, 0.8, -0.6)
  a <- as.numeric(t(chol(Cphy)) %*% stats::rnorm(n_sp))
  df$value <- df$value + L[as.integer(df$trait)] * a[as.integer(df$species)]
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_latent(species, d = 1) +
      phylo_unique(species) + unique(0 + trait | species),
    data = df, trait = "trait", unit = "site", phylo_tree = tree
  )))
  skip_if_not(isTRUE(fit$sd_report$pdHess), "Hessian not PD on this platform")
  expect_true(isTRUE(fit$use$phylo_rr))
  expect_true(isTRUE(fit$use$phylo_diag))
  expect_true(isTRUE(fit$use$diag_species))

  ## The shared phylogenetic block is really present (old guard would fire).
  rep <- fit$tmb_obj$report(fit$tmb_obj$env$last.par.best)
  Lphy <- as.matrix(rep[["Lambda_phy"]])
  expect_gt(min(rowSums(Lphy^2)), 0.05)
  ## Independent full H^2: unit = site, so the non-phylo species tier is sd_q.
  v_phy <- rowSums(Lphy^2) + as.numeric(rep[["sd_phy_diag"]])^2
  H2_ind <- v_phy / (v_phy + as.numeric(rep[["sd_q"]])^2)

  w <- .phylo_signal_wald_ci(fit, level = 0.95)
  expect_equal(w$H2, H2_ind, tolerance = 1e-8)
  expect_true(all(w$method == "wald(numeric)"))
  expect_true(all(is.finite(w$lower)) && all(is.finite(w$upper)))
  ## Symmetric on the logit scale, so the midpoint must map back to H^2.
  centre <- stats::plogis((stats::qlogis(w$lower) + stats::qlogis(w$upper)) / 2)
  expect_equal(centre, H2_ind, tolerance = 1e-6)
  expect_true(all(w$lower < w$H2 & w$H2 < w$upper))
})
