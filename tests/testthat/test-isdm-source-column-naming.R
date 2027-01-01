## The Canada warbler article tells readers how to name the source column and
## its values. These tests pin that the package does what the sentence says.

naming_data <- function(labels) {
  dat <- expand.grid(
    cell_id = factor(paste0("c", 1:20)),
    trait = factor(c("sp1", "sp2")),
    isdm_source = factor(labels)
  )
  dat$value <- rep(c(0, 1), length.out = nrow(dat))
  dat
}

naming_fit <- function(dat) {
  gllvmTMB(
    value ~ 0 + trait,
    data = dat, trait = "trait", unit = "cell_id",
    family = isdm_sources(ebird = poisson(), abmi = binomial(link = "cloglog"))
  )
}

test_that("isdm_source values must match the isdm_sources() names, including case", {
  expect_error(naming_fit(naming_data(c("eBird", "abmi"))), "must match the levels")
})

test_that("the source column must be called isdm_source", {
  dat <- naming_data(c("ebird", "abmi"))
  names(dat)[names(dat) == "isdm_source"] <- "source"
  expect_error(naming_fit(dat), "isdm_source")
})
