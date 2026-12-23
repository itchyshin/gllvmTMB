## Wave 7B (W7G-08): chibar2_pvalue() must stay a probability for large q.
## choose(q, j) * 2^(-q) overflowed to Inf once choose(q, q/2) exceeded
## .Machine$double.xmax (q >= 1030), and 2^(-q) underflowed to 0 for larger
## q, so the p-value came back as Inf or NaN.

## Independent log-space weights: exp(lchoose(q, j) - q * log(2)).
.chibar_ref <- function(LRT, q) {
  j <- seq_len(q)
  sum(exp(lchoose(q, j) - q * log(2)) *
    stats::pchisq(LRT, df = j, lower.tail = FALSE))
}

test_that("chibar2_pvalue() stays a finite probability for large q", {
  for (q in c(1030L, 1100L, 2000L)) {
    for (LRT in c(1, q / 2, q)) {
      p <- chibar2_pvalue(LRT, q)
      expect_true(is.finite(p))
      expect_gte(p, 0)
      expect_lte(p, 1)
      expect_equal(p, .chibar_ref(LRT, q), tolerance = 1e-10)
    }
  }
  ## LRT near q / 2 sits in the body of the mixture, not at a bound.
  p_mid <- chibar2_pvalue(1030 / 2, 1030L)
  expect_gt(p_mid, 0.01)
  expect_lt(p_mid, 0.99)
})

test_that("chibar2_pvalue() keeps its small-q values and edge cases", {
  ## q = 1: 0.5 * P(chi2_1 > LRT) (the Self & Liang mixture).
  expect_equal(chibar2_pvalue(2.71, 1L),
    0.5 * stats::pchisq(2.71, 1, lower.tail = FALSE), tolerance = 1e-14)
  ## Tiny positive LRT with q = 1 approaches 0.5 (exact 0 returns 1).
  expect_equal(chibar2_pvalue(1e-12, 1L), 0.5, tolerance = 1e-5)
  ## q = 3 against the explicit choose() weights.
  j <- 1:3
  expect_equal(chibar2_pvalue(4, 3L),
    sum(choose(3, j) / 8 * stats::pchisq(4, j, lower.tail = FALSE)),
    tolerance = 1e-14)
  expect_identical(chibar2_pvalue(0, 5L), 1.0)
  expect_equal(chibar2_pvalue(Inf, 4L), 0)
  ## Large finite LRT with a representable upper tail.
  expect_equal(chibar2_pvalue(60, 2L), .chibar_ref(60, 2L), tolerance = 1e-12)
})
