## Compare gllvmTMB's site ICC (also Julia's repeatability), residual variance
## split, residual correlations (both levels and both spellings), total/shared/
## unique Sigma components at both levels, communalities, tier correlations,
## and Wald repeatability intervals against the pinned GLLVModels.jl fixtures.
## Julia is not needed to run these tests.
## Require absolute log-likelihood error and maximum absolute extractor error
## < 1e-4; check correlation diagonals against 1 with tolerance 1e-8.
## Check the R Sigma decomposition and correlation conversion at 1e-10.

gllvmjl_extractor_ref_rows <- function(ref, quantity) {
  rows <- ref[ref$quantity == quantity, , drop = FALSE]
  rows[order(rows$j, rows$i), , drop = FALSE]
}

gllvmjl_extractor_ref_value <- function(ref, quantity) {
  rows <- gllvmjl_extractor_ref_rows(ref, quantity)
  if (all(rows$j == 0L)) {
    return(rows$value)
  }
  matrix(rows$value, nrow = length(unique(rows$i)),
         ncol = length(unique(rows$j)))
}

test_that("extractor parity fixtures are pinned and complete", {
  dir <- test_path("fixtures", "gllvmjl-parity")
  pin <- "dc132ec95c90a1172dda90e2f7ba25c885698898"
  generator <- readLines(file.path(dir, "gen-reference-extractors.jl"))
  # The active revision constant must carry the pin; a stale SHA left in a
  # comment must not satisfy this check.
  expect_true(any(trimws(generator) == sprintf('const GLLVMJL_COMMIT = "%s"', pin)))

  ref <- read.csv(file.path(dir, "reference-extractors.csv"))
  meta <- read.csv(file.path(dir, "reference-extractors-meta.csv"))
  vectors <- c(
    "icc_site", "repeatability", "sigma2_d", "sigma2_e", "sigma2_total",
    "communality_B", "communality_W",
    "rep_wald_estimate", "rep_wald_lower", "rep_wald_upper", "rep_wald_se_logit",
    "sigma_unique_unit", "sigma_unique_unit_obs"
  )
  correlation_matrices <- c(
    "residual_cor_unit", "residual_cor_unit_obs",
    "get_residual_cor_unit", "get_residual_cor_unit_obs",
    "correlation_B", "correlation_W"
  )
  total_matrices <- c("sigma_total_unit", "sigma_total_unit_obs")
  matrices <- c(
    correlation_matrices, total_matrices,
    "sigma_shared_unit", "sigma_shared_unit_obs"
  )

  expect_identical(unique(ref$case), "twolevel")
  expect_setequal(unique(ref$quantity), c("loglik", vectors, matrices))
  expect_true(all(is.finite(ref$value)))

  loglik <- gllvmjl_extractor_ref_rows(ref, "loglik")
  expect_length(loglik$value, 1L)
  expect_equal(loglik$i, 0L, tolerance = 0)
  expect_equal(loglik$j, 0L, tolerance = 0)
  expect_identical(meta$case, "twolevel")
  expect_identical(as.logical(meta$converged), TRUE)
  expect_equal(meta$loglik, loglik$value, tolerance = 0)

  idx <- seq_len(4L)
  for (quantity in vectors) {
    rows <- gllvmjl_extractor_ref_rows(ref, quantity)
    expect_length(rows$value, 4L)
    expect_equal(rows$i, idx, tolerance = 0)
    expect_equal(rows$j, rep(0L, 4L), tolerance = 0)
  }
  for (quantity in matrices) {
    rows <- gllvmjl_extractor_ref_rows(ref, quantity)
    expect_equal(rows$i, rep(idx, times = 4L), tolerance = 0)
    expect_equal(rows$j, rep(idx, each = 4L), tolerance = 0)
    mat <- gllvmjl_extractor_ref_value(ref, quantity)
    expect_identical(dim(mat), c(4L, 4L))
    if (quantity %in% correlation_matrices) {
      expect_equal(unname(diag(mat)), rep(1, 4L), tolerance = 1e-8)
    } else if (quantity %in% total_matrices) {
      expect_true(all(diag(mat) > 0))
    }
  }

  se_logit <- gllvmjl_extractor_ref_value(ref, "rep_wald_se_logit")
  expect_true(all(is.finite(se_logit) & se_logit > 0))
})

test_that("two-level Gaussian extractors agree with GLLVModels.jl", {
  skip_on_cran()
  dir <- test_path("fixtures", "gllvmjl-parity")
  ref <- read.csv(file.path(dir, "reference-extractors.csv"))
  d <- read.csv(file.path(dir, "data-twolevel-gaussian.csv"))
  d$unit <- factor(d$unit)
  d$obs <- factor(d$obs)
  d$trait <- factor(d$trait)

  fit <- suppressMessages(suppressWarnings(
    gllvmTMB(
      y ~ 0 + trait +
        latent(0 + trait | unit, d = 1, unique = TRUE) +
        latent(0 + trait | obs, d = 1, unique = TRUE),
      data = d, unit = "unit", unit_obs = "obs", trait = "trait"
    )
  ))
  expect_identical(fit$opt$convergence, 0L)
  expect_lt(
    abs(as.numeric(logLik(fit)) - gllvmjl_extractor_ref_value(ref, "loglik")),
    1e-4
  )

  compare_ref <- function(actual, quantity) {
    actual <- unname(actual)
    expected <- unname(gllvmjl_extractor_ref_value(ref, quantity))
    expect_identical(dim(actual), dim(expected))
    expect_length(actual, length(expected))
    if (length(actual) != length(expected) || !identical(dim(actual), dim(expected))) {
      return(invisible(NULL))  # shape already reported above; avoid recycling
    }
    expect_lt(max(abs(actual - expected)), 1e-4,
              label = paste("maximum absolute R-Julia error for", quantity))
  }

  icc <- suppressMessages(extract_ICC_site(fit))
  expect_named(icc, paste0("t", seq_len(4L)))
  compare_ref(icc, "icc_site")
  compare_ref(icc, "repeatability")

  traits <- paste0("t", seq_len(4L))
  variances <- c("sigma2_d", "sigma2_e", "sigma2_total")
  residual_split <- suppressMessages(extract_residual_split(fit))
  expect_s3_class(residual_split, "data.frame")
  expect_named(residual_split, c("trait", variances))
  expect_identical(as.character(residual_split$trait), traits)
  for (quantity in variances) {
    compare_ref(residual_split[[quantity]], quantity)
  }

  for (level in c("unit", "unit_obs")) {
    direct <- suppressMessages(extract_residual_cor(fit, level = level))
    alias <- suppressMessages(getResidualCor(fit, level = level))
    expect_identical(unname(dimnames(direct)), list(traits, traits))
    expect_identical(unname(dimnames(alias)), list(traits, traits))
    expect_equal(unname(diag(direct)), rep(1, 4L), tolerance = 1e-8)
    expect_equal(unname(diag(alias)), rep(1, 4L), tolerance = 1e-8)
    expect_identical(unname(alias), unname(direct))

    compare_ref(direct, paste0("residual_cor_", level))
    compare_ref(alias, paste0("get_residual_cor_", level))

    total <- suppressMessages(extract_Sigma(fit, level = level, part = "total"))
    shared <- suppressMessages(extract_Sigma(fit, level = level, part = "shared"))
    unique_part <- suppressMessages(
      extract_Sigma(fit, level = level, part = "unique")
    )
    expect_identical(unname(dimnames(total$Sigma)), list(traits, traits))
    expect_named(unique_part$s, traits)
    compare_ref(total$Sigma, paste0("sigma_total_", level))
    expect_identical(dimnames(shared$Sigma), list(traits, traits))
    compare_ref(shared$Sigma, paste0("sigma_shared_", level))
    compare_ref(unique_part$s, paste0("sigma_unique_", level))

    reconstructed <- shared$Sigma + diag(unique_part$s)
    expect_lt(max(abs(total$Sigma - reconstructed)), 1e-10,
              label = paste("maximum absolute Sigma decomposition error for", level))
    expect_identical(dim(total$R), dim(total$Sigma))
    expect_lt(max(abs(total$R - cov2cor(total$Sigma))), 1e-10,
              label = paste("maximum absolute Sigma correlation error for", level))
  }

  tiers <- c(B = "unit", W = "unit_obs")
  communalities <- lapply(tiers, function(tier) {
    suppressMessages(extract_communality(fit, level = tier))
  })
  for (suffix in names(tiers)) {
    tier <- tiers[[suffix]]
    communality <- communalities[[suffix]]
    expect_true(is.numeric(communality))
    expect_named(communality, traits)
    compare_ref(communality, paste0("communality_", suffix))

    correlations <- suppressMessages(
      extract_correlations(fit, tier = tier, entries = "all")
    )
    expect_s3_class(correlations, "data.frame")
    expect_true(all(c("tier", "trait_i", "trait_j", "correlation") %in% names(correlations)))
    expect_identical(nrow(correlations), 16L)
    expect_identical(as.character(correlations$tier), rep(tier, 16L))
    expect_identical(as.character(correlations$trait_i), rep(traits, times = 4L))
    expect_identical(as.character(correlations$trait_j), rep(traits, each = 4L))
    corr_matrix <- matrix(correlations$correlation, 4L, 4L)
    expect_equal(unname(diag(corr_matrix)), rep(1, 4L), tolerance = 1e-8)
    compare_ref(corr_matrix, paste0("correlation_", suffix))
  }

  communality_alias <- suppressWarnings(suppressMessages(
    extract_communality(fit, level = "B")
  ))
  expect_named(communality_alias, traits)
  expect_equal(communality_alias, communalities$B, tolerance = 1e-12)

  wald <- suppressMessages(
    extract_repeatability(fit, level = 0.95, method = "wald")
  )
  expect_s3_class(wald, "data.frame")
  expect_named(wald, c("trait", "R", "lower", "upper", "method"))
  expect_identical(as.character(wald$trait), traits)
  expect_identical(as.character(wald$method), rep("wald", 4L))
  compare_ref(wald$R, "rep_wald_estimate")
  compare_ref(wald$R, "repeatability")
  compare_ref(wald$lower, "rep_wald_lower")
  compare_ref(wald$upper, "rep_wald_upper")
  expect_true(all(0 < wald$lower & wald$lower < wald$R &
                    wald$R < wald$upper & wald$upper < 1))

  wald_estimate <- gllvmjl_extractor_ref_value(ref, "rep_wald_estimate")
  repeatability <- gllvmjl_extractor_ref_value(ref, "repeatability")
  expect_lt(max(abs(wald_estimate - repeatability)), 1e-4,
            label = "maximum absolute difference between Julia repeatability estimates")
})
