## refs #1933: a replicated temporal+spatial Gaussian fixture can report
## optimizer convergence 0 with AR1 phi near 0.9 and SPDE kappa in the
## hundreds or thousands. The practical range is then a tiny fraction of
## the coordinate domain, and the fit used to look converged.

.issue_1933_fixture <- function() {
  key <- expand.grid(
    series = paste0("s", 1:4), occasion = 1:4,
    measurement = c("m1", "m2"), KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  key$lon <- c(0, 1, 0, 1, .2, .8, .3, .7, .1, .9, .4, .6, .25, .75, .45, .55)[
    match(paste(key$series, key$occasion), paste(rep(paste0("s", 1:4), each = 4), rep(1:4, 4)))]
  key$lat <- c(0, 0, 1, 1, .8, .2, .7, .3, .4, .6, .9, .1, .25, .75, .55, .45)[
    match(paste(key$series, key$occasion), paste(rep(paste0("s", 1:4), each = 4), rep(1:4, 4)))]
  data <- key[rep(seq_len(nrow(key)), each = 3L), , drop = FALSE]
  data$trait <- rep(paste0("t", 1:3), nrow(key))
  data$value <- with(data, as.numeric(factor(trait)) + .1 * occasion +
    c(s1 = -.2, s2 = .15, s3 = .05, s4 = .3)[series] +
    c(m1 = -.03, m2 = .03)[measurement])
  list(data = data, mesh = make_mesh(data, c("lon", "lat"), cutoff = .05))
}

.issue_1933_fit <- function(fx) {
  suppressWarnings(gllvmTMB(
    value ~ 0 + trait +
      temporal_indep(0 + trait | series, time = occasion, replicate = measurement) +
      spatial_indep(0 + trait | coords, mesh = fx$mesh),
    data = fx$data, unit = "series", family = gaussian(), silent = TRUE,
    control = gllvmTMBcontrol(se = FALSE)
  ))
}

test_that("spatial range metric flags a collapsed kappa and ignores a healthy one", {
  collapsed <- list(
    use = list(spde = TRUE),
    report = list(kappa = 743),
    mesh = list(loc_xy = cbind(lon = c(0, 1, 0, 1), lat = c(0, 0, 1, 1)))
  )
  healthy <- collapsed
  healthy$report$kappa <- 2
  metric_bad <- gllvmTMB:::.gllvmTMB_spatial_range_metric(collapsed)
  metric_ok <- gllvmTMB:::.gllvmTMB_spatial_range_metric(healthy)
  expect_true(metric_bad$collapsed)
  expect_lt(metric_bad$value, 0.02)
  expect_false(metric_ok$collapsed)
  expect_gt(metric_ok$value, 0.02)
  expect_identical(
    gllvmTMB:::.gllvmTMB_spatial_range_collapse_params(collapsed)$name,
    "kappa_spde"
  )
  expect_null(gllvmTMB:::.gllvmTMB_spatial_range_collapse_params(healthy))
  expect_null(gllvmTMB:::.gllvmTMB_spatial_range_metric(list(use = list())))
})

test_that("#1933 temporal+spatial fixture is a boundary fit, not a silent success", {
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")
  fx <- .issue_1933_fixture()
  fit <- .issue_1933_fit(fx)
  par <- fit$tmb_obj$env$parList(fit$opt$par)
  phi <- as.numeric((1 - 1e-6) * tanh(par$theta_temporal_time))
  kappa <- as.numeric(exp(par$log_kappa_spde))
  practical_range <- sqrt(8) / kappa
  diameter <- gllvmTMB:::.gllvmTMB_spatial_domain_diameter(fit)

  expect_identical(fit$opt$convergence, 0L)
  expect_gt(phi, 0.85)
  expect_gt(kappa, 100)
  expect_lt(practical_range / diameter, 0.02)
  expect_true("kappa_spde" %in% fit$fit_health$boundary_params$name)
  expect_identical(fit$fit_health$convergence_status, "boundary")
  expect_false(isTRUE(fit$fit_health$converged))
  ## Restart gate still reads `boundary_flags`; adding the range there
  ## would change estimates.
  expect_identical(fit$fit_health$boundary_flags, character(0))

  chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
  expect_identical(chk$status[chk$component == "optimizer_convergence"], "PASS")
  expect_identical(chk$status[chk$component == "max_gradient"], "PASS")
  expect_identical(chk$status[chk$component == "spatial_range_collapse"], "WARN")
  expect_identical(chk$status[chk$component == "convergence_status"], "WARN")
  expect_true(any(
    chk$component == "boundary_flags" &
      chk$status == "WARN" &
      chk$value == "boundary_kappa_spde"
  ))
})

test_that("a healthy spatial_indep fit keeps a usable range and stays converged", {
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")
  skip_on_cran()
  dat <- read.csv(test_path("fixtures", "spatial-plateau.csv"))
  dat$site <- factor(dat$site)
  dat$trait <- factor(dat$trait)
  mesh <- make_mesh(dat, c("x", "y"), cutoff = 0.1)
  fit <- gllvmTMB(
    value ~ 0 + trait + spatial_indep(0 + trait | coords),
    data = dat, unit = "site", mesh = mesh, family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  )
  metric <- gllvmTMB:::.gllvmTMB_spatial_range_metric(fit)
  expect_false(metric$collapsed)
  expect_gt(metric$value, 0.02)
  expect_identical(fit$fit_health$convergence_status, "converged")
  chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
  expect_identical(chk$status[chk$component == "spatial_range_collapse"], "PASS")
})

test_that("spatial random-slope fields are not screened for range collapse", {
  skip_if_not_installed("TMB")
  skip_if_not_installed("fmesher")
  skip_on_cran()
  dat <- read.csv(test_path("fixtures", "spatial-plateau.csv"))
  dat$site <- factor(dat$site)
  dat$trait <- factor(dat$trait)
  set.seed(1933)
  dat$x_cov <- rnorm(nlevels(dat$site))[as.integer(dat$site)]
  mesh <- make_mesh(dat, c("x", "y"), cutoff = 0.1)
  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + spatial_indep(1 + x_cov | coords),
    data = dat, unit = "site", mesh = mesh, family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  ))
  expect_false(isTRUE(fit$use$spde))
  expect_false("kappa_spde" %in% fit$fit_health$boundary_params$name)
  chk <- check_gllvmTMB(fit, laplace_accuracy = FALSE)
  expect_false("spatial_range_collapse" %in% chk$component)
})

test_that("check_gllvmTMB help limits the range screen to intercept-only fields", {
  for (path in list(
    gllvmTMB_pkg_file("man", "check_gllvmTMB.Rd"),
    gllvmTMB_pkg_file("R", "diagnose.R")
  )) {
    skip_if_not(!is.na(path) && file.exists(path), "package source not found")
    text <- paste(readLines(path, warn = FALSE), collapse = " ")
    text <- gsub("[[:space:]]+", " ", gsub("#'", " ", text, fixed = TRUE))
    expect_match(text, "For a fit with an intercept-only spatial field", fixed = TRUE)
    expect_match(text, "random slopes are not screened", fixed = TRUE)
    expect_false(grepl("For any fit with an SPDE spatial term", text, fixed = TRUE))
  }
})

test_that("NEWS records the intercept-only spatial range boundary rule", {
  path <- gllvmTMB_pkg_file("NEWS.md")
  skip_if_not(!is.na(path) && file.exists(path), "package source not found")
  news <- readLines(path, warn = FALSE)
  entry <- grep("spatial_range_collapse", news, fixed = TRUE, value = TRUE)
  expect_length(entry, 1L)
  expect_match(entry, "intercept-only spatial field", fixed = TRUE)
  expect_match(entry, "convergence_status = \"boundary\"", fixed = TRUE)
})
