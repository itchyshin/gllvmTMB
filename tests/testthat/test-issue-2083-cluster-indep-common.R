## #2083: `indep(..., common = TRUE)` and `scalar()` on the cluster slot
## were accepted and then ignored, so the fit matched default `indep()`
## (one free variance per trait). The unit and unit_obs slots already
## pool that request with a TMB map. These fits check the same pooling
## on cluster and cluster2, that the unit slot and default `indep()` are
## unchanged, and that multinomial still refuses the request.

issue_2083_long <- function() {
  set.seed(1206)
  n_unit <- 6L
  n_rep <- 3L
  p <- 3L
  unit_levels <- paste0("u", seq_len(n_unit))
  K <- 0.55 ^ abs(outer(seq_len(n_unit), seq_len(n_unit), "-"))
  groups <- rep(seq_len(n_unit), each = n_rep)
  n <- length(groups)
  LK <- t(chol(K))
  B <- LK %*% matrix(stats::rnorm(n_unit * p), n_unit, p)
  Y <- matrix(NA_real_, p, n)
  for (j in seq_len(n)) Y[, j] <- B[groups[j], ] + stats::rnorm(p, sd = 0.35)
  data.frame(
    unit = factor(unit_levels[rep(groups, each = p)], levels = unit_levels),
    obs = factor(
      rep(paste0("o", seq_len(n)), each = p),
      levels = paste0("o", seq_len(n))
    ),
    trait = factor(
      rep(paste0("t", seq_len(p)), times = n),
      levels = paste0("t", seq_len(p))
    ),
    value = as.vector(Y)
  )
}

issue_2083_fit <- function(formula, data, ...) {
  withr::local_envvar(c(OPENBLAS_NUM_THREADS = "1", OMP_NUM_THREADS = "1"))
  ## Name the DLL: an earlier file may have loaded another TMB package.
  TMB::openmp(1, DLL = "gllvmTMB")
  gllvmTMB(
    formula,
    data = data,
    family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE),
    ...
  )
}

issue_2083_diag <- function(fit, level) {
  S <- extract_Sigma(fit, level = level, part = "total")$Sigma
  expect_equal(unname(S[upper.tri(S)]), rep(0, 3), tolerance = 1e-8)
  unname(diag(S))
}

issue_2083_n_free <- function(fit, name) {
  sum(names(fit$opt$par) == name)
}

test_that("cluster indep(common = TRUE) and scalar() pool one shared variance", {
  long <- issue_2083_long()
  f_common <- issue_2083_fit(
    value ~ 0 + trait + indep(0 + trait | unit, common = TRUE),
    data = long, trait = "trait", unit = "obs", cluster = "unit"
  )
  f_default <- issue_2083_fit(
    value ~ 0 + trait + indep(0 + trait | unit),
    data = long, trait = "trait", unit = "obs", cluster = "unit"
  )
  f_scalar <- suppressWarnings(issue_2083_fit(
    value ~ 0 + trait + scalar(0 + trait | unit),
    data = long, trait = "trait", unit = "obs", cluster = "unit"
  ))
  f_unit <- issue_2083_fit(
    value ~ 0 + trait + indep(0 + trait | unit, common = TRUE),
    data = long, trait = "trait", unit = "unit"
  )

  expect_equal(f_common$opt$convergence, 0L)
  expect_equal(f_default$opt$convergence, 0L)
  expect_equal(f_scalar$opt$convergence, 0L)
  expect_equal(f_unit$opt$convergence, 0L)

  d_common <- issue_2083_diag(f_common, "cluster")
  d_default <- issue_2083_diag(f_default, "cluster")
  d_scalar <- issue_2083_diag(f_scalar, "cluster")
  d_unit <- issue_2083_diag(f_unit, "unit")

  expect_equal(d_common, rep(d_common[[1L]], 3L), tolerance = 1e-8)
  expect_equal(d_scalar, d_common, tolerance = 1e-8)
  expect_gt(max(d_default) - min(d_default), 0.05)
  expect_equal(d_unit, rep(d_unit[[1L]], 3L), tolerance = 1e-8)

  expect_identical(
    as.integer(f_common$tmb_map$theta_diag_species),
    rep(1L, 3L)
  )
  expect_identical(
    as.integer(f_scalar$tmb_map$theta_diag_species),
    rep(1L, 3L)
  )
  expect_null(f_default$tmb_map$theta_diag_species)
  expect_identical(as.integer(f_unit$tmb_map$theta_diag_B), rep(1L, 3L))

  expect_equal(issue_2083_n_free(f_common, "theta_diag_species"), 1L)
  expect_equal(issue_2083_n_free(f_scalar, "theta_diag_species"), 1L)
  expect_equal(issue_2083_n_free(f_default, "theta_diag_species"), 3L)
  expect_equal(issue_2083_n_free(f_unit, "theta_diag_B"), 1L)

  ll_common <- as.numeric(stats::logLik(f_common))
  ll_default <- as.numeric(stats::logLik(f_default))
  ll_scalar <- as.numeric(stats::logLik(f_scalar))
  expect_equal(ll_scalar, ll_common, tolerance = 1e-8)
  expect_lt(ll_common, ll_default - 1e-3)
  expect_equal(
    attr(stats::logLik(f_common), "df"),
    attr(stats::logLik(f_default), "df") - 2L
  )

  ## The unpooled cluster fit and the pooled unit fit are the issue's
  ## reference numbers (seed 1206). They must not move when the cluster
  ## map is added.
  expect_equal(ll_default, -36.21202847614317, tolerance = 1e-5)
  expect_equal(
    d_default,
    c(0.3716042953340953, 0.1974442810994334, 0.3274941668691572),
    tolerance = 1e-5
  )
  expect_equal(as.numeric(stats::logLik(f_unit)), -36.45852872467388, tolerance = 1e-5)
  expect_equal(d_unit, rep(0.298847606946693, 3L), tolerance = 1e-5)

  rp <- tidy(f_common, effects = "ran_pars")
  sd_rows <- rp[grepl("^sd_diag_unit\\[", rp$term), , drop = FALSE]
  expect_equal(nrow(sd_rows), 3L)
  expect_equal(sd_rows$estimate, rep(sd_rows$estimate[[1L]], 3L), tolerance = 1e-8)
  expect_equal(sd_rows$estimate^2, d_common, tolerance = 1e-8)
})

test_that("cluster2 indep(common = TRUE) pools one shared variance", {
  long <- issue_2083_long()
  f_common <- issue_2083_fit(
    value ~ 0 + trait + indep(0 + trait | unit, common = TRUE),
    data = long, trait = "trait", unit = "obs", cluster2 = "unit"
  )
  f_default <- issue_2083_fit(
    value ~ 0 + trait + indep(0 + trait | unit),
    data = long, trait = "trait", unit = "obs", cluster2 = "unit"
  )

  expect_equal(f_common$opt$convergence, 0L)
  expect_equal(f_default$opt$convergence, 0L)
  expect_identical(
    as.integer(f_common$tmb_map$theta_diag_cluster2),
    rep(1L, 3L)
  )
  expect_null(f_default$tmb_map$theta_diag_cluster2)
  expect_equal(issue_2083_n_free(f_common, "theta_diag_cluster2"), 1L)
  expect_equal(issue_2083_n_free(f_default, "theta_diag_cluster2"), 3L)

  d_common <- issue_2083_diag(f_common, "cluster2")
  d_default <- issue_2083_diag(f_default, "cluster2")
  expect_equal(d_common, rep(d_common[[1L]], 3L), tolerance = 1e-8)
  expect_gt(max(d_default) - min(d_default), 0.05)
  expect_lt(
    as.numeric(stats::logLik(f_common)),
    as.numeric(stats::logLik(f_default)) - 1e-3
  )
  expect_equal(
    attr(stats::logLik(f_common), "df"),
    attr(stats::logLik(f_default), "df") - 2L
  )
})

test_that("multinomial still refuses common = TRUE at cluster and cluster2", {
  set.seed(8L)
  n <- 40L
  df_cluster <- data.frame(
    unit = factor(seq_len(n)),
    species = factor(rep(seq_len(10L), length.out = n)),
    trait = factor("morph"),
    value = factor(sample.int(3L, n, replace = TRUE))
  )
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + indep(0 + trait | species, common = TRUE),
      data = df_cluster, family = multinomial(), trait = "trait",
      unit = "unit", cluster = "species"
    ),
    class = "gllvmTMB_multinomial_structured_not_admitted"
  )

  df_cluster2 <- data.frame(
    unit = factor(seq_len(n)),
    year = factor(rep(seq_len(5L), length.out = n)),
    trait = factor("morph"),
    value = factor(sample.int(3L, n, replace = TRUE))
  )
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + indep(0 + trait | year, common = TRUE),
      data = df_cluster2, family = multinomial(), trait = "trait",
      unit = "unit", cluster2 = "year"
    ),
    class = "gllvmTMB_multinomial_structured_not_admitted"
  )
})
