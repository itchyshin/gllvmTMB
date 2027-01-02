# Fits that worked before the input guards must still work with them.

guard_fit_data <- function(n_units = 20L) {
  set.seed(1230)
  d <- expand.grid(trait = paste0("t", 1:3), unit = seq_len(n_units))
  d$unit <- factor(d$unit)
  z <- stats::rnorm(n_units)
  d$latent <- z[as.integer(d$unit)] + stats::rnorm(nrow(d), sd = 0.5)
  d$y <- d$latent
  d
}

test_that("a plain control list still fits, and summary() survives a broken report", {
  skip_on_cran()
  d <- guard_fit_data()
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d, trait = "trait", unit = "unit", control = list(n_init = 1), silent = TRUE
  )))
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_equal(fit$opt$convergence, 0)

  empty <- stats::setNames(numeric(), character())
  same <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d, trait = "trait", unit = "unit", Xcoef_fixed = empty,
    control = list(n_init = 1), silent = TRUE
  )))
  expect_equal(same$opt$objective, fit$opt$objective)

  fit$report$Lambda_B[] <- NaN
  fit$report$Sigma_B[] <- NaN
  broken <- suppressMessages(suppressWarnings(summary(fit)))
  expect_false(is.null(broken))
})

test_that("cutpoints of a fit with only binary ordinal traits are an empty table", {
  skip_on_cran()
  d <- guard_fit_data()
  d$y <- factor(ifelse(d$latent > 0, 2, 1), ordered = TRUE)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d, trait = "trait", unit = "unit", family = ordinal_probit(), silent = TRUE
  )))
  expect_identical(nrow(extract_cutpoints(fit, quiet = TRUE)), 0L)
})

test_that("bootstrap repeatability bounds are matched by name before their length", {
  expect_identical(
    .repeatability_bootstrap_bound(c(c = 3, a = 1, b = 2), c("a", "b"), "lower"),
    c(1, 2)
  )
  expect_error(.repeatability_bootstrap_bound(1:3, c("a", "b"), "lower"),
               class = "gllvmTMB_invalid_bootstrap_Sigma")
})

test_that("one-column matrix coordinates work in the UTM helpers", {
  skip_if_not_installed("sf")
  d <- data.frame(lon = c(-130, -131.4), lat = c(52.1, 53.4))
  m <- d
  m$lon <- matrix(d$lon)
  m$lat <- matrix(d$lat)
  expect_equal(suppressMessages(suppressWarnings(get_crs(m, c("lon", "lat")))),
               suppressMessages(suppressWarnings(get_crs(d, c("lon", "lat")))))
  expect_equal(
    suppressMessages(suppressWarnings(add_utm_columns(m, c("lon", "lat"))))[c("X", "Y")],
    suppressMessages(suppressWarnings(add_utm_columns(d, c("lon", "lat"))))[c("X", "Y")]
  )
})

temporal_mock <- function(data, series_col = "series", time_col = "time") {
  structure(list(
    temporal = list(active = TRUE, series_col = series_col, time_col = time_col),
    data = data, trait_col = "trait",
    opt = list(objective = 12, convergence = 0L, par = c(theta = 0.25)),
    tmb_data = list(y = seq_len(nrow(data)))
  ), class = "gllvmTMB_multi")
}

test_that("temporal fits timed in different units on the same rows compare", {
  local_mocked_bindings(
    .gllvmTMB_predict_unhandled_re_tiers = function(object, handled) character(),
    .temporal_selection_aic = function(x) 26,
    .package = "gllvmTMB"
  )
  d <- data.frame(
    trait = factor(rep("a", 6L)),
    series = rep(c("s1", "s2"), each = 3L), site = rep(c("x", "y"), each = 3L),
    time = c(1:3, 1:3)
  )
  d$day <- d$time * 7
  ar1 <- temporal_mock(d)
  ou <- temporal_mock(d, series_col = "site", time_col = "day")
  expect_identical(compare_temporal(ar1 = ar1, ou = ou)$model, c("ar1", "ou"))
  ou$data$day <- c(14, 7, 21, 7, 14, 21)
  expect_error(compare_temporal(ar1 = ar1, ou = ou), "identical response rows")
  ou$data$day <- d$day
  ou$data$site <- c("x", "x", "y", "y", "y", "y")
  expect_error(compare_temporal(ar1 = ar1, ou = ou), "identical response rows")
})

test_that("factor axis labels and a logical group still build a constraint", {
  M <- confirmatory_lambda(c("a", "b"), c("A", "B"), 2, c(A = 1, B = 2),
                           axis_labels = factor(c("x", "y")))
  expect_identical(colnames(M), c("x", "y"))
  group <- c(TRUE, FALSE)
  expect_identical(
    confirmatory_lambda(c("a", "b"), group, 1, c("TRUE" = 1)),
    confirmatory_lambda(c("a", "b"), as.character(group), 1, c("TRUE" = 1))
  )
})

test_that("a short tree that is ultrametric up to rounding is accepted", {
  star <- function(lengths) {
    structure(list(edge = cbind(3L, 1:2), edge.length = lengths,
                   tip.label = c("a", "b"), Nnode = 1L), class = "phylo")
  }
  expect_true(.gllvm_validate_phylo_tree(star(c(0.01, 0.01 + 1e-9)))$is_ultrametric)
  expect_error(.gllvm_validate_phylo_tree(star(c(0.01, 0.0101 + 1e-5))), "ultrametric")
})

test_that("print() of a reportable table accepts max_rows = Inf", {
  x <- .reportable_table(data.frame(value = c(1, 2, 3)))
  expect_identical(capture.output(print(x, max_rows = Inf)), capture.output(print(x)))
})

test_that("Wald repeatability keeps the estimates when the covariance has gaps", {
  fit <- structure(list(
    data = data.frame(trait = factor(c("a", "b"))), trait_col = "trait",
    sd_report = list(cov.fixed = matrix(NaN, 1L, 1L), pdHess = TRUE),
    tmb_obj = list(
      env = list(last.par.best = 0, random = integer()),
      report = function(par) list(sd_B = rep(exp(par), 2L), sd_W = c(1, 1))
    )
  ), class = "gllvmTMB_multi")
  local_mocked_bindings(
    .confint_require_sdreport = function(...) NULL,
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .gllvmTMB_require_unweighted_inference = function(...) NULL,
    link_residual_per_trait = function(...) numeric(2L),
    .icc_observation_residual = function(...) numeric(2L),
    .package = "gllvmTMB"
  )
  for (cov in list(matrix(NaN), matrix(NA_real_))) {
    fit$sd_report$cov.fixed <- cov
    out <- extract_repeatability(fit)
    expect_equal(out$R, c(0.5, 0.5))
    expect_true(all(is.na(out$lower)) && all(is.na(out$upper)))
  }
})

test_that("bootstrap repeatability keeps the other traits when one is NA", {
  fit <- structure(list(
    data = data.frame(trait = factor(c("a", "b"))), trait_col = "trait"
  ), class = "gllvmTMB_multi")
  local_mocked_bindings(
    .gllvmTMB_mspl_assert_inference = function(...) NULL,
    .gllvmTMB_require_unweighted_inference = function(...) NULL,
    bootstrap_Sigma = function(...) list(
      point_est = list(ICC_site = c(a = NA_real_, b = 0.4)),
      ci_lower = list(ICC_site = c(a = NaN, b = 0.2)),
      ci_upper = list(ICC_site = c(a = NaN, b = 0.6))
    ),
    .package = "gllvmTMB"
  )
  out <- extract_repeatability(fit, method = "bootstrap", nsim = 2)
  expect_identical(out$trait, c("a", "b"))
  expect_equal(out$R, c(NA, 0.4))
  expect_equal(out$lower, c(NaN, 0.2))
  expect_equal(out$upper, c(NaN, 0.6))
})

test_that("matrix or array forms of single values work as on main", {
  make <- function(...) {
    fixed_effect_priors("logit", "a", "a:x", standardized = TRUE, ...)
  }
  ref <- make(intercept_scale = 2, slope_scale = 3)
  ## The calibration record keeps the dimensions as supplied, as on `main`.
  plain <- function(p) {
    attr(p, "calibration") <- lapply(attr(p, "calibration"), as.vector)
    p
  }
  for (wrap in list(matrix, array)) {
    out <- make(intercept_scale = wrap(2), slope_scale = wrap(3))
    expect_equal(plain(out), ref)
    expect_equal(
      plain(fixed_effect_priors(wrap("logit"), wrap("a"), wrap("a:x"),
                                standardized = wrap(TRUE), intercept_scale = 2,
                                slope_scale = 3)),
      ref
    )
  }
  prof <- data.frame(rho = c(-0.5, 0, 0.5, 0.9), delta_deviance = c(5, 1, 0, 6))
  for (level in list(matrix(0.95), array(0.95))) {
    expect_identical(profile_cross_rho_ci(prof, level),
                     profile_cross_rho_ci(prof, 0.95))
  }
  expect_identical(.drop_scalar_dim(matrix(0.9)), 0.9)
})

test_that("fit intervals and loading plots take a matrix confidence level", {
  skip_on_cran()
  skip_if_not_installed("ggplot2")
  d <- guard_fit_data(40L)
  d <- d[rep(seq_len(nrow(d)), 2L), ]
  d$obs <- factor(paste(d$unit, rep(1:2, each = nrow(d) / 2L)))
  d$y <- d$y + stats::rnorm(nrow(d), sd = 0.3)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(0 + trait | unit, d = 1) +
      latent(0 + trait | obs, d = 1),
    data = d, trait = "trait", unit = "unit", unit_obs = "obs", silent = TRUE
  )))
  for (wrap in list(matrix, array)) {
    expect_no_warning(out <- extract_repeatability(fit, level = wrap(0.9)))
    expect_identical(out, extract_repeatability(fit, level = 0.9))
    expect_identical(
      extract_communality(fit, "unit", ci = TRUE, conf_level = wrap(0.9)),
      extract_communality(fit, "unit", ci = TRUE, conf_level = 0.9)
    )
    expect_identical(
      stats::confint(fit, parm = "proportion", level = wrap(0.9)),
      stats::confint(fit, parm = "proportion", level = 0.9)
    )
  }
  labels <- function(...) {
    plot_rotated_loadings(fit, level = "unit", ...)$data$.label
  }
  expect_identical(labels(digits = 1.5), labels(digits = 1))
  expect_identical(labels(digits = matrix(2)), labels(digits = 2))
  expect_s3_class(
    plot_rotated_loadings(fit, level = "unit", show_values = array(TRUE),
                          limits = matrix(c(-1, 1))),
    "ggplot"
  )
})

test_that("print() of a reportable table takes any digits print() takes", {
  x <- .reportable_table(data.frame(value = c(1.23456, 22.5)))
  plain <- data.frame(value = c(1.23456, 22.5))
  for (digits in list(1.5, "3", c(2, 3), matrix(3))) {
    expect_identical(capture.output(print(x, digits = digits)),
                     capture.output(print(plain, digits = digits)))
  }
})

test_that("the site simulator takes a data.frame Lambda_B and extra coords", {
  L <- matrix(c(1, 0.5, -0.3), 3, 1)
  sim <- function(...) simulate_site_trait(4, 3, 3, seed = 1, ...)
  unit <- function(B) simulate_unit_trait(4, 2, 3, Lambda_B = B, seed = 1)$data
  expect_identical(sim(Lambda_B = as.data.frame(L))$data, sim(Lambda_B = L)$data)
  expect_identical(unit(as.data.frame(L)), unit(L))
  xy <- cbind(lon = c(0.1, 0.5, 0.9, 0.3), lat = c(0.2, 0.8, 0.4, 0.6))
  xyz <- cbind(xy, alt = c(0.1, 0, 0.2, 0.1))
  for (extra in list(xyz, data.frame(xy, name = letters[1:4]))) {
    out <- sim(coords = extra)
    expect_identical(out$data, sim(coords = xy)$data)
    expect_identical(out$coords, extra)
  }
  ## With a spatial range every column enters the distances, as on `main`.
  got <- sim(coords = xyz, spatial_range = 1, sigma2_spa = 0.3)
  two <- sim(coords = xy, spatial_range = 1, sigma2_spa = 0.3)
  expect_false(identical(got$data$value, two$data$value))
  expect_identical(got$data$lon, two$data$lon)
  for (bad in list(data.frame(xy, name = letters[1:4]), cbind(xy, NA_real_))) {
    expect_error(sim(coords = bad, spatial_range = 1, sigma2_spa = 0.3),
                 "coords")
  }
})

test_that("with a spatial range text and logical coords work as on main", {
  sim <- function(xy) {
    simulate_site_trait(4, 3, 3, coords = xy, spatial_range = 1,
                        sigma2_spa = 0.3, seed = 1)
  }
  num <- cbind(lon = c(0.1, 0.5, 0.9, 0.3), lat = c(0.2, 0.8, 0.4, 0.6))
  txt <- num
  storage.mode(txt) <- "character"
  lgl <- cbind(lon = c(TRUE, FALSE, TRUE, FALSE),
               lat = c(TRUE, TRUE, FALSE, FALSE))
  mixed <- data.frame(num, flag = c(TRUE, FALSE, TRUE, TRUE))
  cases <- list(
    list(txt, num), list(as.data.frame(txt), num), list(lgl, lgl + 0),
    list(as.data.frame(lgl), lgl + 0),
    list(mixed, cbind(num, flag = c(1, 0, 1, 1)))
  )
  for (case in cases) {
    xy <- case[[1]]
    out <- sim(xy)
    site <- as.integer(out$data$site)
    expect_identical(out$data$value, sim(case[[2]])$data$value)
    ## lon and lat are copied as they were given.
    expect_identical(out$data$lon, xy[site, 1])
    expect_identical(out$data$lat, xy[site, 2])
    expect_identical(out$coords, xy)
  }
  raw_col <- as.data.frame(num)
  raw_col$z <- as.raw(1:4)
  list_col <- as.data.frame(num)
  list_col$z <- as.list(1:4)
  for (bad in list(
    cbind(num, Inf), cbind(txt, "Inf"), cbind(txt, "a"), cbind(txt, NA),
    data.frame(lon = factor(txt[, 1]), lat = num[, 2]), raw_col, list_col,
    matrix(as.list(num), 4), num + 0i, matrix(as.raw(1:8), 4),
    ## A logical column beside text is read as the text "TRUE".
    data.frame(txt, flag = c(TRUE, FALSE, TRUE, TRUE))
  )) {
    expect_error(sim(bad), "coords")
  }
})

test_that("without a spatial range the site simulator copies coords as on main", {
  sim <- function(...) simulate_site_trait(4, 3, 3, seed = 1, ...)
  ref <- sim()$data
  for (xy in list(
    matrix(c(NA, 2, 3, 4, 5, 6, NA, 8), 4),
    matrix(c(Inf, 2, 3, 4, 5, 6, -Inf, 8), 4),
    matrix(NA_real_, 4, 2),
    matrix(as.character(1:8), 4),
    matrix(rep(c(TRUE, FALSE), 4), 4),
    data.frame(lon = factor(c("a", "b", "a", "b")), lat = c("n", "s", "e", "w")),
    data.frame(lon = c(TRUE, FALSE, NA, TRUE), lat = 1:4)
  )) {
    out <- sim(coords = xy)
    site <- as.integer(out$data$site)
    expect_identical(out$data$lon, xy[site, 1])
    expect_identical(out$data$lat, xy[site, 2])
    expect_identical(out$data$value, ref$value)
    expect_identical(out$coords, xy)
  }
})

test_that("simulate_unit_trait() takes family = NULL as omitted", {
  sim <- function(...) simulate_unit_trait(3, 2, 3, seed = 1, ...)
  expect_identical(sim(family = NULL), sim())
})

test_that("plot_rotated_loadings() takes empty anchor_traits as unset, as on main", {
  skip_if_not_installed("ggplot2")
  df <- simulate_unit_trait(20, 1, 4, Lambda_B = matrix(c(1, 0.8, -0.6, 0.4), 4),
                            seed = 1)$data
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = df, unit = "unit"
  ))
  unset <- plot_rotated_loadings(fit, level = "unit")
  for (anchors in list(character(0), "")) {
    p <- plot_rotated_loadings(fit, level = "unit", anchor_traits = anchors)
    expect_identical(p$data, unset$data)
  }
})

test_that("fixed_effect_priors() keeps the names of its arguments, as on main", {
  p <- fixed_effect_priors("logit", intercepts = c(a = "t1"), slopes = "t2",
                           standardized = TRUE)
  expect_identical(row.names(p), c("a", ""))
  p <- fixed_effect_priors(matrix("logit"), intercepts = array("t1", 1, list("q")),
                           standardized = TRUE, intercept_scale = matrix(2))
  expect_identical(row.names(p), "q")
  expect_identical(attr(p, "calibration")$link, matrix("logit"))
  expect_identical(attr(p, "calibration")$intercept_scale, matrix(2))
})

test_that("a named confidence level keeps its name, as on main", {
  expect_identical(.drop_scalar_dim(c(x = 0.9)), c(x = 0.9))
})

test_that("the simulators take the counts that main read correctly", {
  unit <- function(...) simulate_unit_trait(..., seed = 1)$data
  expect_identical(unit("4", "2", "3"), unit(4, 2, 3))
  expect_identical(unit(matrix(4), matrix("2"), matrix(3)), unit(4, 2, 3))
  expect_identical(simulate_unit_trait(4, 2, 3, seed = matrix(1))$data, unit(4, 2, 3))
  args <- list(n_sites = 5, n_species = 4, n_traits = 3,
               mean_species_per_site = 2, n_predictors = 2, seed = 1)
  plain <- do.call(simulate_site_trait, args)$data
  for (nm in names(args)) {
    one_cell <- args
    one_cell[[nm]] <- matrix(args[[nm]])
    expect_identical(do.call(simulate_site_trait, one_cell)$data, plain)
  }
  for (bad in list("4.5", "0", "four", factor("4"))) {
    expect_error(unit(bad, 2, 3), "n_units")
  }
})

test_that("print() of a reportable table ignores unusable title and max_rows", {
  x <- .reportable_table(data.frame(value = c(1.23456, 22.5)))
  plain <- capture.output(print(x))
  for (title in list("", "  ", NA, NA_character_, 1, c("a", "b"), matrix("a"))) {
    expect_identical(capture.output(print(x, title = title)), plain)
  }
  for (max_rows in list(TRUE, "2", -1, 1.5, NA, c(1, 2), matrix(1), 2^31)) {
    expect_identical(capture.output(print(x, max_rows = max_rows)), plain)
  }
})

# Values from `main` (309322dd8). Each call computes an argument from the random
# stream, which must be read after the seed is set and in the same order.
test_that("random arguments of the simulators are drawn from the seeded stream, as on main", {
  unit <- function(...) simulate_unit_trait(3, 2, 3, seed = 1, ...)
  site <- function(...) simulate_site_trait(4, 3, 3, seed = 1, ...)
  calls <- list(
    unit_alpha = function() unit(alpha = rnorm(3)),
    unit_Lambda_B = function() unit(Lambda_B = matrix(rnorm(3), 3)),
    unit_Lambda_W = function() unit(Lambda_W = matrix(rnorm(3), 3)),
    unit_psi_B = function() unit(psi_B = runif(3)),
    unit_psi_W = function() unit(Lambda_W = matrix(1, 3), psi_W = runif(3)),
    unit_sigma2_eps = function() unit(sigma2_eps = runif(3)),
    unit_n_units = function() simulate_unit_trait(sample(3:6, 1), 2, 3, seed = 1),
    site_alpha = function() site(alpha = rnorm(3)),
    site_beta = function() site(beta = matrix(rnorm(6), 3)),
    site_Lambda_B = function() site(Lambda_B = matrix(rnorm(3), 3)),
    site_Lambda_W = function() site(Lambda_W = matrix(rnorm(3), 3)),
    site_psi_B = function() site(psi_B = runif(3)),
    site_psi_W = function() site(psi_W = runif(3)),
    site_sigma2_eps = function() site(sigma2_eps = runif(3)),
    site_sigma2_sp = function() site(sigma2_sp = runif(3)),
    site_mean_species = function() site(mean_species_per_site = mean(runif(5, 1, 3))),
    site_coords = function() site(coords = cbind(runif(4), runif(4))),
    site_spatial = function() site(spatial_range = runif(1, 0.2, 0.5), sigma2_spa = runif(3),
                                   coords = cbind(runif(4), runif(4))),
    site_phylo = function() site(Cphy = diag(runif(3, 1, 2)), sigma2_phy = runif(3))
  )
  digest <- function(s) {
    c(s$data$value[1:2], sum(s$data$value * seq_len(nrow(s$data))),
      if (is.null(s$data$lon)) NULL else s$data$lon[1])
  }
  main <- list(
    unit_alpha = c(0.5015800623, 0.4166405041, -32.8287065),
    unit_Lambda_B = c(-0.06480980045, 1.413245701, -30.82582336),
    unit_Lambda_W = c(0.6732068047, 0.7513938834, -71.83368606),
    unit_psi_B = c(-2.334776156, -0.1120268803, -96.1079451),
    unit_psi_W = c(1.93266489, 2.245608038, -51.36609076),
    unit_sigma2_eps = c(0.5363010007, 0.70598524, 149.776167),
    unit_n_units = c(-0.03303759064, 0.2408901456, 115.1240416),
    site_alpha = c(-1.898376606, -1.592603334, -325.0083166),
    site_beta = c(-2.681721255, -2.460501078, -305.799664),
    site_Lambda_B = c(-1.001680146, 0.5843196572, -680.0704267),
    site_Lambda_W = c(-1.630816076, -0.6878625936, -36.33331221),
    site_psi_B = c(-2.732991847, 1.216274633, -281.7848941),
    site_psi_W = c(-1.719054625, -0.2990172104, -177.4296019),
    site_sigma2_eps = c(-1.646372726, -0.5731424358, -191.8562048),
    site_sigma2_sp = c(-0.9122293489, -0.3304621951, -181.8601421),
    site_mean_species = c(-2.318147374, -0.6512140266, -98.40842867),
    site_coords = c(-1.898376606, -1.592603334, -325.0083166, 0.4538954892),
    site_spatial = c(-3.861178687, -2.748477275, -724.8663418, 0.723710946),
    site_phylo = c(0.3456764538, -2.593807863, -398.8984398)
  )
  expect_identical(names(calls), names(main))
  for (nm in names(calls)) {
    set.seed(1)
    one <- calls[[nm]]()
    after <- stats::runif(1)
    set.seed(2)
    two <- calls[[nm]]()
    expect_identical(two, one, info = nm)
    expect_equal(digest(one), main[[nm]], tolerance = 1e-7, info = nm)
    ## The caller's stream does not move.
    set.seed(1)
    expect_identical(after, stats::runif(1), info = nm)
  }
})

test_that("a seed drawn from the caller's stream moves it as on main", {
  set.seed(1)
  simulate_unit_trait(3, 2, 3, seed = sample(100, 1))
  after <- stats::runif(1)
  set.seed(1)
  sample(100, 1)
  expect_identical(after, stats::runif(1))
  skip_if_not_installed("fmesher")
  ## k-means reads `seed` after saving the stream, so the stream does not move.
  set.seed(3)
  d <- data.frame(x = stats::runif(40), y = stats::runif(40))
  before <- .Random.seed
  make_mesh(d, c("x", "y"), type = "kmeans", n_knots = 9, seed = sample(9, 1))
  expect_identical(.Random.seed, before)
  ## Other mesh types do not read it.
  expect_no_error(make_mesh(d, c("x", "y"), cutoff = 0.1, seed = stop("not read")))
})

test_that("bootstrap confint() takes any seed and nsim that main took", {
  skip_on_cran()
  d <- simulate_unit_trait(40, 3, 3, Lambda_B = matrix(c(1, 0.8, -0.5), 3),
                           psi_B = c(0.3, 0.2, 0.4), seed = 5)$data
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d, unit = "unit", silent = TRUE
  )))
  boot <- function(parm, nsim = 2, seed = 42) {
    suppressMessages(suppressWarnings(
      stats::confint(fit, parm = parm, method = "bootstrap", nsim = nsim, seed = seed)
    ))
  }
  for (parm in c("communality:unit", "proportion")) {
    ref <- boot(parm)
    expect_true(any(is.finite(ref)))
    expect_identical(boot(parm, seed = "42"), ref)
    expect_identical(boot(parm, nsim = matrix(2), seed = matrix(42.5)), ref)
    expect_identical(boot(parm, seed = TRUE), boot(parm, seed = 1))
    expect_error(boot(parm, seed = c(1, 2)), "seed")
    expect_error(boot(parm, seed = "x"), "seed")
  }
  expect_identical(boot("proportion", nsim = 2.5), boot("proportion"))
})

test_that("the confidence eye draws the loading tables that main drew", {
  skip_if_not_installed("ggplot2")
  rows <- data.frame(
    trait = c("a", "b", "a", "b"), axis = c("LV1", "LV1", "LV2", "LV2"),
    estimate = c(0.4, -0.8, 0, 0.2), se = c(0.1, 0.1, NA, 0.05),
    lower = c(0.2, -1, NA, 0.1), upper = c(0.6, -0.6, NA, 0.3),
    pinned = c(FALSE, FALSE, TRUE, FALSE), loading_scale = "raw"
  )
  eye <- function(z = rows, ...) {
    p <- plot_loadings_confidence_eye(z, ...)
    ggplot2::ggplot_build(p)$data
  }
  ref <- eye()
  expect_equal(eye(ylim = c(NA, 1)), ref)
  expect_equal(eye(conf_level = 95), ref)
  z <- rows
  z$pinned <- as.integer(z$pinned)
  expect_equal(eye(z), ref)
  z <- rows
  z$se[1] <- NaN
  expect_no_error(eye(z))
  ## A bound that is not finite leaves out that eye only.
  no_eye <- rows
  no_eye$upper[1] <- NA
  for (bad in c(Inf, NaN)) {
    z <- rows
    z$upper[1] <- bad
    expect_equal(eye(z), eye(no_eye))
  }
})

test_that("plot_rotated_loadings() draws edited tables, as on main", {
  skip_if_not_installed("ggplot2")
  loading <- c(0.7, -0.1, 0.2, -0.9)
  rows <- data.frame(
    level = "unit", trait = c("a", "b", "a", "b"),
    axis = c("LV1", "LV1", "LV2", "LV2"), loading = loading,
    abs_loading = abs(loading), axis_share = c(0.6, 0.6, 0.4, 0.4),
    rotation = "varimax", order_axes = TRUE, sign_anchor = "auto",
    anchor_trait = "a", loading_scale = "standardized"
  )
  edit <- function(...) plot_rotated_loadings(transform(rows, ...))
  same <- function(p, q = edit()) {
    expect_equal(ggplot2::ggplot_build(p)$data, ggplot2::ggplot_build(q)$data)
  }
  p <- edit(rotation = "oblimin")
  same(p)
  expect_match(p$labels$caption, "oblimin rotation")
  p <- edit(sign_anchor = "user")
  same(p)
  expect_match(p$labels$caption, "not sign-anchored")
  p <- edit(loading_scale = "custom")
  same(p)
  expect_match(p$labels$caption, "loadings are custom")
  p <- edit(order_axes = 1L)
  same(p)
  expect_identical(p$labels$caption, edit()$labels$caption)
  same(edit(abs_loading = loading))
  same(edit(level = NA))
  same(edit(axis_share = NaN), edit(axis_share = NA_real_))
  ## Shares are not shown for several levels, so a percentage does no harm there.
  same(edit(level = c("unit", "unit", "unit_obs", "unit_obs"), axis_share = 60),
       edit(level = c("unit", "unit", "unit_obs", "unit_obs")))
  ## With one level `main` labelled 60 as "6000%".
  expect_error(edit(axis_share = 60), "proportion")
})

test_that("profile_cross_rho() takes the grids, metrics and codes that main took", {
  A <- diag(2)
  profile <- function(rho = c(-0.5, 0, 0.5), convergence = 0L, ...) {
    refit <- function(K, rho) {
      fit <- stats::lm(c(1, 3, 2, 5) ~ c(0, 1, 0, 1))
      fit$opt <- list(convergence = convergence)
      fit
    }
    profile_cross_rho(A, A, A, rho, refit, ...)
  }
  ref <- profile()
  expect_identical(ref$convergence, rep(0L, 3L))
  expect_identical(profile(array(c(-0.5, 0, 0.5))), ref)
  expect_identical(profile(matrix(c(-0.5, 0, 0.5))), ref)
  expect_identical(profile(convergence = "0"), ref)
  expect_warning(out <- profile(convergence = "1"), "No grid point")
  expect_identical(out$convergence, rep(1L, 3L))
  out <- profile(metrics = function(...) list(a = 1, b = data.frame(x = 2, y = 3)))
  expect_identical(unlist(out[1, c("a", "b.x", "b.y")]), c(a = 1, b.x = 2, b.y = 3))
  ## The profile's own `is_best` stays, as on `main`; now with a warning.
  expect_warning(out <- profile(metrics = function(...) list(is_best = 7, z = 1)),
                 "is_best")
  expect_identical(out$is_best, ref$is_best)
  expect_identical(out$z, rep(1, 3L))
})

test_that("prior tables, meshes and printed tables work as on main", {
  prior <- data.frame(coefficient = c("a", "b"), mean = c(0, 1), sd = c(1, 2))
  resolved <- .gllvmTMB_resolve_fixed_priors(prior, c("a", "b"))
  prior$mean <- matrix(prior$mean)
  prior$sd <- matrix(prior$sd)
  out <- .gllvmTMB_resolve_fixed_priors(prior, c("a", "b"))
  expect_equal(as.vector(out$mean), resolved$mean)
  expect_equal(as.vector(out$sd), resolved$sd)
  expect_identical(out$index, resolved$index)

  x <- .reportable_table(data.frame(value = c(1.23456, 22.5)))
  expect_identical(capture.output(print(x, 3)),
                   capture.output(print(data.frame(value = c(1.23456, 22.5)), 3)))

  skip_if_not_installed("fmesher")
  set.seed(5)
  d <- data.frame(x = stats::runif(40), y = stats::runif(40))
  d$east <- d$x > 0.5
  d$east01 <- as.numeric(d$east)
  expect_equal(unname(make_mesh(d, c("east", "y"), cutoff = 0.1)$loc_xy),
               unname(make_mesh(d, c("east01", "y"), cutoff = 0.1)$loc_xy))
})
