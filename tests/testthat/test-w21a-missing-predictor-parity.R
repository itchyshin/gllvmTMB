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
  expect_mi_guidance(impute_model(x ~ NULL), "formula")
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
  tag <- categorical()
  tag$link <- "logit"
  for (bad in list(NULL, "gaussian", stats::gaussian, list(family = "gaussian"),
                   stats::poisson(), structure(list(family = "gaussian"), class = "family"),
                   tag)) {
    expect_mi_guidance(impute_model(x ~ z, bad), "Unsupported")
  }
  expect_mi_guidance(impute_model(x ~ z, stats::binomial("probit")), "logit")
})

test_that("standardization checks the contents of existing model objects", {
  model <- impute_model(x ~ z)
  model$family_type <- "ordinal"
  expect_mi_guidance(gll_standardize_impute_model(model), "family")
  model$family <- NULL
  expect_mi_guidance(gll_standardize_impute_model(model), "impute")
  expect_mi_guidance(gll_standardize_impute_model(
    structure(1, class = "gllvmTMB_impute_model")), "impute")
})

test_that("setup pairs exactly one additive mi term with its covariate model", {
  setup <- function(spec, rhs = quote(mi(x)), control = miss_control(predictor = "model")) {
    gll_prepare_mi_setup(rhs, spec, control)
  }
  expect_false(setup(NULL, quote(z), miss_control())$enabled)
  expect_false(setup(NULL, quote(z), list(response = "include"))$enabled)
  expect_false(setup(NULL, quote(z), list())$enabled)
  expect_mi_guidance(setup(NULL, quote(z), list(predictor = "modle")), "policy")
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
