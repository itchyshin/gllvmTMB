## Direct, fit-free regression tests for confirmatory loading constraints.

test_that("packed indices agree with independent column-major enumeration", {
  for (p in 1:7) {
    for (r in seq_len(p)) {
      reference <- matrix(NA_integer_, p, r)
      diag(reference) <- seq_len(r)
      lower <- lower.tri(reference)
      reference[lower] <- r + seq_len(sum(lower))
      expect_equal(.lambda_packed_size(p, r), sum(!is.na(reference)))
      for (i in seq_len(p)) {
        for (j in seq_len(r)) {
          expect_identical(lambda_packed_index(i - 1L, j - 1L, p, r),
                           reference[i, j])
        }
      }
    }
  }
  expect_identical(lambda_packed_index(2, 1, 3, 2), 5L)
  expect_identical(lambda_packed_index(0, 1, 3, 2), NA_integer_)
  expect_identical(lambda_packed_index(0, 0, 1, 1), 1L)
  expect_identical(lambda_packed_index(65534L, 65534L, 65535L, 65535L), 65535L)
  expect_identical(lambda_packed_index(65534L, 65533L, 65535L, 65535L),
                   2147450880L)
})

test_that("packed dimensions and coordinates reject malformed scalars", {
  bad <- list(NULL, numeric(), c(1, 2), NA_real_, NaN, Inf, -Inf,
              -1, 1.5, TRUE, "1", 1 + 0i, list(1), factor("1"),
              matrix(1), .Machine$integer.max + 1)
  for (x in c(bad, list(0))) {
    expect_error(lambda_packed_index(0, 0, x, 1), "dimensions")
    expect_error(lambda_packed_index(0, 0, 3, x), "dimensions")
    expect_error(lambda_packed_map(matrix(NA, 3, 1), x, 1, numeric(3)),
                 "dimensions")
    expect_error(lambda_packed_map(matrix(NA, 3, 1), 3, x, numeric(3)),
                 "dimensions")
  }
  for (x in bad) {
    expect_error(lambda_packed_index(x, 0, 3, 2), "coordinate")
    expect_error(lambda_packed_index(0, x, 3, 2), "coordinate")
  }
  expect_error(lambda_packed_index(3, 0, 3, 2), "coordinate")
  expect_error(lambda_packed_index(2, 2, 3, 2), "coordinate")
  expect_error(lambda_packed_index(0, 3, 3, 2), "coordinate")
  expect_error(lambda_packed_index(-1, -1, 3, 2), "coordinate")
  expect_error(lambda_packed_index(0, 0, 2, 3), "dimensions")
  expect_error(lambda_packed_index(0, 0, 65536L, 65536L), "index range")
  expect_error(lambda_packed_map(matrix(NA, 2, 3), 2, 3, numeric(3)),
               "dimensions")
})

test_that("packed map preserves valid free, fixed and named initialization entries", {
  M <- matrix(NA_real_, 4, 2)
  M[1, 1] <- 1
  M[1, 2] <- 0
  M[3, 1] <- -2.25
  M[4, 2] <- 0
  initial <- setNames(seq_len(7), letters[1:7])
  out <- lambda_packed_map(M, 4, 2, initial)
  expect_true(is.factor(out$map))
  expect_identical(which(is.na(out$map)), c(1L, 4L, 7L))
  expect_identical(as.integer(out$map), c(NA_integer_, 1L, 2L, NA_integer_,
                                          3L, 4L, NA_integer_))
  expect_equal(unname(out$init), c(1, 2, 3, -2.25, 5, 6, 0))
  expect_identical(names(out$init), names(initial))
  expect_identical(initial, setNames(seq_len(7), letters[1:7]))
  expect_identical(M[3, 1], -2.25)

  free <- lambda_packed_map(matrix(NA, 3, 2), 3, 2, numeric(5))
  expect_identical(free$map, factor(seq_len(5)))
  expect_identical(free$init, numeric(5))
  integer_free <- lambda_packed_map(matrix(NA_integer_, 3, 2), 3, 2, 1:5)
  expect_identical(integer_free$init, 1:5)
  expect_identical(integer_free$map, free$map)
  single <- lambda_packed_map(matrix(0, 1, 1), 1, 1, 2)
  expect_true(is.na(single$map[1]))
  expect_equal(single$init, 0)
  fixed <- lambda_packed_map(matrix(0, 3, 2), 3, 2, rep(4, 5))
  expect_true(all(is.na(fixed$map)))
  expect_identical(fixed$init, numeric(5))
})

test_that("packed map validates constraint shape, storage and finite pins", {
  init <- numeric(5)
  for (x in list(NULL, 1:6, data.frame(a = 1:3, b = 1:3),
                 array(NA_real_, c(3, 2, 1)))) {
    expect_error(lambda_packed_map(x, 3, 2, init), "matrices")
  }
  for (M in list(matrix(NA, 2, 3), matrix(NA, 3, 1), matrix(NA, 0, 2))) {
    expect_error(lambda_packed_map(M, 3, 2, init), "wrong dimensions")
  }
  bad <- list(matrix("0", 3, 2), matrix(0i, 3, 2),
              matrix(list(0), 3, 2), matrix(as.raw(0), 3, 2))
  for (M in bad) {
    expect_error(lambda_packed_map(M, 3, 2, init), "numeric matrices")
  }
  for (value in c(Inf, -Inf)) {
    for (pos in list(c(1L, 1L), c(1L, 2L), c(3L, 1L))) {
      M <- matrix(NA_real_, 3, 2)
      M[pos[1], pos[2]] <- value
      expect_error(lambda_packed_map(M, 3, 2, init), "finite")
    }
  }
})

test_that("theta initialization cannot be recycled, extended or non-finite", {
  M <- matrix(NA_real_, 3, 2)
  M[3, 2] <- 1
  bad <- list(NULL, numeric(), 1, numeric(4), numeric(6), rep(TRUE, 5),
              rep("1", 5), as.list(1:5), factor(1:5), matrix(1:5, 5, 1),
              array(1:5, c(1, 1, 5)), rep(1i, 5), structure(1:5, class = "custom"))
  for (value in c(NA_real_, NaN, Inf, -Inf)) {
    bad <- c(bad, list(c(1:4, value)))
  }
  for (x in bad) {
    expect_error(lambda_packed_map(M, 3, 2, x), "theta_init")
  }
})

test_that("structural pins are exact and zero-diagonal starts retain existing behavior", {
  for (value in c(1, -1, 1e-6)) {
    M <- matrix(NA_real_, 3, 2)
    M[1, 2] <- value
    expect_error(lambda_packed_map(M, 3, 2, numeric(5)), "strict upper triangle")
  }
  M <- matrix(NA_real_, 3, 3,
              dimnames = list(c(NA_character_, "b", "c"), c("x", NA_character_, "z")))
  M[1, 2] <- 1
  expect_error(lambda_packed_map(M, 3, 3, numeric(6)), "axis 2")
  rownames(M)[1] <- "first_trait"
  colnames(M)[2] <- "second_axis"
  expect_error(lambda_packed_map(M, 3, 3, numeric(6)), "first_trait")
  expect_error(lambda_packed_map(M, 3, 3, numeric(6)), "second_axis")
  M[1, 3] <- 1
  expect_error(lambda_packed_map(M, 3, 3, numeric(6)), "additional")

  M <- matrix(NA_real_, 4, 2)
  M[1, 1] <- 0
  M[1, 2] <- 0
  M[3, 1] <- 0
  out <- lambda_packed_map(M, 4, 2, c(2, 0, 0, 3, -0.2, 0, 0))
  expect_equal(out$init, c(0, 0, 0.5, 0, -0.2, 0, 0))
  expect_identical(which(is.na(out$map)), c(1L, 4L))
  M[2, 2] <- 0
  out <- lambda_packed_map(M, 4, 2, numeric(7))
  expect_equal(out$init, c(0, 0, 0.5, 0, 0.5, 0.5, 0.5))
})

test_that("Cholesky pins agree with independent matrix masks", {
  reference <- function(C, mask) {
    lower <- lower.tri(matrix(0, C, C))
    as.integer(C + which(mask[lower]))
  }
  for (C in c(2L, 4L, 6L, 8L)) {
    index <- seq_len(C)
    parity <- outer(index %% 2L, index %% 2L, `!=`)
    expect_equal(dep_chol_parity_pins(C), reference(C, parity))
    expect_equal(dep_chol_parity_pins(as.double(C)), reference(C, parity))
    for (block in index[C %% index == 0L]) {
      groups <- (index - 1L) %/% block
      mask <- outer(groups, groups, `!=`)
      expect_equal(dep_chol_crossblock_pins(C, block), reference(C, mask))
    }
  }
  expect_identical(dep_chol_crossblock_pins(1L, 1L), integer())
  expect_identical(dep_chol_crossblock_pins(4L, 4L), integer())
  expect_equal(dep_chol_crossblock_pins(6, 3),
               dep_chol_crossblock_pins(6L, 3L))
})

test_that("Cholesky pin helpers reject invalid counts and partial blocks", {
  bad <- list(NULL, numeric(), c(2, 4), NA_real_, NaN, Inf, -Inf, 0,
              -2, 2.5, FALSE, "2", list(2), factor("2"), matrix(2),
              .Machine$integer.max + 1)
  for (x in bad) {
    expect_error(dep_chol_parity_pins(x), "dimensions")
    expect_error(dep_chol_crossblock_pins(x, 1L), "dimensions")
    expect_error(dep_chol_crossblock_pins(4L, x), "block_size")
  }
  for (x in c(1L, 3L, 5L)) {
    expect_error(dep_chol_parity_pins(x), "even")
  }
  expect_error(dep_chol_crossblock_pins(4, 3), "complete blocks")
  expect_error(dep_chol_crossblock_pins(4, 5), "complete blocks")
  expect_error(dep_chol_parity_pins(65536L), "index range")
  expect_error(dep_chol_crossblock_pins(65536L, 2L), "index range")
})

test_that("unestimable rows and diagnostic labels handle boundary cases", {
  expect_identical(.lambda_unestimable_rows(matrix(NA_real_, 3, 0)), integer())
  expect_identical(.lambda_unestimable_rows(matrix(NA_real_, 0, 3)), integer())
  expect_identical(.lambda_unestimable_rows(matrix(0, 3, 1)), integer())
  M <- matrix(NA_real_, 4, 3)
  M[1, 1] <- 0
  M[2, 1:2] <- 0
  expect_identical(.lambda_unestimable_rows(M), 1:2)
  M[2, 1] <- 1
  expect_identical(.lambda_unestimable_rows(M), 1L)
  M[1, 2:3] <- 0
  expect_identical(.lambda_unestimable_rows(M), integer())
  expect_identical(.lambda_row_labels(M, 1:4), as.character(1:4))
  rownames(M) <- c(NA_character_, "", "  ", "present")
  expect_identical(.lambda_row_labels(M, 1:4), c("1", "2", "3", "present"))
})

test_that("constraint name normalization retains valid input order and values", {
  expect_null(.normalise_lambda_constraint_names(NULL))
  expect_identical(.normalise_lambda_constraint_names(list()), list())
  M <- matrix(NA_real_, 3, 2)
  x <- list(spde = M, unit_obs = NULL, phy = 2, unit = M)
  result <- .normalise_lambda_constraint_names(x)
  expect_identical(names(result), c("spde", "W", "phy", "B"))
  expect_identical(unname(result), unname(x))
  expect_identical(names(x), c("spde", "unit_obs", "phy", "unit"))
  expect_identical(.normalise_lambda_constraint_names(list(phy = NULL)),
                   list(phy = NULL))
})

test_that("constraint list names cannot be absent, blank, unknown or ambiguous", {
  for (x in list(1, "unit", matrix(1), data.frame(unit = 1),
                 matrix(list(1), 1, 1))) {
    expect_error(.normalise_lambda_constraint_names(x), "must be a list")
  }
  for (x in list(list(1), list(unit = 1, 2),
                 setNames(list(1), NA_character_), setNames(list(1), ""),
                 setNames(list(1), " \t"),
                 setNames(list(1, 2), c("phy", NA_character_)))) {
    expect_error(.normalise_lambda_constraint_names(x), "must be named")
  }
  for (key in c("other", "Unit", "unit ", "ph", "unit_ob")) {
    expect_error(.normalise_lambda_constraint_names(setNames(list(1), key)),
                 "Unknown element name")
  }
  pairs <- list(c("unit", "unit"), c("unit_obs", "unit_obs"),
                c("phy", "phy"), c("spde", "spde"), c("B", "B"),
                c("W", "W"), c("unit", "B"), c("B", "unit"),
                c("W", "unit_obs"), c("unit_obs", "W"))
  for (pair in pairs) {
    expect_error(.normalise_lambda_constraint_names(setNames(list(1, 2), pair)),
                 "Duplicate")
  }
})

test_that("legacy warnings are once per alias and invalid lists have no option effects", {
  old <- options(gllvmTMB.warned_lambda_constraint_B = FALSE,
                 gllvmTMB.warned_lambda_constraint_W = FALSE)
  on.exit(options(old), add = TRUE)
  expect_error(.normalise_lambda_constraint_names(list(B = 1, unit = 2)),
               "Duplicate")
  expect_error(.normalise_lambda_constraint_names(list(W = 1, typo = 2)),
               "Unknown element name")
  expect_false(getOption("gllvmTMB.warned_lambda_constraint_B"))
  expect_false(getOption("gllvmTMB.warned_lambda_constraint_W"))
  expect_warning(b <- .normalise_lambda_constraint_names(list(B = 1)),
                 class = "lifecycle_warning_deprecated")
  expect_identical(b, list(B = 1))
  expect_true(getOption("gllvmTMB.warned_lambda_constraint_B"))
  expect_false(getOption("gllvmTMB.warned_lambda_constraint_W"))
  expect_silent(.normalise_lambda_constraint_names(list(B = 2)))
  expect_warning(w <- .normalise_lambda_constraint_names(list(W = 2)),
                 class = "lifecycle_warning_deprecated")
  expect_identical(w, list(W = 2))
  expect_true(getOption("gllvmTMB.warned_lambda_constraint_W"))
  expect_silent(.normalise_lambda_constraint_names(list(B = 1, W = 2)))
  expect_identical(.normalise_lambda_constraint_names(list(W = 2, unit = 1)),
                   list(W = 2, B = 1))
})

test_that("confirmatory constraints preserve documented valid input forms", {
  species <- c("a", "b", "c", "d")
  groups <- c("A", "B", "A", "free")
  expected <- matrix(c(NA, 0, NA, NA, 0, NA, 0, NA), 4, 2,
                     dimnames = list(species, c("LV1", "LV2")))
  M <- confirmatory_lambda(species, groups, 2, list(A = 1L, B = 2))
  expect_identical(M, expected)
  expect_identical(confirmatory_lambda(species, factor(groups), 2L,
                                       c(A = 1L, B = 2L)), expected)
  expect_identical(confirmatory_lambda(species, groups, 2L, c(A = 1, B = 2),
                                       anchors = NA_character_), expected)
  for (skip in list(NA, NA_integer_, NA_real_, c(NA, NA),
                    rep(NA_integer_, 2), rep(NA_real_, 2),
                    c(NA_character_, NA_character_), c("", ""),
                    c(first = "", second = ""))) {
    expect_identical(confirmatory_lambda(species, groups, 2L,
                                         c(A = 1, B = 2), anchors = skip), expected)
  }
  labelled <- confirmatory_lambda(species, groups, 2, c(A = 1, B = 2),
                                   axis_labels = c("wet", "dry"))
  expect_identical(colnames(labelled), c("wet", "dry"))
  expect_equal(unname(labelled), unname(expected))
  one <- confirmatory_lambda("a", "A", 1, list(A = 1L))
  expect_identical(one, matrix(NA_real_, 1, 1, dimnames = list("a", "LV1")))
  auto <- confirmatory_lambda("a", "A", 1, list(A = 1), anchors = NULL)
  expect_identical(unname(auto[1, 1]), 1)
})

test_that("species and group validation rejects ambiguous rows and malformed codes", {
  for (x in list(NULL, 1:2, factor(c("a", "b")), list("a", "b"))) {
    expect_error(confirmatory_lambda(x, c("A", "B"), 1, c(A = 1)), "species")
  }
  expect_error(confirmatory_lambda(character(), character(), 1, c(A = 1)),
               "at least one")
  expect_error(confirmatory_lambda(c("a", "a"), c("A", "B"), 1, c(A = 1)),
               "duplicates")
  species <- c("a", "b")
  for (x in list(character(), "A", c("A", "A", "B"))) {
    expect_error(confirmatory_lambda(species, x, 1, c(A = 1)), "same length")
  }
  ## A species without a group code is left free.
  free <- confirmatory_lambda(species, c("A", "free"), 2, c(A = 1))
  for (x in list(c("A", NA_character_), c("A", ""), factor(c("A", NA_character_)))) {
    expect_identical(confirmatory_lambda(species, x, 2, c(A = 1)), free)
  }
  expect_identical(confirmatory_lambda(species, c(1, NA_real_), 2, c("1" = 1)), free)
})

test_that("confirmatory rank is finite, scalar, whole and feasible", {
  bad <- list(NULL, numeric(), c(1, 2), NA_real_, NaN, Inf, -Inf, 0, -1,
              1.5, "1", TRUE, 1i, list(1), factor("1"),
              .Machine$integer.max + 1)
  for (x in bad) {
    expect_error(confirmatory_lambda(c("a", "b"), c("A", "B"), x, c(A = 1)),
                 "single positive integer")
  }
})

test_that("loads_on requires a nonempty, fully and uniquely named mapping", {
  build <- function(mapping) {
    confirmatory_lambda(c("a", "b"), c("A", "B"), 2, mapping)
  }
  for (x in list(NULL, c(A = "1"), c(A = TRUE), factor("1"))) {
    expect_error(build(x), "named list or named integer vector")
  }
  for (x in list(list(), numeric(), matrix(1, 1, 1))) {
    expect_error(build(x), "fully named")
  }
  for (x in list(1, list(1), list(A = 1, 2), setNames(1, NA_character_),
                 setNames(list(1), ""),
                 setNames(list(1, 2), c("A", NA_character_)))) {
    expect_error(build(x), "fully named")
  }
  expect_error(build(c(A = 1, A = 2)), "duplicate group")
  expect_error(build(list(A = 1, A = 1)), "duplicate group")
  expect_error(build(list(absent = 1, absent = 2)), "duplicate group")
})

test_that("loads_on values cannot be truncated, coerced or recycled", {
  build <- function(mapping) {
    confirmatory_lambda(c("a", "b"), c("A", "B"), 2, mapping)
  }
  bad <- list(c(1, 3), c(1, 1.5), c(1, NA_real_),
              c(1, NaN), c(1, Inf), c(1, -Inf), NA_real_, NaN, Inf, -Inf,
              -1, 0, 3, 1.1, 1.999, FALSE, "3", "1.5", factor("2"), list(1),
              1i, .Machine$integer.max + 1)
  for (value in bad) {
    expect_error(build(list(A = value)), "Axis index")
  }
  for (value in c(NA_real_, NaN, Inf, -Inf, 0, 1.5, 3)) {
    expect_error(build(c(A = value)), "Axis index")
  }
  expect_error(build(list(unmatched = 1.5)), "Axis index")
  expect_error(build(list(unmatched = 1, A = 1.5)), "Axis index")
  expect_silent(build(list(A = 1, B = 2)))
})

test_that("numeric group codes retain character matching semantics", {
  species <- c("a", "b", "c", "d")
  mapping <- setNames(c(1L, 2L), c("10", "20"))
  groups <- c(10, 20, 10, 20)
  expected <- confirmatory_lambda(species, as.character(groups), 2, mapping)
  expect_identical(confirmatory_lambda(species, groups, 2, mapping), expected)
  expect_identical(confirmatory_lambda(species, as.integer(groups), 2, mapping),
                   expected)
  expect_identical(confirmatory_lambda(species, setNames(groups, species), 2,
                                       mapping), expected)
})

test_that("list mappings preserve multiple allowed axes and automatic anchors", {
  species <- c("a", "b", "c", "d")
  groups <- c("A", "A", "B", "free")
  mapping <- list(A = c(1L, 2L), B = 3L)
  M <- confirmatory_lambda(species, groups, 3, mapping)
  expected <- matrix(c(NA, NA, 0, NA, NA, NA, 0, NA, 0, 0, NA, NA),
                     4, 3, dimnames = list(species, paste0("LV", 1:3)))
  expect_identical(M, expected)
  auto <- confirmatory_lambda(species, groups, 3, mapping, anchors = NULL)
  expected[1, 1] <- 1
  expected[2, 2] <- 1
  expected[3, 3] <- 1
  expect_identical(auto, expected)
  packed <- lambda_packed_map(auto, 4L, 3L, numeric(9))
  expect_equal(packed$init[1:3], rep(1, 3))
  expect_true(all(is.na(packed$map[1:3])))
  expect_identical(confirmatory_lambda(species, groups, 3,
                                       list(A = c(2, 1), B = 3)), M)
})

test_that("axis labels need one value per axis", {
  build <- function(labels) {
    confirmatory_lambda(c("a", "b"), c("A", "B"), 2, c(A = 1, B = 2),
                        axis_labels = labels)
  }
  for (x in list(character(), "x", c("x", "y", "z"))) {
    expect_error(build(x), "must have length")
  }
  expect_identical(colnames(build(NULL)), c("LV1", "LV2"))
  expect_identical(colnames(build(c("a", "b"))), c("a", "b"))
  expect_identical(colnames(build(factor(c("x", "y")))), c("x", "y"))
  expect_identical(colnames(build(1:2)), c("1", "2"))
  expect_identical(colnames(build(c("x", "x"))), c("x", "x"))
})

test_that("anchors enforce shape, storage, membership and structural placement", {
  build <- function(a) {
    confirmatory_lambda(c("a", "b", "c", "d"), c("A", "B", "A", "free"),
                        2, c(A = 1, B = 2), anchors = a)
  }
  for (x in list(character(), "a", c("a", "b", "c"))) {
    expect_error(build(x), "anchors")
  }
  for (x in list(c(TRUE, FALSE), c(NA, TRUE), list("a", "b"))) {
    expect_error(build(x), "species names, numbers, a factor")
  }
  for (x in list(1:2, c(Inf, -Inf))) expect_error(build(x), "not in")
  none <- build(NA)
  for (x in list(NaN, list(NA), matrix(NA_character_), factor(NA_character_),
                 c(NA_real_, NaN), matrix(NA, 2, 1), list(NA, NA))) {
    expect_identical(build(x), none)
  }
  named <- build(c("c", "b"))
  expect_identical(build(array(c("c", "b"))), named)
  expect_identical(build(matrix(c("c", "b"), 2, 1)), named)
  expect_error(build(c("a", " \t")), "whitespace")
  expect_error(build(c("missing", NA_character_)), "not in")
  expect_error(build(c(NA_character_, "a")), "strict upper triangle")
  expect_error(build(c("b", NA_character_)), "conflicts")
  expect_error(build(c(NA_character_, "c")), "conflicts")
  M <- build(c("c", "b"))
  expect_equal(M["c", 1], 1)
  expect_equal(M["b", 2], 1)
  expect_equal(M["c", 2], 0)
  expect_equal(M["b", 1], 0)
  M <- build(c(first = "d", second = NA_character_))
  expect_equal(M["d", 1], 1)
  expect_true(is.na(M["d", 2]))
  expect_true(is.na(M["b", 2]))
})

test_that("automatic anchors search eligible groups and preserve mapping priority", {
  species <- c("a", "b", "c", "d")
  group <- c("early", "second", "first", "other")
  expect_warning(M <- confirmatory_lambda(species, group, 2,
                                          list(early = 2, second = 2), anchors = NULL),
                 "no estimated loading")
  expect_equal(M["b", 2], 1)
  expect_true(is.na(M["a", 2]))
  expect_equal(M["a", 1], 0)
  M <- confirmatory_lambda(species, group, 2,
                           list(first = 2, second = 2), anchors = NULL)
  expect_equal(M["c", 2], 1)
  expect_true(is.na(M["b", 2]))
  expect_true(all(is.na(M[c("a", "d"), ])))
  expect_error(confirmatory_lambda(species, group, 2, list(early = 2),
                                   anchors = NULL), "No species in group")
  expect_warning(M <- confirmatory_lambda(species, group, 2,
                                          list(absent = 2, second = 2), anchors = NULL),
                 "no matching species")
  expect_equal(M["b", 2], 1)
  expect_warning(M <- confirmatory_lambda(species, group, 2, list(absent = 2),
                                          anchors = NULL), "no matching species")
  expect_true(all(is.na(M)))
  expect_warning(M <- confirmatory_lambda(species, group, 2,
                                          list(absent = 1, second = 2)),
                 "no matching species")
  expect_true(is.na(M["b", 2]))
})

test_that("confirmatory constraints round-trip through normalization and packing", {
  species <- c("a", "b", "c", "d")
  group <- c("A", "B", "A", "B")
  M <- confirmatory_lambda(species, group, 2, list(A = 1L, B = 2L), anchors = NULL)
  expect_identical(unname(M), matrix(c(1, 0, NA, 0, 0, 1, 0, NA), 4, 2))
  x <- .normalise_lambda_constraint_names(list(unit = M))
  out <- lambda_packed_map(x$B, 4L, 2L, numeric(7))
  expect_identical(which(is.na(out$map)), c(1L, 2L, 3L, 5L, 6L))
  expect_equal(out$init, c(1, 1, 0, 0, 0, 0, 0))
  expect_identical(which(!is.na(out$map)), c(4L, 7L))
  expect_warning(lost <- confirmatory_lambda(species, c("B", "A", "A", "B"),
                                             2, c(A = 1, B = 2)),
                 "no estimated loading")
  expect_identical(.lambda_unestimable_rows(lost), 1L)
})

test_that("missing or blank group codes leave those species unconstrained", {
  species <- c("a", "b", "c")
  build <- function(group) {
    confirmatory_lambda(species, group, 2, list(A = 1L, B = 2L))
  }
  expected <- matrix(c(NA, 0, NA, 0, NA, NA), 3, 2,
                     dimnames = list(species, c("LV1", "LV2")))
  for (code in list(NA_character_, "", " ")) {
    expect_identical(build(c("A", "B", code)), expected)
  }
  expect_identical(build(factor(c("A", "B", NA))), expected)
  expect_identical(
    confirmatory_lambda(species, c(1, 2, NA), 2, list("1" = 1L, "2" = 2L)),
    expected
  )
})

test_that("other input forms that worked before give the same matrix", {
  species <- c("a", "b", "c")
  group <- c("A", "B", "A")
  map <- list(A = 1L, B = 2L)
  expected <- confirmatory_lambda(species, group, 2, map)
  same <- function(sp = species, g = group, d = 2, l = map) {
    expect_identical(unname(confirmatory_lambda(sp, g, d, l)), unname(expected))
  }
  same(sp = c("a", "b", NA))
  same(sp = c("a", "b", ""))
  same(sp = array(species))
  same(g = array(group))
  same(g = as.list(group))
  same(d = array(2))
  same(d = matrix(2))
  same(l = tapply(1:2, c("A", "B"), sum))
  same(l = data.frame(A = 1, B = 2))
  same(l = list(A = c(1, 1), B = matrix(2)))
  same(l = list(A = "1", B = 2))

  lgl <- confirmatory_lambda(species, c(TRUE, FALSE, TRUE), 2,
                             list("TRUE" = 1L))
  expect_equal(unname(lgl[, 2]), c(0, NA, 0))
  none <- confirmatory_lambda(species, group, 2,
                              setNames(list(), character()))
  expect_true(all(is.na(none)))
  for (empty in list(integer(0), NULL)) {
    got <- confirmatory_lambda(species, group, 2, list(A = 1, B = empty))
    expect_equal(unname(got["b", ]), c(0, 0))
  }
  expect_identical(
    dim(confirmatory_lambda("a", "A", 2, list(A = 1L))), c(1L, 2L)
  )
})

test_that("pin storage that worked before still maps the same way", {
  init <- numeric(5)
  free <- lambda_packed_map(matrix(NA, 3, 2), 3, 2, init)
  M <- matrix(NA_real_, 3, 2)
  for (value in c(NaN, 1e-15, -1e-15)) {
    x <- M
    x[1, 2] <- value
    expect_identical(lambda_packed_map(x, 3, 2, init), free)
  }
  x <- M
  x[2, 1] <- NaN
  expect_identical(lambda_packed_map(x, 3, 2, init), free)
  expect_identical(
    lambda_packed_map(matrix(NA_character_, 3, 2), 3, 2, init), free
  )
  x[2, 1] <- 1
  classed <- x
  class(classed) <- c("loadings", class(x))
  expect_identical(lambda_packed_map(classed, 3, 2, init),
                   lambda_packed_map(x, 3, 2, init))
  logical_pin <- matrix(c(TRUE, NA, NA, NA, NA, NA), 3, 2)
  expect_identical(lambda_packed_map(logical_pin, 3, 2, init),
                   lambda_packed_map(logical_pin + 0, 3, 2, init))
})

test_that("numeric and factor anchors work when name and position agree", {
  build <- function(species, anchors) {
    confirmatory_lambda(species, c("A", "B", "A"), 2,
                        list(A = 1L, B = 2L), anchors = anchors)
  }
  num <- c("1", "2", "3")
  expected <- build(num, c("1", "2"))
  for (anchors in list(c(1, 2), 1:2, factor(c("1", "2")), matrix(c(1, 2)))) {
    expect_identical(build(num, anchors), expected)
  }
  expect_identical(build(num, c(NaN, 2)), build(num, c(NA, "2")))
  words <- c("a", "b", "c")
  expect_identical(build(words, factor(c("a", "b"))), build(words, c("a", "b")))
  expect_identical(build(words, factor(c(NA, "b"), levels = c("a", "b"))),
                   build(words, c(NA, "b")))
})

test_that("an anchor whose name and position disagree stops", {
  build <- function(species, anchors) {
    confirmatory_lambda(species, c("A", "B", "A"), 2,
                        list(A = 1L, B = 2L), anchors = anchors)
  }
  expect_error(build(c("2", "3", "1"), c(3, NA)), "ambiguous")
  expect_error(build(c("a", "b", "c"), factor(c("c", "b"))), "ambiguous")
  expect_error(build(c("7", "8", "9"), c(7, NA)), "ambiguous")
  expect_error(build(c("0", "1", "2"), c(0, NA)), "ambiguous")
  ## Only a position could be meant: the name is missing, as on `main`.
  expect_error(build(c("a", "b", "c"), c(1, 2)), "not in")
})

test_that("TRUE, factor and text axis numbers are read as on main", {
  species <- c("a", "b", "c", "d")
  group <- c("A", "B", "A", "B")
  build <- function(map) confirmatory_lambda(species, group, 2, map)
  expected <- build(list(A = 1, B = 2))
  expect_identical(build(list(A = TRUE, B = 2)), expected)
  expect_identical(build(list(A = c(TRUE, TRUE), B = 2)), expected)
  expect_identical(build(list(A = factor("1"), B = factor("2", c("1", "2")))),
                   expected)
  expect_identical(build(list(A = "1.0", B = " 2")), expected)
  ## A factor whose level code is another number, or whose label is not a number.
  expect_error(build(list(A = 1, B = factor("2"))), "Axis index")
  expect_error(build(list(A = factor("x"), B = 2)), "Axis index")
  expect_error(build(list(A = FALSE, B = 2)), "Axis index")
})

test_that("an all-NA list matrix is still read as all free", {
  init <- numeric(5)
  expect_identical(
    lambda_packed_map(matrix(list(NA), 3, 2), 3, 2, init),
    lambda_packed_map(matrix(NA, 3, 2), 3, 2, init)
  )
})
