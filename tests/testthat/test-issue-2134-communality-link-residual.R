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
