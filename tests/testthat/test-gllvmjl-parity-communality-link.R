## Cross-engine parity: per-trait communality with the link-implicit residual.
##
## The fixtures (tests/testthat/fixtures/gllvmjl-parity/, see README.md there)
## store GLLVModels.jl communality(fit, Y) and Laplace log-likelihoods from a
## pinned commit, generated with Julia 1.12.6. Julia is not needed to run
## these tests. The ext_extract_communality row in GLLVModels.jl PR #1649
## covers Gaussian fits only.
##
## Model: y ~ 0 + trait + latent(0 + trait | site, d = K, unique = FALSE).
## With no trait-specific Psi, the default link_residual = "auto" gives
## c2_t = (Lambda Lambda^T)_tt / ((Lambda Lambda^T)_tt + v_t), where v_t is
## pi^2/3 for logit binomial and log(1 + 1/mu_t) for Poisson, with mu_t the
## trait's mean fitted rate. Without the link residual, c2_t must be 1.
##
## Use the scorecard's elementwise band: 1e-6 + rtol * max(|R|, |Julia|),
## with rtol = 1e-4 for communality and 1e-6 for log-likelihood.
##
## Left out on purpose: binomial K = 2 (Julia stops unconverged at a
## Heywood solution; same skip as in test-gllvmjl-parity-fixtures.R,
## GLLVModels.jl #498) and nbinom2 (the NB2 size runs to the Poisson boundary
## on some traits and the engines disagree on logLik; gllvmTMB #1710).

gllvmjl_communality_link_commit <- "dc132ec95c90a1172dda90e2f7ba25c885698898"
gllvmjl_communality_link_dir <- test_path("fixtures", "gllvmjl-parity")

gllvmjl_communality_link_cases <- list(
  poisson_K1 = list(family = "poisson", K = 1L),
  poisson_K2 = list(family = "poisson", K = 2L),
  binomial_K1 = list(family = "binomial", K = 1L)
)

gllvmjl_communality_link_fit <- function(fam, K) {
  d <- read.csv(file.path(
    gllvmjl_communality_link_dir, sprintf("data-%s.csv", fam)
  ))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  form <- as.formula(sprintf(
    "y ~ 0 + trait + latent(0 + trait | site, d = %d, unique = FALSE)", K
  ))
  family <- switch(fam, poisson = poisson(), binomial = binomial())
  suppressMessages(suppressWarnings(gllvmTMB(
    form, data = d, trait = "trait", unit = "site", family = family
  )))
}

gllvmjl_communality_link_expect_close <- function(a, b, rtol, quantity) {
  expect_length(a, 1L)
  expect_length(b, 1L)
  expect_true(
    all(is.finite(c(a, b))),
    label = sprintf("%s is finite in both engines", quantity)
  )
  expect_lte(
    abs(a - b), 1e-6 + rtol * max(abs(a), abs(b)),
    label = sprintf("absolute R-Julia difference in %s", quantity)
  )
}

test_that("GLLVModels.jl link-communality fixtures record the commit pin", {
  for (file in c("README.md", "gen-reference-communality-link.jl")) {
    lines <- readLines(file.path(gllvmjl_communality_link_dir, file))
    expect_true(
      any(grepl(gllvmjl_communality_link_commit, lines, fixed = TRUE)),
      label = sprintf("%s contains the GLLVModels.jl commit pin", file)
    )
  }
})

test_that("GLLVModels.jl link-communality reference fits all converged", {
  meta <- read.csv(file.path(
    gllvmjl_communality_link_dir, "reference-communality-link-meta.csv"
  ))
  cases <- names(gllvmjl_communality_link_cases)
  expect_identical(sort(meta$case), sort(cases))
  expect_identical(as.logical(meta$converged), rep(TRUE, length(cases)))
})

for (gllvmjl_communality_link_case in names(gllvmjl_communality_link_cases)) {
  local({
    case <- gllvmjl_communality_link_case
    spec <- gllvmjl_communality_link_cases[[case]]
    test_that(sprintf("link communality matches GLLVModels.jl: %s", case), {
      skip_on_cran()
      ref <- read.csv(file.path(
        gllvmjl_communality_link_dir, "reference-communality-link.csv"
      ))
      ref <- ref[ref$case == case & ref$j == 0L, ]

      fit <- gllvmjl_communality_link_fit(spec$family, spec$K)
      expect_identical(fit$opt$convergence, 0L)

      ll_jl <- ref$value[ref$quantity == "loglik" & ref$i == 0L]
      expect_length(ll_jl, 1L)
      gllvmjl_communality_link_expect_close(
        as.numeric(logLik(fit)), ll_jl, rtol = 1e-6, quantity = "logLik"
      )

      traits <- paste0("t", seq_len(5L))
      c2_none <- suppressMessages(extract_communality(
        fit, level = "unit", link_residual = "none"
      ))
      expect_identical(unname(c2_none), rep(1, length(traits)))

      c2 <- suppressMessages(extract_communality(fit, level = "unit"))
      expect_identical(sort(names(c2), na.last = TRUE), traits)

      c2_jl <- ref[ref$quantity == "communality", ]
      c2_jl <- c2_jl[order(c2_jl$i), ]
      expect_identical(c2_jl$i, seq_along(traits))
      for (i in seq_along(traits)) {
        gllvmjl_communality_link_expect_close(
          c2[[traits[i]]], c2_jl$value[i], rtol = 1e-4,
          quantity = sprintf("communality for %s", traits[i])
        )
      }
    })
  })
}
