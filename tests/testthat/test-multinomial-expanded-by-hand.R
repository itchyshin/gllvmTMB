## Data that the user expanded into contrast rows, and fits saved before the
## expansion kept its row map.

.mn_hand_quiet <- function(expr) suppressWarnings(suppressMessages(expr))

.mn_hand_fit <- function(formula, data, family, ...) {
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  .mn_hand_quiet(gllvmTMB(
    formula, data = data, unit = "unit", family = family,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), ...
  ))
}

## A 4-category trait m and a Gaussian trait g; `raw` is the ordinary long
## data and `rows` the same data with the contrast rows written out.
.mn_hand_data <- function(n = 100L) {
  set.seed(12)
  u <- stats::rnorm(n)
  x <- stats::rnorm(n)
  eta <- cbind(0, u + 0.4 * x, -u, 0.5 * u) - log(-log(matrix(stats::runif(4L * n), n)))
  m <- max.col(eta)
  g <- u + stats::rnorm(n)
  unit <- factor(seq_len(n))
  contrasts <- data.frame(
    unit = rep(unit, each = 3L), x = rep(x, each = 3L),
    trait = paste0("m:", rep(2:4, n)), y = as.numeric(rep(m, each = 3L) == rep(2:4, n)),
    fam = "m", .multinom_group_ = rep(seq_len(n) - 1L, each = 3L), .multinom_L_ = 3L
  )
  gaussian <- data.frame(unit = unit, x = x, trait = "g", y = g, fam = "g",
                         .multinom_group_ = -1L, .multinom_L_ = 0L)
  rows <- rbind(gaussian, contrasts)
  rows$trait <- factor(rows$trait, levels = c("g", "m:2", "m:3", "m:4"))
  rows$fam <- factor(rows$fam, levels = c("g", "m"))
  raw <- data.frame(unit = rep(unit, 2L), x = rep(x, 2L), y = c(g, m),
                    trait = factor(rep(c("g", "m"), each = n), levels = c("g", "m")))
  raw$fam <- raw$trait
  families <- list(g = stats::gaussian(), m = multinomial())
  attr(families, "family_var") <- "fam"
  list(rows = rows, raw = raw, families = families)
}

.mn_hand_formula <- y ~ 0 + trait + (0 + trait):x + latent(0 + trait | unit, d = 1, unique = FALSE)

.mn_hand_sigma <- function(fit) {
  unname(.mn_hand_quiet(extract_Sigma(fit, level = "unit", part = "total",
                                      link_residual = "auto"))$Sigma)
}

test_that("contrast names of hand-expanded data do not change any number", {
  skip_on_cran()
  d <- .mn_hand_data()
  plain <- .mn_hand_fit(.mn_hand_formula, d$rows, d$families)
  other <- d$rows
  levels(other$trait) <- c("g", "alpha", "beta", "gamma")
  named <- .mn_hand_fit(.mn_hand_formula, other, d$families)
  raw <- .mn_hand_fit(.mn_hand_formula, d$raw, d$families)
  expect_identical(as.numeric(logLik(named)), as.numeric(logLik(plain)))
  expect_equal(as.numeric(logLik(raw)), as.numeric(logLik(plain)), tolerance = 1e-10)
  expect_identical(.mn_hand_sigma(named), .mn_hand_sigma(plain))
  expect_equal(.mn_hand_sigma(raw), .mn_hand_sigma(plain), tolerance = 1e-8)
  latent <- unname(.mn_hand_quiet(extract_Sigma(
    named, level = "unit", part = "total", link_residual = "none"))$Sigma)
  expect_equal((.mn_hand_sigma(named) - latent)[2:4, 2:4],
               pi^2 / 6 * (diag(3) + 1), tolerance = 1e-10)
  cross <- function(fit) .mn_hand_quiet(extract_cross_correlations(fit, link_residual = "none"))
  expect_identical(nrow(cross(named)), 1L)
  expect_identical(cross(named)$multiple_r, cross(plain)$multiple_r)
  status <- function(fit) {
    check <- .mn_hand_quiet(as.data.frame(check_gllvmTMB(fit, laplace_accuracy = FALSE)))
    check <- check[grepl("multinom", check$component), c("component", "status", "value")]
    ## The trait is called after its first contrast when there is no other name.
    check$value <- gsub("(m|alpha)@", "", check$value)
    check
  }
  expect_identical(status(named), status(plain))
})

test_that("contrast rows in another order inside an observation, or of observations, fit alike", {
  skip_on_cran()
  d <- .mn_hand_data()
  plain <- .mn_hand_fit(.mn_hand_formula, d$rows, d$families)
  ## Blocks stay whole; their order, and the order inside each, is random.
  set.seed(1)
  block <- ifelse(d$rows$.multinom_group_ < 0L, -seq_len(nrow(d$rows)), d$rows$.multinom_group_)
  mixed <- d$rows[order(match(block, sample(unique(block))), stats::runif(nrow(d$rows))), ]
  ## A number on the other rows is not an observation.
  mixed$.multinom_group_[mixed$fam == "g"] <- NA
  fit <- .mn_hand_fit(.mn_hand_formula, mixed, d$families)
  ## The same parameter values give the same likelihood; the optimum agrees too.
  expect_equal(fit$tmb_obj$fn(plain$opt$par), plain$tmb_obj$fn(plain$opt$par), tolerance = 1e-8)
  expect_equal(as.numeric(logLik(fit)), as.numeric(logLik(plain)), tolerance = 1e-6)
  expect_equal(.mn_hand_sigma(fit), .mn_hand_sigma(plain), tolerance = 1e-3)
})

test_that("contrast rows that would be misread stop before the template is called", {
  skip_on_cran()
  d <- .mn_hand_data()
  rows <- d$rows
  stops <- function(data, pattern, ...) {
    expect_error(.mn_hand_fit(.mn_hand_formula, data, d$families, ...), pattern,
                 class = "gllvmTMB_multinomial_contrast_rows")
  }
  set.seed(2)
  stops(rows[sample(nrow(rows)), ], "not next to each other")
  first <- which(rows$.multinom_group_ == 5L)
  stops(rows[-first[1L], ], "contrast row is missing or repeated")
  stops(rows[-first[3L], ], "contrast row is missing or repeated")
  ## Two adjacent observations with one number.
  same <- rows
  same$.multinom_group_[first] <- 4L
  stops(same, "two observations share a number")
  twice <- rows
  twice$trait[first[2L]] <- twice$trait[first[1L]]
  stops(twice, "same contrasts")
  part <- rows
  part$y[first[2L]] <- NA
  stops(part, "some but not all", missing = miss_control(response = "include"))
  stops(part, "missing or repeated")
  two <- rows
  two$y[first] <- 1
  stops(two, "at most one 1")
  coded <- rows
  coded$y[first] <- c(0, 2, 0)
  stops(coded, "at most one 1")
  bare <- rows
  bare$.multinom_L_ <- NULL
  stops(bare, "both columns")
  ## The whole observation missing is fine.
  whole <- rows
  whole$y[first] <- NA
  fit <- .mn_hand_fit(.mn_hand_formula, whole, d$families,
                      missing = miss_control(response = "include"))
  expect_identical(predict_missing(fit)$original_row, first)
})

test_that("the contrast rows of one observation need one unit and one weight", {
  skip_on_cran()
  d <- .mn_hand_data()
  rows <- d$rows
  first <- which(rows$.multinom_group_ == 5L)
  moved <- rows
  moved$unit[first[3L]] <- "9"
  expect_error(.mn_hand_fit(.mn_hand_formula, moved, d$families), "different units",
               class = "gllvmTMB_multinomial_contrast_rows")
  w <- rep(1, nrow(rows))
  uneven <- replace(w, which(rows$fam == "m" & rows$y == 1), 3)
  expect_error(.mn_hand_fit(.mn_hand_formula, rows, d$families, weights = uneven), "differ",
               class = "gllvmTMB_multinomial_contrast_rows")
  expect_error(
    .mn_hand_fit(.mn_hand_formula, rows, d$families, weights = replace(w, first[2L], 0)),
    "differ", class = "gllvmTMB_multinomial_contrast_rows"
  )
  ## One weight per observation, up to rounding, is right: weight 2 on every
  ## observation of a fixed-effects model doubles the log-likelihood.
  only <- droplevels(rows[rows$fam == "m", ])
  fixed <- y ~ 0 + trait + (0 + trait):x
  one <- .mn_hand_fit(fixed, only, multinomial())
  two <- .mn_hand_fit(fixed, only, multinomial(),
                      weights = 2 * (1 + rep(c(0, 1e-12, -1e-12), nrow(only) / 3L)))
  expect_equal(two$opt$objective, 2 * one$opt$objective, tolerance = 1e-8)
})

test_that("binomial trial counts in `weights` are not held to the contrast-row rule", {
  skip_on_cran()
  d <- .mn_hand_data()
  rows <- d$rows
  other <- rows$fam == "g"
  set.seed(5)
  trials <- ifelse(other, sample(3:8, nrow(rows), TRUE), 1)
  rows$y[other] <- stats::rbinom(sum(other), trials[other], 0.4)
  families <- list(g = stats::binomial(), m = multinomial())
  attr(families, "family_var") <- "fam"
  fit <- .mn_hand_fit(.mn_hand_formula, rows, families, weights = trials)
  expect_identical(fit$tmb_data$n_trials[other], as.numeric(trials[other]))
  expect_true(all(fit$tmb_data$weights_i == 1))
})

test_that("a single multinomial family works on hand-expanded data", {
  skip_on_cran()
  d <- .mn_hand_data()
  rows <- droplevels(d$rows[d$rows$fam == "m", ])
  rownames(rows) <- NULL
  rows$y[4:6] <- NA
  formula <- y ~ 0 + trait + (0 + trait):x
  keep <- miss_control(response = "include")
  fit <- .mn_hand_fit(formula, rows, multinomial(), missing = keep)
  raw <- d$raw[d$raw$trait == "m", ]
  raw$trait <- factor("m")
  raw$y[2L] <- NA
  ref <- .mn_hand_fit(formula, rbind(raw), multinomial(), missing = keep)
  expect_equal(as.numeric(logLik(fit)), as.numeric(logLik(ref)), tolerance = 1e-10)
  p <- .mn_hand_quiet(predict(fit, type = "response"))
  q <- .mn_hand_quiet(predict(ref, type = "response"))
  expect_equal(p$est, q$est, tolerance = 1e-8)
  expect_identical(p$trait, q$trait)
  expect_identical(p$category, ifelse(q$category == "1", NA_character_, q$category))
  expect_identical(predict_missing(fit)$original_row, 4:6)
  expect_identical(predict_missing(ref)$original_row, rep(2L, 3L))
})

test_that("predict_missing() gives NA rows for a fit saved without the row map", {
  skip_on_cran()
  d <- .mn_hand_data()
  raw <- d$raw
  raw$y[c(3L, 120L)] <- NA
  fit <- .mn_hand_fit(.mn_hand_formula, raw, d$families,
                      missing = miss_control(response = "include"))
  expect_no_warning(now <- predict_missing(fit))
  expect_identical(now$original_row, c(3L, rep(120L, 3L)))
  fit$multinomial_meta$source_row <- NULL
  expect_warning(old <- predict_missing(fit), "Refit the model",
                 class = "gllvmTMB_multinomial_original_row_unknown")
  expect_identical(old$original_row, rep(NA_integer_, 4L))
  expect_identical(old[names(old) != "original_row"], now[names(now) != "original_row"])
})

test_that("two traits with the same contrast name stop with both names", {
  categories <- c("x", "a:b", "b")
  wide <- data.frame(unit = factor(1:30), n = rep(1:3, 10L))
  wide$m <- factor(categories[wide$n], levels = categories)
  wide[["m:a"]] <- rev(wide$m)
  expect_error(
    .mn_hand_fit(traits(m, `m:a`) ~ 1, wide, multinomial()),
    "m:a:b.*fits the traits.*\"m\" and \"m:a\"", class = "gllvmTMB_multinomial_name_clash"
  )
  long <- data.frame(
    unit = factor(rep(1:30, 2L)), y = rep(wide$n, 2L),
    trait = factor(rep(c("m", "m:3"), each = 30L))
  )
  families <- list(m = multinomial(), `m:3` = ordinal_probit())
  attr(families, "family_var") <- "trait"
  expect_error(
    .mn_hand_fit(y ~ 0 + trait, long, families),
    "\"m\" and \"m:3\"|\"m:3\" and \"m\"", class = "gllvmTMB_multinomial_name_clash"
  )
})
