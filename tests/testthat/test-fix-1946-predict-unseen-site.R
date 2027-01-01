## #1946: all-unseen unit (site) levels must not claim rr_B/diag_B were re-added,
## must warn that those rows are population-level, and must echo the user's site
## labels in the returned data frame.

test_that("all-unseen site levels: truthful message, echoed site, FE-only preds (#1946)", {
  set.seed(1126L)
  sim <- simulate_unit_trait(
    n_units = 20L, n_obs_per_unit = 1L, n_traits = 2L,
    Lambda_B = matrix(c(0.7, 0.4), ncol = 1L),
    psi_B = c(0.2, 0.2), seed = 1126L
  )
  dat <- sim$data
  colnames(dat)[colnames(dat) == "unit"] <- "site"
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1L),
    data = dat,
    family = gaussian(),
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE, laplace_auto_refit = FALSE),
    silent = TRUE
  )))
  newdata <- data.frame(
    site = c("NEW1", "NEW2"),
    trait = c("trait_1", "trait_2"),
    stringsAsFactors = FALSE
  )
  msgs <- paste(
    capture_messages(predict(fit, newdata = newdata, type = "link")),
    collapse = " "
  )
  expect_false(grepl("re-added", msgs, fixed = TRUE))
  expect_true(grepl("unseen", msgs, ignore.case = TRUE))
  expect_true(grepl("population-level", msgs, fixed = TRUE))

  pred <- suppressMessages(predict(fit, newdata = newdata, type = "link"))
  pred_fx <- predict(fit, newdata = newdata, type = "link", re_form = ~0)
  expect_equal(as.character(pred$site), c("NEW1", "NEW2"))
  expect_equal(pred$est, pred_fx$est)
})

test_that("a mix of seen and unseen sites keeps labels and counts the unseen rows (#1946)", {
  set.seed(1126L)
  sim <- simulate_unit_trait(
    n_units = 20L, n_obs_per_unit = 1L, n_traits = 2L,
    Lambda_B = matrix(c(0.7, 0.4), ncol = 1L),
    psi_B = c(0.2, 0.2), seed = 1126L
  )
  dat <- sim$data
  colnames(dat)[colnames(dat) == "unit"] <- "site"
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(0 + trait | site, d = 1L),
    data = dat,
    family = gaussian(),
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE, laplace_auto_refit = FALSE),
    silent = TRUE
  )))
  seen <- as.character(dat$site[1:2])
  newdata <- data.frame(
    site = c(seen[1], "NEW1", "NEW2"),
    trait = c("trait_1", "trait_2", "trait_1"),
    stringsAsFactors = FALSE
  )
  msg_of <- function(nd) {
    gsub("\\s+", " ", paste(
      capture_messages(predict(fit, newdata = nd, type = "link")),
      collapse = " "
    ))
  }
  expect_match(
    msg_of(newdata),
    "2 rows have an unseen site level and get population-level",
    fixed = TRUE
  )
  expect_match(msg_of(newdata), "re-added", fixed = TRUE)
  expect_match(
    msg_of(newdata[1:2, ]),
    "1 row has an unseen site level and gets population-level",
    fixed = TRUE
  )

  with_na <- newdata
  with_na$site[3] <- NA
  expect_match(
    msg_of(with_na),
    "2 rows have an unseen or missing site level and get population-level",
    fixed = TRUE
  )
  expect_match(
    msg_of(with_na[c(1, 3), ]),
    "1 row has a missing site level and gets population-level",
    fixed = TRUE
  )

  pred <- suppressMessages(predict(fit, newdata = newdata, type = "link"))
  pred_fx <- predict(fit, newdata = newdata, type = "link", re_form = ~0)
  expect_equal(as.character(pred$site), newdata$site)
  expect_equal(pred$est[2:3], pred_fx$est[2:3])
  train <- predict(fit)
  i <- which(train$site == seen[1] & train$trait == "trait_1")
  expect_equal(pred$est[1], train$est[i[1]])
})

test_that("unseen units on a random-slope fit are not reported as an omitted tier (#1946)", {
  set.seed(1947L)
  dat <- expand.grid(
    trait = factor(paste0("t", 1:3)), rep = 1:3, site = factor(paste0("s", 1:15))
  )
  dat$x <- stats::rnorm(45L)[as.integer(interaction(dat$rep, dat$site))]
  b <- matrix(stats::rnorm(30L, sd = 0.7), nrow = 2L)
  s <- as.integer(dat$site)
  dat$value <- as.integer(dat$trait) * (b[1L, s] + b[2L, s] * dat$x) / 2 +
    stats::rnorm(nrow(dat), sd = 0.3)
  fit <- suppressMessages(suppressWarnings(gllvmTMB(
    value ~ 0 + trait + latent(1 + x | site, d = 1L),
    data = dat, unit = "site",
    control = gllvmTMBcontrol(n_init = 1L, se = FALSE),
    silent = TRUE
  )))
  newdata <- data.frame(site = "NEW1", trait = c("t1", "t2"), x = 0.5)
  expect_no_warning(
    msgs <- capture_messages(pred <- predict(fit, newdata = newdata))
  )
  expect_match(paste(msgs, collapse = " "), "unseen", fixed = TRUE)
  expect_equal(pred$est, predict(fit, newdata = newdata, re_form = ~0)$est)
  ## Missing unit values are reported too, not skipped in silence.
  newdata_na <- data.frame(site = NA_character_, trait = c("t1", "t2"), x = 0.5)
  expect_no_warning(
    msgs_na <- capture_messages(pred_na <- predict(fit, newdata = newdata_na))
  )
  expect_match(
    gsub("\\s+", " ", paste(msgs_na, collapse = " ")),
    "2 rows have a missing site level and get population-level",
    fixed = TRUE
  )
  expect_equal(
    pred_na$est, predict(fit, newdata = newdata_na, re_form = ~0)$est
  )
  ## Without the slope covariate the tiers are still named as omitted.
  expect_warning(
    suppressMessages(predict(fit, newdata = newdata[c("site", "trait")])),
    "rr_B_slope",
    class = "gllvmTMB_predict_newdata_re_dropped"
  )
})
