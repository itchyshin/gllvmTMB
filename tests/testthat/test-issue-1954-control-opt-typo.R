test_that("gllvmTMBcontrol(opt = ...) names optArgs (#1954)", {
  err <- expect_error(
    gllvmTMBcontrol(opt = list(iter.max = 200, eval.max = 250)),
    class = "gllvmTMB_control_opt_typo"
  )
  expect_match(conditionMessage(err), "optArgs", fixed = TRUE)
  expect_match(conditionMessage(err), "optimizer", fixed = TRUE)
})

test_that("ordinary gllvmTMBcontrol() calls work from outside the namespace (#1954)", {
  ## A user's workspace sees the exported functions only.
  user_env <- new.env(parent = globalenv())
  user_env$gllvmTMBcontrol <- gllvmTMBcontrol
  user_env$iters <- 200
  ctrl <- eval(
    quote(gllvmTMBcontrol(optArgs = list(control = list(iter.max = iters)))),
    user_env
  )
  expect_identical(ctrl$optArgs, list(control = list(iter.max = 200)))
  expect_false("opt" %in% names(ctrl))
  ## Which arguments the caller named must still be recorded.
  expect_true(gllvmTMBcontrol(optimizer = "optim")$optimizer_explicit)
  expect_false(gllvmTMBcontrol()$optimizer_explicit)
})
