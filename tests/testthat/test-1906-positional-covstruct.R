## #1906: indep()/latent()/gaussian() as positional args after the formula must
## not surface as an opaque length-12 logical coercion.

test_that("#1906 positional covstruct/family args yield a gllvmTMB cli error", {
  set.seed(1126)
  sim <- simulate_site_trait(
    n_sites = 12,
    n_species = 4,
    n_traits = 2,
    mean_species_per_site = 3,
    n_predictors = 0,
    seed = 1126
  )
  err <- expect_error(
    gllvmTMB(
      value ~ 1,
      indep(),
      latent(1 | site, d = 1),
      gaussian(),
      data = sim$data
    ),
    class = "gllvmTMB_misplaced_covstruct",
    regexp = "formula"
  )
  ## `data` is fine here: only the slots that received a term are named.
  msg <- conditionMessage(err)
  expect_match(msg, "`trait` must be a single column name", fixed = TRUE)
  expect_match(msg, "`unit_obs` must be a single column name", fixed = TRUE)
  expect_no_match(msg, "`data` must be", fixed = TRUE)
  expect_no_match(msg, "`cluster` must be", fixed = TRUE)
})

test_that("#1906 a non-data-frame `data` is the only argument named", {
  err <- expect_error(
    gllvmTMB(value ~ 0 + trait, data = list(value = 1), unit = "site"),
    class = "gllvmTMB_misplaced_covstruct"
  )
  expect_match(conditionMessage(err), "`data` must be a <data.frame>", fixed = TRUE)
  expect_no_match(conditionMessage(err), "single column name", fixed = TRUE)
})
