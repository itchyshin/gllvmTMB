## #1397: a collapsed ordinal cutpoint increment (empty intermediate
## category) must raise a boundary flag instead of passing check_gllvmTMB().

test_that("#1397: collapsed ordinal log-increment fires boundary_ordinal_cutpoint", {
  fake_fit <- list(
    report = list(),
    opt = list(par = c(b_fix = 0.67, ordinal_log_increments = -0.6,
                       ordinal_log_increments = -21.5,
                       ordinal_log_increments = 0.2)),
    use = list()
  )
  expect_true("boundary_ordinal_cutpoint" %in%
                gllvmTMB:::.gllvmTMB_boundary_flags(fake_fit))
})

test_that("#1397: healthy ordinal log-increments do not fire the flag", {
  fake_fit <- list(
    report = list(),
    opt = list(par = c(b_fix = 0.67, ordinal_log_increments = -0.6,
                       ordinal_log_increments = 0.1)),
    use = list()
  )
  expect_false("boundary_ordinal_cutpoint" %in%
                 gllvmTMB:::.gllvmTMB_boundary_flags(fake_fit))
})

test_that("#1397: mi() cumulative-logit theta_ord increments are screened, base cutpoint is not", {
  ## theta_ord = (free base c_1, log-increments...): entry 1 is a cutpoint,
  ## not an increment, so a very negative c_1 must NOT fire the flag.
  base_only <- list(report = list(),
                    opt = list(par = c(theta_ord = -30, theta_ord = 0.2,
                                       theta_ord = -0.4)),
                    use = list())
  expect_false("boundary_ordinal_cutpoint" %in%
                 gllvmTMB:::.gllvmTMB_boundary_flags(base_only))
  collapsed <- list(report = list(),
                    opt = list(par = c(theta_ord = 0.5, theta_ord = -12,
                                       theta_ord = 0.1)),
                    use = list())
  expect_true("boundary_ordinal_cutpoint" %in%
                gllvmTMB:::.gllvmTMB_boundary_flags(collapsed))
})

test_that("#1397: the increment floor scales with sd_thresh (log(sd_thresh))", {
  fit <- list(report = list(),
              opt = list(par = c(ordinal_log_increments = -8)),
              use = list())
  ## -8 > log(1e-4) = -9.21: not collapsed at the default ...
  expect_false("boundary_ordinal_cutpoint" %in%
                 gllvmTMB:::.gllvmTMB_boundary_flags(fit))
  ## ... but collapsed once sd_thresh is raised so log(sd_thresh) > -8.
  expect_true("boundary_ordinal_cutpoint" %in%
                gllvmTMB:::.gllvmTMB_boundary_flags(fit, sd_thresh = 1e-3))
})

test_that("#1397: the floor is strict (exactly log(sd_thresh) is not flagged) and any one collapsed increment flags", {
  floor_default <- log(1e-4)
  at_floor <- list(report = list(),
                   opt = list(par = c(ordinal_log_increments = floor_default)),
                   use = list())
  expect_false("boundary_ordinal_cutpoint" %in%
                 gllvmTMB:::.gllvmTMB_boundary_flags(at_floor))
  below_floor <- list(report = list(),
                      opt = list(par = c(ordinal_log_increments = floor_default - 1e-6)),
                      use = list())
  expect_true("boundary_ordinal_cutpoint" %in%
                gllvmTMB:::.gllvmTMB_boundary_flags(below_floor))
  ## Several collapsed increments: still one flag, reported once.
  two_collapsed <- list(report = list(),
                        opt = list(par = c(ordinal_log_increments = -12,
                                           ordinal_log_increments = 0.3,
                                           ordinal_log_increments = -20)),
                        use = list())
  flags <- gllvmTMB:::.gllvmTMB_boundary_flags(two_collapsed)
  expect_identical(sum(flags == "boundary_ordinal_cutpoint"), 1L)
})


.fit_ordinal_cat_1397 <- function(empty = integer(), drop_top = FALSE,
                                  family = ordinal_probit()) {
  set.seed(8)
  n <- 60
  d <- expand.grid(trait = factor("a"), unit = factor(sprintf("u%02d", 1:n)))
  y <- as.integer(cut(rnorm(n) + rnorm(n, sd = 0.7),
                      c(-Inf, -1, -0.3, 0.4, 1.2, Inf)))
  for (k in empty) y[y == k] <- k + 1L
  if (drop_top) y[y == 5L] <- 4L
  d$value <- y
  suppressWarnings(suppressMessages(
    gllvmTMB(value ~ 1, data = d, unit = "unit", trait = "trait",
             family = family, control = gllvmTMBcontrol(n_init = 1, se = FALSE))
  ))
}

test_that("#1397: a real fit with an empty middle category fires the flag (probit and logit)", {
  skip_on_cran()
  for (fam in list(ordinal_probit(), ordinal_logit())) {
    fit <- .fit_ordinal_cat_1397(empty = 3L, family = fam)
    expect_true("boundary_ordinal_cutpoint" %in% fit$fit_health$boundary_flags)
  }
})

test_that("#1397: a real fit with all categories observed does not fire the flag", {
  skip_on_cran()
  fit <- .fit_ordinal_cat_1397()
  expect_false("boundary_ordinal_cutpoint" %in% fit$fit_health$boundary_flags)
})

test_that("#1397 known limitation: an unobserved top category is not flagged (K shrinks)", {
  skip_on_cran()
  ## K is inferred as the largest observed code, so an unobserved top level
  ## yields a clean K = 4 fit with one fewer increment and no boundary flag.
  ## This pins the documented limitation; a future fix should change it.
  for (fam in list(ordinal_probit(), ordinal_logit())) {
    fit <- .fit_ordinal_cat_1397(drop_top = TRUE, family = fam)
    expect_length(
      fit$opt$par[names(fit$opt$par) == "ordinal_log_increments"], 2L
    )
    expect_false("boundary_ordinal_cutpoint" %in% fit$fit_health$boundary_flags)
  }
})
