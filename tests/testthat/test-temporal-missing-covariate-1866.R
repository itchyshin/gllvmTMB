## Twin of GLLVModels.jl #1287 / gllvmTMB #1866: missing covariates in
## temporal fits should error with the covariate, series, and time point.

.temporal_missing_cov_fixture <- function() {
  dat <- expand.grid(
    series = paste0("s", 1:2),
    occasion = c(1L, 3L, 7L),
    trait = paste0("t", 1:3),
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  dat$value <- stats::rnorm(nrow(dat))
  dat$x <- stats::rnorm(nrow(dat))
  dat
}

test_that("temporal fits refuse a missing bare covariate with context (#1866)", {
  skip_on_cran()
  dat <- .temporal_missing_cov_fixture()
  bad_row <- 5L
  dat$x[bad_row] <- NA
  series <- dat$series[[bad_row]]
  occasion <- dat$occasion[[bad_row]]
  err <- expect_error(
    suppressWarnings(gllvmTMB(
      value ~ 0 + trait + x +
        temporal_indep(0 + trait | series, time = occasion),
      data = dat,
      unit = "series",
      trait = "trait",
      family = gaussian(),
      control = gllvmTMB::gllvmTMBcontrol(n_init = 1L, se = FALSE),
      silent = TRUE
    )),
    class = "gllvmTMB_temporal_missing_covariate"
  )
  msg <- rlang::cnd_message(err)
  expect_match(msg, "Covariate x", fixed = TRUE)
  expect_match(msg, series, fixed = TRUE)
  expect_match(msg, as.character(occasion), fixed = TRUE)
})

test_that("complete covariates still allow a temporal fit (#1866)", {
  skip_on_cran()
  dat <- .temporal_missing_cov_fixture()
  fit <- suppressWarnings(gllvmTMB(
    value ~ 0 + trait + x +
      temporal_indep(0 + trait | series, time = occasion),
    data = dat,
    unit = "series",
    trait = "trait",
    family = gaussian(),
    control = gllvmTMB::gllvmTMBcontrol(n_init = 1L, se = FALSE),
    silent = TRUE
  ))
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_true(isTRUE(fit$temporal$active))
})

.temporal_missing_cov_fit <- function(formula, data) {
  suppressWarnings(gllvmTMB(
    formula,
    data = data,
    unit = "series",
    trait = "trait",
    family = gaussian(),
    control = gllvmTMB::gllvmTMBcontrol(n_init = 1L, se = FALSE),
    silent = TRUE
  ))
}

test_that("temporal fits accept a formula that handles the NA itself (#1866)", {
  skip_on_cran()
  set.seed(1866)
  dat <- .temporal_missing_cov_fixture()
  dat$x[5L] <- NA
  filled <- .temporal_missing_cov_fit(
    value ~ 0 + trait + ifelse(is.na(x), 0, x) +
      temporal_indep(0 + trait | series, time = occasion),
    dat
  )
  expect_s3_class(filled, "gllvmTMB_multi")
  flagged <- .temporal_missing_cov_fit(
    value ~ 0 + trait + is.na(x) +
      temporal_indep(0 + trait | series, time = occasion),
    dat
  )
  expect_s3_class(flagged, "gllvmTMB_multi")
})

test_that("the advice for a missing temporal covariate can be followed (#1866)", {
  skip_on_cran()
  set.seed(1866)
  dat <- .temporal_missing_cov_fixture()
  dat <- rbind(dat, transform(dat[dat$occasion == 7L, ], occasion = 9L))
  dat$x[5L] <- NA
  formula <- value ~ 0 + trait + x +
    temporal_indep(0 + trait | series, time = occasion)
  err <- expect_error(
    .temporal_missing_cov_fit(formula, dat),
    class = "gllvmTMB_temporal_missing_covariate"
  )
  msg <- gsub("[[:space:]]+", " ", rlang::cnd_message(err))
  expect_match(msg, "remove every trait row", fixed = TRUE)
  ## Long row numbers mean nothing to a user who supplied wide data.
  expect_no_match(msg, "missing row")
  keep <- !(dat$series == dat$series[5L] & dat$occasion == dat$occasion[5L])
  expect_s3_class(
    .temporal_missing_cov_fit(formula, dat[keep, ]), "gllvmTMB_multi"
  )
})

test_that("a covariate that is not left in the model may be missing (#1866)", {
  skip_on_cran()
  set.seed(1866)
  dat <- .temporal_missing_cov_fixture()
  dat$z <- stats::rnorm(nrow(dat))
  dat$x[5L] <- NA
  plain <- .temporal_missing_cov_fit(
    value ~ 0 + trait + z +
      temporal_indep(0 + trait | series, time = occasion),
    dat
  )
  for (f in list(
    value ~ 0 + trait + z + x - x +
      temporal_indep(0 + trait | series, time = occasion),
    value ~ 0 + trait + z * x - x - z:x +
      temporal_indep(0 + trait | series, time = occasion)
  )) {
    expect_equal(
      .temporal_missing_cov_fit(f, dat)$opt$objective, plain$opt$objective
    )
  }
})

test_that("a row dropped for its response may have a missing covariate (#1866)", {
  skip_on_cran()
  set.seed(1866)
  dat <- .temporal_missing_cov_fixture()
  dat$value <- exp(dat$value)
  ## log(-1) is NaN, so the fit drops this whole panel before it reads x.
  dat <- rbind(dat, transform(dat[dat$occasion == 7L, ], occasion = 9L))
  drop <- dat$series == "s1" & dat$occasion == 7L
  dat$value[drop] <- -1
  dat$x[drop] <- NA
  fit <- .temporal_missing_cov_fit(
    log(value) ~ 0 + trait + x +
      temporal_indep(0 + trait | series, time = occasion),
    dat
  )
  expect_s3_class(fit, "gllvmTMB_multi")
})

test_that("the temporal check leaves other formula errors alone (#1866)", {
  skip_on_cran()
  dat <- .temporal_missing_cov_fixture()
  dat$x[5L] <- NA
  err <- expect_error(.temporal_missing_cov_fit(
    value ~ . + temporal_indep(0 + trait | series, time = occasion), dat
  ))
  expect_no_match(conditionMessage(err), "no 'data' argument", fixed = TRUE)
})

test_that("every covariate missing at the first affected point is named (#1866)", {
  skip_on_cran()
  dat <- .temporal_missing_cov_fixture()
  dat$g <- factor(rep(c("a", "b"), length.out = nrow(dat)))
  dat$x[5L] <- NA
  dat$g[5L] <- NA
  err <- expect_error(
    .temporal_missing_cov_fit(
      value ~ 0 + trait + g + log(x^2) +
        temporal_indep(0 + trait | series, time = occasion),
      dat
    ),
    class = "gllvmTMB_temporal_missing_covariate"
  )
  msg <- gsub("[[:space:]]+", " ", cli::ansi_strip(rlang::cnd_message(err)))
  expect_match(msg, "Covariates g and log(x^2) have missing values", fixed = TRUE)
})
