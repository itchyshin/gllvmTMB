# VP() and extract_proportions() must count intercept-only spatial fields
# and temporal states (#1728). extract_proportions() still leaves
# `(1 | group)`, propto and multi-kernel terms out unless
# `include_vp_components = TRUE`.

make_vp_1728_temporal_fit <- function() {
  set.seed(1728)
  dat <- expand.grid(
    series = paste0("s", 1:4),
    occasion = 1:5,
    trait = paste0("t", 1:3),
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  dat$value <- stats::rnorm(nrow(dat))
  suppressWarnings(gllvmTMB(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = occasion),
    data = dat, unit = "series", family = gaussian(), silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1, se = FALSE)
  ))
}

make_vp_1728_spatial_fit <- function() {
  testthat::skip_if_not_installed("fmesher")
  set.seed(1728)
  sim <- gllvmTMB::simulate_site_trait(
    n_sites = 30, n_species = 1, n_traits = 2,
    mean_species_per_site = 1,
    spatial_range = 0.3, sigma2_spa = c(0.4, 0.4),
    seed = 1728
  )
  df <- sim$data
  mesh <- tryCatch(
    gllvmTMB::make_mesh(df, c("lon", "lat"), cutoff = 0.1),
    error = function(e) NULL
  )
  testthat::skip_if(is.null(mesh), "mesh build failed")
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + spatial_indep(0 + trait | coords),
    data = df, mesh = mesh, family = gaussian(), silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1, se = FALSE)
  )))
}

make_vp_1728_group_fit <- function() {
  set.seed(3)
  n <- 20
  ns <- 6
  d <- expand.grid(
    trait = factor(c("a", "b", "c")),
    unit = factor(sprintf("u%02d", seq_len(n))),
    rep = 1:2
  )
  d$study <- factor(sample(seq_len(ns), nrow(d), replace = TRUE))
  z <- stats::rnorm(n)
  u <- stats::rnorm(ns, 0, 1.5)
  d$value <- c(0.8, 0.5, -0.6)[as.integer(d$trait)] * z[as.integer(d$unit)] +
    u[d$study] + stats::rnorm(nrow(d), sd = 0.5)
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1) + (1 | study),
    data = d, unit = "unit", trait = "trait", family = gaussian(),
    silent = TRUE, control = gllvmTMBcontrol(n_init = 1, se = FALSE)
  )))
}

make_fake_vp_fit_1728 <- function(use_extra = list(), report_extra = list(),
                                  extra = list()) {
  trait_levels <- c("t1", "t2")
  fit <- list(
    use = utils::modifyList(
      list(
        rr_B = FALSE, diag_B = TRUE, rr_W = FALSE, diag_W = FALSE,
        diag_species = FALSE, phylo_rr = FALSE, phylo_diag = FALSE,
        propto = FALSE, spde = FALSE
      ),
      use_extra
    ),
    report = utils::modifyList(
      list(sd_B = c(1, 1), sigma_eps = 1),
      report_extra
    ),
    n_traits = 2L,
    data = data.frame(
      trait = factor(rep(trait_levels, each = 2L), levels = trait_levels)
    ),
    trait_col = "trait",
    tmb_data = list(
      family_id_vec = rep(0L, 4L),
      link_id_vec = rep(0L, 4L),
      trait_id = rep(0:1, each = 2L)
    )
  )
  utils::modifyList(fit, extra)
}

test_that("VP() and extract_proportions() count a temporal_indep() state (#1728)", {
  skip_on_cran()
  fit <- make_vp_1728_temporal_fit()
  temporal <- extract_temporal(fit)
  v_temporal <- stats::setNames(temporal$variance$value, temporal$variance$trait)
  v_eps <- as.numeric(fit$report$sigma_eps)^2

  expect_no_warning(vp <- VP(fit))
  expect_true("temporal_diag" %in% colnames(vp))
  expect_null(attr(vp, "omitted_components"))
  total_vp <- v_temporal + v_eps
  expect_equal(unname(vp[, "temporal_diag"]), unname(v_temporal / total_vp),
               tolerance = 1e-8)
  expect_equal(unname(rowSums(vp)), rep(1, 3L), tolerance = 1e-8)

  expect_no_warning(p <- extract_proportions(fit, format = "wide"))
  expect_true("unique_temporal" %in% names(p))
  expect_equal(unname(p$unique_temporal * p$total_variance),
               unname(v_temporal), tolerance = 1e-8)
})

test_that("VP() and extract_proportions() convert a spatial_indep() field (#1728)", {
  skip_on_cran()
  fit <- make_vp_1728_spatial_fit()
  scale <- 1 / (4 * pi * as.numeric(fit$report$kappa)^2)
  v_spatial <- exp(-2 * as.numeric(fit$report$log_tau_spde)) * scale
  names(v_spatial) <- levels(fit$data[[fit$trait_col]])
  v_eps <- as.numeric(fit$report$sigma_eps)^2

  expect_no_warning(vp <- VP(fit))
  expect_true("spatial_diag" %in% colnames(vp))
  expect_null(attr(vp, "omitted_components"))
  total_vp <- v_spatial + v_eps
  expect_equal(unname(vp[, "spatial_diag"]), unname(v_spatial / total_vp),
               tolerance = 1e-8)

  expect_no_warning(p <- extract_proportions(fit, format = "wide"))
  expect_true("unique_spatial" %in% names(p))
  expect_equal(unname(p$unique_spatial * p$total_variance),
               unname(v_spatial), tolerance = 1e-8)
})

test_that("extract_proportions() keeps (1 | group) omitted unless asked (#1728)", {
  skip_on_cran()
  fit <- make_vp_1728_group_fit()
  expect_warning(
    extract_proportions(fit, format = "wide"),
    regexp = "study",
    class = "gllvmTMB_proportions_component_omitted"
  )
  p <- suppressWarnings(extract_proportions(fit, format = "wide"))
  expect_true("(1 | study)" %in% attr(p, "omitted_components"))
  expect_false("re_int_study" %in% names(p))

  expect_no_warning(
    p_vp <- extract_proportions(fit, format = "wide",
                                include_vp_components = TRUE)
  )
  expect_true("re_int_study" %in% names(p_vp))
  expect_null(attr(p_vp, "omitted_components"))
  s2_study <- exp(2 * as.numeric(fit$report$log_sigma_re_int))
  expect_equal(unname(p_vp$re_int_study * p_vp$total_variance),
               rep(s2_study, 3L), tolerance = 1e-8)
})

test_that("extract_proportions() rejects a non-scalar include_vp_components", {
  fit <- make_fake_vp_fit_1728()
  class(fit) <- c("gllvmTMB_multi", "list")
  expect_error(
    extract_proportions(fit, include_vp_components = NA),
    "include_vp_components"
  )
})

test_that("VP() uses report slots for fake spatial and temporal fixtures (#1728)", {
  scale <- 1 / (4 * pi * 1^2)
  fit_sp <- make_fake_vp_fit_1728(
    use_extra = list(spde = TRUE),
    report_extra = list(kappa = 1, log_tau_spde = log(c(1, 2)))
  )
  expect_no_warning(M <- VP(fit_sp))
  expect_true("spatial_diag" %in% colnames(M))
  v_sp <- c(1, 0.25) * scale
  expect_equal(unname(M["t1", ]), c(1, v_sp[1], 1) / (2 + v_sp[1]))
  expect_equal(unname(M["t2", c("diag_B", "spatial_diag", "residual")]),
               c(1, v_sp[2], 1) / (2 + v_sp[2]))

  fit_tm <- make_fake_vp_fit_1728(
    extra = list(temporal = list(active = TRUE, mode = "indep")),
    report_extra = list(temporal_sd = c(0.5, 1))
  )
  expect_no_warning(M <- VP(fit_tm))
  expect_true("temporal_diag" %in% colnames(M))
  expect_equal(unname(M["t1", ]), c(1, 0.25, 1) / 2.25)
  expect_equal(unname(M["t2", c("diag_B", "temporal_diag", "residual")]),
               c(1, 1, 1) / 3)
})

test_that("VP() still omits a spatial slope field (#1728)", {
  fit <- make_fake_vp_fit_1728(
    use_extra = list(spde = TRUE, spde_indep_slope = TRUE),
    report_extra = list(kappa = 1, log_tau_spde = log(c(1, 2)))
  )
  expect_warning(M <- VP(fit), class = "gllvmTMB_vp_component_omitted")
  expect_false("spatial_diag" %in% colnames(M))
  expect_true("spatial_*() field" %in% attr(M, "omitted_components") ||
                "spatial random intercepts and slopes" %in%
                  attr(M, "omitted_components"))
})

test_that("proportion vocabulary includes spatial and temporal components", {
  expect_true(all(c(
    "shared_spatial", "unique_spatial",
    "shared_temporal", "unique_temporal"
  ) %in% gllvmTMB:::.proportion_components()))
})

test_that("Wald and profile proportion paths keep temporal shares (#1728)", {
  skip_on_cran()
  fit <- make_vp_1728_temporal_fit()
  Tn <- fit$n_traits
  temporal <- extract_temporal(fit)
  v_temporal <- temporal$variance$value
  wide <- suppressWarnings(extract_proportions(fit, format = "wide"))
  at <- gllvmTMB:::.proportions_components_at(
    fit, fit$tmb_obj$env$last.par.best, c("unique_temporal", "residual"), Tn
  )
  expect_equal(unname(at$num[, "unique_temporal"]), unname(v_temporal),
               tolerance = 1e-8)
  target <- gllvmTMB:::.proportion_target_fn(
    fit, "unique_temporal", trait_idx = 1L
  )
  expect_false(is.null(target))
  expect_equal(target(fit$opt$par, fit), unname(wide$unique_temporal[1L]),
               tolerance = 1e-8)
})

test_that("Wald and profile proportion paths keep spatial shares (#1728)", {
  skip_on_cran()
  fit <- make_vp_1728_spatial_fit()
  Tn <- fit$n_traits
  scale <- 1 / (4 * pi * as.numeric(fit$report$kappa)^2)
  v_spatial <- exp(-2 * as.numeric(fit$report$log_tau_spde)) * scale
  wide <- suppressWarnings(extract_proportions(fit, format = "wide"))
  at <- gllvmTMB:::.proportions_components_at(
    fit, fit$tmb_obj$env$last.par.best, c("unique_spatial", "residual"), Tn
  )
  expect_equal(unname(at$num[, "unique_spatial"]), unname(v_spatial),
               tolerance = 1e-8)
  target <- gllvmTMB:::.proportion_target_fn(
    fit, "unique_spatial", trait_idx = 1L
  )
  expect_false(is.null(target))
  expect_equal(target(fit$opt$par, fit), unname(wide$unique_spatial[1L]),
               tolerance = 1e-8)
})

## A collapsed or sub-mesh spatial range: the continuum factor
## 1 / (4 * pi * kappa^2) no longer describes the field, and on pure noise it
## used to report a spatial share of 1.
make_vp_1728_noise_spatial_fit <- function(seed) {
  testthat::skip_if_not_installed("fmesher")
  set.seed(seed)
  n <- 60
  s <- expand.grid(site = factor(seq_len(n)), trait = factor(c("a", "b")))
  lon <- stats::runif(n)
  lat <- stats::runif(n)
  s$lon <- lon[s$site]
  s$lat <- lat[s$site]
  s$value <- stats::rnorm(nrow(s))
  mesh <- gllvmTMB::make_mesh(s, c("lon", "lat"), cutoff = 0.05)
  suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + spatial_indep(0 + trait | coords),
    data = s, mesh = mesh, family = gaussian(), silent = TRUE
  )))
}

test_that("a collapsed spatial range is omitted, not given share 1 (#1728)", {
  skip_on_cran()
  for (seed in c(3, 6)) {
    fit <- make_vp_1728_noise_spatial_fit(seed)
    diameter <- gllvmTMB:::.gllvmTMB_spatial_domain_diameter(fit)
    expect_lt(sqrt(8) / fit$report$kappa[1L], 0.02 * diameter)

    expect_warning(vp <- VP(fit), class = "gllvmTMB_vp_component_omitted")
    expect_false("spatial_diag" %in% colnames(vp))
    expect_true(length(attr(vp, "omitted_components")) > 0L)

    expect_warning(
      p <- extract_proportions(fit, format = "wide"),
      class = "gllvmTMB_proportions_component_omitted"
    )
    expect_false("unique_spatial" %in% names(p))
    expect_null(
      gllvmTMB:::.proportion_target_fn(fit, "unique_spatial", trait_idx = 1L)
    )
  }
})

test_that("a spatial range below the mesh spacing is omitted (#1728)", {
  testthat::skip_if_not_installed("fmesher")
  grid <- expand.grid(lon = 0:4, lat = 0:4)
  mesh <- gllvmTMB::make_mesh(grid, c("lon", "lat"), cutoff = 0.5)
  diameter <- sqrt(32)
  ## Range 0.5 is above 2% of the diameter but below the unit mesh spacing.
  expect_gt(0.5, 0.02 * diameter)
  fit <- make_fake_vp_fit_1728(
    use_extra = list(spde = TRUE),
    report_extra = list(kappa = sqrt(8) / 0.5, log_tau_spde = log(c(1, 2))),
    extra = list(mesh = mesh)
  )
  expect_warning(M <- VP(fit), class = "gllvmTMB_vp_component_omitted")
  expect_false("spatial_diag" %in% colnames(M))

  fit$report$kappa <- sqrt(8) / 3
  expect_no_warning(M <- VP(fit))
  expect_true("spatial_diag" %in% colnames(M))
})

test_that("plot(type = 'variance') labels the spatial and temporal shares", {
  skip_on_cran()
  skip_if_not_installed("ggplot2")
  fit <- make_vp_1728_temporal_fit()
  p <- suppressWarnings(plot(fit, type = "variance"))
  d <- if (inherits(p, "ggplot")) p$data else p$plot$data
  expect_true("Unique temporal" %in% as.character(d$component_label))
  expect_false("unique_temporal" %in% as.character(d$component_label))
})
