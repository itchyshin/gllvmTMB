.parse_w22a <- function(f) {
  .parse_column_coef_formula(f, "trait", c("trait", "x", "y"), response_vars = "y")
}

test_that("coefficient markers require a bar and reject IID rho with guidance", {
  expect_error(.parse_w22a(y ~ column_coef(1 | trait, rho = NULL)),
               "Remove", class = "gllvmTMB_column_coef_invalid_syntax")
  expect_error(.parse_w22a(y ~ kernel_coef(K = 1 | trait)), "requires a coefficient")
  expect_error(.parse_w22a(y ~ column_coef(base::sum(x, trait))),
               "must have form", class = "gllvmTMB_column_coef_invalid_syntax")
  expect_error(.parse_w22a(y ~ column_coef(1 + x + x | trait)), "distinct")
  expect_false(.parse_w22a(y ~ column_coef(1 + x || trait))$correlated)
})

test_that("only non-NULL sources reach the phylo and animal rewrites", {
  empty <- NULL
  M <- diag(2)
  p <- .parse_w22a(y ~ phylo_coef(1 | trait, tree = empty, vcv = M))
  expect_identical(names(p$call)[-1], c("formula", "vcv"))
  a <- .parse_w22a(y ~ animal_coef(1 | trait, pedigree = NULL, A = M, Ainv = empty))
  expect_identical(.column_coef_animal_source_expr(a$call), quote(M))
  expect_identical(a$rho, 1)
  expect_identical(.parse_w22a(y ~ animal_coef(1 | trait, A = NULL, Ainv = M))$call[["Ainv"]],
                   quote(M))
  expect_identical(
    names(.parse_w22a(y ~ phylo_coef(1 | trait, tree = NULL))$call)[-1], "formula")
  for (f in list(y ~ phylo_coef(1 | trait, tree = M, vcv = M),
                 y ~ animal_coef(1 | trait, Ainv = empty),
                 y ~ animal_coef(1 | trait, pedigree = M, A = M),
                 y ~ kernel_coef(1 | trait, K = empty),
                 y ~ spatial_coef(1 | trait, mesh = empty))) {
    expect_error(.parse_w22a(f), "Supply|Build",
                 class = "gllvmTMB_column_coef_source_invalid")
  }
})

test_that("kernel names and matrices have scalar and square shapes", {
  K <- diag(2)
  for (label in list(" ", matrix("x"))) {
    expect_no_error(.parse_w22a(y ~ kernel_coef(1 | trait, K, name = label)))
  }
  for (label in list("", NA_character_, c("a", "b"))) {
    expect_error(.parse_w22a(y ~ kernel_coef(1 | trait, K, name = label)),
                 "non-empty", class = "gllvmTMB_column_coef_source_invalid")
  }
  for (bad in list(1:2, matrix(1, 2, 3), matrix("x"))) {
    expect_error(.parse_w22a(y ~ kernel_coef(1 | trait, bad)), "square numeric",
                 class = "gllvmTMB_column_coef_source_invalid")
  }
  expect_identical(.parse_w22a(y ~ kernel_coef(1 | trait, K))$rho_mode, "estimated")
})

test_that("rho distinguishes fixed scalars from NULL in the formula environment", {
  K <- diag(2)
  for (r in list(TRUE, Inf, NaN, numeric(), -1, 2)) {
    expect_error(.parse_w22a(y ~ kernel_coef(1 | trait, K, rho = r)),
                 "finite scalar", class = "gllvmTMB_column_coef_invalid_syntax")
  }
  r <- NULL
  expect_null(.parse_w22a(y ~ phylo_coef(1 | trait, vcv = K, rho = r))$rho)
  expect_error(.parse_w22a(y ~ animal_coef(1 | trait, A = K, rho = r)),
               "Omit", class = "gllvmTMB_column_coef_rho_not_admitted")
  expect_error(.parse_w22a(y ~ spatial_coef(1 | trait, mesh = m, rho = 0.5)),
               "Omit", class = "gllvmTMB_column_coef_rho_not_admitted")
  expect_identical(.parse_w22a(y ~ animal_coef(1 | trait, A = K, rho = 0L))$rho, 0)
})

test_that("column_data keys are checked and unused odd fields are left alone", {
  prepare <- function(d) .column_data_prepare(d, "trait", c("a", "b"), "y")
  d <- data.frame(trait = factor(c("b", "a")), x = 1:2)
  expect_identical(prepare(d)$data$x, 2:1)
  expect_no_error(prepare(setNames(d, c("trait", " "))))
  expect_no_error(prepare(cbind(d, x = 3:4)))
  d$trait <- matrix(c("a", "b"), 2)
  expect_identical(prepare(d)$data$x, 1:2)
  d$trait <- c("a", "")
  expect_error(prepare(d), "empty keys", class = "gllvmTMB_column_data_invalid")
})
