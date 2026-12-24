# select_lv(ranks = ) says so when candidates were left out of the choice.

provisional_class <- "gllvmTMB_select_lv_provisional"
none_class <- "gllvmTMB_select_lv_none_compared"

ok_row <- function(ranks) list(loglik = -20, npar = 4L, nobs = 12L, converged = TRUE, fit = ranks)

refitted_error <- function() {
  .lv_stop_not_laplace(list(laplace_auto_refit = list(triggered = TRUE)))
}

# Runs one search and returns its result with every warning it signalled.
search_warnings <- function(expr) {
  seen <- list()
  value <- withCallingHandlers(expr, warning = function(w) {
    seen[[length(seen) + 1L]] <<- w
    invokeRestart("muffleWarning")
  })
  text <- vapply(seen, function(w) gsub("\\s+", " ", cli::ansi_strip(conditionMessage(w))), character(1L))
  list(value = value, conditions = seen, text = text)
}

search_grid <- function(grid, candidate) {
  search_warnings(.lv_select_rank_grid(grid, candidate, 12L, 4L, "bic", 1e-8))
}

test_that("a complete rank search does not warn", {
  expect_no_warning(result <- .lv_select_rank_grid(data.frame(tip = 1:3), ok_row, 12L, 4L, "bic", 1e-8))
  expect_true(result$complete)
})

test_that("a provisional rank choice warns once with each reason", {
  run <- search_grid(data.frame(tip = 1:6), function(ranks) {
    row <- ok_row(ranks)
    if (ranks$tip == 3L) stop("injected {failure}")
    if (ranks$tip == 4L) row$converged <- FALSE
    if (ranks$tip == 5L) row$diagnostic <- "Loading screen failed."
    row
  })
  expect_length(run$conditions, 1L)
  expect_s3_class(run$conditions[[1L]], provisional_class)
  expect_match(run$text, "3 of 6 candidates could not be compared", fixed = TRUE)
  expect_match(run$text, "tip = 1, is among the other 3 candidates only", fixed = TRUE)
  expect_match(run$text, "tip = 3: could not be fitted or checked: injected {failure}", fixed = TRUE)
  expect_match(run$text, "tip = 4: the optimizer did not converge", fixed = TRUE)
  expect_match(run$text, "tip = 5: failed a model check: Loading screen failed.", fixed = TRUE)
  expect_match(run$text, "Run `check_gllvmTMB()` on the returned fit before you use it", fixed = TRUE)
  expect_match(run$text, "Where a reason can be fixed, fix it and search again", fixed = TRUE)
  expect_match(run$text, "`fit$select_lv$table`", fixed = TRUE)
  expect_no_match(run$text, "laplace_auto_refit")
  expect_true(run$value$provisional)
})

test_that("a choice with one candidate left says that nothing was compared", {
  run <- search_grid(data.frame(phy = 0:1, tip = 1L), function(ranks) {
    if (ranks$phy == 1L) stop("injected failure")
    ok_row(ranks)
  })
  expect_match(run$text, "phy = 0, tip = 1, is the only candidate left", fixed = TRUE)
  expect_match(run$text, "phy = 1, tip = 1: could not", fixed = TRUE)
})

test_that("a rank search with nothing to compare warns once that nothing was chosen", {
  run <- search_grid(data.frame(tip = 1:2), function(ranks) {
    row <- ok_row(ranks)
    row$nobs <- 11L
    row
  })
  expect_length(run$conditions, 1L)
  expect_s3_class(run$conditions[[1L]], none_class)
  expect_match(run$text, "No rank was chosen", fixed = TRUE)
  expect_match(run$text, "tip = 1; tip = 2: ", fixed = TRUE)
  expect_match(run$text, "number of responses", fixed = TRUE)
  expect_no_match(run$text, "returned fit")
  expect_match(run$text, "Every candidate is listed in the table of the `select_lv()` result", fixed = TRUE)
  expect_match(run$text, "in the rank_selection field of the error", fixed = TRUE)
  expect_null(run$value$selected_fit)
  single <- search_grid(data.frame(tip = 1L), function(ranks) stop("injected failure"))
  expect_match(single$text, "No rank was chosen: the only candidate did not pass", fixed = TRUE)
})

test_that("the warning names the automatic refit and the table keeps its text", {
  original <- "Fit did not return a comparable unpenalized Laplace likelihood."
  run <- search_grid(data.frame(tip = 1:3), function(ranks) {
    if (ranks$tip > 1L) refitted_error()
    ok_row(ranks)
  })
  expect_length(run$conditions, 1L)
  expect_match(run$text, "tip = 2; tip = 3: automatically refitted by quadrature with a loading ridge", fixed = TRUE)
  expect_match(run$text, "laplace_auto_refit = FALSE` is not a fix: it keeps the inaccurate Laplace fit", fixed = TRUE)
  expect_match(run$text, "which with binary responses can then fail the loading check", fixed = TRUE)
  expect_no_match(run$text, "Where a reason can be fixed", fixed = TRUE)
  expect_identical(run$value$table$message, c(NA, original, original))
  expect_named(run$value, c("table", "criterion", "winner", "ties", "complete", "provisional",
                            "selected_fit", "selected_ranks"))

  none <- search_grid(data.frame(tip = 1:3), function(ranks) refitted_error())
  expect_s3_class(none$conditions[[1L]], none_class)
  expect_match(none$text, "automatically refitted", fixed = TRUE)

  # Another fit without a comparable likelihood is not blamed on the refit.
  other <- search_grid(data.frame(tip = 1:2), function(ranks) .lv_stop_not_laplace(list()))
  expect_match(other$text, original, fixed = TRUE)
  expect_no_match(other$text, "refitted")
})

test_that("a long list of left-out candidates is grouped and capped", {
  grid <- expand.grid(phy = 0:9, tip = 1:10)
  run <- search_grid(grid, function(ranks) {
    if (ranks$phy == 0L) return(ok_row(ranks))
    if (ranks$phy < 6L) {
      row <- ok_row(ranks)
      row$diagnostic <- sprintf("Largest loading %.2f is above the limit.", ranks$phy + ranks$tip / 7)
      return(row)
    }
    stop(strrep(paste0(letters[ranks$phy], " problem "), 60L))
  })
  expect_length(run$conditions, 1L)
  expect_match(run$text, "90 of 100 candidates", fixed = TRUE)
  expect_match(run$text, "and 46 more: failed a model check, for example: Largest loading", fixed = TRUE)
  expect_match(run$text, "20 more candidates were left out for other reasons", fixed = TRUE)
  expect_lt(nchar(run$text), 1500L)

  # The refit is never one of the reasons cut from the list.
  run <- search_grid(grid, function(ranks) {
    if (ranks$phy == 9L) refitted_error()
    stop(strrep(paste0(letters[ranks$phy + 1L], " problem "), 60L))
  })
  expect_match(run$text, "and 6 more: automatically refitted", fixed = TRUE)
  expect_match(run$text, "70 more candidates were left out", fixed = TRUE)
})

test_that("rank searches from gllvmTMB() warn once", {
  skip_if_not_installed("tidyr")
  d <- data.frame(site = factor(1:12), y1 = rnorm(12L), y2 = rnorm(12L), y3 = rnorm(12L))
  K <- diag(12L)
  dimnames(K) <- list(levels(d$site), levels(d$site))
  incomplete <- function(n_ok) {
    function(formula, data, ranks, ...) {
      .lv_select_rank_grid(expand.grid(ranks), function(ranks) {
        if (sum(unlist(ranks)) > n_ok) stop("injected failure")
        ok_row(ranks)
      }, 12L, 4L, "bic", 1e-8)
    }
  }
  supplied <- traits(y1, y2, y3) ~ 1 + latent(0 + trait | site, unique = FALSE)
  automatic <- traits(y1, y2, y3) ~ 1 +
    phylo_latent(0 + trait | site, vcv = K, d = "auto", unique = TRUE) +
    latent(0 + trait | site, d = "auto", unique = TRUE)
  with_mocked_bindings({
    for (f in list(supplied, automatic)) {
      args <- list(f, data = d, unit = "site", cluster = "site")
      if (identical(f, supplied)) {
        args <- c(args, list(rank_candidates = list(tip = 1:2), rank_criterion = "bic"))
      }
      run <- search_warnings(do.call(gllvmTMB, args))
      expect_length(run$conditions, 1L)
      expect_s3_class(run$conditions[[1L]], provisional_class)
      expect_true(run$value$select_lv$provisional)
    }
  }, .lv_select_structured = incomplete(1L))
  with_mocked_bindings({
    run <- search_warnings(tryCatch(
      gllvmTMB(supplied, data = d, unit = "site", rank_candidates = list(tip = 1:2),
               rank_criterion = "bic"),
      error = identity
    ))
    expect_length(run$conditions, 1L)
    expect_s3_class(run$conditions[[1L]], none_class)
    expect_s3_class(run$value, "gllvmTMB_rank_selection_no_fit")
  }, .lv_select_structured = incomplete(-1L))
})

test_that("ordinary latent(d = 'auto') keeps its own single warning", {
  skip_if_not_installed("tidyr")
  set.seed(4)
  d <- data.frame(site = factor(1:20), matrix(rnorm(60L), 20L, dimnames = list(NULL, paste0("y", 1:3))))
  real <- gllvmTMB
  # The sweep calls gllvmTMB() for each rank: fail rank 2.
  with_mocked_bindings({
    run <- search_warnings(suppressMessages(real(
      traits(y1, y2, y3) ~ 1 + latent(0 + trait | site, d = "auto", unique = FALSE),
      data = d, unit = "site", control = gllvmTMBcontrol(se = FALSE)
    )))
  }, gllvmTMB = function(formula, ...) {
    if (any(grepl("d = 2", deparse(formula), fixed = TRUE))) stop("injected failure")
    real(formula, ...)
  })
  classes <- lapply(run$conditions, class)
  expect_identical(sum(vapply(classes, function(x) "gllvmTMB_select_lv_some_failed" %in% x, logical(1L))), 1L)
  expect_false(any(c(provisional_class, none_class) %in% unlist(classes)))
})

test_that("a real binary search with a refitted candidate explains the refit", {
  skip_on_cran()
  skip_if_not_installed("tidyr")
  set.seed(3L)
  n <- 50L
  p <- 6L
  loadings <- matrix(rnorm(2L * p), p)
  eta <- tcrossprod(matrix(rnorm(2L * n), n), loadings) + rep(rnorm(p, 0, 0.5), each = n)
  y <- matrix(rbinom(n * p, 1, plogis(eta)), n, dimnames = list(NULL, paste0("t", 1:p)))
  refits <- 0L
  run <- search_warnings(withCallingHandlers(
    select_lv(traits(t1, t2, t3, t4, t5, t6) ~ 1 + latent(0 + trait | site, unique = FALSE),
              data.frame(site = factor(1:n), y), unit = "site", ranks = list(tip = 1:2),
              criterion = "bic", family = binomial(), control = gllvmTMBcontrol(se = FALSE)),
    message = function(m) {
      if (inherits(m, "gllvmTMB_laplace_auto_refit")) refits <<- refits + 1L
      invokeRestart("muffleMessage")
    }
  ))
  skip_if(refits == 0L, "No candidate was refitted by quadrature on this platform.")
  ours <- vapply(run$conditions, inherits, logical(1L), what = c(provisional_class, none_class))
  expect_identical(sum(ours), 1L)
  expect_match(run$text[ours], "automatically refitted", fixed = TRUE)
  # The advice in this warning, to refit without a ridge, would contradict ours.
  expect_false(any(grepl("penalised MAP point", run$text, fixed = TRUE)))
  expect_identical(sum(run$value$table$message %in%
    "Fit did not return a comparable unpenalized Laplace likelihood."), refits)
})

test_that("one candidate left out for another reason is counted in the singular", {
  table <- data.frame(tip = 1:5, status = c("ok", "error", "nonconverged", "diagnostic_failure", "incomparable"),
                      message = c(NA, "a", "b", "c", NA))
  warned <- tryCatch(.lv_warn_incomplete_grid(table["tip"], table, rep(FALSE, 5L), 1L), warning = identity)
  expect_s3_class(warned, "gllvmTMB_select_lv_provisional")
  expect_match(gsub("\\s+", " ", conditionMessage(warned)), "1 more candidate was left out", fixed = TRUE)
})

test_that("the binomial screen gives a short reason and points to the trait", {
  screen <- "Binomial prevalence, loading and saturation screen did not pass."
  run <- search_grid(data.frame(tip = 1:3), function(ranks) {
    row <- ok_row(ranks)
    if (ranks$tip > 1L) row$diagnostic <- paste(screen, strrep("long detail ", 30L), "trait", ranks$tip)
    row
  })
  expect_match(run$text, paste("tip = 2; tip = 3: the check for extreme prevalence, loadings or fitted",
                               "probabilities did not pass. The message column of the table names the trait."), fixed = TRUE)
  expect_no_match(run$text, "long detail")
  expect_true(all(startsWith(run$value$table$message[2:3], screen)))
})

test_that("a refitted Poisson candidate can be compared when the refit is off", {
  skip_on_cran()
  skip_if_not_installed("tidyr")
  set.seed(6L)
  n <- 40L
  p <- 4L
  loadings <- matrix(rnorm(p, 0, 2.5), p)
  y <- matrix(rpois(n * p, exp(tcrossprod(matrix(rnorm(n), n), loadings) - 1.5)), n,
              dimnames = list(NULL, paste0("t", 1:p)))
  search <- function(refit) {
    suppressMessages(search_warnings(
      select_lv(traits(t1, t2, t3, t4) ~ 1 + latent(0 + trait | site, unique = FALSE),
                data.frame(site = factor(1:n), y), unit = "site", ranks = list(tip = 1:2),
                criterion = "bic", family = poisson(),
                control = gllvmTMBcontrol(se = FALSE, laplace_auto_refit = refit))
    ))
  }
  run <- search(TRUE)
  skip_if(!any(grepl("automatically refitted", run$text, fixed = TRUE)),
          "No candidate was refitted by quadrature on this platform.")
  expect_length(run$conditions, 1L)
  expect_match(run$text, "which with binary responses can then fail the loading check", fixed = TRUE)
  plain <- search(FALSE)
  expect_identical(plain$value$table$status, c("ok", "ok"))
  expect_false(any(vapply(plain$conditions, inherits, logical(1L), what = c(provisional_class, none_class))))
})
