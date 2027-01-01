## Issue #1831: a fitted slope correlation at -1 or 1 is a boundary estimate,
## and used to be left out of the boundary flags.

.issue_1831_fit <- function(data, tree) {
  suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + (0 + trait):x + phylo_indep(1 + x | species, tree = tree),
    data = data, trait = "trait", unit = "site", cluster = "species"
  )))
}

test_that("each reported slope correlation is screened (#1831)", {
  object <- function(...) list(report = list(...), use = list())
  screened <- function(...) {
    gllvmTMB:::.gllvmTMB_slope_correlation_params(object(...))$name
  }
  R <- diag(4)
  R[1, 2] <- R[2, 1] <- 0.3
  expect_null(screened(cor_b = 0.99, cor_b_mat = R, cor_spde_field = R))
  expect_null(screened(cor_b = NaN))
  expect_identical(screened(cor_b = -0.999), "cor_b")
  expect_identical(screened(cor_spde_b = 0.999), "cor_spde_b")
  R[3, 4] <- R[4, 3] <- -0.9999
  expect_identical(screened(cor_b_mat = R), "cor_b_mat")
  expect_identical(screened(cor_spde_field = R), "cor_spde_field")
  ## `boundary_flags` decides whether the automatic warm restart runs, so a
  ## correlation listed there would change estimates.
  expect_length(
    gllvmTMB:::.gllvmTMB_boundary_flags(object(cor_b = -0.999, cor_b_mat = R)),
    0L
  )
})

test_that("a phylo_indep slope fit with correlation 1 is a boundary fit (#1831)", {
  skip_on_cran()
  skip_if_not_installed("ape")
  set.seed(11)
  ng <- 40L
  g <- rep(seq_len(ng), each = 5L)
  ## Draws that keep the random stream of the fixture in the issue.
  rnorm(ng)
  for (t in 1:2) rnorm(length(g))
  tree <- ape::rcoal(ng)
  tree$tip.label <- paste0("s", seq_len(ng))
  b <- as.numeric(t(chol(ape::vcv(tree, corr = TRUE))) %*% rnorm(ng))
  data <- do.call(rbind, lapply(1:2, function(t) {
    x <- rnorm(length(g))
    data.frame(
      species = factor(paste0("s", g), levels = tree$tip.label),
      site = factor(seq_along(g)), trait = paste0("t", t), x = x,
      value = t + 0.5 * x + b[g] * (1 + 0.9 * x) + rnorm(length(g), 0, 0.6)
    )
  }))
  fit <- .issue_1831_fit(data, tree)
  expect_gt(fit$report$cor_b_mat[1, 2], 0.995)
  expect_true("cor_b_mat" %in% fit$fit_health$boundary_params$name)
  ## The likelihood is flat near correlation 1, so round-off decides whether
  ## nlminb() stops with code 0 or 1: changing the data by one part in 1e13 gave
  ## code 1 in 12 of 30 fits. Code 1 reads "not_converged" whatever the
  ## correlation is, so the fitted status is checked against the code.
  expect_true(fit$opt$convergence %in% 0:1)
  expect_identical(
    fit$convergence_status,
    if (fit$opt$convergence == 0L) "boundary" else "not_converged"
  )
  ## Whichever code this machine gives, the flagged correlation alone must turn
  ## an otherwise clean fit into a boundary fit.
  expect_identical(
    gllvmTMB:::.gllvmTMB_convergence_status(
      optimizer_converged = TRUE, obj_val = fit$opt$objective,
      premature_termination = FALSE, relative_gradient = 0,
      n_boundary = nrow(fit$fit_health$boundary_params),
      pd_hessian = TRUE, se_nonfinite = FALSE
    ),
    "boundary"
  )
  expect_length(fit$fit_health$boundary_flags, 0L)
  chk <- suppressWarnings(suppressMessages(check_gllvmTMB(fit)))
  row <- chk[chk$component == "boundary_flags", ]
  expect_identical(as.character(row$status), "WARN")
  expect_identical(as.character(row$value), "boundary_cor_b_mat")
})

test_that("a moderate slope correlation stays converged (#1831)", {
  skip_on_cran()
  skip_if_not_installed("ape")
  set.seed(5)
  ng <- 150L
  g <- rep(seq_len(ng), each = 6L)
  tree <- ape::rcoal(ng)
  tree$tip.label <- paste0("s", seq_len(ng))
  L <- t(chol(ape::vcv(tree, corr = TRUE)))
  data <- do.call(rbind, lapply(1:2, function(t) {
    b0 <- as.numeric(L %*% rnorm(ng))
    e <- as.numeric(L %*% rnorm(ng))
    b1 <- 0.9 * (0.3 * b0 + sqrt(1 - 0.3^2) * e)
    x <- rnorm(length(g))
    data.frame(
      species = factor(paste0("s", g), levels = tree$tip.label),
      site = factor(seq_along(g)), trait = paste0("t", t), x = x,
      value = t + 0.5 * x + b0[g] + b1[g] * x + rnorm(length(g), 0, 0.6)
    )
  }))
  fit <- .issue_1831_fit(data, tree)
  expect_identical(fit$convergence_status, "converged")
  expect_length(fit$fit_health$boundary_flags, 0L)
})
