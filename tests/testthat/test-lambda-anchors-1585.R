## Focused unit tests for itchyshin/gllvmTMB#1585 approved decision:
##  1. confirmatory_lambda() defaults to zeros-only (no +1 anchors); explicit
##     anchors and NULL auto-pick remain opt-in.
##  2. suggest_lambda_constraint(convention = "pin_top_one") is opt-in and
##     warns that +1 anchors add an extra restriction because latent axes
##     already have unit variance.
##  3. Varimax-frame pins warn when a trait loses its only estimable loading
##     under lower-triangular packing only if no column order avoids it (the
##     columns are reordered otherwise);
##     .gllvmTMB_boundary_flags() skips pinned diagonals; mapped theta_rr_B
##     starts free loadings below a 0-pinned diagonal off zero and unmaps
##     cleanly for svd-restart checks.

test_that("confirmatory_lambda() defaults to zeros-only with opt-in anchors (#1585)", {
  species <- c("A1", "A2", "A3", "B1", "B2", "B3", "C1", "C2")
  group   <- c(rep("A", 3), rep("B", 3), rep("C", 2))

  expect_identical(formals(confirmatory_lambda)$anchors, NA)

  M_default <- confirmatory_lambda(
    species  = species,
    group    = group,
    d        = 2L,
    loads_on = list(A = 1L, B = 2L)
  )
  expect_false(any(M_default == 1, na.rm = TRUE))
  expect_equal(M_default[1:3, 2], c(A1 = 0, A2 = 0, A3 = 0))
  expect_equal(M_default[4:6, 1], c(B1 = 0, B2 = 0, B3 = 0))
  expect_true(all(is.na(M_default[1:3, 1])))
  expect_true(all(is.na(M_default[4:6, 2])))
  expect_true(all(is.na(M_default[7:8, ])))

  ## Explicit NA matches the default.
  expect_identical(
    M_default,
    confirmatory_lambda(
      species  = species,
      group    = group,
      d        = 2L,
      loads_on = list(A = 1L, B = 2L),
      anchors  = NA
    )
  )

  ## Opt-in explicit vector and NULL auto-pick apply +1 anchors.
  M_explicit <- confirmatory_lambda(
    species  = species,
    group    = group,
    d        = 2L,
    loads_on = list(A = 1L, B = 2L),
    anchors  = c("A2", "B3")
  )
  expect_equal(M_explicit["A2", 1], 1)
  expect_equal(M_explicit["B3", 2], 1)
  expect_equal(sum(M_explicit == 1, na.rm = TRUE), 2L)

  M_auto <- confirmatory_lambda(
    species  = species,
    group    = group,
    d        = 2L,
    loads_on = list(A = 1L, B = 2L),
    anchors  = NULL
  )
  expect_equal(M_auto["A1", 1], 1)
  expect_equal(M_auto["B1", 2], 1)
  expect_equal(sum(M_auto == 1, na.rm = TRUE), 2L)
})

test_that("suggest_lambda_constraint(convention = 'pin_top_one') is opt-in and warns (#1585)", {
  d <- data.frame(
    trait = factor(rep(paste0("t", 1:4), 4)),
    site  = factor(rep(paste0("s", 1:4), each = 4)),
    value = seq_len(16) / 16
  )
  form <- value ~ 0 + trait + latent(0 + trait | site, d = 2)

  ## Default convention is lower_triangular and emits no warning.
  expect_no_warning(
    res_def <- suggest_lambda_constraint(form, data = d, unit = "site")
  )
  expect_identical(res_def$convention, "lower_triangular")
  expect_false(any(res_def$constraint == 1, na.rm = TRUE))

  expect_no_warning(
    res_none <- suggest_lambda_constraint(
      form, data = d, unit = "site", convention = "none"
    )
  )
  expect_true(all(is.na(res_none$constraint)))

  ## pin_top_one is opt-in and warns about the extra restriction on
  ## unit-variance latent axes.
  warns <- character()
  res_pin <- withCallingHandlers(
    suggest_lambda_constraint(
      form, data = d, unit = "site", convention = "pin_top_one"
    ),
    warning = function(w) {
      warns <<- c(warns, conditionMessage(w))
      invokeRestart("muffleWarning")
    }
  )
  expect_length(warns, 1L)
  expect_match(warns[1L], "extra restriction", ignore.case = TRUE)
  expect_match(warns[1L], "unit variance", ignore.case = TRUE)
  expect_equal(res_pin$constraint[1L, 1L], 1)
  expect_equal(res_pin$n_pins, 1L)
  expect_match(res_pin$note, "unit variance", ignore.case = TRUE)

  ## suggest_lambda_constraints() forwards the warning when pin_top_one is
  ## explicitly requested in methods.
  expect_warning(
    cmp <- suggest_lambda_constraints(
      form, data = d, unit = "site",
      methods = c("lower_triangular", "pin_top_one")
    ),
    "unit variance"
  )
  expect_identical(cmp$recommended_method, "lower_triangular")
})

test_that("varimax-frame pins are reordered when that keeps every loading (#1585)", {
  Lambda <- matrix(c(0.1, 0.8, 0.7, 0.1), nrow = 2L, byrow = TRUE)
  trait_names <- c("trait_1", "trait_2")
  mock_fit <- structure(
    list(
      use = list(rr_B = TRUE),
      d_B = 2L,
      n_traits = 2L,
      trait_col = "trait",
      data = data.frame(trait = factor(trait_names, levels = trait_names))
    ),
    class = "gllvmTMB_multi"
  )

  testthat::local_mocked_bindings(
    getLoadings = function(object, level, rotate) Lambda,
    .standardize_loadings_by_total_variance = function(fit, Lambda, level) Lambda,
    rotate_loadings = function(fit, level, method) list(T = diag(2L)),
    .loading_delta_at_mle = function(fit, internal_level, loading_scale, T_mat) {
      list(Lambda = Lambda, se = matrix(0.05, 2L, 2L))
    },
    .package = "gllvmTMB"
  )

  for (convention in c("varimax_threshold", "wald_retention")) {
    expect_message(
      out <- suggest_lambda_constraint(
        mock_fit, convention = convention,
        threshold = 0.3, retention_prob = 0.9
      ),
      "Reordered the columns"
    )
    ## The returned matrix is the reordered one, labels moving with columns.
    expect_identical(colnames(out$constraint), c("f2", "f1"))
    expect_identical(
      unname(out$constraint),
      matrix(c(NA, 0, 0, NA), nrow = 2L)
    )
    expect_length(
      gllvmTMB:::.lambda_unestimable_rows(out$constraint),
      0L
    )
    expect_match(out$note, "reordered")
  }

  ## Minimising unestimable rows must take precedence over upper-triangle NAs
  ## when two permutations tie on upper-triangle NAs (K = 4 regression).
  M4 <- rbind(
    c(0,  NA, NA, NA),
    c(0,  0,  0,  NA),
    c(NA, NA, NA, 0),
    c(NA, NA, NA, NA)
  )
  ord4 <- gllvmTMB:::.lambda_engine_frame_order(M4)
  expect_length(
    gllvmTMB:::.lambda_unestimable_rows(M4[, ord4, drop = FALSE]),
    0L
  )
})

test_that("boundary flags skip pinned diagonal loadings but flag collapsed free ones (#1585)", {
  M_pin <- matrix(NA_real_, nrow = 4L, ncol = 2L)
  M_pin[2L, 2L] <- 0

  mock_fit <- list(
    use = list(rr_B = TRUE, rr_W = TRUE),
    d_B = 2L,
    d_W = 2L,
    report = list(
      Lambda_B = matrix(c(0.8, 0.7, 0.0, 0.0, 0.0, 0.0, 0.9, 0.8), nrow = 4L),
      Lambda_W = matrix(c(0.8, 0.7, 0.0, 0.0, 0.0, 0.0, 0.9, 0.8), nrow = 4L)
    ),
    lambda_constraint = list(B = M_pin, W = M_pin)
  )

  ## Both [2, 2] diagonals are 0 because the user pinned them: no boundary flag.
  flags_pinned <- gllvmTMB:::.gllvmTMB_boundary_flags(mock_fit)
  expect_false("near_zero_B_loading" %in% flags_pinned)
  expect_false("near_zero_W_loading" %in% flags_pinned)

  ## Dropping the constraint turns the zero diagonals into free boundary hits.
  mock_free <- mock_fit
  mock_free$lambda_constraint <- NULL
  flags_free <- gllvmTMB:::.gllvmTMB_boundary_flags(mock_free)
  expect_true("near_zero_B_loading" %in% flags_free)
  expect_true("near_zero_W_loading" %in% flags_free)

  ## A free diagonal collapsing while another diagonal is pinned is still caught.
  mock_mixed <- mock_fit
  mock_mixed$report$Lambda_B[1L, 1L] <- 0
  flags_mixed <- gllvmTMB:::.gllvmTMB_boundary_flags(mock_mixed)
  expect_true("near_zero_B_loading" %in% flags_mixed)
  expect_false("near_zero_W_loading" %in% flags_mixed)
})

test_that("mapped theta_rr_B starts free loadings below a 0-pinned diagonal at 0.5 and unmaps cleanly (#1585)", {
  tr  <- paste0("trait_", 1:6)
  grp <- rep(c("A", "B"), each = 3L)
  M0 <- confirmatory_lambda(tr, grp, d = 2L, loads_on = list(A = 1L, B = 2L))
  expect_equal(M0[2L, 2L], 0)

  ## Default TMB init has 0.5 on the diagonal and 0 in the strict lower triangle.
  theta_default <- c(0.5, 0.5, rep(0, 9L))
  packed <- gllvmTMB:::lambda_packed_map(M0, n_traits = 6L, rank = 2L,
                                         theta_init = theta_default)

  ## Pinned diagonal [2, 2] stays mapped off at 0; free entries below it
  ## (rows 4:6 on axis 2, 0-based rows 3:5, col 1) move off 0 to 0.5.
  idx_diag2 <- gllvmTMB:::lambda_packed_index(1L, 1L, p = 6L, rank = 2L)
  expect_true(is.na(packed$map[idx_diag2]))
  expect_equal(packed$init[idx_diag2], 0)

  for (r0 in 3:5) {
    idx <- gllvmTMB:::lambda_packed_index(r0, 1L, p = 6L, rank = 2L)
    expect_false(is.na(packed$map[idx]))
    expect_equal(packed$init[idx], 0.5)
  }

  ## .gllvmTMB_theta_unmap() restores the full packed vector under the map
  ## (as used by the svd-restart runaway guard under a mapped theta_rr_B).
  n_free <- nlevels(packed$map)
  free_vals <- seq_len(n_free) / 10
  full <- gllvmTMB:::.gllvmTMB_theta_unmap(free_vals, packed$map, packed$init)
  expect_length(full, length(theta_default))
  expect_equal(full[is.na(packed$map)], packed$init[is.na(packed$map)])
  expect_equal(full[!is.na(packed$map)], free_vals)
})

test_that("a loss no column order can fix still warns (#1585)", {
  ## Neither trait 1 nor trait 2 loads on anything: no order helps.
  Lambda <- matrix(c(0.1, 0.1,
                     0.8, 0.1,
                     0.1, 0.7), nrow = 3L, byrow = TRUE)
  trait_names <- paste0("trait_", 1:3)
  mock_fit <- structure(
    list(
      use = list(rr_B = TRUE),
      d_B = 2L,
      n_traits = 3L,
      trait_col = "trait",
      data = data.frame(trait = factor(trait_names, levels = trait_names))
    ),
    class = "gllvmTMB_multi"
  )
  testthat::local_mocked_bindings(
    getLoadings = function(object, level, rotate) Lambda,
    .standardize_loadings_by_total_variance = function(fit, Lambda, level) Lambda,
    .package = "gllvmTMB"
  )
  expect_warning(
    out <- suggest_lambda_constraint(
      mock_fit, convention = "varimax_threshold", threshold = 0.3
    ),
    "trait_1.*no estimated loading"
  )
  expect_identical(colnames(out$constraint), c("f1", "f2"))
})
