test_that("structured mixed rank comparisons can omit a Gaussian response", {
  set.seed(2815)
  groups <- 24L
  unit <- rep(seq_len(groups), each = 6L)
  labels <- as.character(seq_len(groups))
  kernel <- 0.65^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(kernel) <- list(labels, labels)
  p <- 5L
  predictor <- (t(chol(kernel)) %*% matrix(rnorm(p * groups, sd = 0.75), groups) +
    matrix(rnorm(p * groups, sd = 0.5), groups))[unit, ]
  n <- length(unit)
  values <- list(
    poisson = matrix(rpois(n * p, exp(0.5 + predictor)), n),
    exponential = matrix(rexp(n * p, exp(-predictor)), n),
    bernoulli = matrix(rbinom(n * p, 1L, plogis(predictor)), n)
  )
  families <- list(poisson = poisson(), exponential = exponential(), bernoulli = binomial())
  compositions <- list(
    c("exponential", "exponential", "poisson", "poisson", "exponential"),
    c("bernoulli", "bernoulli", "poisson", "poisson", "bernoulli"),
    c("exponential", "exponential", "bernoulli", "bernoulli", "exponential"),
    c("exponential", "bernoulli", "poisson", "exponential", "bernoulli")
  )
  model <- traits(t1, t2, t3, t4, t5) ~ 1 +
    phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  folds <- ifelse(unit <= groups / 2L, 1L, 2L)
  for (composition in compositions) {
    layout <- paste(composition, collapse = ", ")
    y <- vapply(seq_along(composition), function(i) values[[composition[i]]][, i], numeric(n))
    y[1L, 3L] <- y[n, 5L] <- NA_real_
    colnames(y) <- paste0("t", seq_len(p))
    data <- data.frame(species = factor(labels[unit], levels = labels), y)
    family <- setNames(unname(families[composition]), colnames(y))
    run <- function(criterion, ...) suppressMessages(select_lv(
      model, data, unit = "species", cluster = "species", family = family,
      ranks = list(phy = 0L, tip = 0L), criterion = criterion,
      control = gllvmTMBcontrol(se = FALSE), ...
    ))
    ic <- run("bic")
    expect_true(ic$complete, info = paste(layout, ic$table$message))
    expect_equal(ic$table$nobs, 718L)
    expect_equal(ic$table$npar, 15L)
    expect_false("log_sigma_eps" %in% names(ic$selected_fit$opt$par))
    cv <- run("blocked_cv", folds = folds)
    expect_true(cv$complete, info = paste(layout, cv$folds$message, collapse = " | "))
    expect_equal(cv$folds$n_train, rep(359L, 2L))
    expect_equal(cv$folds$n_held, rep(359L, 2L))
    expect_true(all(is.finite(cv$folds$log_score)))
    expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))
  }
})
