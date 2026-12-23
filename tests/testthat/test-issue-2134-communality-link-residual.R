## #2134: the Wald communality interval used a link residual of zero when the
## residual was unavailable, so it described S / (S + U), not S / (S + U + r).

.i2134 <- new.env(parent = emptyenv())

communality_fit_2134 <- function() {
  if (is.null(.i2134$fit)) {
    T_n <- 6L
    set.seed(2026002L)
    sim <- simulate_site_trait(
      n_sites = 40L, n_species = 1L, n_traits = T_n,
      mean_species_per_site = 1, n_predictors = 1,
      alpha = rep(0, T_n), beta = matrix(0, T_n, 1L),
      Lambda_B = matrix(c(1.5, 1.2, 0.9, 0.6, 0.3, 0), T_n, 1L),
      psi_B = rep(1, T_n), sigma2_eps = 0, seed = 2026002L
    )
    df <- sim$data
    df$value <- stats::rbinom(nrow(df), 1L, stats::pnorm(df$value))
    .i2134$fit <- suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | site, d = 1) +
        unique(0 + trait | site),
      data = df, family = stats::binomial(link = "probit")
    )))
  }
  .i2134$fit
}

test_that("an NA link residual gives an NA Wald communality row for that trait only", {
  skip_on_cran()
  fit <- communality_fit_2134()
  wald <- function(f, ...) suppressWarnings(suppressMessages(
    extract_communality(f, level = "unit", ci = TRUE, method = "wald", ...)
  ))
  ref <- wald(fit)
  ## Two links on one trait: link_residual_per_trait() returns NA for it.
  bad <- fit
  row2 <- which(bad$tmb_data$trait_id == 1L)[1L]
  bad$tmb_data$link_id_vec[row2] <- 0L
  point <- suppressWarnings(suppressMessages(
    extract_communality(bad, level = "unit")
  ))
  expect_true(is.na(point[[2L]]))
  out <- wald(bad)
  expect_true(all(is.na(out[2L, c("c2", "lower", "upper")])))
  expect_equal(out[-2L, ], ref[-2L, ])
  expect_equal(out$c2, unname(point), tolerance = 1e-8)
  ci <- suppressWarnings(suppressMessages(
    confint(bad, parm = "communality:unit:trait_2", method = "wald")
  ))
  expect_true(all(is.na(ci)))
  ## Zero is used only when the user asks for it.
  expect_equal(wald(bad, link_residual = "none"),
               wald(fit, link_residual = "none"))
  expect_true(is.finite(wald(bad, link_residual = "none")$c2[2L]))
})

test_that("an unsupported link stops the Wald communality helper by name", {
  skip_on_cran()
  bad <- communality_fit_2134()
  bad$tmb_data$link_id_vec[] <- 99L
  expect_error(
    gllvmTMB:::.communality_wald_ci(bad, tier = "unit", trait_idx = 1L),
    class = "gllvmTMB_link_residual_unsupported_link"
  )
})

## Every trait has Poisson and cloglog rows, so every link residual is NA.
test_that("point, Wald and bootstrap agree when every link residual is NA", {
  skip_on_cran()
  set.seed(11)
  n <- 60L
  z <- stats::rnorm(n)
  d <- expand.grid(
    cell = factor(seq_len(n)), trait = factor(c("sp1", "sp2", "sp3")),
    src = c("gbif", "survey"), stringsAsFactors = FALSE
  )
  eta <- 0.2 + c(1, 0.8, -0.7)[as.integer(d$trait)] * z[as.integer(d$cell)]
  d$isdm_source <- d$src
  d$value <- ifelse(
    d$src == "gbif", stats::rpois(nrow(d), exp(eta)),
    stats::rbinom(nrow(d), 1L, -expm1(-exp(eta)))
  )
  d$src <- factor(d$src)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + trait:src + latent(0 + trait | cell, d = 1),
    data = d, trait = "trait", unit = "cell",
    family = isdm_sources(
      gbif = stats::poisson(), survey = stats::binomial("cloglog")
    )
  )))
  quiet <- function(x) suppressWarnings(suppressMessages(x))
  expect_true(all(is.na(quiet(link_residual_per_trait(fit)))))

  none <- quiet(extract_Sigma(fit, link_residual = "none"))
  expect_true(all(is.finite(none$Sigma)))
  off <- upper.tri(none$Sigma)
  auto <- quiet(extract_Sigma(fit))
  expect_true(all(is.na(diag(auto$Sigma))))
  expect_equal(auto$Sigma[off], none$Sigma[off])
  expect_true(all(is.na(auto$R)))

  comm <- function(...) quiet(extract_communality(fit, ...))
  expect_true(all(is.na(comm())))
  wald <- comm(ci = TRUE, method = "wald")
  boot <- comm(ci = TRUE, method = "bootstrap", nsim = 2, seed = 1)
  cols <- c("c2", "lower", "upper")
  expect_true(all(is.na(wald[cols])))
  expect_true(all(is.na(boot[cols])))
  expect_true(all(is.finite(comm(link_residual = "none"))))

  ## The warning "Returning NA" is now true.
  seen <- capture_warnings(cov <- getResidualCov(fit))
  expect_match(seen, "Returning NA", fixed = TRUE, all = FALSE)
  expect_true(all(is.na(diag(cov))))
  expect_true(all(is.na(quiet(getResidualCor(fit)))))
  omega <- quiet(extract_Omega(fit, tiers = "unit"))
  expect_true(all(is.na(diag(omega$Omega))))
  expect_true(all(is.na(quiet(extract_correlations(fit))$correlation)))
  expect_error(
    quiet(plot(fit, type = "ordination", standardize_loadings = TRUE)),
    "total variance is unavailable"
  )
  expect_s3_class(quiet(plot(fit, type = "ordination")), "ggplot")
  ## The correlation plots fall back to the latent scale and say so.
  for (type in c("correlation", "correlation_ellipse")) {
    expect_message(
      p <- suppressWarnings(plot(fit, type = type)), "latent-scale"
    )
    expect_match(p$labels$subtitle, "Latent scale")
  }
  cells <- suppressMessages(suppressWarnings(
    gllvmTMB:::.correlation_plot_data_gtmb(fit)
  ))
  cells <- cells[cells$triangle == "upper", ]
  expect_equal(
    cells$estimate, none$R[cbind(cells$i, cells$j)], tolerance = 1e-8
  )
  ## Values that are NA by definition are not lost refits.
  seen <- capture_warnings(suppressMessages(
    extract_communality(fit, ci = TRUE, method = "bootstrap", nsim = 2, seed = 1)
  ))
  expect_false(any(grepl("attrition", seen)))
  expect_s3_class(
    quiet(plot_correlations(fit, link_residual = "none")), "ggplot"
  )
})
