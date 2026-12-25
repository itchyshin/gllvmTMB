## #1133: spatial / iSDM prediction-map contract.
## Items 1-3 (A_proj at new locations, effort-free intensity, arm column)
## already landed with #1132/#1133. Item 4 is the remaining slice: RE-aware
## `se.fit` on `newdata` for ordinary intercept-only SPDE fits. Training-row
## `se.fit` stays fixed-effect-only. Coverage of the new map SE is unmeasured.

.spatial_map_1133_fixture <- function(n_sites = 36L, seed = 1L) {
  testthat::skip_if_not_installed("TMB")
  testthat::skip_if_not_installed("fmesher")
  set.seed(seed)
  sim <- gllvmTMB::simulate_site_trait(
    n_sites = n_sites, n_species = 1, n_traits = 2,
    mean_species_per_site = 1,
    spatial_range = 0.3, sigma2_spa = c(0.8, 0.8),
    seed = seed
  )
  df <- sim$data
  mesh <- tryCatch(
    gllvmTMB::make_mesh(df, c("lon", "lat"), cutoff = 0.08),
    error = function(e) NULL
  )
  testthat::skip_if(is.null(mesh), "mesh build failed")
  list(data = df, mesh = mesh)
}

.spatial_isdm_1133_fixture <- function(seed = 11L) {
  testthat::skip_if_not_installed("TMB")
  testthat::skip_if_not_installed("fmesher")
  set.seed(seed)
  n_cell <- 28L
  cells <- data.frame(
    cell_id = factor(paste0("c", seq_len(n_cell))),
    lon = stats::runif(n_cell),
    lat = stats::runif(n_cell),
    env = as.numeric(scale(stats::runif(n_cell)))
  )
  traits <- c("sp1", "sp2")
  mk <- function(src, kind, support) {
    d <- merge(cells, data.frame(trait = traits), by = NULL)
    d$isdm_source <- src
    d$support <- support
    eta <- -0.1 + 0.3 * d$env
    d$value <- if (kind == "count") {
      stats::rpois(nrow(d), support * exp(eta))
    } else {
      stats::rbinom(nrow(d), 1, -expm1(-support * exp(eta)))
    }
    d
  }
  dat <- rbind(mk("gbif", "count", 1.4), mk("survey", "pa", 0.9))
  dat$trait <- factor(dat$trait, levels = traits)
  dat$isdm_source <- factor(dat$isdm_source, levels = c("gbif", "survey"))
  dat$log_support <- log(dat$support)
  mesh <- tryCatch(
    gllvmTMB::make_mesh(dat, c("lon", "lat"), cutoff = 0.08),
    error = function(e) NULL
  )
  testthat::skip_if(is.null(mesh), "iSDM mesh build failed")
  list(data = dat, mesh = mesh)
}

test_that("#1133 item 1: SPDE predict() projects new in-hull coordinates", {
  skip_on_cran()
  fx <- .spatial_map_1133_fixture()
  df <- fx$data
  fit <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + spatial_indep(0 + trait | coords),
    data = df, mesh = fx$mesh, silent = TRUE
  )))
  expect_equal(fit$opt$convergence, 0L)
  expect_true(isTRUE(fit$use$spde))

  in_sample <- suppressMessages(predict(fit))
  on_train <- suppressMessages(predict(fit, newdata = df))
  expect_equal(on_train$est, in_sample$est)

  nd <- df[seq_len(6L), , drop = FALSE]
  nd$lon <- mean(df$lon)
  nd$lat <- mean(df$lat)
  nd$value <- NULL
  new_pred <- suppressMessages(predict(fit, newdata = nd))
  expect_true(all(is.finite(new_pred$est)))
  expect_gt(sd(new_pred$est), 0)

  far <- nd
  far$lon <- far$lon + 500
  far$lat <- far$lat + 500
  expect_warning(
    suppressMessages(predict(fit, newdata = far)),
    class = "gllvmTMB_predict_newdata_outside_mesh"
  )
})

test_that("#1133 items 2-3: spatial iSDM maps keep arm labels and effort-free intensity", {
  skip_on_cran()
  fx <- .spatial_isdm_1133_fixture()
  dat <- fx$data
  fam <- isdm_sources(gbif = poisson(), survey = binomial(link = "cloglog"))
  fit <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + trait:env + offset(log_support) +
      spatial_indep(0 + trait | cell_id),
    data = dat, trait = "trait", unit = "cell_id",
    family = fam, mesh = fx$mesh, silent = TRUE
  )))
  expect_equal(fit$opt$convergence, 0L)
  expect_true(isTRUE(fit$use$spde))

  in_sample <- suppressMessages(predict(fit, type = "link"))
  expect_true("isdm_source" %in% names(in_sample))
  expect_identical(
    as.character(in_sample$isdm_source),
    as.character(dat$isdm_source)
  )

  nd <- dat
  nd$value <- NULL
  on_new <- suppressMessages(predict(fit, newdata = nd, type = "link"))
  expect_true("isdm_source" %in% names(on_new))
  expect_equal(on_new$est, in_sample$est)

  nd0 <- nd
  nd0$log_support <- 0
  with_effort <- suppressMessages(predict(fit, newdata = nd, type = "link"))
  no_effort <- suppressMessages(predict(fit, newdata = nd0, type = "link"))
  expect_equal(with_effort$est - no_effort$est, log(dat$support))

  resp <- suppressMessages(predict(fit, newdata = nd0, type = "response"))
  i_pa <- nd0$isdm_source == "survey"
  expect_true(all(resp$est[i_pa] >= 0 & resp$est[i_pa] <= 1))
})

test_that("#1133 item 4: intercept-only SPDE newdata se.fit is RE-aware", {
  skip_on_cran()
  fx <- .spatial_map_1133_fixture()
  df <- fx$data
  fit <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + spatial_indep(0 + trait | coords),
    data = df, mesh = fx$mesh, silent = TRUE
  )))
  skip_if_not(isTRUE(fit$sd_report$pdHess), "spatial fit Hessian is not PD")

  train_se <- predict(fit, se.fit = TRUE)
  expect_true(isTRUE(attr(train_se, "se.fit.conditional")))
  expect_null(attr(train_se, "se.fit.re_aware"))

  map_se <- suppressMessages(predict(fit, newdata = df, se.fit = TRUE))
  expect_true("se.fit" %in% names(map_se))
  expect_true(all(is.finite(map_se$se.fit)))
  expect_true(all(map_se$se.fit > 0))
  expect_false(isTRUE(attr(map_se, "se.fit.conditional")))
  expect_true(isTRUE(attr(map_se, "se.fit.re_aware")))

  ## Field uncertainty is part of the map SE, so at least one training row
  ## must be strictly wider than the historical fixed-effect-only SE.
  expect_true(any(map_se$se.fit > train_se$se.fit + 1e-8))
  expect_true(all(map_se$se.fit + 1e-8 >= train_se$se.fit))

  nd <- df[seq_len(8L), , drop = FALSE]
  nd$lon <- mean(df$lon)
  nd$lat <- mean(df$lat)
  new_se <- suppressMessages(predict(fit, newdata = nd, se.fit = TRUE))
  expect_true(all(is.finite(new_se$se.fit)))
  expect_true(all(new_se$se.fit > 0))

  resp <- suppressMessages(predict(
    fit, newdata = nd, se.fit = TRUE, type = "response"
  ))
  expect_equal(resp$se.fit, new_se$se.fit)
})

test_that("#1133 item 4: spatial_latent newdata se.fit is finite", {
  skip_on_cran()
  fx <- .spatial_map_1133_fixture()
  df <- fx$data
  fit <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + spatial_latent(0 + trait | coords, d = 1),
    data = df, mesh = fx$mesh, silent = TRUE
  )))
  skip_if_not(isTRUE(fit$sd_report$pdHess), "spatial_latent Hessian is not PD")
  expect_equal(fit$tmb_data$spde_lv_k, 1L)

  in_sample <- suppressMessages(predict(fit))
  on_train <- suppressMessages(predict(fit, newdata = df))
  expect_equal(on_train$est, in_sample$est)

  map_se <- suppressMessages(predict(fit, newdata = df[seq_len(8L), ], se.fit = TRUE))
  expect_true(all(is.finite(map_se$se.fit)))
  expect_true(all(map_se$se.fit > 0))
  expect_true(isTRUE(attr(map_se, "se.fit.re_aware")))
})

test_that("#1133 item 4: unsupported newdata se.fit stays refused with a next step", {
  skip_on_cran()
  fx <- .spatial_map_1133_fixture()
  df <- fx$data

  fit_sp <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + spatial_indep(0 + trait | coords),
    data = df, mesh = fx$mesh, silent = TRUE
  )))
  err_re0 <- tryCatch(
    predict(fit_sp, newdata = df[seq_len(3L), ], se.fit = TRUE, re_form = ~0),
    error = function(e) e
  )
  expect_s3_class(err_re0, "gllvmTMB_predict_se_newdata_unsupported")
  expect_match(
    conditionMessage(err_re0),
    "training rows|spatial_indep",
    ignore.case = TRUE
  )

  fit_mix <- suppressMessages(suppressWarnings(gllvmTMB::gllvmTMB(
    value ~ 0 + trait + spatial_indep(0 + trait | coords) +
      latent(0 + trait | site, d = 1),
    data = df, mesh = fx$mesh, silent = TRUE
  )))
  err_mix <- tryCatch(
    predict(fit_mix, newdata = df[seq_len(3L), ], se.fit = TRUE),
    error = function(e) e
  )
  expect_s3_class(err_mix, "gllvmTMB_predict_se_newdata_unsupported")

  sim <- simulate_site_trait(
    n_sites = 15, n_species = 3, n_traits = 3,
    mean_species_per_site = 4,
    Lambda_B = matrix(c(0.6, 0.4, -0.3), 3, 1),
    seed = 2025
  )
  fit_ns <- gllvmTMB(
    value ~ 0 + trait + (0 + trait):env_1 + latent(0 + trait | site, d = 1),
    data = sim$data
  )
  err_ns <- tryCatch(
    predict(fit_ns, newdata = sim$data[1:3, ], se.fit = TRUE),
    error = function(e) e
  )
  expect_s3_class(err_ns, "gllvmTMB_predict_se_newdata_unsupported")
})
