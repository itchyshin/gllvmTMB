test_that("mixed ranks admit each Gaussian-containing supported family subset", {
  set.seed(2715)
  groups <- 24L
  unit <- rep(seq_len(groups), each = 6L)
  labels <- as.character(seq_len(groups))
  kernel <- 0.65^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(kernel) <- rep(list(labels), 2L)
  predictor <- (t(chol(kernel)) %*% matrix(rnorm(5L * groups, sd = 0.75), groups) +
                  matrix(rnorm(5L * groups, sd = 0.50), groups))[unit, ]
  n <- length(unit)
  normal <- predictor[, 1:2] + matrix(rnorm(2L * n, sd = 0.6), n)
  amounts <- matrix(rexp(3L * n, rate = as.vector(exp(-predictor[, 3:5]))), n)
  counts <- matrix(rpois(3L * n, lambda = as.vector(exp(0.5 + predictor[, 3:5]))), n)
  binary <- matrix(rbinom(3L * n, 1L, as.vector(plogis(predictor[, 3:5]))), n)
  values <- list(poisson = counts, exponential = amounts, bernoulli = binary)
  families <- list(poisson = poisson(), exponential = exponential(), bernoulli = binomial())
  compositions <- list(
    rep("exponential", 3L), rep("bernoulli", 3L),
    c("poisson", "bernoulli", "bernoulli"), c("exponential", "exponential", "bernoulli")
  )
  model <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- ifelse(unit <= 12L, 1L, 2L)
  for (composition in compositions) {
    layout <- paste(composition, collapse = ", ")
    non_gaussian <- vapply(seq_along(composition), function(i) values[[composition[i]]][, i], numeric(n))
    y <- cbind(normal, non_gaussian)
    y[1L, 3L] <- y[3L, 5L] <- NA_real_
    colnames(y) <- paste0("t", seq_len(ncol(y)))
    data <- data.frame(species = factor(labels[unit], levels = labels), y)
    family <- setNames(c(list(gaussian(), gaussian()), unname(families[composition])), colnames(y))
    run <- function(criterion, ...) suppressMessages(select_lv(
      model, data, unit = "species", cluster = "species", family = family,
      ranks = list(phy = 0L, tip = 0L), criterion = criterion,
      control = gllvmTMBcontrol(se = FALSE), ...
    ))
    ic <- run("bic")
    expect_true(ic$complete, info = paste(layout, ic$table$message))
    expect_equal(ic$table$nobs, 718L)
    expect_equal(ic$table$npar, 16L)
    expect_no_warning(cv <- run("blocked_cv", folds = folds), message = "runaway trait loading")
    expect_true(cv$complete, info = paste(layout, cv$folds$message, collapse = "; "))
    expect_equal(cv$folds$n_train, c(360L, 358L))
    expect_equal(cv$folds$n_held, c(358L, 360L))
    expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))
  }
})

test_that("the mixed rank-zero Bernoulli screen checks only binary link-scale SDs", {
  covariance <- diag(c(400, 0.25))
  dimnames(covariance) <- list(c("continuous", "binary"), c("continuous", "binary"))
  fit <- list(tmb_data = list(Ainv_phy_rr = diag(2)))
  testthat::local_mocked_bindings(
    extract_Sigma = function(...) list(Sigma = covariance),
    .package = "gllvmTMB"
  )
  expect_null(.lv_binomial_diagonal_sd_diagnostic(fit, "binary"))
  covariance["binary", "binary"] <- 32
  expect_match(.lv_binomial_diagonal_sd_diagnostic(fit, "binary"), "link-scale SD reached 8")
})
