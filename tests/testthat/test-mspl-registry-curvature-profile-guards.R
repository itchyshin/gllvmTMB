## Lightweight, deterministic guards for the internal MSPL registry,
## curvature availability pin and fenced profile-CI scaffold.

mspl_guard_fn <- function(name) {
  getFromNamespace(paste0(".gllvmTMB_mspl_", name), "gllvmTMB")
}

## Force the expression exactly once. Check both the diagnostic and a
## concrete next step, independent of cli's Unicode/ASCII bullet rendering.
mspl_expect_guard <- function(expr, pattern, guidance = "Use ") {
  err <- tryCatch(force(expr), error = function(e) e)
  expect_true(inherits(err, "error"))
  if (!inherits(err, "error")) {
    return(invisible(NULL))
  }
  expect_error(base::signalCondition(err), pattern)
  msg <- gsub("[[:space:]]+", " ", conditionMessage(err))
  expect_match(msg, guidance)
  invisible(err)
}

mspl_guard_objective <- function(scale = 1) {
  force(scale)
  list(
    fn = function(p) sum(scale * p^2) / 2,
    gr = function(p) scale * p
  )
}

mspl_guard_fit <- function(family = stats::gaussian(), par = c(a = 0, b = 0)) {
  structure(
    list(
      estimator = "mspl",
      estimator_id = 1L,
      family = family,
      opt = list(par = par),
      tmb_obj = mspl_guard_objective(2),
      sd_report = NULL,
      mspl = list(
        enabled = TRUE,
        active = TRUE,
        estimator = "mspl",
        family = family$family,
        inference = list(available = FALSE, calibrated = FALSE),
        unpenalized_tmb_obj = mspl_guard_objective(1)
      )
    ),
    class = "gllvmTMB"
  )
}

## These tests exercise the target helpers, not the independent estimator
## recognition policy in mspl.R. Keep the fixture independent of changes
## to that policy while retaining real family objects and objectives.
mspl_guard_local_fit_predicate <- function(env = parent.frame()) {
  testthat::local_mocked_bindings(
    .gllvmTMB_is_mspl = function(fit) {
      is.list(fit) && identical(fit[["estimator"]], "mspl")
    },
    .package = "gllvmTMB",
    .env = env
  )
}

test_that("link decoding accepts first-element IDs and remains warning-free on bad IDs", {
  link <- mspl_guard_fn("link_name")
  expect_identical(link(0L), "logit")
  expect_identical(link(1), "probit")
  expect_identical(link("2"), "cloglog")
  expect_identical(link(c(1L, 1L)), "probit")
  expect_identical(link(c(2L, 0L)), "cloglog")
  expect_identical(link(c(id = 0)), "logit")
  for (bad in list(NULL, integer(), character(), NA, NA_real_, NaN,
                   Inf, -Inf, -1L, 3L, 0.9, 2^40, "", "bad", "1.5",
                   TRUE, 1i, list(0L), matrix(0), factor("0"))) {
    expect_identical(link(bad), NA_character_)
  }
})

test_that("family-aware link decoding respects the family fence and ID zero", {
  resolve <- mspl_guard_fn("family_link_name")
  for (fid in c(0L, 9L)) {
    expect_identical(resolve(fid, 0L), "identity")
    expect_identical(resolve(fid, 1L), NA_character_)
  }
  for (fid in c(2L, 3L, 4L, 5L, 6L, 10L, 11L, 15L)) {
    expect_identical(resolve(fid, 0), "log")
    expect_identical(resolve(fid, 2L), NA_character_)
    expect_identical(resolve(fid, NULL), NA_character_)
  }
  expect_identical(resolve(1L, 0L), "logit")
  expect_identical(resolve(1, 1), "probit")
  expect_identical(resolve("1", "2"), "cloglog")
  expect_identical(resolve(c(1L, 1L), c(0L, 0L)), "logit")
  expect_identical(resolve(7L, 0L), "logit")
  for (bad in list(NULL, integer(), NA_integer_, NaN, Inf, -1, 1.2,
                   17L, 99L, "bogus", list(1), matrix(1))) {
    expect_identical(resolve(bad, 0L), NA_character_)
  }
  for (bad in list(NULL, integer(), NA, NaN, Inf, -1, 0.1, "bogus")) {
    expect_identical(resolve(1L, bad), NA_character_)
    expect_identical(resolve(0L, bad), NA_character_)
  }
})

test_that("Gram diagonal uses ML scaling and sorted trait order", {
  gram <- mspl_guard_fn("S_diag")
  y <- c(10, 1, 14, 3, 18, 5)
  trait <- c(2L, 1L, 2L, 1L, 2L, 1L)
  unit <- rep(1:3, each = 2L)
  expected <- c(8 / 3, 32 / 3)
  expect_equal(gram(y, trait, unit), expected)
  perm <- c(6L, 4L, 1L, 5L, 2L, 3L)
  expect_equal(gram(y[perm], trait[perm], unit[perm]), expected)
  expect_equal(gram(y, as.numeric(trait), as.numeric(unit)), expected)
  expect_equal(gram(y, factor(trait), factor(unit)), expected)
  expect_equal(gram(y, as.character(trait), as.character(unit)), expected)
  expect_equal(gram(c(0L, 2L), c(0L, 0L), c(0L, 1L)), 1)
  expect_equal(gram(c(2, 6), c(7, 7), c(10, 20)), 4)
  expect_type(gram(c(0L, 2L), c(1L, 1L), 1:2), "double")
})

test_that("Gram diagonal rejects empty, malformed and non-finite responses", {
  gram <- mspl_guard_fn("S_diag")
  for (bad in list(NULL, numeric(), "1", c(TRUE, FALSE), list(1, 2),
                   matrix(1:2), factor(c("1", "2")), c(1i, 2i))) {
    mspl_expect_guard(gram(bad, c(1, 1), 1:2), "numeric response")
  }
  for (bad in c(NA_real_, NaN, Inf, -Inf)) {
    mspl_expect_guard(gram(c(1, bad), c(1, 1), 1:2), "finite responses")
  }
  mspl_expect_guard(gram(1:3, 1:2, 1:3), "equal lengths")
  mspl_expect_guard(gram(1:3, 1:3, 1L), "equal lengths")
  mspl_expect_guard(gram(1:2, NULL, 1:2), "equal lengths")
})

test_that("Gram diagonal rejects invalid identifiers before coercion or recycling", {
  gram <- mspl_guard_fn("S_diag")
  for (bad in list(c(1, NA), c(1, NaN), c(1, Inf), c(1, -Inf),
                   c(1, 1.5), c(1, 2^40), c("1", "bad"),
                   c(TRUE, FALSE), list(1, 2), matrix(1:2), c(1i, 2i))) {
    mspl_expect_guard(gram(1:2, bad, 1:2), "trait_id")
    mspl_expect_guard(gram(1:2, c(1, 1), bad), "unit_id")
  }
})

test_that("Gram diagonal detects missing, duplicated, constant and extreme cells", {
  gram <- mspl_guard_fn("S_diag")
  mspl_expect_guard(gram(1:2, 1:2, c(1, 1)), "at least two units")
  mspl_expect_guard(
    gram(1:3, c(1, 1, 2), c(1, 2, 1)),
    "complete balanced"
  )
  ## Equal row counts alone are insufficient: trait 1 repeats unit 1.
  mspl_expect_guard(
    gram(1:4, c(1, 1, 2, 2), c(1, 1, 1, 2)),
    "duplicate unit"
  )
  mspl_expect_guard(gram(c(2, 2), c(1, 1), 1:2), "strictly positive")
  mspl_expect_guard(
    gram(c(-1e200, 1e200), c(1, 1), 1:2),
    "strictly positive"
  )
})

test_that("registry cell IDs support scalar expansion and NA dimensions", {
  cell <- mspl_guard_fn("registry_cell_id")
  expect_identical(
    cell("binomial", c("logit", "probit"), "ordinary", c(1, 2)),
    c("binomial:logit:ordinary:q1", "binomial:probit:ordinary:q2")
  )
  expect_identical(
    cell("binomial", "logit", "spatial_indep", NA),
    "binomial:logit:spatial_indep:qNA"
  )
  expect_identical(
    cell("gaussian", "identity", "ordinary", c(NA_real_, 1, 2)),
    c("gaussian:identity:ordinary:qNA", "gaussian:identity:ordinary:q1",
      "gaussian:identity:ordinary:q2")
  )
  expect_identical(cell("Beta", "logit", "ordinary", "2"),
                   "Beta:logit:ordinary:q2")
  expect_identical(cell(factor("poisson"), "log", "ordinary", 1),
                   "poisson:log:ordinary:q1")
  expect_identical(cell("binomial", "logit", "ordinary", 0L),
                   "binomial:logit:ordinary:q0")
})

test_that("cell construction rejects missing labels, separators and partial recycling", {
  cell <- mspl_guard_fn("registry_cell_id")
  for (bad in list(NULL, character(), NA_character_, "", "   ",
                   "bad:label", 1L, TRUE, list("x"), matrix("x"))) {
    mspl_expect_guard(cell(bad, "logit", "ordinary", 1), "family")
    mspl_expect_guard(cell("binomial", bad, "ordinary", 1), "link")
    mspl_expect_guard(cell("binomial", "logit", bad, 1), "structure")
  }
  mspl_expect_guard(
    cell(c("a", "b"), c("x", "y", "z"), "ordinary", 1),
    "incompatible lengths", "Use equal-length"
  )
  mspl_expect_guard(
    cell("a", c("x", "y"), "ordinary", 1:4),
    "incompatible lengths"
  )
})

test_that("registry q rejects lossy coercions and non-finite dimensions", {
  cell <- mspl_guard_fn("registry_cell_id")
  lookup <- mspl_guard_fn("registry_lookup")
  for (bad in list(NULL, integer(), -1, 1.5, NaN, Inf, -Inf, 2^40,
                   TRUE, FALSE, "bad", "NA", "1.5", "", list(1),
                   factor("1"), matrix(1), 1i)) {
    mspl_expect_guard(cell("binomial", "logit", "ordinary", bad), "registry q")
    mspl_expect_guard(lookup(link = "logit", structure = "ordinary", q = bad),
                      "registry q")
  }
  mspl_expect_guard(lookup(link = "logit", structure = "ordinary", q = 1:2),
                    "registry q")
  mspl_expect_guard(lookup(family = c("binomial", "gaussian"),
                           link = "logit", structure = "ordinary", q = 1),
                    "family")
  mspl_expect_guard(lookup(link = c("logit", "probit"), structure = "ordinary"),
                    "link")
  mspl_expect_guard(lookup(link = "logit", structure = c("ordinary", "dep")),
                    "structure")
})

test_that("registry contents and admission boundaries are unchanged", {
  registry <- mspl_guard_fn("registry")
  lookup <- mspl_guard_fn("registry_lookup")
  tbl <- registry()
  expect_s3_class(tbl, "data.frame")
  expect_identical(nrow(tbl), 53L)
  expect_identical(sum(tbl$status == "admitted"), 19L)
  expect_identical(sum(tbl$status == "planned"), 28L)
  expect_identical(sum(tbl$status == "excluded"), 6L)
  expect_identical(anyDuplicated(tbl$cell_id), 0L)
  expect_false(anyNA(tbl$cell_id))
  expect_type(tbl$q, "integer")
  expect_true(all(tbl$structure[is.na(tbl$q)] == "spatial_indep"))
  for (i in which(tbl$status != "excluded")) {
    hit <- lookup(tbl$family[i], tbl$link[i], tbl$structure[i], tbl$q[i])
    expect_s3_class(hit, "data.frame")
    expect_identical(nrow(hit), 1L)
    expect_identical(hit$cell_id, tbl$cell_id[i])
    expect_identical(hit$status, tbl$status[i])
  }
  expect_identical(lookup(link = "logit", structure = "ordinary", q = 1)$status,
                   "admitted")
  expect_identical(lookup("poisson", "log", "ordinary", "2")$evidence,
                   "admit_packet")
  expect_identical(lookup("gaussian", "identity", "ordinary", 1)$evidence,
                   "oracle_local")
  expect_identical(lookup("nbinom2", "log", "ordinary", 1)$status, "planned")
  expect_identical(lookup("Beta", "logit", "ordinary", 1)$status, "planned")
  expect_null(lookup("beta", "logit", "ordinary", 1))
  expect_null(lookup("unknown", "log", "ordinary", 1))
  expect_null(lookup("binomial", "unknown", "ordinary", 1))
  expect_null(lookup("binomial", "logit", "unknown", 1))
  expect_null(lookup("binomial", "logit", "ordinary", 3L))
  expect_null(lookup("binomial", "logit", "ordinary", 0L))
  expect_null(lookup("binomial", "logit", "ordinary"))
  expect_null(lookup("binomial", "logit", "dep", 1L))
})

test_that("independent spatial lookup preserves an ignored q and scalar defaults", {
  lookup <- mspl_guard_fn("registry_lookup")
  expected <- lookup(link = "probit", structure = "spatial_indep")
  expect_identical(expected$q, NA_integer_)
  expect_identical(expected$status, "admitted")
  for (q in list(NULL, NA, NA_integer_, 0L, 1L, 2, 1:3)) {
    expect_identical(lookup(link = "probit", structure = "spatial_indep", q = q),
                     expected)
  }
  expect_identical(lookup(link = "probit", structure = c(s = "spatial_indep"),
                          q = 2), expected)
})

test_that("family and link extraction is scalar, exact and defensive", {
  resolve <- mspl_guard_fn("pin_family_link")
  expected <- list(family = NA_character_, link = NA_character_)
  for (bad in list(NULL, 1L, TRUE, "fit", list(), list(mspl = 1),
                   list(family_id = stats::gaussian()), data.frame(x = 1))) {
    expect_identical(resolve(bad), expected)
  }
  expect_identical(resolve(list(family = stats::gaussian())),
                   list(family = "gaussian", link = "identity"))
  expect_identical(resolve(list(family = stats::poisson())),
                   list(family = "poisson", link = "log"))
  expect_identical(resolve(list(mspl = list(family = "binomial", link = "logit"))),
                   list(family = "binomial", link = NA_character_))
  expect_identical(resolve(list(mspl = list(family_id = "poisson"))), expected)
  for (bad in list(NULL, character(), NA_character_, "", "  ",
                   c("gaussian", "poisson"), 1L, list("gaussian"), matrix("gaussian"))) {
    fam <- structure(list(family = bad, link = "identity"), class = "family")
    expect_identical(resolve(list(family = fam))$family, NA_character_)
    fam <- structure(list(family = "gaussian", link = bad), class = "family")
    expect_identical(resolve(list(family = fam))$link, NA_character_)
  }
  fam <- structure(list(family = c(x = "Beta"), link = c(y = "logit")),
                   class = "family")
  expect_identical(resolve(list(family = fam)), list(family = "Beta", link = "logit"))
})

test_that("tape estimator IDs are scalar integers or typed missing values", {
  decode <- mspl_guard_fn("tape_estimator_id")
  obj <- function(id) list(env = list(data = list(estimator_id = id)))
  expect_identical(decode(obj(1L)), 1L)
  expect_identical(decode(obj(2)), 2L)
  expect_identical(decode(obj("2")), 2L)
  expect_identical(decode(obj(0L)), 0L)
  env <- new.env(parent = emptyenv())
  env$data <- list(estimator_id = 2L)
  expect_identical(decode(list(env = env)), 2L)
  for (bad in list(NULL, integer(), NA, NaN, Inf, -Inf, -1, 1.5, 2^40,
                   1:2, TRUE, "bad", list(1), matrix(1), 1i)) {
    expect_identical(decode(obj(bad)), NA_integer_)
  }
  for (bad in list(NULL, 1L, list(), list(env = 2), list(env = list(data = 1)))) {
    expect_identical(decode(bad), NA_integer_)
  }
})

test_that("invalid objectives and points return stable typed availability records", {
  status <- mspl_guard_fn("numerical_hessian_status")
  for (bad in list(NULL, 1L, FALSE, list(), list(fn = 1, gr = 2),
                   list(fn = function(p) 0), list(gr = function(p) p))) {
    out <- status(bad, c(1, 2))
    expect_identical(out$status, "error")
    expect_match(out$message, "missing fn or gr")
    expect_false(out$hessian_pd)
    expect_false(out$se_finite)
    expect_false(out$repaired)
    expect_identical(out$se, rep(NA_real_, 2))
  }
  obj <- mspl_guard_objective()
  for (bad in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, c(1, NA),
                   TRUE, "1", list(1), matrix(1), 1i)) {
    out <- status(obj, bad)
    expect_identical(out$status, "nonfinite")
    expect_match(out$message, "finite parameter vector")
    expect_length(out$se, length(bad))
    expect_identical(out$nll, NA_real_)
    expect_false(out$repaired)
  }
  obj$par <- numeric(3)
  expect_identical(status(obj, c(0, 0))$status, "error")
  expect_match(status(obj, c(0, 0))$message, "dimension mismatch")
  obj$par <- NULL
  obj$env <- 1L
  expect_identical(status(obj, 0)$status, "error")
})

test_that("non-scalar and non-finite NLLs do not escape the status contract", {
  status <- mspl_guard_fn("numerical_hessian_status")
  for (bad in list(NULL, numeric(), c(1, 2), NA_real_, NaN, Inf, -Inf,
                   "1", TRUE, list(1), 1i)) {
    obj <- mspl_guard_objective()
    obj$fn <- function(p) bad
    out <- status(obj, c(0, 0))
    expect_identical(out$status, "nonfinite")
    expect_length(out$nll, 1L)
    expect_type(out$nll, "double")
    expect_match(out$message, "NLL")
    expect_false(out$se_finite)
    expect_false(out$repaired)
  }
  obj <- mspl_guard_objective()
  obj$fn <- function(p) log("not a number")
  expect_identical(status(obj, 0)$status, "nonfinite")
})

test_that("gradient shape, length and finiteness are checked at perturbations", {
  status <- mspl_guard_fn("numerical_hessian_status")
  for (bad in list(NULL, numeric(), 0, 1:3, TRUE, "bad", list(0, 0),
                   c(1i, 2i), array(0, c(1, 1, 2)))) {
    obj <- mspl_guard_objective()
    obj$gr <- function(p) bad
    out <- status(obj, c(0, 0))
    expect_identical(out$status, "error")
    expect_match(out$message, "gradient")
    expect_match(out$message, "Use a gradient")
    expect_false(out$repaired)
  }
  obj <- mspl_guard_objective()
  obj$gr <- function(p) matrix(0, 2L, 2L)
  expect_identical(status(obj, numeric(4))$status, "error")
  for (bad in c(NA_real_, NaN, Inf, -Inf)) {
    obj <- mspl_guard_objective()
    obj$gr <- function(p) c(bad, 0)
    out <- status(obj, c(0, 0))
    expect_identical(out$status, "nonfinite")
    expect_match(out$message, "non-finite")
    expect_match(out$message, "Check the gradient")
    expect_false(out$repaired)
  }
  obj <- mspl_guard_objective()
  obj$gr <- function(p) if (any(p != 0)) rep(Inf, length(p)) else p
  expect_identical(status(obj, c(0, 0))$status, "nonfinite")
  obj$gr <- function(p) log("not a number")
  expect_identical(status(obj, c(0, 0))$status, "error")
})

test_that("quadratic Hessians yield the expected SEs without repair", {
  status <- mspl_guard_fn("numerical_hessian_status")
  obj <- mspl_guard_objective(c(2, 8))
  p <- c(a = 1, b = -2)
  out <- status(obj, p)
  expect_identical(out$status, "available")
  expect_equal(out$nll, 17)
  expect_true(out$hessian_pd)
  expect_true(out$se_finite)
  expect_equal(out$se, 1 / sqrt(c(2, 8)), tolerance = 1e-7)
  expect_equal(out$minimum_eigenvalue, 2, tolerance = 1e-7)
  expect_false(out$repaired)
  expect_identical(out$message, NA_character_)
  expect_identical(names(out), c("status", "nll", "hessian_pd", "se_finite",
                                 "se", "minimum_eigenvalue", "repaired", "message"))
  one <- status(mspl_guard_objective(4), 0L)
  expect_identical(one$status, "available")
  expect_equal(one$se, 0.5, tolerance = 1e-7)
  for (row in c(TRUE, FALSE)) {
    obj <- mspl_guard_objective()
    obj$gr <- function(p) {
      if (row) matrix(p, nrow = 1L) else matrix(p, ncol = 1L)
    }
    expect_identical(status(obj, c(0, 0))$status, "available")
  }
})

test_that("singular and indefinite curvature remain explicitly non-PD", {
  status <- mspl_guard_fn("numerical_hessian_status")
  for (scale in list(c(1, 0), c(-1, 2), c(0, 0))) {
    out <- status(mspl_guard_objective(scale), c(0, 0))
    expect_identical(out$status, "non_pd")
    expect_lte(out$minimum_eigenvalue, 0)
    expect_false(out$hessian_pd)
    expect_false(out$se_finite)
    expect_false(out$repaired)
    expect_true(all(is.na(out$se)))
  }
})

test_that("checkpoint and restoration bracket evaluations including early returns", {
  status <- mspl_guard_fn("numerical_hessian_status")
  state <- new.env(parent = emptyenv())
  state$value <- 42L
  state$restores <- 0L
  testthat::local_mocked_bindings(
    .gllvmTMB_profile_tmb_checkpoint = function(obj) obj$env$value,
    .gllvmTMB_restore_profile_tmb_checkpoint = function(obj, checkpoint) {
      obj$env$value <- checkpoint
      obj$env$restores <- obj$env$restores + 1L
      invisible(NULL)
    },
    .package = "gllvmTMB"
  )
  obj <- mspl_guard_objective()
  obj$env <- state
  obj$fn <- function(p) {
    state$value <- -1L
    sum(p^2) / 2
  }
  expect_identical(status(obj, c(0, 0))$status, "available")
  expect_identical(state$value, 42L)
  expect_identical(state$restores, 1L)
  obj$fn <- function(p) {
    state$value <- -2L
    Inf
  }
  expect_identical(status(obj, c(0, 0))$status, "nonfinite")
  expect_identical(state$value, 42L)
  expect_identical(state$restores, 2L)
  obj$fn <- function(p) 0
  obj$gr <- function(p) {
    state$value <- -3L
    numeric()
  }
  expect_identical(status(obj, c(0, 0))$status, "error")
  expect_identical(state$value, 42L)
  expect_identical(state$restores, 3L)
})

test_that("invalid curvature and scaffold fits retain actionable MSPL input errors", {
  pin <- mspl_guard_fn("curvature_pin")
  scaffold <- mspl_guard_fn("profile_ci_scaffold")
  for (bad in list(NULL, 1L, "fit", TRUE, data.frame(x = 1),
                   list(estimator = "mspl", mspl = 1L))) {
    err <- mspl_expect_guard(pin(bad), "requires an")
    expect_true(inherits(err, "gllvmTMB_mspl_curvature_input"))
    err <- mspl_expect_guard(scaffold(bad), "requires an")
    expect_true(inherits(err, "gllvmTMB_mspl_profile_ci_input"))
  }
})

test_that("curvature pin preserves family fences, typed tape errors and roles", {
  mspl_guard_local_fit_predicate()
  pin <- mspl_guard_fn("curvature_pin")
  bad_fit <- mspl_guard_fit()
  bad_fit$estimator <- "ml"
  mspl_expect_guard(pin(bad_fit), "requires an")
  for (fam in list(stats::binomial("probit"), stats::gaussian("log"),
                   stats::poisson("identity"), stats::Gamma("log"))) {
    err <- mspl_expect_guard(pin(mspl_guard_fit(fam)), "fenced to")
    expect_true(inherits(err, "gllvmTMB_mspl_curvature_family"))
  }
  fit <- mspl_guard_fit()
  fit$family$link <- NULL
  mspl_expect_guard(pin(fit), "fenced to")
  fit <- mspl_guard_fit()
  fit$tmb_obj <- NULL
  err <- mspl_expect_guard(pin(fit), "both the penalised")
  expect_true(inherits(err, "gllvmTMB_mspl_curvature_tape"))
  fit <- mspl_guard_fit()
  fit$mspl$unpenalized_tmb_obj <- NULL
  mspl_expect_guard(pin(fit), "both the penalised")

  fit <- mspl_guard_fit()
  out <- pin(fit)
  expect_identical(out$paper_reporting_target, "Q_0")
  expect_true(out$public_se_withheld)
  expect_identical(out$penalised$tape, "Q_P")
  expect_identical(out$penalty_off$tape, "Q_0")
  expect_false(out$penalised$paper_reporting_target)
  expect_true(out$penalty_off$paper_reporting_target)
  expect_true(out$penalty_off$evaluated_not_optimised)
  expect_identical(out$penalised$estimator_id, NA_integer_)
  expect_identical(out$penalty_off$estimator_id, NA_integer_)
  expect_identical(out$penalised$status, "available")
  expect_identical(out$penalty_off$status, "available")
  expect_equal(out$penalised$se, rep(1 / sqrt(2), 2), tolerance = 1e-7)
  expect_equal(out$penalty_off$se, c(1, 1), tolerance = 1e-7)
  fit$sd_report <- list()
  expect_false(pin(fit)$public_se_withheld)
})

test_that("the curvature-only family fence is not an admission decision", {
  mspl_guard_local_fit_predicate()
  pin <- mspl_guard_fn("curvature_pin")
  families <- c("binomial", "poisson", "gaussian", "nbinom1", "nbinom2",
                "tweedie", "Beta")
  links <- c("logit", "log", "identity", "log", "log", "log", "logit")
  for (i in seq_along(families)) {
    fam <- structure(list(family = families[i], link = links[i]), class = "family")
    out <- pin(mspl_guard_fit(fam))
    expect_identical(out$family, families[i])
    expect_identical(out$link, links[i])
    expect_identical(out$penalty_off$status, "available")
  }
})

test_that("curvature pin rejects known swapped or malformed tape identities", {
  mspl_guard_local_fit_predicate()
  pin <- mspl_guard_fn("curvature_pin")
  for (id in list(0L, 2L, 1.5, NA_integer_, 1:2, "bad")) {
    fit <- mspl_guard_fit()
    fit$tmb_obj$env <- list(data = list(estimator_id = id))
    err <- mspl_expect_guard(pin(fit), "estimator_id")
    expect_true(inherits(err, "gllvmTMB_mspl_curvature_tape"))
  }
  fit <- mspl_guard_fit()
  fit$mspl$unpenalized_tmb_obj$env <- list(data = list(estimator_id = 1L))
  mspl_expect_guard(pin(fit), "estimator_id")
})

test_that("curvature pin reports malformed numerical state without fake availability", {
  mspl_guard_local_fit_predicate()
  pin <- mspl_guard_fn("curvature_pin")
  fit <- mspl_guard_fit()
  fit$opt <- 1L
  out <- pin(fit)
  expect_identical(out$penalised$status, "nonfinite")
  expect_identical(out$penalty_off$status, "nonfinite")
  fit <- mspl_guard_fit()
  fit$tmb_obj <- FALSE
  out <- pin(fit)
  expect_identical(out$penalised$status, "error")
  expect_identical(out$penalty_off$status, "available")
  fit <- mspl_guard_fit()
  fit$mspl$unpenalized_tmb_obj <- mspl_guard_objective(c(1, -1))
  out <- pin(fit)
  expect_identical(out$penalised$status, "available")
  expect_identical(out$penalty_off$status, "non_pd")
  expect_false(out$penalty_off$repaired)
})

test_that("profile family predicate only accepts Gaussian identity and Poisson log", {
  ok <- mspl_guard_fn("profile_ci_family_ok")
  expect_identical(ok(list(family = stats::gaussian())),
                   list(family = "gaussian", link = "identity", ok = TRUE))
  expect_identical(ok(list(family = stats::poisson())),
                   list(family = "poisson", link = "log", ok = TRUE))
  for (fam in list(stats::binomial(), stats::gaussian("log"),
                   stats::poisson("identity"), stats::Gamma("log"))) {
    expect_false(ok(list(family = fam))$ok)
  }
  for (bad in list(NULL, 1L, list(), list(mspl = list(family = "gaussian")))) {
    expect_false(ok(bad)$ok)
  }
})

test_that("profile scaffold rejects non-logical, missing and vector Wald switches", {
  mspl_guard_local_fit_predicate()
  scaffold <- mspl_guard_fn("profile_ci_scaffold")
  fit <- mspl_guard_fit()
  for (bad in list(NULL, logical(), NA, NA_integer_, NaN, Inf, 0, 1,
                   "TRUE", "FALSE", c(TRUE, FALSE), list(TRUE), matrix(FALSE))) {
    err <- mspl_expect_guard(scaffold(fit, bad), "run_wald_q0", "Use FALSE")
    expect_true(inherits(err, "gllvmTMB_mspl_profile_ci_input"))
  }
  expect_false(scaffold(fit, c(flag = FALSE))$wald_q0$run)
  expect_true(scaffold(fit, c(flag = TRUE))$wald_q0$run)
})

test_that("profile scaffold rejects unsupported families and malformed inference metadata", {
  mspl_guard_local_fit_predicate()
  scaffold <- mspl_guard_fn("profile_ci_scaffold")
  for (fam in list(stats::binomial(), stats::gaussian("log"),
                   stats::poisson("identity"))) {
    err <- mspl_expect_guard(scaffold(mspl_guard_fit(fam)), "fenced to")
    expect_true(inherits(err, "gllvmTMB_mspl_profile_ci_family"))
  }
  for (bad in list(1L, TRUE, "bad", data.frame(available = TRUE))) {
    fit <- mspl_guard_fit()
    fit$mspl$inference <- bad
    mspl_expect_guard(scaffold(fit), "inference metadata")
  }
  for (field in c("available", "calibrated")) {
    for (bad in list(NA, 1L, "TRUE", logical(), c(TRUE, FALSE), matrix(TRUE))) {
      fit <- mspl_guard_fit()
      fit$mspl$inference[[field]] <- bad
      mspl_expect_guard(scaffold(fit), "inference metadata", "Use TRUE or FALSE")
    }
  }
})

test_that("profile scaffold defaults need no tapes and cannot offer public inference", {
  mspl_guard_local_fit_predicate()
  scaffold <- mspl_guard_fn("profile_ci_scaffold")
  for (fam in list(stats::gaussian(), stats::poisson())) {
    fit <- mspl_guard_fit(fam)
    fit$tmb_obj <- NULL
    fit$mspl$unpenalized_tmb_obj <- NULL
    fit$mspl$inference <- NULL
    out <- scaffold(fit)
    expect_identical(out$family, fam$family)
    expect_identical(out$link, fam$link)
    expect_identical(out$public_confint, "refused")
    expect_identical(out$public_vcov, "refused")
    expect_identical(out$public_se, "refused")
    expect_true(out$se_false_point)
    expect_false(out$inference_available)
    expect_false(out$inference_calibrated)
    expect_identical(out$profile$status, "not_constructed")
    expect_identical(out$profile$public_confint, "refused")
    expect_identical(out$profile$role, "signature")
    expect_length(out$profile$objective_fork_unpicked, 3L)
    expect_identical(out$bootstrap$status, "not_constructed")
    expect_false(out$bootstrap$public_interval)
    expect_false(out$wald_q0$run)
    expect_false(out$wald_q0$public_interval)
    expect_false(out$wald_q0$repaired)
    expect_identical(out$wald_q0$status, "not_run")
    expect_null(out$wald_q0$pin_status)
    expect_identical(out$triad$design_118, "parked")
    mspl_expect_guard(scaffold(fit, TRUE), "both the penalised")
  }
})

test_that("profile scaffold propagates Q_0 availability only and preserves metadata", {
  mspl_guard_local_fit_predicate()
  scaffold <- mspl_guard_fn("profile_ci_scaffold")
  fit <- mspl_guard_fit()
  fit$mspl$inference <- list(available = TRUE, calibrated = FALSE)
  out <- scaffold(fit, TRUE)
  expect_true(out$inference_available)
  expect_false(out$inference_calibrated)
  expect_true(out$wald_q0$run)
  expect_identical(out$wald_q0$pin_status, "available")
  expect_true(out$wald_q0$hessian_pd)
  expect_equal(out$wald_q0$minimum_eigenvalue, 1, tolerance = 1e-7)
  expect_false(out$wald_q0$public_interval)
  expect_false(out$wald_q0$repaired)
  expect_identical(out$profile$status, "not_constructed")
  expect_identical(out$public_confint, "refused")
  fit$mspl$unpenalized_tmb_obj <- mspl_guard_objective(c(1, -1))
  out <- scaffold(fit, TRUE)
  expect_identical(out$wald_q0$pin_status, "non_pd")
  expect_false(out$wald_q0$hessian_pd)
  expect_lt(out$wald_q0$minimum_eigenvalue, 0)
  expect_false(out$wald_q0$repaired)
  expect_identical(out$public_se, "refused")
  fit$sd_report <- list()
  expect_false(scaffold(fit)$se_false_point)
})

test_that("CI triad remains a purely internal fenced description", {
  triad <- mspl_guard_fn("ci_triad")()
  expect_identical(triad$profile$role, "signature")
  expect_identical(triad$profile$status, "not_constructed")
  expect_false(triad$profile$public)
  expect_identical(triad$wald_q0$role, "quickest_baseline")
  expect_identical(triad$wald_q0$tape, "Q_0")
  expect_identical(triad$wald_q0$status, "availability_check_only")
  expect_false(triad$wald_q0$public)
  expect_identical(triad$bootstrap$role, "asymmetry")
  expect_identical(triad$bootstrap$status, "not_constructed")
  expect_false(triad$bootstrap$public)
  expect_identical(triad$design_118, "parked")
})

test_that("MSPL grid identifiers retain their original shape through validation", {
  y <- c(1, 3, 2, 6)
  trait <- factor(c("a", "a", "b", "b"))
  unit <- factor(c("u", "v", "u", "v"))
  expect_identical(.gllvmTMB_mspl_S_diag(y, trait, unit), c(1, 4))

  bad_trait <- trait
  dim(bad_trait) <- c(2L, 2L)
  bad_unit <- unit
  dim(bad_unit) <- c(4L, 1L, 1L)
  expect_true(is.factor(bad_trait))
  expect_true(is.factor(bad_unit))
  expect_error(
    .gllvmTMB_mspl_S_diag(y, bad_trait, unit),
    "trait_id"
  )
  expect_error(
    .gllvmTMB_mspl_S_diag(y, trait, bad_unit),
    "unit_id"
  )
  expect_error(
    .gllvmTMB_mspl_grid_id(bad_trait, "trait_id"),
    "trait_id"
  )
  expect_identical(
    .gllvmTMB_mspl_grid_id(trait, "trait_id"),
    c(1L, 1L, 2L, 2L)
  )
})

test_that("MSPL registry rejects dimensional inputs before lossy coercion", {
  bad_family <- factor("binomial")
  dim(bad_family) <- c(1L, 1L)
  bad_link <- factor(c("logit", "probit"))
  dim(bad_link) <- c(1L, 2L)
  bad_structure <- factor("spatial_indep")
  dim(bad_structure) <- c(1L, 1L, 1L)
  expect_error(
    .gllvmTMB_mspl_registry_lookup(bad_family, "logit", "ordinary", 1L),
    "family"
  )
  expect_error(
    .gllvmTMB_mspl_registry_cell_id("binomial", bad_link, "ordinary", 1L),
    "link"
  )
  expect_error(
    .gllvmTMB_mspl_registry_lookup("binomial", "logit", bad_structure, NULL),
    "structure"
  )
  expect_error(
    .gllvmTMB_mspl_registry_q(matrix(NA, 1L, 1L), scalar = TRUE),
    "registry q"
  )
  expect_error(
    .gllvmTMB_mspl_registry_cell_id(
      "binomial", "logit", "ordinary", array(NA, c(1L, 2L, 1L))
    ),
    "registry q"
  )
  expect_error(
    .gllvmTMB_mspl_registry_lookup(
      "binomial", "logit", "ordinary", matrix(NA, 1L, 1L)
    ),
    "registry q"
  )
  expect_identical(.gllvmTMB_mspl_registry_q(c(NA, NA)), rep(NA_integer_, 2L))
  expect_identical(
    .gllvmTMB_mspl_registry_cell_id(
      factor("binomial"), factor("logit"), factor("ordinary"), 1L
    ),
    "binomial:logit:ordinary:q1"
  )
})

test_that("MSPL registry normalizes attributed text before spatial lookup", {
  expected <- .gllvmTMB_mspl_registry_lookup(
    "binomial", "logit", "spatial_indep", NA_integer_
  )
  expect_identical(nrow(expected), 1L)
  expect_identical(expected$cell_id, "binomial:logit:spatial_indep:qNA")
  labels <- structure(
    I(c(first = "ordinary", second = "spatial_indep")),
    audit_tag = "labels"
  )
  expect_identical(
    .gllvmTMB_mspl_registry_labels(labels, "structure"),
    c("ordinary", "spatial_indep")
  )
  for (label in list(
    I("spatial_indep"),
    structure(c(cell = "spatial_indep"), audit_tag = TRUE),
    factor("spatial_indep")
  )) {
    expect_identical(
      .gllvmTMB_mspl_registry_lookup(I("binomial"), I("logit"), label, NULL),
      expected
    )
    expect_identical(
      .gllvmTMB_mspl_registry_lookup("binomial", "logit", label, 2L),
      expected
    )
  }
  expect_error(
    .gllvmTMB_mspl_registry_lookup("binomial", "logit", I("ordinary"), NULL),
    "registry q"
  )
})

test_that("MSPL pin labels reject factor arrays and normalize attributed text", {
  bad_family <- factor("gaussian")
  dim(bad_family) <- c(1L, 1L)
  bad_link <- factor("identity")
  dim(bad_link) <- c(1L, 1L, 1L)
  expect_identical(.gllvmTMB_mspl_pin_label(bad_family), NA_character_)
  expect_identical(.gllvmTMB_mspl_pin_label(bad_link), NA_character_)
  expect_identical(.gllvmTMB_mspl_pin_label(factor("identity")), "identity")
  expect_identical(.gllvmTMB_mspl_pin_label(I("gaussian")), "gaussian")
  expect_identical(
    .gllvmTMB_mspl_pin_label(structure(c(value = "identity"), audit_tag = 1L)),
    "identity"
  )

  fam <- stats::gaussian()
  fam$family <- I("gaussian")
  fam$link <- I("identity")
  expect_identical(
    .gllvmTMB_mspl_pin_family_link(list(family = fam)),
    list(family = "gaussian", link = "identity")
  )
  fam$family <- bad_family
  expect_identical(
    .gllvmTMB_mspl_pin_family_link(list(family = fam)),
    list(family = NA_character_, link = "identity")
  )
  fam$family <- "gaussian"
  fam$link <- bad_link
  expect_identical(
    .gllvmTMB_mspl_pin_family_link(list(family = fam)),
    list(family = "gaussian", link = NA_character_)
  )
})

test_that("MSPL curvature checks the gradient at the unperturbed point", {
  calls <- 0L
  obj <- list(
    fn = function(p) sum(p^2) / 2,
    gr = function(p) {
      calls <<- calls + 1L
      if (all(p == 0)) rep(NA_real_, length(p)) else p
    }
  )
  result <- .gllvmTMB_mspl_numerical_hessian_status(obj, c(0, 0))
  expect_identical(result$status, "nonfinite")
  expect_identical(result$nll, 0)
  expect_identical(calls, 1L)
  expect_false(result$hessian_pd)
  expect_false(result$se_finite)
  expect_true(all(is.na(result$se)))
  expect_match(result$message, "non-finite")

  obj$gr <- function(p) if (all(p == 0)) numeric(0) else p
  result <- .gllvmTMB_mspl_numerical_hessian_status(obj, c(0, 0))
  expect_identical(result$status, "error")
  expect_match(result$message, "gradient")

  obj$gr <- function(p) if (all(p == 0)) p else rep(Inf, length(p))
  result <- .gllvmTMB_mspl_numerical_hessian_status(obj, c(0, 0))
  expect_identical(result$status, "nonfinite")
  expect_false(result$se_finite)
})

test_that("MSPL curvature rejects singleton NLL arrays but permits gradient matrices", {
  par <- c(0, 0)
  for (shape in list(1L, c(1L, 1L), c(1L, 1L, 1L))) {
    gradient_calls <- 0L
    obj <- list(
      fn = function(p) array(sum(p^2) / 2, dim = shape),
      gr = function(p) {
        gradient_calls <<- gradient_calls + 1L
        p
      }
    )
    result <- .gllvmTMB_mspl_numerical_hessian_status(obj, par)
    expect_identical(result$status, "nonfinite")
    expect_true(is.na(result$nll))
    expect_match(result$message, "scalar")
    expect_identical(gradient_calls, 0L)
    expect_false(result$hessian_pd)
    expect_false(result$se_finite)
  }

  for (gradient in list(
    function(p) matrix(p, nrow = 1L),
    function(p) matrix(p, ncol = 1L)
  )) {
    obj <- list(fn = function(p) sum(p^2) / 2, gr = gradient)
    result <- .gllvmTMB_mspl_numerical_hessian_status(obj, par)
    expect_identical(result$status, "available")
    expect_equal(result$se, c(1, 1), tolerance = 1e-8)
  }
})

test_that("MSPL checkpoint creation failure prevents all tape evaluation", {
  state <- new.env(parent = emptyenv())
  state$checkpoints <- 0L
  state$evaluations <- 0L
  state$restores <- 0L
  testthat::local_mocked_bindings(
    .gllvmTMB_profile_tmb_checkpoint = function(obj) {
      state$checkpoints <- state$checkpoints + 1L
      rlang::abort("synthetic checkpoint creation failure")
    },
    .gllvmTMB_restore_profile_tmb_checkpoint = function(obj, checkpoint) {
      state$restores <- state$restores + 1L
    },
    .package = "gllvmTMB"
  )
  obj <- list(
    env = new.env(parent = emptyenv()),
    fn = function(p) {
      state$evaluations <- state$evaluations + 1L
      sum(p^2) / 2
    },
    gr = function(p) {
      state$evaluations <- state$evaluations + 1L
      p
    }
  )
  result <- .gllvmTMB_mspl_numerical_hessian_status(obj, c(0, 0))
  expect_identical(result$status, "error")
  expect_match(result$message, "synthetic checkpoint creation failure")
  expect_identical(state$checkpoints, 1L)
  expect_identical(state$evaluations, 0L)
  expect_identical(state$restores, 0L)
  expect_false(result$hessian_pd)
  expect_false(result$se_finite)
  expect_identical(result$se, rep(NA_real_, 2L))
})

test_that("MSPL restoration failure invalidates successful and early-return records", {
  state <- new.env(parent = emptyenv())
  state$checkpoints <- 0L
  state$restores <- 0L
  testthat::local_mocked_bindings(
    .gllvmTMB_profile_tmb_checkpoint = function(obj) {
      state$checkpoints <- state$checkpoints + 1L
      list(token = state$checkpoints)
    },
    .gllvmTMB_restore_profile_tmb_checkpoint = function(obj, checkpoint) {
      state$restores <- state$restores + 1L
      rlang::abort("synthetic restoration failure")
    },
    .package = "gllvmTMB"
  )
  obj <- list(
    env = new.env(parent = emptyenv()),
    fn = function(p) sum(p^2) / 2,
    gr = function(p) p
  )
  successful_math <- .gllvmTMB_mspl_numerical_hessian_status(obj, c(0, 0))
  obj$fn <- function(p) matrix(0, 1L, 1L)
  early_return <- .gllvmTMB_mspl_numerical_hessian_status(obj, c(0, 0))
  for (result in list(successful_math, early_return)) {
    expect_identical(result$status, "error")
    expect_match(result$message, "restoration failed")
    expect_match(result$message, "synthetic restoration failure")
    expect_false(result$hessian_pd)
    expect_false(result$se_finite)
    expect_false(result$repaired)
    expect_identical(result$se, rep(NA_real_, 2L))
    expect_true(is.na(result$minimum_eigenvalue))
  }
  expect_identical(state$checkpoints, 2L)
  expect_identical(state$restores, 2L)
})

test_that("MSPL point-gradient failure is inside the checkpoint restore scope", {
  state <- new.env(parent = emptyenv())
  state$value <- 17L
  state$events <- character()
  testthat::local_mocked_bindings(
    .gllvmTMB_profile_tmb_checkpoint = function(obj) {
      state$events <- c(state$events, "checkpoint")
      list(value = obj$env$value)
    },
    .gllvmTMB_restore_profile_tmb_checkpoint = function(obj, checkpoint) {
      state$events <- c(state$events, "restore")
      obj$env$value <- checkpoint$value
      invisible(NULL)
    },
    .package = "gllvmTMB"
  )
  obj <- list(
    env = state,
    fn = function(p) {
      state$events <- c(state$events, "fn")
      state$value <- 23L
      sum(p^2) / 2
    },
    gr = function(p) {
      state$events <- c(state$events, "gr")
      state$value <- 31L
      if (all(p == 0)) rep(NA_real_, length(p)) else p
    }
  )
  result <- .gllvmTMB_mspl_numerical_hessian_status(obj, c(0, 0))
  expect_identical(result$status, "nonfinite")
  expect_identical(state$events, c("checkpoint", "fn", "gr", "restore"))
  expect_identical(state$value, 17L)
})

test_that("real MSPL fit recognition accepts a Gaussian multi fit with attributed labels", {
  family <- stats::gaussian(link = "identity")
  family$family <- I("gaussian")
  family$link <- I("identity")
  par <- c(beta = 0, lambda = 0)
  penalised <- list(
    par = par,
    fn = function(p) sum(p^2),
    gr = function(p) 2 * p
  )
  penalty_off <- list(
    par = par,
    fn = function(p) sum(p^2) / 2,
    gr = function(p) p
  )
  fit <- structure(
    list(
      estimator = "mspl",
      family = family,
      opt = list(par = par, objective = 0, convergence = 0L),
      tmb_obj = penalised,
      sd_report = NULL,
      mspl = list(
        active = TRUE,
        enabled = TRUE,
        estimator = "mspl",
        family = "gaussian",
        link = "identity",
        structure = "ordinary",
        q = 1L,
        unpenalized_tmb_obj = penalty_off
      )
    ),
    class = c("gllvmTMB_multi", "gllvmTMB")
  )
  expect_true(.gllvmTMB_is_mspl(fit))
  expect_true(.gllvmTMB_mspl_pin_fit_ok(fit))
  result <- .gllvmTMB_mspl_curvature_pin(fit)
  expect_identical(result$family, "gaussian")
  expect_identical(result$link, "identity")
  expect_identical(result$penalised$status, "available")
  expect_identical(result$penalty_off$status, "available")
  expect_equal(result$penalised$se, rep(1 / sqrt(2), 2L), tolerance = 1e-8)
  expect_equal(result$penalty_off$se, c(1, 1), tolerance = 1e-8)
  expect_true(result$public_se_withheld)
  expect_identical(result$paper_reporting_target, "Q_0")

  bad_family <- factor("gaussian")
  dim(bad_family) <- c(1L, 1L)
  invalid <- fit
  invalid$family$family <- bad_family
  expect_error(
    .gllvmTMB_mspl_curvature_pin(invalid),
    class = "gllvmTMB_mspl_curvature_family"
  )
  bad_link <- factor("identity")
  dim(bad_link) <- c(1L, 1L)
  invalid <- fit
  invalid$family$link <- bad_link
  expect_error(
    .gllvmTMB_mspl_curvature_pin(invalid),
    class = "gllvmTMB_mspl_curvature_family"
  )
})

test_that("MSPL pin evaluates the second tape after a first-tape restoration error", {
  state <- new.env(parent = emptyenv())
  state$checkpoints <- integer()
  state$restores <- integer()
  state$evaluated <- integer()
  testthat::local_mocked_bindings(
    .gllvmTMB_profile_tmb_checkpoint = function(obj) {
      id <- obj$env$data$estimator_id
      state$checkpoints <- c(state$checkpoints, id)
      list(id = id)
    },
    .gllvmTMB_restore_profile_tmb_checkpoint = function(obj, checkpoint) {
      state$restores <- c(state$restores, checkpoint$id)
      if (identical(checkpoint$id, 1L)) {
        rlang::abort("synthetic Q_P restore failure")
      }
      invisible(NULL)
    },
    .package = "gllvmTMB"
  )
  make_tape <- function(id) {
    force(id)
    env <- new.env(parent = emptyenv())
    env$data <- list(estimator_id = id)
    list(
      env = env,
      par = c(beta = 0, lambda = 0),
      fn = function(p) {
        state$evaluated <- c(state$evaluated, id)
        sum(p^2) / 2
      },
      gr = function(p) p
    )
  }
  fit <- structure(
    list(
      estimator = "mspl",
      family = stats::gaussian(),
      opt = list(par = c(beta = 0, lambda = 0), objective = 0, convergence = 0L),
      tmb_obj = make_tape(1L),
      sd_report = NULL,
      mspl = list(
        active = TRUE,
        enabled = TRUE,
        estimator = "mspl",
        family = "gaussian",
        link = "identity",
        structure = "ordinary",
        q = 1L,
        unpenalized_tmb_obj = make_tape(2L)
      )
    ),
    class = c("gllvmTMB_multi", "gllvmTMB")
  )
  result <- .gllvmTMB_mspl_curvature_pin(fit)
  expect_identical(result$penalised$status, "error")
  expect_match(result$penalised$message, "synthetic Q_P restore failure")
  expect_false(result$penalised$hessian_pd)
  expect_false(result$penalised$se_finite)
  expect_identical(result$penalty_off$status, "available")
  expect_identical(result$penalty_off$estimator_id, 2L)
  expect_true(result$penalty_off$evaluated_not_optimised)
  expect_identical(state$checkpoints, c(1L, 2L))
  expect_identical(state$restores, c(1L, 2L))
  expect_identical(unique(state$evaluated), c(1L, 2L))
})

test_that("long-form Gaussian rows and vector family IDs compose with MSPL guards", {
  rows <- expand.grid(
    unit_id = seq_len(3L),
    trait_id = seq_len(2L),
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  rows$y <- c(1, 2, 3, 2, 4, 6)
  rows$family_id <- rep.int(0L, nrow(rows))
  rows$link_id <- rep.int(0L, nrow(rows))
  order <- c(4L, 1L, 6L, 3L, 5L, 2L)
  rows <- rows[order, , drop = FALSE]
  expect_equal(
    .gllvmTMB_mspl_S_diag(rows$y, rows$trait_id, rows$unit_id),
    c(2 / 3, 8 / 3)
  )
  link <- .gllvmTMB_mspl_family_link_name(rows$family_id, rows$link_id)
  expect_identical(link, "identity")
  cell <- .gllvmTMB_mspl_registry_lookup("gaussian", link, "ordinary", 1L)
  expect_identical(cell$status, "admitted")
  expect_identical(cell$cell_id, "gaussian:identity:ordinary:q1")
  expect_identical(.gllvmTMB_mspl_link_name(rows$link_id), "logit")
  expect_identical(
    .gllvmTMB_mspl_family_link_name(rep.int(2L, nrow(rows)), rows$link_id),
    "log"
  )
})
