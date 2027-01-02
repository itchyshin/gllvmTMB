test_that("Poisson phylo_latent pre-Laplace joint density matches base R (issue #930)", {
  skip_on_cran()
  skip_if_not_installed("TMB")

  species_levels <- paste0("sp", seq_len(6))
  trait_levels <- c("a", "b", "c")
  S <- length(species_levels)
  P <- length(trait_levels)

  idx <- seq_len(S)
  A <- outer(idx, idx, function(i, j) 0.5^abs(i - j))
  dimnames(A) <- list(species_levels, species_levels)

  set.seed(930)
  df <- expand.grid(
    species = species_levels,
    trait = trait_levels,
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  df$species <- factor(df$species, levels = species_levels)
  df$trait <- factor(df$trait, levels = trait_levels)
  df$value <- stats::rpois(nrow(df), lambda = 3)

  fit <- suppressWarnings(suppressMessages(
    gllvmTMB(
      value ~ 0 + trait + phylo_latent(species, d = 1, vcv = A),
      data = df,
      trait = "trait",
      unit = "species",
      cluster = "species",
      family = stats::poisson(),
      control = gllvmTMBcontrol(
        optArgs = list(control = list(iter.max = 30, eval.max = 40))
      )
    )
  ))

  obj <- TMB::MakeADFun(
    data = fit$tmb_data,
    parameters = fit$tmb_params,
    map = fit$tmb_map,
    random = NULL,
    DLL = "gllvmTMB",
    silent = TRUE
  )

  par_names <- names(obj$par)
  expect_false("log_sigma_eps" %in% par_names)
  expect_identical(
    par_names,
    c(rep("b_fix", P), rep("theta_rr_phy", P), rep("g_phy", S))
  )

  Ar <- A + diag(1e-8, S)
  log_det_Ar <- as.numeric(determinant(Ar, logarithm = TRUE)$modulus)
  trait_idx <- as.integer(df$trait)
  species_idx <- as.integer(df$species)

  expected_nll <- function(b_fix, theta_rr_phy, g_phy) {
    eta <- b_fix[trait_idx] + theta_rr_phy[trait_idx] * g_phy[species_idx]
    data_nll <- -sum(stats::dpois(df$value, lambda = exp(eta), log = TRUE))
    quad_form <- as.numeric(t(g_phy) %*% solve(Ar, g_phy))
    prior_nll <- 0.5 * (S * log(2 * pi) + log_det_Ar + quad_form)
    data_nll + prior_nll
  }

  make_par <- function(b_fix, theta_rr_phy, g_phy) {
    par <- obj$par
    par[par_names == "b_fix"] <- b_fix
    par[par_names == "theta_rr_phy"] <- theta_rr_phy
    par[par_names == "g_phy"] <- g_phy
    par
  }

  b_fix_1 <- c(0.4, -0.2, 0.3)
  theta_1 <- c(0.9, 0.5, -0.6)
  g_phy_1 <- c(0.7, -0.8, 0.3, 0.5, -0.4, 0.1)

  par_1 <- make_par(b_fix_1, theta_1, g_phy_1)
  nll_engine_1 <- as.numeric(obj$fn(par_1))
  nll_ref_1 <- expected_nll(b_fix_1, theta_1, g_phy_1)

  expect_equal(nll_engine_1, nll_ref_1, tolerance = 1e-6)

  theta_2 <- c(-0.3, 0.8, 0.4)
  g_phy_2 <- c(-0.5, 0.6, -0.2, 0.9, 0.3, -0.7)

  par_2 <- make_par(b_fix_1, theta_2, g_phy_2)
  nll_engine_2 <- as.numeric(obj$fn(par_2))
  nll_ref_2 <- expected_nll(b_fix_1, theta_2, g_phy_2)

  expect_equal(nll_engine_2, nll_ref_2, tolerance = 1e-6)
  expect_equal(
    nll_engine_2 - nll_engine_1,
    nll_ref_2 - nll_ref_1,
    tolerance = 1e-6
  )

  par_loadings_shifted <- make_par(b_fix_1, theta_2, g_phy_1)
  nll_engine_shifted <- as.numeric(obj$fn(par_loadings_shifted))
  nll_ref_shifted <- expected_nll(b_fix_1, theta_2, g_phy_1)

  expect_gt(abs(nll_engine_shifted - nll_engine_1), 1e-3)
  expect_equal(
    nll_engine_shifted - nll_engine_1,
    nll_ref_shifted - nll_ref_1,
    tolerance = 1e-6
  )
})
