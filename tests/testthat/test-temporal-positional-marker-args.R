## Marker arguments in a formula are read from the unevaluated call, so they must
## be matched against the constructor signature: a positional "ou" has to select
## OU exactly as the named form does, never silently fall back to AR1.
.temporal_positional_fixture <- function() {
  dat <- expand.grid(series = c("a", "b"), occasion = c(1L, 3L, 7L),
    trait = paste0("t", 1:3), KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE)
  dat$value <- seq_len(nrow(dat))
  dat$elapsed <- c(0, 1.5, 5)[match(dat$occasion, c(1L, 3L, 7L))]
  dat
}

.temporal_positional_structure <- function(formula, dat) {
  gllvmTMB:::.parse_temporal_latent_formula(
    formula, dat, trait_col = "trait")$spec$structure
}

test_that("positional and named structure both select OU; default stays AR1", {
  dat <- .temporal_positional_fixture()
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = elapsed, "ou"),
    dat), "ou")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_indep(0 + trait | series, elapsed, "ou"),
    dat), "ou")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = elapsed,
      structure = "ou"), dat), "ou")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = elapsed,
      struct = "ou"), dat), "ou")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = occasion),
    dat), "ar1")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_indep(0 + trait | series, occasion, "ar1"),
    dat), "ar1")
})

test_that("positional structure also works for the sibling markers", {
  dat <- .temporal_positional_fixture()
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_dep(0 + trait | series, elapsed, "ou"),
    dat), "ou")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_dep(0 + trait | series, time = elapsed,
      structure = "ou"), dat), "ou")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_latent(0 + trait | series, occasion),
    dat), "ar1")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_latent(0 + trait | series, time = elapsed,
      d = 1, structure = "ou"), dat), "ou")
  expect_identical(.temporal_positional_structure(
    value ~ 0 + trait + temporal_latent(0 + trait | series, elapsed, 1, "ou"),
    dat), "ou")
})

test_that("a positional AR1 request still enforces integer occasions", {
  dat <- .temporal_positional_fixture()
  expect_error(gllvmTMB:::.parse_temporal_latent_formula(
    value ~ 0 + trait + temporal_indep(0 + trait | series, elapsed, "ar1"),
    dat, trait_col = "trait"), "integer-valued")
})

test_that("a marker call that does not match its signature is refused plainly", {
  dat <- .temporal_positional_fixture()
  expect_error(gllvmTMB:::.parse_temporal_latent_formula(
    value ~ 0 + trait + temporal_indep(0 + trait | series, time = occasion,
      bogus = 1), dat, trait_col = "trait"), "do not match its signature")
})
