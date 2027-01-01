test_that("the Exponential family fixes shape after native warm starts", {
  expect_true(exists("exponential", mode = "function"))
  if (!exists("exponential", mode = "function")) return(invisible(NULL))

  set.seed(2401)
  groups <- 20L
  ids <- as.character(seq_len(groups))
  unit <- rep(seq_len(groups), each = 6L)
  kernel <- 0.65^abs(outer(seq_len(groups), seq_len(groups), "-"))
  dimnames(kernel) <- rep(list(ids), 2L)
  phy <- t(chol(kernel)) %*% matrix(rnorm(groups * 3L, sd = 0.8), groups)
  tip <- matrix(rnorm(groups * 3L, sd = 0.6), groups)
  response <- matrix(rexp(length(unit) * 3L), ncol = 3L) * exp(phy[unit, ] + tip[unit, ])
  colnames(response) <- c("t1", "t2", "t3")
  data <- data.frame(species = factor(ids[unit], levels = ids), response)
  data$t1[1L] <- data$t3[2L] <- NA_real_
  f <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  select <- function(family, control = gllvmTMBcontrol(se = FALSE)) suppressMessages(select_lv(
    f, data, unit = "species", cluster = "species", ranks = list(phy = 0L, tip = 0L),
    criterion = "bic", family = family, control = control
  ))
  gamma <- select(Gamma(link = "log"))
  expect_true(gamma$complete, info = paste(gamma$table$message, collapse = "; "))
  expect_equal(sum(names(gamma$selected_fit$opt$par) == "log_phi_gamma"), 3L)

  family <- exponential()
  chosen <- select(family, gllvmTMBcontrol(se = FALSE, start_from = gamma$selected_fit,
                                         init_strategy = "single_trait_warmup"))
  expect_true(chosen$complete, info = paste(chosen$table$message, collapse = "; "))
  fit <- chosen$selected_fit
  expect_equal(chosen$table$nobs, length(response) - 2L)
  expect_equal(chosen$table$npar, gamma$table$npar - 3L)
  expect_equal(chosen$table$bic, -2 * chosen$table$loglik + log(chosen$table$nobs) * chosen$table$npar)
  expect_identical(as.numeric(fit$report$phi_gamma), rep(1, 3L))
  expect_true(all(is.na(fit$tmb_map$log_phi_gamma)))
  expect_false("log_phi_gamma" %in% names(fit$opt$par))

  shortcut <- suppressMessages(gllvmTMB(
    f, data, unit = "species", cluster = "species", family = family,
    rank_candidates = list(phy = 0L, tip = 0L), rank_criterion = "bic",
    control = gllvmTMBcontrol(se = FALSE, start_from = gamma$selected_fit,
                             init_strategy = "single_trait_warmup")
  ))
  expect_identical(shortcut$select_lv$table, chosen$table)
  expect_identical(shortcut$opt$par, fit$opt$par)
})

test_that("the Exponential fitter rejects unsupported response values and engines", {
  expect_true(exists("exponential", mode = "function"))
  if (!exists("exponential", mode = "function")) return(invisible(NULL))

  family <- exponential()
  f <- traits(t1, t2, t3) ~ 1 + latent(0 + trait | species, unique = TRUE)
  data <- data.frame(species = letters[1:3], t1 = c(1, 0, 3), t2 = 2:4, t3 = 3:5)
  expect_error(select_lv(f, data, unit = "species", ranks = list(tip = 0L),
                         family = family, criterion = "bic"),
               "Exponential responses must be finite and strictly positive")
  expect_error(gllvmTMB(f, data, unit = "species", family = family, engine = "julia"),
               "Exponential.*native TMB maximum likelihood")
})
