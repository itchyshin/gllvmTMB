# Inspect the cli bullet before rendering, since the arrow depends on the terminal.
expect_mi_guidance <- function(expr, pattern) {
  err <- expect_error(expr, pattern, class = "rlang_error")
  expect_true(">" %in% names(err$body) && nzchar(err$body[[">"]]))
}

test_that("imputation formulas name one predictor", {
  for (bad in list(NULL, "x ~ z", ~ z, x + y ~ z, log(x) ~ z, . ~ z)) {
    expect_mi_guidance(impute_model(bad), "formula")
    expect_mi_guidance(gll_standardize_impute_model(bad), "formula|impute")
  }
  expect_mi_guidance(impute_model(), "two-sided")
  expect_mi_guidance(impute_model(x ~ 2), "intercept")
  expect_identical(impute_model(x ~ 1)$family_type, "gaussian")
  expect_identical(gll_standardize_impute_model(x ~ z)$formula, x ~ z)
})

test_that("discrete tags and family dispatch agree with the fitted models", {
  expect_identical(cumulative_logit()$link, "cumulative_logit")
  expect_identical(categorical()$link, "baseline_softmax")
  families <- list(gaussian = stats::gaussian(), bernoulli = stats::binomial(),
                   ordinal = cumulative_logit(), categorical = categorical())
  for (type in names(families)) {
    family <- families[[type]]
    expect_identical(gll_impute_family_type(family), type)
    model <- impute_model(x ~ z, family)
    expect_identical(gll_standardize_impute_model(model), model)
    setup <- gll_prepare_mi_setup(quote(z + mi(x)), list(x = model),
                                  miss_control(predictor = "model"))
    expect_true(setup$enabled)
    expect_identical(setup$family, type)
    expect_identical(setup$variable, "x")
  }
  for (bad in list(NULL, "gaussian", stats::gaussian, list(family = "gaussian"),
                   stats::poisson())) {
    expect_mi_guidance(impute_model(x ~ z, bad), "Unsupported")
  }
  expect_mi_guidance(impute_model(x ~ z, stats::binomial("probit")), "logit")
})

test_that("standardization refuses only unusable or misread model objects", {
  for (bad in list(1, list(), list(family_type = "gaussian"))) {
    expect_mi_guidance(gll_standardize_impute_model(
      structure(bad, class = "gllvmTMB_impute_model")), "impute")
  }
  ## A binomial family with no family type would be fitted as Gaussian.
  for (family in list(stats::binomial(), stats::binomial("probit"))) {
    model <- impute_model(x ~ z)
    model$family <- family
    model$family_type <- NULL
    expect_mi_guidance(gll_standardize_impute_model(model), "binomial")
  }
})

test_that("setup pairs exactly one additive mi term with its covariate model", {
  setup <- function(spec, rhs = quote(mi(x)), control = miss_control(predictor = "model")) {
    gll_prepare_mi_setup(rhs, spec, control)
  }
  expect_false(setup(NULL, quote(z), miss_control())$enabled)
  expect_false(setup(NULL, quote(z), list(response = "include"))$enabled)
  expect_false(setup(NULL, quote(z), list())$enabled)
  expect_true(setup(list(x ~ 1))$enabled)
  expect_mi_guidance(setup(list(x ~ 1), control = "model"), "miss_control")
  expect_mi_guidance(setup(list(x = x ~ z, x = x ~ w)), "Duplicate")
  expect_mi_guidance(setup(NULL, control = miss_control()), "require")
  expect_mi_guidance(setup(list(x ~ z), quote(z), miss_control()), "only")
  for (rhs in list(quote(z), quote(mi(x) + mi(x)), quote(mi(x) + mi(y)),
                   quote(mi()), quote(mi(.)), quote(mi(log(x))), quote(mi(x):z), quote(mi(x, z)))) {
    expect_mi_guidance(setup(list(x = x ~ z), rhs), "mi")
  }
  for (bad in list(NULL, x ~ z, list(), list(x = x ~ z, y = y ~ w),
                   list(y = x ~ z), list(x = y ~ z), list(x = NULL),
                   list(x = x ~ mi(z)), list(x = x ~ .), list(x = x ~ offset(z)),
                   list(x = x ~ spatial(z)),
                   list(x = impute_model(x ~ (1 | g), stats::binomial())))) {
    expect_mi_guidance(setup(bad), "impute|predictor|mi")
  }
})

test_that("discrete encoders preserve missing values and check observed levels", {
  binary <- function(x) gll_binary_mi_response(x, "x")
  ordinal <- function(x) gll_ordered_mi_response(x, "x")
  nominal <- function(x) gll_unordered_mi_response(x, "x")
  expect_identical(binary(c(TRUE, NA, FALSE))$value, c(1, NA, 0))
  expect_identical(binary(factor(c("b", NA, "a")))$value, c(1, NA, 0))
  expect_identical(ordinal(ordered(c(3, NA, 2, 1)))$value, c(3, NA, 2, 1))
  expect_identical(nominal(c("b", "c", NA, "a"))$value, c(2, 3, NA, 1))
  for (bad in list(ordered(1:2), factor(1:3), factor(1, levels = 1:2),
                   TRUE, "a", c(0, 2), list(1))) {
    expect_mi_guidance(binary(bad), "binary")
  }
  expect_mi_guidance(ordinal(factor(1:3)), "ordered")
  expect_mi_guidance(ordinal(letters[1:3]), "Ordered")
  expect_mi_guidance(nominal(ordered(1:3)), "unordered")
  expect_mi_guidance(nominal(TRUE), "Unordered")
  for (encode in list(ordinal, nominal)) {
    expect_mi_guidance(encode(1:2), "three")
    expect_mi_guidance(encode(c(1, 3)), "appear")
    expect_mi_guidance(encode(c(1, 2, 3.5)), "integer")
    expect_mi_guidance(encode(c(1, 2, Inf)), "finite")
  }
})

# Inputs that fitted before the stricter checks must still be accepted.
test_that("constant intercept spellings are still accepted", {
  for (formula in list(x ~ 0, x ~ 1, x ~ TRUE, x ~ FALSE, x ~ NULL)) {
    expect_identical(impute_model(formula)$family_type, "gaussian")
    setup <- gll_prepare_mi_setup(quote(mi(x)), list(x = formula),
                                  miss_control(predictor = "model"))
    expect_true(setup$enabled)
  }
})

test_that("hand-built families are still read by their family name", {
  hand <- function(family, class) structure(list(family = family), class = class)
  expect_identical(gll_impute_family_type(hand("gaussian", "family")), "gaussian")
  expect_identical(
    gll_impute_family_type(hand("cumulative_logit", "gllvmTMB_impute_family")),
    "ordinal"
  )
  tag <- hand("categorical", "gllvmTMB_impute_family")
  expect_identical(gll_impute_family_type(tag), "categorical")
  tag$link <- "logit"
  expect_identical(gll_impute_family_type(tag), "categorical")
})

## The fit reads `family_type` alone: "bernoulli", "ordinal" and "categorical"
## select those models and anything else is Gaussian.
edited_model <- function(formula = x ~ z, ...) {
  structure(list(formula = formula, ...), class = "gllvmTMB_impute_model")
}

test_that("edited model objects are returned unchanged and read by family_type", {
  gaussian <- stats::gaussian()
  cases <- list(
    list(edited_model(), NULL),
    list(edited_model(family = gaussian), NULL),
    list(edited_model(family_type = "gaussian"), "gaussian"),
    list(edited_model(family = "gaussian", family_type = "gaussian"), "gaussian"),
    list(edited_model(family = gaussian, family_type = NA_character_), NA_character_),
    list(edited_model(family = gaussian, family_type = "Gaussian"), "Gaussian"),
    list(edited_model(family = gaussian, family_type = c(a = "gaussian")),
         c(a = "gaussian")),
    list(edited_model(family = stats::Gamma(), family_type = "gaussian"), "gaussian"),
    list(edited_model(family = categorical(), family_type = "gaussian"), "gaussian"),
    list(edited_model(family = stats::binomial(), family_type = "gaussian"), "gaussian"),
    list(edited_model(family = gaussian, family_type = "bernoulli"), "bernoulli"),
    list(edited_model(family = gaussian, family_type = "ordinal"), "ordinal"),
    list(edited_model(family = gaussian, family_type = "categorical"), "categorical"),
    list(edited_model(family = stats::binomial("probit"), family_type = "bernoulli"),
         "bernoulli")
  )
  for (case in cases) {
    model <- case[[1L]]
    expect_identical(gll_standardize_impute_model(model), model)
    setup <- gll_prepare_mi_setup(quote(mi(x)), list(x = model),
                                  miss_control(predictor = "model"))
    expect_true(setup$enabled)
    expect_identical(setup$family, case[[2L]])
  }
})

test_that("model objects that main reads as Gaussian fit as Gaussian", {
  set.seed(1)
  n <- 40L
  unit <- data.frame(site = factor(seq_len(n)), z = stats::rnorm(n))
  unit$x <- 0.5 * unit$z + stats::rnorm(n)
  data <- unit[rep(seq_len(n), each = 2L), ]
  data$trait <- factor(rep(c("t1", "t2"), n))
  data$y <- 0.8 * data$x + stats::rnorm(2L * n, sd = 0.4)
  data$x[data$site %in% c(5, 14, 27)] <- NA
  loglik <- function(model) {
    fit <- suppressMessages(gllvmTMB(
      y ~ 0 + trait + z + mi(x), data = data, family = stats::gaussian(),
      impute = list(x = model), missing = miss_control(predictor = "model"),
      control = gllvmTMBcontrol(se = FALSE)
    ))
    as.numeric(stats::logLik(fit))
  }
  expected <- loglik(x ~ z)
  ## An environment carries the same fields as the list and fits on main.
  env_model <- list2env(list(formula = x ~ z, family_type = "gaussian"))
  class(env_model) <- "gllvmTMB_impute_model"
  expect_identical(gll_standardize_impute_model(env_model), env_model)
  for (model in list(
    env_model,
    edited_model(),
    edited_model(family = stats::gaussian(), family_type = "Gaussian"),
    edited_model(family = stats::binomial(), family_type = "gaussian")
  )) {
    expect_equal(loglik(model), expected)
  }
})

test_that("hand-written missing lists keep the default policy", {
  policies <- list(
    list(predictor = "none"), list(predictor = "drop"),
    list(response = "include", predictor = c("fail", "model")),
    list(predictor = NA), list(predictor = factor("fail")),
    list(predictor = c(a = "fail")), list(predictor = "Fail"),
    list(predictor = "modle")
  )
  for (policy in policies) {
    expect_false(gll_prepare_mi_setup(quote(z), NULL, policy)$enabled)
  }
})

test_that("a complete-data fit ignores an unrecognised predictor policy", {
  set.seed(1)
  data <- data.frame(site = factor(rep(1:20, each = 2)),
                     trait = factor(rep(c("t1", "t2"), 20)),
                     y = stats::rnorm(40))
  fit <- function(missing) {
    gllvmTMB(y ~ 0 + trait, data = data, family = stats::gaussian(),
             missing = missing, control = gllvmTMBcontrol(se = FALSE))
  }
  expect_equal(
    as.numeric(stats::logLik(suppressMessages(fit(list(predictor = "none"))))),
    as.numeric(stats::logLik(suppressMessages(fit(miss_control()))))
  )
})
