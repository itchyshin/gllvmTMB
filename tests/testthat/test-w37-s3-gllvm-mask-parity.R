## A retained rank-one fit, with one unit and two Gaussian traits.
mask_parity_fit <- function() {
  structure(list(
    data = data.frame(trait = factor(c("ash", "elm")), unit = factor(c("A", "A"))),
    trait_col = "trait", unit_col = "unit", n_traits = 2L, n_sites = 1L, d_B = 1L,
    use = list(rr_B = TRUE, rr_W = FALSE, diag_B = TRUE, diag_W = FALSE),
    report = list(Lambda_B = matrix(c(1, 2), ncol = 1L), sd_B = c(1, 2)),
    tmb_data = list(trait_id = 0:1, family_id_vec = c(0L, 0L), link_id_vec = c(0L, 0L)),
    tmb_obj = list(env = list(last.par.best = c(z_B = 0.25)))
  ), class = c("gllvmTMB_multi", "gllvmTMB"))
}

test_that("generic detection inspects executable calls without evaluating them", {
  for (fn in list(
    NULL, NA, NaN, sum, function(x) {}, function(x) UseMethod(),
    function(x) UseMethod(""), function(x) UseMethod(NA_character_),
    function(x) UseMethod(, x), function(x) UseMethod(stop("must not run")),
    function(x) quote(UseMethod("fake")),
    function(x) base::substitute(UseMethod("fake")),
    function(x) expression(UseMethod("fake")),
    function(x) ~ UseMethod("fake"),
    function(x) function(y) UseMethod("inner"),
    function(x) { inner <- function(y) UseMethod("inner"); x[, 1L] }
  )) {
    expect_false(.gllvm_mask_is_generic(fn), info = paste(deparse(fn), collapse = " "))
  }
  expect_true(.gllvm_mask_is_generic(function(x) base::UseMethod("real")))
  expect_true(.gllvm_mask_is_generic(function(x) UseMethod(object = x, generic = "real")))
  expect_true(.gllvm_mask_is_generic(function(x) {
    helper <- function(y) y
    if (length(x[, , drop = FALSE])) UseMethod(generic = "real")
  }))
  expect_true(.gllvm_mask_is_generic(stats::simulate))
})

test_that("forwarding preserves empty dimensions, names, missing values and visibility", {
  payload <- matrix(c(NA_real_, NaN, 1, 2), 2L, dimnames = list(
    unit = c("u1", "u2"), trait = c("ash", "elm")
  ))
  take <- function(fit, rows, cols) invisible(fit[rows, cols, drop = FALSE])
  for (i in list(integer(), 1L, 1:2, c(2L, NA_integer_, 2L))) {
    for (j in list(integer(), "ash", c("elm", "ash"))) {
      result <- withVisible(.gllvm_mask_call(take, payload, i, cols = j))
      expect_identical(result, withVisible(take(payload, i, j)))
    }
  }
})

test_that("masked accessors match native calls with positional, object and fit arguments", {
  fit <- mask_parity_fit()
  targets <- list(
    getLoadings = getLoadings, getLV = getLV,
    getResidualCov = getResidualCov, getResidualCor = getResidualCor, VP = VP
  )
  for (name in names(targets)) {
    method <- .gllvm_mask_methods[[name]]
    expected <- targets[[name]](fit)
    expect_identical(method(fit), expected)
    expect_identical(method(object = fit), expected)
    expect_identical(method(fit = fit), expected)
    if (name != "VP") {
      expect_identical(method(fit, "unit"), expected)
      expect_error(method(fit, level = "invalid"), "unit_obs")
    }
  }
  fit$report$Lambda_B[, 1L] <- c(NA_real_, NaN)
  expected <- matrix(c(NA_real_, NaN), 2L, dimnames = list(c("ash", "elm"), "LV1"))
  expect_identical(.gllvm_mask_getLoadings(fit), expected)
  expect_identical(.gllvm_mask_getLV(fit, "unit", "none", FALSE), getLV(fit))
  expect_null(.gllvm_mask_getLV(fit, level = "unit_obs"))
  expect_null(.gllvm_mask_getLoadings(fit, level = "unit_obs"))
  fit$n_sites <- 0L
  fit$tmb_obj$env$last.par.best <- numeric()
  fit$data$unit <- factor(c(NA, NA))
  expect_identical(dim(.gllvm_mask_getLV(fit)), c(0L, 1L))
  fit$use$rr_B <- fit$use$diag_B <- FALSE
  expect_identical(dim(.gllvm_mask_VP(fit)), c(2L, 0L))
})

test_that("a masked call cannot replace its target or silently replace the fit", {
  fit <- mask_parity_fit()
  expect_error(.gllvm_mask_getLV(fit, fn = function(...) 99L), "fn")
  expect_error(.gllvm_mask_getLV(fit, fit = list()), "fit")
  expect_error(.gllvm_mask_getLV(, fit))
  expect_error(.gllvm_mask_VP(fit, extra = TRUE), "extra")
  expect_error(.gllvm_mask_getLV(fit, se = TRUE, rotate = "promax"),
               class = "gllvmTMB_getLV_se_rotated_unsupported")
})

test_that("masked simulate uses stats dispatch and preserves the response mask", {
  fit <- structure(list(
    bridge_input = list(y = matrix(c(1, NA), 2L), mask = matrix(c(1, 0), 2L)),
    family = "poisson", beta_cov = c(0, 1), trait_names = c("ash", "elm"),
    unit_names = "A"
  ), class = c("gllvmTMB_julia", "gllvmTMB"))
  sim <- .gllvm_mask_methods$simulate(fit, 1L, seed = 12L)
  expect_identical(sim, stats::simulate(fit, nsim = 1L, seed = 12L))
  expect_identical(dimnames(sim), list(c("ash:A", "elm:A"), "sim_1"))
  expect_identical(is.na(as.vector(sim)), c(FALSE, TRUE))
  fit$response_mask <- matrix(TRUE, 1L, 2L)
  expect_error(.gllvm_mask_simulate(fit, seed = 12L), "response-mask")
  expect_error(.gllvm_mask_simulate(mask_parity_fit(), nsim = NA), "nsim")
})

## Exercise base registration in a private table, even without suggested gllvm.
mask_parity_namespace <- function() {
  ns <- new.env(parent = baseenv())
  ns$writes <- 0L
  for (name in c(names(.gllvm_mask_methods), "ordiplot")) {
    ns[[name]] <- eval(bquote(function(object, ...) UseMethod(generic = .(name))), ns)
  }
  ns
}

mask_parity_register <- function(ns) {
  register <- .register_gllvm_masking_methods
  bindings <- new.env(parent = environment(register))
  bindings$isNamespaceLoaded <- function(pkg) !is.null(ns)
  bindings$asNamespace <- function(pkg) ns
  bindings$registerS3method <- function(...) {
    ns$writes <- ns$writes + 1L
    base::registerS3method(...)
  }
  environment(register) <- bindings
  register
}

test_that("registration is repeatable and restores only missing or stale entries", {
  expect_identical(withVisible(mask_parity_register(NULL)()), withVisible(invisible(FALSE)))
  ns <- mask_parity_namespace()
  register <- mask_parity_register(ns)
  expect_identical(withVisible(register()), withVisible(invisible(TRUE)))
  tab <- ns$.__S3MethodsTable__.
  expect_setequal(.gllvm_mask_classes, c(
    "gllvmTMB", "gllvmTMB_multi", "gllvmTMB_mspl", "gllvmTMB_va", "gllvmTMB_julia"
  ))
  for (name in names(.gllvm_mask_methods)) {
    for (cls in .gllvm_mask_classes) {
      expect_identical(tab[[paste(name, cls, sep = ".")]], .gllvm_mask_methods[[name]])
    }
  }
  expect_identical(ls(tab, pattern = "^ordiplot[.]"), "ordiplot.gllvmTMB_multi")
  writes <- ns$writes
  register()
  expect_identical(ns$writes, writes)
  rm(ordiplot.gllvmTMB_multi, envir = tab)
  tab$getLV.gllvmTMB <- identity
  register()
  expect_identical(ns$writes, writes + 2L)
  ## Compare with the table registration reads from: covr instruments namespace
  ## bindings but not the function copies stored in that list.
  expect_identical(tab$getLV.gllvmTMB, .gllvm_mask_methods$getLV)
  fit <- mask_parity_fit()
  expect_identical(tab$getLV.gllvmTMB(fit), getLV(fit))
  expect_true(is.function(tab$ordiplot.gllvmTMB_multi))
})

test_that("registration skips missing, foreign, plain and mismatched generics", {
  ns <- mask_parity_namespace()
  rm(getLoadings, envir = ns)
  ns$getResidualCor <- 1L
  ns$getResidualCov <- evalq(function(object) {}, ns)
  ns$VP <- evalq(function(object) UseMethod("other"), ns)
  ns$ordiplot <- evalq(function(object) quote(UseMethod("ordiplot")), ns)
  ## A re-export has its own S3 table. Use a private one to avoid touching stats.
  foreign <- mask_parity_namespace()
  ns$simulate <- foreign$simulate
  mask_parity_register(ns)()
  expect_null(foreign$.__S3MethodsTable__.)
  expect_setequal(ls(ns$.__S3MethodsTable__.), paste0("getLV.", .gllvm_mask_classes))
})

test_that("a retained load hook stops registering methods after unload", {
  ns <- mask_parity_namespace()
  hook <- .gllvm_mask_on_gllvm_load
  bindings <- new.env(parent = environment(hook))
  bindings$.register_gllvm_masking_methods <- mask_parity_register(ns)
  environment(hook) <- bindings
  bindings$.gllvm_mask_hook_installed <- TRUE
  expect_true(hook("gllvm", "path"))
  tab <- ns$.__S3MethodsTable__.
  rm(getLV.gllvmTMB, envir = tab)
  bindings$.gllvm_mask_hook_installed <- FALSE
  expect_identical(withVisible(hook("gllvm", "path")), withVisible(invisible(FALSE)))
  expect_null(tab$getLV.gllvmTMB)
})

test_that("UseMethod forwards named fit and object under the masking generics", {
  ns <- mask_parity_namespace()
  mask_parity_register(ns)()
  ## Ordinary environments need visible method bindings for UseMethod lookup.
  getLV <- ns$getLV
  getLV.gllvmTMB_multi <- ns$.__S3MethodsTable__.$getLV.gllvmTMB_multi
  ordiplot <- ns$ordiplot
  ordiplot.gllvmTMB_multi <- ns$.__S3MethodsTable__.$ordiplot.gllvmTMB_multi
  fit <- mask_parity_fit()
  expect_identical(getLV(fit = fit, se = FALSE), getLV(object = fit))
  grDevices::pdf(NULL)
  on.exit(grDevices::dev.off(), add = TRUE)
  expected <- withVisible(ordiplot(fit, biplot = FALSE))
  expect_false(expected$visible)
  expect_identical(expected$value$scores, getLV(fit))
  expect_identical(withVisible(ordiplot(object = fit, biplot = FALSE)), expected)
  expect_identical(withVisible(ordiplot(fit = fit, biplot = FALSE)), expected)
})
