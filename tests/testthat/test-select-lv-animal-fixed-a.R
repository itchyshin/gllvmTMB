test_that("fixed A animal Gaussian BIC uses the same numeric models", {
  file <- function(name) system.file("extdata", paste0("animal-fixed-a-", name), package = "gllvmTMB")
  data <- read.csv(file("Y-sites.csv"), header = FALSE)
  names(data) <- letters[1:4]
  data$site <- readLines(file("labels.txt"))
  A <- as.matrix(read.csv(file("A-ordered.csv"), header = FALSE))
  dimnames(A) <- list(data$site, data$site)
  control <- gllvmTMBcontrol(se = FALSE, aghq = FALSE, n_init = 1L)
  f <- traits(a, b, c, d) ~ 1 + animal_latent(0 + trait | site, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = "auto", unique = TRUE)
  auto <- gllvmTMB(f, data, known_sigma_eps = .38, control = control, silent = TRUE)
  direct <- select_lv(f, data, ranks = list(animal = 0:1, tip = 0:1), criterion = "bic",
                      known_sigma_eps = .38, control = control, silent = TRUE)
  expect_true(auto$select_lv$complete)
  expect_equal(auto$select_lv$table, direct$table)
  expect_equal(direct$table$nobs, rep(144, 4))
  expect_equal(direct$table$npar, c(12, 16, 16, 20))
  expect_equal(direct$table$loglik, c(-205.080864035293, -197.171088401125,
                                    -199.228888140612, -193.422417039281), tolerance = 1e-7)
  expect_equal(direct$selected_ranks, list(animal = 0L, tip = 0L))
  zero <- gllvmTMB(traits(a, b, c, d) ~ 1 + animal_indep(0 + trait | site, A = A) +
                    indep(0 + trait | site), data, unit = "site", cluster = "site",
                  known_sigma_eps = .38, control = control, silent = TRUE)
  expect_equal(as.numeric(logLik(auto)), as.numeric(logLik(zero)), tolerance = 1e-7)
  for (level in c("phy", "unit")) {
    covariance <- function(fit) extract_Sigma(fit, level = level, link_residual = "none")$Sigma
    expect_equal(dim(covariance(auto)), c(4L, 4L))
    expect_equal(covariance(auto), covariance(direct$selected_fit))
    expect_equal(covariance(auto), covariance(zero), tolerance = 1e-7)
  }

  animal_auto <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = fixed_rank, unique = TRUE)
  fixed_rank <- 1L
  expect_error(select_lv(animal_auto, data, ranks = list(animal = 0:1, tip = 0:1),
                         criterion = "bic", known_sigma_eps = .38), "numeric ranks stay fixed")
  skeleton <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = 1, unique = TRUE) +
    latent(0 + trait | site, d = 1, unique = TRUE)
  skeleton_fit <- select_lv(skeleton, data, ranks = list(animal = 0:1, tip = 0:1),
                            criterion = "bic", known_sigma_eps = .38, control = control, silent = TRUE)
  expect_equal(skeleton_fit$table, direct$table)
  evaluations <- 0L
  fixed_A <- function() {
    evaluations <<- evaluations + 1L
    if (evaluations > 1L) stop("Relatedness evaluated more than once.")
    A
  }
  ordinary_auto <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = fixed_A(), d = fixed_rank, unique = TRUE) +
    latent(0 + trait | site, d = "auto", unique = TRUE)
  for (fixed_rank in 0:1) {
    for (searched in c("animal", "tip")) {
      held <- if (searched == "animal") "tip" else "animal"
      template <- if (searched == "animal") animal_auto else ordinary_auto
      evaluations <- 0L
      fit <- gllvmTMB(template, data, known_sigma_eps = .38, control = control, silent = TRUE)
      tab <- fit$select_lv$table
      cols <- c(searched, "status", "loglik", "npar", "nobs", "bic")
      expected <- direct$table[direct$table[[held]] == fixed_rank, cols]
      rownames(expected) <- NULL
      expect_equal(tab[, cols], expected)
      expect_false(held %in% names(tab))
      expect_equal(names(fit$select_lv$selected_ranks), searched)
      if (searched == "tip") expect_equal(evaluations, 1L)
    }
  }

  permutation <- rev(seq_len(nrow(A)))
  permutation2 <- c(permutation[-1L], permutation[1L])
  A <- A[permutation, permutation2]
  permuted <- select_lv(f, data, ranks = list(animal = 0:1, tip = 0:1),
                        criterion = "bic", known_sigma_eps = .38, control = control, silent = TRUE)
  expect_equal(permuted$table, direct$table)
  expect_equal(permuted$selected_ranks, direct$selected_ranks)

  expect_error(select_lv(f, data, ranks = list(animal = 1), criterion = "aic",
                        known_sigma_eps = .38), "Gaussian BIC")
  data$x <- seq_len(nrow(data))
  extra_fixed <- traits(a, b, c, d) ~ x +
    animal_latent(0 + trait | site, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = 1, unique = TRUE)
  expect_error(gllvmTMB(extra_fixed, data, known_sigma_eps = .38), "trait intercepts")
  common <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = 1, unique = TRUE, common = TRUE)
  expect_error(gllvmTMB(common, data, known_sigma_eps = .38), "common = FALSE", fixed = TRUE)
  overfull <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = 2, unique = TRUE)
  expect_error(gllvmTMB(overfull, data, known_sigma_eps = .38), "more free coordinates")
  informed <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = 1, unique = TRUE, lv = ~ x)
  expect_error(gllvmTMB(informed, data, known_sigma_eps = .38), "Gaussian BIC")
  no_unique <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = 1) + latent(0 + trait | site, d = 1)
  expect_error(select_lv(no_unique, data, ranks = list(animal = 0), criterion = "bic",
                        known_sigma_eps = .38), "Rank zero requires")
  held_no_unique <- traits(a, b, c, d) ~ 1 +
    animal_latent(0 + trait | site, A = A, d = 0) +
    latent(0 + trait | site, d = "auto", unique = TRUE)
  expect_error(gllvmTMB(held_no_unique, data, known_sigma_eps = .38), "Rank zero requires")

  rownames(A)[1] <- "unknown"
  expect_error(gllvmTMB(f, data, known_sigma_eps = .38), "labels covering")
  rownames(A)[1] <- data$site[permutation[1L]]
  colnames(A)[1] <- colnames(A)[2]
  expect_error(gllvmTMB(f, data, known_sigma_eps = .38), "unique row and column labels")

  n <- nrow(data)
  labels <- list(data$site, data$site)
  A <- 2 * diag(n)
  dimnames(A) <- labels
  expect_error(gllvmTMB(f, data, known_sigma_eps = .38), "proportional animal and ordinary")

  A <- (1 - 1e-11) * diag(n) + 1e-11
  dimnames(A) <- labels
  expect_error(gllvmTMB(f, data, known_sigma_eps = .38), "proportional animal and ordinary")
  A <- (1 - 1e-10) * diag(n) + 1e-10
  dimnames(A) <- labels
  # Reaching rank-grid validation confirms the kernel passed the guard
  # without requiring stable optimization near this weakly identified boundary.
  expect_error(select_lv(f, data, ranks = list(animal = -1, tip = 0),
                         criterion = "bic", known_sigma_eps = .38), "Invalid candidate rank")
})
