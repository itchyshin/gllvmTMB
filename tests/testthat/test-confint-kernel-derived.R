make_fake_kernel_derived_fit <- function() {
  traits <- c("HostTrait1", "HostTrait2", "PartnerTrait1", "PartnerTrait2")
  kernels <- c("phy", "tip")
  species <- c("H1", "H2", "P1", "P2")
  theta_names <- paste0("theta_rr_kernel", seq_len(8L))
  psi_names <- paste0("psi_kernel_variance", seq_len(8L))
  gamma_names <- unlist(
    lapply(kernels, function(kernel) {
      paste0("gamma_", kernel, "_", seq_len(4L))
    }),
    use.names = FALSE
  )
  par <- c(
    stats::setNames(
      c(0.25, 0.49, 0.64, 0.81, 0.36, 0.16, 0.09, 0.04),
      psi_names
    ),
    stats::setNames(
      c(0.20, 0.10, 0.15, 0.25, -0.08, 0.12, 0.18, 0.22),
      gamma_names
    ),
    stats::setNames(
      c(0.8, 0.4, -0.5, 0.2, 0.7, -0.3, 0.6, 0.1),
      theta_names
    )
  )
  report_fun <- function(p) {
    Sigma <- array(
      0,
      dim = c(4L, 4L, 2L),
      dimnames = list(traits, traits, kernels)
    )
    for (k in seq_along(kernels)) {
      psi <- p[seq_len(4L) + (k - 1L) * 4L]
      M <- diag(psi, nrow = 4L)
      g_idx <- (k - 1L) * 4L + seq_len(4L)
      Gamma <- matrix(p[gamma_names[g_idx]], nrow = 2L, ncol = 2L)
      M[1:2, 3:4] <- Gamma
      M[3:4, 1:2] <- t(Gamma)
      Sigma[,, k] <- M
    }
    Lambda <- array(
      0,
      dim = c(4L, 1L, 2L),
      dimnames = list(traits, "LV1", kernels)
    )
    for (k in seq_along(kernels)) {
      idx <- ((k - 1L) * 4L + 1L):(k * 4L)
      Lambda[, 1L, k] <- p[theta_names[idx]]
    }
    list(Sigma_kernel = Sigma, Lambda_kernel = Lambda)
  }
  cov_fixed <- diag(0.01, length(par))
  names(par) -> par_names
  dimnames(cov_fixed) <- list(par_names, par_names)
  gamma_phy <- match("gamma_phy_1", par_names)
  gamma_tip <- match("gamma_tip_1", par_names)
  cov_fixed[gamma_phy, gamma_tip] <- cov_fixed[gamma_tip, gamma_phy] <- 0.003
  K_phy <- K_tip <- diag(4L)
  dimnames(K_phy) <- dimnames(K_tip) <- list(species, species)
  K_phy[1:2, 3:4] <- matrix(c(0.5, 0.2, 0.3, 0), 2L)
  K_phy[3:4, 1:2] <- t(K_phy[1:2, 3:4])
  K_tip[1:2, 3:4] <- matrix(c(0.1, 0.4, 0.6, 0.7), 2L)
  K_tip[3:4, 1:2] <- t(K_tip[1:2, 3:4])
  list(
    tmb_data = list(
      use_exact_pair_marginal = 1L,
      trait_names = traits,
      kernel_rank = c(1L, 1L)
    ),
    sd_report = list(pdHess = TRUE, cov.fixed = cov_fixed),
    opt = list(par = par),
    tmb_obj = list(report = report_fun),
    kernel_levels = list(name = kernels),
    kernel_matrices = list(phy = K_phy, tip = K_tip),
    report = report_fun(par)
  )
}

test_that("unsupported named-kernel interval methods fail closed", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  cases <- list(
    list(parm = "Sigma_shared_kernel"),
    list(parm = "Psi_kernel"),
    list(parm = "Psi_sd_kernel"),
    list(parm = "Sigma_kernel"),
    list(
      parm = "Gamma_kernel",
      row_traits = "HostTrait1",
      col_traits = "PartnerTrait1"
    ),
    list(
      parm = "C_HP",
      targets = data.frame(
        row_level = "H1",
        col_level = "P1",
        row_trait = "HostTrait1",
        col_trait = "PartnerTrait1"
      )
    )
  )

  for (case in cases) {
    for (method in c("profile", "bootstrap")) {
      if (identical(case$parm, "Psi_kernel")) next
      expect_error(
        do.call(
          stats::confint,
          c(list(object = fit, method = method), case)
        ),
        class = if (identical(case$parm, "Sigma_kernel")) {
          "gllvmTMB_kernel_sigma_interval_unsupported"
        } else {
          "gllvmTMB_kernel_derived_interval_unsupported"
        },
        info = paste(case$parm, method)
      )
    }
  }
})

test_that("Psi_kernel Wald intervals report direct variance parameters by tier and trait", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  ci <- stats::confint(fit, parm = "Psi_kernel")

  expect_equal(nrow(ci), 8L)
  expect_equal(ci$kernel, rep(c("phy", "tip"), each = 4L))
  expect_equal(
    ci$trait,
    rep(c("HostTrait1", "HostTrait2", "PartnerTrait1", "PartnerTrait2"), 2L)
  )
  expect_equal(ci$estimate, c(0.25, 0.49, 0.64, 0.81, 0.36, 0.16, 0.09, 0.04))
  expect_equal(ci$std.error, rep(0.1, 8L), tolerance = 1e-12)
  expect_true(all(is.finite(ci$lower) & is.finite(ci$upper)))
  expect_true(all(ci$lower >= 0))
  expect_equal(ci$lower[8L], 0)
  expect_false(any(ci$boundary))
})

test_that("Sigma_shared_kernel Wald intervals use Lambda Lambda-transpose", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  ci <- stats::confint(fit, parm = "Sigma_shared_kernel")
  L_phy <- c(0.8, 0.4, -0.5, 0.2)
  L_tip <- c(0.7, -0.3, 0.6, 0.1)
  ij <- which(upper.tri(matrix(FALSE, 4L, 4L), diag = TRUE), arr.ind = TRUE)
  expected <- c(
    as.numeric(outer(L_phy, L_phy)[ij]),
    as.numeric(outer(L_tip, L_tip)[ij])
  )

  expect_equal(nrow(ci), 20L)
  expect_equal(ci$kernel, rep(c("phy", "tip"), each = 10L))
  expect_equal(ci$estimate, expected, tolerance = 1e-12)
  expect_equal(ci$std.error[1L], 0.16, tolerance = 1e-7)
  expect_true(all(is.finite(ci$lower) & is.finite(ci$upper)))
  expect_true(all(ci$lower[ij[, 1L] == ij[, 2L]] >= 0))

  fit$opt$par[["psi_kernel_variance1"]] <- 0
  boundary_ci <- stats::confint(fit, parm = "Sigma_shared_kernel")
  expect_true(all(boundary_ci$boundary[1:10]))
  expect_true(all(is.na(boundary_ci$lower[1:10])))
  expect_true(all(!boundary_ci$boundary[11:20]))
  expect_true(all(is.finite(boundary_ci$lower[11:20])))
})

test_that("Sigma_kernel Wald intervals reject negative direct Psi estimates", {
  fit <- make_fake_kernel_derived_fit()
  fit$opt$par[["psi_kernel_variance1"]] <- -0.01
  fit$report <- fit$tmb_obj$report(fit$opt$par)

  expect_error(
    gllvmTMB:::.confint_sigma_kernel_wald(fit, level = 0.95),
    class = "gllvmTMB_kernel_derived_interval_negative_psi"
  )
})

test_that("all derived kernel Wald targets reject negative direct Psi estimates", {
  fit <- make_fake_kernel_derived_fit()
  fit$opt$par[["psi_kernel_variance1"]] <- -0.01
  class(fit) <- "gllvmTMB_multi"

  expect_error(
    stats::confint(fit, parm = "Sigma_shared_kernel"),
    class = "gllvmTMB_kernel_derived_interval_negative_psi"
  )
  expect_error(
    stats::confint(
      fit,
      parm = "Gamma_kernel",
      row_traits = "HostTrait1",
      col_traits = "PartnerTrait1"
    ),
    class = "gllvmTMB_kernel_derived_interval_negative_psi"
  )
  expect_error(
    stats::confint(
      fit,
      parm = "C_HP",
      targets = data.frame(
        row_level = "H1",
        col_level = "P1",
        row_trait = "HostTrait1",
        col_trait = "PartnerTrait1"
      )
    ),
    class = "gllvmTMB_kernel_derived_interval_negative_psi"
  )
})

test_that("Sigma_kernel Wald intervals reject permuted reported tier labels", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  report <- fit$tmb_obj$report
  fit$tmb_obj$report <- function(p) {
    out <- report(p)
    out$Sigma_kernel <- out$Sigma_kernel[,, 2:1, drop = FALSE]
    out
  }

  expect_error(
    stats::confint(fit, parm = "Sigma_kernel", method = "wald"),
    class = "gllvmTMB_kernel_sigma_interval_bad_kernels"
  )
})

test_that("Sigma_kernel Wald intervals retain fit order when tier labels are absent", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  report <- fit$tmb_obj$report
  fit$tmb_obj$report <- function(p) {
    out <- report(p)
    dimnames(out$Sigma_kernel)[[3L]] <- NULL
    out
  }

  ci <- stats::confint(fit, parm = "Sigma_kernel", method = "wald")
  expect_equal(ci$kernel, rep(c("phy", "tip"), each = 10L))
  expect_equal(ci$estimate[1L], fit$report$Sigma_kernel[1L, 1L, 1L])
  expect_equal(ci$estimate[11L], fit$report$Sigma_kernel[1L, 1L, 2L])
})

test_that("Psi_sd_kernel applies the square-root delta method and withholds boundary rows", {
  fit <- make_fake_kernel_derived_fit()
  fit$opt$par[["psi_kernel_variance2"]] <- 0
  class(fit) <- "gllvmTMB_multi"
  ci <- stats::confint(fit, parm = "Psi_sd_kernel")

  expected_psi <- c(0.25, 0, 0.64, 0.81, 0.36, 0.16, 0.09, 0.04)
  expect_equal(ci$estimate, sqrt(expected_psi), tolerance = 1e-12)
  expect_equal(ci$kernel, rep(c("phy", "tip"), each = 4L))
  expect_true(ci$boundary[2L])
  expect_true(is.na(ci$std.error[2L]))
  expect_true(is.na(ci$lower[2L]) && is.na(ci$upper[2L]))
  expect_equal(ci$std.error[1L], 0.1 / (2 * sqrt(0.25)), tolerance = 1e-12)
  expect_true(all(is.finite(ci$lower[-2L]) & is.finite(ci$upper[-2L])))
  expect_true(all(ci$lower[-2L] >= 0))
  expect_equal(ci$lower[8L], 0)

  fit$opt$par[["psi_kernel_variance1"]] <- -0.01
  expect_error(
    stats::confint(fit, parm = "Psi_kernel"),
    class = "gllvmTMB_kernel_derived_interval_negative_psi"
  )
})

test_that("Gamma_kernel Wald intervals select named traits and use joint covariance", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  ci <- stats::confint(
    fit,
    parm = "Gamma_kernel",
    row_traits = c("HostTrait2", "HostTrait1"),
    col_traits = c("PartnerTrait2", "PartnerTrait1")
  )

  expect_s3_class(ci, "data.frame")
  expect_equal(nrow(ci), 8L)
  expect_equal(unique(ci$kernel), c("phy", "tip"))
  expect_true(all(is.finite(ci$estimate)))
  expect_true(all(is.finite(ci$std.error) & ci$std.error > 0))
  expect_true(all(is.finite(ci$lower) & is.finite(ci$upper)))
  expect_match(ci$parameter[1L], "Gamma_kernel\\[phy\\]")
  expect_match(ci$parameter[1L], "HostTrait2,PartnerTrait2")
})

test_that("C_HP Wald intervals use named raw kernels and preserve cross-tier covariance", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  targets <- data.frame(
    row_level = c("H1", "H2"),
    col_level = c("P1", "P2"),
    row_trait = c("HostTrait1", "HostTrait2"),
    col_trait = c("PartnerTrait1", "PartnerTrait2"),
    stringsAsFactors = FALSE
  )
  ci <- stats::confint(
    fit,
    parm = "C_HP",
    targets = targets,
    c_hp_component = "total"
  )

  expect_s3_class(ci, "data.frame")
  expect_equal(nrow(ci), 2L)
  expect_false("kernel" %in% names(ci))
  expect_equal(ci$estimate[1L], 0.5 * 0.20 + 0.1 * -0.08, tolerance = 1e-12)
  expect_equal(ci$estimate[2L], 0.7 * 0.22, tolerance = 1e-12)
  fit$sd_report$cov.fixed["gamma_phy_1", "gamma_tip_1"] <- 0
  fit$sd_report$cov.fixed["gamma_tip_1", "gamma_phy_1"] <- 0
  ci_block_diagonal <- stats::confint(
    fit,
    parm = "C_HP",
    targets = targets,
    c_hp_component = "total"
  )
  expect_gt(ci$std.error[1L], ci_block_diagonal$std.error[1L])
  expect_equal(
    ci$std.error[2L],
    ci_block_diagonal$std.error[2L],
    tolerance = 1e-12
  )
})

test_that("C_HP Wald components include kernel-weighted Psi for matching traits", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  original_report <- fit$tmb_obj$report
  fit$tmb_obj$report <- function(p) {
    report <- original_report(p)
    for (k in seq_len(2L)) {
      loading <- report$Lambda_kernel[, 1L, k]
      psi <- p[seq_len(4L) + (k - 1L) * 4L]
      report$Sigma_kernel[,, k] <- tcrossprod(loading) + diag(psi)
    }
    report
  }
  targets <- data.frame(
    row_level = c("H1", "H1"),
    col_level = c("P1", "P1"),
    row_trait = c("HostTrait1", "HostTrait1"),
    col_trait = c("HostTrait1", "PartnerTrait1")
  )
  default <- stats::confint(fit, parm = "C_HP", targets = targets)
  shared <- stats::confint(
    fit,
    parm = "C_HP",
    targets = targets,
    c_hp_component = "shared"
  )
  total <- stats::confint(
    fit,
    parm = "C_HP",
    targets = targets,
    c_hp_component = "total"
  )
  expect_identical(default$c_hp_component, rep("shared", 2L))
  expect_identical(total$c_hp_component, rep("total", 2L))
  expect_equal(default$estimate, shared$estimate)
  expect_equal(
    total$estimate[1L] - shared$estimate[1L],
    0.5 * 0.25 + 0.1 * 0.36,
    tolerance = 1e-10
  )
  expect_equal(total$estimate[2L], shared$estimate[2L], tolerance = 1e-10)
  expect_equal(
    shared$std.error[1L],
    sqrt(0.01 * (0.8^2 + 0.14^2)),
    tolerance = 1e-6
  )
  expect_equal(
    total$std.error[1L],
    sqrt(0.01 * (0.8^2 + 0.14^2 + 0.5^2 + 0.1^2)),
    tolerance = 1e-6
  )
  expect_error(stats::confint(
    fit,
    parm = "C_HP",
    targets = targets,
    c_hp_component = "invalid"
  ))
})

test_that("kernel-derived Wald intervals withhold only boundary-contributing tiers", {
  fit <- make_fake_kernel_derived_fit()
  fit$opt$par[["psi_kernel_variance1"]] <- 0
  class(fit) <- "gllvmTMB_multi"
  gamma_ci <- stats::confint(
    fit,
    parm = "Gamma_kernel",
    row_traits = "HostTrait1",
    col_traits = "PartnerTrait1"
  )
  expect_true(all(gamma_ci$boundary[gamma_ci$kernel == "phy"]))
  expect_true(all(is.na(gamma_ci$lower[gamma_ci$kernel == "phy"])))
  expect_true(all(!gamma_ci$boundary[gamma_ci$kernel == "tip"]))
  c_hp <- stats::confint(
    fit,
    parm = "C_HP",
    targets = data.frame(
      row_level = "H2",
      col_level = "P2",
      row_trait = "HostTrait2",
      col_trait = "PartnerTrait2"
    )
  )
  expect_false(c_hp$boundary)
  expect_true(all(is.finite(c_hp$lower) & is.finite(c_hp$upper)))
})

test_that("derived kernel Wald intervals reject permuted Psi parameter labels", {
  fit <- make_fake_kernel_derived_fit()
  names(fit$opt$par)[c(1L, 5L)] <- names(fit$opt$par)[c(5L, 1L)]
  class(fit) <- "gllvmTMB_multi"

  expect_error(
    stats::confint(fit, parm = "Sigma_kernel", method = "wald"),
    class = "gllvmTMB_kernel_sigma_interval_bad_parameters"
  )
  expect_error(
    stats::confint(fit, parm = "Sigma_shared_kernel"),
    class = "gllvmTMB_kernel_derived_interval_bad_parameters"
  )
  expect_error(
    stats::confint(
      fit,
      parm = "Gamma_kernel",
      row_traits = "HostTrait1",
      col_traits = "PartnerTrait1"
    ),
    class = "gllvmTMB_kernel_derived_interval_bad_parameters"
  )
  expect_error(
    stats::confint(
      fit,
      parm = "C_HP",
      targets = data.frame(
        row_level = "H1",
        col_level = "P1",
        row_trait = "HostTrait1",
        col_trait = "PartnerTrait1"
      )
    ),
    class = "gllvmTMB_kernel_derived_interval_bad_parameters"
  )
})

test_that("kernel-derived Wald intervals reject malformed targets and unsupported methods", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  expect_error(
    stats::confint(
      fit,
      parm = "Gamma_kernel",
      row_traits = "wrong",
      col_traits = "PartnerTrait1"
    ),
    class = "gllvmTMB_kernel_derived_interval_bad_traits"
  )
  expect_error(
    stats::confint(fit, parm = "C_HP", targets = data.frame(row_level = "H1")),
    class = "gllvmTMB_kernel_derived_interval_bad_targets"
  )
  expect_error(
    stats::confint(
      fit,
      parm = "C_HP",
      targets = data.frame(
        row_level = "H1",
        col_level = "P1",
        row_trait = "HostTrait1",
        col_trait = "PartnerTrait1"
      ),
      method = "profile"
    ),
    class = "gllvmTMB_kernel_derived_interval_unsupported"
  )
})

test_that("kernel-derived reports use the fit's tier order when TMB omits array labels", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  report <- fit$tmb_obj$report
  fit$tmb_obj$report <- function(p) {
    out <- report(p)
    dimnames(out$Sigma_kernel) <- NULL
    out
  }
  targets <- data.frame(
    row_level = "H1",
    col_level = "P1",
    row_trait = "HostTrait1",
    col_trait = "PartnerTrait1"
  )
  unnamed <- stats::confint(
    fit,
    parm = "C_HP",
    targets = targets,
    c_hp_component = "total"
  )
  expect_equal(unnamed$estimate, 0.5 * 0.20 + 0.1 * -0.08, tolerance = 1e-12)

  fit$tmb_obj$report <- function(p) {
    out <- report(p)
    out$Sigma_kernel <- out$Sigma_kernel[,, 2:1, drop = FALSE]
    out
  }
  expect_error(
    stats::confint(
      fit,
      parm = "C_HP",
      targets = targets,
      c_hp_component = "total"
    ),
    class = "gllvmTMB_kernel_derived_interval_bad_kernels"
  )
})

test_that("repeated TMB labels preserve tier-major Psi covariance order", {
  fit <- make_fake_kernel_derived_fit()
  class(fit) <- "gllvmTMB_multi"
  psi <- seq_len(8L)
  diag(fit$sd_report$cov.fixed)[psi] <- seq_len(8L) / 100
  reference <- stats::confint(fit, parm = "Psi_kernel")

  labels <- names(fit$opt$par)
  labels[psi] <- "psi_kernel_variance"
  names(fit$opt$par) <- labels
  fit$tmb_obj$par <- fit$opt$par
  dimnames(fit$sd_report$cov.fixed) <- list(labels, labels)
  expect_equal(stats::confint(fit, parm = "Psi_kernel"), reference)
  expect_equal(reference$std.error, sqrt(seq_len(8L) / 100))

  colnames(fit$sd_report$cov.fixed)[c(1L, 9L)] <- labels[c(9L, 1L)]
  expect_error(
    stats::confint(fit, parm = "Psi_kernel"),
    class = "gllvmTMB_kernel_derived_interval_unmatched_covariance"
  )
})

test_that("total named-kernel covariance defaults to Wald", {
  fit <- structure(make_fake_kernel_derived_fit(), class = "gllvmTMB_multi")
  expect_equal(
    stats::confint(fit, parm = "Sigma_kernel"),
    stats::confint(fit, parm = "Sigma_kernel", method = "wald")
  )
})

test_that("percentile summaries retain zeros and tier-major order", {
  estimate <- c(phy.Trait2 = 0.2, tip.Trait2 = 0.4)
  draws <- lapply(seq_len(200L), function(i) {
    setNames(c(if (i <= 55L) 0 else i / 200, i / 400), names(estimate))
  })
  summary <- gllvmTMB:::.psi_bootstrap_summary(estimate, draws, 0.95)
  expect_identical(summary$estimate, unname(estimate))
  expect_identical(summary$lower[1], 0)
  expect_equal(summary$upper, c(0.975125, 0.4875625))
  expect_identical(unique(summary$n_failed), 0L)

  draws[2L] <- list(NULL)
  draws[[3L]] <- rev(draws[[3L]])
  summary <- gllvmTMB:::.psi_bootstrap_summary(estimate, draws, 0.95)
  expect_identical(unique(summary$n_requested), 200L)
  expect_identical(unique(summary$n_admissible), 198L)
  expect_identical(unique(summary$n_failed), 2L)
  expect_identical(summary$lower, rep(NA_real_, 2L))
  expect_identical(summary$upper, rep(NA_real_, 2L))
})
