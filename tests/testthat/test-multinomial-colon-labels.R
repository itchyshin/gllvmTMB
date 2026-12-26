## A category label may itself contain ":". Pseudo-traits are named
## "<trait>:<category>", and code that cut at the last colon took one
## multinomial trait for several.

test_that(".multinomial_blocks() groups by observation and cuts the recorded label", {
  blocks <- gllvmTMB:::.multinomial_blocks
  ## Two observations of m (3 contrasts, traits 1 to 3) and one other trait.
  tmb <- list(multinom_K_per_trait = c(3L, 3L, 3L, 0L),
              trait_id = c(3L, 0:2, 0:2), multinom_group_id = c(-1L, 0L, 0L, 0L, 1L, 1L, 1L))
  tn <- c("m:a:b", "m:z", "m:c:d:e", "g:h")
  out <- blocks(tn, tmb, c("x", "a:b", "z", "c:d:e"))
  expect_identical(out$block, c(1L, 1L, 1L, 0L))
  expect_identical(out$base[1:3], rep("m", 3L))
  expect_identical(out$category[1:3], c("a:b", "z", "c:d:e"))
  ## Without the recorded labels the shared part up to a colon is the trait.
  expect_identical(blocks(tn, tmb)[c("block", "base")], out[c("block", "base")])
  ## A colon in the trait name, and one contrast only.
  one <- list(multinom_K_per_trait = 1L, trait_id = 0L, multinom_group_id = 0L)
  expect_identical(blocks("a:m:b:c", one, c("x", "b:c"))$base, "a:m")
  ## No group id: cut at the last colon, as before.
  expect_identical(blocks(c("m:a", "m:b", "g"), list(multinom_K_per_trait = c(2L, 2L, 0L)))$block,
                   c(1L, 1L, 0L))
})

test_that("a colon in a category label changes names only", {
  skip_on_cran()
  withr::local_options(gllvmTMB.quiet_grammar_notes = TRUE, lifecycle_verbosity = "quiet")
  quiet <- function(expr) suppressWarnings(suppressMessages(expr))
  set.seed(4)
  n <- 150L
  u <- stats::rnorm(n)
  eta <- cbind(0, 0.9 * u, -0.7 * u) + matrix(-log(-log(stats::runif(3L * n))), n)
  w <- data.frame(
    unit = factor(seq_len(n)),
    m = factor(c("x", "y", "z")[max.col(eta)], levels = c("x", "y", "z")),
    g = cut(u + stats::rnorm(n), c(-Inf, -0.6, 0.6, Inf), labels = c("lo", "mid", "hi"))
  )
  results <- function(categories) {
    levels(w$m) <- categories
    fit <- quiet(gllvmTMB(
      traits(m, g) ~ 1 + latent(1 | unit, d = 1, unique = FALSE),
      data = w, unit = "unit",
      family = list(m = multinomial(), g = ordinal_probit()),
      control = gllvmTMBcontrol(n_init = 1L, se = FALSE)
    ))
    check <- quiet(as.data.frame(check_gllvmTMB(fit, laplace_accuracy = FALSE)))
    list(
      Sigma = unname(quiet(extract_Sigma(fit, level = "unit", part = "total",
                                         link_residual = "auto"))$Sigma),
      Omega = unname(quiet(extract_Omega(fit, link_residual = "auto"))$Omega),
      cross = quiet(extract_cross_correlations(
        fit, link_residual = "none", method = "bootstrap", nsim = 3L, seed = 1L)),
      check = check[grepl("multinom", check$component), ],
      response = quiet(predict(fit, type = "response")),
      link = quiet(predict(fit, type = "link"))
    )
  }
  plain <- results(c("x", "y", "z"))
  expect_gt(plain$Sigma[1L, 2L], 0)
  expect_true(all(is.finite(plain$cross$multiple_r_lower)))
  for (categories in list(c("x", "a:b", "z"), c("x", "a:b", "a:c"))) {
    colon <- results(categories)
    same <- c("Sigma", "Omega", "cross", "check")
    expect_identical(colon[same], plain[same])
    for (type in c("response", "link")) {
      relabelled <- plain[[type]]
      relabelled$category <- categories[match(relabelled$category, c("x", "y", "z"))]
      expect_identical(colon[[type]], relabelled)
    }
  }

  ## Every trait multinomial.
  levels(w$m) <- c("x", "a:b", "z")
  w$m2 <- rev(w$m)
  fit <- quiet(gllvmTMB(traits(m, m2) ~ 1, data = w, unit = "unit", family = multinomial(),
                        control = gllvmTMBcontrol(n_init = 1L, se = FALSE)))
  p <- quiet(predict(fit, type = "response"))
  expect_setequal(p$trait, c("m", "m2"))
  expect_setequal(p$category, levels(w$m))
})
