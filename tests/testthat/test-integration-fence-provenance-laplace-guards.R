## Pure-R admission, provenance and audit preflight checks. No model fitting,
## compiled objectives or quadrature grids are required by these tests.

.guard_audit_fit <- function() {
  env <- new.env(parent = emptyenv())
  env$random <- 2L
  env$last.par <- c(beta = 0, z_B = 0)
  env$last.par.best <- c(beta = 1, z_B = 1)
  list(
    estimator = "ml",
    integration = "laplace",
    aghq = list(used = FALSE),
    use = list(rr_B = TRUE),
    d_B = 1L,
    tmb_obj = list(env = env, fn = function(par) 0),
    tmb_data = list(
      family_id_vec = c(1L, 1L), n_sites = 1L,
      use_lv_B = 0L, has_mi = 0L, use_aghq = 0L
    ),
    opt = list(par = c(beta = 0))
  )
}

.guard_audit_skip <- function(fit, ...) {
  ans <- .gllvmTMB_laplace_accuracy(fit, ...)
  identical(names(ans), c("evaluated", "reason", "too_large")) &&
    identical(ans$evaluated, FALSE) &&
    is.character(ans$reason) && length(ans$reason) == 1L &&
    !is.na(ans$reason) && nzchar(ans$reason) &&
    is.logical(ans$too_large) && length(ans$too_large) == 1L &&
    !is.na(ans$too_large)
}

test_that("the fence retains the measured cells and inclusive boundaries", {
  fence <- .gllvmTMB_check_integration_fence
  lim <- .gllvmTMB_integration_fence_limits()
  expect_identical(length(lim$links), 18L)
  expect_identical(lim$families, unique(names(lim$links)))
  expect_identical(c(lim$q_max, lim$p_max, lim$n_min), c(2L, 80L, 100L))
  expect_identical(withVisible(fence("va")), list(value = TRUE, visible = FALSE))
  expect_true(fence("va", names(lim$links), unname(lim$links), 2, 80, 100))
  expect_true(fence("va", "binomial", c("logit", "probit", "cloglog")))
  expect_true(fence("va", c("poisson", "Gamma"), "log"))
  expect_true(fence("va", factor("gaussian"), factor("identity")))
  expect_true(fence("va", q = 0L, p = 1L, n = 101L))
  expect_true(fence("va", q = c(rank = 2), unique = c(psi = FALSE)))
  expect_true(fence("va", family = NULL, link = NULL, q = NULL,
                    p = NULL, n = NULL))
  expect_true(fence("laplace", "multinomial", "invalid", 20, 200, 2,
                    unique = TRUE, engine = "julia"))
  expect_true(fence("laplace", family = list(), q = NA_real_,
                    unique = NULL, engine = NULL))
  expect_true(fence("aghq", "gaussian", "identity", 1, 2, 100))
  expect_error(fence("va", q = 3), "evidenced maximum")
  expect_error(fence("va", p = 81), "evidenced maximum")
  expect_error(fence("va", n = 99), "evidenced minimum")
  expect_error(fence("va", unique = TRUE), "Psi")
  expect_error(fence("va", engine = "julia"), "no variational route")
  expect_error(fence("va", "multinomial"), "no admitted")
  expect_error(fence("va", "poisson", "identity"), "not admitted")
  expect_error(fence("va", c("poisson", "Gamma"), rep("log", 3)), "unequal length")
})

test_that("hand-built fence controls cannot bypass scalar and label checks", {
  fence <- .gllvmTMB_check_integration_fence
  expect_error(fence(), "integration")
  for (x in list(NULL, NA_character_, "", "bogus", c("laplace", "va"),
                 character(), 1L, list("va"), matrix("va"))) {
    expect_error(fence(x), "integration")
  }
  for (x in c("eva", "bogus", "VA", "unknown_engine")) {
    expect_error(fence(x), "not a routed integration method")
  }
  expect_error(fence("eva", engine = "julia", unique = TRUE),
               "not a routed integration method")
  for (x in list(NA_character_, "", character(), c("tmb", "julia"), 1L)) {
    expect_error(fence("va", engine = x), "engine")
  }
  for (x in list(NULL, NA, 0L, "FALSE", logical(), c(FALSE, TRUE))) {
    expect_error(fence("va", unique = x), "unique")
  }
  for (x in list(character(), NA_character_, " ", list("gaussian"),
                 matrix("gaussian"), 1L)) {
    expect_error(fence("va", family = x), "family")
    expect_error(fence("va", family = "gaussian", link = x), "link")
  }
  expect_error(fence("va", link = "identity"), "without")
  expect_error(fence("va", c("gaussian", NA_character_)), "family")
  expect_error(fence("va", "binomial", c("logit", NA_character_)), "link")
})

test_that("fence dimensions are finite scalar counts without truncation", {
  fence <- .gllvmTMB_check_integration_fence
  bad <- list(NA_real_, NaN, Inf, -Inf, -1, 1.5, 2^31, numeric(),
              c(1L, 2L), TRUE, "1", matrix(1))
  for (x in bad) {
    expect_error(fence("va", q = x), "integer rank")
    expect_error(fence("va", p = x), "integer response count")
    expect_error(fence("va", n = x), "integer unit count")
  }
  expect_error(fence("va", p = 0), "positive integer")
  expect_error(fence("va", n = 0), "positive integer")
})

test_that("provenance preserves every compatibility-table row and tape contract", {
  resolve <- .gllvmTMB_resolve_estimator_provenance
  tbl <- .gllvmTMB_estimator_compatibility_table()
  expect_identical(nrow(tbl), 6L)
  for (i in seq_len(nrow(tbl))) {
    x <- resolve(tbl$public_estimator[i], tbl$reml[i], tbl$integration[i],
                 tbl$tape_role[i])
    expect_identical(
      unname(list(x$criterion_id, x$numeric_kernel_id, x$penalty_eval_id,
                  x$integration, x$estimator_id, x$public_estimator,
                  x$public_estimator_is_coarse, x$tape_role, x$accepted)),
      unname(list(tbl$criterion_id[i], tbl$numeric_kernel_id[i],
                  tbl$penalty_eval_id[i], tbl$integration[i], tbl$estimator_id[i],
                  tbl$public_label[i], tbl$public_estimator_is_coarse[i],
                  tbl$tape_role[i], tbl$accepted[i]))
    )
  }
  expect_identical(resolve(NULL, FALSE, NULL, NULL), resolve())
  expect_identical(resolve("ML"), resolve("ml"))
  expect_identical(resolve("MsPl"), resolve("mspl"))
  expect_identical(resolve("mspl")$penalty_off_tape$estimator_id, 2L)
  expect_identical(resolve("mspl")$penalty_off_tape$penalty_eval_id, "provenance_off")
  expect_null(resolve("mspl", tape_role = "penalty_off_provenance")$penalty_off_tape)
  expect_identical(resolve(tape_role = "penalty_off_provenance")$tape_role, "primary")
  expect_identical(resolve(reml = TRUE, integration = "va")$public_estimator, "REML")
  expect_identical(resolve(reml = TRUE, integration = "va")$estimator_id, NA_integer_)
  expect_identical(resolve(reml = TRUE, integration = "aghq")$estimator_id, 0L)
  expect_match(resolve(integration = "va")$notes, "variational")
  expect_match(resolve(integration = "aghq")$notes, "AGHQ")
})

test_that("descriptive provenance preserves safe defaults for unknown scalar routes", {
  resolve <- .gllvmTMB_resolve_estimator_provenance
  for (x in c("unknown", "not-a-route")) {
    expect_identical(resolve(estimator = x), resolve(estimator = "ml"))
    expect_identical(resolve(estimator = x, integration = "va"),
                     resolve(estimator = "ml", integration = "va"))
  }
  for (x in c("VA", "other", "unknown_engine", "eva")) {
    expect_identical(resolve(integration = x), resolve(integration = "laplace"))
    expect_identical(resolve(estimator = "mspl", integration = x),
                     resolve(estimator = "mspl", integration = "laplace"))
  }
  for (x in c("secondary", "not_a_role")) {
    expect_identical(resolve(tape_role = x), resolve(tape_role = "primary"))
    expect_identical(resolve(estimator = "mspl", tape_role = x),
                     resolve(estimator = "mspl", tape_role = "primary"))
  }
  expect_identical(resolve("unknown", FALSE, "unknown_engine", "not_a_role"),
                   resolve())
  expect_identical(resolve(estimator = c(label = "ML"),
                           integration = c(route = "va"),
                           tape_role = c(role = "primary")),
                   resolve(integration = "va"))
  ## Descriptive fallback must never become a fitting admission policy.
  expect_error(.gllvmTMB_check_integration_fence("eva"),
               "not a routed integration method")
  expect_error(.gllvmTMB_resolved_integration(list(integration = "eva")),
               "integration")
})

test_that("provenance rejects malformed strings and flags rather than defaulting", {
  resolve <- .gllvmTMB_resolve_estimator_provenance
  for (x in list(NA_character_, "", "   ", character(), c("ml", "mspl"),
                 list("ml"), 1L, factor("ml"), matrix("ml"))) {
    expect_error(resolve(estimator = x), "estimator")
  }
  for (x in list(NA_character_, "", "   ", character(), c("va", "laplace"),
                 1L, list("va"), factor("va"), matrix("va"))) {
    expect_error(resolve(integration = x), "integration")
  }
  for (x in list("", "   ", NA_character_, character(), c("primary", "primary"),
                 FALSE, list("primary"), factor("primary"), matrix("primary"))) {
    expect_error(resolve(tape_role = x), "tape_role")
  }
  for (x in list(NULL, NA, 1L, logical(), c(TRUE, FALSE), "TRUE")) {
    expect_error(resolve(reml = x), "reml")
  }
})

test_that("tape IDs require an exact field and a supported integer value", {
  tape <- .gllvmTMB_estimator_id_for_tape
  for (id in 0:2) {
    expect_identical(tape(list(estimator_id = as.double(id))), id)
  }
  for (id in list(NULL, NA_integer_, NaN, Inf, -Inf, -1, 3, 0.5, 2^31,
                  TRUE, "1", factor("1"), integer(), c(0L, 1L), matrix(1))) {
    expect_error(tape(list(estimator_id = id)), "estimator_id")
  }
  for (x in list(NULL, 1L, list(), list(estimator_id_extra = 1L),
                 list(estimator_id = 0L, estimator_id = 1L),
                 data.frame(estimator_id = 1L))) {
    expect_error(tape(x), "estimator_id")
  }
  expect_error(tape(.gllvmTMB_resolve_estimator_provenance(integration = "va")),
               "estimator_id")
})

test_that("fit route resolution validates metadata and preserves usage precedence", {
  route <- .gllvmTMB_resolved_integration
  attach <- .gllvmTMB_attach_estimator_provenance
  expect_identical(route(list()), "laplace")
  expect_identical(route(list(integration = "va")), "va")
  expect_identical(route(structure(list(), class = "gllvmTMB_va")), "va")
  expect_identical(route(list(aghq = list(used = TRUE))), "aghq")
  expect_identical(route(list(integration = "aghq")), "aghq")
  expect_identical(route(list(integration = "aghq", aghq = list(used = FALSE))), "laplace")
  expect_identical(route(list(integration = "va", aghq = list(used = TRUE))), "va")
  expect_identical(route(list(integration_requested = "va")), "laplace")
  fit <- structure(list(marker = 7L, integration = "va"), class = "gllvmTMB")
  out <- attach(fit)
  expect_identical(out$estimator_provenance$integration, "va")
  expect_identical(out$marker, 7L)
  expect_identical(class(out), class(fit))
  expect_null(fit$estimator_provenance)
  expect_identical(attach(fit, integration = "laplace")$estimator_provenance$integration,
                   "laplace")
  for (x in list(NULL, 1, "fit", data.frame(x = 1))) {
    expect_error(route(x), "fit")
    expect_error(attach(x, integration = "laplace"), "fit")
  }
  for (x in list("unknown", NA_character_, c("va", "aghq"), 1L)) {
    expect_error(route(list(integration = x)), "integration")
  }
  expect_error(route(list(aghq = TRUE)), "aghq")
  expect_error(route(list(aghq = list(used = NA))), "used")
  expect_error(route(list(aghq = list(used = 1L))), "used")
})

test_that("Laplace defaults and audit inputs are guarded before fit inspection", {
  rank_k <- .gllvmTMB_laplace_accuracy_k
  audit <- .gllvmTMB_laplace_accuracy
  expect_identical(vapply(1:3, rank_k, integer(1)), c(15L, 9L, 5L))
  expect_identical(rank_k(2), 9L)
  for (x in list(NULL, 0, -1, 4, 1.5, Inf, NaN, NA_integer_, c(1, 2), "2", TRUE)) {
    expect_error(rank_k(x), "rank")
  }
  for (x in list(0, -1, 1.5, Inf, NA_real_, 2^31, numeric(), c(1, 2), "2", FALSE)) {
    expect_error(audit(list(), k = x), "positive integer")
  }
  for (x in list(NULL, -1, Inf, -Inf, NaN, NA_real_, numeric(), c(1, 2), "1", TRUE)) {
    expect_error(audit(list(), max_work = x), "max_work")
  }
  expect_true(.guard_audit_skip(list(), k = NULL, max_work = 0))
})

test_that("scalar guards reject both base and Matrix one-cell matrices", {
  check_matrix <- function(x) {
    expect_false(.gllvmTMB_guard_number(x))
    expect_false(.gllvmTMB_guard_count(x))
    expect_error(.gllvmTMB_check_integration_fence("va", q = x), "integer rank")
    expect_error(.gllvmTMB_estimator_id_for_tape(list(estimator_id = x)),
                 "estimator_id")
    expect_error(.gllvmTMB_laplace_accuracy_k(x), "rank")
    expect_error(.gllvmTMB_laplace_accuracy(list(), k = x), "positive integer")
    expect_error(.gllvmTMB_laplace_accuracy(list(), max_work = x), "max_work")
  }
  check_matrix(matrix(1))
  if (requireNamespace("Matrix", quietly = TRUE)) {
    check_matrix(Matrix::Matrix(1, nrow = 1L, ncol = 1L, sparse = FALSE))
    check_matrix(Matrix::Matrix(1, nrow = 1L, ncol = 1L, sparse = TRUE))
  }
})

test_that("Laplace audit skips malformed state without indexing or coercion errors", {
  audit <- .gllvmTMB_laplace_accuracy
  for (fit in list(NULL, 1, list(), list(tmb_obj = TRUE),
                   list(tmb_obj = list(env = 1)))) {
    expect_true(.guard_audit_skip(fit))
  }
  fit <- .guard_audit_fit()
  fit$aghq <- list(used = TRUE)
  expect_match(audit(fit)$reason, "already integrated")
  fit$aghq <- list(used = NA)
  expect_match(audit(fit)$reason, "AGHQ")
  fit <- .guard_audit_fit()
  fit$integration <- "va"
  expect_match(audit(fit)$reason, "VA")
  fit$integration <- "bad"
  expect_match(audit(fit)$reason, "integration")
  for (x in list(NULL, NA_real_, Inf, -1, 0, 4, 1.5, c(1, 2), "1")) {
    fit <- .guard_audit_fit()
    fit$d_B <- x
    expect_match(audit(fit)$reason, "B-tier")
  }
  for (x in list(NULL, NA_integer_, -1, 0, 3, 1.5, c(2, 2), "2")) {
    fit <- .guard_audit_fit()
    fit$tmb_obj$env$random <- x
    expect_match(audit(fit)$reason, "random effects")
  }
  fit <- .guard_audit_fit()
  fit$tmb_obj$env$last.par <- c(0, 1)
  expect_match(audit(fit)$reason, "random effects")
  for (x in list(integer(), NA_integer_, Inf, -1, 1.5, "1", 16L, 23L)) {
    fit <- .guard_audit_fit()
    fit$tmb_data$family_id_vec <- x
    expect_match(audit(fit)$reason, "family")
  }
  fit <- .guard_audit_fit()
  fit$tmb_data$family_id_vec <- c(0L, 0L)
  expect_match(audit(fit)$reason, "Gaussian")
  fit <- .guard_audit_fit()
  fit$fixed_effect_priors <- list()
  expect_match(audit(fit)$reason, "unpenalised")
  for (field in c("use_lv_B", "has_mi", "use_aghq")) {
    fit <- .guard_audit_fit()
    fit$tmb_data[[field]] <- NA_integer_
    expect_match(audit(fit)$reason, "model class")
  }
  for (x in list(NULL, 0, -1, 1.5, Inf, c(1, 2))) {
    fit <- .guard_audit_fit()
    fit$tmb_data$n_sites <- x
    expect_match(audit(fit)$reason, "sites")
  }
  for (x in list(NULL, numeric(), NA_real_, Inf, "0", list(0))) {
    fit <- .guard_audit_fit()
    fit$opt$par <- x
    expect_match(audit(fit)$reason, "parameters")
  }
})

test_that("Laplace work guards use double arithmetic and leave inner state untouched", {
  audit <- .gllvmTMB_laplace_accuracy
  fit <- .guard_audit_fit()
  env <- fit$tmb_obj$env
  before <- list(env$last.par, env$last.par.best)
  expect_true(audit(fit, max_work = 0)$too_large)
  expect_true(audit(fit, k = 15L, max_work = 29)$too_large)
  fit$d_B <- 3L
  ans <- audit(fit, k = .Machine$integer.max, max_work = 2e7)
  expect_identical(ans$evaluated, FALSE)
  expect_identical(ans$too_large, TRUE)
  expect_match(ans$reason, "too large")
  ans <- audit(fit, k = 50000L, max_work = .Machine$double.xmax)
  expect_true(ans$too_large)
  expect_match(ans$reason, "overflow")
  expect_identical(list(env$last.par, env$last.par.best), before)
  ## Exactly the work budget is admitted. Stop at the missing function
  ## guard, before adaptation, so this test never invokes compiled code.
  fit$d_B <- 1L
  fit$tmb_obj$fn <- NULL
  expect_match(audit(fit, k = 15L, max_work = 30)$reason, "likelihood function")
  fit <- .guard_audit_fit()
  lockBinding("last.par", fit$tmb_obj$env)
  expect_match(audit(fit)$reason, "cannot be restored")
})
