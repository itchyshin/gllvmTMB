## #1367: the fit-time runaway-loading warning went silent on the second and
## later runaway fits of an R session.
##
## Cause (reproduced on Totoro 2026-10-04, gllvmTMB 0.8.0.9000 @ 8010cfd4c): the
## warning used ONE session-wide `.frequency = "once"` id. On vegan::sipoo,
## three binomial fits run in one session -- probit d = 2, probit d = 1 (loading
## column norm 3.6e4), logit d = 2 -- emitted 1, 0, 0 fit-time warnings, while
## check_gllvmTMB() flagged all three. Each fit alone, in a fresh session, warns.
##
## Synthetic diagnostic inputs exercise the same rank and link combinations
## at ordinary prevalence, without shipping observations from the report.
.synthetic_runaway_fit <- function(rank, link_id) {
  traits <- c("a", "b", "c")
  trait_id <- rep(0:2, each = 8L)
  tl <- factor(traits[trait_id + 1L], levels = traits)
  y <- rep(0:1, 12L)
  L <- matrix(1, nrow = length(traits), ncol = rank)
  L[3L, rank] <- 80
  dimnames(L) <- list(traits, paste0("LV", seq_len(ncol(L))))
  fit <- list(
    fit_health = list(
      convergence = 0L, message = "converged", max_gradient = 0.3,
      sdreport_ok = TRUE, sdreport_error = NA_character_, pd_hessian = TRUE,
      max_fixed_se = 1, boundary_flags = character(0), selected_restart = 1L
    ),
    sd_report = list(pdHess = TRUE, cov.fixed = diag(2)),
    restart_history = data.frame(
      restart = 1L, optimizer = "nlminb", objective = 0,
      convergence = 0L, selected = TRUE
    ),
    report = list(Lambda_B = L, eta = ifelse(y == 1L, 5, -5)),
    tmb_data = list(
      y = y, n_trials = rep(1L, length(y)), is_y_observed = rep(1L, length(y)),
      family_id_vec = rep(1L, length(y)), link_id_vec = rep(link_id, length(y)),
      trait_id = trait_id
    ),
    data = data.frame(trait = tl),
    trait_col = "trait", n_traits = length(traits), use = list(rr_B = TRUE)
  )
  class(fit) <- "gllvmTMB_multi"
  fit
}

.count_runaway <- function(fit) {
  n <- 0L
  withCallingHandlers(
    gllvmTMB:::.gllvmTMB_warn_runaway_loading(fit),
    warning = function(w) {
      if (grepl("runaway trait loading", conditionMessage(w))) n <<- n + 1L
      invokeRestart("muffleWarning")
    }
  )
  n
}

.runaway_fits <- function() {
  list(
    probit_d2 = .synthetic_runaway_fit(2L, 1L),
    probit_d1 = .synthetic_runaway_fit(1L, 1L),
    logit_d2 = .synthetic_runaway_fit(2L, 0L)
  )
}

test_that("check_gllvmTMB() flags all rank and link combinations", {
  for (fit in .runaway_fits()) {
    chk <- check_gllvmTMB(fit)
    expect_equal(
      chk$status[chk$component == "binomial_prevalence_loading"], "WARN"
    )
  }
})

test_that("each distinct runaway fit in one session gets its own fit-time warning", {
  gllvmTMB:::.gllvmTMB_reset_runaway_warnings()
  on.exit(gllvmTMB:::.gllvmTMB_reset_runaway_warnings(), add = TRUE)

  ## The order the reporter ran them in. Before the fix this was 1, 0, 0.
  n <- vapply(.runaway_fits(), .count_runaway, integer(1))
  expect_identical(unname(n), c(1L, 1L, 1L))
})

test_that("a re-fit of the same data and model does not repeat the warning", {
  gllvmTMB:::.gllvmTMB_reset_runaway_warnings()
  on.exit(gllvmTMB:::.gllvmTMB_reset_runaway_warnings(), add = TRUE)

  fit <- .synthetic_runaway_fit(1L, 1L)
  expect_identical(.count_runaway(fit), 1L)
  expect_identical(.count_runaway(fit), 0L)
  ## a different starting point of the same model changes the loadings, not the
  ## data or the model: still quiet
  fit2 <- .synthetic_runaway_fit(1L, 1L)
  fit2$report$Lambda_B <- fit2$report$Lambda_B * 0.5
  expect_identical(.count_runaway(fit2), 0L)
})
