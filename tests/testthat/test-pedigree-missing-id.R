test_that("pedigree helpers reject missing or empty individual IDs", {
  for (bad_id in c(NA_character_, "")) {
    ped <- data.frame(
      id = c(bad_id, "a", "b"),
      sire = NA,
      dam = NA,
      stringsAsFactors = FALSE
    )
    expect_error(pedigree_to_A(ped), "missing or empty individual IDs")
    expect_error(pedigree_to_Ainv_sparse(ped), "missing or empty individual IDs")
  }
})

test_that("pedigree helpers validate factor IDs with column synonyms", {
  ped <- data.frame(
    mother = NA,
    animal = factor(c("a", NA, "b")),
    father = NA
  )
  expect_error(pedigree_to_A(ped), "missing or empty individual IDs")
  expect_error(pedigree_to_Ainv_sparse(ped), "missing or empty individual IDs")
})

test_that("unknown parents leave founders unrelated even with an ID of zero", {
  ids <- c("0", "a", "b")
  ped <- data.frame(
    id = factor(ids),
    sire = factor(c(NA, "0", "")),
    dam = factor(c("", NA, "0"))
  )
  expected <- diag(3)
  dimnames(expected) <- list(ids, ids)
  expect_equal(pedigree_to_A(ped), expected)
})

test_that("numeric individual IDs retain valid parent relationships", {
  ped <- data.frame(
    id = 1:3,
    sire = c(NA, 0, 1),
    dam = c(0, NA, 2)
  )
  ids <- as.character(ped$id)
  expected <- matrix(
    c(1,   0,   0.5,
      0,   1,   0.5,
      0.5, 0.5, 1),
    nrow = 3,
    dimnames = list(ids, ids)
  )
  expect_equal(pedigree_to_A(ped), expected)
  Ainv <- pedigree_to_Ainv_sparse(ped)
  expect_equal(as.matrix(Ainv)[ids, ids], solve(expected), tolerance = 1e-12)
})

test_that("known identical parents still produce legitimate selfing", {
  ped <- data.frame(
    id = factor(c("p", "c")),
    sire = factor(c(NA, "p")),
    dam = factor(c(NA, "p"))
  )
  A <- pedigree_to_A(ped)
  expect_equal(A["p", "p"], 1)
  expect_equal(A["p", "c"], 1)
  expect_equal(A["c", "c"], 1.5)
})
