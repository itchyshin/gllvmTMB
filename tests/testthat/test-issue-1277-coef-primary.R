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
