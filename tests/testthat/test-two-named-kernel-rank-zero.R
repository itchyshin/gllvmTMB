.two_named_kernel_zero_fixture <- function() {
  id <- paste0("g", seq_len(10L))
  distance <- abs(outer(seq_along(id), seq_along(id), `-`))
  K_left <- 0.65 ^ distance
  K_right <- (-0.45) ^ distance
  dimnames(K_left) <- dimnames(K_right) <- list(id, id)
  dat <- data.frame(group = factor(id), other = factor(id),
                    t1 = sin(seq_along(id)), t2 = cos(seq_along(id)))
  dat$t1[2L] <- NA_real_
  list(data = dat, left = K_left, right = K_right)
}

.two_named_kernel_zero_fit <- function(fixture, ranks, sigma = 0.25,
                                       right_group = "group", duplicate = "") {
  K_left <- fixture$left
  K_right <- fixture$right
  term <- function(rank, group, name, kernel) {
    if (rank == 0L) {
      sprintf("kernel_indep(%s, K = %s, name = '%s')", group, kernel, name)
    } else {
      sprintf("kernel_latent(%s, K = %s, name = '%s', d = %d, unique = TRUE)",
              group, kernel, name, rank)
    }
  }
  formula <- stats::as.formula(paste(
    "traits(t1, t2) ~ 1 +", term(ranks[1L], "group", "left", "K_left"),
    "+", term(ranks[2L], right_group, "right", "K_right"), duplicate
  ), env = environment())
  gllvmTMB(formula, fixture$data, family = gaussian(),
           unit = "group", cluster = "group", known_sigma_eps = sigma,
           missing = miss_control(response = "include"),
           control = gllvmTMBcontrol(se = FALSE), silent = TRUE)
}

test_that("two named Gaussian kernels retain their diagonals at rank zero", {
  fixture <- .two_named_kernel_zero_fixture()
  for (ranks in list(c(0L, 1L), c(1L, 0L), c(0L, 0L))) {
    fit <- .two_named_kernel_zero_fit(fixture, ranks)
    ll <- logLik(fit)
    expect_true(is.finite(as.numeric(ll)))
    expect_equal(attr(ll, "df"), 6L + 2L * sum(ranks))
    for (tier in which(ranks == 0L)) {
      name <- c("left", "right")[[tier]]
      total <- extract_Sigma(fit, level = name, part = "total")$Sigma
      uniqueness <- extract_Sigma(fit, level = name, part = "unique")$s
      expect_equal(unname(total), diag(unname(uniqueness)), tolerance = 1e-12)
      expect_error(extract_Sigma(fit, level = name, part = "shared"),
                   "has no shared latent component")
      expect_true(all(diag(total) > 0))
    }
  }
})

test_that("rank-zero named pairs enforce fixed positive SD and source separation", {
  fixture <- .two_named_kernel_zero_fixture()
  expect_error(.two_named_kernel_zero_fit(fixture, c(0L, 1L), sigma = NULL),
               "fixed observation SD")
  expect_error(.two_named_kernel_zero_fit(fixture, c(0L, 1L), sigma = 0),
               class = "gllvmTMB_exact_gaussian_unsupported")
  expect_error(.two_named_kernel_zero_fit(fixture, c(0L, 1L), right_group = "other"),
               "groupings must cross", class = "gllvmTMB_crossed_kernel_grouping")
  fixture$right <- fixture$left
  expect_error(.two_named_kernel_zero_fit(fixture, c(0L, 0L)),
               "distinct same-trait kernel patterns")
})

test_that("folded and explicit diagonals on the same named source are duplicates", {
  fixture <- .two_named_kernel_zero_fixture()
  expect_error(.two_named_kernel_zero_fit(
    fixture, c(0L, 1L),
    duplicate = "+ kernel_indep(group, K = K_right, name = 'right')"
  ), "Duplicate source-specific")
  expect_error(.two_named_kernel_zero_fit(
    fixture, c(0L, 0L),
    duplicate = "+ kernel_indep(group, K = K_right, name = 'left')"
  ), "Duplicate source-specific")
})
