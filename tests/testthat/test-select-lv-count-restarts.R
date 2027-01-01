test_that("count restarts reject conflicting flags and unsupported selection", {
  expect_error(select_lv(NULL, NULL, count_restarts = TRUE, nb1_restarts = TRUE), "only one")
  expect_error(gllvmTMB(NULL, NULL, count_restarts = TRUE, nb1_restarts = TRUE), "only one")
  expect_error(select_lv(NULL, NULL, count_restarts = NA), "TRUE or FALSE")
  expect_error(select_lv(NULL, NULL, count_restarts = TRUE),
               "^count_restarts requires candidate ranks")
  expect_error(gllvmTMB(traits(x, y) ~ latent(group), data.frame(group = "a", x = 1, y = 2),
                        unit = "group", count_restarts = TRUE),
               "^count_restarts requires candidate ranks")
  expect_error(select_lv(traits(x, y) ~ latent(group), data.frame(group = "a"),
                         unit = "group", ranks = list(tip = 0:1),
                         count_restarts = TRUE, criterion = "blocked_cv"),
               "requires log-link NB1 or ZINB2")
})

test_that("shared count PCA reports an undersupported training group", {
  small <- matrix(c(1, 4, 2, 2), ncol = 2)
  expect_match(.lv_count_pca(small, c("a", "b"))$message, "three training groups")
  sparse <- matrix(c(1, NA, 3, 4, 5, 6), ncol = 2)
  expect_match(.lv_count_pca(sparse, c("a", "b", "c"))$message, "Empty training group")
})

test_that("ZINB2 restarts require both native tiers and all expected parameter blocks", {
  blocks <- c("b_fix", "logit_zi", "log_phi_nbinom2", "theta_rr_phy",
              "log_sd_phy_diag", "theta_diag_B")
  fit <- list(opt = list(par = setNames(rep(0, 12L), rep(blocks, each = 2L))),
              tmb_data = list(d_phy = 1L), use = list(indep_B = TRUE))
  expected <- list(traits = c("x", "y"))
  expect_no_error(.lv_check_zinb2_restart_layout(fit, expected))
  fit$use$indep_B <- FALSE
  expect_error(.lv_check_zinb2_restart_layout(fit, expected), "ranks or parameter layout")
  fit$use$indep_B <- TRUE
  fit$opt$par <- fit$opt$par[names(fit$opt$par) != "theta_diag_B"]
  expect_error(.lv_check_zinb2_restart_layout(fit, expected), "ranks or parameter layout")
})

test_that("ZINB2 admission requires repeated groups and two trait-specific diagonals", {
  labels <- letters[1:4]
  K <- .5^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  data <- data.frame(group = rep(labels, each = 2L),
                     t1 = c(0, 2, NA, 1, 0, 1, 2, 0),
                     t2 = c(1, 0, 1, 0, 0, 2, 0, 1), t3 = c(2, 0, 1, 0, 0, 1, 0, 2))
  good <- traits(t1,t2,t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  bad_phy <- traits(t1,t2,t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = FALSE) +
    latent(0 + trait | group, unique = TRUE)
  bad_tip <- traits(t1,t2,t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = FALSE)
  common_tip <- traits(t1,t2,t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE, common = TRUE)
  check <- function(formula, data, ranks = list(phy = 0:1, tip = 0:1)) select_lv(
    formula, data, unit = "group", cluster = "group", family = zi_nbinom2(),
    criterion = "blocked_cv", ranks = ranks,
    folds = match(data$group, labels), count_restarts = TRUE
  )
  expect_error(check(good, data[c(1L, 3L, 5L, 7L), ]), "masked repeated.*trait-specific")
  expect_error(check(bad_phy, data, list(phy = 1, tip = 1)), "masked repeated.*trait-specific")
  expect_error(check(bad_tip, data, list(phy = 1, tip = 1)), "masked repeated.*trait-specific")
  expect_error(check(common_tip, data), "masked repeated.*trait-specific")
})

test_that("count restart bounds describe the number of attempts", {
  ctl <- function(limit) gllvmTMBcontrol(optArgs = list(control = list(iter.max = limit, eval.max = limit)))
  expect_error(.lv_nb1_restart_budget(ctl(2L), 3L), "at least three")
  expect_equal(.lv_nb1_restart_budget(ctl(3L), 3L), list(iter.max = 1L, eval.max = 1L))
  expect_error(.lv_nb1_restart_budget(ctl(3L)), "at least four")
})

test_that("count restart budgets reject malformed optimizer lists", {
  ctl <- gllvmTMBcontrol()
  baseline <- .lv_nb1_restart_budget(ctl, 3L)
  for (args in list(list(), list(control = list()))) {
    ctl$optArgs <- args
    expect_identical(.lv_nb1_restart_budget(ctl, 3L), baseline)
  }
  ctl$optArgs <- list(list(iter.max = 9L))
  expect_error(.lv_nb1_restart_budget(ctl, 3L), "one named control list")
  ctl$optArgs <- list(control = list(9L))
  expect_error(.lv_nb1_restart_budget(ctl, 3L), "uniquely named limits")
  ctl$optArgs <- list(control = list(iter.max = 9L, iter.max = 12L))
  expect_error(.lv_nb1_restart_budget(ctl, 3L), "uniquely named limits")
  ctl$optArgs <- list(control = list(), control = list())
  expect_error(.lv_nb1_restart_budget(ctl, 3L), "one named control list")
  ctl$optArgs <- list(control = NULL)
  expect_error(.lv_nb1_restart_budget(ctl, 3L), "uniquely named limits")
})

test_that("uneven ZINB2 replication reaches the ordinary whole-group fold check", {
  labels <- letters[1:4]
  K <- .5^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(K) <- list(labels, labels)
  data <- data.frame(group = factor(c("a", "a", "b", "c", "d"), levels = c(labels, "unused")),
                     t1 = c(NA, 1, 0, 1, 0), t2 = c(1, 0, 0, 1, 0), t3 = c(0, 1, 1, 0, 0))
  explicit <- traits(t1,t2,t3) ~ 1 + phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  implicit <- traits(t1,t2,t3) ~ phylo_latent(0 + trait | group, vcv = K, unique = TRUE) +
    latent(0 + trait | group, unique = TRUE)
  check <- function(model) select_lv(
    model, data, family = zi_nbinom2(), unit = "group", cluster = "group",
    criterion = "blocked_cv", ranks = list(phy = 0:1, tip = 0:1),
    folds = c(1L, 2L, 1L, 2L, 2L), count_restarts = TRUE
  )
  expect_error(check(explicit), "Assign every row of a unit group to the same fold")
  expect_error(check(implicit), "require trait intercepts.*explicit")
})

test_that("count restarts name both kinds of term when the automatic grid is too wide", {
  data <- data.frame(group = c("a", "a", "b", "b"), t1 = c(1, NA, 1, 2), t2 = 2L,
                     t3 = 3L, t4 = 4L, t5 = 5L)
  K <- diag(2L)
  dimnames(K) <- list(c("a", "b"), c("a", "b"))
  model <- traits(t1,t2,t3,t4,t5) ~ 1 +
    phylo_latent(0 + trait | group, vcv = K, d = "auto", unique = TRUE) +
    latent(0 + trait | group, d = "auto", unique = TRUE)
  expect_error(gllvmTMB(model, data, unit = "group", family = zi_nbinom2(), count_restarts = TRUE,
                        rank_criterion = "blocked_cv", rank_folds = c(1L,1L,2L,2L)),
               "automatic rank grid includes a rank above one. With count_restarts.*zero-inflated NB2")
})
