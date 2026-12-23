## #1976: spatial_latent()-only fits have no unit scores. The ordination
## helpers used to return NULL; they stop and point to the spatial route.

test_that("ordination helpers refuse a spatial_latent()-only fit and name the spatial route (#1976)", {
  skip_on_cran()
  if (!requireNamespace("fmesher", quietly = TRUE)) {
    skip("fmesher required")
  }
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE)

  set.seed(112704L)
  n <- 16L
  coords <- data.frame(
    site = seq_len(n),
    lon = c(
      0.22, 0.31, 0.44, 0.51, 0.58, 0.61, 0.65, 0.69,
      0.72, 0.75, 0.78, 0.55, 0.48, 0.41, 0.35, 0.28
    ),
    lat = c(
      0.25, 0.32, 0.38, 0.42, 0.48, 0.52, 0.55, 0.58,
      0.62, 0.66, 0.70, 0.45, 0.40, 0.36, 0.30, 0.27
    )
  )
  df <- expand.grid(
    site = coords$site,
    trait = c("t1", "t2", "t3"),
    stringsAsFactors = FALSE
  )
  df$lon <- coords$lon[match(df$site, coords$site)]
  df$lat <- coords$lat[match(df$site, coords$site)]
  df$unit <- df$site
  set.seed(99L)
  df$value <- stats::rnorm(nrow(df), 0.2 * as.numeric(factor(df$trait)), 0.4)
  df$site <- factor(df$site)
  df$trait <- factor(df$trait, levels = c("t1", "t2", "t3"))
  df$unit <- factor(df$unit, levels = levels(df$site))
  mesh <- gllvmTMB::make_mesh(df, c("lon", "lat"), cutoff = 0.11, extend = 0.1)
  fit_spatial <- function(formula) {
    suppressWarnings(suppressMessages(gllvmTMB::gllvmTMB(
      formula, data = df, unit = "site", mesh = mesh,
      family = stats::gaussian(), silent = TRUE,
      control = gllvmTMB::gllvmTMBcontrol(se = FALSE)
    )))
  }
  fit <- fit_spatial(value ~ 0 + trait + spatial_latent(0 + trait | unit, d = 1))
  expect_true(isTRUE(fit$use$spatial_latent))

  refused <- "gllvmTMB_ordination_spatial_latent_only"
  err <- expect_error(extract_ordination(fit, level = "unit"), class = refused)
  expect_match(conditionMessage(err), "spatial_latent()", fixed = TRUE)
  expect_match(
    conditionMessage(err), "extract_Sigma(fit, level = \"spatial\")", fixed = TRUE
  )
  expect_match(conditionMessage(err), "fit$report$Lambda_spde", fixed = TRUE)
  expect_error(extract_ordination(fit, level = "unit_obs"), class = refused)
  expect_error(getLV(fit), class = refused)
  expect_error(getLV(fit, se = TRUE), class = refused)
  expect_error(ordiplot(fit), class = refused)
  expect_error(ordiplot(fit, axes = 1L, biplot = FALSE), class = refused)

  ## The route named in the message works.
  expect_equal(dim(extract_Sigma(fit, level = "spatial")$Sigma), c(3L, 3L))
  expect_equal(dim(fit$report$Lambda_spde), c(3L, 1L))

  ## An ordinary latent() term still gives unit scores next to a spatial one.
  both <- fit_spatial(
    value ~ 0 + trait + latent(0 + trait | site, d = 1, unique = FALSE) +
      spatial_latent(0 + trait | unit, d = 1)
  )
  expect_equal(dim(getLV(both)), c(n, 1L))
  ## Spatial fits without shared axes keep the NULL for "no such tier".
  expect_null(getLV(fit_spatial(
    value ~ 0 + trait + spatial_indep(0 + trait | unit)
  )))
  expect_null(getLV(fit_spatial(
    value ~ 0 + trait + spatial_dep(0 + trait | unit)
  )))

  slope <- fit
  slope$use$spatial_latent <- FALSE
  slope$use$spde_latent_slope <- TRUE
  expect_error(getLV(slope), "spde_slope", class = refused)
})
