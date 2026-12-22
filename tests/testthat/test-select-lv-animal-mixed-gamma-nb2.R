test_that("animal Gaussian–Gamma–NB2 BIC preserves masked cells and numeric scores", {
  asset <- function(suffix) {
    system.file("extdata", paste0("structured-rank-mixed-gaussian", suffix),
                package = "gllvmTMB")
  }
  data <- read.csv(asset("-gamma-nb2.csv"))
  A <- as.matrix(read.csv(asset("-nb2-kernel.csv"), header = FALSE))
  groups <- seq_len(nrow(A))
  dimnames(A) <- list(groups, groups)
  data$group <- factor(data$group, levels = groups)
  permutation <- rev(groups)
  A <- A[permutation, permutation]
  f <- traits(measurement, count_a, amount) ~ 1 +
    animal_latent(0 + trait | group, A = A, unique = TRUE, d = "auto") +
    latent(0 + trait | group, unique = TRUE, d = "auto")
  family <- list(measurement = gaussian(), count_a = nbinom2(), amount = Gamma(link = "log"))
  ranks <- list(animal = 0:1, tip = 0:1)
  control <- gllvmTMBcontrol(se = FALSE)
  missing <- miss_control(response = "include")
  set.seed(5062)
  auto <- gllvmTMB(f, data, family = family, control = control, missing = missing, silent = TRUE)
  set.seed(5062)
  explicit <- select_lv(f, data, family = family, ranks = ranks, criterion = "bic",
                        control = control, missing = missing, silent = TRUE)
  expect_true(explicit$complete, info = paste(explicit$table$message, collapse = " "))
  expect_identical(auto$select_lv$table, explicit$table)
  expect_equal(explicit$table$nobs, rep(468, 4))
  expect_equal(explicit$table$npar, c(12, 15, 15, 18))
  # Independent fixed numeric fits under the same native optimizer settings.
  expect_equal(explicit$table$loglik, c(-989.193895690657, -970.402105414157,
                                      -974.659266228768, -967.321078711484),
               tolerance = 1e-7)
  expect_equal(explicit$selected_ranks, list(animal = 0L, tip = 1L))
  expect_equal(sum(auto$tmb_data$is_y_observed == 0L), 12)
  expect_identical(auto$tmb_data$site_id, auto$tmb_data$species_id)
  expect_named(.lv_mixed_nb2_sizes(auto), "count_a")
  expect_named(.gllvmTMB_gamma_shapes(auto), "amount")
  expect_true(all(.gllvmTMB_gamma_shapes(auto) > 0))
  exponential_family <- family
  exponential_family$amount <- exponential()
  expect_error(select_lv(f, data, family = exponential_family, ranks = ranks,
                         criterion = "bic", missing = missing), "Mixed NB2|Gaussian–Gamma–NB2 BIC")
  expect_equal(sum(names(auto$opt$par) == "log_sigma_eps"), 1)
  split_folds <- data$fold
  split_folds[1L] <- max(split_folds) + 1L
  expect_error(select_lv(f, data, family = family, ranks = ranks, criterion = "blocked_cv",
                         folds = split_folds, missing = missing), "unit group to the same fold")
  expect_error(select_lv(f, data, family = family, ranks = ranks, criterion = "aic",
                         missing = missing), "Gaussian")
  no_replicates <- data
  observed <- which(!is.na(no_replicates$measurement))
  no_replicates$measurement[observed[duplicated(no_replicates$group[observed])]] <- NA_real_
  expect_error(select_lv(f, no_replicates, family = family, ranks = ranks, criterion = "bic",
                         missing = missing), "repeated observed responses")
})
