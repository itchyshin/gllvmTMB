test_that("mixed Gaussian, Poisson and Exponential ranks count free and measured coordinates", {
  set.seed(2512)
  groups <- 24L
  labels <- as.character(seq_len(groups))
  unit <- rep(seq_len(groups), each = 6L)
  kernel <- 0.65^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(kernel) <- rep(list(labels), 2L)
  phy <- t(chol(kernel)) %*% matrix(rnorm(groups * 3L, sd = 0.75), groups)
  tip <- matrix(rnorm(groups * 3L, sd = 0.5), groups)
  predictor <- phy[unit, ] + tip[unit, ]
  data <- data.frame(
    species = factor(labels[unit], levels = labels),
    continuous = predictor[, 1L] + rnorm(length(unit), sd = 0.6),
    count = rpois(length(unit), exp(0.5 + predictor[, 2L])),
    positive = rexp(length(unit), rate = exp(-predictor[, 3L]))
  )
  folds <- ifelse(unit <= 12L, 1L, 2L)
  data$positive[1L] <- data$count[2L] <- NA_real_
  family <- list(continuous = gaussian(), count = poisson(), positive = exponential())
  f <- traits(continuous, count, positive) ~ 1 +
    phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(input, criterion, ...) suppressMessages(select_lv(
    f, input, unit = "species", cluster = "species", family = family,
    ranks = list(phy = 0L, tip = 0L), criterion = criterion,
    control = gllvmTMBcontrol(se = FALSE), ...
  ))
  expect_error(run(transform(data, positive = replace(positive, 3L, 0)), "bic"),
               "Exponential.*finite.*positive")
  ic <- run(data, "bic")
  expect_true(ic$complete, info = paste(ic$table$message, collapse = "; "))
  expect_equal(ic$table$nobs, 430L)
  expect_equal(ic$table$npar, 10L)
  fit <- ic$selected_fit
  expect_equal(sum(names(fit$opt$par) == "log_sigma_eps"), 1L)
  expect_false("log_phi_gamma" %in% names(fit$opt$par))
  expect_equal(unname(.gllvmTMB_gamma_shapes(fit)), 1)

  cv <- run(data, "blocked_cv", folds = folds)
  expect_true(cv$complete, info = paste(cv$folds$message, collapse = "; "))
  expect_equal(cv$folds$n_train, c(216L, 214L))
  expect_equal(cv$folds$n_held, c(214L, 216L))
  expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))
})
