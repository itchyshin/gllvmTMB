test_that("compare_Sigma_table uses matrix indices for unnamed truth", {
  traits <- c("B", "C", "A")
  truth <- matrix(
    c(
      1.0, 0.1, 0.2,
      0.1, 1.0, 0.3,
      0.2, 0.3, 1.0
    ),
    nrow = 3L,
    dimnames = list(traits, traits)
  )

  for (entries in c("lower", "offdiag", "upper")) {
    rows <- gllvmTMB:::.sigma_table_from_matrix(
      mat = truth,
      level = "unit",
      component = "total",
      matrix_label = "Sigma",
      entries = entries,
      scale = "latent",
      validation_row = "test"
    )

    if (identical(entries, "lower")) {
      expect_equal(
        compare_Sigma_table(rows, unname(truth))$truth,
        c(0.1, 0.2, 0.3)
      )
    }

    shuffled <- rows[rev(seq_len(nrow(rows))), , drop = FALSE]
    for (tbl in list(rows, shuffled)) {
      named <- compare_Sigma_table(tbl, truth)
      unnamed <- compare_Sigma_table(tbl, unname(truth))

      expect_equal(unnamed, named)
      expect_equal(unnamed$truth, truth[cbind(tbl$i, tbl$j)])
      expect_equal(unnamed$error, numeric(nrow(tbl)))
      expect_equal(unnamed$abs_error, numeric(nrow(tbl)))
      expect_true(all(unnamed$comparison_status == "compared"))
    }
  }
})

test_that("compare_Sigma_table requires indices only for unnamed truth", {
  rows <- data.frame(
    trait_i = "B",
    trait_j = "A",
    estimate = 0.15
  )
  truth <- matrix(
    c(1, 0.1, 0.1, 1),
    nrow = 2L,
    dimnames = list(c("A", "B"), c("A", "B"))
  )

  named <- compare_Sigma_table(rows, truth)
  expect_equal(named$truth, 0.1)
  expect_equal(named$error, 0.05)
  expect_error(
    compare_Sigma_table(rows, unname(truth)),
    regexp = "index columns"
  )

  rows$i <- 2L
  expect_error(
    compare_Sigma_table(rows, unname(truth)),
    regexp = "index columns"
  )

  rows$j <- 1L
  expect_equal(
    compare_Sigma_table(rows, unname(truth)),
    compare_Sigma_table(rows, truth)
  )
})

test_that("compare_Sigma_table rejects invalid unnamed truth mappings", {
  rows <- data.frame(
    trait_i = c("B", "C"),
    trait_j = c("A", "B"),
    i = c(2L, 3L),
    j = c(1L, 2L),
    estimate = c(0.1, 0.3)
  )
  truth <- diag(3L)

  # Missing index 3.
  expect_error(
    compare_Sigma_table(rows[1L, , drop = FALSE], truth),
    regexp = "indices"
  )

  for (invalid in c(NA_real_, 0, 2.5, 4)) {
    bad <- rows
    bad$i[1L] <- invalid
    expect_error(compare_Sigma_table(bad, truth), regexp = "indices")
  }

  # Index 2 has conflicting names across the two index columns.
  bad <- rows
  bad$trait_j[2L] <- "A"
  expect_error(compare_Sigma_table(bad, truth), regexp = "one-to-one")

  # Two distinct indices cannot identify the same trait.
  bad <- rows
  bad$trait_i[2L] <- "B"
  expect_error(compare_Sigma_table(bad, truth), regexp = "one-to-one")

  for (invalid in c(NA_character_, "")) {
    bad <- rows
    bad$trait_i[2L] <- invalid
    expect_error(compare_Sigma_table(bad, truth), regexp = "one-to-one")
  }
})
