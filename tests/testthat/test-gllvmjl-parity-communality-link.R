## Cross-engine parity: per-trait communality, link residuals, and unit-level
## total covariance and correlation.
##
## The fixtures (tests/testthat/fixtures/gllvmjl-parity/, see README.md there)
## store GLLVModels.jl reference quantities and Laplace log-likelihoods from
## a pinned commit, generated with Julia 1.12.6. Julia is not needed to run
## these tests. The ext_extract_communality row in GLLVModels.jl PR #1649
## covers Gaussian fits only.
##
## Model: y ~ 0 + trait + latent(0 + trait | site, d = K, unique = FALSE).
## All R fits use unique = FALSE, not the latent() default of unique = TRUE.
## With no trait-specific Psi, the default link_residual = "auto" gives
## c2_t = (Lambda Lambda^T)_tt / ((Lambda Lambda^T)_tt + v_t).
## The link residual v_t is pi^2/3 for logit binomial, log(1 + 1/mu_t) for
## Poisson, trigamma(shape_t) for Gamma(log), and
## trigamma(mu_t phi_t) + trigamma((1 - mu_t) phi_t) for Beta(logit),
## where mu_t is the trait's mean fitted mean; 1 for ordinal probit and
## pi^2/3 for ordinal logit; sigma_t^2 df / (df - 2) for Student-t with
## fixed df = 4 and per-trait scale sigma_t. Without v_t, c2_t must be 1.
##
## The pinned Julia commit has no communality(fit, Y) or
## link_residual(fit, Y) method for GammaGroupedFit or BetaGroupedFit.
## For these fits, the reference values are assembled from the public scalar
## link_residual(family, link, mu_t, dispersion_t) and the fitted Lambda
## (see gen-reference-communality-link.jl). StudentTFit has
## link_residual(fit, Y) but no communality, sigma_y_site or correlation
## method there; its rows are assembled from link_residual(fit, Y) and Lambda.
## Ordinal fits use the native Julia methods.
##
## Compare v_t from the internal helper and from the difference in the
## public total covariance diagonals with and without the link residual.
## Compare the full total covariance Lambda Lambda^T + diag(v) and its
## correlation matrix from extract_Sigma, plus the unordered trait pairs
## from extract_correlations.
##
## Use the scorecard's elementwise band: 1e-6 + rtol * max(|R|, |Julia|),
## with rtol = 1e-4 for communality, link residuals, covariance, correlation,
## and dispersion (Gamma shape, Beta precision, Student-t scale), and 1e-6 for log-likelihood.
##
## Left out on purpose: binomial K = 2 (Julia stops unconverged at a
## Heywood solution; same skip as in test-gllvmjl-parity-fixtures.R,
## GLLVModels.jl #498) and nbinom2 (the NB2 size runs to the Poisson boundary
## on some traits and the engines disagree on logLik; gllvmTMB #1710).

gllvmjl_communality_link_commit <- "dc132ec95c90a1172dda90e2f7ba25c885698898"
gllvmjl_communality_link_dir <- test_path("fixtures", "gllvmjl-parity")

gllvmjl_communality_link_cases <- list(
  poisson_K1 = list(file = "data-poisson.csv", family = "poisson", K = 1L),
  poisson_K2 = list(file = "data-poisson.csv", family = "poisson", K = 2L),
  binomial_K1 = list(file = "data-binomial.csv", family = "binomial", K = 1L),
  gamma_K1 = list(file = "data-cl-gamma.csv", family = "gamma", K = 1L),
  beta_K1 = list(file = "data-cl-beta.csv", family = "beta", K = 1L),
  ordinal_probit_K1 = list(
    file = "data-cl-ordinal_probit.csv", family = "ordinal_probit", K = 1L
  ),
  ordinal_logit_K1 = list(
    file = "data-cl-ordinal_logit.csv", family = "ordinal_logit", K = 1L
  ),
  student_K1 = list(file = "data-cl-student.csv", family = "student", K = 1L)
)

gllvmjl_communality_link_fit <- function(spec) {
  d <- read.csv(file.path(gllvmjl_communality_link_dir, spec$file))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  form <- as.formula(sprintf(
    "y ~ 0 + trait + latent(0 + trait | site, d = %d, unique = FALSE)", spec$K
  ))
  family <- switch(
    spec$family,
    poisson = poisson(),
    binomial = binomial(),
    gamma = Gamma(link = "log"),
    beta = Beta(),
    ordinal_probit = ordinal_probit(),
    ordinal_logit = ordinal_logit(),
    student = student(df = 4)
  )
  # Same tightened nlminb setting as the scorecard's fam_ordinal_logit row:
  # the default rel.tol stops short on this flat likelihood.
  control <- if (spec$family == "ordinal_logit") {
    gllvmTMBcontrol(n_init = 1L, optArgs = list(control = list(
      rel.tol = 1e-14, eval.max = 2000, iter.max = 2000
    )))
  } else {
    gllvmTMBcontrol()
  }
  suppressMessages(suppressWarnings(gllvmTMB(
    form, data = d, trait = "trait", unit = "site", family = family,
    control = control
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

gllvmjl_communality_link_reference_matrix <- function(ref, quantity, traits) {
  rows <- ref[ref$quantity == quantity, ]
  rows <- rows[order(rows$j, rows$i), ]
  idx <- seq_along(traits)
  n <- length(traits)

  expect_length(rows$value, n * n)
  expect_identical(rows$i, rep(idx, times = n))
  expect_identical(rows$j, rep(idx, each = n))
  matrix(rows$value, nrow = n, ncol = n, dimnames = list(traits, traits))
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

  ref <- read.csv(file.path(
    gllvmjl_communality_link_dir, "reference-communality-link.csv"
  ))
  for (case in cases) {
    spec <- gllvmjl_communality_link_cases[[case]]
    row <- meta[meta$case == case, ]
    expect_identical(nrow(row), 1L)
    expect_identical(row$family, spec$family)
    expect_identical(as.integer(row$K), spec$K)
    ll <- ref$value[ref$case == case & ref$quantity == "loglik"]
    expect_length(ll, 1L)
    expect_identical(row$loglik, ll)
  }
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
      ref <- ref[ref$case == case, ]

      fit <- gllvmjl_communality_link_fit(spec)
      expect_identical(fit$opt$convergence, 0L)

      ll_jl <- ref$value[
        ref$quantity == "loglik" & ref$i == 0L & ref$j == 0L
      ]
      expect_length(ll_jl, 1L)
      gllvmjl_communality_link_expect_close(
        as.numeric(logLik(fit)), ll_jl, rtol = 1e-6, quantity = "logLik"
      )

      traits <- paste0("t", seq_len(5L))
      disp_jl <- ref[ref$quantity == "dispersion", ]
      if (spec$family %in% c("gamma", "beta", "student")) {
        disp_r <- switch(
          spec$family,
          gamma = fit$report$phi_gamma,
          beta = fit$report$phi_beta,
          student = fit$report$sigma_student
        )
        disp_jl <- disp_jl[order(disp_jl$i), ]
        expect_length(disp_r, length(traits))
        expect_identical(disp_jl$i, seq_along(traits))
        expect_identical(disp_jl$j, rep(0L, length(traits)))
        for (i in seq_along(traits)) {
          gllvmjl_communality_link_expect_close(
            disp_r[i], disp_jl$value[i], rtol = 1e-4,
            quantity = sprintf("dispersion for %s", traits[i])
          )
        }
      } else {
        expect_length(disp_jl$value, 0L)
      }

      c2_none <- suppressMessages(extract_communality(
        fit, level = "unit", link_residual = "none"
      ))
      expect_identical(unname(c2_none), rep(1, length(traits)))

      c2 <- suppressMessages(extract_communality(fit, level = "unit"))
      expect_identical(sort(names(c2), na.last = TRUE), traits)

      c2_jl <- ref[ref$quantity == "communality" & ref$j == 0L, ]
      c2_jl <- c2_jl[order(c2_jl$i), ]
      expect_identical(c2_jl$i, seq_along(traits))
      for (i in seq_along(traits)) {
        gllvmjl_communality_link_expect_close(
          c2[[traits[i]]], c2_jl$value[i], rtol = 1e-4,
          quantity = sprintf("communality for %s", traits[i])
        )
      }

      sigma_jl <- gllvmjl_communality_link_reference_matrix(
        ref, "Sigma_total", traits
      )
      correlation_jl <- gllvmjl_communality_link_reference_matrix(
        ref, "correlation", traits
      )
      unit_total <- suppressMessages(extract_Sigma(
        fit, level = "unit", part = "total"
      ))
      unit_total_none <- suppressMessages(extract_Sigma(
        fit, level = "unit", part = "total", link_residual = "none"
      ))
      expect_identical(dimnames(unit_total$Sigma), dimnames(sigma_jl))
      expect_identical(dimnames(unit_total_none$Sigma), dimnames(sigma_jl))
      shared_auto <- unit_total$Sigma
      shared_none <- unit_total_none$Sigma
      diag(shared_auto) <- 0
      diag(shared_none) <- 0
      # The link residual is diagonal: switching it off leaves the
      # off-diagonal (shared) covariance unchanged.
      expect_identical(shared_auto, shared_none)
      expect_identical(dim(unit_total$R), dim(correlation_jl))

      residual <- gllvmTMB:::link_residual_per_trait(fit)
      expect_identical(sort(names(residual), na.last = TRUE), traits)
      residual_public <- diag(unit_total$Sigma) - diag(unit_total_none$Sigma)

      residual_jl <- ref[ref$quantity == "link_residual" & ref$j == 0L, ]
      residual_jl <- residual_jl[order(residual_jl$i), ]
      expect_identical(residual_jl$i, seq_along(traits))
      for (i in seq_along(traits)) {
        gllvmjl_communality_link_expect_close(
          residual[[traits[i]]], residual_jl$value[i], rtol = 1e-4,
          quantity = sprintf("internal link residual for %s", traits[i])
        )
        gllvmjl_communality_link_expect_close(
          residual_public[i], residual_jl$value[i], rtol = 1e-4,
          quantity = sprintf("public link residual for %s", traits[i])
        )

        for (j in seq_along(traits)) {
          gllvmjl_communality_link_expect_close(
            unit_total$Sigma[i, j], sigma_jl[i, j], rtol = 1e-4,
            quantity = sprintf("Sigma_total[%s, %s]", traits[i], traits[j])
          )
          gllvmjl_communality_link_expect_close(
            unit_total$R[i, j], correlation_jl[i, j], rtol = 1e-4,
            quantity = sprintf("correlation[%s, %s]", traits[i], traits[j])
          )
        }
      }

      correlations <- suppressMessages(extract_correlations(
        fit, tier = "unit", link_residual = "auto"
      ))
      expect_s3_class(correlations, "data.frame")
      expect_true(all(
        c("tier", "trait_i", "trait_j", "correlation") %in% names(correlations)
      ))
      expect_identical(unique(as.character(correlations$tier)), "unit")

      pair_i <- match(correlations$trait_i, traits)
      pair_j <- match(correlations$trait_j, traits)
      expected_pairs <- which(upper.tri(correlation_jl), arr.ind = TRUE)
      expect_identical(
        sort(paste(pmin(pair_i, pair_j), pmax(pair_i, pair_j), sep = ":")),
        sort(paste(expected_pairs[, 1L], expected_pairs[, 2L], sep = ":"))
      )
      for (k in seq_len(nrow(correlations))) {
        gllvmjl_communality_link_expect_close(
          correlations$correlation[k], correlation_jl[pair_i[k], pair_j[k]],
          rtol = 1e-4,
          quantity = sprintf(
            "extract_correlations for %s and %s",
            correlations$trait_i[k], correlations$trait_j[k]
          )
        )
      }
    })
  })
}
