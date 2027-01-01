test_that(".unload_tmb_fixture unloads after a successful free", {
  env <- new.env()
  env$obj <- list(env = new.env())
  freed <- 0L
  unloaded <- character()
  expect_true(.unload_tmb_fixture(
    "fake", env,
    free = function(o) freed <<- freed + 1L,
    unload = function(d) unloaded <<- c(unloaded, d)
  ))
  expect_identical(freed, 1L)
  expect_identical(unloaded, "fake")
})

test_that(".unload_tmb_fixture warns and skips unload when a free fails", {
  env <- new.env()
  env$obj <- list(env = new.env())
  unloaded <- character()
  expect_warning(
    res <- .unload_tmb_fixture(
      "fake", env,
      free = function(o) stop("boom"),
      unload = function(d) unloaded <<- c(unloaded, d)
    ),
    "FreeADFun failed"
  )
  expect_false(res)
  expect_length(unloaded, 0L)
})
