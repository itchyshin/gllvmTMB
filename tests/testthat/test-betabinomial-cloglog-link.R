# Issue #2052: betabinomial(link = "cloglog") used to build a family, then
# gllvmTMB() aborted and the abort still recommended cloglog. The compiled
# beta-binomial mean is invlogit, so both surfaces name only the logit link.

test_that("gllvmTMB refuses a betabinomial cloglog link without recommending it", {
  fam <- betabinomial()
  fam$link <- "cloglog"
  set.seed(5)
  bb <- data.frame(
    site = factor(rep(1:20, each = 2)),
    trait = factor(rep(c("a", "b"), 20)),
    value = rbinom(40, 8, 0.3)
  )
  bb$n <- 8L

  err <- expect_error(
    gllvmTMB(
      value ~ 0 + trait,
      data = bb,
      weights = bb$n,
      trait = "trait",
      unit = "site",
      family = fam,
      control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    ),
    "only the logit link"
  )
  msg <- conditionMessage(err)
  expect_false(grepl("cloglog", msg, fixed = TRUE))
  expect_match(msg, "betabinomial(link = \"logit\")", fixed = TRUE)

  direct <- expect_error(
    gllvmTMB(
      value ~ 0 + trait,
      data = bb,
      weights = bb$n,
      trait = "trait",
      unit = "site",
      family = betabinomial(link = "cloglog"),
      control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    ),
    "only the logit link"
  )
  expect_false(grepl("link = \"cloglog\"", conditionMessage(direct), fixed = TRUE))
})
