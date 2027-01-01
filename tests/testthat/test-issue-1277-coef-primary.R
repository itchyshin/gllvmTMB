## refs #1277: the *_coef() helpers are the primary response-column API. The
## slope helpers keep working; the grid article gives the replacement for each.

.grid_article_lines <- function() {
  path <- gllvmTMB_vignette_source_path("articles", "api-keyword-grid.Rmd")
  skip_if(is.na(path), "pkgdown articles are not in this check tree")
  readLines(path, warn = FALSE)
}

.coef_primary_fixture <- function() {
  withr::local_seed(1277L)
  columns <- paste0("sp", 1:6)
  dat <- expand.grid(
    unit = factor(seq_len(16L)),
    trait = factor(columns, levels = columns)
  )
  dat$x <- stats::rnorm(nrow(dat))
  k <- as.integer(dat$trait)
  dat$value <- 0.2 * k + stats::rnorm(6L, sd = 0.6)[k] * dat$x +
    stats::rnorm(nrow(dat), sd = 0.4)
  K <- 0.5^abs(outer(1:6, 1:6, "-"))
  dimnames(K) <- list(columns, columns)
  list(data = dat, K = K, columns = columns)
}

.fit_coef_primary <- function(fx, term, env, fixed = "0 + trait") {
  f <- stats::as.formula(paste("value ~", fixed, "+", term), env = env)
  suppressMessages(gllvmTMB(
    f, data = fx$data, trait = "trait", unit = "unit", family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE), silent = TRUE
  ))
}

test_that("each replacement in the grid article is the same model (#1277)", {
  skip_if_not_installed("ape")
  skip_if_not_installed("fmesher")
  txt <- .grid_article_lines()
  rows <- grep("^\\| `[a-z_]*slope\\(x \\| trait.*`[a-z]+_coef\\(", txt, value = TRUE)
  calls <- regmatches(rows, gregexpr("`[^`]+`", rows))
  calls <- lapply(calls, gsub, pattern = "`", replacement = "", fixed = TRUE)
  expect_setequal(
    sub("\\(.*", "", vapply(calls, `[[`, character(1), 1L)),
    c("slope", "phylo_slope", "animal_slope", "kernel_slope", "spatial_slope")
  )

  fx <- .coef_primary_fixture()
  env <- new.env(parent = globalenv())
  env$A <- env$K <- fx$K
  env$tree <- withr::with_seed(1L, ape::rcoal(6L, tip.label = fx$columns))
  env$column_mesh <- make_mesh(
    data.frame(trait = fx$columns, e = c(0, 1, 0, 1, 2, 2), n = c(0, 0, 1, 1, 0, 1)),
    c("e", "n"), cutoff = 0.2, id_col = "trait"
  )
  for (pair in calls) {
    old <- .fit_coef_primary(fx, pair[[1L]], env)
    new <- .fit_coef_primary(fx, pair[[2L]], env)
    expect_equal(old$opt$convergence, 0L, info = pair[[1L]])
    expect_equal(new$opt$objective, old$opt$objective, tolerance = 1e-8,
                 info = pair[[2L]])
    expect_identical(length(new$opt$par), length(old$opt$par), info = pair[[2L]])
    expect_equal(
      unname(extract_Sigma(new, level = "column_coef")$Sigma),
      unname(extract_Sigma(old, level = "column_slope")$Sigma),
      tolerance = 1e-6, info = pair[[2L]]
    )
  }
})

test_that("the differences the grid article names are real (#1277)", {
  fx <- .coef_primary_fixture()
  env <- new.env(parent = globalenv())
  env$K <- fx$K
  ## Without rho = 1 the kernel mixture is estimated: one more parameter.
  fixed <- .fit_coef_primary(fx, "kernel_coef(0 + x | trait, K = K, rho = 1)", env)
  free <- .fit_coef_primary(fx, "kernel_coef(0 + x | trait, K = K)", env)
  expect_identical(length(free$opt$par), length(fixed$opt$par) + 1L)
  expect_null(eval(formals(phylo_coef)$rho))
  expect_identical(eval(formals(animal_coef)$rho), 1)
  expect_identical(eval(formals(spatial_coef)$rho), 1)
  ## A fixed slope for each response column: accepted by slope(), not by
  ## column_coef().
  separate <- "0 + trait + (0 + trait):x"
  expect_s3_class(
    .fit_coef_primary(fx, "slope(x | trait)", env, separate), "gllvmTMB"
  )
  expect_error(
    .fit_coef_primary(fx, "column_coef(0 + x | trait)", env, separate),
    class = "gllvmTMB_column_coef_fixed_overlap"
  )
})

test_that("species slopes: the *_coef() form is taught first and fits the same model (#1277)", {
  skip_if_not_installed("ape")
  txt <- .grid_article_lines()
  chunk <- function(name) {
    from <- grep(paste0("^```\\{r ", name, "[,}]"), txt)
    expect_length(from, 1L)
    to <- from + which(txt[-seq_len(from)] == "```")[1L]
    list(at = from, terms = Filter(
      function(e) identical(e[[1L]], as.name("~")),
      as.list(parse(text = txt[(from + 1L):(to - 1L)]))
    ))
  }
  new <- chunk("species-slope-gaussian")
  old <- chunk("species-slope-copied-column")
  expect_lt(new$at, old$at)
  expect_length(new$terms, 2L)
  expect_length(old$terms, 2L)

  withr::local_seed(12771L)
  species_names <- paste0("sp", 1:8)
  dat <- expand.grid(
    cell_id = factor(1:60), trait = factor(species_names, levels = species_names)
  )
  k <- as.integer(dat$trait)
  dat$lat <- stats::rnorm(60L)[dat$cell_id]
  dat$group <- factor(ifelse(k < 5L, "a", "b"))
  dat$species <- factor(as.character(dat$trait), levels = species_names)
  eta <- 0.1 * k + (0.2 + 0.3 * (k > 4L) + stats::rnorm(8L, sd = 0.4)[k]) * dat$lat +
    0.6 * stats::rnorm(60L)[dat$cell_id] +
    rep(c(0.6, -0.6), 4L)[k] * stats::rnorm(60L)[dat$cell_id]
  dat$value <- eta + stats::rnorm(nrow(dat), sd = 0.4)
  env <- new.env(parent = globalenv())
  env$A <- diag(8L)
  dimnames(env$A) <- list(species_names, species_names)
  env$tree <- withr::with_seed(2L, ape::rcoal(8L, tip.label = species_names))
  fit <- function(f, data = dat, family = gaussian()) {
    environment(f) <- env
    suppressWarnings(suppressMessages(gllvmTMB(
      f, data = data, trait = "trait", unit = "cell_id", family = family,
      control = gllvmTMBcontrol(se = FALSE), silent = TRUE
    )))
  }
  for (i in seq_along(new$terms)) {
    a <- fit(stats::as.formula(new$terms[[i]]))
    b <- fit(stats::as.formula(old$terms[[i]]))
    expect_equal(a$opt$convergence, 0L)
    expect_equal(a$opt$objective, b$opt$objective, tolerance = 1e-6)
    expect_identical(length(a$opt$par), length(b$opt$par))
  }

  ## Counts: only the copied-column route fits.
  counts <- dat
  counts$value <- stats::rpois(nrow(dat), exp(eta))
  expect_error(
    fit(value ~ 0 + trait + column_coef(0 + lat | trait), counts, poisson()),
    "Gaussian"
  )
  p <- fit(value ~ 0 + trait + animal_slope(lat | species, A = A), counts, poisson())
  expect_equal(p$opt$convergence, 0L)
})

test_that("following the wide-data advice gives the long slope() model (#1277)", {
  skip_if_not_installed("tidyr")
  fx <- .coef_primary_fixture()
  ## Wide data hold one x per row, so x is constant within a unit.
  fx$data$x <- fx$data$x[match(fx$data$unit, fx$data$unit)]
  fx$data$value <- fx$data$value +
    c(-0.8, 0.5, 1, -0.4, 0.9, 0.2)[as.integer(fx$data$trait)] * fx$data$x
  wide <- stats::reshape(
    fx$data, idvar = c("unit", "x"), timevar = "trait", direction = "wide"
  )
  names(wide) <- sub("^value\\.", "", names(wide))
  fit_wide <- function(f) suppressMessages(gllvmTMB(
    f, data = wide, unit = "unit", family = gaussian(),
    control = gllvmTMBcontrol(se = FALSE), silent = TRUE
  ))
  ## The slope helper is refused; the message names both parts of the new call.
  e <- expect_error(
    fit_wide(traits(sp1, sp2, sp3, sp4, sp5, sp6) ~ 1 + x + slope(x | trait)),
    class = "gllvmTMB_column_slope_wide_unsupported"
  )
  expect_match(conditionMessage(e), "column_coef(0 + x | trait)", fixed = TRUE)
  expect_match(conditionMessage(e), "shared(x)", fixed = TRUE)
  ## A plain x is one fixed slope per response column; that stop says so too.
  e <- expect_error(
    fit_wide(traits(sp1, sp2, sp3, sp4, sp5, sp6) ~ 1 + x + column_coef(0 + x | trait)),
    class = "gllvmTMB_column_coef_fixed_overlap"
  )
  expect_match(conditionMessage(e), "shared(x)", fixed = TRUE)

  new <- fit_wide(
    traits(sp1, sp2, sp3, sp4, sp5, sp6) ~ 1 + shared(x) + column_coef(0 + x | trait)
  )
  old <- .fit_coef_primary(fx, "slope(x | trait)", globalenv(), "0 + trait + x")
  expect_equal(new$opt$convergence, 0L)
  expect_equal(new$opt$objective, old$opt$objective, tolerance = 1e-8)
  expect_identical(length(new$opt$par), length(old$opt$par))
})

test_that("phylo_slope() and animal_slope() by group take counts and wide data (#1277)", {
  ## ?gllvmTMB and the reference index limit "Gaussian long-format" to the
  ## response-column form for this reason.
  skip_if_not_installed("ape")
  skip_if_not_installed("tidyr")
  withr::local_seed(12772L)
  groups <- paste0("g", 1:12)
  tree <- ape::rcoal(12L, tip.label = groups)
  A <- diag(12L)
  dimnames(A) <- list(groups, groups)
  wide <- data.frame(
    unit = factor(1:96), g = factor(rep(groups, 8L), levels = groups),
    x = stats::rnorm(96L)
  )
  b <- stats::rnorm(12L, sd = 0.5)[wide$g]
  wide$a <- stats::rpois(96L, exp(0.8 + b * wide$x))
  wide$b <- stats::rpois(96L, exp(1.1 + b * wide$x))
  fit <- function(f) suppressWarnings(suppressMessages(gllvmTMB(
    f, data = wide, unit = "unit", family = poisson(),
    control = gllvmTMBcontrol(se = FALSE), silent = TRUE
  )))
  expect_equal(
    fit(traits(a, b) ~ 1 + phylo_slope(x | g, tree = tree))$opt$convergence, 0L
  )
  expect_equal(
    fit(traits(a, b) ~ 1 + animal_slope(x | g, A = A))$opt$convergence, 0L
  )
})

test_that("the grid article teaches *_coef() before the slope helpers (#1277)", {
  txt <- .grid_article_lines()
  outside <- txt[seq(grep("^## What sits outside the grid", txt), length(txt))]
  first <- function(x) min(grep(x, outside, fixed = TRUE))
  expect_lt(first("`phylo_coef(1 + x | trait, tree = tree)`"), first("phylo_slope("))
  expect_lt(first("`column_coef(1 + x | trait)`"), first("`slope("))
})

test_that("help for each slope helper names its replacement (#1277)", {
  replacement <- c(
    slope = "column_coef", phylo_slope = "phylo_coef",
    animal_slope = "animal_coef", kernel_slope = "kernel_coef",
    spatial_slope = "spatial_coef"
  )
  for (old in names(replacement)) {
    path <- gllvmTMB_pkg_file("man", paste0(old, ".Rd"))
    txt <- paste(readLines(path, warn = FALSE), collapse = " ")
    expect_match(txt, paste0(replacement[[old]], "(0 + x | trait"),
                 fixed = TRUE, info = old)
  }
})
