# Extracted from test-aghq-nested-missing.R:246

# setup ------------------------------------------------------------------------
library(testthat)
test_env <- simulate_test_env(package = "gllvmTMB", path = "..")
attach(test_env, warn.conflicts = FALSE)

# prequel ----------------------------------------------------------------------
scattered <- function(n, p, rows) {
  gone <- matrix(FALSE, n, p)
  gone[rows] <- TRUE
  gone
}
blocked <- function(p, blocks, size = 20L) {
  gone <- matrix(TRUE, size * length(blocks), p)
  for (i in seq_along(blocks)) gone[size * (i - 1L) + seq_len(size), blocks[[i]]] <- FALSE
  gone
}
pattern <- function(gone) .aghq_nested_pattern(!gone, 2L, letters[seq_len(ncol(gone))])
without_pairs <- function(p, unseen) Filter(function(q)
  !any(vapply(unseen, function(u) all(u == q), NA)), utils::combn(p, 2L, simplify = FALSE))

# test -------------------------------------------------------------------------
ring <- pattern(blocked(6L, without_pairs(6L, list(c(1, 2), c(1, 3), c(2, 4), c(3, 4)))))
expect_null(ring$reason)
expect_match(ring$caution, "equally well")
expect_match(pattern(blocked(6L, without_pairs(6L, list(c(1, 2), c(1, 3)))))$caution,
               "relies on d, e, f\\.")
expect_match(pattern(blocked(5L, list(1:4, 2:5), size = 4L))$caution, "fewer than 10 sites; too few for a, b, c, d, e.", fixed = TRUE)
rare <- matrix(TRUE, 40L, 5L)
rare[4:40, 5L] <- FALSE
expect_match(pattern(rare)$caution, "fewer than 10 sites; too few for e.", fixed = TRUE)
