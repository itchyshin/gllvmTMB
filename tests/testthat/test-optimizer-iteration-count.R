## nlminb() returns separate function and gradient counts, so its pass record
## has two rows. Iterations and accepted passes must still count each pass once.
test_that("nlminb iterations and accepted passes are counted once", {
  skip_if_not_installed("TMB")
  set.seed(1)
  d <- expand.grid(trait = factor(1:3), unit = factor(1:40))
  d$y <- rpois(nrow(d), exp(0.5 + rnorm(40, sd = 0.5)[d$unit]))
  fit <- function(passes, optimizer = "nlminb") {
    suppressMessages(suppressWarnings(gllvmTMB(
      y ~ 0 + trait + latent(0 + trait | unit, d = 1, unique = FALSE),
      data = d, trait = "trait", unit = "unit", family = poisson(),
      control = gllvmTMBcontrol(
        n_init = 1L, optimizer_passes = passes, optimizer = optimizer, se = FALSE
      )
    )))
  }

  one <- fit(1L)
  expect_identical(one$opt$passes_accepted, 1L)
  expect_equal(one$opt$iterations, one$opt$pass_history$iterations[1L])
  expect_equal(one$opt$evaluations, sum(one$opt$pass_history$evaluations))

  two <- fit(2L)
  per_pass <- two$opt$pass_history[!duplicated(two$opt$pass_history$pass), ]
  expect_identical(nrow(per_pass), 2L)
  expect_equal(two$opt$iterations, sum(per_pass$iterations))
  expect_lte(two$opt$passes_accepted, 2L)

  ## optim() already gave one row per pass.
  bfgs <- fit(1L, "optim")
  expect_identical(bfgs$opt$passes_accepted, 1L)
  expect_equal(bfgs$opt$iterations, bfgs$opt$pass_history$iterations)
})
