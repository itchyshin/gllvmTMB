test_that("COM-Poisson blocked routing audits unsupported folds through the normal entry points", {
  d <- data.frame(site = rep(letters[1:4], each = 2),
                  y1 = c(1L, 2L, 3L, 1L, NA, NA, NA, NA),
                  y2 = c(NA, NA, NA, NA, 1L, 2L, 2L, 4L),
                  y3 = rep(c(2L, 1L), 4))
  fold <- rep(1:2, each = 4)
  labels <- unique(d$site)
  K <- 0.4 ^ abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  I <- diag(length(labels))
  dimnames(I) <- dimnames(K)
  form <- traits(y1, y2, y3) ~ 1 +
    kernel_latent(site, K = K, unique = TRUE, name = "phy") +
    kernel_latent(site, K = I, unique = TRUE, name = "tip")
  ranks <- list(phy = 0L, tip = 0L)
  family <- COMPoisson()

  expect_error(select_lv(form, d, unit = "site", family = family, ranks = ranks,
                         criterion = "blocked_cv", folds = fold, site_groups = d$site),
               "site_groups requires crossed kernels", fixed = TRUE)
  expect_error(gllvmTMB(form, d, unit = "site", family = family, rank_candidates = ranks,
                        rank_criterion = "blocked_cv", rank_folds = fold, site_groups = d$site),
               "site_groups requires crossed kernels", fixed = TRUE)

  rejected <- select_lv(form, d, unit = "site", family = family, ranks = ranks,
                        criterion = "blocked_cv", folds = fold)
  expect_false(rejected$complete)
  expect_null(rejected$selected_fit)
  expect_equal(rejected$folds$n_train, c(8, 8))
  expect_equal(rejected$folds$n_held, c(8, 8))
  expect_true(all(is.na(rejected$folds$log_score)))
  expect_match(rejected$folds$message[1L], "retain every training trait")

  shortcut <- tryCatch(gllvmTMB(form, d, family = family, unit = "site",
                               rank_candidates = ranks, rank_criterion = "blocked_cv",
                               rank_folds = fold),
                       gllvmTMB_rank_selection_no_fit = identity)
  expect_s3_class(shortcut, "gllvmTMB_rank_selection_no_fit")
  expect_identical(shortcut$rank_selection$table, rejected$table)
  expect_identical(shortcut$rank_selection$folds, rejected$folds)

  expect_error(select_lv(form, d, unit = "site", family = family, ranks = ranks,
                         criterion = "bic"), "currently requires blocked CV")
  expect_error(gllvmTMB(form, d, family = family, unit = "site"),
               "named blocked rank selection route")
  expect_error(gllvmTMB(form, d, family = list(y1 = family, y2 = stats::poisson()),
                        unit = "site", rank_candidates = ranks, rank_criterion = "blocked_cv",
                        rank_folds = fold), "single.*COMPoisson")

  expect_error(select_lv(form, d, unit = "site", family = family, ranks = ranks,
                         criterion = "blocked_cv", folds = rep(1:2, 4)),
               "same fold")
  expect_error(select_lv(form, d, "ignored", unit = "site", family = family, ranks = ranks,
                         criterion = "blocked_cv", folds = fold), "default fitting")

  fixed <- traits(y1, y2) ~ 1 +
    kernel_latent(site, K = K, unique = TRUE, name = "phy") +
    kernel_latent(site, K = I, d = 1L, unique = TRUE, name = "tip")
  expect_error(select_lv(fixed, d, unit = "site", family = family, ranks = list(phy = 0L),
                         criterion = "blocked_cv", folds = fold), "more free coordinates")
})

test_that("COM-Poisson fitted summaries expose log rates and measured observations", {
  fit <- structure(list(loglik = -14, nobs = 19L, traits = c("a", "b", "c"),
                        parameters = c(intercept_1 = -0.4, intercept_2 = 0, intercept_3 = 0.7,
                                       variance_left_1 = 0)),
                   class = "gllvmTMB_compoisson_rank_fit")
  expect_identical(nobs(fit), 19L)
  expect_equal(coef(fit), c(a = -0.4, b = 0, c = 0.7))
  expect_equal(as.numeric(logLik(fit)), -14)
  expect_true(is.na(attr(logLik(fit), "df")))
})
