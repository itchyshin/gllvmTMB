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

test_that("namespace-qualified latent is refused on traits() wide path (#2056)", {
  skip_if_not_installed("tidyr")
  withr::local_envvar(c("_R_CHECK_LENGTH_1_CONDITION_" = "true"))
  df <- data.frame(
    a = c(1, 2, 3),
    b = c(1.1, 2.2, 3.3),
    c = c(0.5, 1.5, 2.5),
    unit = factor(c("u1", "u2", "u3"))
  )
  f <- traits(a, b, c) ~ 1 + gllvmTMB::latent(1 | unit, d = 1)
  expect_error(
    gllvmTMB:::rewrite_traits_lhs(f, data = df),
    "Covariance keywords must not be namespace-qualified",
    fixed = TRUE
  )
  expect_error(
    gllvmTMB:::rewrite_traits_lhs(f, data = df),
    "latent",
    fixed = TRUE
  )
})

test_that("namespace-qualified unique is refused on traits() wide path (#2056)", {
  skip_if_not_installed("tidyr")
  withr::local_envvar(c("_R_CHECK_LENGTH_1_CONDITION_" = "true"))
  df <- data.frame(
    a = c(1, 2),
    b = c(3, 4),
    unit = factor(c("u1", "u2"))
  )
  f <- traits(a, b) ~ 1 + gllvmTMB::unique(1 | unit)
  expect_error(
    gllvmTMB:::rewrite_traits_lhs(f, data = df),
    "Covariance keywords must not be namespace-qualified",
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

test_that("gllvmTMB() itself refuses a namespace-qualified keyword (#2056)", {
  df <- expand.grid(unit = factor(1:6), trait = factor(c("a", "b", "c")))
  df$value <- seq_len(nrow(df)) / 10
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + gllvmTMB::latent(0 + trait | unit, d = 1),
      data = df, unit = "unit"
    ),
    class = "gllvmTMB_namespaced_covstruct_keyword"
  )
})

test_that("another package's function is not taken for a keyword (#2056)", {
  expect_no_error(
    gllvmTMB:::.gllvmTMB_reject_namespaced_covstruct_keywords(
      quote(0 + trait + base::diag(x))
    )
  )
  expect_error(
    gllvmTMB:::.gllvmTMB_reject_namespaced_covstruct_keywords(
      quote(0 + trait + gllvmTMB::diag(0 + trait | unit))
    ),
    class = "gllvmTMB_namespaced_covstruct_keyword"
  )
})

test_that("namespace-qualified scalar() is refused on long and traits() data (#2056)", {
  df <- expand.grid(unit = factor(1:6), trait = factor(c("a", "b", "c")))
  df$value <- seq_len(nrow(df)) / 10
  expect_error(
    gllvmTMB(
      value ~ 0 + trait + gllvmTMB::scalar(0 + trait | unit),
      data = df, unit = "unit"
    ),
    class = "gllvmTMB_namespaced_covstruct_keyword"
  )
  wide <- data.frame(a = 1:6 / 10, b = 6:1 / 10, unit = factor(1:6))
  expect_error(
    gllvmTMB(
      traits(a, b) ~ 1 + gllvmTMB::scalar(1 | unit),
      data = wide, unit = "unit"
    ),
    class = "gllvmTMB_namespaced_covstruct_keyword"
  )
})

test_that("every exported covariance keyword is refused with the prefix (#2056)", {
  exported <- grep(
    "^(latent|indep|dep|scalar|slope|spde|meta|meta_V|meta_known_V|column_coef|(phylo|animal|kernel|spatial|temporal)(_(scalar|unique|indep|dep|latent|rr|slope|coef))?)$",
    getNamespaceExports("gllvmTMB"),
    value = TRUE
  )
  expect_true(all(c("scalar", "latent", "kernel_dep") %in% exported))
  for (kw in exported) {
    term <- as.call(list(call("::", as.name("gllvmTMB"), as.name(kw)), quote(x)))
    expect_error(
      gllvmTMB:::.gllvmTMB_abort_namespaced_covstruct_call(term),
      class = "gllvmTMB_namespaced_covstruct_keyword",
      info = kw
    )
  }
})
