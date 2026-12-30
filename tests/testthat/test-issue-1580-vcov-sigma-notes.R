## #1580 remaining items: vcov() must not offer method = "profile",
## and extract_Sigma(part = "shared" / "unique") must not claim a
## link residual was added.

test_that("#1580 vcov() on se = FALSE does not offer method = profile", {
  set.seed(11L)
  d <- expand.grid(
    unit = factor(seq_len(20L)),
    trait = factor(c("a", "b")),
    KEEP.OUT.ATTRS = FALSE
  )
  d$value <- rnorm(nrow(d))
  fit <- suppressMessages(gllvmTMB(
    value ~ 0 + trait,
    data = d,
    trait = "trait",
    unit = "unit",
    family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  err <- tryCatch(vcov(fit), error = function(e) e)
  expect_s3_class(err, "gllvmTMB_confint_no_sdreport")
  expect_match(conditionMessage(err), "standard_errors")
  expect_false(grepl("method = \"profile\"", conditionMessage(err), fixed = TRUE))
})

test_that("#1580 extract_Sigma shared/unique do not print a residual note", {
  set.seed(12L)
  n <- 40L
  p <- 2L
  z <- rnorm(n)
  d <- expand.grid(
    unit = factor(seq_len(n)),
    trait = factor(paste0("t", seq_len(p))),
    KEEP.OUT.ATTRS = FALSE
  )
  eta <- 0.4 * c(1, -0.6)[as.integer(d$trait)] * z[as.integer(d$unit)]
  d$value <- rbinom(nrow(d), 1L, plogis(eta))
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d,
    trait = "trait",
    unit = "unit",
    family = binomial(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  shared <- NULL
  unique_part <- NULL
  expect_no_message({
    shared <- extract_Sigma(fit, level = "unit", part = "shared")
    unique_part <- extract_Sigma(fit, level = "unit", part = "unique")
  })
  expect_false(any(grepl("link-implicit residual", shared$note, fixed = TRUE)))
  expect_false(any(grepl(
    "link-implicit residual",
    unique_part$note,
    fixed = TRUE
  )))
  total <- suppressMessages(
    extract_Sigma(fit, level = "unit", part = "total")
  )
  expect_true(any(grepl("link-implicit residual", total$note, fixed = TRUE)))
})

test_that("#1580 missing-SE errors name a public function, not a helper", {
  set.seed(11L)
  d <- expand.grid(
    unit = factor(seq_len(40L)),
    trait = factor(c("a", "b")),
    KEEP.OUT.ATTRS = FALSE
  )
  d$value <- rnorm(nrow(d))
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = d,
    trait = "trait",
    unit = "unit",
    family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  head_of <- function(expr) {
    err <- tryCatch(expr, error = function(e) e)
    expect_s3_class(err, "gllvmTMB_confint_no_sdreport")
    deparse(conditionCall(err)[[1L]])
  }
  expect_identical(head_of(vcov(fit)), "vcov")
  expect_identical(
    head_of(confint(fit, parm = "sigma_eps", method = "wald")),
    "confint"
  )
  expect_identical(
    head_of(extract_repeatability(fit, method = "wald")),
    "extract_repeatability"
  )
  expect_identical(
    head_of(extract_communality(
      fit,
      level = "unit",
      ci = TRUE,
      method = "wald"
    )),
    "extract_communality"
  )
  expect_identical(
    head_of(confint(fit, parm = "proportion", method = "wald")),
    "confint"
  )

  ## Non-finite standard errors take the other abort in the same gate.
  fit$sd_report <- list(cov.fixed = matrix(NaN, 2L, 2L))
  err <- tryCatch(vcov(fit), error = function(e) e)
  expect_s3_class(err, "gllvmTMB_confint_nonfinite_se")
  expect_identical(deparse(conditionCall(err)[[1L]]), "vcov")
})

test_that("#1580 sibling missing-SE errors are also headed by public names", {
  skip_if_not_installed("ape")
  set.seed(13L)
  tree <- ape::rcoal(30L)
  tree$tip.label <- paste0("sp", seq_len(30L))
  d <- expand.grid(
    species = factor(tree$tip.label, levels = tree$tip.label),
    trait = factor(c("a", "b")),
    KEEP.OUT.ATTRS = FALSE
  )
  d$value <- rnorm(nrow(d))
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + phylo_latent(species, d = 1, unique = TRUE),
    data = d,
    trait = "trait",
    unit = "species",
    phylo_tree = tree,
    family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  err <- tryCatch(
    extract_phylo_signal(fit, ci = TRUE, method = "wald"),
    error = function(e) e
  )
  expect_s3_class(err, "gllvmTMB_confint_no_sdreport")
  expect_identical(
    deparse(conditionCall(err)[[1L]]),
    "extract_phylo_signal"
  )

  fit_unit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | species, d = 1),
    data = d,
    trait = "trait",
    unit = "species",
    family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE)
  )))
  err <- tryCatch(
    suppressMessages(suggest_lambda_constraint(
      fit_unit,
      data = d,
      convention = "wald_retention",
      level = "unit"
    )),
    error = function(e) e
  )
  expect_identical(
    deparse(conditionCall(err)[[1L]]),
    "suggest_lambda_constraint"
  )
})
