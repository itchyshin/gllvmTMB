## refs #1277: the *_slope() helpers warn only where a *_coef() call fits the
## same model. The names stay until at least gllvmTMB 1.0.

.slope_dep_fixture <- function() {
  withr::local_seed(12773L)
  columns <- paste0("sp", 1:6)
  dat <- expand.grid(
    unit = factor(seq_len(16L)),
    trait = factor(columns, levels = columns)
  )
  dat$x <- stats::rnorm(16L)[dat$unit]
  k <- as.integer(dat$trait)
  dat$value <- 0.2 * k + stats::rnorm(6L, sd = 0.6)[k] * dat$x +
    stats::rnorm(nrow(dat), sd = 0.4)
  dat$species <- factor(as.character(dat$trait), levels = columns)
  ## A grouping that is not the response column.
  dat$id <- factor(paste0("sp", (as.integer(dat$unit) - 1L) %% 6L + 1L),
                   levels = columns)
  K <- 0.5^abs(outer(1:6, 1:6, "-"))
  dimnames(K) <- list(columns, columns)
  env <- new.env(parent = globalenv())
  env$K <- env$A <- K
  list(data = dat, env = env, columns = columns)
}

## Returns the deprecation warnings raised by one fit, and no others.
.slope_dep_warnings <- function(fx, term, family = gaussian(),
                                fixed = "0 + trait", data = fx$data,
                                reset = TRUE, trait = "trait",
                                collapse = TRUE, ...) {
  withr::local_options(gllvmTMB.quiet_grammar_notes = FALSE)
  if (reset) {
    seen <- gllvmTMB:::.gllvmTMB_deprecation_seen
    rm(list = grep("^slope-helper-", ls(seen), value = TRUE), envir = seen)
  }
  f <- stats::as.formula(paste("value ~", fixed, "+", term), env = fx$env)
  found <- list()
  withCallingHandlers(
    suppressMessages(gllvmTMB(
      f, data = data, trait = trait, unit = "unit", family = family,
      control = gllvmTMBcontrol(se = FALSE), silent = TRUE, ...
    )),
    warning = function(w) {
      if (inherits(w, "gllvmTMB_slope_helper_deprecated")) {
        found[[length(found) + 1L]] <<- conditionMessage(w)
      }
      invokeRestart("muffleWarning")
    }
  )
  if (!collapse) return(unlist(found))
  vapply(found, function(m) gsub("\\s+", " ", m), character(1))
}

## The advised call, cut from the message with its line breaks left in, as a
## user would copy it.
.slope_dep_advice <- function(message) {
  regmatches(message, regexpr(
    "(?s)[a-z]+_coef\\(.*\\)(?=\\s*`+\\s+fits\\s+the\\s+same\\s+model)",
    message, perl = TRUE
  ))
}

test_that("slope() and kernel_slope() warn and name the replacement (#1277)", {
  fx <- .slope_dep_fixture()
  w <- .slope_dep_warnings(fx, "slope(x | trait)")
  expect_length(w, 1L)
  expect_match(w, "column_coef(0 + x | trait)", fixed = TRUE)
  expect_match(w, "at least gllvmTMB 1.0", fixed = TRUE)
  expect_match(w, "column_coef", fixed = TRUE)
  w <- .slope_dep_warnings(fx, "kernel_slope(x || trait, K = K)")
  expect_length(w, 1L)
  expect_match(w, "kernel_coef(0 + x || trait, K = K, rho = 1)", fixed = TRUE)
})

test_that("phylo_slope() and animal_slope() warn for response columns (#1277)", {
  skip_if_not_installed("ape")
  fx <- .slope_dep_fixture()
  fx$env$tree <- withr::with_seed(1L, ape::rcoal(6L, tip.label = fx$columns))
  fx$env$Ainv <- Matrix::Matrix(solve(fx$env$K), sparse = TRUE)
  cases <- c(
    "phylo_slope(x | trait, tree = tree)" =
      "phylo_coef(0 + x | trait, tree = tree, rho = 1)",
    "phylo_slope(x | trait, A = A)" =
      "phylo_coef(0 + x | trait, vcv = A, rho = 1)",
    "phylo_slope(x | trait, Ainv = Ainv)" =
      "phylo_coef(0 + x | trait, vcv = Matrix::Matrix(Ainv, sparse = TRUE), rho = 1)",
    "animal_slope(x | trait, A = A)" =
      "animal_coef(0 + x | trait, A = A, rho = 1)",
    ## A grouping column that copies the response-column labels.
    "phylo_slope(x | species, tree = tree)" =
      "phylo_coef(0 + x | trait, tree = tree, rho = 1)",
    "animal_slope(x | species, A = A)" =
      "animal_coef(0 + x | trait, A = A, rho = 1)"
  )
  for (old in names(cases)) {
    w <- .slope_dep_warnings(fx, old)
    expect_length(w, 1L)
    expect_match(w, cases[[old]], fixed = TRUE, info = old)
  }
  ## The advice for a precision matrix fits the same model.
  fit <- function(term) {
    f <- stats::as.formula(paste("value ~ 0 + trait +", term), env = fx$env)
    suppressWarnings(suppressMessages(gllvmTMB(
      f, data = fx$data, trait = "trait", unit = "unit", family = gaussian(),
      control = gllvmTMBcontrol(se = FALSE), silent = TRUE
    )))
  }
  old <- "phylo_slope(x | trait, Ainv = Ainv)"
  expect_equal(fit(cases[[old]])$opt$objective, fit(old)$opt$objective,
               tolerance = 1e-6)
})

test_that("spatial_slope() warns for response columns (#1277)", {
  skip_if_not_installed("fmesher")
  fx <- .slope_dep_fixture()
  fx$env$column_mesh <- make_mesh(
    data.frame(trait = fx$columns, e = c(0, 1, 0, 1, 2, 2), n = c(0, 0, 1, 1, 0, 1)),
    c("e", "n"), cutoff = 0.2, id_col = "trait"
  )
  w <- .slope_dep_warnings(fx, "spatial_slope(x | trait, mesh = column_mesh)")
  expect_length(w, 1L)
  expect_match(w, "spatial_coef(0 + x | trait, mesh = column_mesh)", fixed = TRUE)
})

test_that("no warning where no *_coef() call fits the same model (#1277)", {
  fx <- .slope_dep_fixture()
  none <- function(...) expect_length(.slope_dep_warnings(fx, ...), 0L)
  ## A grouping that is not the response column.
  none("animal_slope(x | id, A = A)")
  ## Counts: the *_coef() helpers are Gaussian only.
  counts <- fx$data
  counts$value <- withr::with_seed(3L, stats::rpois(nrow(counts), 3))
  none("animal_slope(x | species, A = A)", family = poisson(), data = counts)
  ## A separate fixed slope per response column: column_coef() refuses it.
  none("slope(x | trait)", fixed = "0 + trait + (0 + trait):x")
  ## The replacements themselves, which reuse the slope engines.
  none("column_coef(0 + x | trait)")
  none("kernel_coef(0 + x | trait, K = K, rho = 1)")
  none("animal_coef(0 + x | trait, A = A, rho = 1)")
})

test_that("no warning where the dense source labels differ (#1277)", {
  ## phylo_coef() needs labels that match the response columns exactly; the
  ## slope helper subsets a larger matrix.
  fx <- .slope_dep_fixture()
  big <- paste0("sp", 1:8)
  fx$env$KB <- 0.5^abs(outer(1:8, 1:8, "-"))
  dimnames(fx$env$KB) <- list(big, big)
  fewer <- droplevels(fx$data[fx$data$trait != "sp6", ])
  none <- function(...) expect_length(.slope_dep_warnings(fx, ...), 0L)
  none("phylo_slope(x | trait, vcv = KB)")
  none("phylo_slope(x | trait, A = KB)")
  none("phylo_slope(x | trait, vcv = K)", data = fewer)
  none("phylo_slope(x | trait)", phylo_vcv = fx$env$KB)
  ## animal_coef() accepts extra labels, so its advice still runs.
  expect_length(.slope_dep_warnings(fx, "animal_slope(x | trait, A = KB)"), 1L)
})

test_that("a top-level source is named as a matrix or a tree (#1277)", {
  skip_if_not_installed("ape")
  fx <- .slope_dep_fixture()
  tree <- withr::with_seed(1L, ape::rcoal(6L, tip.label = fx$columns))
  w <- .slope_dep_warnings(fx, "phylo_slope(x | trait)", phylo_vcv = fx$env$K)
  expect_length(w, 1L)
  expect_match(w, "phylo_coef(0 + x | trait, vcv = <your matrix>, rho = 1)",
               fixed = TRUE)
  w <- .slope_dep_warnings(fx, "phylo_slope(x | trait)", phylo_tree = tree)
  expect_length(w, 1L)
  expect_match(w, "phylo_coef(0 + x | trait, tree = <your tree>, rho = 1)",
               fixed = TRUE)
  ## A top-level tree wins over `A`, and animal_coef() takes no tree.
  expect_length(
    .slope_dep_warnings(fx, "animal_slope(x | trait, A = A)", phylo_tree = tree),
    0L
  )
})

test_that("no warning where a top-level tree replaces the term's source (#1277)", {
  ## The slope helper uses the top-level tree; a *_coef() term would not.
  skip_if_not_installed("ape")
  fx <- .slope_dep_fixture()
  fx$env$TR <- withr::with_seed(1L, ape::rcoal(6L, tip.label = fx$columns))
  TR2 <- withr::with_seed(2L, ape::rcoal(6L, tip.label = fx$columns))
  none <- function(...) expect_length(.slope_dep_warnings(fx, ...), 0L)
  none("phylo_slope(x | trait, tree = TR)", phylo_tree = TR2)
  none("phylo_slope(x | trait, vcv = K)", phylo_tree = fx$env$TR)
  ## The same tree in both places is the model the replacement fits.
  w <- .slope_dep_warnings(fx, "phylo_slope(x | trait, tree = TR)",
                           phylo_tree = fx$env$TR)
  expect_length(w, 1L)
  expect_match(w, "phylo_coef(0 + x | trait, tree = TR, rho = 1)", fixed = TRUE)
})

test_that("no warning next to another phylogenetic or animal tier (#1277)", {
  ## The slope on a copied grouping column fits; the *_coef() call would not.
  skip_if_not_installed("ape")
  fx <- .slope_dep_fixture()
  fx$env$TR <- withr::with_seed(1L, ape::rcoal(6L, tip.label = fx$columns))
  none <- function(...) {
    expect_length(.slope_dep_warnings(fx, ..., cluster = "species"), 0L)
  }
  none(paste("phylo_slope(x | species, tree = TR) +",
             "phylo_indep(0 + trait | species, tree = TR)"))
  none(paste("phylo_latent(species, d = 1, tree = TR) +",
             "phylo_slope(x | species, tree = TR)"))
  none(paste("phylo_slope(x | species, tree = TR) +",
             "phylo_dep(0 + trait | species, tree = TR)"))
  none(paste("animal_slope(x | species, A = A) +",
             "animal_indep(0 + trait | species, A = A)"))
  none(paste("animal_slope(x | species, A = A) +",
             "animal_latent(species, d = 1, A = A)"))
})

test_that("ordinary covariance terms keep the warning (#1277)", {
  fx <- .slope_dep_fixture()
  one <- function(term) expect_length(.slope_dep_warnings(fx, term), 1L)
  one("latent(0 + trait | unit, d = 1) + slope(x | trait)")
  one("slope(x | trait) + indep(0 + trait | unit)")
  one("animal_slope(x | species, A = A) + (1 | id)")
})

test_that("no warning for a term source next to a top-level matrix (#1277)", {
  ## The advised sparse `vcv` clashes with the global `phylo_vcv`.
  fx <- .slope_dep_fixture()
  fx$env$Ainv <- Matrix::Matrix(solve(fx$env$K), sparse = TRUE)
  expect_length(
    .slope_dep_warnings(fx, "phylo_slope(x | trait, Ainv = Ainv)",
                        phylo_vcv = fx$env$K),
    0L
  )
})

test_that("each slope helper warns once per session (#1277)", {
  fx <- .slope_dep_fixture()
  expect_length(.slope_dep_warnings(fx, "slope(x | trait)"), 1L)
  expect_length(.slope_dep_warnings(fx, "slope(x | trait)", reset = FALSE), 0L)
})

test_that("the advised call quotes names that need backticks (#1277)", {
  skip_if_not_installed("ape")
  skip_if_not_installed("fmesher")
  fx <- .slope_dep_fixture()
  fx$data[["soil pH"]] <- fx$data$x
  fx$data[["if"]] <- fx$data$x
  fx$data[["response col"]] <- fx$data$trait
  fx$data[["species name"]] <- fx$data$species
  fx$env[["my K"]] <- fx$env$K
  fx$env[["my Ainv"]] <- Matrix::Matrix(solve(fx$env$K), sparse = TRUE)
  fx$env[["my tree"]] <- withr::with_seed(
    1L, ape::rcoal(6L, tip.label = fx$columns)
  )
  fx$env[["my mesh"]] <- make_mesh(
    data.frame(trait = fx$columns, e = c(0, 1, 0, 1, 2, 2), n = c(0, 0, 1, 1, 0, 1)),
    c("e", "n"), cutoff = 0.2, id_col = "trait"
  )
  advice <- function(term, ...) {
    w <- .slope_dep_warnings(fx, term, collapse = FALSE, ...)
    expect_length(w, 1L)
    .slope_dep_advice(w)
  }
  cases <- c(
    "slope(`soil pH` | trait)" = "column_coef(0 + `soil pH` | trait)",
    "slope(`if` | trait)" = "column_coef(0 + `if` | trait)",
    "slope(`soil pH` + x || trait)" =
      "column_coef(0 + `soil pH` + x || trait)",
    "kernel_slope(`soil pH` | trait, K = `my K`)" =
      "kernel_coef(0 + `soil pH` | trait, K = `my K`, rho = 1)",
    "phylo_slope(x | trait, tree = `my tree`)" =
      "phylo_coef(0 + x | trait, tree = `my tree`, rho = 1)",
    "phylo_slope(x | trait, Ainv = `my Ainv`)" =
      "phylo_coef(0 + x | trait, vcv = Matrix::Matrix(`my Ainv`, sparse = TRUE), rho = 1)",
    "animal_slope(`soil pH` | `species name`, A = `my K`)" =
      "animal_coef(0 + `soil pH` | trait, A = `my K`, rho = 1)",
    "spatial_slope(`soil pH` | trait, mesh = `my mesh`)" =
      "spatial_coef(0 + `soil pH` | trait, mesh = `my mesh`)"
  )
  ## Several widths, so that a line break would fall inside a name.
  for (width in c(40L, 60L, 80L)) {
    withr::local_options(cli.width = width, cli.condition_width = width)
    for (old in names(cases)) {
      expect_identical(str2lang(advice(old)), str2lang(cases[[old]]),
                       info = paste(old, "at width", width))
    }
    new <- advice("slope(x | `response col`)", trait = "response col",
                  fixed = "0 + `response col`")
    expect_identical(str2lang(new),
                     str2lang("column_coef(0 + x | `response col`)"),
                     info = paste("trait column at width", width))
  }
  ## The advised text fits the same model.
  fit <- function(term) {
    f <- stats::as.formula(paste("value ~ 0 + `response col` +", term),
                           env = fx$env)
    suppressWarnings(suppressMessages(gllvmTMB(
      f, data = fx$data, trait = "response col", unit = "unit",
      family = gaussian(), control = gllvmTMBcontrol(se = FALSE), silent = TRUE
    )))
  }
  old <- "slope(`soil pH` | `response col`)"
  new <- advice(old, trait = "response col", fixed = "0 + `response col`")
  expect_equal(fit(new)$opt$objective, fit(old)$opt$objective, tolerance = 1e-6)
})
