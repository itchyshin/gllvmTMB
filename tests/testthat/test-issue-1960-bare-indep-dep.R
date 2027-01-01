## #1960: bare `indep()` / `dep()` (no `lhs | group` formula) used to hit
## `e[[2L]]` in the sugar rewriter and surface as "subscript out of bounds".

test_that("bare indep() and dep() abort with a grammar error (#1960)", {
  df <- data.frame(
    unit = factor(rep(1:4, each = 2)),
    trait = factor(rep(c("t1", "t2"), 4)),
    value = c(1, 2, 3, 4, 5, 6, 7, 8)
  )

  indep_msg <- tryCatch(
    gllvmTMB(
      value ~ 0 + trait + indep(),
      data = df,
      unit = "unit",
      trait = "trait",
      family = poisson()
    ),
    error = function(e) conditionMessage(e)
  )
  expect_match(indep_msg, "covariance specification")
  expect_match(indep_msg, "indep\\(0 \\+ trait \\| unit\\)")
  expect_false(grepl("subscript out of bounds", indep_msg, fixed = TRUE))

  dep_msg <- tryCatch(
    gllvmTMB(
      value ~ 0 + trait + dep(),
      data = df,
      unit = "unit",
      trait = "trait",
      family = poisson()
    ),
    error = function(e) conditionMessage(e)
  )
  expect_match(dep_msg, "covariance specification")
  expect_match(dep_msg, "dep\\(0 \\+ trait \\| unit\\)")
  expect_false(grepl("subscript out of bounds", dep_msg, fixed = TRUE))
})
.issue_1960_message <- function(term) {
  df <- data.frame(
    unit = factor(rep(1:4, each = 2)),
    trait = factor(rep(c("t1", "t2"), 4)),
    occ = rep(1:2, 4),
    value = c(1, 2, 3, 4, 5, 6, 7, 8)
  )
  tryCatch(
    {
      suppressWarnings(suppressMessages(gllvmTMB(
        stats::as.formula(paste("value ~ 0 + trait +", term)),
        data = df, unit = "unit", trait = "trait", family = poisson()
      )))
      "NO ERROR"
    },
    error = function(e) {
      gsub("\\s+", " ", cli::ansi_strip(conditionMessage(e)))
    }
  )
}

test_that("every covariance keyword with empty brackets names itself (#1960)", {
  keywords <- c(
    "indep", "dep", "scalar", "unique", "phylo_indep", "phylo_dep",
    "phylo_latent", "phylo_scalar", "phylo_unique", "phylo", "phylo_slope",
    "animal_slope", "spatial_indep", "spatial_dep", "spatial_latent",
    "spatial_scalar", "spatial_unique", "temporal_indep", "temporal_dep",
    "temporal_latent"
  )
  for (kw in keywords) {
    msg <- .issue_1960_message(paste0(kw, "()"))
    expect_match(
      msg, paste0(kw, "()` requires a covariance specification"),
      fixed = TRUE, info = kw
    )
    ## The hint shows the same keyword with an example argument.
    expect_match(msg, paste0("Use `", kw, "\\([^)]"), info = kw)
    expect_no_match(msg, "subscript out of bounds", fixed = TRUE, info = kw)
  }
})

test_that("a missing bar is reported under the keyword the user wrote (#1960)", {
  terms <- c(
    indep = "indep(0 + trait)", indep = "indep(unit)", dep = "dep(trait)",
    scalar = "scalar(unit)", unique = "unique(0 + trait)",
    animal_slope = "animal_slope(occ)"
  )
  for (i in seq_along(terms)) {
    msg <- .issue_1960_message(terms[[i]])
    expect_match(
      msg, paste0("first argument of `", names(terms)[[i]], "()`"),
      fixed = TRUE, info = terms[[i]]
    )
    expect_no_match(msg, "\\b(diag|rr|spde|phylo_slope)\\(", info = terms[[i]])
  }
})

test_that("the argument check only looks at additive terms (#1960)", {
  check <- gllvmTMB:::.assert_covstruct_args
  expect_null(check(quote(0 + trait + factor(x, levels = unique(x)))))
  expect_null(check(quote(phylo_scalar(species) + (indep(0 + trait | unit)))))
  expect_null(check(quote(animal_slope(x || trait))))
  expect_error(check(quote(0 + trait + (indep()))), "covariance specification")
})
