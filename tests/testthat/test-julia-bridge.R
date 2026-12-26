# Tests for the engine = "julia" bridge (R/julia-bridge.R).
#
# The capability guards in .gllvmTMB_julia_dispatch() fire BEFORE any Julia call
# (gllvm_julia_fit -> gllvm_julia_setup -> JuliaCall happens only at the very end),
# so the guard + family-mapping tests are pure-R and run in CI without JuliaCall.
# The numerical round-trip is gated behind a live JuliaCall + GLLVModels.jl.

# --- helpers ----------------------------------------------------------------

make_long <- function(n_unit = 10L, traits = c("t1", "t2", "t3"), seed = 1L) {
  set.seed(seed)
  df <- expand.grid(
    unit = factor(seq_len(n_unit)),
    trait = traits,
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  df$trait <- factor(df$trait)
  df$value <- stats::rnorm(nrow(df))
  df
}

skip_if_no_julia <- function() {
  testthat::skip_if_not_installed("JuliaCall")
  jl <- .gllvm_julia_project_path()
  if (!nzchar(jl)) {
    testthat::skip(
      "GLLVModels.jl path not configured (set GLLVMODELS_JL_PATH / options(gllvmTMB.GLLVModels.jl.path=); legacy aliases also work)."
    )
  }
  ## The live grouped-dispersion / mask / CI cases exercise the bridge's
  ## shared-shape multi-trait Gamma payload on purpose. Since #1334 that model
  ## is refused unless the caller opts in, so opt in for the calling test only.
  withr::local_options(
    gllvmTMB.julia_gamma_shared_shape = TRUE,
    .local_envir = parent.frame()
  )
}

test_that("Julia bridge path resolution prefers GLLVModels names and retains legacy aliases", {
  old_modern_option <- getOption("gllvmTMB.GLLVModels.jl.path")
  old_legacy_option <- getOption("gllvmTMB.GLLVM.jl.path")
  old_env <- Sys.getenv(c("GLLVMODELS_JL_PATH", "GLLVM_JL_PATH"), unset = NA_character_)
  on.exit({
    options(
      gllvmTMB.GLLVModels.jl.path = old_modern_option,
      gllvmTMB.GLLVM.jl.path = old_legacy_option
    )
    for (name in names(old_env)) {
      if (is.na(old_env[[name]])) Sys.unsetenv(name) else do.call(Sys.setenv, stats::setNames(list(old_env[[name]]), name))
    }
  }, add = TRUE)
  Sys.unsetenv(c("GLLVMODELS_JL_PATH", "GLLVM_JL_PATH"))
  expect_identical(.gllvm_julia_project_path(), "")
  Sys.setenv(GLLVM_JL_PATH = "/legacy/env/GLLVM.jl")
  expect_identical(.gllvm_julia_project_path(), "/legacy/env/GLLVM.jl")
  options(gllvmTMB.GLLVM.jl.path = "/legacy/option/GLLVM.jl")
  expect_identical(.gllvm_julia_project_path(), "/legacy/option/GLLVM.jl")
  Sys.setenv(GLLVMODELS_JL_PATH = "/current/env/GLLVModels.jl")
  expect_identical(.gllvm_julia_project_path(), "/current/env/GLLVModels.jl")
  options(gllvmTMB.GLLVModels.jl.path = "/current/option/GLLVModels.jl")
  expect_identical(.gllvm_julia_project_path(), "/current/option/GLLVModels.jl")
})

fake_grouped_dispersion_julia_fit <- function(
  family = "negbinomial",
  values = c(4, 9),
  parameter = "r"
) {
  structure(
    list(
      family = family,
      model = paste0(family, "_rr"),
      d = 1L,
      n_traits = 2L,
      n_units = 4L,
      trait_names = c("sp1", "sp2"),
      unit_names = paste0("site", 1:4),
      alpha = c(1.2, 1.8),
      loadings = matrix(
        c(0.6, 0.2),
        nrow = 2L,
        dimnames = list(c("sp1", "sp2"), "LV1")
      ),
      Sigma = matrix(c(0.36, 0.12, 0.12, 0.04), nrow = 2L),
      correlation = matrix(c(1, 1, 1, 1), nrow = 2L),
      communality = c(1, 1),
      dispersion_group = values,
      dispersion_group_id = c(1L, 2L),
      dispersion = values,
      dispersion_parameter = parameter,
      dispersion_engine_scale = "synthetic engine scale",
      dispersion_public_scale = "synthetic public scale",
      loglik = -12,
      aic = 36,
      bic = 38,
      df = 6L,
      nobs = 8L,
      converged = TRUE,
      message = "converged"
    ),
    class = c("gllvmTMB_julia", "list")
  )
}

fake_ordinal_julia_fit <- function(family = "ordinal_probit") {
  structure(
    list(
      family = family,
      model = paste0(family, "_rr"),
      d = 1L,
      n_traits = 2L,
      n_units = 8L,
      trait_names = c("sp1", "sp2"),
      unit_names = paste0("site", 1:8),
      alpha = c(NaN, NaN),
      loadings = matrix(c(0.5, -0.3), nrow = 2L),
      Sigma = matrix(c(0.25, -0.15, -0.15, 0.09), nrow = 2L),
      correlation = matrix(c(1, -1, -1, 1), nrow = 2L),
      communality = c(1, 1),
      cutpoints = matrix(
        c(-0.8, 0.4, NaN, -1.1, -0.1, 1.2),
        nrow = 2L,
        byrow = TRUE
      ),
      n_categories = c(3L, 4L),
      cutpoint_mode = "per_trait",
      cutpoint_link = "ProbitLink",
      dispersion = c(NaN, NaN),
      loglik = -18,
      aic = 50,
      bic = 55,
      df = 7L,
      nobs = 16L,
      converged = TRUE,
      message = "converged"
    ),
    class = c("gllvmTMB_julia", "list")
  )
}

fake_ci_julia_fit <- function() {
  structure(
    list(
      family = "poisson",
      model = "poisson_rr",
      d = 1L,
      n_traits = 2L,
      n_units = 8L,
      trait_names = c("sp1", "sp2"),
      unit_names = paste0("site", 1:8),
      alpha = c(0.2, 0.4),
      loadings = matrix(c(0.5, -0.3), nrow = 2L),
      Sigma = matrix(c(0.25, -0.15, -0.15, 0.09), nrow = 2L),
      correlation = matrix(c(1, -1, -1, 1), nrow = 2L),
      communality = c(1, 1),
      loglik = -18,
      aic = 50,
      bic = 55,
      df = 6L,
      nobs = 16L,
      converged = TRUE,
      message = "converged",
      ci_method = "wald",
      ci_level = 0.95,
      ci_param_names = c("theta[1]", "theta[2]"),
      ci_estimate = c(0.2, -0.3),
      ci_lower = c(0.1, -0.5),
      ci_upper = c(0.3, -0.1),
      ci_note = ""
    ),
    class = c("gllvmTMB_julia", "list")
  )
}

fake_raw_extractor_julia_fit <- function(
  family = "poisson",
  include_sigma = FALSE,
  include_correlation = FALSE,
  transpose_scores = TRUE,
  sigma_diag = 0
) {
  traits <- c("oak", "maple", "pine")
  units <- paste0("plot", 1:4)
  loadings <- matrix(
    c(
      0.70,
      -0.20,
      0.10,
      0.50,
      -0.40,
      0.30
    ),
    nrow = length(traits),
    byrow = TRUE
  )
  scores <- matrix(
    seq(-0.45, 0.50, length.out = length(units) * ncol(loadings)),
    nrow = length(units),
    ncol = ncol(loadings),
    dimnames = list(units, paste0("LV", seq_len(ncol(loadings))))
  )
  sigma <- loadings %*% t(loadings)

  out <- list(
    family = family,
    families = if (length(family) > 1L) family else NULL,
    model = if (length(family) > 1L) "mixed_rr" else paste0(family, "_rr"),
    d = ncol(loadings),
    n_traits = length(traits),
    n_units = length(units),
    trait_names = traits,
    unit_names = units,
    alpha = seq(0.1, 0.3, length.out = length(traits)),
    loadings = loadings,
    scores = if (transpose_scores) t(scores) else scores,
    loglik = -22,
    aic = 60,
    bic = 66,
    df = 9L,
    nobs = length(traits) * length(units),
    converged = TRUE,
    message = "converged"
  )
  if (include_sigma) {
    sigma <- sigma + diag(rep_len(sigma_diag, length(traits)), length(traits))
    out$Sigma <- sigma
  }
  if (include_correlation) {
    out$correlation <- stats::cov2cor(sigma)
  }

  structure(out, class = c("gllvmTMB_julia", "list"))
}

fake_lv_predictor_julia_fit <- function(with_ci = FALSE) {
  traits <- c("sp1", "sp2")
  units <- paste0("site", 1:4)
  loadings <- matrix(
    c(0.8, -0.2, 0.3, 0.6),
    nrow = length(traits),
    dimnames = list(traits, c("LV1", "LV2"))
  )
  scores_mean <- matrix(
    c(-0.20, 0.05, -0.10, 0.02, 0.10, -0.02, 0.20, -0.05),
    nrow = length(units),
    byrow = TRUE,
    dimnames = list(units, c("LV1", "LV2"))
  )
  scores_innovation <- matrix(
    c(0.01, -0.02, 0.03, 0.04, -0.05, 0.06, 0.07, -0.08),
    nrow = length(units),
    byrow = TRUE,
    dimnames = list(units, c("LV1", "LV2"))
  )
  X_lv <- matrix(
    c(-1, 1, -0.3, 0.5, 0.3, -0.5, 1, -1),
    nrow = length(units),
    byrow = TRUE,
    dimnames = list(units, c("temp", "forest"))
  )
  lv_effects <- matrix(
    c(0.5, -0.2, 0.15, 0.3),
    nrow = length(traits),
    dimnames = list(traits, colnames(X_lv))
  )
  payload <- list(
    family = "gaussian",
    model = "gaussian_xlv_rr",
    d = 2L,
    n_traits = length(traits),
    n_units = length(units),
    trait_names = traits,
    unit_names = units,
    alpha = c(0.1, -0.2),
    loadings = loadings,
    Sigma = loadings %*% t(loadings),
    correlation = stats::cov2cor(loadings %*% t(loadings)),
    communality = c(1, 1),
    scores = scores_mean + scores_innovation,
    scores_mean = scores_mean,
    scores_innovation = scores_innovation,
    lv_effects = lv_effects,
    alpha_lv = matrix(
      c(0.4, -0.1, 0.05, 0.6),
      nrow = ncol(X_lv),
      dimnames = list(colnames(X_lv), c("LV1", "LV2"))
    ),
    loglik = -18,
    aic = 48,
    bic = 50,
    df = 8L,
    nobs = length(traits) * length(units),
    converged = TRUE,
    message = "converged",
    bridge_input = list(
      y = matrix(0, nrow = length(traits), ncol = length(units)),
      family = "gaussian",
      num.lv = 2L,
      X_lv = X_lv
    )
  )
  if (isTRUE(with_ci)) {
    se_mat <- matrix(
      0.05,
      nrow = length(traits),
      ncol = ncol(X_lv),
      dimnames = list(traits, colnames(X_lv))
    )
    payload$lv_effects_se <- se_mat
    payload$lv_effects_lower <- lv_effects - 0.1
    payload$lv_effects_upper <- lv_effects + 0.1
    payload$lv_effects_ci_level <- 0.95
    payload$lv_effects_ci_method <- "wald"
    payload$lv_effects_ci_pd <- TRUE
    payload$alpha_lv_se <- matrix(
      0.04,
      nrow = ncol(X_lv),
      ncol = 2L,
      dimnames = list(colnames(X_lv), c("LV1", "LV2"))
    )
    payload$alpha_lv_lower <- payload$alpha_lv - 0.08
    payload$alpha_lv_upper <- payload$alpha_lv + 0.08
    payload$alpha_lv_ci_level <- 0.95
    payload$alpha_lv_ci_method <- "wald"
    payload$alpha_lv_ci_pd <- TRUE
  }
  structure(payload, class = c("gllvmTMB_julia", "list"))
}

julia_bridge_matrix_to_long <- function(Y) {
  df <- as.data.frame(as.table(Y), stringsAsFactors = FALSE)
  names(df) <- c("trait", "unit", "value")
  df$trait <- factor(df$trait, levels = rownames(Y))
  df$unit <- factor(df$unit, levels = colnames(Y))
  df
}

julia_grouped_dispersion_cases <- function() {
  y_count <- matrix(
    c(1, 3, 2, 4, 5, 2, 3, 6, 4, 7, 5, 8, 2, 1, 4, 3, 5, 6, 7, 4, 8, 6, 9, 7),
    nrow = 2L,
    dimnames = list(c("sp1", "sp2"), paste0("site", 1:12))
  )
  y_beta <- matrix(
    seq(0.12, 0.88, length.out = 24L),
    nrow = 2L,
    dimnames = dimnames(y_count)
  )
  y_gamma <- matrix(
    seq(0.5, 3.0, length.out = 24L),
    nrow = 2L,
    dimnames = dimnames(y_count)
  )
  list(
    nb2 = list(
      Y = y_count,
      family = nbinom2(),
      engine_family = "negbinomial",
      parameter = "r",
      public = function(x) 1 / sqrt(x),
      phi = function(x) 1 / x,
      native_report = "phi_nbinom2",
      native_loglik_tolerance = 1e-3
    ),
    nb1 = list(
      Y = y_count,
      family = nbinom1(),
      engine_family = "nb1",
      parameter = "phi",
      public = identity,
      phi = NULL,
      native_report = "phi_nbinom1",
      native_loglik_tolerance = 1e-3
    ),
    beta = list(
      Y = y_beta,
      family = Beta(),
      engine_family = "beta",
      parameter = "phi",
      public = function(x) 1 / sqrt(x),
      phi = NULL,
      native_report = "phi_beta",
      native_loglik_tolerance = 5e-3
    ),
    gamma = list(
      Y = y_gamma,
      family = Gamma(link = "log"),
      engine_family = "gamma",
      parameter = "alpha",
      public = function(x) 1 / sqrt(x),
      phi = NULL,
      native_report = "sigma_eps",
      native_loglik_tolerance = 1e-3,
      native_report_length = 1L,
      expected_group_id = c(1L, 1L)
    )
  )
}

julia_response_mask_cases <- function() {
  y_count <- matrix(
    c(1, 3, 2, 4, 5, 2, 3, 6, 4, 7, 5, 8, 2, 1, 4, 3, 5, 6, 7, 4, 8, 6, 9, 7),
    nrow = 2L,
    dimnames = list(c("sp1", "sp2"), paste0("site", 1:12))
  )
  y_binary <- matrix(
    c(0, 1, 1, 0, 1, 0, 1, 1, 0, 1, 0, 1, 1, 0, 1, 1, 0, 1, 0, 0, 1, 0, 1, 0),
    nrow = 2L,
    dimnames = dimnames(y_count)
  )
  y_beta <- matrix(
    seq(0.12, 0.88, length.out = 24L),
    nrow = 2L,
    dimnames = dimnames(y_count)
  )
  y_gamma <- matrix(
    seq(0.5, 3.0, length.out = 24L),
    nrow = 2L,
    dimnames = dimnames(y_count)
  )
  y_ordinal <- matrix(
    c(1, 2, 3, 1, 2, 3, 1, 2, 3, 1, 2, 3, 1, 2, 3, 4, 1, 2, 3, 4, 1, 2, 3, 4),
    nrow = 2L,
    byrow = TRUE,
    dimnames = dimnames(y_count)
  )
  list(
    poisson = list(
      Y = y_count,
      family = poisson(),
      engine_family = "poisson",
      placeholder = 0
    ),
    binomial = list(
      Y = y_binary,
      family = binomial(),
      engine_family = "binomial",
      placeholder = 0
    ),
    negbinomial = list(
      Y = y_count,
      family = nbinom2(),
      engine_family = "negbinomial",
      placeholder = 0
    ),
    nb1 = list(
      Y = y_count,
      family = nbinom1(),
      engine_family = "nb1",
      placeholder = 0
    ),
    beta = list(
      Y = y_beta,
      family = Beta(),
      engine_family = "beta",
      placeholder = 0.5
    ),
    gamma = list(
      Y = y_gamma,
      family = Gamma(link = "log"),
      engine_family = "gamma",
      placeholder = 1
    ),
    ordinal = list(
      Y = y_ordinal,
      family = "ordinal",
      engine_family = "ordinal",
      placeholder = 1
    ),
    ordinal_probit = list(
      Y = y_ordinal,
      family = ordinal_probit(),
      engine_family = "ordinal_probit",
      placeholder = 1
    )
  )
}

julia_fixed_x_cases <- function() {
  cases <- julia_response_mask_cases()[c(
    "poisson",
    "binomial",
    "negbinomial",
    "beta",
    "gamma"
  )]
  cases$negbinomial$family <- nbinom2()
  cases$negbinomial$engine_family <- "negbinomial"
  cases
}

julia_bridge_x_array <- function(Y, x) {
  out <- array(
    rep(as.numeric(x), each = nrow(Y)),
    dim = c(nrow(Y), ncol(Y), 1L),
    dimnames = list(rownames(Y), colnames(Y), "x")
  )
  out
}

# --- family mapping ---------------------------------------------------------

# --- engine = "julia" refuses arguments the bridge would silently drop (#1347) ---
# The refusal sits in gllvmTMB() before .gllvmTMB_julia_dispatch(), so none of
# these tests needs Julia: a missing refusal would reach the bridge and fail on
# JuliaCall/GLLVModels.jl instead of on the expected message.

test_that("engine = 'julia' refuses weights for non-binomial families (#1347)", {
  df <- make_long()
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      weights = rep(2, nrow(df)),
      engine = "julia"
    ),
    "does not support.*weights"
  )
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      weights = rep(2, nrow(df)),
      engine = "julia"
    ),
    "engine = \"tmb\""
  )
})

test_that("engine = 'julia' does not accept wrong-length weights (#1347)", {
  df <- make_long()
  df$value <- as.integer(df$value > 0)
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = binomial(),
      weights = rep(5, nrow(df) - 1L),
      engine = "julia"
    ),
    "weights"
  )
})

test_that("engine = 'julia' refuses non-default gllvmTMBcontrol() fields (#1347)", {
  df <- make_long()
  for (ctl in list(
    gllvmTMBcontrol(optimizer = "optim"),
    gllvmTMBcontrol(optArgs = list(iter.max = 10)),
    gllvmTMBcontrol(init_jitter = 0.5),
    gllvmTMBcontrol(start_from = list()),
    gllvmTMBcontrol(se = FALSE)
  )) {
    expect_error(
      gllvmTMB(
        value ~ 0 + trait + latent(0 + trait | unit, d = 1),
        data = df,
        trait = "trait",
        unit = "unit",
        family = gaussian(),
        control = ctl,
        engine = "julia"
      ),
      "does not support.*gllvmTMBcontrol",
      class = "gllvmTMB_julia_unsupported_control"
    )
  }
})

test_that("family mapping covers every bridged family", {
  expect_equal(.gllvm_julia_family("gaussian"), "gaussian")
  expect_equal(.gllvm_julia_family("normal"), "gaussian")
  expect_equal(.gllvm_julia_family(gaussian()), "gaussian")
  expect_equal(.gllvm_julia_family(poisson()), "poisson")
  expect_equal(.gllvm_julia_family(binomial()), "binomial")
  expect_equal(.gllvm_julia_family(binomial(link = "logit")), "binomial")
  expect_equal(
    .gllvm_julia_family(binomial(link = "probit")),
    "binomial_probit"
  )
  expect_equal(
    .gllvm_julia_family(binomial(link = "cloglog")),
    "binomial_cloglog"
  )
  expect_equal(.gllvm_julia_family("bernoulli"), "binomial")
  expect_equal(.gllvm_julia_family("binomial_logit"), "binomial")
  expect_equal(.gllvm_julia_family("binomial_probit"), "binomial_probit")
  expect_equal(.gllvm_julia_family("binomial_cloglog"), "binomial_cloglog")
  expect_equal(.gllvm_julia_family("negbinomial"), "negbinomial")
  expect_equal(.gllvm_julia_family("nbinom2"), "negbinomial")
  expect_equal(.gllvm_julia_family("nb2"), "negbinomial")
  expect_equal(.gllvm_julia_family("nbinom1"), "nb1")
  expect_equal(.gllvm_julia_family(nbinom1()), "nb1")
  expect_equal(.gllvm_julia_family("beta"), "beta")
  expect_equal(.gllvm_julia_family("gamma"), "gamma")
  expect_equal(.gllvm_julia_family("ordinal"), "ordinal")
  expect_equal(.gllvm_julia_family(ordinal_probit()), "ordinal_probit")
})

test_that("family mapping is element-wise over a mixed list", {
  expect_equal(
    .gllvm_julia_family(list("gaussian", "poisson", "binomial")),
    c("gaussian", "poisson", "binomial")
  )
  expect_error(
    .gllvm_julia_family(list("gaussian", nbinom1())),
    "mixed-family vectors currently support"
  )
  expect_error(
    .gllvm_julia_family(list("gaussian", binomial(link = "probit"))),
    "mixed-family vectors currently support"
  )
})

test_that("family mapping rejects unsupported families loudly", {
  expect_error(.gllvm_julia_family("lognormal"), "GJL-GATE-FAMILY")
  expect_error(.gllvm_julia_family("tweedie"), "GJL-GATE-FAMILY")
  expect_error(.gllvm_julia_family("nonsense"), "GJL-GATE-FAMILY")
  expect_error(
    .gllvm_julia_family(binomial(link = "cauchit")),
    "unsupported binomial link"
  )
})

test_that("Julia bridge gate registry names every primary R admission stop", {
  gates <- gllvm_julia_gate_registry()
  expect_equal(gates, .gllvm_julia_gate_registry())
  expect_named(
    gates,
    c(
      "gate_id",
      "status",
      "source",
      "reason",
      "representative_test",
      "issue",
      "validation_row"
    )
  )
  expect_true(all(grepl("^GJL-GATE-[A-Z0-9-]+$", gates$gate_id)))
  expect_equal(anyDuplicated(gates$gate_id), 0L)
  expect_true(all(gates$status == "gated"))
  expect_true(all(gates$issue == "gllvmTMB#488"))
  expect_true(all(gates$validation_row %in% c("Julia-bridge point-estimate route (partial evidence)", "Julia-bridge covariance/ordination extractor (partial)")))
  expect_equal(
    gates$validation_row[gates$gate_id == "GJL-GATE-CORRELATION-INTERVALS"],
    "Julia-bridge covariance/ordination extractor (partial)"
  )
  expect_equal(
    gates$validation_row[gates$gate_id == "GJL-GATE-MASK-X-CI"],
    "Julia-bridge point-estimate route (partial evidence)"
  )
  expect_true(all(
    gates$representative_test == "tests/testthat/test-julia-bridge.R"
  ))
  expect_setequal(
    gates$gate_id,
    c(
      "GJL-GATE-FAMILY",
      "GJL-GATE-MIXED-CI",
      "GJL-GATE-ORDINAL-CI",
      "GJL-GATE-MASK-X-CI",
      "GJL-GATE-X-CI",
      "GJL-GATE-NEWDATA-PREDICT",
      "GJL-GATE-PROB-CLASS-NONORDINAL",
      "GJL-GATE-ORDINAL-RESIDUAL",
      "GJL-GATE-NEWDATA-SIMULATE",
      "GJL-GATE-UNCONDITIONAL-SIMULATE",
      "GJL-GATE-ORDINAL-SIMULATE",
      "GJL-GATE-NO-CI-PAYLOAD",
      "GJL-GATE-CORRELATION-INTERVALS",
      "GJL-GATE-STRUCTURED-TERMS",
      "GJL-GATE-MULTI-RR",
      "GJL-GATE-MASK-X",
      "GJL-GATE-X-FAMILY",
      "GJL-GATE-X-DESIGN",
      "GJL-GATE-XLV-FAMILY",
      "GJL-GATE-XLV-CI",
      "GJL-GATE-MASK-XLV",
      "GJL-GATE-X-XLV"
    )
  )
})

test_that("Julia bridge capability ledger marks admitted CI rows explicitly", {
  caps <- gllvm_julia_capabilities()
  expect_named(
    caps,
    c(
      "family",
      .GLLVM_JULIA_CAPABILITY_LOGICAL_COLUMNS,
      "status",
      "notes"
    )
  )
  expect_equal(
    caps$family,
    c(.GLLVM_JULIA_BRIDGE_FAMILIES, .GLLVM_JULIA_MIXED_FAMILY)
  )
  expect_false("lognormal" %in% caps$family)
  expect_equal(caps$family[caps$fit_no_x], caps$family)
  expect_equal(caps$family[caps$fixed_effect_X], .gllvm_julia_x_families_admitted(FALSE))
  caps_optin <- gllvm_julia_capabilities(julia_bridge = TRUE)
  expect_equal(
    caps_optin$family[caps_optin$fixed_effect_X],
    .GLLVM_JULIA_X_FAMILIES
  )
  expect_equal(
    caps$family[caps$predictor_informed_lv],
    .GLLVM_JULIA_XLV_FAMILIES
  )
  expect_equal(caps$family[caps$ci_no_x_wald], .GLLVM_JULIA_CI_NO_X_FAMILIES)
  expect_equal(caps$family[caps$ci_no_x_profile], .GLLVM_JULIA_CI_NO_X_FAMILIES)
  expect_equal(
    caps$family[caps$ci_no_x_bootstrap],
    .GLLVM_JULIA_CI_NO_X_FAMILIES
  )
  expect_equal(caps$family[caps$ci_mask_wald], .GLLVM_JULIA_MASK_CI_FAMILIES)
  expect_equal(
    caps$family[caps$ci_mask_profile],
    .GLLVM_JULIA_MASK_CI_FAMILIES
  )
  expect_equal(
    caps$family[caps$ci_mask_bootstrap],
    .GLLVM_JULIA_MASK_CI_FAMILIES
  )
  expect_equal(caps$family[caps$ci_x_wald], .GLLVM_JULIA_X_CI_FAMILIES)
  expect_equal(caps$family[caps$ci_x_profile], .GLLVM_JULIA_X_CI_FAMILIES)
  expect_equal(caps$family[caps$ci_x_bootstrap], .GLLVM_JULIA_X_CI_FAMILIES)
  expect_true(all(caps$ci_no_x_wald[
    caps$family %in% .GLLVM_JULIA_GROUPED_DISPERSION_FAMILIES
  ]))
  expect_false(any(caps$ci_no_x_wald[
    caps$family %in% .GLLVM_JULIA_PERTRAIT_ORDINAL_FAMILIES
  ]))
  expect_true(any(grepl("shared Gamma grouped dispersion", caps$notes)))
  expect_true(any(grepl("per-trait ordinal cutpoints", caps$notes)))
  expect_true(all(caps$status == "partial"))
  expect_equal(caps$family[caps$missing_response], .GLLVM_JULIA_MASK_FAMILIES)
  expect_true(any(grepl(
    "response masks and masked no-X Wald/profile/bootstrap CI payloads",
    caps$notes
  )))
  expect_true(any(grepl("fixed-effect X point fits are routed", caps$notes)))
  expect_true(any(grepl(
    "predictor-informed latent-score X_lv point fits",
    caps$notes
  )))
  expect_true(any(grepl(
    "complete-response fixed-effect-X Wald/profile/bootstrap CI payloads",
    caps$notes
  )))
  expect_equal(caps$family[caps$postfit_coef], caps$family)
  expect_equal(caps$family[caps$postfit_summary], caps$family)
  expect_equal(
    caps$family[caps$postfit_predict],
    c(.GLLVM_JULIA_PREDICT_FAMILIES, .GLLVM_JULIA_MIXED_FAMILY)
  )
  expect_equal(
    caps$family[caps$postfit_residuals],
    c(.GLLVM_JULIA_RESIDUAL_FAMILIES, .GLLVM_JULIA_MIXED_FAMILY)
  )
  expect_false(caps$postfit_residuals[caps$family == "ordinal"])
  expect_false(caps$postfit_residuals[caps$family == "ordinal_probit"])
  expect_equal(
    caps$family[caps$postfit_simulate],
    c(.GLLVM_JULIA_SIMULATE_FAMILIES, .GLLVM_JULIA_MIXED_FAMILY)
  )
  expect_equal(
    caps$family[caps$postfit_ordination],
    c(.GLLVM_JULIA_ORDINATION_FAMILIES, .GLLVM_JULIA_MIXED_FAMILY)
  )
  expect_false(caps$postfit_simulate[caps$family == "ordinal"])
  expect_false(caps$postfit_simulate[caps$family == "ordinal_probit"])
  expect_true(any(grepl("in-sample predict\\(\\)/fitted\\(\\)", caps$notes)))
  expect_true(any(grepl("response/Pearson residuals", caps$notes)))
  expect_true(any(grepl("conditional simulate\\(\\)", caps$notes)))
  expect_true(any(grepl("native link_residual scale semantics", caps$notes)))
  expect_true(any(grepl("ordinal link, probability", caps$notes)))
  expect_true(caps$postfit_predict[caps$family == "nb1"])
  expect_true(caps$postfit_residuals[caps$family == "nb1"])
  expect_true(caps$postfit_simulate[caps$family == "nb1"])
  expect_true(caps$postfit_ordination[caps$family == "nb1"])
  expect_true(caps$postfit_predict[caps$family == "gamma"])
  expect_true(caps$postfit_residuals[caps$family == "gamma"])
  expect_true(caps$postfit_simulate[caps$family == "gamma"])
  expect_true(caps$postfit_ordination[caps$family == "gamma"])
  expect_true(any(grepl("no-X confint\\(\\) are routed", caps$notes)))
  expect_true(any(grepl(
    "direct gllvm_julia_fit\\(\\) and gllvmTMB\\(\\.\\.\\., engine = \"julia\"\\)",
    caps$notes
  )))
  expect_true(any(grepl(
    "gllvmTMB\\(\\) fits retain bridge input for post-fit confint\\(\\)",
    caps$notes
  )))
  ## cbind(successes, failures) binomial marshaling is routed for every admitted
  ## standard binary link; the mixed-family vector route stays gated.
  expect_equal(caps$family[caps$cbind_binomial], .GLLVM_JULIA_BINOMIAL_FAMILIES)
  expect_false(caps$cbind_binomial[caps$family == .GLLVM_JULIA_MIXED_FAMILY])
})

test_that("Julia bridge capability drift is explicit and gate-labelled", {
  julia_caps <- gllvm_julia_capabilities()
  ## With the cbind(successes, failures) route now marshalled on both sides,
  ## an identical R/engine surface yields zero drift. The 0-row frame must keep
  ## the full audit-column contract.
  drift <- .gllvm_julia_capability_drift(julia_caps = julia_caps)
  expect_named(
    drift,
    c(
      "family",
      "capability",
      "direction",
      "status",
      "gate_id",
      "issue",
      "validation_row",
      "reason"
    )
  )
  expect_equal(nrow(drift), 0L)
  ## The binomial cbind flag now agrees on both sides -> no longer a drift row.
  expect_false("cbind_binomial" %in% drift$capability)

  ## Every known R-side gate (masked Gaussian refusal, default-bridge opt-in X
  ## families, NB1 X-CI gates, and unmarshalled GLLVModels.jl families) must
  ## register cleanly as `status == "gated"` with zero unregistered rows.
  broader_julia <- julia_caps
  broader_julia$missing_response[broader_julia$family == "gaussian"] <- TRUE
  broader_julia$fixed_effect_X[
    broader_julia$family %in% c("nb1", "ordinal", "ordinal_probit")
  ] <- TRUE
  broader_julia$ci_x_wald[broader_julia$family == "nb1"] <- TRUE
  broader_julia$ci_x_profile[broader_julia$family == "nb1"] <- TRUE
  broader_julia$ci_x_bootstrap[broader_julia$family == "nb1"] <- TRUE
  extra_families <- c(
    "lognormal",
    "betabinomial",
    "zip",
    "zinb",
    "zib",
    "truncated_poisson"
  )
  extra_rows <- broader_julia[rep(1L, length(extra_families)), , drop = FALSE]
  extra_rows$family <- extra_families
  rownames(extra_rows) <- NULL
  broader_julia <- rbind(broader_julia, extra_rows)

  registered_drift <- .gllvm_julia_capability_drift(julia_caps = broader_julia)
  expect_equal(nrow(registered_drift), 13L)
  expect_false(any(registered_drift$status == "unregistered"))
  expect_true(all(registered_drift$status == "gated"))
  expect_true(all(registered_drift$direction == "julia_broader_than_r"))
  expect_false(anyNA(registered_drift$gate_id))
  expect_false(anyNA(registered_drift$issue))
  expect_false(anyNA(registered_drift$reason))
  expect_equal(
    registered_drift$gate_id[
      registered_drift$family == "gaussian" &
        registered_drift$capability == "missing_response"
    ],
    "GJL-GATE-GAUSSIAN-MASK"
  )
  expect_equal(
    registered_drift$issue[
      registered_drift$family == "gaussian" &
        registered_drift$capability == "missing_response"
    ],
    "gllvmTMB#2167"
  )
  expect_true(all(
    registered_drift$gate_id[
      registered_drift$family %in% c("nb1", "ordinal", "ordinal_probit") &
        registered_drift$capability == "fixed_effect_X"
    ] == "GJL-GATE-X-FAMILY"
  ))
  expect_true(all(
    registered_drift$gate_id[
      registered_drift$family == "nb1" &
        registered_drift$capability %in%
          c("ci_x_wald", "ci_x_profile", "ci_x_bootstrap")
    ] == "GJL-GATE-X-CI"
  ))
  expect_true(all(
    registered_drift$gate_id[
      registered_drift$family %in% extra_families &
        registered_drift$capability == "family"
    ] == "GJL-GATE-FAMILY"
  ))

  ## With opt-in julia_bridge = TRUE, the three fixed_effect_X gates drop out
  ## and the remaining ten R-side gates stay explicitly registered.
  optin_drift <- .gllvm_julia_capability_drift(
    r_caps = gllvm_julia_capabilities(julia_bridge = TRUE),
    julia_caps = broader_julia
  )
  expect_equal(nrow(optin_drift), 10L)
  expect_false(any(optin_drift$status == "unregistered"))
  expect_true(all(optin_drift$status == "gated"))
  expect_false(any(optin_drift$capability == "fixed_effect_X"))

  future_julia <- julia_caps
  future_julia$fixed_effect_X[future_julia$family == "binomial_probit"] <- TRUE
  future_drift <- .gllvm_julia_capability_drift(julia_caps = future_julia)
  expect_true(any(
    future_drift$family == "binomial_probit" &
      future_drift$capability == "fixed_effect_X" &
      future_drift$status == "unregistered"
  ))

  overclaim_r <- gllvm_julia_capabilities()
  overclaim_r$ci_x_wald[overclaim_r$family == "ordinal"] <- TRUE
  overclaim <- .gllvm_julia_capability_drift(
    r_caps = overclaim_r,
    julia_caps = julia_caps
  )
  expect_true(any(
    overclaim$family == "ordinal" &
      overclaim$capability == "ci_x_wald" &
      overclaim$direction == "r_broader_than_julia" &
      overclaim$status == "unregistered"
  ))
})

test_that("grouped-dispersion bridge payload is trait-labelled and public-scale mapped", {
  nb2 <- .gllvm_julia_normalise_result(
    fake_grouped_dispersion_julia_fit("negbinomial", c(4, 9), "r")
  )
  expect_named(nb2$dispersion, c("sp1", "sp2"))
  expect_named(nb2$dispersion_group, c("sp1", "sp2"))
  expect_equal(unname(nb2$dispersion_group_id), c(1L, 2L))
  expect_equal(unname(nb2$dispersion_engine), c(4, 9))
  expect_equal(unname(nb2$dispersion_public), c(1 / 2, 1 / 3))
  expect_equal(unname(nb2$dispersion_gllvm_phi), c(1 / 4, 1 / 9))
  expect_equal(nb2$dispersion_public_parameter, "sigma")

  nb1 <- .gllvm_julia_normalise_result(
    fake_grouped_dispersion_julia_fit("nb1", c(0.7, 1.1), "phi")
  )
  expect_equal(unname(nb1$dispersion_public), c(0.7, 1.1))
  expect_equal(nb1$dispersion_public_parameter, "phi")

  beta <- .gllvm_julia_normalise_result(
    fake_grouped_dispersion_julia_fit("beta", c(16, 25), "phi")
  )
  expect_equal(unname(beta$dispersion_public), c(1 / 4, 1 / 5))
  expect_equal(beta$dispersion_public_parameter, "sigma")

  gamma <- .gllvm_julia_normalise_result(
    fake_grouped_dispersion_julia_fit("gamma", c(16, 25), "alpha")
  )
  expect_equal(unname(gamma$dispersion_public), c(1 / 4, 1 / 5))
  expect_equal(gamma$dispersion_public_parameter, "sigma")
})

test_that("grouped-dispersion normalisation rejects malformed payloads loudly", {
  # group-id count must match the trait count (n_traits = 2 in the fixture).
  bad_count <- fake_grouped_dispersion_julia_fit()
  bad_count$dispersion_group_id <- c(1L, 2L, 3L)
  expect_error(
    .gllvm_julia_normalise_result(bad_count),
    "group ids for"
  )

  # group dispersion values must be finite and strictly positive.
  bad_value <- fake_grouped_dispersion_julia_fit()
  bad_value$dispersion_group <- c(4, -1)
  bad_value$dispersion <- c(4, -1)
  expect_error(
    .gllvm_julia_normalise_result(bad_value),
    "finite and positive"
  )

  # group ids must index within the supplied group vector.
  bad_range <- fake_grouped_dispersion_julia_fit()
  bad_range$dispersion_group_id <- c(1L, 3L)
  expect_error(
    .gllvm_julia_normalise_result(bad_range),
    "out of range"
  )
})

test_that("CI normalisation enforces matching lengths and gates status", {
  # Estimate/lower/upper vectors must match the param-name length.
  mismatch <- fake_ci_julia_fit()
  mismatch$ci_estimate <- 0.2
  expect_error(
    .gllvm_julia_normalise_ci(mismatch),
    "matching lengths"
  )

  # Empty payload with an explanatory note is reported as unavailable.
  unavailable <- fake_ci_julia_fit()
  unavailable$ci_param_names <- character()
  unavailable$ci_estimate <- numeric()
  unavailable$ci_lower <- numeric()
  unavailable$ci_upper <- numeric()
  unavailable$ci_note <- "Hessian was not positive definite"
  expect_equal(
    .gllvm_julia_normalise_ci(unavailable)$ci_status,
    "unavailable"
  )

  # Empty payload with no note is reported as empty.
  empty <- fake_ci_julia_fit()
  empty$ci_param_names <- character()
  empty$ci_estimate <- numeric()
  empty$ci_lower <- numeric()
  empty$ci_upper <- numeric()
  empty$ci_note <- ""
  expect_equal(
    .gllvm_julia_normalise_ci(empty)$ci_status,
    "empty"
  )

  # A non-empty payload is not available if any interval endpoint is nonfinite.
  nonfinite <- fake_ci_julia_fit()
  nonfinite$ci_lower[[1L]] <- NaN
  normalised <- .gllvm_julia_normalise_ci(nonfinite)
  expect_equal(normalised$ci_status, "unavailable")
  expect_match(normalised$ci_note, "non-finite")

  # Preserve an engine explanation when endpoints are also nonfinite.
  nonfinite$ci_note <- "Hessian was not positive definite"
  normalised <- .gllvm_julia_normalise_ci(nonfinite)
  expect_equal(normalised$ci_status, "unavailable")
  expect_equal(normalised$ci_note, "Hessian was not positive definite")

  # Missing engine notes fall back to the non-finite endpoint diagnostic.
  nonfinite$ci_note <- NA_character_
  normalised <- .gllvm_julia_normalise_ci(nonfinite)
  expect_equal(normalised$ci_status, "unavailable")
  expect_match(normalised$ci_note, "non-finite")
})

test_that("response-mask placeholder admits routed families and gates the rest", {
  expect_equal(.gllvm_julia_mask_placeholder("poisson"), 0)
  expect_equal(.gllvm_julia_mask_placeholder("binomial"), 0)
  expect_equal(.gllvm_julia_mask_placeholder("binomial_probit"), 0)
  expect_equal(.gllvm_julia_mask_placeholder("binomial_cloglog"), 0)
  expect_equal(.gllvm_julia_mask_placeholder("negbinomial"), 0)
  expect_equal(.gllvm_julia_mask_placeholder("nb1"), 0)
  expect_equal(.gllvm_julia_mask_placeholder("beta"), 0.5)
  expect_equal(.gllvm_julia_mask_placeholder("gamma"), 1)
  expect_equal(.gllvm_julia_mask_placeholder("ordinal"), 1)
  expect_equal(.gllvm_julia_mask_placeholder("ordinal_probit"), 1)

  expect_error(
    .gllvm_julia_mask_placeholder("gaussian"),
    "are not routed for family"
  )
  expect_error(
    .gllvm_julia_mask_placeholder("lognormal"),
    "are not routed for family"
  )
})

test_that("ordinal bridge payload is trait-labelled and CI-gated", {
  fit <- .gllvm_julia_normalise_result(fake_ordinal_julia_fit())
  expect_equal(fit$cutpoint_mode, "per_trait")
  expect_equal(fit$cutpoint_link, "ProbitLink")
  expect_equal(dim(fit$cutpoints), c(2L, 3L))
  expect_equal(rownames(fit$cutpoints), c("sp1", "sp2"))
  expect_equal(colnames(fit$cutpoints), paste0("cutpoint", 1:3))
  expect_equal(unname(fit$n_categories), c(3L, 4L))
  expect_named(fit$n_categories, c("sp1", "sp2"))
  expect_equal(unname(fit$cutpoints["sp1", 1:2]), c(-0.8, 0.4))
  expect_true(is.nan(fit$cutpoints["sp1", "cutpoint3"]))
  expect_equal(unname(fit$cutpoints["sp2", ]), c(-1.1, -0.1, 1.2))
})

test_that("Julia bridge coef and summary expose admitted point payloads", {
  fit <- .gllvm_julia_normalise_result(
    fake_grouped_dispersion_julia_fit("nb1", c(0.7, 1.1), "phi")
  )
  fit$engine <- "julia"
  co <- coef(fit)
  expect_named(co$alpha, c("sp1", "sp2"))
  expect_named(co$dispersion, c("sp1", "sp2"))
  expect_named(co$dispersion_public, c("sp1", "sp2"))
  expect_equal(rownames(co$loadings), c("sp1", "sp2"))

  s <- summary(fit)
  expect_s3_class(s, "summary.gllvmTMB_julia")
  expect_equal(s$header$family, "nb1")
  expect_equal(s$header$nobs, 8L)
  expect_true(s$status$partial)
  expect_named(s$coefficients$dispersion, c("sp1", "sp2"))
  expect_no_error(capture.output(print(s)))

  ord <- .gllvm_julia_normalise_result(fake_ordinal_julia_fit())
  ord$engine <- "julia"
  co_ord <- coef(ord)
  expect_true("cutpoints" %in% names(co_ord))
  expect_equal(rownames(co_ord$cutpoints), c("sp1", "sp2"))
  expect_no_error(capture.output(print(summary(ord))))
})

test_that("Julia bridge covariance and raw ordination accessors are routed narrowly", {
  fit <- .gllvm_julia_normalise_result(
    fake_grouped_dispersion_julia_fit("nb1", c(0.7, 1.1), "phi")
  )
  fit$engine <- "julia"
  fit$scores <- matrix(
    seq(-0.4, 0.4, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )

  total <- suppressMessages(extract_Sigma(fit, level = "unit"))
  expect_equal(total$Sigma, fit$Sigma)
  expect_equal(total$R, fit$correlation)
  expect_true(any(grepl(
    "retained GLLVModels.jl Sigma/correlation payload",
    total$note
  )))

  shared <- suppressMessages(extract_Sigma(
    fit,
    level = "unit",
    part = "shared",
    link_residual = "none"
  ))
  expect_equal(shared$Sigma, fit$Sigma)
  unique <- suppressMessages(extract_Sigma(
    fit,
    level = "unit",
    part = "unique",
    link_residual = "none"
  ))
  expect_equal(unique$s, setNames(c(0, 0), fit$trait_names))

  sigma_b <- suppressMessages(extract_Sigma_B(fit))
  expect_equal(sigma_b$Sigma_B, fit$Sigma)
  expect_equal(sigma_b$R_B, fit$correlation)
  expect_null(extract_Sigma_W(fit))
  expect_equal(suppressMessages(getResidualCov(fit)), fit$Sigma)
  expect_equal(suppressMessages(getResidualCor(fit)), fit$correlation)

  tbl <- suppressMessages(extract_Sigma_table(
    fit,
    level = "unit",
    link_residual = "none"
  ))
  expect_s3_class(tbl, "data.frame")
  expect_equal(nrow(tbl), fit$n_traits * (fit$n_traits + 1L) / 2L)
  expect_equal(unique(tbl$level), "unit")
  expect_equal(unique(tbl$component), "total")
  expect_equal(unique(tbl$matrix), "Sigma")
  expect_equal(unique(tbl$interval_status), "none")
  expect_equal(unique(tbl$validation_row), "Julia-bridge covariance/ordination extractor (partial)")
  expect_equal(tbl$estimate, fit$Sigma[cbind(tbl$i, tbl$j)])
  expect_true(all(is.na(tbl$lower)))
  expect_true(all(is.na(tbl$upper)))

  tbl_r <- suppressMessages(extract_Sigma_table(
    fit,
    level = "all",
    measure = "correlation",
    entries = "all"
  ))
  expect_equal(nrow(tbl_r), fit$n_traits^2)
  expect_equal(unique(tbl_r$level), "unit")
  expect_equal(unique(tbl_r$matrix), "R")
  expect_equal(unique(tbl_r$scale), "correlation")
  expect_equal(unique(tbl_r$validation_row), "Julia-bridge covariance/ordination extractor (partial)")
  expect_equal(tbl_r$estimate, fit$correlation[cbind(tbl_r$i, tbl_r$j)])
  expect_error(
    extract_Sigma_table(fit, level = "unit_obs"),
    "Available:.*unit"
  )

  cmp <- suppressMessages(compare_Sigma_table(
    fit,
    truth = fit$Sigma,
    measure = "correlation",
    entries = "upper",
    link_residual = "none"
  ))
  expect_s3_class(cmp, "data.frame")
  expect_equal(nrow(cmp), choose(fit$n_traits, 2L))
  expect_equal(unique(cmp$validation_row), "Julia-bridge covariance/ordination extractor (partial)")
  expect_equal(unique(cmp$comparison_status), "compared")
  expect_equal(unique(cmp$interval_status), "none")
  expect_equal(
    cmp$truth,
    stats::cov2cor(fit$Sigma)[cbind(
      match(cmp$trait_i, fit$trait_names),
      match(cmp$trait_j, fit$trait_names)
    )]
  )
  expect_equal(cmp$error, cmp$estimate - cmp$truth)

  ## S2 (GJL-GATE-CORRELATION-INTERVALS, JUL-01A): extract_correlations() no
  ## longer aborts for a gllvmTMB_julia fit. It returns point-only rows that
  ## are a superset of the normal-fit schema -- the base columns plus the
  ## point-only interval_status column.
  cors <- suppressMessages(extract_correlations(fit, tier = "unit"))
  expect_s3_class(cors, "data.frame")
  expect_true(all(
    c(
      "tier",
      "trait_i",
      "trait_j",
      "correlation",
      "lower",
      "upper",
      "method"
    ) %in%
      names(cors)
  ))
  ## one row per upper-triangle pair of the unit-tier correlation matrix
  expect_equal(nrow(cors), choose(fit$n_traits, 2L))
  ## point estimates match the documented point-only route
  sig_R <- suppressMessages(extract_Sigma(
    fit,
    level = "unit",
    part = "total"
  ))$R
  expect_equal(
    cors$correlation,
    sig_R[cbind(
      match(cors$trait_i, rownames(sig_R)),
      match(cors$trait_j, colnames(sig_R))
    )]
  )
  ## interval columns are NA and status is explicitly point-only
  expect_true(all(is.na(cors$lower)))
  expect_true(all(is.na(cors$upper)))
  expect_equal(unique(cors$method), "none")
  expect_equal(unique(cors$interval_status), "none")
  expect_false("validation_row" %in% names(cors))
  ## tier = "all" routes the same unit tier (no abort)
  cors_all <- suppressMessages(extract_correlations(fit, tier = "all"))
  expect_equal(nrow(cors_all), choose(fit$n_traits, 2L))
  ## a single pair returns exactly one row
  cors_pair <- suppressMessages(extract_correlations(
    fit,
    tier = "unit",
    pair = c("sp1", "sp2")
  ))
  expect_equal(nrow(cors_pair), 1L)
  expect_equal(unique(cors_pair$interval_status), "none")

  ## plot_correlations() remains a correct refusal: it depends on
  ## interval-bearing rows, so the GJL-GATE-CORRELATION-INTERVALS gate still
  ## fires there (independent of extract_correlations()).
  if (requireNamespace("ggplot2", quietly = TRUE)) {
    expect_error(
      plot_correlations(fit),
      "GJL-GATE-CORRELATION-INTERVALS"
    )
  }

  ord <- extract_ordination(fit)
  expect_equal(ord$loadings, fit$loadings)
  expect_equal(ord$scores, fit$scores)
  expect_equal(getLoadings(fit), fit$loadings)
  expect_equal(getLV(fit), fit$scores)

  expect_null(extract_ordination(fit, level = "unit_obs"))
  expect_error(
    extract_Sigma(fit, level = "phy"),
    "currently routes only the ordinary"
  )
  expect_error(getLoadings(fit, rotate = "varimax"), "rotated loadings")
  expect_error(getLV(fit, rotate = "promax"), "rotated latent scores")

  mixed <- fit
  mixed$family <- c("poisson", "binomial")
  mixed$families <- mixed$family
  mixed_ord <- extract_ordination(mixed)
  expect_equal(mixed_ord$loadings, mixed$loadings)
  expect_equal(mixed_ord$scores, mixed$scores)
  mixed_sigma <- suppressMessages(extract_Sigma(
    mixed,
    level = "unit",
    link_residual = "none"
  ))
  expect_equal(mixed_sigma$Sigma, mixed$Sigma)
})

test_that("Julia bridge blanks only the degenerate trait's correlations (#1477)", {
  traits <- c("oak", "maple", "pine")
  expect_blanked <- function(R, reference) {
    expected <- .safe_cov2cor(reference, traits)
    expect_identical(which(is.na(diag(expected))), c(maple = 2L))
    expect_equal(R, expected, tolerance = 1e-12)
    expect_true(all(is.na(R["maple", ])) && all(is.na(R[, "maple"])))
    expect_false(anyNA(R[c("oak", "pine"), c("oak", "pine")]))
  }

  ## Zero loadings: the shared covariance has a zero variance for one trait.
  fit <- fake_raw_extractor_julia_fit()
  fit$loadings[2L, ] <- 0
  for (link_residual in c("auto", "none")) {
    out <- suppressMessages(extract_Sigma(fit, link_residual = link_residual))
    expect_blanked(out$R, tcrossprod(fit$loadings))
  }

  ## Mixed-family fit: the Gaussian trait has no loading, so its variance is
  ## zero once the native link-residual no-op is applied.
  mixed <- fake_raw_extractor_julia_fit(
    family = c("poisson", "gaussian", "binomial"),
    include_sigma = TRUE,
    sigma_diag = c(0.4, 0.2, 0.1)
  )
  mixed$loadings[2L, ] <- 0
  mixed$Sigma <- tcrossprod(mixed$loadings) + diag(c(0.4, 0.2, 0.1))
  mixed$correlation <- stats::cov2cor(mixed$Sigma)
  out <- suppressMessages(extract_Sigma(mixed))
  expect_equal(unname(diag(out$Sigma))[2L], 0)
  expect_blanked(out$R, out$Sigma)

  ## Retained covariance with a zero or non-finite variance, with and without a
  ## correlation from the engine (which divides by an infinite variance).
  for (bad in c(0, Inf, NA)) {
    retained <- fake_raw_extractor_julia_fit(
      include_sigma = TRUE,
      sigma_diag = c(0.4, 0.2, 0.1)
    )
    retained$Sigma[2L, 2L] <- bad
    out <- suppressMessages(extract_Sigma(retained))
    expect_blanked(out$R, retained$Sigma)
    D <- sqrt(diag(retained$Sigma))
    retained$correlation <- retained$Sigma / outer(D, D)
    out <- suppressMessages(extract_Sigma(retained))
    expect_blanked(out$R, retained$Sigma)
  }
})

test_that("Julia bridge raw extractor payloads preserve labels and fallback calculations", {
  cases <- list(
    reconstructed = fake_raw_extractor_julia_fit(
      include_sigma = FALSE,
      include_correlation = FALSE,
      transpose_scores = TRUE
    ),
    explicit = fake_raw_extractor_julia_fit(
      family = c("gaussian", "poisson", "binomial"),
      include_sigma = TRUE,
      include_correlation = TRUE,
      transpose_scores = FALSE,
      sigma_diag = c(0.4, 0.2, 0.1)
    )
  )

  for (case in cases) {
    fit <- .gllvm_julia_normalise_result(case)
    fit$engine <- "julia"
    traits <- fit$trait_names
    units <- fit$unit_names
    expected_sigma <- fit$loadings %*% t(fit$loadings)
    dimnames(expected_sigma) <- list(traits, traits)
    expected_loadings <- fit$loadings
    dimnames(expected_loadings) <- list(
      traits,
      paste0(
        "LV",
        seq_len(ncol(expected_loadings))
      )
    )
    expected_scores <- fit$scores
    if (
      nrow(expected_scores) != fit$n_units &&
        ncol(expected_scores) == fit$n_units
    ) {
      expected_scores <- t(expected_scores)
    }
    dimnames(expected_scores) <- list(
      units,
      paste0(
        "LV",
        seq_len(ncol(expected_scores))
      )
    )

    total_auto <- suppressMessages(extract_Sigma(fit))
    families <- fit$families
    if (is.null(families)) {
      families <- rep(fit$family, length(traits))
    }
    expected_auto_sigma <- if (!is.null(fit$Sigma)) {
      fit$Sigma
    } else {
      expected_sigma
    }
    gaussian_noop <- families %in% c("gaussian", "lognormal")
    diag(expected_auto_sigma)[gaussian_noop] <- diag(expected_sigma)[
      gaussian_noop
    ]
    expect_equal(total_auto$Sigma, expected_auto_sigma, tolerance = 1e-12)
    expect_equal(
      total_auto$R,
      stats::cov2cor(expected_auto_sigma),
      tolerance = 1e-12
    )

    total <- suppressMessages(extract_Sigma(fit, link_residual = "none"))
    expect_equal(total$level, "unit")
    expect_equal(total$part, "total")
    expect_equal(total$Sigma, expected_sigma, tolerance = 1e-12)
    expect_equal(total$R, stats::cov2cor(expected_sigma), tolerance = 1e-12)
    expect_equal(dimnames(total$Sigma), list(traits, traits))
    expect_equal(dimnames(total$R), list(traits, traits))
    expect_true(isSymmetric(unname(total$Sigma)))
    expect_equal(unname(diag(total$R)), rep(1, length(traits)))

    shared <- suppressMessages(extract_Sigma(
      fit,
      part = "shared",
      link_residual = "none"
    ))
    expect_equal(shared$Sigma, expected_sigma, tolerance = 1e-12)
    unique <- suppressMessages(extract_Sigma(
      fit,
      part = "unique",
      link_residual = "none"
    ))
    expect_equal(unique$s, setNames(rep(0, length(traits)), traits))

    ord <- extract_ordination(fit)
    expect_equal(ord$loadings, expected_loadings)
    expect_equal(ord$scores, expected_scores)
    expect_equal(rownames(ord$loadings), traits)
    expect_equal(rownames(ord$scores), units)
    expect_equal(
      colnames(ord$loadings),
      paste0(
        "LV",
        seq_len(ncol(fit$loadings))
      )
    )
    expect_equal(colnames(ord$scores), colnames(ord$loadings))
    expect_equal(getLoadings(fit), ord$loadings)
    expect_equal(getLV(fit), ord$scores)
  }

  bad_sigma <- .gllvm_julia_normalise_result(fake_raw_extractor_julia_fit(
    include_sigma = TRUE
  ))
  bad_sigma$engine <- "julia"
  bad_sigma$Sigma <- matrix(1, nrow = 2L, ncol = 2L)
  expect_error(
    suppressMessages(extract_Sigma(bad_sigma, link_residual = "none")),
    "Sigma payload dimensions"
  )

  bad_correlation <- .gllvm_julia_normalise_result(fake_raw_extractor_julia_fit(
    include_sigma = TRUE,
    include_correlation = TRUE
  ))
  bad_correlation$engine <- "julia"
  bad_correlation$correlation <- matrix(1, nrow = 2L, ncol = 2L)
  expect_error(
    suppressMessages(extract_Sigma(bad_correlation, link_residual = "none")),
    "correlation payload dimensions"
  )

  bad_loading <- .gllvm_julia_normalise_result(fake_raw_extractor_julia_fit())
  bad_loading$engine <- "julia"
  bad_loading$loadings <- matrix(1, nrow = 2L, ncol = 2L)
  expect_error(
    suppressMessages(extract_Sigma(bad_loading, link_residual = "none")),
    "loading payload row count"
  )

  missing_scores <- .gllvm_julia_normalise_result(fake_raw_extractor_julia_fit())
  missing_scores$engine <- "julia"
  missing_scores$scores <- NULL
  expect_error(
    extract_ordination(missing_scores),
    "needs a retained score payload"
  )

  bad_score_shape <- .gllvm_julia_normalise_result(fake_raw_extractor_julia_fit())
  bad_score_shape$engine <- "julia"
  bad_score_shape$scores <- matrix(1, nrow = 3L, ncol = 2L)
  expect_error(
    extract_ordination(bad_score_shape),
    "score payload row count"
  )

  bad_family <- .gllvm_julia_normalise_result(fake_raw_extractor_julia_fit(
    family = c("poisson", "binomial")
  ))
  bad_family$engine <- "julia"
  expect_error(
    suppressMessages(extract_Sigma(bad_family, link_residual = "none")),
    "family payload length"
  )
})

test_that("Julia bridge exposes Gaussian predictor-informed LV payloads", {
  fit <- .gllvm_julia_normalise_result(fake_lv_predictor_julia_fit())
  fit$engine <- "julia"

  trait_effects <- extract_lv_effects(fit, type = "trait_effect")
  expect_equal(nrow(trait_effects), 4L)
  expect_equal(
    ## as.data.frame() strips the `gllvmTMB_reportable_table` class that
    ## extract_lv_effects() now attaches so `validation_row` no longer prints
    ## at the console. The comparison here is about the data, not the class.
    as.data.frame(trait_effects[, c("trait", "predictor")]),
    expand.grid(
      trait = c("sp1", "sp2"),
      predictor = c("temp", "forest"),
      KEEP.OUT.ATTRS = FALSE,
      stringsAsFactors = FALSE
    )
  )
  expect_equal(trait_effects$estimate, as.numeric(fit$lv_effects))
  sm <- summary(fit)
  expect_equal(sm$lv_effects$trait_intercept, c(0.1, -0.2, 0.1, -0.2))
  expect_equal(sm$lv_effects$estimate, trait_effects$estimate)
  expect_match(paste(capture.output(print(sm)), collapse = "\n"), "trait_intercept")
  expect_identical(extract_lv_effects(fit, type = "trait_effect"), trait_effects)
  expect_true(all(is.na(trait_effects$std.error)))
  expect_equal(
    unique(trait_effects$uncertainty_status),
    "julia_bridge_point_estimate_only_no_ci_validation"
  )
  expect_equal(
    unique(trait_effects$validation_row),
    "experimental route: point estimate only; no coverage evidence"
  )

  axis_effects <- extract_lv_effects(fit, type = "axis_effect")
  expect_equal(nrow(axis_effects), 4L)
  expect_equal(axis_effects$estimate, as.numeric(fit$alpha_lv))
  expect_true(all(is.na(axis_effects$std.error)))
  expect_true(all(is.na(axis_effects$lower)))
  expect_true(all(is.na(axis_effects$upper)))
  expect_equal(
    unique(axis_effects$rotation_status),
    "axis_scale_rotation_dependent"
  )
  expect_equal(
    unique(axis_effects$uncertainty_status),
    "julia_bridge_point_estimate_only_no_ci_validation"
  )
  ## `axis_effect` is the DEFAULT branch of extract_lv_effects(). Its
  ## `validation_row` column is internal provenance and must not print, so the
  ## returned frame has to carry the reportable-table class. This branch was
  ## previously left unwrapped while the trait_effect branch was fixed, so the
  ## column still surfaced on the ordinary call path; assert it directly.
  expect_s3_class(axis_effects, "gllvmTMB_reportable_table")
  ## Retained for programmatic use ...
  expect_true("validation_row" %in% names(axis_effects))
  ## ... but absent from what the user actually sees. Test the printed OUTPUT,
  ## not the return value: print.gllvmTMB_reportable_table() deliberately
  ## returns the complete object invisibly.
  expect_false(
    any(grepl("validation_row", capture.output(print(axis_effects)), fixed = TRUE))
  )

  total <- extract_ordination(fit, component = "total")
  mean <- extract_ordination(fit, component = "mean")
  innovation <- extract_ordination(fit, component = "innovation")
  expect_equal(total$scores, fit$scores)
  expect_equal(mean$scores, fit$scores_mean)
  expect_equal(innovation$scores, fit$scores_innovation)
  expect_equal(total$scores, mean$scores + innovation$scores)

  no_payload <- fit
  no_payload$lv_effects <- NULL
  expect_error(
    extract_lv_effects(no_payload, type = "trait_effect"),
    "lv_effects"
  )
  no_mean <- fit
  no_mean$scores_mean <- NULL
  expect_error(
    extract_ordination(no_mean, component = "mean"),
    "component = \"mean\""
  )
})

test_that("extract_lv_effects surfaces Wald X_lv CIs and preserves the NA path", {
  fit <- .gllvm_julia_normalise_result(fake_lv_predictor_julia_fit(
    with_ci = TRUE
  ))
  fit$engine <- "julia"
  te <- extract_lv_effects(fit, type = "trait_effect")

  expect_equal(nrow(te), 4L)
  expect_equal(te$estimate, as.numeric(fit$lv_effects))
  expect_true(all(is.finite(te$std.error)))
  expect_equal(te$std.error, as.numeric(fit$lv_effects_se))
  expect_true("lower" %in% names(te) && "upper" %in% names(te))
  expect_true(all(is.finite(te$lower)) && all(is.finite(te$upper)))
  expect_equal(te$lower, as.numeric(fit$lv_effects_lower))
  expect_equal(te$upper, as.numeric(fit$lv_effects_upper))
  expect_true(all(te$lower <= te$estimate) && all(te$estimate <= te$upper))
  expect_equal(unique(te$uncertainty_status), "julia_bridge_wald_delta_method")

  pt <- .gllvm_julia_normalise_result(fake_lv_predictor_julia_fit())
  pt$engine <- "julia"
  te0 <- extract_lv_effects(pt, type = "trait_effect")
  expect_true(all(is.na(te0$std.error)))
  expect_true(all(is.na(te0$lower)))
  expect_true(all(is.na(te0$upper)))
  expect_setequal(
    names(te0),
    c(
      "level",
      "trait",
      "predictor",
      "estimate",
      "std.error",
      "lower",
      "upper",
      "uncertainty_status",
      "validation_row"
    )
  )
  expect_equal(
    unique(te0$uncertainty_status),
    "julia_bridge_point_estimate_only_no_ci_validation"
  )

  ae <- extract_lv_effects(fit)
  expect_equal(nrow(ae), 4L)
  expect_equal(ae$estimate, as.numeric(fit$alpha_lv))
  expect_equal(ae$std.error, as.numeric(fit$alpha_lv_se))
  expect_equal(ae$lower, as.numeric(fit$alpha_lv_lower))
  expect_equal(ae$upper, as.numeric(fit$alpha_lv_upper))
  expect_equal(unique(ae$uncertainty_status), "julia_bridge_wald_delta_method")
})

test_that("Julia bridge CI payloads are normalised and read by confint", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"

  expect_named(fit$ci_lower, c("theta[1]", "theta[2]"))
  expect_equal(fit$ci_status, "available")

  ci <- confint(fit)
  expect_equal(rownames(ci), c("theta[1]", "theta[2]"))
  expect_equal(unname(ci[, 1]), c(0.1, -0.5))
  expect_equal(unname(ci[, 2]), c(0.3, -0.1))
  expect_equal(attr(ci, "ci_method"), "wald")
  expect_equal(attr(ci, "ci_status"), "available")

  ci_one <- confint(fit, parm = "theta[2]")
  expect_equal(rownames(ci_one), "theta[2]")
  expect_error(confint(fit, level = 0.9), "computed at level")

  no_ci <- .gllvm_julia_normalise_result(fake_grouped_dispersion_julia_fit(
    "nb1"
  ))
  no_ci$engine <- "julia"
  expect_error(confint(no_ci), "GJL-GATE-NO-CI-PAYLOAD")
  expect_error(confint(no_ci, method = "stored"), "GJL-GATE-NO-CI-PAYLOAD")
  expect_error(confint(no_ci, method = "wald"), "does not retain")
})

test_that("Julia bridge predict and fitted reconstruct in-sample means", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  fit$scores <- matrix(
    seq(-0.35, 0.35, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )
  fit$bridge_input <- list(
    y = matrix(
      0,
      nrow = fit$n_traits,
      ncol = fit$n_units,
      dimnames = list(fit$trait_names, fit$unit_names)
    ),
    family = "poisson",
    num.lv = 1L,
    N = NULL,
    X = NULL,
    mask = NULL,
    units_are_rows = FALSE,
    setup_args = list()
  )

  eta <- matrix(fit$alpha, nrow = fit$n_traits, ncol = fit$n_units) +
    fit$loadings %*% t(fit$scores)
  dimnames(eta) <- list(fit$trait_names, fit$unit_names)
  expect_equal(fitted(fit, type = "link"), eta)
  expect_equal(fitted(fit), exp(eta))

  fit_transposed_scores <- fit
  fit_transposed_scores$scores <- t(fit$scores)
  expect_equal(fitted(fit_transposed_scores, type = "link"), eta)

  pred <- predict(fit, type = "response")
  expect_equal(nrow(pred), fit$n_traits * fit$n_units)
  expect_named(pred, c("trait", "unit", "est"))
  expect_equal(pred$est, as.vector(exp(eta)))
  expect_error(fitted(fit, type = "prob"), "GJL-GATE-PROB-CLASS-NONORDINAL")
  expect_error(
    predict(fit, type = "class"),
    "GJL-GATE-PROB-CLASS-NONORDINAL"
  )
  expect_error(
    predict(fit, newdata = data.frame(x = 1)),
    "GJL-GATE-NEWDATA-PREDICT"
  )
})

test_that("predict(newdata) refusal on a Julia fit carries a catchable class", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  err <- expect_error(
    predict(fit, newdata = data.frame(x = 1)),
    class = "gllvmTMB_julia_predict_newdata"
  )
  expect_s3_class(err, "error")
  expect_match(
    conditionMessage(err),
    "[GJL-GATE-NEWDATA-PREDICT] engine = 'julia': `newdata` prediction is not routed yet",
    fixed = TRUE
  )
})

test_that("S3: correct refusal gates fire with the bracketed [GJL-GATE-*] id", {
  ## S3 hardening: the GJL-GATE-PROB-CLASS-NONORDINAL and
  ## GJL-GATE-NO-CI-PAYLOAD gates are correct refusals. Assert the loud stop
  ## fires with the FULL bracketed [GJL-GATE-*] id (fixed = TRUE so brackets
  ## are literal) for every documented trigger entry point. No behaviour
  ## change; pure-R, no Julia required.

  ## --- GJL-GATE-PROB-CLASS-NONORDINAL ---------------------------------
  ## Documented trigger: type %in% c("prob", "class") on a NON-ordinal
  ## (here Poisson) bridge fit, via predict() and fitted().
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  fit$scores <- matrix(
    seq(-0.35, 0.35, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )
  fit$bridge_input <- list(
    y = matrix(
      0,
      nrow = fit$n_traits,
      ncol = fit$n_units,
      dimnames = list(fit$trait_names, fit$unit_names)
    ),
    family = "poisson",
    num.lv = 1L,
    N = NULL,
    X = NULL,
    mask = NULL,
    units_are_rows = FALSE,
    setup_args = list()
  )

  expect_error(
    predict(fit, type = "prob"),
    "[GJL-GATE-PROB-CLASS-NONORDINAL]",
    fixed = TRUE
  )
  expect_error(
    predict(fit, type = "class"),
    "[GJL-GATE-PROB-CLASS-NONORDINAL]",
    fixed = TRUE
  )
  expect_error(
    fitted(fit, type = "prob"),
    "[GJL-GATE-PROB-CLASS-NONORDINAL]",
    fixed = TRUE
  )
  expect_error(
    fitted(fit, type = "class"),
    "[GJL-GATE-PROB-CLASS-NONORDINAL]",
    fixed = TRUE
  )

  ## --- GJL-GATE-NO-CI-PAYLOAD -----------------------------------------
  ## Documented trigger: confint() on a bridge fit with no stored and no
  ## recomputable CI payload (an admitted but CI-less nb1 row), via the
  ## default method and the explicit method = "stored" path.
  no_ci <- .gllvm_julia_normalise_result(fake_grouped_dispersion_julia_fit(
    "nb1"
  ))
  no_ci$engine <- "julia"
  expect_error(
    confint(no_ci),
    "[GJL-GATE-NO-CI-PAYLOAD]",
    fixed = TRUE
  )
  expect_error(
    confint(no_ci, method = "stored"),
    "[GJL-GATE-NO-CI-PAYLOAD]",
    fixed = TRUE
  )
})

test_that("Julia bridge predict includes retained fixed-effect X payloads", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  fit$beta_cov <- c(sp1 = 0.1, sp2 = -0.2)
  fit$gamma <- c(x = 0.4)
  fit$scores <- matrix(
    seq(-0.2, 0.2, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )
  X <- array(
    seq(-1, 1, length.out = fit$n_traits * fit$n_units),
    dim = c(fit$n_traits, fit$n_units, 1L),
    dimnames = list(fit$trait_names, fit$unit_names, "x")
  )
  fit$bridge_input <- list(
    y = matrix(
      0,
      nrow = fit$n_traits,
      ncol = fit$n_units,
      dimnames = list(fit$trait_names, fit$unit_names)
    ),
    family = "poisson",
    num.lv = 1L,
    N = NULL,
    X = X,
    mask = NULL,
    units_are_rows = FALSE,
    setup_args = list()
  )

  eta <- matrix(fit$beta_cov, nrow = fit$n_traits, ncol = fit$n_units) +
    X[,, 1L] * fit$gamma[["x"]] +
    fit$loadings %*% t(fit$scores)
  dimnames(eta) <- list(fit$trait_names, fit$unit_names)
  expect_equal(fitted(fit, type = "link"), eta)
  expect_equal(predict(fit, type = "link")$est, as.vector(eta))
})

test_that("Julia bridge residuals reconstruct scalar-response residuals", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  fit$scores <- matrix(
    seq(-0.35, 0.35, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )
  y <- matrix(
    c(1, 3, 2, 4, 5, 2, 3, 6, 4, 7, 5, 8, 2, 1, 4, 3),
    nrow = fit$n_traits,
    dimnames = list(fit$trait_names, fit$unit_names)
  )
  mask <- matrix(TRUE, nrow = fit$n_traits, ncol = fit$n_units)
  mask[1L, 2L] <- FALSE
  fit$bridge_input <- list(
    y = y,
    family = "poisson",
    num.lv = 1L,
    N = NULL,
    X = NULL,
    mask = mask,
    units_are_rows = FALSE,
    setup_args = list()
  )
  fit$response_mask <- mask

  mu <- fitted(fit)
  expected <- y - mu
  expected[!mask] <- NA_real_
  expect_equal(residuals(fit, type = "response"), expected)
  expect_equal(residuals(fit, type = "pearson"), expected / sqrt(mu))

  fit_bin <- fit
  fit_bin$family <- "binomial"
  fit_bin$link <- rep("LogitLink", fit_bin$n_traits)
  fit_bin$bridge_input$family <- "binomial"
  fit_bin$bridge_input$N <- matrix(2, nrow = fit$n_traits, ncol = fit$n_units)
  fit_bin$bridge_input$y <- matrix(
    c(0, 1, 2, 1, 1, 0, 2, 2, 1, 1, 0, 2, 2, 0, 1, 1),
    nrow = fit$n_traits,
    dimnames = list(fit$trait_names, fit$unit_names)
  )
  p_hat <- fitted(fit_bin)
  expected_bin <- fit_bin$bridge_input$y / fit_bin$bridge_input$N - p_hat
  expected_bin[!mask] <- NA_real_
  expect_equal(residuals(fit_bin), expected_bin)
  expect_equal(
    residuals(fit_bin, type = "pearson"),
    expected_bin / sqrt(p_hat * (1 - p_hat) / fit_bin$bridge_input$N)
  )
})

test_that("Julia bridge simulate draws scalar-response in-sample values", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  fit$scores <- matrix(
    seq(-0.35, 0.35, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )
  y <- matrix(
    c(1, 3, 2, 4, 5, 2, 3, 6, 4, 7, 5, 8, 2, 1, 4, 3),
    nrow = fit$n_traits,
    dimnames = list(fit$trait_names, fit$unit_names)
  )
  mask <- matrix(TRUE, nrow = fit$n_traits, ncol = fit$n_units)
  mask[1L, 2L] <- FALSE
  fit$bridge_input <- list(
    y = y,
    family = "poisson",
    num.lv = 1L,
    N = NULL,
    X = NULL,
    mask = mask,
    units_are_rows = FALSE,
    setup_args = list()
  )
  fit$response_mask <- mask

  sim <- simulate(fit, nsim = 3L, seed = 77L)
  expect_equal(dim(sim), c(length(y), 3L))
  expect_equal(
    rownames(sim),
    as.vector(outer(fit$trait_names, fit$unit_names, paste, sep = ":"))
  )
  expect_equal(colnames(sim), paste0("sim_", 1:3))
  expect_equal(sim, simulate(fit, nsim = 3L, seed = 77L))
  expect_equal(unname(which(is.na(sim[, 1L]))), which(!as.vector(mask)))
  observed <- as.vector(mask)
  expect_true(all(sim[observed, ] >= 0))
  expect_true(all(sim[observed, ] == floor(sim[observed, ])))
  expect_error(simulate(fit, nsim = 0L), "positive integer")
  expect_error(
    simulate(fit, newdata = data.frame(x = 1)),
    "GJL-GATE-NEWDATA-SIMULATE"
  )
  expect_error(
    simulate(fit, condition_on_RE = FALSE),
    "GJL-GATE-UNCONDITIONAL-SIMULATE"
  )

  fit_bin <- fit
  fit_bin$family <- "binomial"
  fit_bin$link <- rep("LogitLink", fit_bin$n_traits)
  fit_bin$bridge_input$family <- "binomial"
  fit_bin$bridge_input$N <- matrix(2L, nrow = fit$n_traits, ncol = fit$n_units)
  fit_bin$bridge_input$y <- matrix(
    c(0, 1, 2, 1, 1, 0, 2, 2, 1, 1, 0, 2, 2, 0, 1, 1),
    nrow = fit$n_traits,
    dimnames = list(fit$trait_names, fit$unit_names)
  )
  sim_bin <- simulate(fit_bin, nsim = 2L, seed = 78L)
  expect_true(all(sim_bin[observed, ] >= 0))
  expect_true(all(sim_bin[observed, ] <= 2))
  expect_true(all(sim_bin[observed, ] == floor(sim_bin[observed, ])))

  for (family in c("nb1", "beta", "gamma")) {
    grouped <- .gllvm_julia_normalise_result(
      fake_grouped_dispersion_julia_fit(
        family,
        values = if (family == "nb1") c(0.4, 0.8) else c(16, 25),
        parameter = if (family == "gamma") "alpha" else "phi"
      )
    )
    grouped$engine <- "julia"
    grouped$scores <- matrix(
      seq(-0.2, 0.2, length.out = grouped$n_units),
      ncol = 1L,
      dimnames = list(grouped$unit_names, "LV1")
    )
    grouped$bridge_input <- list(
      y = matrix(
        if (family == "beta") 0.5 else 1,
        nrow = grouped$n_traits,
        ncol = grouped$n_units,
        dimnames = list(grouped$trait_names, grouped$unit_names)
      ),
      family = family,
      num.lv = 1L,
      N = NULL,
      X = NULL,
      mask = NULL,
      units_are_rows = FALSE,
      setup_args = list()
    )
    sim_grouped <- simulate(grouped, nsim = 2L, seed = 79L)
    expect_equal(dim(sim_grouped), c(grouped$n_traits * grouped$n_units, 2L))
    expect_true(all(is.finite(sim_grouped)))
    if (family == "beta") {
      expect_true(all(sim_grouped > 0 & sim_grouped < 1))
    } else if (family == "gamma") {
      expect_true(all(sim_grouped > 0))
    } else {
      expect_true(all(sim_grouped >= 0))
      expect_true(all(sim_grouped == floor(sim_grouped)))
    }
  }
})

test_that("Julia bridge ordinal response-scale prediction returns probabilities", {
  fit <- .gllvm_julia_normalise_result(fake_ordinal_julia_fit())
  fit$engine <- "julia"
  fit$scores <- matrix(
    seq(-0.2, 0.2, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )
  fit$bridge_input <- list(
    y = matrix(
      1,
      nrow = fit$n_traits,
      ncol = fit$n_units,
      dimnames = list(fit$trait_names, fit$unit_names)
    ),
    family = "ordinal_probit",
    num.lv = 1L,
    N = NULL,
    X = NULL,
    mask = NULL,
    units_are_rows = FALSE,
    setup_args = list()
  )

  expect_s3_class(predict(fit, type = "link"), "data.frame")
  prob <- fitted(fit, type = "prob")
  expect_equal(dim(prob), c(fit$n_traits, fit$n_units, 4L))
  expect_equal(dimnames(prob)[[1L]], fit$trait_names)
  expect_equal(dimnames(prob)[[2L]], fit$unit_names)
  expect_true(all(is.na(prob["sp1", , "4"])))
  expect_equal(
    as.numeric(apply(
      prob["sp1", , c("1", "2", "3"), drop = FALSE],
      c(1, 2),
      sum
    )),
    rep(1, fit$n_units)
  )
  expect_equal(
    as.numeric(apply(
      prob["sp2", , c("1", "2", "3", "4"), drop = FALSE],
      c(1, 2),
      sum
    )),
    rep(1, fit$n_units)
  )
  prob_frame <- predict(fit, type = "response")
  expect_named(prob_frame, c("trait", "unit", "category", "prob"))
  expect_equal(nrow(prob_frame), sum(fit$n_categories) * fit$n_units)
  expect_equal(
    aggregate(prob ~ trait + unit, prob_frame, sum)$prob,
    rep(1, fit$n_traits * fit$n_units)
  )
  class_mat <- fitted(fit, type = "class")
  expect_equal(dim(class_mat), c(fit$n_traits, fit$n_units))
  expect_true(all(class_mat["sp1", ] %in% seq_len(fit$n_categories[["sp1"]])))
  class_frame <- predict(fit, type = "class")
  expect_named(class_frame, c("trait", "unit", "est"))
  expect_equal(class_frame$est, as.vector(class_mat))
  expect_error(residuals(fit), "GJL-GATE-ORDINAL-RESIDUAL")
  expect_error(simulate(fit), "GJL-GATE-ORDINAL-SIMULATE")
})

test_that("Julia bridge mixed-family postfit reconstructs retained payloads", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  fit$family <- "gaussian+poisson"
  fit$families <- c("gaussian", "poisson")
  fit$link <- c("IdentityLink", "LogLink")
  fit$sigma_eps <- NaN
  fit$dispersion <- c(sp1 = 1.2, sp2 = NaN)
  fit$scores <- matrix(
    seq(-0.2, 0.2, length.out = fit$n_units),
    ncol = 1L,
    dimnames = list(fit$unit_names, "LV1")
  )
  y <- rbind(
    seq(-0.4, 0.6, length.out = fit$n_units),
    c(0, 1, 2, 3, 1, 2, 4, 3)
  )
  dimnames(y) <- list(fit$trait_names, fit$unit_names)
  shared_sigma <- fit$loadings %*% t(fit$loadings)
  dimnames(shared_sigma) <- list(fit$trait_names, fit$trait_names)
  retained_sigma <- shared_sigma
  diag(retained_sigma) <- diag(retained_sigma) + c(1.1, 0.35)
  dimnames(retained_sigma) <- dimnames(shared_sigma)
  fit$Sigma <- retained_sigma
  fit$correlation <- stats::cov2cor(retained_sigma)
  fit$bridge_input <- list(
    y = y,
    family = fit$families,
    num.lv = 1L,
    N = NULL,
    X = NULL,
    mask = NULL,
    units_are_rows = FALSE,
    setup_args = list()
  )

  eta <- matrix(fit$alpha, nrow = fit$n_traits, ncol = fit$n_units) +
    fit$loadings %*% t(fit$scores)
  dimnames(eta) <- dimnames(y)
  mu <- eta
  mu[2L, ] <- exp(eta[2L, ])

  expect_equal(fitted(fit, type = "link"), eta)
  expect_equal(fitted(fit), mu)
  expect_equal(predict(fit, type = "response")$est, as.vector(mu))

  res <- y - mu
  expect_equal(residuals(fit, type = "response"), res)
  var <- mu
  var[1L, ] <- fit$dispersion[[1L]]^2
  expect_equal(residuals(fit, type = "pearson"), res / sqrt(var))

  sim <- simulate(fit, nsim = 2L, seed = 84L)
  expect_equal(dim(sim), c(length(y), 2L))
  expect_true(all(is.finite(sim)))

  sigma_unit <- suppressMessages(extract_Sigma(
    fit,
    level = "unit",
    link_residual = "none"
  ))
  expect_equal(dim(sigma_unit$Sigma), c(2L, 2L))
  expect_equal(sigma_unit$Sigma, shared_sigma, tolerance = 1e-8)
  sigma_auto <- suppressMessages(extract_Sigma(fit))
  expected_auto_sigma <- retained_sigma
  diag(expected_auto_sigma)[fit$families %in% c("gaussian", "lognormal")] <-
    diag(shared_sigma)[fit$families %in% c("gaussian", "lognormal")]
  auto_delta <- sigma_auto$Sigma - sigma_unit$Sigma
  expect_equal(sigma_auto$Sigma, expected_auto_sigma, tolerance = 1e-8)
  expect_equal(
    auto_delta[row(auto_delta) != col(auto_delta)],
    rep(0, 2L),
    tolerance = 1e-8
  )
  expect_equal(unname(diag(auto_delta)), c(0, 0.35), tolerance = 1e-8)
  ord <- extract_ordination(fit)
  expect_equal(dim(ord$loadings), c(2L, 1L))
})

test_that("confint recomputes from retained Julia bridge input", {
  y <- matrix(
    c(1, 2, 3, 4, 2, 3, 4, 5),
    nrow = 2L,
    dimnames = list(c("sp1", "sp2"), paste0("site", 1:4))
  )
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  fit$engine <- "julia"
  fit$ci_method <- NULL
  fit$ci_level <- NULL
  fit$ci_param_names <- NULL
  fit$ci_estimate <- NULL
  fit$ci_lower <- NULL
  fit$ci_upper <- NULL
  fit$ci_note <- NULL
  fit$bridge_input <- list(
    y = y,
    family = "poisson",
    num.lv = 1L,
    N = NULL,
    X = NULL,
    mask = NULL,
    units_are_rows = FALSE,
    setup_args = list(jl_path = "/tmp/GLLVModels.jl")
  )

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      mask,
      units_are_rows,
      ci_method,
      ci_level,
      ci_nboot,
      ci_seed,
      jl_path
    ) {
      expect_equal(y, fit$bridge_input$y)
      expect_equal(family, "poisson")
      expect_equal(num.lv, 1L)
      expect_null(N)
      expect_null(X)
      expect_null(mask)
      expect_false(units_are_rows)
      expect_equal(ci_method, "profile")
      expect_equal(ci_level, 0.9)
      expect_equal(ci_nboot, 7L)
      expect_equal(ci_seed, 123L)
      expect_equal(jl_path, "/tmp/GLLVModels.jl")
      out <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
      out$engine <- "julia"
      out$ci_method <- ci_method
      out$ci_level <- ci_level
      out
    }
  )

  ci <- confint(
    fit,
    method = "profile",
    level = 0.9,
    ci_nboot = 7L,
    ci_seed = 123L
  )
  expect_equal(attr(ci, "ci_method"), "profile")
  expect_equal(colnames(ci), c("5.0 %", "95.0 %"))
})

test_that("gllvm_julia_fit keeps unsupported CI rows explicit before Julia setup", {
  y <- matrix(c(1, 2, 3, 4, 2, 3, 4, 5), nrow = 2L)
  X_lv <- matrix(seq(-1, 1, length.out = ncol(y) * 2L), ncol = 2L)
  expect_error(
    gllvm_julia_fit(y, family = ordinal_probit(), ci_method = "wald"),
    "GJL-GATE-ORDINAL-CI"
  )
  expect_error(
    gllvm_julia_fit(
      y,
      family = list("gaussian", "poisson"),
      ci_method = "wald"
    ),
    "GJL-GATE-MIXED-CI"
  )
  expect_error(
    gllvm_julia_fit(
      y,
      family = nbinom1(),
      X = array(1, dim = c(2L, 4L, 1L)),
      ci_method = "wald"
    ),
    "GJL-GATE-X-CI"
  )
  expect_error(
    gllvm_julia_fit(
      y,
      family = poisson(),
      X = array(1, dim = c(2L, 4L, 1L)),
      mask = matrix(TRUE, nrow = 2L, ncol = 4L),
      ci_method = "wald"
    ),
    "GJL-GATE-MASK-X-CI"
  )
  expect_error(
    gllvm_julia_fit(y, family = nbinom1(), X_lv = X_lv),
    "GJL-GATE-XLV-FAMILY"
  )
  expect_error(
    gllvm_julia_fit(y, family = gaussian(), X_lv = X_lv, ci_method = "profile"),
    "GJL-GATE-XLV-CI"
  )
  expect_error(
    gllvm_julia_fit(
      y,
      family = gaussian(),
      X_lv = X_lv,
      ci_method = "bootstrap"
    ),
    "GJL-GATE-XLV-CI"
  )
  expect_error(
    gllvm_julia_fit(
      y,
      family = gaussian(),
      X = array(1, dim = c(2L, 4L, 1L)),
      X_lv = X_lv
    ),
    "GJL-GATE-X-XLV"
  )
  expect_error(
    gllvm_julia_fit(
      y,
      family = gaussian(),
      X_lv = X_lv,
      mask = matrix(TRUE, nrow = 2L, ncol = 4L)
    ),
    "GJL-GATE-MASK-XLV"
  )
  expect_error(
    gllvm_julia_fit(
      y,
      family = gaussian(),
      X_lv = matrix(1, nrow = ncol(y) - 1L, ncol = 1L)
    ),
    "n_units x n_predictors"
  )
})

test_that("gllvmTMB fit-time Julia CI controls route through the bridge", {
  ## The auto-Psi note is once-per-session (.frequency = "once"); an earlier
  ## engine = "julia" test file in the same R session may already have used it up.
  rlang::reset_warning_verbosity("gllvmTMB-julia-auto-psi-dropped")
  df <- make_long()
  seen <- new.env(parent = emptyenv())

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      mask,
      ci_method,
      ci_level,
      ci_nboot,
      ci_seed,
      ...
    ) {
      seen$y_dim <- dim(y)
      seen$family <- family
      seen$num.lv <- num.lv
      seen$N <- N
      seen$X <- X
      seen$mask <- mask
      seen$ci_method <- ci_method
      seen$ci_level <- ci_level
      seen$ci_nboot <- ci_nboot
      seen$ci_seed <- ci_seed

      out <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
      out$engine <- "julia"
      out$ci_method <- ci_method
      out$ci_level <- ci_level
      out
    }
  )

  expect_warning(
    fit <- gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = poisson(),
      engine = "julia",
      ci_method = "profile",
      ci_level = 0.8,
      ci_nboot = 9L,
      ci_seed = 88L
    ),
    "does not support the trait-specific Psi"
  )

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(seen$y_dim, c(3L, 10L))
  expect_s3_class(seen$family, "family")
  expect_equal(seen$num.lv, 1L)
  expect_null(seen$N)
  expect_null(seen$X)
  expect_null(seen$mask)
  expect_equal(seen$ci_method, "profile")
  expect_equal(seen$ci_level, 0.8)
  expect_equal(seen$ci_nboot, 9L)
  expect_equal(seen$ci_seed, 88L)
  expect_equal(fit$ci_method, "profile")
  expect_equal(fit$ci_level, 0.8)
})

test_that("gllvmTMB fit-time Julia CI controls preserve response masks", {
  df <- make_long()
  df <- df[-1L, , drop = FALSE]
  seen <- new.env(parent = emptyenv())

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      mask,
      ci_method,
      ci_level,
      ci_nboot,
      ci_seed,
      ...
    ) {
      seen$mask <- mask
      seen$ci_method <- ci_method
      seen$ci_level <- ci_level

      out <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
      out$engine <- "julia"
      out$ci_method <- ci_method
      out$ci_level <- ci_level
      out$missing_response <- TRUE
      out$response_mask <- mask
      out
    }
  )

  fit <- gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = df,
    trait = "trait",
    unit = "unit",
    family = poisson(),
    engine = "julia",
    ci_method = "wald",
    ci_level = 0.9
  )

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(seen$ci_method, "wald")
  expect_equal(seen$ci_level, 0.9)
  expect_true(is.matrix(seen$mask))
  expect_true(any(!seen$mask))
  expect_true(isTRUE(fit$missing_response))
})

test_that("gllvmTMB fit-time Julia CI controls preserve fixed-effect X", {
  df <- make_long()
  df$x <- rep(seq(-0.7, 0.7, length.out = 10L), each = 3L)
  seen <- new.env(parent = emptyenv())

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      mask,
      ci_method,
      ci_level,
      ci_nboot,
      ci_seed,
      ...
    ) {
      seen$X <- X
      seen$mask <- mask
      seen$ci_method <- ci_method
      seen$ci_level <- ci_level

      out <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
      out$engine <- "julia"
      out$model <- "poisson_x_rr"
      out$gamma <- c(x = 0.15)
      out$beta_cov <- out$alpha
      out$ci_method <- ci_method
      out$ci_level <- ci_level
      out
    }
  )

  fit <- gllvmTMB(
    value ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
    data = df,
    trait = "trait",
    unit = "unit",
    family = poisson(),
    engine = "julia",
    ci_method = "wald",
    ci_level = 0.9
  )

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(seen$ci_method, "wald")
  expect_equal(seen$ci_level, 0.9)
  expect_equal(dim(seen$X), c(3L, 10L, 1L))
  expect_equal(dimnames(seen$X)[[3L]], "x")
  expect_null(seen$mask)
  expect_named(fit$gamma, "x")
})

test_that("gllvmTMB passes Xcoef_fixed masks to Julia fixed-effect X rows", {
  df <- make_long()
  df$x <- rep(seq(-0.7, 0.7, length.out = 10L), each = 3L)
  seen <- new.env(parent = emptyenv())

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      coef_fixed,
      mask,
      ci_method,
      ci_level,
      ci_nboot,
      ci_seed,
      ...
    ) {
      seen$X_names <- dimnames(X)[[3L]]
      seen$coef_fixed <- coef_fixed
      seen$mask <- mask

      out <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
      out$engine <- "julia"
      out$model <- "poisson_x_rr"
      out$gamma <- stats::setNames(c(0.15, 0, -0.2), seen$X_names)
      out$gamma_status <- stats::setNames(
        c("estimated", "fixed", "estimated"),
        seen$X_names
      )
      out$beta_cov <- out$alpha
      out
    }
  )

  fit <- gllvmTMB(
    value ~ 0 + trait + (0 + trait):x + latent(0 + trait | unit, d = 1),
    data = df,
    trait = "trait",
    unit = "unit",
    family = poisson(),
    engine = "julia",
    Xcoef_fixed = c("traitt2:x" = 0)
  )

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(seen$X_names, c("traitt1:x", "traitt2:x", "traitt3:x"))
  expect_equal(seen$coef_fixed, c(FALSE, TRUE, FALSE))
  expect_null(seen$mask)
  expect_equal(fit$X_fix_names, seen$X_names)
  expect_equal(fit$Xcoef_fixed$status, c("estimated", "fixed", "estimated"))
  expect_equal(unname(coef(fit)$gamma["traitt2:x"]), 0)
  expect_equal(unname(coef(fit)$gamma_status["traitt2:x"]), "fixed")
})

test_that("gllvmTMB fit-time CI controls keep unsupported rows explicit", {
  df <- make_long()
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  expect_error(
    gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = poisson(),
      engine = "tmb",
      ci_method = "wald"
    ),
    "fit-time controls only"
  )
  expect_error(
    gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = poisson(),
      engine = "tmb",
      ci_level = 0.8
    ),
    "fit-time controls only"
  )
  expect_error(
    gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = ordinal_probit(),
      engine = "julia",
      ci_method = "wald"
    ),
    "per-trait ordinal"
  )
})

test_that("gllvmTMB routes Gaussian latent-score X_lv through the Julia bridge", {
  df <- make_long()
  df$x <- rep(seq(-1, 1, length.out = 10L), times = 3L)
  seen <- new.env(parent = emptyenv())

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      X_lv,
      mask,
      ci_method,
      ci_level,
      ci_nboot,
      ci_seed,
      ...
    ) {
      seen$y <- y
      seen$family <- family
      seen$num.lv <- num.lv
      seen$N <- N
      seen$X <- X
      seen$X_lv <- X_lv
      seen$mask <- mask
      seen$ci_method <- ci_method

      out <- .gllvm_julia_normalise_result(fake_lv_predictor_julia_fit())
      out$engine <- "julia"
      out
    }
  )

  fit <- gllvmTMB(
    value ~ 0 +
      trait +
      latent(0 + trait | unit, d = 2, unique = FALSE, lv = ~x),
    data = df,
    trait = "trait",
    unit = "unit",
    family = gaussian(),
    engine = "julia"
  )

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(seen$num.lv, 2L)
  expect_s3_class(seen$family, "family")
  expect_null(seen$N)
  expect_null(seen$X)
  expect_null(seen$mask)
  expect_equal(seen$ci_method, "none")
  expect_equal(dim(seen$X_lv), c(10L, 1L))
  expect_equal(colnames(seen$X_lv), "x")
  expect_equal(rownames(seen$X_lv), levels(df$unit))
  expect_equal(as.numeric(seen$X_lv[, "x"]), seq(-1, 1, length.out = 10L))
  expect_true(isTRUE(fit$use$lv_B))
  expect_equal(fit$lv$engine, "julia")
  expect_equal(fit$lv$X_lv_B_names, "x")

  trait_effects <- extract_lv_effects(fit, type = "trait_effect")
  expect_equal(
    unique(trait_effects$uncertainty_status),
    "julia_bridge_point_estimate_only_no_ci_validation"
  )
  expect_equal(
    extract_ordination(fit, component = "mean")$scores,
    fit$scores_mean
  )
})

test_that("gllvmTMB routes binary latent-score X_lv with standard links", {
  df <- make_long(n_unit = 8L)
  df$x <- rep(seq(-1, 1, length.out = 8L), times = 3L)
  df$value <- rep(c(0, 1, 1, 0, 1, 0, 1, 1), times = 3L)
  f <- value ~ 0 +
    trait +
    latent(0 + trait | unit, d = 1, unique = FALSE, lv = ~x)
  seen <- list()

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      X_lv,
      mask,
      ci_method,
      ...
    ) {
      key <- .gllvm_julia_family(family)
      seen[[length(seen) + 1L]] <<- list(
        family = key,
        num.lv = num.lv,
        N = N,
        X = X,
        X_lv = X_lv,
        mask = mask,
        ci_method = ci_method
      )
      out <- .gllvm_julia_normalise_result(fake_lv_predictor_julia_fit())
      out$family <- key
      out$engine <- "julia"
      out
    }
  )

  link_cases <- c(
    logit = "binomial",
    probit = "binomial_probit",
    cloglog = "binomial_cloglog"
  )
  for (link in names(link_cases)) {
    expect_s3_class(
      gllvmTMB(
        f,
        data = df,
        trait = "trait",
        unit = "unit",
        family = binomial(link = link),
        engine = "julia"
      ),
      "gllvmTMB_julia"
    )
  }

  expect_equal(vapply(seen, `[[`, character(1), "family"), unname(link_cases))
  expect_equal(vapply(seen, `[[`, integer(1), "num.lv"), rep(1L, 3L))
  for (call in seen) {
    expect_identical(call$N, 1L)
    expect_null(call$X)
    expect_null(call$mask)
    expect_equal(call$ci_method, "none")
    expect_equal(dim(call$X_lv), c(8L, 1L))
    expect_equal(colnames(call$X_lv), "x")
    expect_equal(rownames(call$X_lv), levels(df$unit))
    expect_equal(as.numeric(call$X_lv[, "x"]), seq(-1, 1, length.out = 8L))
  }
})

test_that("gllvmTMB routes Poisson latent-score X_lv through the Julia bridge", {
  df <- make_long(n_unit = 8L)
  df$x <- rep(seq(-1, 1, length.out = 8L), times = 3L)
  df$value <- rep(c(2, 0, 3, 1, 4, 0, 2, 5), times = 3L)
  f <- value ~ 0 +
    trait +
    latent(0 + trait | unit, d = 1, unique = FALSE, lv = ~x)
  seen <- list()

  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(
      y,
      family,
      num.lv,
      N,
      X,
      X_lv,
      mask,
      ci_method,
      ...
    ) {
      key <- .gllvm_julia_family(family)
      seen[[length(seen) + 1L]] <<- list(
        family = key,
        num.lv = num.lv,
        N = N,
        X = X,
        X_lv = X_lv,
        mask = mask,
        ci_method = ci_method
      )
      out <- .gllvm_julia_normalise_result(fake_lv_predictor_julia_fit())
      out$family <- key
      out$engine <- "julia"
      out
    }
  )

  expect_s3_class(
    gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = poisson(),
      engine = "julia"
    ),
    "gllvmTMB_julia"
  )

  expect_equal(length(seen), 1L)
  call <- seen[[1L]]
  expect_equal(call$family, "poisson")
  expect_equal(call$num.lv, 1L)
  expect_null(call$X)
  expect_null(call$mask)
  expect_equal(call$ci_method, "none")
  expect_equal(dim(call$X_lv), c(8L, 1L))
  expect_equal(colnames(call$X_lv), "x")
  expect_equal(rownames(call$X_lv), levels(df$unit))
  expect_equal(as.numeric(call$X_lv[, "x"]), seq(-1, 1, length.out = 8L))
})

test_that("gllvmTMB routes NB2/Gamma/Beta latent-score X_lv through the Julia bridge", {
  skip_if_not_installed("glmmTMB") # cases list builds glmmTMB::beta_family() eagerly
  cases <- list(
    list(
      family = nbinom2(),
      key = "negbinomial",
      value = c(2, 1, 3, 1, 4, 1, 2, 5)
    ),
    list(
      family = Gamma(link = "log"),
      key = "gamma",
      value = c(0.5, 1.2, 0.8, 2.1, 0.9, 1.5, 0.7, 1.1)
    ),
    list(
      family = glmmTMB::beta_family(),
      key = "beta",
      value = c(0.2, 0.5, 0.3, 0.7, 0.4, 0.6, 0.25, 0.55)
    )
  )
  f <- value ~ 0 +
    trait +
    latent(0 + trait | unit, d = 1, unique = FALSE, lv = ~x)

  for (case in cases) {
    df <- make_long(n_unit = 8L)
    df$x <- rep(seq(-1, 1, length.out = 8L), times = 3L)
    df$value <- rep(case$value, times = 3L)
    seen <- list()
    testthat::local_mocked_bindings(
      gllvm_julia_fit = function(
        y,
        family,
        num.lv,
        N,
        X,
        X_lv,
        mask,
        ci_method,
        ...
      ) {
        key <- .gllvm_julia_family(family)
        seen[[length(seen) + 1L]] <<- list(
          family = key,
          X = X,
          X_lv = X_lv,
          mask = mask,
          ci_method = ci_method
        )
        out <- .gllvm_julia_normalise_result(fake_lv_predictor_julia_fit())
        out$family <- key
        out$engine <- "julia"
        out
      }
    )
    expect_s3_class(
      gllvmTMB(
        f,
        data = df,
        trait = "trait",
        unit = "unit",
        family = case$family,
        engine = "julia"
      ),
      "gllvmTMB_julia"
    )
    expect_equal(length(seen), 1L)
    expect_equal(seen[[1L]]$family, case$key)
    expect_null(seen[[1L]]$X)
    expect_null(seen[[1L]]$mask)
    expect_equal(seen[[1L]]$ci_method, "none")
    expect_equal(dim(seen[[1L]]$X_lv), c(8L, 1L))
    expect_equal(colnames(seen[[1L]]$X_lv), "x")
  }
})

test_that("gllvmTMB keeps unsupported Julia X_lv bridge rows explicit", {
  df <- make_long()
  df$x <- rep(seq(-1, 1, length.out = 10L), times = 3L)
  df$z <- rep(seq(1, -1, length.out = 10L), times = 3L)
  f <- value ~ 0 +
    trait +
    latent(0 + trait | unit, d = 1, unique = FALSE, lv = ~x)

  expect_error(
    gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = nbinom1(),
      engine = "julia"
    ),
    "GJL-GATE-XLV-FAMILY"
  )
  expect_error(
    gllvmTMB(
      f,
      data = df[-1L, , drop = FALSE],
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      engine = "julia"
    ),
    "GJL-GATE-MASK-XLV"
  )
  expect_error(
    gllvmTMB(
      value ~ 0 +
        trait +
        z +
        latent(0 + trait | unit, d = 1, unique = FALSE, lv = ~x),
      data = df,
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      engine = "julia"
    ),
    "GJL-GATE-X-XLV"
  )
  expect_error(
    gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      engine = "julia",
      ci_method = "profile"
    ),
    "GJL-GATE-XLV-CI"
  )
  expect_error(
    gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      engine = "julia",
      ci_method = "bootstrap"
    ),
    "GJL-GATE-XLV-CI"
  )
})

# --- capability guards (pure-R: fire before any Julia dependency) -----------

test_that("engine = 'julia' rejects non reduced-rank covariance terms", {
  df <- make_long()
  expect_error(
    gllvmTMB(
      value ~ 0 +
        trait +
        latent(0 + trait | unit, d = 2) +
        unique(0 + trait | unit),
      data = df,
      trait = "trait",
      unit = "unit",
      engine = "julia"
    ),
    "GJL-GATE-STRUCTURED-TERMS"
  )
  expect_error(
    gllvmTMB(
      value ~ 0 +
        trait +
        latent(0 + trait | unit, d = 1) +
        latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      engine = "julia"
    ),
    "GJL-GATE-MULTI-RR"
  )
})

test_that("engine = 'julia' marshals cbind(successes, failures) to Y + N", {
  ## Deterministic 2-trait x 3-unit design so the pivoted successes (Y) and
  ## trials (N) matrices are checkable by hand. cbind marshaling is pure-R up
  ## to the gllvm_julia_fit() call, which we mock to capture its inputs.
  df <- expand.grid(
    unit = factor(1:3),
    trait = factor(c("t1", "t2")),
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  df$trait <- factor(df$trait, levels = c("t1", "t2"))
  df$succ <- c(1, 2, 3, 0, 4, 5) # ordered by (unit, trait): t1 units 1:3, t2 units 1:3
  df$fail <- c(4, 3, 2, 6, 1, 0)
  trials <- df$succ + df$fail

  expected_Y <- matrix(
    NA_real_,
    2L,
    3L,
    dimnames = list(c("t1", "t2"), c("1", "2", "3"))
  )
  expected_N <- matrix(
    1,
    2L,
    3L,
    dimnames = list(c("t1", "t2"), c("1", "2", "3"))
  )
  ti <- as.integer(df$trait)
  ui <- as.integer(df$unit)
  expected_Y[cbind(ti, ui)] <- df$succ
  expected_N[cbind(ti, ui)] <- trials

  captured <- new.env(parent = emptyenv())
  testthat::local_mocked_bindings(
    gllvm_julia_fit = function(y, family, num.lv, N, X, mask, ...) {
      captured$y <- y
      captured$N <- N
      captured$family <- family
      out <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
      out$engine <- "julia"
      out
    }
  )

  expect_no_error(
    gllvmTMB(
      cbind(succ, fail) ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = binomial(),
      engine = "julia"
    )
  )

  ## successes pivot to Y, total trials pivot to N (no per-row weights involved).
  expect_equal(dim(captured$y), c(2L, 3L))
  expect_equal(captured$y[cbind(ti, ui)], df$succ)
  expect_true(is.matrix(captured$N))
  expect_equal(dim(captured$N), c(2L, 3L))
  expect_equal(captured$N[cbind(ti, ui)], trials)
  expect_equal(unname(captured$N), unname(expected_N))
})

test_that("engine = 'julia' rejects two-column responses for non-binomial families", {
  df <- expand.grid(
    unit = factor(1:3),
    trait = factor(c("t1", "t2")),
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  df$trait <- factor(df$trait, levels = c("t1", "t2"))
  df$a <- c(1, 2, 3, 0, 4, 5)
  df$b <- c(4, 3, 2, 6, 1, 0)
  expect_error(
    gllvmTMB(
      cbind(a, b) ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = poisson(),
      engine = "julia"
    ),
    "GJL-GATE-FAMILY"
  )
})

test_that("engine = 'julia' keeps unsupported response-mask rows explicit", {
  df <- make_long()
  df <- df[-1L, , drop = FALSE] # drop one (trait, unit) cell -> unbalanced
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 2),
      data = df,
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      engine = "julia"
    ),
    "response masks.*gaussian"
  )

  df$x <- stats::rnorm(nrow(df))
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + x + latent(0 + trait | unit, d = 2),
      data = df,
      trait = "trait",
      unit = "unit",
      family = poisson(),
      engine = "julia"
    ),
    "GJL-GATE-MASK-X"
  )
})

test_that("engine = 'julia' keeps unsupported fixed-effect X rows explicit", {
  df <- make_long()
  df$x <- stats::rnorm(nrow(df))

  expect_error(
    gllvmTMB(
      value ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = nbinom1(),
      engine = "julia"
    ),
    "GJL-GATE-X-FAMILY"
  )
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = ordinal_probit(),
      engine = "julia"
    ),
    "GJL-GATE-X-FAMILY"
  )
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = binomial(link = "probit"),
      engine = "julia"
    ),
    "GJL-GATE-X-FAMILY"
  )
  expect_error(
    gllvmTMB(
      value ~ trait + x + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = poisson(),
      engine = "julia"
    ),
    "GJL-GATE-X-DESIGN"
  )
})

test_that("fixed-effect X for nb1 and ordinal is opt-in via control$julia_bridge (#488 steps 2-3)", {
  expect_true("nb1" %in% .GLLVM_JULIA_X_FAMILIES)
  expect_true(all(c("ordinal", "ordinal_probit") %in% .GLLVM_JULIA_X_FAMILIES))
  caps_off <- gllvm_julia_capabilities()
  expect_false(caps_off$fixed_effect_X[caps_off$family == "nb1"])
  expect_false(any(
    caps_off$fixed_effect_X[caps_off$family %in% c("ordinal", "ordinal_probit")]
  ))
  caps_on <- gllvm_julia_capabilities(julia_bridge = TRUE)
  expect_true(caps_on$fixed_effect_X[caps_on$family == "nb1"])
  expect_false(caps_on$ci_x_wald[caps_on$family == "nb1"])
  expect_true(all(
    caps_on$fixed_effect_X[caps_on$family %in% c("ordinal", "ordinal_probit")]
  ))
  expect_false(any(
    caps_on$ci_x_wald[caps_on$family %in% c("ordinal", "ordinal_probit")]
  ))
  expect_false(caps_on$fixed_effect_X[caps_on$family == "binomial_probit"])
  expect_false(caps_on$fixed_effect_X[caps_on$family == "binomial_cloglog"])

  ## The notes column agrees with fixed_effect_X in both ledgers.
  for (caps in list(caps_off, caps_on)) {
    one_family <- caps$family != .GLLVM_JULIA_MIXED_FAMILY
    expect_identical(
      grepl("fixed-effect X point fits are routed", caps$notes)[one_family],
      caps$fixed_effect_X[one_family]
    )
    expect_identical(
      grepl("fixed-effect X remains gated", caps$notes)[one_family],
      !caps$fixed_effect_X[one_family]
    )
  }
  expect_match(
    caps_on$notes[caps_on$family == "nb1"],
    "; X-row CI and native parity promotion are follow-ups"
  )
})

test_that("engine = 'julia' ordinal_probit with fixed-effect X matches native TMB (#488 step 3)", {
  skip_if_no_julia()
  ctrl <- gllvmTMBcontrol(julia_bridge = TRUE)
  p <- 5L
  n <- 200L
  set.seed(11)
  z <- stats::rnorm(n)
  x <- stats::rnorm(n)
  lam <- c(0.8, -0.6, 0.5, 0.9, -0.4)
  b <- c(0.4, -0.3, 0.2, 0.5, 0)
  eta <- outer(x, b) + outer(z, lam) * 0.7 +
    matrix(c(0, 0.3, -0.2, 0.1, 0), n, p, byrow = TRUE)
  lat <- eta + matrix(stats::rnorm(n * p), n, p)
  y <- 1L + (lat > -0.5) + (lat > 0.5)
  df <- data.frame(
    unit = factor(rep(seq_len(n), p)),
    trait = factor(rep(paste0("t", seq_len(p)), each = n)),
    x = rep(x, p),
    value = as.vector(y)
  )
  f <- value ~ 0 + trait + x + latent(0 + trait | unit, d = 1, unique = FALSE)
  args <- list(
    data = df, trait = "trait", unit = "unit",
    family = ordinal_probit(), control = ctrl
  )
  fit_jl <- suppressMessages(do.call(gllvmTMB, c(list(f), args, engine = "julia")))
  fit_tmb <- suppressMessages(do.call(gllvmTMB, c(list(f), args, engine = "tmb")))
  ## Twin evidence (seed 11): logLik -1045.794 vs -1045.794, slope 0.13740 vs
  ## 0.13740, Sigma max abs diff 1.7e-5. Both fits must pass the converged
  ## rule before they are compared.
  expect_true(isTRUE(fit_jl$converged))
  expect_identical(as.integer(fit_tmb$opt$convergence), 0L)
  expect_true(isTRUE(fit_tmb$fit_health$pd_hessian))
  expect_equal(as.numeric(logLik(fit_jl)), as.numeric(logLik(fit_tmb)), tolerance = 1e-3, scale = 1)
  expect_equal(
    unname(stats::coef(fit_jl)$gamma),
    unname(stats::coef(fit_tmb)["x"]),
    tolerance = 1e-3,
    scale = 1
  )
  S_jl <- suppressMessages(extract_Sigma(fit_jl, level = "unit", part = "shared"))$Sigma
  S_tmb <- suppressMessages(extract_Sigma(fit_tmb, level = "unit", part = "shared"))$Sigma
  expect_equal(unname(S_jl), unname(S_tmb), tolerance = 1e-3, scale = 1)
})

test_that("engine = 'julia' nb1 with fixed-effect X matches native TMB (#488 step 2, opt-in)", {
  skip_if_no_julia()
  ctrl <- gllvmTMBcontrol(julia_bridge = TRUE)
  p <- 5L
  n <- 200L
  set.seed(21)
  z <- stats::rnorm(n)
  x <- stats::rnorm(n)
  lam <- c(0.6, -0.5, 0.4, 0.7, -0.3)
  b <- c(0.3, -0.2, 0.2, 0.4, 0)
  mu <- exp(1 + outer(x, b) + outer(z, lam) * 0.6)
  phi <- 1.5
  y <- matrix(stats::rnbinom(n * p, mu = mu, size = mu / phi), n, p)
  df <- data.frame(
    unit = factor(rep(seq_len(n), p)),
    trait = factor(rep(paste0("t", seq_len(p)), each = n)),
    x = rep(x, p),
    value = as.vector(y)
  )
  f <- value ~ 0 + trait + x + latent(0 + trait | unit, d = 1, unique = FALSE)
  args <- list(
    data = df, trait = "trait", unit = "unit",
    family = nbinom1(), control = ctrl
  )
  fit_jl <- suppressMessages(do.call(gllvmTMB, c(list(f), args, engine = "julia")))
  fit_tmb <- suppressMessages(do.call(gllvmTMB, c(list(f), args, engine = "tmb")))
  expect_true(isTRUE(fit_jl$converged))
  expect_identical(as.integer(fit_tmb$opt$convergence), 0L)
  expect_true(isTRUE(fit_tmb$fit_health$pd_hessian))
  expect_equal(as.numeric(logLik(fit_jl)), as.numeric(logLik(fit_tmb)), tolerance = 1e-3, scale = 1)
  expect_equal(
    unname(stats::coef(fit_jl)$gamma),
    unname(stats::coef(fit_tmb)["x"]),
    tolerance = 1e-2,
    scale = 1
  )
})

test_that("control$julia_bridge is a validated flag, default FALSE, and opt-in does not widen other X families (#488 steps 2-3)", {
  expect_false(gllvmTMBcontrol()$julia_bridge)
  expect_true(gllvmTMBcontrol(julia_bridge = TRUE)$julia_bridge)
  expect_true(gllvmTMBcontrol(julia_bridge = 1)$julia_bridge)
  expect_error(gllvmTMBcontrol(julia_bridge = "yes"), "julia_bridge")
  expect_error(gllvmTMBcontrol(julia_bridge = NA), "julia_bridge")
  ## `julia_bridge` is appended after every pre-existing argument, so it cannot
  ## shift an argument that a caller passes by position.
  nm <- names(formals(gllvmTMBcontrol))
  pos <- match("julia_bridge", nm)
  expect_gt(pos, match("va_polish", nm))
  expect_identical(
    nm[match("allow_nongaussian_reml", nm) + 1L],
    "loading_ridge"
  )
  expect_identical(nm[pos + 1L], "...")

  ## Default: the X-family refusal message does not list the opt-in families.
  default_set <- .gllvm_julia_x_families_admitted(FALSE)
  expect_false(any(c("nb1", "ordinal", "ordinal_probit") %in% default_set))
  expect_identical(
    .gllvm_julia_x_families_admitted(TRUE),
    .GLLVM_JULIA_X_FAMILIES
  )

  ## Opt-in still refuses binomial probit/cloglog + X before Julia is started.
  df <- make_long()
  df$x <- stats::rnorm(nrow(df))
  ctrl <- gllvmTMBcontrol(julia_bridge = TRUE)
  for (fam in list(binomial(link = "probit"), binomial(link = "cloglog"))) {
    expect_error(
      gllvmTMB(
        value ~ 0 + trait + x + latent(0 + trait | unit, d = 1),
        data = df,
        trait = "trait",
        unit = "unit",
        family = fam,
        control = ctrl,
        engine = "julia"
      ),
      "GJL-GATE-X-FAMILY"
    )
  }
})


test_that("engine argument is validated by match.arg", {
  df <- make_long()
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 2),
      data = df,
      trait = "trait",
      unit = "unit",
      engine = "nope"
    ),
    "should be one of"
  )
})

# --- numerical round-trip (gated behind a live JuliaCall + GLLVModels.jl) ----

test_that("live GLLVModels.jl bridge capabilities drift only through registered gates", {
  skip_if_no_julia()
  gllvm_julia_setup()
  engine_caps <- JuliaCall::julia_eval("GLLVModels.bridge_capabilities()")
  drift <- .gllvm_julia_capability_drift(julia_caps = engine_caps)
  ## Every divergence between the conservative R bridge ledger and
  ## GLLVModels.bridge_capabilities() must be an explicitly registered
  ## julia_broader_than_r gate (no unregistered drift, and R never overclaims).
  expect_false(any(drift$status == "unregistered"))
  expect_true(all(drift$status == "gated"))
  expect_true(all(drift$direction == "julia_broader_than_r"))
  expect_false(anyNA(drift$gate_id))
  expect_false(anyNA(drift$issue))
  expect_false(anyNA(drift$reason))
  expect_false("cbind_binomial" %in% drift$capability)
})

test_that("engine = 'julia' cbind(successes, failures) matches a direct trials-matrix fit", {
  skip_if_no_julia()

  ## Deterministic 3-trait x 6-unit binomial design. succ = successes,
  ## trials = total Bernoulli draws; fail = trials - succ. Routing the
  ## cbind(succ, fail) long formula must reproduce a direct gllvm_julia_fit()
  ## that receives successes in `y` and trials in `N`.
  traits <- c("sp1", "sp2", "sp3")
  units <- paste0("site", 1:6)
  succ <- matrix(
    c(
      2,
      5,
      3,
      6,
      1,
      4,
      7,
      2,
      8,
      3,
      6,
      5,
      1,
      4,
      2,
      7,
      3,
      6
    ),
    nrow = 3L,
    byrow = TRUE,
    dimnames = list(traits, units)
  )
  trials <- matrix(
    c(
      8,
      9,
      7,
      10,
      6,
      9,
      10,
      8,
      11,
      9,
      10,
      8,
      7,
      9,
      8,
      11,
      7,
      10
    ),
    nrow = 3L,
    byrow = TRUE,
    dimnames = list(traits, units)
  )
  stopifnot(all(succ <= trials), all(trials >= 1))

  direct <- gllvm_julia_fit(
    succ,
    N = trials,
    family = "binomial",
    num.lv = 1L
  )

  df <- julia_bridge_matrix_to_long(succ)
  names(df)[names(df) == "value"] <- "succ"
  fail_long <- julia_bridge_matrix_to_long(trials - succ)
  df$fail <- fail_long$value[match(
    paste(df$trait, df$unit),
    paste(fail_long$trait, fail_long$unit)
  )]

  routed <- gllvmTMB(
    cbind(succ, fail) ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = df,
    trait = "trait",
    unit = "unit",
    family = binomial(),
    engine = "julia"
  )

  expect_s3_class(routed, "gllvmTMB_julia")
  expect_equal(routed$family, "binomial")
  expect_equal(routed$trait_levels, traits)
  expect_equal(routed$unit_levels, units)
  expect_equal(
    as.numeric(logLik(routed)),
    as.numeric(logLik(direct)),
    tolerance = 1e-6
  )
  expect_equal(
    unname(as.numeric(routed$loadings)),
    unname(as.numeric(direct$loadings)),
    tolerance = 1e-6
  )
  expect_equal(
    unname(as.numeric(routed$alpha)),
    unname(as.numeric(direct$alpha)),
    tolerance = 1e-6
  )
})

test_that("gllvm_julia_fit consumes grouped-dispersion payloads from GLLVModels.jl", {
  skip_if_no_julia()
  cases <- julia_grouped_dispersion_cases()

  for (case in cases) {
    fit <- gllvm_julia_fit(case$Y, family = case$family, num.lv = 1L)
    expect_s3_class(fit, "gllvmTMB_julia")
    expect_equal(fit$family, case$engine_family)
    expect_equal(fit$dispersion_parameter, case$parameter)
    expected_group_id <- case$expected_group_id %||% seq_len(nrow(case$Y))
    expected_group_names <- if (
      identical(expected_group_id, seq_len(nrow(case$Y)))
    ) {
      rownames(case$Y)
    } else {
      paste0("group", seq_along(unique(expected_group_id)))
    }
    expected_df <- nrow(case$Y) +
      nrow(case$Y) +
      length(unique(expected_group_id))
    expect_equal(unname(fit$dispersion_group_id), expected_group_id)
    expect_length(fit$dispersion_group, length(unique(expected_group_id)))
    expect_named(fit$dispersion, rownames(case$Y))
    expect_named(fit$dispersion_group, expected_group_names)
    expect_named(fit$dispersion_public, rownames(case$Y))
    expect_equal(fit$df, expected_df)
    expect_true(all(is.finite(fit$dispersion)))
    expect_true(all(fit$dispersion > 0))
    expect_equal(dim(fit$scores), c(ncol(case$Y), 1L))
    expect_true(all(is.finite(fit$scores)))
    expect_equal(dim(fitted(fit)), dim(case$Y))
    expect_equal(dim(residuals(fit)), dim(case$Y))
    expect_true(all(is.finite(residuals(fit, type = "pearson"))))
    expect_equal(
      unname(fit$dispersion_public),
      unname(case$public(fit$dispersion)),
      tolerance = 1e-12
    )
    fit_ci <- gllvm_julia_fit(
      case$Y,
      family = case$family,
      num.lv = 1L,
      ci_method = "wald"
    )
    expect_equal(fit_ci$ci_method, "wald")
    expect_equal(fit_ci$ci_status, "available")
    expect_gt(length(fit_ci$ci_param_names), 0L)
    expect_true(any(startsWith(
      fit_ci$ci_param_names,
      paste0(case$parameter, "[")
    )))
    ci <- confint(fit_ci)
    expect_equal(attr(ci, "ci_method"), "wald")
    expect_equal(attr(ci, "ci_status"), "available")
    expect_true(any(startsWith(
      rownames(ci),
      paste0(case$parameter, "[")
    )))
    if (!is.null(case$phi)) {
      expect_equal(
        unname(fit$dispersion_gllvm_phi),
        unname(case$phi(fit$dispersion)),
        tolerance = 1e-12
      )
    }
  }
})

test_that("gllvm_julia_fit passes response masks through to GLLVModels.jl", {
  skip_if_no_julia()

  for (case in julia_response_mask_cases()) {
    mask <- matrix(
      TRUE,
      nrow = nrow(case$Y),
      ncol = ncol(case$Y),
      dimnames = dimnames(case$Y)
    )
    mask[1L, 2L] <- FALSE
    mask[2L, 7L] <- FALSE
    y <- case$Y
    y[!mask] <- case$placeholder

    fit <- gllvm_julia_fit(y, family = case$family, num.lv = 1L, mask = mask)
    expect_s3_class(fit, "gllvmTMB_julia")
    expect_equal(fit$family, case$engine_family)
    expect_equal(fit$nobs, sum(mask))
    expect_true(isTRUE(fit$missing_response))
    expect_equal(fit$response_mask, mask)
    expect_true(is.finite(as.numeric(logLik(fit))))
    if (case$engine_family %in% .GLLVM_JULIA_MASK_CI_FAMILIES) {
      fit_ci <- gllvm_julia_fit(
        y,
        family = case$family,
        num.lv = 1L,
        mask = mask,
        ci_method = "wald"
      )
      expect_s3_class(fit_ci, "gllvmTMB_julia")
      expect_equal(fit_ci$ci_method, "wald")
      ci <- confint(fit_ci, method = "stored")
      expect_equal(attr(ci, "ci_method"), "wald")
      expect_equal(attr(ci, "ci_status"), "available")
    }
  }
})

test_that("engine = 'julia' main dispatch routes complete non-Gaussian fixed-effect X rows", {
  skip_if_no_julia()
  f <- value ~ 0 + trait + x + latent(0 + trait | unit, d = 1)

  for (case in julia_fixed_x_cases()) {
    x <- seq(-0.9, 0.9, length.out = ncol(case$Y))
    df <- julia_bridge_matrix_to_long(case$Y)
    df$x <- x[match(as.character(df$unit), colnames(case$Y))]
    X <- julia_bridge_x_array(case$Y, x)

    direct <- gllvm_julia_fit(case$Y, family = case$family, num.lv = 1L, X = X)
    routed <- gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = case$family,
      engine = "julia"
    )

    expect_s3_class(routed, "gllvmTMB_julia")
    expect_equal(routed$family, case$engine_family)
    expect_equal(routed$model, paste0(case$engine_family, "_x_rr"))
    expect_equal(routed$trait_levels, rownames(case$Y))
    expect_equal(routed$unit_levels, colnames(case$Y))
    expect_false(isTRUE(routed$missing_response))
    expect_named(routed$gamma, "x")
    expect_named(routed$beta_cov, rownames(case$Y))
    expect_named(routed$alpha, rownames(case$Y))
    expect_equal(routed$gamma, direct$gamma, tolerance = 1e-8)
    expect_equal(routed$beta_cov, direct$beta_cov, tolerance = 1e-8)
    expect_equal(routed$alpha, direct$alpha, tolerance = 1e-8)
    expect_equal(routed$loadings, direct$loadings, tolerance = 1e-8)
    expect_equal(
      as.numeric(logLik(routed)),
      as.numeric(logLik(direct)),
      tolerance = 1e-8
    )
    expect_true(grepl("fixed-effect covariate fit", routed$note))
    co <- coef(routed)
    expect_named(co$gamma, "x")
    expect_named(co$beta_cov, rownames(case$Y))
    expect_no_error(capture.output(print(summary(routed))))

    direct_ci <- gllvm_julia_fit(
      case$Y,
      family = case$family,
      num.lv = 1L,
      X = X,
      ci_method = "wald"
    )
    expect_equal(direct_ci$ci_method, "wald")
    expect_equal(direct_ci$ci_status, "available")
    expect_true(any(startsWith(direct_ci$ci_param_names, "gamma[")))

    ci <- confint(routed, method = "wald")
    expect_equal(attr(ci, "ci_method"), "wald")
    expect_equal(attr(ci, "ci_status"), "available")
    expect_true(any(startsWith(rownames(ci), "gamma[")))

    if (identical(case$engine_family, "poisson")) {
      routed_ci <- gllvmTMB(
        f,
        data = df,
        trait = "trait",
        unit = "unit",
        family = case$family,
        engine = "julia",
        ci_method = "wald"
      )
      expect_equal(routed_ci$ci_method, "wald")
      expect_equal(routed_ci$ci_status, "available")
      stored_ci <- confint(routed_ci, method = "stored")
      expect_true(any(startsWith(rownames(stored_ci), "gamma[")))
    }
  }
})

test_that("engine = 'julia' main dispatch routes Xcoef_fixed to live GLLVModels.jl", {
  skip_if_no_julia()

  case <- julia_fixed_x_cases()$poisson
  x <- seq(-0.9, 0.9, length.out = ncol(case$Y))
  df <- julia_bridge_matrix_to_long(case$Y)
  df$x <- x[match(as.character(df$unit), colnames(case$Y))]
  X <- julia_bridge_x_array(case$Y, x)

  direct <- gllvm_julia_fit(
    case$Y,
    family = case$family,
    num.lv = 1L,
    X = X,
    coef_fixed = TRUE
  )
  routed <- gllvmTMB(
    value ~ 0 + trait + x + latent(0 + trait | unit, d = 1, unique = FALSE),
    data = df,
    trait = "trait",
    unit = "unit",
    family = case$family,
    engine = "julia",
    Xcoef_fixed = c(x = 0)
  )

  expect_equal(unname(routed$gamma["x"]), 0)
  expect_equal(unname(routed$gamma_status["x"]), "fixed")
  expect_equal(routed$Xcoef_fixed$status, "fixed")
  expect_equal(routed$gamma, direct$gamma, tolerance = 1e-8)
  expect_equal(
    as.numeric(logLik(routed)),
    as.numeric(logLik(direct)),
    tolerance = 1e-8
  )
})

test_that("NB1 grouped likelihood matches the native linear-variance kernel at fixed parameters", {
  skip_if_no_julia()
  gllvm_julia_setup()

  Y <- matrix(
    c(0L, 2L, 4L, 1L, 3L, 5L, 6L, 2L),
    nrow = 2L,
    byrow = TRUE,
    dimnames = list(c("sp1", "sp2"), paste0("site", 1:4))
  )
  storage.mode(Y) <- "integer"
  beta <- log(c(2.5, 5.5))
  lambda <- matrix(0, nrow = 2L, ncol = 1L)
  phi <- c(0.35, 1.10)

  JuliaCall::julia_assign("nb1_Y", Y)
  JuliaCall::julia_assign("nb1_Lambda", lambda)
  JuliaCall::julia_assign("nb1_beta", beta)
  JuliaCall::julia_assign("nb1_phi", phi)
  julia_loglik <- JuliaCall::julia_eval(
    paste0(
      "GLLVModels.nb1_grouped_marginal_loglik_laplace(",
      "nb1_Y, nb1_Lambda, nb1_beta, nb1_phi;",
      " link = GLLVModels.LogLink())"
    )
  )

  expected <- 0
  for (t in seq_along(beta)) {
    mu_t <- exp(beta[t])
    expected <- expected +
      sum(stats::dnbinom(
        Y[t, ],
        mu = mu_t,
        size = mu_t / phi[t],
        log = TRUE
      ))
  }

  expect_equal(as.numeric(julia_loglik), expected, tolerance = 1e-10)
})

test_that("engine = 'julia' NB1 no-latent fitted object matches native TMB objective", {
  skip_if_no_julia()
  case <- julia_grouped_dispersion_cases()$nb1
  df <- julia_bridge_matrix_to_long(case$Y)
  f <- value ~ 0 + trait

  fit_jl <- gllvmTMB(
    f,
    data = df,
    trait = "trait",
    unit = "unit",
    family = case$family,
    engine = "julia"
  )
  fit_tmb <- gllvmTMB(
    f,
    data = df,
    trait = "trait",
    unit = "unit",
    family = case$family,
    engine = "tmb"
  )

  expect_s3_class(fit_jl, "gllvmTMB_julia")
  expect_equal(fit_jl$family, "nb1")
  expect_equal(fit_jl$trait_levels, rownames(case$Y))
  expect_equal(fit_jl$unit_levels, colnames(case$Y))
  expect_equal(dim(fit_jl$loadings), c(nrow(case$Y), 0L))
  expect_equal(unname(fit_jl$dispersion_group_id), seq_len(nrow(case$Y)))
  expect_named(fit_jl$dispersion, rownames(case$Y))
  expect_equal(fit_tmb$opt$convergence, 0L)
  expect_equal(attr(logLik(fit_jl), "df"), attr(logLik(fit_tmb), "df"))
  expect_equal(
    as.numeric(logLik(fit_jl)),
    as.numeric(logLik(fit_tmb)),
    tolerance = 1e-5
  )
  expect_equal(
    unname(fit_jl$dispersion),
    unname(fit_tmb$report[[case$native_report]]),
    tolerance = 1e-3
  )
})

test_that("engine = 'julia' main dispatch routes grouped-dispersion rows and keeps native parity scoped", {
  skip_if_no_julia()
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  for (case in julia_grouped_dispersion_cases()) {
    df <- julia_bridge_matrix_to_long(case$Y)
    fit_jl <- gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = case$family,
      engine = "julia"
    )
    expect_s3_class(fit_jl, "gllvmTMB_julia")
    expect_equal(fit_jl$family, case$engine_family)
    expect_equal(fit_jl$dispersion_parameter, case$parameter)
    expect_equal(fit_jl$trait_levels, rownames(case$Y))
    expect_equal(fit_jl$unit_levels, colnames(case$Y))
    expected_group_id <- case$expected_group_id %||% seq_len(nrow(case$Y))
    expected_df <- nrow(case$Y) +
      nrow(case$Y) +
      length(unique(expected_group_id))
    expect_equal(unname(fit_jl$dispersion_group_id), expected_group_id)
    expect_length(fit_jl$dispersion_group, length(unique(expected_group_id)))
    expect_named(fit_jl$dispersion, rownames(case$Y))
    expect_named(fit_jl$dispersion_public, rownames(case$Y))
    expect_equal(attr(logLik(fit_jl), "df"), expected_df)
    co <- coef(fit_jl)
    expect_named(co$alpha, rownames(case$Y))
    expect_equal(rownames(co$loadings), rownames(case$Y))
    expect_named(co$dispersion, rownames(case$Y))
    s <- summary(fit_jl)
    expect_s3_class(s, "summary.gllvmTMB_julia")
    expect_equal(s$header$family, case$engine_family)
    expect_equal(s$header$nobs, nrow(case$Y) * ncol(case$Y))
    expect_true(s$status$partial)
    expect_no_error(capture.output(print(s)))
    expect_true(all(is.finite(fit_jl$dispersion)))
    expect_true(all(fit_jl$dispersion > 0))
    fit_response <- fitted(fit_jl)
    res_response <- residuals(fit_jl, type = "response")
    res_pearson <- residuals(fit_jl, type = "pearson")
    expect_equal(dim(fit_response), dim(case$Y))
    expect_equal(dimnames(fit_response), dimnames(case$Y))
    expect_equal(dim(res_response), dim(case$Y))
    expect_equal(dim(res_pearson), dim(case$Y))
    expect_true(all(is.finite(fit_response)))
    expect_true(all(is.finite(res_response)))
    expect_true(all(is.finite(res_pearson)))
    sim <- simulate(fit_jl, nsim = 2L, seed = 490L)
    expect_equal(dim(sim), c(length(case$Y), 2L))
    expect_true(all(is.finite(sim)))
    sigma_unit <- suppressMessages(extract_Sigma(
      fit_jl,
      level = "unit",
      link_residual = "none"
    ))
    expected_sigma <- fit_jl$loadings %*% t(fit_jl$loadings)
    dimnames(expected_sigma) <- list(rownames(case$Y), rownames(case$Y))
    expect_equal(dim(sigma_unit$Sigma), c(nrow(case$Y), nrow(case$Y)))
    expect_equal(
      dimnames(sigma_unit$Sigma),
      list(rownames(case$Y), rownames(case$Y))
    )
    expect_equal(
      dimnames(sigma_unit$R),
      list(rownames(case$Y), rownames(case$Y))
    )
    expect_equal(rownames(sigma_unit$Sigma), rownames(case$Y))
    expect_equal(sigma_unit$Sigma, expected_sigma, tolerance = 1e-8)
    expect_equal(sigma_unit$R, stats::cov2cor(expected_sigma), tolerance = 1e-8)
    sigma_table <- suppressMessages(extract_Sigma_table(
      fit_jl,
      level = "unit",
      link_residual = "none"
    ))
    expect_equal(unique(sigma_table$level), "unit")
    expect_equal(unique(sigma_table$validation_row), "Julia-bridge covariance/ordination extractor (partial)")
    expect_equal(unique(sigma_table$interval_status), "none")
    expect_equal(
      sigma_table$estimate,
      sigma_unit$Sigma[cbind(sigma_table$i, sigma_table$j)],
      tolerance = 1e-8
    )
    sigma_auto <- suppressMessages(extract_Sigma(fit_jl))
    expect_equal(sigma_auto$Sigma, fit_jl$Sigma, tolerance = 1e-8)
    expect_equal(sigma_auto$R, fit_jl$correlation, tolerance = 1e-8)
    auto_delta <- sigma_auto$Sigma - sigma_unit$Sigma
    expect_equal(
      auto_delta[row(auto_delta) != col(auto_delta)],
      rep(0, nrow(case$Y) * (nrow(case$Y) - 1L)),
      tolerance = 1e-8
    )
    expect_equal(
      unname(diag(auto_delta)),
      rep(0, nrow(case$Y)),
      tolerance = 1e-8
    )
    expect_true(isSymmetric(unname(sigma_unit$Sigma)))
    expect_true(all(is.finite(sigma_unit$Sigma)))
    expect_true(all(is.finite(sigma_unit$R)))
    expect_equal(unname(diag(sigma_unit$R)), rep(1, nrow(case$Y)))
    expect_equal(suppressMessages(getResidualCov(fit_jl)), sigma_unit$Sigma)
    expect_equal(suppressMessages(getResidualCor(fit_jl)), sigma_unit$R)
    ord <- extract_ordination(fit_jl, level = "unit")
    expect_equal(dim(ord$loadings), c(nrow(case$Y), 1L))
    expect_equal(rownames(ord$loadings), rownames(case$Y))
    expect_equal(rownames(ord$scores), colnames(case$Y))
    expect_equal(colnames(ord$loadings), "LV1")
    expect_equal(colnames(ord$scores), colnames(ord$loadings))
    expect_true(all(is.finite(ord$loadings)))
    expect_true(all(is.finite(ord$scores)))
    expect_equal(getLoadings(fit_jl), ord$loadings)
    expect_equal(getLV(fit_jl), ord$scores)
    if (identical(case$engine_family, "beta")) {
      expect_true(all(sim > 0 & sim < 1))
    } else if (identical(case$engine_family, "gamma")) {
      expect_true(all(sim > 0))
    } else {
      expect_true(all(sim >= 0))
      expect_true(all(sim == floor(sim)))
    }
    expect_equal(
      unname(fit_jl$dispersion_public),
      unname(case$public(fit_jl$dispersion)),
      tolerance = 1e-12
    )
    ci <- confint(fit_jl, method = "wald")
    expect_equal(attr(ci, "ci_method"), "wald")
    expect_equal(attr(ci, "ci_status"), "available")
    expect_true(any(startsWith(
      rownames(ci),
      paste0(case$parameter, "[")
    )))
    fit_ci <- gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = case$family,
      engine = "julia",
      ci_method = "wald"
    )
    expect_equal(fit_ci$ci_method, "wald")
    expect_equal(fit_ci$ci_status, "available")
    stored_ci <- confint(fit_ci, method = "stored")
    expect_equal(attr(stored_ci, "ci_method"), "wald")
    expect_true(any(startsWith(
      rownames(stored_ci),
      paste0(case$parameter, "[")
    )))

    if (!is.null(case$native_report)) {
      fit_tmb <- gllvmTMB(
        f,
        data = df,
        trait = "trait",
        unit = "unit",
        family = case$family,
        engine = "tmb"
      )
      expect_equal(fit_tmb$opt$convergence, 0L)
      expect_length(
        fit_tmb$report[[case$native_report]],
        case$native_report_length %||% nrow(case$Y)
      )
      expect_true(all(is.finite(as.numeric(fit_tmb$report[[
        case$native_report
      ]]))))

      if (!is.null(case$native_loglik_tolerance)) {
        expect_equal(attr(logLik(fit_jl), "df"), attr(logLik(fit_tmb), "df"))
        expect_equal(
          as.numeric(logLik(fit_jl)),
          as.numeric(logLik(fit_tmb)),
          tolerance = case$native_loglik_tolerance
        )
      }
      if (identical(case$engine_family, "nb1")) {
        expect_equal(
          unname(fit_jl$alpha),
          unname(fit_tmb$opt$par[names(fit_tmb$opt$par) == "b_fix"]),
          tolerance = 1e-3
        )
        ## LV loading columns are identified only up to sign. Align each
        ## Julia column to the TMB reference (inner-product sign) before
        ## the equality; the 1e-3 tolerance is unchanged. Refs #1477.
        jl_loadings_aligned <- .procrustes_align_lambda(
          as.matrix(fit_jl$loadings),
          as.matrix(fit_tmb$report$Lambda_B)
        )
        expect_equal(
          unname(as.numeric(jl_loadings_aligned)),
          unname(as.numeric(fit_tmb$report$Lambda_B)),
          tolerance = 1e-3
        )
        expect_equal(
          unname(fit_jl$dispersion),
          unname(fit_tmb$report[[case$native_report]]),
          tolerance = 1e-3
        )
      } else if (identical(case$engine_family, "gamma")) {
        expect_equal(
          unname(fit_jl$dispersion_public),
          rep(as.numeric(fit_tmb$report[[case$native_report]]), nrow(case$Y)),
          tolerance = 1e-3
        )
      }
    }
  }
})

test_that("engine = 'julia' main dispatch routes one-part response masks", {
  skip_if_no_julia()
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  cases <- julia_response_mask_cases()[c(
    "poisson",
    "nb1",
    "gamma",
    "ordinal_probit"
  )]

  for (case in cases) {
    df <- julia_bridge_matrix_to_long(case$Y)
    df <- df[-c(2L, 19L), , drop = FALSE]
    fit <- gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = case$family,
      engine = "julia"
    )

    expect_s3_class(fit, "gllvmTMB_julia")
    expect_equal(fit$family, case$engine_family)
    expect_true(isTRUE(fit$missing_response))
    expect_equal(fit$nobs, nrow(df))
    expect_equal(sum(fit$response_mask), nrow(df))
    expect_true(is.finite(as.numeric(logLik(fit))))
    if (case$engine_family %in% .GLLVM_JULIA_MASK_CI_FAMILIES) {
      ci <- confint(fit, method = "wald")
      expect_equal(attr(ci, "ci_method"), "wald")
      expect_equal(attr(ci, "ci_status"), "available")
    }
    if (case$engine_family %in% .GLLVM_JULIA_RESIDUAL_FAMILIES) {
      res <- residuals(fit)
      expect_equal(dim(res), dim(case$Y))
      expect_equal(which(is.na(res)), which(!fit$response_mask))
      sim <- simulate(fit, nsim = 2L, seed = 491L)
      expect_equal(dim(sim), c(length(case$Y), 2L))
      expect_equal(
        unname(which(is.na(sim[, 1L]))),
        which(!as.vector(fit$response_mask))
      )
    }
  }
})

test_that("engine = 'julia' main dispatch routes mixed-family postfit", {
  skip_if_no_julia()

  Y <- matrix(
    c(
      0.2,
      0.4,
      -0.1,
      0.3,
      0.5,
      -0.2,
      0.1,
      0.6,
      1,
      3,
      2,
      4,
      1,
      2,
      5,
      3,
      0,
      1,
      1,
      0,
      1,
      0,
      1,
      1
    ),
    nrow = 3L,
    byrow = TRUE,
    dimnames = list(
      c("gaussian_trait", "poisson_trait", "binomial_trait"),
      paste0("unit", 1:8)
    )
  )
  df <- julia_bridge_matrix_to_long(Y)

  fit <- gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = df,
    trait = "trait",
    unit = "unit",
    family = list(gaussian(), poisson(), binomial()),
    engine = "julia"
  )

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(fit$model, "mixed_rr")
  expect_equal(fit$families, c("gaussian", "poisson", "binomial"))
  expect_equal(fit$trait_levels, rownames(Y))
  expect_equal(fit$unit_levels, colnames(Y))

  pred_link <- predict(fit, type = "link")
  pred_resp <- predict(fit, type = "response")
  expect_equal(nrow(pred_link), length(Y))
  expect_equal(nrow(pred_resp), length(Y))
  expect_equal(dim(fitted(fit, type = "link")), dim(Y))
  expect_equal(dim(fitted(fit)), dim(Y))

  res_response <- residuals(fit, type = "response")
  res_pearson <- residuals(fit, type = "pearson")
  expect_equal(dim(res_response), dim(Y))
  expect_equal(dim(res_pearson), dim(Y))
  expect_true(all(is.finite(res_pearson)))

  sim <- simulate(fit, nsim = 2L, seed = 493L)
  expect_equal(dim(sim), c(length(Y), 2L))
  expect_true(all(is.finite(sim)))

  sigma_unit <- suppressMessages(extract_Sigma(
    fit,
    level = "unit",
    link_residual = "none"
  ))
  expected_sigma <- fit$loadings %*% t(fit$loadings)
  dimnames(expected_sigma) <- list(rownames(Y), rownames(Y))
  expect_equal(dim(sigma_unit$Sigma), c(nrow(Y), nrow(Y)))
  expect_equal(dimnames(sigma_unit$Sigma), list(rownames(Y), rownames(Y)))
  expect_equal(sigma_unit$Sigma, expected_sigma, tolerance = 1e-8)
  expect_equal(sigma_unit$R, stats::cov2cor(expected_sigma), tolerance = 1e-8)
  sigma_auto <- suppressMessages(extract_Sigma(fit))
  expected_auto_sigma <- fit$Sigma
  diag(expected_auto_sigma)[fit$families %in% c("gaussian", "lognormal")] <-
    diag(expected_sigma)[fit$families %in% c("gaussian", "lognormal")]
  expect_equal(sigma_auto$Sigma, expected_auto_sigma, tolerance = 1e-8)
  expect_equal(
    sigma_auto$R,
    stats::cov2cor(expected_auto_sigma),
    tolerance = 1e-8
  )
  auto_delta <- sigma_auto$Sigma - sigma_unit$Sigma
  expect_equal(
    auto_delta[row(auto_delta) != col(auto_delta)],
    rep(0, nrow(Y) * (nrow(Y) - 1L)),
    tolerance = 1e-8
  )
  expect_equal(
    unname(diag(auto_delta)[fit$families %in% c("gaussian", "lognormal")]),
    0,
    tolerance = 1e-8
  )
  expect_true(all(
    unname(diag(auto_delta)[
      fit$families %in%
        c(
          "poisson",
          "binomial"
        )
    ]) >
      0
  ))
  expect_true(isSymmetric(unname(sigma_unit$Sigma)))
  expect_equal(unname(diag(sigma_unit$R)), rep(1, nrow(Y)))
  ord <- extract_ordination(fit)
  expect_equal(dim(ord$loadings), c(nrow(Y), 1L))
  expect_equal(rownames(ord$scores), colnames(Y))
  expect_equal(rownames(ord$loadings), rownames(Y))
  expect_equal(colnames(ord$loadings), "LV1")
  expect_equal(colnames(ord$scores), colnames(ord$loadings))
  expect_true(all(is.finite(ord$loadings)))
  expect_true(all(is.finite(ord$scores)))
})

test_that("gllvm_julia_fit consumes per-trait ordinal cutpoint payloads from GLLVModels.jl", {
  skip_if_no_julia()
  y_ord <- matrix(
    c(1, 2, 3, 1, 2, 3, 1, 2, 1, 2, 3, 4, 1, 2, 3, 4),
    nrow = 2L,
    byrow = TRUE,
    dimnames = list(c("sp1", "sp2"), paste0("site", 1:8))
  )
  fit <- gllvm_julia_fit(y_ord, family = ordinal_probit(), num.lv = 1L)
  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(fit$family, "ordinal_probit")
  expect_equal(fit$cutpoint_mode, "per_trait")
  expect_equal(fit$cutpoint_link, "ProbitLink")
  expect_equal(unname(fit$n_categories), c(3L, 4L))
  expect_named(fit$n_categories, rownames(y_ord))
  expect_equal(nrow(fit$cutpoints), 2L)
  expect_equal(rownames(fit$cutpoints), rownames(y_ord))
  expect_true(is.nan(fit$cutpoints["sp1", "cutpoint3"]))
  expect_equal(fit$df, 7L)
  co <- coef(fit)
  expect_true("cutpoints" %in% names(co))
  expect_equal(rownames(co$cutpoints), rownames(y_ord))
  sigma_unit <- suppressMessages(extract_Sigma(
    fit,
    level = "unit",
    link_residual = "none"
  ))
  expected_sigma <- fit$loadings %*% t(fit$loadings)
  dimnames(expected_sigma) <- list(rownames(y_ord), rownames(y_ord))
  expect_equal(dim(sigma_unit$Sigma), c(nrow(y_ord), nrow(y_ord)))
  expect_equal(
    dimnames(sigma_unit$Sigma),
    list(rownames(y_ord), rownames(y_ord))
  )
  expect_equal(sigma_unit$Sigma, expected_sigma, tolerance = 1e-8)
  expect_equal(sigma_unit$R, stats::cov2cor(expected_sigma), tolerance = 1e-8)
  sigma_auto <- suppressMessages(extract_Sigma(fit))
  expect_equal(sigma_auto$Sigma, fit$Sigma, tolerance = 1e-8)
  expect_equal(sigma_auto$R, fit$correlation, tolerance = 1e-8)
  auto_delta <- sigma_auto$Sigma - sigma_unit$Sigma
  expect_equal(
    auto_delta[row(auto_delta) != col(auto_delta)],
    rep(0, nrow(y_ord) * (nrow(y_ord) - 1L)),
    tolerance = 1e-8
  )
  expect_equal(
    unname(diag(auto_delta)),
    rep(1, nrow(y_ord)),
    tolerance = 1e-8
  )
  expect_true(isSymmetric(unname(sigma_unit$Sigma)))
  expect_equal(unname(diag(sigma_unit$R)), rep(1, nrow(y_ord)))
  ord <- extract_ordination(fit)
  expect_equal(dim(ord$loadings), c(nrow(y_ord), 1L))
  expect_equal(rownames(ord$loadings), rownames(y_ord))
  expect_equal(rownames(ord$scores), colnames(y_ord))
  expect_equal(colnames(ord$loadings), "LV1")
  expect_equal(colnames(ord$scores), colnames(ord$loadings))
  expect_true(all(is.finite(ord$loadings)))
  expect_true(all(is.finite(ord$scores)))
  s <- summary(fit)
  expect_s3_class(s, "summary.gllvmTMB_julia")
  expect_equal(s$header$family, "ordinal_probit")
  expect_no_error(capture.output(print(s)))
  prob <- fitted(fit, type = "prob")
  expect_equal(dim(prob)[1:2], dim(y_ord))
  expect_equal(dim(prob)[3L], max(fit$n_categories))
  expect_true(all(is.finite(prob[,, "1"])))
  expect_true(all(abs(apply(prob, c(1, 2), sum, na.rm = TRUE) - 1) < 1e-8))
  pred <- predict(fit, type = "response")
  expect_named(pred, c("trait", "unit", "category", "prob"))
  expect_equal(nrow(pred), sum(fit$n_categories) * ncol(y_ord))
  cls <- fitted(fit, type = "class")
  expect_equal(dim(cls), dim(y_ord))
  expect_true(all(cls["sp1", ] %in% seq_len(fit$n_categories[["sp1"]])))
  expect_true(all(cls["sp2", ] %in% seq_len(fit$n_categories[["sp2"]])))
})

test_that("gllvm_julia_fit routes no-X CI payloads from GLLVModels.jl", {
  skip_if_no_julia()
  set.seed(488)
  cases <- list(
    gaussian = list(
      Y = matrix(
        stats::rnorm(4L * 50L),
        nrow = 4L,
        dimnames = list(paste0("sp", 1:4), paste0("site", 1:50))
      ),
      family = gaussian()
    ),
    poisson = list(
      Y = matrix(
        stats::rpois(4L * 50L, lambda = rep(c(2, 3, 5, 7), each = 50L)),
        nrow = 4L,
        dimnames = list(paste0("sp", 1:4), paste0("site", 1:50))
      ),
      family = poisson()
    ),
    binomial = list(
      Y = matrix(
        stats::rbinom(
          4L * 50L,
          size = 1L,
          prob = rep(c(0.25, 0.4, 0.6, 0.75), each = 50L)
        ),
        nrow = 4L,
        dimnames = list(paste0("sp", 1:4), paste0("site", 1:50))
      ),
      family = binomial()
    )
  )

  for (case in cases) {
    fit <- gllvm_julia_fit(
      case$Y,
      family = case$family,
      num.lv = 1L,
      ci_method = "wald"
    )
    expect_s3_class(fit, "gllvmTMB_julia")
    expect_equal(fit$ci_method, "wald")
    expect_equal(fit$ci_level, 0.95)
    expect_equal(fit$ci_status, "available")
    expect_gt(length(fit$ci_param_names), 0L)
    expect_named(fit$ci_lower, fit$ci_param_names)
    ci <- confint(fit)
    expect_equal(nrow(ci), length(fit$ci_param_names))
    expect_equal(attr(ci, "ci_method"), "wald")
    s <- summary(fit)
    expect_equal(s$status$ci_status, "available")
    expect_equal(s$status$ci_method, "wald")
  }
})

test_that("engine = 'julia' main dispatch supports post-fit no-X CIs", {
  skip_if_no_julia()
  set.seed(489)
  cases <- list(
    gaussian = list(
      Y = matrix(
        stats::rnorm(3L * 35L),
        nrow = 3L,
        dimnames = list(paste0("sp", 1:3), paste0("site", 1:35))
      ),
      family = gaussian()
    ),
    poisson = list(
      Y = matrix(
        stats::rpois(3L * 35L, lambda = rep(c(2, 3, 5), each = 35L)),
        nrow = 3L,
        dimnames = list(paste0("sp", 1:3), paste0("site", 1:35))
      ),
      family = poisson()
    ),
    binomial = list(
      Y = matrix(
        stats::rbinom(
          3L * 35L,
          size = 1L,
          prob = rep(c(0.25, 0.5, 0.75), each = 35L)
        ),
        nrow = 3L,
        dimnames = list(paste0("sp", 1:3), paste0("site", 1:35))
      ),
      family = binomial()
    )
  )
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)

  for (case in cases) {
    df <- julia_bridge_matrix_to_long(case$Y)
    fit <- gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = case$family,
      engine = "julia"
    )
    expect_s3_class(fit, "gllvmTMB_julia")
    expect_null(fit$ci_method)
    expect_type(fit$bridge_input, "list")
    pred_link <- predict(fit, type = "link")
    fit_response <- fitted(fit)
    expect_equal(nrow(pred_link), length(case$Y))
    expect_named(pred_link, c("trait", "unit", "est"))
    expect_equal(dim(fit_response), dim(case$Y))
    expect_equal(dimnames(fit_response), dimnames(case$Y))
    expect_true(all(is.finite(fit_response)))
    res_response <- residuals(fit, type = "response")
    res_pearson <- residuals(fit, type = "pearson")
    expect_equal(dim(res_response), dim(case$Y))
    expect_equal(dimnames(res_response), dimnames(case$Y))
    expect_true(all(is.finite(res_response)))
    expect_true(all(is.finite(res_pearson)))
    sim <- simulate(fit, nsim = 2L, seed = 492L)
    expect_equal(dim(sim), c(length(case$Y), 2L))
    expect_true(all(is.finite(sim)))
    ci <- confint(fit, method = "wald")
    expect_gt(nrow(ci), 0L)
    expect_equal(attr(ci, "ci_method"), "wald")
    expect_equal(attr(ci, "ci_status"), "available")
  }
})

test_that("engine = 'julia' main dispatch supports fit-time no-X CIs", {
  skip_if_no_julia()
  set.seed(493)
  cases <- list(
    gaussian = list(
      Y = matrix(
        stats::rnorm(3L * 28L),
        nrow = 3L,
        dimnames = list(paste0("sp", 1:3), paste0("site", 1:28))
      ),
      family = gaussian()
    ),
    poisson = list(
      Y = matrix(
        stats::rpois(3L * 28L, lambda = rep(c(2, 3, 5), each = 28L)),
        nrow = 3L,
        dimnames = list(paste0("sp", 1:3), paste0("site", 1:28))
      ),
      family = poisson()
    ),
    binomial = list(
      Y = matrix(
        stats::rbinom(
          3L * 28L,
          size = 1L,
          prob = rep(c(0.25, 0.5, 0.75), each = 28L)
        ),
        nrow = 3L,
        dimnames = list(paste0("sp", 1:3), paste0("site", 1:28))
      ),
      family = binomial()
    )
  )
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)

  for (case in cases) {
    df <- julia_bridge_matrix_to_long(case$Y)
    fit <- gllvmTMB(
      f,
      data = df,
      trait = "trait",
      unit = "unit",
      family = case$family,
      engine = "julia",
      ci_method = "wald"
    )
    expect_s3_class(fit, "gllvmTMB_julia")
    expect_equal(fit$ci_method, "wald")
    expect_equal(fit$ci_level, 0.95)
    expect_equal(fit$ci_status, "available")
    ci <- confint(fit, method = "stored")
    expect_gt(nrow(ci), 0L)
    expect_equal(attr(ci, "ci_method"), "wald")
    expect_equal(attr(ci, "ci_status"), "available")
    s <- summary(fit)
    expect_equal(s$status$ci_method, "wald")
    expect_equal(s$status$ci_status, "available")
  }
})

test_that("gllvm_julia_fit routes live Gaussian predictor-informed LV payloads", {
  skip_if_no_julia()
  set.seed(587)
  units <- paste0("site", seq_len(24L))
  traits <- c("sp1", "sp2")
  x <- seq(-1, 1, length.out = length(units))
  Y <- rbind(
    0.4 + 0.8 * x + stats::rnorm(length(units), sd = 0.2),
    -0.2 - 0.3 * x + stats::rnorm(length(units), sd = 0.2)
  )
  dimnames(Y) <- list(traits, units)
  X_lv <- matrix(x, ncol = 1L, dimnames = list(units, "x"))

  fit <- gllvm_julia_fit(Y, family = gaussian(), num.lv = 1L, X_lv = X_lv)

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(fit$model, "gaussian_xlv_rr")
  expect_equal(dim(fit$lv_effects), c(2L, 1L))
  expect_equal(dim(fit$alpha_lv), c(1L, 1L))
  expect_equal(dim(fit$scores_mean), c(length(units), 1L))
  expect_equal(dim(fit$scores_innovation), c(length(units), 1L))
  expect_equal(
    extract_ordination(fit, component = "total")$scores,
    extract_ordination(fit, component = "mean")$scores +
      extract_ordination(fit, component = "innovation")$scores,
    tolerance = 1e-8
  )
  effects <- extract_lv_effects(fit, type = "trait_effect")
  expect_equal(effects$predictor, rep("x", length(traits)))
  expect_equal(
    unique(effects$uncertainty_status),
    "julia_bridge_point_estimate_only_no_ci_validation"
  )
})

test_that("gllvmTMB routes Gaussian X_lv Wald CIs through the Julia bridge", {
  skip_if_no_julia()
  skip_if_not_installed("glmmTMB")
  set.seed(591)
  units <- paste0("site", seq_len(24L))
  traits <- c("sp1", "sp2")
  x <- seq(-1, 1, length.out = length(units))
  Y <- rbind(
    0.4 + 0.8 * x + stats::rnorm(length(units), sd = 0.2),
    -0.2 - 0.3 * x + stats::rnorm(length(units), sd = 0.2)
  )
  dimnames(Y) <- list(traits, units)
  df <- julia_bridge_matrix_to_long(Y)
  df$x <- x[as.integer(df$unit)]

  fit <- gllvmTMB(
    value ~ 0 +
      trait +
      latent(0 + trait | unit, d = 1, unique = FALSE, lv = ~x),
    data = df,
    trait = "trait",
    unit = "unit",
    family = gaussian(),
    engine = "julia",
    ci_method = "wald"
  )

  expect_s3_class(fit, "gllvmTMB_julia")
  expect_equal(fit$lv$uncertainty_status, "julia_bridge_wald_delta_method")

  te <- extract_lv_effects(fit, type = "trait_effect")
  expect_true(all(is.finite(te$std.error)))
  expect_true("lower" %in% names(te) && "upper" %in% names(te))
  expect_true(all(is.finite(te$lower)) && all(is.finite(te$upper)))
  expect_true(all(te$lower <= te$estimate) && all(te$estimate <= te$upper))
  expect_equal(unique(te$uncertainty_status), "julia_bridge_wald_delta_method")
})

test_that("gllvm_julia_fit routes live binary predictor-informed LV payloads", {
  skip_if_no_julia()
  set.seed(588)
  units <- paste0("site", seq_len(28L))
  traits <- c("sp1", "sp2", "sp3")
  x <- seq(-1, 1, length.out = length(units))
  eta <- rbind(
    -0.35 + 0.6 * x,
    0.1 - 0.45 * x,
    0.35 + 0.25 * x
  )
  N <- matrix(12L, nrow = length(traits), ncol = length(units))
  dimnames(N) <- list(traits, units)
  Y <- matrix(
    stats::rbinom(
      length(eta),
      size = as.vector(N),
      prob = stats::plogis(as.vector(eta))
    ),
    nrow = length(traits),
    dimnames = list(traits, units)
  )
  X_lv <- matrix(x, ncol = 1L, dimnames = list(units, "x"))
  cases <- list(
    logit = list(family = binomial(), key = "binomial"),
    probit = list(family = binomial(link = "probit"), key = "binomial_probit"),
    cloglog = list(
      family = binomial(link = "cloglog"),
      key = "binomial_cloglog"
    )
  )

  for (case in cases) {
    fit <- gllvm_julia_fit(
      Y,
      family = case$family,
      num.lv = 1L,
      N = N,
      X_lv = X_lv
    )
    expect_s3_class(fit, "gllvmTMB_julia")
    expect_equal(fit$family, case$key)
    expect_equal(fit$model, paste0(case$key, "_xlv_rr"))
    expect_equal(dim(fit$lv_effects), c(length(traits), 1L))
    expect_equal(dim(fit$alpha_lv), c(1L, 1L))
    expect_equal(dim(fit$scores_mean), c(length(units), 1L))
    expect_equal(dim(fit$scores_innovation), c(length(units), 1L))
    expect_equal(
      extract_ordination(fit, component = "total")$scores,
      extract_ordination(fit, component = "mean")$scores +
        extract_ordination(fit, component = "innovation")$scores,
      tolerance = 1e-8
    )
    effects <- extract_lv_effects(fit, type = "trait_effect")
    expect_equal(effects$predictor, rep("x", length(traits)))
    expect_equal(
      unique(effects$uncertainty_status),
      "julia_bridge_point_estimate_only_no_ci_validation"
    )
  }
})

test_that("engine = 'julia' Gaussian logLik matches engine = 'tmb'", {
  skip_if_no_julia()
  df <- make_long(n_unit = 40L, seed = 7L)
  ## unique = FALSE: the Julia route fits Lambda Lambda^T only (it drops the
  ## default Psi), so both engines must be asked for the same model. With the
  ## default unique = TRUE, TMB fits Lambda Lambda^T + Psi (df 9 vs 7) and the
  ## logLik gap (-159.22 vs -159.40) is a model difference, not an engine one.
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE)
  fit_tmb <- gllvmTMB(
    f,
    data = df,
    trait = "trait",
    unit = "unit",
    engine = "tmb"
  )
  fit_jl <- gllvmTMB(
    f,
    data = df,
    trait = "trait",
    unit = "unit",
    engine = "julia"
  )
  expect_equal(
    as.numeric(logLik(fit_jl)),
    as.numeric(logLik(fit_tmb)),
    tolerance = 1e-4
  )
  sigma_tmb <- suppressMessages(extract_Sigma(
    fit_tmb,
    level = "unit",
    link_residual = "none"
  ))
  sigma_jl <- suppressMessages(extract_Sigma(
    fit_jl,
    level = "unit",
    link_residual = "none"
  ))
  ## Two independent optimisers: Sigma agrees to ~1e-5 relative (measured
  ## 6.8e-6 absolute on this fixture), so use the logLik tolerance here.
  expect_equal(sigma_jl$Sigma, sigma_tmb$Sigma, tolerance = 1e-4)
  expect_equal(sigma_jl$R, sigma_tmb$R, tolerance = 1e-4)
  sigma_jl_auto <- suppressMessages(extract_Sigma(fit_jl))
  expect_equal(sigma_jl_auto$Sigma, sigma_jl$Sigma, tolerance = 1e-10)
  expect_equal(sigma_jl_auto$R, sigma_jl$R, tolerance = 1e-10)
  expect_s3_class(fit_jl, "gllvmTMB_julia")
})

# ---- Arc E ground-truthed pure-R guards (2026-07-09) ----------------------

test_that(".gllvm_julia_alpha errors on non-finite alpha when the family vector is empty (#640)", {
  # An absent family vector must not be treated as all-ordinal (all(x %in% y) is
  # TRUE for a length-0 x), which used to silently zero the non-finite alpha.
  expect_error(
    .gllvm_julia_alpha(list(alpha = c(0.2, NaN)), 2L),
    "must be finite"
  )
})

test_that(".gllvm_julia_alpha still zeroes non-finite alpha for all-ordinal families", {
  obj <- list(alpha = c(0.2, NaN), families = c("ordinal_probit", "ordinal_probit"))
  expect_equal(.gllvm_julia_alpha(obj, 2L), c(0.2, 0))
})

test_that(".gllvm_julia_dispersion_vector errors on a length-mismatched payload (#696)", {
  expect_error(
    .gllvm_julia_dispersion_vector(list(dispersion = c(1, 2, 3)), 2L),
    "length 3"
  )
})

test_that(".gllvm_julia_dispersion_vector broadcasts a scalar and NA-fills an absent payload", {
  expect_equal(.gllvm_julia_dispersion_vector(list(dispersion = 4), 3L), c(4, 4, 4))
  expect_equal(.gllvm_julia_dispersion_vector(list(), 2L), c(NA_real_, NA_real_))
})

test_that(".gllvm_julia_residual_variance blanks a saturated cell to NA, not a global abort (#641)", {
  mu <- matrix(c(0.5, 1.0), nrow = 1L) # p = 1, n = 2; the second cell is saturated
  v <- .gllvm_julia_residual_variance(list(), "binomial", mu)
  expect_equal(v[1L, 1L], 0.25)
  expect_true(is.na(v[1L, 2L]))
})

test_that(".gllvm_julia_residual_variance still errors when every cell is degenerate", {
  mu <- matrix(c(1.0, 1.0), nrow = 1L)
  expect_error(
    .gllvm_julia_residual_variance(list(), "binomial", mu),
    "every cell"
  )
})

test_that("confint.gllvmTMB_julia errors on an unknown character parm (#660)", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  expect_error(confint(fit, parm = "no_such_term"), "Unknown `parm`")
})

test_that("confint.gllvmTMB_julia errors on an out-of-range numeric parm (#660)", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  expect_error(confint(fit, parm = 99L), "Out-of-range")
})

test_that("confint.gllvmTMB_julia still returns a matched term (#660)", {
  fit <- .gllvm_julia_normalise_result(fake_ci_julia_fit())
  ci <- confint(fit, parm = "theta[1]")
  expect_equal(rownames(ci), "theta[1]")
})

test_that("engine = 'julia' rejects duplicated (trait, unit) long rows (#642)", {
  df <- make_long(n_unit = 3L, traits = c("t1", "t2"))
  df <- rbind(df, df[1L, , drop = FALSE]) # duplicate the first (trait, unit) cell
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = df,
      trait = "trait",
      unit = "unit",
      family = gaussian(),
      engine = "julia"
    ),
    "duplicated \\(trait, unit\\)"
  )
})

test_that("gllvm_julia_fit transposes a matrix N under units_are_rows = TRUE (#593)", {
  skip_if_not_installed("JuliaCall")
  captured <- new.env(parent = emptyenv())
  testthat::local_mocked_bindings(gllvm_julia_setup = function(...) invisible(NULL))
  testthat::local_mocked_bindings(
    julia_call = function(...) {
      captured$args <- list(...)
      stop("__captured__")
    },
    .package = "JuliaCall"
  )
  y <- matrix(c(1, 0, 1, 0, 1, 1), nrow = 3L, ncol = 2L) # n = 3 units x p = 2 traits
  N <- matrix(c(4, 5, 6, 7, 8, 9), nrow = 3L, ncol = 2L)
  expect_error(
    gllvm_julia_fit(
      y = y,
      family = "binomial",
      num.lv = 1L,
      N = N,
      units_are_rows = TRUE
    ),
    "__captured__"
  )
  expect_equal(dim(captured$args$y), c(2L, 3L))
  expect_equal(dim(captured$args$N), c(2L, 3L))
  expect_equal(unname(captured$args$N), unname(t(N)))
})

# --- #1562: no latent block (d = 0) is refused for families the engine cannot fit ---

test_that("[GJL-GATE-NO-LATENT] d = 0 is refused for families GLLVModels.jl returns -Inf for (#1562)", {
  for (fam in c("poisson", "binomial", "nb1", "beta", "gamma", "ordinal", "ordinal_probit")) {
    err <- tryCatch(
      gllvmTMB:::.gllvm_julia_check_latent_rank(0L, fam),
      error = function(e) e
    )
    expect_s3_class(err, "gllvmTMB_julia_no_latent")
    expect_s3_class(err, "gllvmTMB_julia_gate")
    expect_match(conditionMessage(err), "GJL-GATE-NO-LATENT", fixed = TRUE)
  }
  # a mixed-family fit is refused when any trait family is affected
  expect_error(
    gllvmTMB:::.gllvm_julia_check_latent_rank(0L, c("negbinomial", "poisson")),
    class = "gllvmTMB_julia_no_latent"
  )
})

test_that("[GJL-GATE-NO-LATENT] NB2, Gaussian and K >= 1 are not refused (#1562)", {
  expect_no_error(gllvmTMB:::.gllvm_julia_check_latent_rank(0L, "negbinomial"))
  expect_no_error(gllvmTMB:::.gllvm_julia_check_latent_rank(0L, "gaussian"))
  for (fam in c("poisson", "binomial", "nb1", "beta", "gamma", "ordinal")) {
    expect_no_error(gllvmTMB:::.gllvm_julia_check_latent_rank(1L, fam))
  }
})
