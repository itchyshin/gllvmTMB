## #1247 follow-up 4: argument checks in R/extract-sigma.R tell the reader
## what to pass. The first line of each message is unchanged.

test_that(".gamma_trait_arg() names a next step for bad trait vectors", {
  expect_error(
    .gamma_trait_arg(NULL, "row_traits"),
    "row_traits.*must be a non-empty character vector.*Pass the trait names"
  )
  expect_error(
    .gamma_trait_arg(c("a", NA), "col_traits"),
    "col_traits.*must be a non-empty character vector.*Pass the trait names"
  )
  expect_error(
    .gamma_trait_arg(c("a", "a"), "row_traits"),
    "must not contain duplicate trait names.*Pass each trait name once"
  )
  expect_identical(.gamma_trait_arg(c("a", "b"), "row_traits"), c("a", "b"))
})

test_that(".cross_covariance_arg() names a next step for bad level vectors", {
  expect_error(
    .cross_covariance_arg(character(0), "row_levels"),
    "row_levels.*must be a non-empty character vector.*Pass the level names"
  )
  expect_error(
    .cross_covariance_arg(c("a", "a"), "col_levels"),
    "must not contain duplicate names.*Pass each level name once"
  )
  expect_identical(.cross_covariance_arg(c("a", "b"), "row_levels"), c("a", "b"))
})

test_that("stored-K checks in .kernel_level_matrix() name the refit step", {
  fit <- list(
    kernel_levels = data.frame(name = "cross", internal_level = "phy"),
    kernel_matrices = list(cross = matrix(c("a", "b", "c", "d"), 2))
  )
  testthat::local_mocked_bindings(
    .kernel_level_alias = function(fit, level) {
      list(internal_level = "phy", index = NULL)
    }
  )
  expect_error(
    .kernel_level_matrix(fit, "cross"),
    "is not a numeric matrix.*Refit with `K` supplied"
  )
  fit$kernel_matrices <- list(cross = matrix(1:4 + 0.5, 2))
  expect_error(
    .kernel_level_matrix(fit, "cross"),
    "must have row and column names.*Refit with `K` supplied"
  )
})

test_that("extract_Gamma() and the module helper name a next step for bad scalars", {
  fit <- structure(list(), class = "gllvmTMB_multi")
  expect_error(
    extract_Gamma(fit, level = c("a", "b"), row_traits = "x", col_traits = "y"),
    "level.*must be one non-empty character string.*Pass the name of one fitted"
  )
})

test_that("the trait-name example runs when the trait column is not called trait", {
  fit <- list(
    data = data.frame(tr = factor(c("a", "b", "c"))),
    trait_col = "tr"
  )
  for (bad in list(NULL, 1L)) {
    err <- tryCatch(.gamma_trait_arg(bad, "row_traits"), error = identity)
    msg <- cli::ansi_strip(conditionMessage(err))
    code <- regmatches(msg, regexpr("levels\\([^`]+", msg))
    expect_identical(eval(str2lang(code), list(fit = fit)), c("a", "b"))
  }
})

test_that("the level hint runs on phylo_latent() and latent() fits (#1247)", {
  skip_on_cran()
  set.seed(1853)
  sp <- paste0("s", 1:20)
  K <- 0.3 + diag(0.7, 20)
  dimnames(K) <- list(sp, sp)
  d <- expand.grid(
    species = factor(sp), rep = 1:3, trait = factor(paste0("t", 1:3))
  )
  scores <- drop(t(chol(K)) %*% stats::rnorm(20))
  d$value <- c(0.9, 0.7, -0.6)[as.integer(d$trait)] *
    scores[as.integer(d$species)] + stats::rnorm(nrow(d), 0, 0.4)
  d$obs <- factor(paste(d$species, d$rep))
  fit_one <- function(formula, unit) {
    suppressMessages(suppressWarnings(gllvmTMB(
      formula, data = d, trait = "trait", unit = unit, cluster = "species",
      control = gllvmTMBcontrol(se = FALSE)
    )))
  }
  fits <- list(
    phy = fit_one(
      value ~ 0 + trait + phylo_latent(species, d = 1, vcv = K), "obs"
    ),
    unit = fit_one(
      value ~ 0 + trait + latent(0 + trait | species, d = 1), "species"
    )
  )
  for (f in list(extract_Gamma, extract_coevolution_modules)) {
    for (level in names(fits)) {
      err <- tryCatch(
        f(fits[[level]], row_traits = "t1", col_traits = "t2"),
        error = identity
      )
      msg <- gsub("[[:space:]]+", " ", cli::ansi_strip(conditionMessage(err)))
      expect_match(msg, sprintf('level = "%s"', level), fixed = TRUE)
      expect_no_match(msg, "cross", fixed = TRUE)
      expect_no_error(
        f(fits[[level]], level = level, row_traits = "t1", col_traits = "t2")
      )
    }
  }
})
