test_that("mixed Bernoulli ranks retain one trial and train on measured outcomes", {
  set.seed(2612)
  groups <- 24L
  unit <- rep(seq_len(groups), each = 6L)
  labels <- as.character(seq_len(groups))
  kernel <- 0.65^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(kernel) <- rep(list(labels), 2L)
  phy <- t(chol(kernel)) %*% matrix(rnorm(4L * groups, sd = 0.75), groups)
  tip <- matrix(rnorm(4L * groups, sd = 0.50), groups)
  eta <- phy[unit, ] + tip[unit, ]
  n <- length(unit)
  data <- data.frame(
    species = factor(labels[unit], levels = labels),
    continuous = eta[, 1L] + rnorm(n, sd = 0.6),
    count = rpois(n, exp(0.5 + eta[, 2L])),
    positive = rexp(n, rate = exp(-eta[, 3L])),
    binary = rbinom(n, 1L, plogis(eta[, 4L]))
  )
  data$positive[1L] <- data$count[2L] <- data$binary[3L] <- NA_real_
  folds <- ifelse(unit <= 12L, 1L, 2L)
  family <- list(continuous = gaussian(), count = poisson(),
                 positive = exponential(), binary = binomial())
  model <- traits(continuous, count, positive, binary) ~ 1 +
    phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(input, criterion, families = family, ...) suppressMessages(select_lv(
    model, input, unit = "species", cluster = "species", family = families,
    ranks = list(phy = 0L, tip = 0L), criterion = criterion,
    control = gllvmTMBcontrol(se = FALSE), ...
  ))

  wrong_link <- family
  wrong_link$binary <- binomial(link = "probit")
  expect_error(run(data, "bic", wrong_link), "Bernoulli.*logit")
  expect_error(run(transform(data, binary = replace(binary, 4L, 2)), "bic"),
               "Bernoulli.*zero or one")

  ic <- run(data, "bic")
  expect_true(ic$complete, info = paste(ic$table$message, collapse = "; "))
  expect_equal(ic$table$nobs, 573L)
  expect_equal(ic$table$npar, 13L)
  tmb <- ic$selected_fit$tmb_data
  binary <- tmb$is_y_observed == 1L & tmb$family_id_vec == 1L
  expect_equal(sum(binary), n - 1L)
  expect_true(all(tmb$n_trials[binary] == 1L))
  expect_true(all(tmb$link_id_vec[binary] == 0L))

  cv <- run(data, "blocked_cv", folds = folds)
  expect_true(cv$complete, info = paste(cv$folds$message, collapse = "; "))
  expect_equal(cv$folds$n_train, c(288L, 285L))
  expect_equal(cv$folds$n_held, c(285L, 288L))
  expect_equal(cv$table$blocked_cv, -sum(cv$folds$log_score))

  incomplete <- data
  incomplete$binary[folds == 2L & !is.na(data$binary)] <- 0L
  failed <- run(incomplete, "blocked_cv", folds = folds)
  expect_false(failed$complete)
  expect_null(failed$selected_fit)
  expect_match(failed$folds$message[failed$folds$fold == 1L], "Bernoulli.*both outcomes")
})
