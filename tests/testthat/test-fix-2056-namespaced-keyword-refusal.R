test_that("namespace-qualified phylo_latent is refused clearly (#2056)", {
  withr::local_envvar(c("_R_CHECK_LENGTH_1_CONDITION_" = "true"))
  f <- y ~ 0 + trait + gllvmTMB::phylo_latent(species, d = 1, tree = tree)
  expect_error(
    gllvmTMB:::parse_multi_formula(f),
    "Covariance keywords must not be namespace-qualified",
    fixed = TRUE
  )
  expect_error(
    gllvmTMB:::parse_multi_formula(f),
    "phylo_latent",
    fixed = TRUE
  )
})

test_that("another namespace-qualified keyword is refused (#2056)", {
  withr::local_envvar(c("_R_CHECK_LENGTH_1_CONDITION_" = "true"))
  f <- value ~ 0 + trait + gllvmTMB::latent(0 + trait | unit, d = 1)
  expect_error(
    gllvmTMB:::parse_multi_formula(f),
    "latent",
    fixed = TRUE
  )
})

test_that("unqualified phylo_latent still parses (#2056)", {
  withr::local_envvar(c("_R_CHECK_LENGTH_1_CONDITION_" = "true"))
  f <- y ~ 0 + trait + phylo_latent(species, d = 1, tree = tree)
  expect_no_error(parsed <- gllvmTMB:::parse_multi_formula(f))
  expect_type(parsed, "list")
  expect_true("covstructs" %in% names(parsed))
  expect_true("fixed" %in% names(parsed))
})

test_that("namespaced fixed-effect calls are unchanged from main (#1966)", {
  withr::local_envvar(c("_R_CHECK_LENGTH_1_CONDITION_" = "true"))
  skip_if_not_installed("splines")
  f <- value ~ 0 + trait + splines::ns(x, 2)
  expect_error(
    gllvmTMB:::parse_multi_formula(f),
    "the condition has length > 1"
  )
})