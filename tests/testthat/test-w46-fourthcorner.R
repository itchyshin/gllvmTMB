## #1245. The single-trait parity fixture cannot catch a transpose of C.
## GLLVModels.jl 75a7a9e132395b1a364545b2f24b740650a7e099, Julia 1.12.6.
## Regenerate from tests/testthat/fixtures/gllvmjl-parity in Julia:
## include("gen-fourthcorner.jl")
## TR = hcat(TR, [2., 0., -1., 0., 2.], [1., -2., 0., 2., -1.])
## g = fit_fourthcorner_gllvm(Y; family=Poisson(), Xenv, TR, K=1)
## ci = confint_fourthcorner(g, Y, Xenv, TR; parm="C", level=0.9)
## @show g.converged g.loglik g.C g.Λ ci fitted(g,Y,Xenv,TR)[:,3]

.fc_data <- function() {
  d <- read.csv(test_path("fixtures", "gllvmjl-parity", "data-xcov-poisson.csv"))
  d$site <- factor(d$site)
  d$trait <- factor(d$trait)
  d$size <- c(-1, -0.5, 0, 0.5, 1)[d$trait]
  d$height <- c(2, 0, -1, 0, 2)[d$trait]
  d$seed <- c(1, -2, 0, 2, -1)[d$trait]
  d
}

test_that("fourth-corner C, Wald intervals and fitted means agree with Julia", {
  skip_on_cran()
  d <- .fc_data()
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + x2:height + size:x1 + seed:x2 + height:x1 + x2:size +
      x1:seed + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = poisson()
  ))
  expect_equal(fit$opt$convergence, 0)
  expect_true(fit$sd_report$pdHess)
  expect_lt(abs(as.numeric(logLik(fit)) + 901.1272270295729), 1e-6)
  env <- c("x1", "x2")
  tr <- c("size", "height", "seed")
  out <- extract_fourthcorner(fit, env, tr, level = 0.9)
  expect_identical(dimnames(out$C), list(env, tr))
  expect_identical(dimnames(out$terms), dimnames(out$C))
  expect_identical(dimnames(out$slopes), list(levels(d$trait), env))
  expect_identical(out$level, 0.9)
  ## Column-major vec(C) runs over environments first, unlike formula order.
  C <- matrix(c(0.256008337408, -0.215905708198, 0.158328853487,
                -0.121745445163, -0.207381810560, 0.108638563586), 2)
  se <- c(0.078889223561, 0.065119359741, 0.036893183711,
          0.030178165977, 0.049287288535, 0.040664451723)
  lo <- c(0.126247111907, -0.323017523253, 0.097644966451,
          -0.171384110924, -0.288452185870, 0.041751492681)
  hi <- c(0.385769562909, -0.108793893144, 0.219012740524,
          -0.072106779401, -0.126311435251, 0.175525634492)
  expect_lt(max(abs(out$C - C)), 1e-5)
  for (nm in c("se", "lower", "upper")) {
    expect_identical(dimnames(out[[nm]]), dimnames(out$C))
  }
  expect_lt(max(abs(out$se - se)), 1e-6)
  expect_lt(max(abs(out$lower - lo)), 1e-5)
  expect_lt(max(abs(out$upper - hi)), 1e-5)
  TR <- as.matrix(d[match(levels(d$trait), d$trait), tr])
  expect_lt(max(abs(out$slopes - TR %*% t(C))), 1e-5)
  lambda <- c(-1.382457061249, 0.313921091191, -1.085987297055,
              -1.122321346203, 0.745223976131)
  shared <- suppressMessages(extract_Sigma(fit, level = "unit", part = "shared"))
  expect_lt(max(abs(shared$Sigma - tcrossprod(lambda))), 1e-4)
  expect_lt(max(abs(fitted(fit)[d$site == "3"] -
    c(3.419839080, 1.516460255, 1.464184778, 2.594373989, 1.165615351))), 1e-4)
})

test_that("masked latent fits recover Julia's interaction on the original scales", {
  skip_on_cran()
  ## Same Julia design as above, with 72 cells omitted:
  ## mask = trues(size(Y)); mask[1:7:end] .= false
  ## g = fit_fourthcorner_gllvm(Y; family=Poisson(), Xenv, TR, K=1, mask)
  ## @show count(mask) g.converged g.loglik g.C g.β
  d <- .fc_data()
  d$y[seq(1, nrow(d), 7)] <- NA
  d$x1 <- 2 * d$x1 + 3
  d$size <- d$size / 2
  fit <- suppressMessages(gllvmTMB(
    y ~ 0 + trait + x2:height + size:x1 + seed:x2 + height:x1 + x2:size +
      x1:seed + latent(0 + trait | site, d = 1, unique = FALSE),
    data = d, trait = "trait", unit = "site", family = poisson(),
    missing = miss_control(response = "include")
  ))
  expect_equal(nobs(fit), 428)
  expect_equal(fit$opt$convergence, 0)
  expect_lt(abs(as.numeric(logLik(fit)) + 786.8353588137514), 1e-6)
  fc <- extract_fourthcorner(fit, c("x1", "x2"), c("size", "height", "seed"))
  C <- matrix(c(0.176991066500, -0.154169598269, 0.118514281656,
                -0.111159157169, -0.183623497154, 0.055553435003), 2)
  beta <- c(0.495321873239, 0.501901161438, -0.175864697875,
            0.526427732527, -0.028462757863)
  expect_lt(max(abs(fc$C * outer(c(2, 1), c(0.5, 1, 1)) - C)), 1e-5)
  ## Shifting x1 changes each intercept by a different amount.
  intercept <- coef(fit)[paste0("trait", rownames(fc$slopes))]
  expect_lt(max(abs(intercept + 3 * fc$slopes[, "x1"] - beta)), 1e-5)
})

test_that("a shuffled incomplete design matches an independent Poisson GLM", {
  d <- .fc_data()
  d$trait <- factor(d$trait, levels = rev(levels(d$trait)))
  d <- d[order(d$height, d$x2), ]
  d$y[1] <- NA
  ## This cell carries no information about the site or the species.
  d$x1[1] <- d$size[1] <- 17
  form <- y ~ 0 + trait + x1 + x1:height + size:x1 + x2:size + height:x2
  # Resolve the curvature at the optimum in both solvers. glm's last working
  # weights can otherwise still differ from the fitted means.
  ctrl <- gllvmTMBcontrol(optArgs = list(control = list(rel.tol = 1e-12)))
  fit <- gllvmTMB(form, data = d, trait = "trait", unit = "site", control = ctrl,
                  family = poisson(), missing = miss_control(response = "include"))
  ref <- glm(form, data = d, family = poisson(), control = glm.control(epsilon = 1e-13))
  expect_true(ref$converged)
  expect_equal(fit$opt$convergence, 0)
  env <- c("x2", "x1")
  tr <- c("size", "height")
  fc <- extract_fourthcorner(fit, env, tr, level = 0.95)
  terms <- c("size:x2", "x1:size", "height:x2", "x1:height")
  expect_identical(as.vector(fc$terms), terms)
  expect_equal(as.vector(fc$C), unname(coef(ref)[terms]), tolerance = 1e-5)
  expect_equal(fc$vcov, vcov(ref)[terms, terms], tolerance = 1e-5)
  expect_identical(fc$vcov, vcov(fit)[terms, terms])
  ## The species-specific interaction excludes the separate x1 main effect.
  keep <- !is.na(d$y)
  X <- model.matrix(ref)[, terms]
  interaction <- rowSums(as.matrix(d[keep, env]) * fc$slopes[d$trait[keep], ])
  expect_equal(interaction, drop(X %*% as.vector(fc$C)), ignore_attr = TRUE)
  expect_identical(rownames(fc$slopes), levels(d$trait))
  TR <- as.matrix(d[which(keep)[match(levels(d$trait), d$trait[keep])], tr])
  A <- kronecker(TR, diag(2))
  expected <- matrix(sqrt(diag(A %*% vcov(ref)[terms, terms] %*% t(A))), 5, byrow = TRUE)
  expect_equal(unname(fc$slope_se), expected, tolerance = 1e-5)
  expect_equal(fc$slope_lower, fc$slopes - qnorm(.975) * fc$slope_se)
  expect_equal(fc$slope_upper, fc$slopes + qnorm(.975) * fc$slope_se)
  one <- extract_fourthcorner(fit, "x1", "size", level = 0.95)
  expect_identical(dim(one$C), c(1L, 1L))
  expect_identical(dim(one$vcov), c(1L, 1L))
  expect_identical(dim(one$slopes), c(5L, 1L))
  expect_identical(one$se[1, 1], fc$se["x1", "size"])
})

test_that("points do not require a Wald fit and uncertainty respects fit guards", {
  d <- .fc_data()
  fit <- gllvmTMB(y ~ 0 + trait + size:x1, data = d, trait = "trait",
                  unit = "site", control = gllvmTMBcontrol(se = FALSE))
  point <- extract_fourthcorner(fit, "x1", "size")
  expect_identical(point$C[1, 1], unname(coef(fit)["size:x1"]))
  expect_null(point$se)
  expect_null(point$vcov)
  interval <- function(f) extract_fourthcorner(f, "x1", "size", level = 0.9)
  expect_error(interval(fit), class = "gllvmTMB_confint_no_sdreport")
  fit <- standard_errors(fit)
  expect_identical(interval(fit)$C, point$C)
  bad <- fit
  bad$sd_report$pdHess <- FALSE
  expect_error(suppressWarnings(interval(bad)), "covariance")
  bad <- fit
  bad$fixed_effect_priors <- list()
  expect_error(interval(bad), class = "gllvmTMB_fixed_prior_inference_unsupported")
  bad <- fit
  bad$opt$convergence <- 1L
  expect_error(interval(bad), "converge")
  bad <- fit
  bad$fit_health$convergence_status <- "boundary"
  expect_error(interval(bad), "converge")
  bad <- fit
  bad$aghq$ridge_tau <- 2
  expect_error(interval(bad), "penalty")
  w <- rep(1, nrow(d))
  w[1] <- 0
  d$size[1] <- 10
  expect_warning(
    weighted <- gllvmTMB(y ~ 0 + trait + size:x1, data = d, trait = "trait",
                         unit = "site", weights = w),
    "Non-unit likelihood weights"
  )
  expect_true(is.finite(extract_fourthcorner(weighted, "x1", "size")$C[1, 1]))
  expect_error(interval(weighted), class = "gllvmTMB_weighted_inference_unsupported")
})

test_that("large integer products use the same precision as the model matrix", {
  d <- .fc_data()
  d$x1 <- as.integer(50000 * d$x1)
  d$size <- as.integer(50000 * d$size)
  # Pin the coefficient so the large scale cannot affect optimisation.
  fit <- gllvmTMB(y ~ 0 + trait + x1:size, data = d, trait = "trait",
                  unit = "site", Xcoef_fixed = c("x1:size" = 0))
  expect_gt(max(abs(fit$X_fix[, "x1:size"])), .Machine$integer.max)
  fc <- extract_fourthcorner(fit, c(site = "x1"), c(species = "size"))
  expect_identical(fc$C["x1", "size"], 0)
  expect_true(all(fc$slopes == 0))
  expect_error(extract_fourthcorner(fit, "x1", "size", level = .9),
               "covariance|converged")
})

test_that("fourth-corner extraction refuses an ambiguous or incomplete design", {
  d <- .fc_data()
  fit <- gllvmTMB(y ~ 0 + trait + x1:size + x1:height + height:x2,
                  data = d, trait = "trait", unit = "site")
  fc <- function(x = "x1", tr = "size", level = NULL, f = fit) {
    extract_fourthcorner(f, x, tr, level)
  }
  expect_error(fc(f = NULL), "gllvmTMB")
  for (bad in list(NULL, 1, "", NA_character_, c("x1", "x1"), matrix("x1"))) {
    expect_error(fc(bad), "environment")
    expect_error(fc(tr = bad), "traits")
  }
  for (bad in list(TRUE, "0.9", NA_real_, NaN, Inf, -0.1, 0, 1, c(.8, .9))) {
    expect_error(fc(level = bad), "level")
  }
  expect_error(fc("x1", "x1"), "distinct")
  expect_error(fc("absent"), "absent")
  expect_error(fc("site"), "numeric")
  expect_error(fc(c("x1", "x2"), c("size", "height")), "x2:size")
  bad <- fit
  bad$data$height[1] <- 99
  expect_error(fc(tr = "height", f = bad), "constant")
  bad <- fit
  bad$data$x1[1] <- 99
  expect_error(fc(f = bad), "constant")
  bad <- fit
  bad$X_fix_names[1] <- "size:x1"
  expect_error(fc(f = bad), "exactly one")
})
