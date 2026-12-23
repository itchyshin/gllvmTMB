## Rows of the supplied data that are exact copies of another row (the same
## value in every column, and the same weights) are fitted with one warning
## for each call the user makes. Ordinary
## replicated data must not warn. This replaces the refusals proposed for
## #1907 and #1951.

.copy_rows <- function(formula, data, unit = "unit") {
  .gllvmTMB_exact_copy_rows(
    formula, data, trait = "trait", unit = unit,
    unit_obs = "site_species", cluster = "species"
  )
}

.copy_data <- function(n_unit = 25L, seed = 7L) {
  set.seed(seed)
  z <- rnorm(n_unit)
  data.frame(
    unit = factor(rep(seq_len(n_unit), each = 2L)),
    trait = factor(rep(c("a", "b"), times = n_unit)),
    x = rep(rnorm(n_unit), each = 2L),
    value = as.vector(rbind(0.8 * z, 0.6 * z)) + rnorm(2L * n_unit, sd = 0.5)
  )
}

test_that("exact copies of a row are found by their row number", {
  dat <- .copy_data()
  f <- value ~ 0 + trait + x + latent(0 + trait | unit, d = 1)
  expect_identical(.copy_rows(f, dat), integer(0))
  dup <- rbind(dat, dat[c(3L, 3L, 10L), ])
  expect_identical(.copy_rows(f, dup), nrow(dat) + 1:3)
  ## A copy that differs in a predictor the model uses is not a copy.
  dup2 <- rbind(dat, transform(dat[3L, ], x = x + 1))
  expect_identical(.copy_rows(f, dup2), integer(0))
  ## A column that tells the rows apart means they are not copies, even when
  ## the model does not use it. A column that agrees does not hide a copy.
  dup3 <- dup
  dup3$entry <- seq_len(nrow(dup3))
  expect_identical(.copy_rows(f, dup3), integer(0))
  dup4 <- dup
  dup4$batch <- "b1"
  expect_identical(.copy_rows(f, dup4), nrow(dat) + 1:3)
  ## A matrix column cannot be compared row by row here: nothing is reported.
  dup5 <- dup
  dup5$m <- matrix(0, nrow(dup5), 2L)
  expect_identical(.copy_rows(f, dup5), integer(0))
  ## Rows with a missing response are left out.
  na_rows <- rbind(dat, dat[1L, ], dat[1L, ])
  na_rows$value[c(1L, nrow(dat) + 1:2)] <- NA_real_
  expect_identical(.copy_rows(f, na_rows), integer(0))
})

test_that("ordinary replicated data hold no exact copies", {
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  set.seed(11L)
  ## Three measurements per unit and trait, rounded, so some agree by chance.
  rounded <- data.frame(
    unit = factor(rep(1:20, each = 6L)),
    trait = factor(rep(rep(c("a", "b"), each = 3L), times = 20L))
  )
  rounded$value <- round(rnorm(nrow(rounded), mean = 10, sd = 0.4), 1)
  expect_gt(anyDuplicated(rounded), 0L)
  expect_identical(.copy_rows(f, rounded), integer(0))

  ## Repeated binary trials with no column that tells them apart.
  binary <- rounded
  binary$value <- rbinom(nrow(binary), 1L, 0.5)
  expect_gt(anyDuplicated(binary), 0L)
  expect_identical(.copy_rows(f, binary), integer(0))

  ## Replicates told apart by a column the model does not use.
  visits <- rounded
  visits$visit <- rep(1:3, times = 40L)
  expect_identical(.copy_rows(f, visits), integer(0))

  ## A few repeat visits that all happen to agree (zero counts of a rare
  ## species), again told apart by a column the model does not use.
  sparse <- data.frame(
    unit = factor(rep(1:20, each = 2L)),
    trait = factor(rep(c("a", "b"), times = 20L)),
    visit = 1L,
    value = rep(c(0, 3), times = 20L)
  )
  revisit <- transform(sparse[c(1L, 5L, 9L), ], visit = 2L)
  expect_identical(.copy_rows(f, rbind(sparse, revisit)), integer(0))

  ## Several species at a site: one row per site, species and trait.
  community <- expand.grid(
    trait = factor(c("a", "b")), species = factor(1:4), unit = factor(1:10)
  )
  community$value <- rnorm(nrow(community))
  expect_identical(.copy_rows(f, community), integer(0))
  expect_identical(
    .copy_rows(f, rbind(community, community[5L, ])), nrow(community) + 1L
  )
})

.copy_fit <- function(dat, formula = value ~ 0 + trait + latent(0 + trait | unit, d = 1), ...) {
  suppressMessages(gllvmTMB(
    formula, data = dat, unit = "unit", silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE), ...
  ))
}

.copy_warnings <- function(expr) {
  seen <- list()
  value <- withCallingHandlers(
    expr,
    warning = function(w) {
      if (inherits(w, "gllvmTMB_exact_copy_rows")) seen[[length(seen) + 1L]] <<- w
      invokeRestart("muffleWarning")
    }
  )
  list(value = value, warnings = seen)
}

test_that("gllvmTMB() warns once for exact copies and still fits (#1907, #1951)", {
  skip_on_cran()
  dat <- .copy_data()
  clean <- .copy_warnings(.copy_fit(dat))
  expect_length(clean$warnings, 0L)

  dup <- rbind(dat, dat[c(1L, 8L), ])
  res <- .copy_warnings(.copy_fit(dup))
  expect_length(res$warnings, 1L)
  msg <- conditionMessage(res$warnings[[1L]])
  expect_match(msg, "2 rows of", fixed = TRUE)
  expect_match(msg, "exact copies of another row", fixed = TRUE)
  expect_match(msg, paste("Rows", paste(nrow(dat) + 1:2, collapse = ", ")), fixed = TRUE)
  expect_s3_class(res$value, "gllvmTMB_multi")
  expect_identical(as.integer(stats::nobs(res$value)), nrow(dup))
})

test_that("replicated measurements fit without the copy warning", {
  skip_on_cran()
  set.seed(3L)
  z <- rep(rnorm(15L), each = 6L)
  dat <- data.frame(
    unit = factor(rep(1:15, each = 6L)),
    trait = factor(rep(rep(c("a", "b"), each = 3L), times = 15L))
  )
  dat$value <- round(z + rnorm(nrow(dat), sd = 0.3), 1)
  expect_gt(anyDuplicated(dat), 0L)
  res <- .copy_warnings(.copy_fit(dat, value ~ 0 + trait + indep(0 + trait | unit)))
  expect_length(res$warnings, 0L)
  expect_s3_class(res$value, "gllvmTMB_multi")
})

test_that("wide input names the copied wide row, once", {
  skip_on_cran()
  set.seed(9L)
  z <- rnorm(25L)
  wide <- data.frame(
    unit = factor(1:25),
    a = 0.8 * z + rnorm(25L, sd = 0.5),
    b = 0.6 * z + rnorm(25L, sd = 0.5)
  )
  wide_dup <- rbind(wide, wide[4L, ])
  res <- .copy_warnings(suppressMessages(gllvmTMB(
    traits(a, b) ~ 1 + latent(1 | unit, d = 1),
    data = wide_dup, unit = "unit", silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_length(res$warnings, 1L)
  msg <- conditionMessage(res$warnings[[1L]])
  expect_match(msg, "1 row of", fixed = TRUE)
  expect_match(msg, "Row 26", fixed = TRUE)
})

test_that("select_lv() gives the copy warning once for the whole sweep", {
  skip_on_cran()
  set.seed(21L)
  ## Three species at each site, so a unit and trait already holds several rows
  ## and the copied row does not upset the fit.
  dat <- expand.grid(
    trait = factor(c("a", "b", "c")), species = factor(1:3), unit = factor(1:30)
  )
  z <- rnorm(30L)[as.integer(dat$unit)]
  dat$value <- c(a = 0.8, b = 0.6, c = -0.5)[as.character(dat$trait)] * z +
    rnorm(nrow(dat), sd = 0.5)
  dup <- rbind(dat, dat[2L, ])
  res <- .copy_warnings(suppressMessages(select_lv(
    value ~ 0 + trait + latent(0 + trait | unit, d = 1),
    data = dup, unit = "unit", d_max = 2L, silent = TRUE,
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
  )))
  expect_length(res$warnings, 1L)
  expect_identical(nrow(res$value$table), 2L)
})

test_that("refits of the same data run the copy check once", {
  dat <- .copy_data()
  dup <- rbind(dat, dat[3L, ])
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  refit <- function() {
    .gllvmTMB_warn_exact_copy_rows(f, dup, "trait", "unit")
    "fitted"
  }
  count <- function(state, times, wrap = .gllvmTMB_copy_warning_once) {
    n <- 0L
    for (i in seq_len(times)) {
      withCallingHandlers(
        expect_identical(wrap(refit(), state), "fitted"),
        gllvmTMB_exact_copy_rows = function(w) {
          n <<- n + 1L
          invokeRestart("muffleWarning")
        }
      )
    }
    n
  }
  expect_identical(count(new.env(parent = emptyenv()), 3L), 1L)
  ## Refits of a fit that has already been checked give no warning.
  expect_identical(count(list2env(list(seen = TRUE), parent = emptyenv()), 3L), 0L)
  expect_identical(count(NULL, 3L, function(expr, state) .gllvmTMB_no_copy_warning(expr)), 0L)
  ## A sweep inside another sweep shares the outer one's single warning, and a
  ## sweep inside a refit that must stay silent stays silent.
  outer <- new.env(parent = emptyenv())
  nested <- function(expr, state) {
    .gllvmTMB_copy_warning_once(.gllvmTMB_copy_warning_once(expr, state), outer)
  }
  expect_identical(
    count(NULL, 3L, function(expr, state) nested(expr, new.env(parent = emptyenv()))),
    1L
  )
  expect_identical(
    count(NULL, 2L, function(expr, state) {
      .gllvmTMB_no_copy_warning(
        .gllvmTMB_copy_warning_once(expr, new.env(parent = emptyenv()))
      )
    }),
    0L
  )
  ## The state is put back afterwards, also after an error, so a later single
  ## fit is checked again.
  expect_error(.gllvmTMB_no_copy_warning(stop("refit failed")), "refit failed")
  expect_null(.gllvmTMB_copy_check$state)
  expect_warning(refit(), class = "gllvmTMB_exact_copy_rows")
  ## After the warning, and in refits that stay silent, the rows are not
  ## compared again.
  calls <- 0L
  local_mocked_bindings(.gllvmTMB_exact_copy_rows = function(...) {
    calls <<- calls + 1L
    1L
  })
  expect_identical(count(new.env(parent = emptyenv()), 3L), 1L)
  expect_identical(calls, 1L)
  expect_identical(count(NULL, 3L, function(expr, state) .gllvmTMB_no_copy_warning(expr)), 0L)
  expect_identical(calls, 1L)
})

test_that("weights that differ mean the rows are not copies", {
  dat <- .copy_data()
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  dup <- rbind(dat, dat[c(3L, 10L), ])
  n <- nrow(dup)
  copies <- function(w) {
    .gllvmTMB_exact_copy_rows(f, dup, "trait", "unit", weights = w)
  }
  expect_identical(copies(rep(1, n)), nrow(dat) + 1:2)
  ## Row 3 and its copy have different weights; row 10 and its copy agree.
  w <- rep(1, n)
  w[nrow(dat) + 1L] <- 2
  expect_identical(copies(w), nrow(dat) + 2L)
  ## Weights that are not one value for each row cannot be compared.
  expect_identical(copies(rep(1, n - 1L)), integer(0))
  expect_identical(copies(1), integer(0))
  ## A known sampling variance for each row is not compared either.
  expect_identical(
    .gllvmTMB_exact_copy_rows(f, dup, "trait", "unit", known_V = diag(n)),
    integer(0)
  )
})

.copy_wide <- function() {
  set.seed(4L)
  data.frame(
    site = factor(1:30),
    sp1 = rpois(30L, 0.4), sp2 = rpois(30L, 4), sp3 = rpois(30L, 3)
  )
}

test_that("vectors the formula takes from the workspace are compared too", {
  dat <- .copy_data()
  dup <- rbind(dat, dat[3L, ])
  n <- nrow(dup)
  copy <- n
  dup$s <- rep_len(0:3, n)
  dup$s[n] <- dup$s[3L]
  same <- rep(6, n)
  differs <- c(rep(6, n - 1L), 20)
  ## Trial counts, a failure count, an offset and a predictor.
  trials <- same
  expect_identical(.copy_rows(cbind(s, trials - s) ~ 0 + trait, dup), copy)
  expect_identical(.copy_rows(s ~ 0 + trait + offset(trials), dup), copy)
  expect_identical(.copy_rows(s ~ 0 + trait + trials, dup), copy)
  trials <- differs
  expect_identical(.copy_rows(cbind(s, trials - s) ~ 0 + trait, dup), integer(0))
  expect_identical(.copy_rows(cbind(s, trials) ~ 0 + trait, dup), integer(0))
  expect_identical(.copy_rows(s ~ 0 + trait + offset(trials), dup), integer(0))
  expect_identical(.copy_rows(s ~ 0 + trait + trials, dup), integer(0))
  ## A matrix with one row per row of the data cannot be compared: nothing is
  ## reported. A value that is not one per row (a rank, say) is ignored.
  trials <- cbind(same, same)
  expect_identical(.copy_rows(s ~ 0 + trait + trials, dup), integer(0))
  K <- 1L
  expect_identical(
    .copy_rows(s ~ 0 + trait + latent(0 + trait | unit, d = K), dup), copy
  )
  ## Through the fit.
  trials <- same
  expect_warning(
    gllvmTMB(cbind(s, trials - s) ~ 0 + trait, data = dup, unit = "unit",
             family = binomial(), silent = TRUE),
    class = "gllvmTMB_exact_copy_rows"
  )
  trials <- differs
  expect_no_warning(
    gllvmTMB(cbind(s, trials - s) ~ 0 + trait, data = dup, unit = "unit",
             family = binomial(), silent = TRUE),
    class = "gllvmTMB_exact_copy_rows"
  )
})

test_that("a mesh whose coordinates are not in the data stops the check", {
  dat <- .copy_data()
  dup <- rbind(dat, dat[3L, ])
  mesh <- list(xy_cols = c("X", "Y"))
  copies <- function(data) {
    .gllvmTMB_exact_copy_rows(
      value ~ 0 + trait, data, trait = "trait", unit = "unit", mesh = mesh
    )
  }
  expect_identical(copies(dup), integer(0))
  expect_identical(copies(transform(dup, X = 1, Y = 1)), nrow(dup))
  expect_identical(
    copies(transform(dup, X = seq_len(nrow(dup)), Y = 1)), integer(0)
  )
})

test_that("wide rows are compared whole, before stacking", {
  wide <- .copy_wide()
  sp <- c("sp1", "sp2", "sp3")
  copies <- function(data, weights = NULL, formula = traits(sp1, sp2, sp3) ~ 1) {
    .gllvmTMB_exact_copy_rows(
      formula, data, "trait", "site", weights = weights, response = sp
    )
  }
  expect_identical(copies(wide), integer(0))
  expect_identical(copies(rbind(wide, wide[c(4L, 7L), ])), 31:32)
  ## A second visit to site 2 that recorded one species only: it agrees with
  ## row 2 in that species and is not a copy of it.
  partial <- rbind(wide, wide[2L, ])
  partial[31L, c("sp2", "sp3")] <- NA
  expect_identical(copies(partial), integer(0))
  ## Two visits that differ in one species.
  differ <- rbind(wide, wide[2L, ])
  differ$sp3[31L] <- differ$sp3[31L] + 1L
  expect_identical(copies(differ), integer(0))
  ## The same counts, told apart by a column the model does not use.
  visits <- rbind(wide, wide[2L, ])
  visits$visit <- c(rep(1L, 30L), 2L)
  expect_identical(copies(visits), integer(0))
  ## A wide row with missing cells entered twice is a copy; a row with every
  ## trait missing adds nothing to the fit and is left out.
  gaps <- wide
  gaps$sp2[5L] <- NA
  expect_identical(copies(rbind(gaps, gaps[5L, ])), 31L)
  empty <- wide
  empty[6L, sp] <- NA
  expect_identical(copies(rbind(empty, empty[6L, ])), integer(0))
  ## Weights for each wide row, or for each cell.
  dup <- rbind(wide, wide[4L, ])
  expect_identical(copies(dup, weights = rep(1, 31L)), 31L)
  expect_identical(copies(dup, weights = c(rep(1, 30L), 2)), integer(0))
  cell <- matrix(1, 31L, 3L)
  expect_identical(copies(dup, weights = cell), 31L)
  cell[31L, 2L] <- 5
  expect_identical(copies(dup, weights = cell), integer(0))
  ## Trait columns chosen by a selection helper are still the responses.
  expect_identical(
    copies(partial, formula = traits(tidyselect::starts_with("sp")) ~ 1),
    integer(0)
  )
})

test_that("a wide row that agrees with another in one trait does not warn", {
  skip_on_cran()
  wide <- .copy_wide()
  wide$sp1[2L] <- 0L
  partial <- rbind(wide, data.frame(site = "2", sp1 = 0L, sp2 = NA, sp3 = NA))
  fit_wide <- function(data) {
    .copy_warnings(suppressMessages(gllvmTMB(
      traits(sp1, sp2, sp3) ~ 1, data = data, unit = "site",
      family = poisson(), silent = TRUE,
      control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    )))
  }
  res <- fit_wide(partial)
  expect_length(res$warnings, 0L)
  expect_identical(as.integer(stats::nobs(res$value)), 91L)
  ## A whole wide row entered twice still warns, once, with its wide row.
  res <- fit_wide(rbind(wide, wide[4L, ]))
  expect_length(res$warnings, 1L)
  expect_match(conditionMessage(res$warnings[[1L]]), "Row 31", fixed = TRUE)
})

test_that("rows with different trial counts in `weights` do not warn", {
  skip_on_cran()
  set.seed(2L)
  dat <- data.frame(
    unit = factor(rep(1:30, each = 2L)),
    trait = factor(rep(c("a", "b"), times = 30L))
  )
  dat$y <- rbinom(60L, 6L, 0.5)
  dup <- rbind(dat, dat[1L, ])
  fit_trials <- function(trials) {
    .copy_warnings(suppressMessages(gllvmTMB(
      y ~ 0 + trait + latent(0 + trait | unit, d = 1),
      data = dup, unit = "unit", family = binomial(), weights = trials,
      silent = TRUE, control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    )))
  }
  ## Row 1 has 6 trials and row 61 has 20: not the same observation.
  res <- fit_trials(c(rep(6L, 60L), 20L))
  expect_length(res$warnings, 0L)
  expect_s3_class(res$value, "gllvmTMB_multi")
  ## The same number of trials: a copy, and the message says weights agree.
  res <- fit_trials(rep(6L, 61L))
  expect_length(res$warnings, 1L)
  msg <- conditionMessage(res$warnings[[1L]])
  expect_match(msg, "Row 61", fixed = TRUE)
  expect_match(msg, "and the same `weights`", fixed = TRUE)
})

test_that("loading_profile() and suggest_lambda_constraint() do not repeat the warning", {
  skip_on_cran()
  set.seed(21L)
  dat <- expand.grid(
    trait = factor(c("a", "b", "c")), species = factor(1:3), unit = factor(1:40)
  )
  z <- rnorm(40L)[as.integer(dat$unit)]
  dat$value <- c(0.8, 0.6, -0.5)[as.integer(dat$trait)] * z +
    rnorm(nrow(dat), sd = 0.5)
  dup <- rbind(dat, dat[2L, ])
  res <- .copy_warnings(.copy_fit(
    dup, value ~ 0 + trait + latent(0 + trait | unit, d = 2, unique = FALSE)
  ))
  expect_length(res$warnings, 1L)
  fit <- res$value
  ## The fit has warned. The refits behind these calls use the same data.
  prof <- .copy_warnings(suppressMessages(loading_profile(
    fit, level = "unit", entries = cbind(2L, 1L), n_grid = 5L
  )))
  expect_length(prof$warnings, 0L)
  expect_false(is.null(prof$value))
  slc <- .copy_warnings(suppressMessages(suggest_lambda_constraint(
    fit, convention = "profile_retention"
  )))
  expect_length(slc$warnings, 0L)
  expect_false(is.null(slc$value))
})

test_that("the two-Psi cross-check refit does not repeat the warning", {
  skip_on_cran()
  skip_if_not_installed("ape")
  set.seed(1L)
  n_sp <- 24L
  tree <- ape::rcoal(n_sp)
  tree$tip.label <- paste0("sp", seq_len(n_sp))
  Cphy <- ape::vcv(tree, corr = TRUE)
  traits <- paste0("t", 1:3)
  df <- expand.grid(
    trait = traits, individual = 1:3, species = tree$tip.label,
    stringsAsFactors = FALSE
  )
  u <- MASS::mvrnorm(n_sp, rep(0, 3), diag(0.5, 3))
  g <- t(chol(Cphy)) %*% matrix(rnorm(n_sp * 3L, sd = 0.7), n_sp, 3L)
  si <- match(df$species, tree$tip.label)
  ti <- match(df$trait, traits)
  df$value <- g[cbind(si, ti)] + u[cbind(si, ti)] + rnorm(nrow(df), sd = 0.5)
  df$ind_id <- interaction(df$species, df$individual)
  df$trait <- factor(df$trait)
  df$species <- factor(df$species, levels = tree$tip.label)
  dup <- rbind(df, df[2L, ])
  res <- .copy_warnings(suppressMessages(gllvmTMB(
    value ~ 0 + trait +
      phylo_latent(species, d = 1, unique = TRUE, vcv = Cphy) +
      indep(0 + trait | species),
    data = dup, trait = "trait", unit = "ind_id", cluster = "species"
  )))
  expect_length(res$warnings, 1L)
  check <- .copy_warnings(suppressMessages(compare_indep_vs_two_psi(res$value)))
  expect_length(check$warnings, 0L)
})

test_that("data without repeats are cleared without reading every column", {
  skip_on_cran()
  set.seed(5L)
  n_unit <- 30000L
  big <- data.frame(
    unit = factor(rep(seq_len(n_unit), each = 10L)),
    trait = factor(rep(letters[1:10], times = n_unit)),
    value = rnorm(10L * n_unit)
  )
  for (k in 1:20) big[[paste0("x", k)]] <- rnorm(nrow(big))
  f <- value ~ 0 + trait + latent(0 + trait | unit, d = 1)
  ## Pasting all 23 columns of these 300,000 rows into text took about 18
  ## seconds; grouping by unit and trait takes a small part of one second.
  elapsed <- system.time(
    rows <- .gllvmTMB_exact_copy_rows(f, big, "trait", "unit")
  )[["elapsed"]]
  expect_identical(rows, integer(0))
  expect_lt(elapsed, 4)
  ## Copies in data this size are still found, with their row numbers.
  with_copies <- rbind(big, big[c(7L, 70000L), ])
  expect_identical(
    .gllvmTMB_exact_copy_rows(f, with_copies, "trait", "unit"),
    nrow(big) + 1:2
  )
})

test_that("the rows reported are the ones a plain row-by-row comparison finds", {
  ## A slow reference: paste whole rows into text. Small random data with many
  ## repeats, so that rows are dropped between columns and groups are split
  ## again afterwards (rows that were not copies were once reported here).
  slow <- function(data, key, response, weights = NULL, wide = FALSE) {
    label <- function(columns, rows, extra = NULL) {
      do.call(paste, c(
        unname(as.list(data[rows, columns, drop = FALSE])), extra, sep = "\r"
      ))
    }
    seen <- !is.na(data[response])
    rows <- which(if (wide) rowSums(seen) > 0L else rowSums(seen) == ncol(seen))
    if (sum(!duplicated(label(c(key, response), rows))) !=
        sum(!duplicated(label(key, rows)))) {
      return(integer(0))
    }
    rows[duplicated(label(
      names(data), rows, if (!is.null(weights)) list(weights[rows])
    ))]
  }
  f <- value ~ 0 + trait + x + latent(0 + trait | unit, d = 1)
  f_wide <- traits(a, b) ~ 1 + x
  n_reported <- 0L
  for (seed in 1:300) {
    set.seed(seed)
    n <- sample(6:40, 1L)
    w <- if (seed %% 3L == 0L) sample(1:2, n, replace = TRUE) else NULL
    long <- data.frame(
      unit = factor(sample(1:4, n, replace = TRUE)),
      trait = factor(sample(c("a", "b"), n, replace = TRUE)),
      x = sample(0:1, n, replace = TRUE),
      value = if (seed %% 2L) 1 else sample(1:2, n, replace = TRUE, prob = c(0.95, 0.05)),
      extra = sample(1:2, n, replace = TRUE),
      note = sample(c("p", "q"), n, replace = TRUE)
    )
    got <- .gllvmTMB_exact_copy_rows(f, long, "trait", "unit", weights = w)
    expect_identical(got, slow(long, c("unit", "trait", "x"), "value", w))
    n_reported <- n_reported + length(got)
    wide <- data.frame(
      unit = factor(sample(1:6, n, replace = TRUE)),
      x = sample(0:1, n, replace = TRUE),
      a = 1,
      b = if (seed %% 2L) NA_real_ else 2,
      extra = sample(1:2, n, replace = TRUE),
      note = sample(c("p", "q"), n, replace = TRUE)
    )
    wide$a[sample(n, 1L)] <- NA_real_
    got <- .gllvmTMB_exact_copy_rows(
      f_wide, wide, "trait", "unit", weights = w, response = c("a", "b")
    )
    expect_identical(
      got, slow(wide, c("unit", "x"), c("a", "b"), w, wide = TRUE)
    )
    n_reported <- n_reported + length(got)
  }
  ## The comparison is not empty on both sides.
  expect_gt(n_reported, 100L)
})
