test_that("non-unique-variance rows reject trait and kernel selectors", {
  table <- data.frame(
    prior = c("normal(0,2)", "ridge(4)", "gamma(1,2)"),
    class = c("fixef", "loading", "residual_sd"),
    coef = c("beta", "all", "(Intercept)"),
    dpar = c("mu", "mu", "sigma"),
    scale = c("link", "loading_coef", "natural_sd"),
    stringsAsFactors = FALSE
  )
  message <- "trait and kernel selectors are only supported for unique_variance rows"

  for (i in seq_len(nrow(table))) {
    row <- table[i, , drop = FALSE]
    expect_error(.gllvmTMB_parse_prior_table(transform(row, trait = "trait1")),
                 message)
    expect_error(.gllvmTMB_parse_prior_table(transform(row, kernel = "phy")),
                 message)
    scoped <- transform(row, trait = "trait1", kernel = "phy")
    expect_error(.gllvmTMB_adapt_prior_table(gllvmTMBcontrol(priors = scoped)),
                 message)
  }
})

test_that("empty selectors resolve identically to omitted selectors", {
  table <- data.frame(
    prior = c("normal(0,2)", "ridge(4)", "gamma(1,2)"),
    class = c("fixef", "loading", "residual_sd"),
    coef = c("beta", "all", "(Intercept)"),
    dpar = c("mu", "mu", "sigma"),
    scale = c("link", "loading_coef", "natural_sd"),
    stringsAsFactors = FALSE
  )
  empty <- transform(table, trait = "", kernel = "")
  expect_identical(.gllvmTMB_parse_prior_table(empty),
                   .gllvmTMB_parse_prior_table(table))

  adapted <- .gllvmTMB_adapt_prior_table(gllvmTMBcontrol(priors = empty))
  expect_identical(adapted$fixed_effect_priors$coefficient, "beta")
  expect_equal(adapted$loading_ridge, 0.5)
  expect_equal(adapted$residual_sd_prior$rate, 2)

  expect_error(.gllvmTMB_parse_prior_table(transform(empty, trait = NA_character_)),
               "nonmissing character rows")
  expect_error(.gllvmTMB_parse_prior_table(transform(empty, kernel = NA_character_)),
               "nonmissing character rows")
})

test_that("unique-variance selectors remain valid in mixed prior tables", {
  table <- data.frame(
    prior = c("normal(0,2)", "gamma(2,3.6)"),
    class = c("fixef", "unique_variance"),
    coef = c("beta", ""),
    scale = c("link", "natural_sd"),
    trait = c("", "trait1"),
    kernel = c("", "phy"),
    stringsAsFactors = FALSE
  )
  adapted <- .gllvmTMB_adapt_prior_table(gllvmTMBcontrol(priors = table))
  expect_identical(adapted$fixed_effect_priors$coefficient, "beta")
  expect_identical(adapted$kernel_psi_sd_prior$trait, "trait1")
  expect_identical(adapted$kernel_psi_sd_prior$kernel, "phy")
  expect_equal(adapted$kernel_psi_sd_prior$rate, 1.8)

  table$kernel[[2L]] <- ""
  rows <- .gllvmTMB_parse_prior_table(table)
  expect_identical(rows[[2L]]$trait, "trait1")
  expect_identical(rows[[2L]]$kernel, "")

  table$trait[[2L]] <- ""
  expect_error(.gllvmTMB_parse_prior_table(table), "nonempty trait")
})
