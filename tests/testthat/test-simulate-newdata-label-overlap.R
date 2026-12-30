test_that("newdata simulations identify traits by their fitted labels", {
  fit <- list(
    trait_col = "trait",
    n_traits = 2L,
    data = data.frame(trait = factor(c("t1", "t2"))),
    tmb_data = list(
      trait_id = 0:1,
      family_id_vec = c(2L, 4L),
      link_id_vec = c(0L, 0L),
      n_trials = c(1L, 1L)
    )
  )
  subset <- droplevels(fit$data[2L, , drop = FALSE])
  meta <- gllvmTMB:::.gllvmTMB_newdata_simulate_row_meta(fit, subset, 1L)
  expect_identical(meta$trait_id, 1L)
  expect_identical(meta$family_id_vec, 4L)

  fit$tmb_data$family_id_vec[] <- 4L
  subset$trait <- as.character(subset$trait)
  meta <- gllvmTMB:::.gllvmTMB_newdata_simulate_row_meta(fit, subset, 1L)
  expect_identical(meta$trait_id, 1L)
})
