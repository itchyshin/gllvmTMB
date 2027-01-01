test_that("replicated Gaussian animal BIC estimates residual SD in each rank fit", {
  fixture <- function(name) {
    system.file("extdata", paste0("animal-replicated-", name), package = "gllvmTMB")
  }
  data <- read.csv(fixture("Y-observations.csv"), header = FALSE, col.names = letters[1:4])
  data$site <- readLines(fixture("observation-groups.txt"))
  labels <- readLines(fixture("labels.txt"))
  A <- as.matrix(read.csv(fixture("A-ordered.csv"), header = FALSE))
  dimnames(A) <- list(labels, labels)
  ordering <- c(seq(2, 16, 2), seq(1, 16, 2))
  A <- A[ordering, ordering]
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  f <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = "auto", unique = TRUE)
  auto <- gllvmTMB(f, data, control = control, silent = TRUE)
  explicit <- select_lv(f, data, ranks = list(animal = 0:1, tip = 0:1), criterion = "bic",
                        control = control, silent = TRUE)
  expect_true(auto$select_lv$complete)
  expect_equal(auto$select_lv$table, explicit$table)
  expect_equal(explicit$selected_ranks, list(animal = 0L, tip = 0L))
  expect_equal(explicit$table$nobs, rep(128, 4))
  expect_equal(explicit$table$npar, c(13, 17, 17, 21))
  numeric_fits <- list(
    traits(a, b, c, d) ~ 1 + animal_indep(0 + trait | site, A = A) + indep(0 + trait | site),
    traits(a, b, c, d) ~ 1 + animal_indep(0 + trait | site, A = A) +
      latent(0 + trait | site, d = 1, unique = TRUE),
    traits(a, b, c, d) ~ 1 + animal_latent(0 + trait | site, A = A, d = 1, unique = TRUE) +
      indep(0 + trait | site),
    traits(a, b, c, d) ~ 1 + animal_latent(0 + trait | site, A = A, d = 1, unique = TRUE) +
      latent(0 + trait | site, d = 1, unique = TRUE)
  )
  for (i in seq_along(numeric_fits)) {
    fit <- gllvmTMB(numeric_fits[[i]], data, unit = "site", cluster = "site",
                  control = control, silent = TRUE)
    expect_equal(as.numeric(logLik(fit)), explicit$table$loglik[i], tolerance = 1e-7)
    expect_equal(BIC(fit), explicit$table$bic[i], tolerance = 1e-7)
    residual_sd <- exp(fit$opt$par[names(fit$opt$par) == "log_sigma_eps"])
    expect_length(residual_sd, 1L)
    expect_true(is.finite(residual_sd) && residual_sd > 0)
    expect_identical(fit$tmb_data$site_id, fit$tmb_data$species_id)
    expect_true(all(fit$tmb_data$is_y_observed == 1L))
    if (i == 1L) {
      for (level in c("phy", "unit")) {
        covariance <- function(model) extract_Sigma(model, level = level, link_residual = "none")$Sigma
        expect_equal(covariance(fit), covariance(auto), tolerance = 1e-7)
        expect_equal(covariance(fit), covariance(explicit$selected_fit), tolerance = 1e-7)
      }
    }
  }

  singleton <- data[!duplicated(data$site), ]
  expect_error(gllvmTMB(f, singleton), "without within-unit replication")
  partial <- data
  partial$a[1] <- NA_real_
  expect_error(gllvmTMB(f, partial), "complete responses")
  bad_groups <- data
  bad_groups$site[1] <- "unknown"
  expect_error(gllvmTMB(f, bad_groups), "labels covering")
  A <- diag(length(labels))
  dimnames(A) <- list(labels, labels)
  expect_error(gllvmTMB(f, data), "proportional animal and ordinary")

  first <- which(data$site == labels[1L])[1L]
  second <- which(data$site == labels[2L])[1L]
  unbalanced <- data[c(rep(first, 4L), second), ]
  A <- matrix(c(1, 1.1e-10, 1.1e-10, 1), nrow = 2L,
              dimnames = list(labels[1:2], labels[1:2]))
  expect_error(gllvmTMB(f, unbalanced), "proportional animal and ordinary")
})
