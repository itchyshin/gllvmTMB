## Tests for Gaussian latent(..., unique = FALSE) communality and Heywood /
## near-zero uniqueness diagnostics. Refs #2289.

.collect_msgs_2289 <- function(expr) {
  msgs <- character()
  val <- NULL
  out <- utils::capture.output(
    val <- withCallingHandlers(
      expr,
      message = function(m) {
        msgs <<- c(msgs, conditionMessage(m))
        invokeRestart("muffleMessage")
      }
    )
  )
  list(value = val, messages = msgs, output = out)
}

.make_mock_heywood_obj_2289 <- function(
  Lambda_B,
  sigma_eps = 0.7,
  sd_B = NULL,
  diag_B = FALSE,
  dep_B = FALSE,
  family_id = 0L,
  known_sigma_eps = NULL,
  map_sigma_eps = FALSE
) {
  n_tr <- nrow(Lambda_B)
  tr_names <- if (!is.null(rownames(Lambda_B))) {
    rownames(Lambda_B)
  } else {
    paste0("t", seq_len(n_tr))
  }
  fids <- if (length(family_id) == 1L) rep(as.integer(family_id), n_tr) else as.integer(family_id)
  rep_list <- list(Lambda_B = Lambda_B)
  if (!is.null(sigma_eps)) rep_list$sigma_eps <- sigma_eps
  if (!is.null(sd_B)) rep_list$sd_B <- sd_B
  env_map <- if (isTRUE(map_sigma_eps)) {
    list(log_sigma_eps = factor(NA_integer_))
  } else {
    list()
  }
  list(
    n_traits = n_tr,
    trait_col = "trait",
    data = data.frame(trait = factor(tr_names, levels = tr_names)),
    use = list(rr_B = TRUE, diag_B = diag_B, dep_B = dep_B, rr_W = FALSE, diag_W = FALSE),
    tmb_data = list(
      family_id_vec = fids,
      trait_id = seq_len(n_tr) - 1L
    ),
    tmb_obj = list(env = list(map = env_map)),
    report = rep_list,
    known_sigma_eps = known_sigma_eps
  )
}

test_that("Heywood uniqueness screen flags near-zero uniqueness on Gaussian latent fits", {
  ## Mirrors the PBC Heywood regime (Refs #2289): platelet absorbs the LV
  ## while log-scale labs stay well below the Heywood threshold.
  Lam <- matrix(
    c(0.15, 0.05, -0.02, 0.12, 0.19, 0.09, 0.04, 92.958, -0.03),
    ncol = 1L,
    dimnames = list(
      c("bili", "chol", "albumin", "copper", "alk.phos", "ast", "trig", "platelet", "protime"),
      "LV1"
    )
  )
  obj <- .make_mock_heywood_obj_2289(Lam, sigma_eps = 0.6997, diag_B = FALSE)

  tiers <- gllvmTMB:::.gllvmTMB_heywood_uniqueness_tiers(obj)
  expect_length(tiers, 1L)
  expect_identical(tiers[[1L]]$level, "unit")
  expect_true(isTRUE(tiers[[1L]]$flagged[["platelet"]]))
  expect_false(any(tiers[[1L]]$flagged[names(tiers[[1L]]$flagged) != "platelet"]))
  expect_equal(
    unname(tiers[[1L]]$uniqueness[["platelet"]]),
    0.6997^2 / (92.958^2 + 0.6997^2),
    tolerance = 1e-10
  )
  expect_gt(tiers[[1L]]$communality[["platelet"]], 0.999)

  bp <- gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj)
  expect_s3_class(bp, "data.frame")
  expect_identical(bp$name, "uniqueness_unit_platelet")
  expect_identical(bp$kind, "heywood_uniqueness")

  ## Healthy Gaussian unique = FALSE fit: no flags
  Lam_ok <- matrix(c(0.8, 0.6, -0.5, 0.4), ncol = 1L)
  obj_ok <- .make_mock_heywood_obj_2289(Lam_ok, sigma_eps = 0.5, diag_B = FALSE)
  expect_null(gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_ok))

  ## Threshold boundary: uniqueness 9e-4 flagged, 1.1e-3 not flagged
  s2_flag <- (1 - 9e-4) / 9e-4
  s2_pass <- (1 - 1.1e-3) / 1.1e-3
  obj_thr_flag <- .make_mock_heywood_obj_2289(
    matrix(c(sqrt(s2_flag), 0.5, 0.4), ncol = 1L), sigma_eps = 1
  )
  obj_thr_pass <- .make_mock_heywood_obj_2289(
    matrix(c(sqrt(s2_pass), 0.5, 0.4), ncol = 1L), sigma_eps = 1
  )
  expect_identical(
    gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_thr_flag)$name,
    "uniqueness_unit_t1"
  )
  expect_null(gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_thr_pass))
})

test_that("Heywood uniqueness screen handles unique = TRUE, dep(), non-Gaussian, and known_sigma_eps", {
  ## unique = TRUE Gaussian Heywood (sd_B[1] = 0.01 -> uniqueness ~ 1e-4)
  Lam <- matrix(c(1.0, 0.6, -0.5), ncol = 1L)
  obj_u <- .make_mock_heywood_obj_2289(
    Lam, sigma_eps = 0.5, sd_B = c(0.01, 0.5, 0.5), diag_B = TRUE
  )
  bp_u <- gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_u)
  expect_identical(bp_u$name, "uniqueness_unit_t1")

  ## unique = TRUE healthy
  obj_u_ok <- .make_mock_heywood_obj_2289(
    Lam, sigma_eps = 0.5, sd_B = c(0.5, 0.5, 0.5), diag_B = TRUE
  )
  expect_null(gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_u_ok))

  ## Full-rank dep() must not be flagged as a latent Heywood case
  Lam_dep <- diag(c(100, 1, 1))
  obj_dep <- .make_mock_heywood_obj_2289(Lam_dep, sigma_eps = 0.5, dep_B = TRUE)
  expect_null(gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_dep))

  ## Non-Gaussian (Poisson) is skipped
  Lam_big <- matrix(c(100, 0.5, 0.4), ncol = 1L)
  obj_pois <- .make_mock_heywood_obj_2289(Lam_big, sigma_eps = 0.5, family_id = 2L)
  expect_null(gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_pois))

  ## known_sigma_eps = 0 (mapped off) is skipped; positive known_sigma_eps is screened
  obj_zero <- .make_mock_heywood_obj_2289(
    Lam_big, sigma_eps = 0, known_sigma_eps = 0, map_sigma_eps = TRUE
  )
  expect_null(gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_zero))

  obj_known <- .make_mock_heywood_obj_2289(
    Lam_big, sigma_eps = 0.5, known_sigma_eps = 0.5, map_sigma_eps = TRUE
  )
  expect_identical(
    gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_known)$name,
    "uniqueness_unit_t1"
  )
})

test_that("mixed-scale Gaussian latent(unique = FALSE) returns true communality and flags Heywood", {
  skip_on_cran()
  set.seed(2289)
  n <- 120L
  traits <- c("log_a", "log_b", "log_c", "log_d", "big_scale")
  z <- stats::rnorm(n)
  Y <- cbind(
    0.2 * z + stats::rnorm(n, sd = 0.7),
    -0.15 * z + stats::rnorm(n, sd = 0.7),
    0.1 * z + stats::rnorm(n, sd = 0.7),
    -0.1 * z + stats::rnorm(n, sd = 0.7),
    100 * z + stats::rnorm(n, sd = 20)
  )
  colnames(Y) <- traits
  df <- data.frame(
    y = as.vector(Y),
    unit = factor(rep(seq_len(n), times = length(traits))),
    trait = factor(rep(traits, each = n), levels = traits)
  )

  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(1 | unit, d = 1, unique = FALSE),
    data = df, trait = "trait", unit = "unit", family = stats::gaussian()
  )))

  sigma_eps <- as.numeric(fit$report$sigma_eps)[1L]
  L <- as.matrix(extract_loadings(fit))
  expected_c2 <- stats::setNames(
    rowSums(L^2) / (rowSums(L^2) + sigma_eps^2),
    traits
  )

  c2_auto <- suppressMessages(extract_communality(fit, level = "unit"))
  c2_none <- suppressMessages(extract_communality(
    fit, level = "unit", link_residual = "none"
  ))
  expect_equal(c2_auto, expected_c2, tolerance = 1e-10)
  expect_equal(c2_none, expected_c2, tolerance = 1e-10)
  expect_gt(c2_auto[["big_scale"]], 0.999)
  expect_true(all(c2_auto[traits != "big_scale"] < 0.5))

  ## fit_health and check_gllvmTMB flag the Heywood boundary without mutating boundary_flags
  expect_identical(fit$fit_health$convergence_status, "boundary")
  expect_identical(fit$convergence_status, "boundary")
  expect_false(isTRUE(fit$fit_health$converged))
  expect_true("heywood_uniqueness" %in% fit$fit_health$boundary_params$kind)
  expect_identical(fit$fit_health$boundary_flags, character(0))

  chk <- check_gllvmTMB(fit)
  expect_identical(chk$status[chk$component == "heywood_uniqueness_unit"], "WARN")
  expect_identical(chk$status[chk$component == "convergence_status"], "WARN")
  expect_true(any(chk$component == "boundary_flags" & chk$status == "WARN"))

  ## gllvmTMB_diagnose flags Heywood, does not report healthy, and deduplicates latent-only note
  dx_quiet <- gllvmTMB_diagnose(fit, verbose = FALSE)
  expect_equal(dx_quiet$communality_B, expected_c2, tolerance = 1e-10)
  expect_true(any(grepl("Heywood|uniqueness", dx_quiet$hints, ignore.case = TRUE)))

  dx_verb <- .collect_msgs_2289(gllvmTMB_diagnose(fit, verbose = TRUE))
  expect_false(any(grepl("Fit looks healthy", dx_verb$messages, fixed = TRUE)))
  latent_only <- grepl("is latent-only", dx_verb$messages, fixed = TRUE)
  expect_identical(sum(latent_only), 1L)
})

test_that("well-scaled Gaussian latent(unique = FALSE) and unique = TRUE behave cleanly", {
  skip_on_cran()
  set.seed(2290)
  n <- 100L
  traits <- c("t1", "t2", "t3", "t4")
  z <- stats::rnorm(n)
  lam_true <- c(0.8, 0.7, -0.6, 0.5)
  Y <- outer(z, lam_true) + matrix(stats::rnorm(n * 4L, sd = 0.6), n, 4L)
  colnames(Y) <- traits
  df <- data.frame(
    y = as.vector(Y),
    unit = factor(rep(seq_len(n), times = 4L)),
    trait = factor(rep(traits, each = n), levels = traits)
  )

  fit_shared <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(1 | unit, d = 1, unique = FALSE),
    data = df, trait = "trait", unit = "unit", family = stats::gaussian()
  )))
  sigma_eps <- as.numeric(fit_shared$report$sigma_eps)[1L]
  L <- as.matrix(extract_loadings(fit_shared))
  expected_c2 <- stats::setNames(
    rowSums(L^2) / (rowSums(L^2) + sigma_eps^2),
    traits
  )
  c2 <- suppressMessages(extract_communality(fit_shared, level = "unit"))
  expect_equal(c2, expected_c2, tolerance = 1e-10)
  expect_true(all(c2 > 0 & c2 < 0.99))

  expect_identical(fit_shared$fit_health$convergence_status, "converged")
  chk <- check_gllvmTMB(fit_shared)
  expect_identical(chk$status[chk$component == "heywood_uniqueness_unit"], "PASS")
  dx <- gllvmTMB_diagnose(fit_shared, verbose = FALSE)
  expect_length(dx$hints, 0L)

  ## unique = TRUE must still use diag(LL^T) / diag(LL^T + Psi) without adding sigma_eps^2
  fit_uniq <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(1 | unit, d = 1, unique = TRUE),
    data = df, trait = "trait", unit = "unit", family = stats::gaussian()
  )))
  Lu <- fit_uniq$report$Lambda_B
  sdu <- fit_uniq$report$sd_B
  c2_uniq <- suppressMessages(extract_communality(fit_uniq, level = "unit"))
  expect_equal(
    unname(c2_uniq),
    as.numeric(rowSums(Lu^2) / (rowSums(Lu^2) + sdu^2)),
    tolerance = 1e-10
  )
})

test_that("survival::pbc repro flags platelet Heywood and returns non-trivial communalities", {
  skip_on_cran()
  skip_if_not_installed("survival")
  set.seed(20261228)

  pbc_env <- new.env(parent = emptyenv())
  utils::data("pbc", package = "survival", envir = pbc_env)
  pbc <- pbc_env$pbc
  lab_cols <- c("bili", "chol", "albumin", "copper", "alk.phos", "ast", "trig", "platelet", "protime")
  pbc_cc <- pbc[stats::complete.cases(pbc[, c(lab_cols, "age", "stage")]), ]
  Y <- as.matrix(pbc_cc[, lab_cols])
  for (cl in c("bili", "chol", "copper", "alk.phos", "ast", "trig")) {
    Y[, cl] <- log(Y[, cl])
  }

  n <- nrow(Y)
  p <- ncol(Y)
  tr <- colnames(Y)
  df <- data.frame(
    y = as.vector(Y),
    unit = factor(rep(seq_len(n), times = p)),
    trait = factor(rep(tr, each = n), levels = tr)
  )

  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    y ~ 0 + trait + latent(1 | unit, d = 1, unique = FALSE),
    data = df, trait = "trait", unit = "unit", family = stats::gaussian()
  )))

  sigma_eps <- as.numeric(fit$report$sigma_eps)[1L]
  L <- as.matrix(extract_loadings(fit))
  expected_c2 <- stats::setNames(
    rowSums(L^2) / (rowSums(L^2) + sigma_eps^2),
    tr
  )
  c2 <- suppressMessages(extract_communality(fit, level = "unit"))
  expect_equal(c2, expected_c2, tolerance = 1e-10)
  expect_gt(c2[["platelet"]], 0.999)
  expect_true(all(c2[c("bili", "chol", "copper", "alk.phos", "ast", "trig")] < 0.2))

  expect_identical(fit$convergence_status, "boundary")
  chk <- check_gllvmTMB(fit)
  expect_identical(chk$status[chk$component == "heywood_uniqueness_unit"], "WARN")
  expect_match(chk$value[chk$component == "heywood_uniqueness_unit"], "platelet", fixed = TRUE)

  dx_verb <- .collect_msgs_2289(gllvmTMB_diagnose(fit, verbose = TRUE))
  expect_false(any(grepl("Fit looks healthy", dx_verb$messages, fixed = TRUE)))
  expect_identical(sum(grepl("is latent-only", dx_verb$messages, fixed = TRUE)), 1L)
  expect_true(any(grepl("platelet", dx_verb$value$hints, fixed = TRUE)))
  expect_true(any(grepl("Heywood", dx_verb$output, fixed = TRUE)))
  expect_true(any(grepl("platelet", dx_verb$output, fixed = TRUE)))
  expect_true(any(grepl("platelet", dx_verb$value$sanity$heywood_uniqueness, fixed = TRUE)))
})

test_that("Heywood cut uses uniqueness share psi_j / (lambda_j'lambda_j + psi_j + sigma_eps^2)", {
  ## Construct a unique = TRUE case where psi_j / (s + psi_j) > 1e-3,
  ## while psi_j / (s + psi_j + sigma_eps^2) < 1e-3.
  Lam <- matrix(c(1.0, 0.5, 0.4), ncol = 1L)
  psi1 <- 0.0012
  sd1 <- sqrt(psi1)
  sigma_eps <- 1.0
  obj <- .make_mock_heywood_obj_2289(
    Lam, sigma_eps = sigma_eps, sd_B = c(sd1, 0.5, 0.5), diag_B = TRUE
  )
  tiers <- gllvmTMB:::.gllvmTMB_heywood_uniqueness_tiers(obj)
  expect_length(tiers, 1L)
  expected_u1 <- psi1 / (1.0^2 + psi1 + sigma_eps^2)
  expect_equal(unname(tiers[[1L]]$uniqueness[["t1"]]), expected_u1, tolerance = 1e-12)
  expect_true(isTRUE(tiers[[1L]]$flagged[["t1"]]))
  expect_false(isTRUE(tiers[[1L]]$flagged[["t2"]]))

  ## Same raw psi1 = 0.0012 on a smaller-scale trait (s = 0.04, sigma_eps = 0.2)
  ## has uniqueness share > 1e-3 and must NOT fire.
  Lam_small <- matrix(c(0.2, 0.2, 0.2), ncol = 1L)
  obj_small <- .make_mock_heywood_obj_2289(
    Lam_small, sigma_eps = 0.2, sd_B = c(sd1, 0.2, 0.2), diag_B = TRUE
  )
  expect_null(gllvmTMB:::.gllvmTMB_heywood_uniqueness_params(obj_small))
})
