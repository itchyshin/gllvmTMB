test_that("duplicate (unit, trait) Gaussian rows are refused (#1951, #1907)", {
  skip_on_cran()
  set.seed(42)
  sim <- simulate_unit_trait(n_units = 8, n_obs_per_unit = 1, n_traits = 2, seed = 42)
  d <- sim$data
  dup <- rbind(d, d[1, ])

  expect_error(
    suppressMessages(gllvmTMB(value ~ indep(1 | unit), data = dup, unit = "unit")),
    "same unit-trait cell"
  )

  set.seed(1126)
  sim2 <- simulate_site_trait(
    n_sites = 20, n_species = 5, n_traits = 2,
    mean_species_per_site = 4, n_predictors = 0, seed = 18
  )
  d2 <- rbind(sim2$data, sim2$data[1, , drop = FALSE])
  expect_error(
    suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | site, d = 1),
      data = d2,
      family = gaussian()
    ))),
    "same unit-trait cell"
  )
})

test_that("clean multi-species rows are not duplicate (site, trait) cells (#1951)", {
  skip_on_cran()
  sim <- simulate_site_trait(
    n_sites = 20, n_species = 5, n_traits = 2,
    mean_species_per_site = 4, n_predictors = 0, seed = 18
  )
  d <- sim$data
  species_per_site <- tapply(
    as.character(d$species), d$site, function(x) length(unique(x))
  )
  expect_true(any(species_per_site > 1L))
  expect_equal(anyDuplicated(paste(d$site_species, d$trait, sep = ":")), 0L)
  expect_gt(anyDuplicated(paste(d$site, d$trait, sep = ":")), 0L)

  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1),
    data = d,
    family = gaussian(),
    unit = "site",
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_false(inherits(fit, "gllvmTMB_duplicate_unit_trait_cell"))
  expect_s3_class(fit, "gllvmTMB")

  dup <- rbind(d, d[1, , drop = FALSE])
  expect_gt(anyDuplicated(paste(dup$site_species, dup$trait, sep = ":")), 0L)
  expect_error(
    suppressMessages(suppressWarnings(gllvmTMB(
      value ~ 0 + trait + latent(0 + trait | site, d = 1),
      data = dup,
      family = gaussian(),
      unit = "site"
    ))),
    class = "gllvmTMB_duplicate_unit_trait_cell"
  )
})

test_that("within-unit replicates are not duplicate (unit, trait) cells (#1951)", {
  ## `"11:0"` is unit 11 and trait 0. A synthesized site_species id repeats
  ## the unit for every replicate, so the guard must key on the replicate
  ## index instead of that collapsed id.
  reps <- data.frame(
    unit = factor(rep(1:4, each = 4)),
    observation = rep(rep(1:2, each = 2), 4),
    unit_observation = factor(paste(rep(1:4, each = 4), rep(rep(1:2, each = 2), 4), sep = "_")),
    trait = factor(rep(c("t1", "t2"), 8)),
    value = rnorm(16),
    stringsAsFactors = FALSE
  )
  site_id <- as.integer(reps$unit) - 1L
  ss <- factor(paste(reps$unit, "placeholder", sep = "_"))
  ss_id <- as.integer(ss) - 1L
  cell <- gllvmTMB:::.gllvmTMB_observed_cell_unit_id(
    data = reps, trait_col = "trait", response_cols = "value",
    site = "unit", ss_name = "site_species", species = "species",
    site_id = site_id, site_species_id = ss_id
  )
  expect_equal(anyDuplicated(paste(cell, reps$trait, sep = ":")), 0L)

  copied <- rbind(reps, reps[1, , drop = FALSE])
  copied_ss <- factor(paste(copied$unit, "placeholder", sep = "_"))
  copied_cell <- gllvmTMB:::.gllvmTMB_observed_cell_unit_id(
    data = copied, trait_col = "trait", response_cols = "value",
    site = "unit", ss_name = "site_species", species = "species",
    site_id = as.integer(copied$unit) - 1L,
    site_species_id = as.integer(copied_ss) - 1L
  )
  expect_gt(anyDuplicated(paste(copied_cell, copied$trait, sep = ":")), 0L)

  ## No replicate index: a second ordinal/Gaussian draw of the same
  ## (unit, trait) is not a copied cell, even when the value ties.
  plain <- data.frame(
    unit = factor(rep(1:3, each = 4)),
    trait = factor(rep(c("g", "o"), 6)),
    family = factor(rep(c("g", "o"), 6)),
    value = rep(c(0.2, 1), 6)
  )
  plain_cell <- gllvmTMB:::.gllvmTMB_observed_cell_unit_id(
    data = plain, trait_col = "trait", response_cols = "value",
    site = "unit", ss_name = "site_species", species = "species",
    site_id = as.integer(plain$unit) - 1L,
    site_species_id = rep(0L, nrow(plain))
  )
  expect_equal(anyDuplicated(paste(plain_cell, plain$trait, sep = ":")), 0L)

  ## n_obs = 1 stores one unit_observation per unit. Copying that row
  ## repeats the index. Two assays that share a sample label are not
  ## copies, including when one pair records the same strength.
  once <- data.frame(
    unit = factor(rep(1:3, each = 2)),
    observation = factor(rep(1L, 6)),
    unit_observation = factor(rep(paste0(1:3, "_1"), each = 2)),
    trait = factor(rep(c("t1", "t2"), 3)),
    value = c(0.2, -0.4, 0.1, 0.5, -0.2, 0.3),
    stringsAsFactors = FALSE
  )
  once_dup <- rbind(once, once[1, , drop = FALSE])
  once_cell <- gllvmTMB:::.gllvmTMB_observed_cell_unit_id(
    data = once_dup, trait_col = "trait", response_cols = "value",
    site = "unit", ss_name = "site_species", species = "species",
    site_id = as.integer(once_dup$unit) - 1L,
    site_species_id = as.integer(once_dup$unit) - 1L
  )
  expect_gt(anyDuplicated(paste(once_cell, once_dup$trait, sep = ":")), 0L)

  assay <- data.frame(
    batch = factor(rep("A", 4)),
    trait = factor(rep(c("a", "b"), each = 2)),
    sample = factor(rep(c("A:a", "A:b"), each = 2)),
    strength = c(62.8, 62.6, 60.1, 60.1),
    stringsAsFactors = FALSE
  )
  assay_cell <- gllvmTMB:::.gllvmTMB_observed_cell_unit_id(
    data = assay, trait_col = "trait", response_cols = "strength",
    site = "batch", ss_name = "site_species", species = "species",
    site_id = as.integer(assay$batch) - 1L,
    site_species_id = as.integer(assay$batch) - 1L
  )
  expect_equal(anyDuplicated(paste(assay_cell, assay$trait, sep = ":")), 0L)

  skip_on_cran()
  sim <- simulate_unit_trait(
    n_units = 12, n_obs_per_unit = 2, n_traits = 2, seed = 3
  )
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + indep(1 | unit),
    data = sim$data,
    unit = "unit",
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_s3_class(fit, "gllvmTMB")
  expect_false(inherits(fit, "gllvmTMB_duplicate_unit_trait_cell"))
})
