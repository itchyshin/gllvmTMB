## Issue #2011: the anova() formula column shows the formula the user wrote, so
## fits that differ only in latent rank can be told apart.

.issue_2011_data <- function() {
  set.seed(2011)
  labs <- paste0("s", 1:20)
  d <- expand.grid(
    unit = factor(labs, levels = labs), obs = 1:3,
    trait = factor(paste0("t", 1:4))
  )
  d$obs <- factor(paste(d$unit, d$obs))
  d$x <- stats::rnorm(60)[as.integer(d$obs)]
  scores <- matrix(stats::rnorm(80), 20)
  d$value <- scores[cbind(as.integer(d$unit), as.integer(d$trait))] +
    stats::rnorm(nrow(d), 0, 0.5)
  d
}

.issue_2011_fit <- function(formula, data = .issue_2011_data(), unit = "unit", ...) {
  suppressMessages(suppressWarnings(gllvmTMB(
    formula, data = data, unit = unit,
    control = gllvmTMBcontrol(se = FALSE), ...
  )))
}

test_that("anova() shows ranks given as variables by their values (#2011)", {
  skip_on_cran()
  ## One environment, as in a for loop: K has its last value when anova() runs.
  fits <- list()
  for (K in 1:2) {
    fits[[K]] <- .issue_2011_fit(
      value ~ 0 + trait + latent(0 + trait | unit, d = K)
    )
  }
  a <- anova(fits[[1L]], fits[[2L]])
  expect_identical(
    a$formula,
    sprintf("value ~ 0 + trait + latent(0 + trait | unit, d = %d)", 1:2)
  )
  expect_equal(a$d, c(1L, 2L))
})

test_that("anova() shows the user's own covariance terms (#2011)", {
  skip_on_cran()
  labs <- levels(.issue_2011_data()$unit)
  K <- 0.3 + diag(0.7, 20)
  dimnames(K) <- list(labs, labs)
  small <- .issue_2011_fit(value ~ 0 + trait, unit = "obs")
  shown <- function(formula) {
    fit <- .issue_2011_fit(formula, unit = "obs", cluster = "unit")
    anova(small, fit)$formula
  }
  expect_identical(
    shown(value ~ 0 + trait + kernel_latent(unit, K = K, d = 2, name = "k")),
    c(
      "value ~ 0 + trait",
      "value ~ 0 + trait + kernel_latent(unit, K = K, d = 2, name = \"k\")"
    )
  )
  expect_identical(
    shown(value ~ 0 + trait + animal_latent(unit, d = 1, A = K))[[2L]],
    "value ~ 0 + trait + animal_latent(unit, d = 1, A = K)"
  )
  expect_identical(
    shown(value ~ 0 + trait + kernel_indep(unit, K = K, rho = NULL))[[2L]],
    "value ~ 0 + trait + kernel_indep(unit, K = K, rho = NULL)"
  )
  expect_identical(
    shown(value ~ 0 + trait + (1 | unit))[[2L]],
    "value ~ 0 + trait + (1 | unit)"
  )
})

test_that("anova() shows a wide formula as written (#2011)", {
  skip_on_cran()
  set.seed(1)
  wide <- data.frame(
    unit = factor(1:40), a = stats::rnorm(40), b = stats::rnorm(40),
    c = stats::rnorm(40)
  )
  f1 <- .issue_2011_fit(traits(a, b, c) ~ 1, data = wide)
  f2 <- .issue_2011_fit(
    traits(a, b, c) ~ 1 + latent(1 | unit, d = 1), data = wide
  )
  expect_identical(
    anova(f1, f2)$formula,
    c("traits(a, b, c) ~ 1", "traits(a, b, c) ~ 1 + latent(1 | unit, d = 1)")
  )
  ## d = "auto" is shown as the rank that was chosen.
  f3 <- .issue_2011_fit(
    traits(a, b, c) ~ 1 + latent(1 | unit, d = "auto"), data = wide
  )
  expect_identical(
    f3$user_formula_text,
    sprintf(
      "traits(a, b, c) ~ 1 + latent(1 | unit, d = %d)", f3$select_lv$selected_d
    )
  )
})

test_that("the stored formula text stays short and never stops a fit (#2011)", {
  text <- gllvmTMB:::.gllvmTMB_formula_text
  f <- value ~ 0 + trait
  f[[3L]] <- call("+", f[[3L]], call("phylo_latent", quote(sp), vcv = diag(50)))
  expect_identical(text(f), "value ~ 0 + trait + phylo_latent(sp, vcv = ...)")
  expect_identical(
    text(y ~ m[, 1] + latent(1 | g, d = not_defined)),
    "y ~ m[, 1] + latent(1 | g, d = not_defined)"
  )
  g <- eval(parse(
    text = "y ~ sapply(x, function(u, k = 2) u^k) + latent(1 | g, d = 2)",
    keep.source = FALSE
  ))
  expect_identical(
    text(g), "y ~ sapply(x, function(u, k = 2) u^k) + latent(1 | g, d = 2)"
  )
  ## A fit without the stored text falls back to its fixed-effect formula.
  old <- list(formula = quote(value ~ 0 + trait))
  expect_identical(
    gllvmTMB:::.gllvmTMB_anova_formula_display(old), "value ~ 0 + trait"
  )
})
