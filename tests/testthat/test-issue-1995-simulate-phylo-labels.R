## #1995: simulate_site_trait() uses species factor levels 1..I; ape::vcv() /
## in-keyword tree = keep tip labels. Naive sim -> fit must name the mismatch
## and how to relabel (not only "do not cover all species levels").

skip_if_no_ape <- function() {
  testthat::skip_if_not_installed("ape")
}

test_that("#1995 phylo_vcv mismatch after simulate_site_trait names relabel path", {
  skip_if_no_ape()
  set.seed(11271127L)
  n_species <- 10L
  tree <- ape::rcoal(n_species)
  Cphy <- ape::vcv(tree, corr = TRUE)

  sim <- simulate_site_trait(
    n_sites = 12L,
    n_species = n_species,
    n_traits = 2L,
    mean_species_per_site = 4L,
    n_predictors = 0L,
    sigma2_eps = 0.3,
    sigma2_phy = 0.4,
    Cphy = Cphy,
    seed = 1127L
  )
  df <- sim$data
  df$site <- factor(df$site)
  df$trait <- factor(df$trait)
  expect_equal(levels(df$species), as.character(seq_len(n_species)))
  expect_false(all(levels(df$species) %in% rownames(Cphy)))

  err <- tryCatch(
    suppressMessages(gllvmTMB(
      value ~ 0 + trait + phylo_latent(species, d = 1),
      data = df,
      family = gaussian(),
      phylo_vcv = Cphy,
      unit = "site",
      silent = TRUE
    )),
    error = function(e) e
  )
  expect_s3_class(err, "error")
  msg <- conditionMessage(err)
  expect_match(msg, "phylo_vcv")
  expect_match(msg, "simulate_site_trait")
  expect_match(msg, "rownames\\(phylo_vcv\\)")
})

test_that("#1995 in-keyword tree = mismatch names relabel path", {
  skip_if_no_ape()
  set.seed(11271127L)
  n_species <- 8L
  tree <- ape::rcoal(n_species)
  Cphy <- ape::vcv(tree, corr = TRUE)

  sim <- simulate_site_trait(
    n_sites = 10L,
    n_species = n_species,
    n_traits = 2L,
    mean_species_per_site = n_species,
    sigma2_phy = 0.3,
    Cphy = Cphy,
    seed = 42L
  )

  err <- tryCatch(
    suppressMessages(gllvmTMB(
      value ~ 0 + trait + phylo_latent(species, d = 1, tree = tree),
      data = sim$data,
      family = gaussian(),
      unit = "site",
      silent = TRUE
    )),
    error = function(e) e
  )
  expect_s3_class(err, "error")
  msg <- conditionMessage(err)
  expect_match(msg, "simulate_site_trait")
  expect_match(msg, "tip.label")
})

## Collapse whitespace: cli wraps long bullets at the console width.
label_error <- function(formula, data, ...) {
  err <- tryCatch(
    suppressWarnings(suppressMessages(gllvmTMB(
      formula, data = data, family = gaussian(), unit = "site",
      silent = TRUE, ...
    ))),
    error = function(e) e
  )
  expect_s3_class(err, "error")
  gsub("[[:space:]]+", " ", conditionMessage(err))
}

make_1995_fixture <- function() {
  set.seed(1995L)
  tree <- ape::rcoal(8L)
  Cphy <- ape::vcv(tree, corr = TRUE)
  sim <- simulate_site_trait(
    n_sites = 10L, n_species = 8L, n_traits = 2L, mean_species_per_site = 8L,
    sigma2_phy = c(0.3, 0.3), Cphy = Cphy, seed = 42L
  )
  list(data = sim$data, tree = tree, Cphy = Cphy)
}

test_that("#1995 the relabelling advice is conditional and names the object passed", {
  skip_if_no_ape()
  fx <- make_1995_fixture()
  tree <- fx$tree
  Cphy <- fx$Cphy
  vcv_msg <- label_error(
    value ~ 0 + trait + phylo_latent(species, d = 1, vcv = Cphy), fx$data
  )
  expect_match(vcv_msg, "If these data came from `simulate_site_trait(Cphy = )`", fixed = TRUE)
  expect_match(vcv_msg, "Only in that case, use `rownames(phylo_vcv)", fixed = TRUE)
  expect_no_match(vcv_msg, "tip.label", fixed = TRUE)

  for (f in list(
    value ~ 0 + trait + phylo_latent(species, d = 1, tree = tree),
    value ~ 0 + trait + phylo_scalar(species, tree = tree)
  )) {
    tree_msg <- label_error(f, fx$data)
    expect_match(tree_msg, "Only in that case, use `tree$tip.label <-", fixed = TRUE)
    expect_no_match(tree_msg, "rownames(phylo_vcv)", fixed = TRUE)
  }
})

test_that("#1995 no assignment is shown when it could not work", {
  skip_if_no_ape()
  fx <- make_1995_fixture()
  tree <- ape::rcoal(11L)
  msg <- label_error(
    value ~ 0 + trait + phylo_latent(species, d = 1, tree = tree), fx$data
  )
  expect_match(msg, "integer levels 1 to 8", fixed = TRUE)
  expect_no_match(msg, "seq_len", fixed = TRUE)
})

test_that("#1995 the advice, once followed, lets the simulated data fit", {
  skip_if_no_ape()
  fx <- make_1995_fixture()
  Cphy <- fx$Cphy
  rownames(Cphy) <- colnames(Cphy) <- as.character(seq_len(8L))
  fit <- suppressWarnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait + phylo_latent(species, d = 1, vcv = Cphy),
    data = fx$data, family = gaussian(), unit = "site", silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_s3_class(fit, "gllvmTMB")
})

test_that("#1995 kernel and animal terms do not get the phylogeny advice", {
  skip_if_no_ape()
  fx <- make_1995_fixture()
  K <- fx$Cphy
  for (f in list(
    value ~ 0 + trait + kernel_latent(species, K = K, d = 1),
    value ~ 0 + trait + animal_latent(species, A = K, d = 1),
    value ~ 0 + trait + animal_indep(0 + trait | species, A = K),
    value ~ 0 + trait + animal_scalar(species, A = K)
  )) {
    msg <- label_error(f, fx$data)
    expect_match(msg, "not covered: 1, 2", fixed = TRUE)
    expect_no_match(msg, "simulate_site_trait", fixed = TRUE)
    expect_no_match(msg, "tip.label", fixed = TRUE)
  }
})
