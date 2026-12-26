test_that("subtracted random intercepts are rejected rather than added", {
  cases <- list(
    y ~ x - (1 | batch),
    y ~ x + (1 | batch) - (1 | batch),
    y ~ -(1 | batch),
    y ~ -(a + (1 | g)),
    y ~ x - (a + (1 | g)),
    y ~ x + (a - (1 | g)),
    y ~ x - (((1 | batch)))
  )

  for (f in cases) {
    expect_error(
      gllvmTMB:::parse_multi_formula(f),
      "subtracted random-effect",
      class = "gllvmTMB_subtracted_covstruct",
      info = deparse(f)
    )
  }
})

test_that("subtraction is rejected for every canonical covariance keyword", {
  cases <- list(
    y ~ x - rr(0 + trait | site, d = 1),
    y ~ x - diag(0 + trait | site),
    y ~ x - propto(0 + trait | species, vcv = V),
    y ~ x - equalto(0 + trait | species, vcv = V),
    y ~ x - spde(0 + trait | site, mesh = mesh),
    y ~ x - phylo_rr(species, d = 1, tree = tree),
    y ~ x - phylo_slope(x | trait, tree = tree),
    y ~ x - (z + rr(0 + trait | site, d = 1)),
    y ~ -(a + diag(0 + trait | site)),
    y ~ x + diag(0 + trait | site) - diag(0 + trait | site)
  )

  for (f in cases) {
    expect_error(
      gllvmTMB:::parse_multi_formula(f),
      "subtracted random-effect",
      class = "gllvmTMB_subtracted_covstruct",
      info = deparse(f)
    )
  }
})

test_that("subtracted covariance arguments are not evaluated", {
  evaluated <- FALSE
  get_rank <- function() {
    evaluated <<- TRUE
    1
  }

  expect_error(
    gllvmTMB:::parse_multi_formula(
      y ~ x - rr(0 + trait | site, d = get_rank())
    ),
    class = "gllvmTMB_subtracted_covstruct"
  )
  expect_false(evaluated)
})

test_that("expanded latent covariance terms respect their enclosing sign", {
  withr::local_options(
    gllvmTMB.quiet_grammar_notes = TRUE,
    lifecycle_verbosity = "quiet"
  )
  f <- gllvmTMB:::desugar_brms_sugar(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  )

  parsed <- gllvmTMB:::parse_multi_formula(f)
  expect_identical(
    vapply(parsed$covstructs, `[[`, character(1), "kind"),
    c("rr", "diag")
  )

  ## Subtract the entire expanded RHS, including the automatic diagonal.
  f[[3L]] <- call("-", quote(x), f[[3L]])
  expect_error(
    gllvmTMB:::parse_multi_formula(f),
    "subtracted random-effect",
    class = "gllvmTMB_subtracted_covstruct"
  )
})

test_that("fixed-effect subtraction and intercept removal are unchanged", {
  parsed <- gllvmTMB:::parse_multi_formula(y ~ x - z)
  expect_identical(parsed$fixed[[3L]], quote(x - z))
  expect_length(parsed$covstructs, 0L)

  parsed <- gllvmTMB:::parse_multi_formula(y ~ x - 1 + (1 | batch))
  expect_identical(parsed$fixed[[3L]], quote(x - 1))
  expect_length(parsed$covstructs, 1L)
  expect_identical(parsed$covstructs[[1L]]$kind, "re_int")
  expect_identical(parsed$covstructs[[1L]]$group, quote(batch))

  parsed <- gllvmTMB:::parse_multi_formula(
    y ~ 0 + trait + diag(0 + trait | site)
  )
  expect_identical(parsed$fixed[[3L]], quote(0 + trait))
  expect_length(parsed$covstructs, 1L)
  expect_identical(parsed$covstructs[[1L]]$kind, "diag")
})

test_that("ordinary fixed-effect calls are not reclassified on subtraction", {
  parsed <- gllvmTMB:::parse_multi_formula(
    y ~ x + unique(z) - unique(z) - log(w) - base::diag(M)
  )

  expect_identical(
    parsed$fixed[[3L]],
    quote(x + unique(z) - unique(z) - log(w) - base::diag(M))
  )
  expect_length(parsed$covstructs, 0L)
})

test_that("nested subtraction uses the effective sign of a covariance term", {
  parsed <- gllvmTMB:::parse_multi_formula(
    y ~ x - (z - (1 | batch))
  )

  expect_identical(parsed$fixed[[3L]], quote(x - z))
  expect_length(parsed$covstructs, 1L)
  expect_identical(parsed$covstructs[[1L]]$kind, "re_int")
  expect_identical(parsed$covstructs[[1L]]$group, quote(batch))
})

test_that("additive random effects and covariance structures retain their order", {
  parsed <- gllvmTMB:::parse_multi_formula(
    y ~ x - z + (1 | batch) + rr(0 + trait | site, d = 1) +
      diag(0 + trait | site)
  )

  expect_identical(parsed$fixed[[3L]], quote(x - z))
  expect_identical(
    vapply(parsed$covstructs, `[[`, character(1), "kind"),
    c("re_int", "rr", "diag")
  )
  expect_identical(parsed$covstructs[[2L]]$extra$d, 1)
  expect_identical(parsed$covstructs[[2L]]$group, quote(site))
})
