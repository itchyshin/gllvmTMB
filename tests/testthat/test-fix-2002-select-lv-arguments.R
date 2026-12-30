## #2002: select_lv() names its own signature when it gets a fit or lacks an
## argument, instead of R's "argument is missing, with no default".

test_that("select_lv() refuses a fitted model by name (#2002)", {
  fit <- structure(list(), class = c("gllvmTMB_multi", "gllvmTMB"))
  for (call in list(
    quote(select_lv(fit)),
    quote(select_lv(fit, d_max = 2)),
    quote(select_lv(fit, ranks = 1:2, criterion = "bic"))
  )) {
    err <- expect_error(eval(call), class = "gllvmTMB_select_lv_bad_args")
    msg <- cli::ansi_strip(conditionMessage(err))
    expect_match(msg, "not a fitted model", fixed = TRUE)
    expect_match(msg, "select_lv(formula, data, d_max = ...)", fixed = TRUE)
  }
})

test_that("select_lv() names a missing formula, data or d_max (#2002)", {
  form <- value ~ 0 + trait + latent(0 + trait | site)
  dat <- data.frame(value = 1, trait = "t1", site = "a")
  cases <- list(
    d_max = quote(select_lv(form, dat)),
    data = quote(select_lv(form, d_max = 2)),
    formula = quote(select_lv(data = dat, d_max = 2))
  )
  for (arg in names(cases)) {
    err <- expect_error(
      eval(cases[[arg]]),
      class = "gllvmTMB_select_lv_bad_args"
    )
    expect_match(cli::ansi_strip(conditionMessage(err)), arg, fixed = TRUE)
  }
})
