## cursor-cloud-1128: coverage for R/estimator-provenance.R resolver edges.

test_that(".gllvmTMB_resolved_integration() reads VA, AGHQ, and Laplace fits", {
  resolve <- gllvmTMB:::.gllvmTMB_resolved_integration
  expect_equal(resolve(list(integration = "va")), "va")
  expect_equal(resolve(list(aghq = list(used = TRUE))), "aghq")
  expect_equal(resolve(list()), "laplace")
  va_fit <- structure(list(), class = "gllvmTMB_va")
  expect_equal(resolve(va_fit), "va")
})

test_that(".gllvmTMB_resolve_estimator_provenance() coerces unknown routing to safe defaults", {
  resolve <- gllvmTMB:::.gllvmTMB_resolve_estimator_provenance
  bogus_est <- resolve(estimator = "not-a-route", integration = "laplace")
  expect_identical(bogus_est$criterion_id, "la_ml")
  bogus_int <- resolve(estimator = "ml", integration = "unknown_engine")
  expect_identical(bogus_int$integration, "laplace")
  expect_identical(bogus_int$criterion_id, "la_ml")
  bad_role <- resolve(
    estimator = "ml", integration = "laplace", tape_role = "not_a_role"
  )
  expect_identical(bad_role$tape_role, "primary")
})

test_that(".gllvmTMB_resolve_estimator_provenance() records REML with non-Laplace integration", {
  reml_va <- gllvmTMB:::.gllvmTMB_resolve_estimator_provenance(
    estimator = "ml", reml = TRUE, integration = "va"
  )
  expect_identical(reml_va$criterion_id, "reml")
  expect_identical(reml_va$public_estimator, "REML")
  expect_true(reml_va$public_estimator_is_coarse)
  expect_true(is.na(reml_va$estimator_id))
  expect_identical(reml_va$numeric_kernel_id, "va")
})

test_that(".gllvmTMB_estimator_id_for_tape() refuses invalid ids", {
  expect_error(
    gllvmTMB:::.gllvmTMB_estimator_id_for_tape(list(estimator_id = NA_integer_)),
    "no TMB estimator_id"
  )
  expect_error(
    gllvmTMB:::.gllvmTMB_estimator_id_for_tape(list(estimator_id = 9L)),
    "no TMB estimator_id"
  )
})