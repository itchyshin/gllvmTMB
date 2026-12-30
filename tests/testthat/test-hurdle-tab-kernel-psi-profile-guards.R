testthat::test_that("hurdle constructors retain their fixed family specifications", {
  poisson <- gllvmTMB::hurdle_poisson()
  nb2 <- gllvmTMB::hurdle_nbinom2()
  testthat::expect_identical(formals(gllvmTMB::hurdle_poisson), NULL)
  testthat::expect_identical(formals(gllvmTMB::hurdle_nbinom2), NULL)
  testthat::expect_identical(class(poisson), c("gllvmTMB_hurdle_poisson_family", "family"))
  testthat::expect_identical(class(nb2), c("gllvmTMB_hurdle_nbinom2_family", "family"))
  testthat::expect_identical(poisson$family, "hurdle_poisson")
  testthat::expect_identical(nb2$family, "hurdle_nbinom2")
  for (family in list(poisson, nb2)) {
    testthat::expect_identical(family$link, c("logit", "log"))
    testthat::expect_true(gllvmTMB:::.lv_is_hurdle_rank_family(family))
    testthat::expect_false(gllvmTMB:::.lv_hurdle_is_beta(family))
  }
  testthat::expect_false(gllvmTMB:::.lv_hurdle_is_nb2(poisson))
  testthat::expect_true(gllvmTMB:::.lv_hurdle_is_nb2(nb2))
  testthat::expect_identical(gllvmTMB:::.lv_hurdle_label(poisson), "Hurdle Poisson")
  testthat::expect_identical(gllvmTMB:::.lv_hurdle_label(nb2), "Hurdle NB2")
  testthat::expect_error(gllvmTMB::hurdle_poisson(link = "log"), "unused argument")
  testthat::expect_error(gllvmTMB::hurdle_nbinom2(link = NULL), "unused argument")
})

testthat::test_that("hurdle predicates reject malformed inputs without partial matching", {
  rank_family <- gllvmTMB:::.lv_is_hurdle_rank_family
  nb2 <- gllvmTMB:::.lv_hurdle_is_nb2
  beta <- gllvmTMB:::.lv_hurdle_is_beta
  label <- gllvmTMB:::.lv_hurdle_label
  testthat::expect_false(rank_family())
  testthat::expect_false(nb2())
  testthat::expect_false(beta())
  testthat::expect_error(label(), "supported hurdle family")
  bad <- list(NULL, NA, NaN, Inf, numeric(), "hurdle_poisson", list(),
              stats::poisson(), structure(1, class = "family"),
              structure(list(), class = c("gllvmTMB_hurdle_nbinom2_family", "family")),
              structure(list(family = "hurdle_poisson", link = c("logit", "log")),
                        class = "gllvmTMB_hurdle_poisson_family"))
  for (x in bad) {
    testthat::expect_false(rank_family(x))
    testthat::expect_false(nb2(x))
    testthat::expect_false(beta(x))
    testthat::expect_error(label(x), "supported hurdle family")
  }
  for (link in list(NULL, NA_character_, character(), "log", c("log", "logit"),
                    c("logit", NA_character_), list("logit", "log"))) {
    x <- gllvmTMB::hurdle_nbinom2()
    x$link <- link
    testthat::expect_false(rank_family(x))
    testthat::expect_false(nb2(x))
  }
  x <- gllvmTMB::hurdle_poisson()
  x$family <- "hurdle_nbinom2"
  testthat::expect_false(rank_family(x))
  x <- gllvmTMB::hurdle_nbinom2()
  class(x) <- c("gllvmTMB_hurdle_poisson_family", class(x))
  testthat::expect_false(rank_family(x))
  x <- structure(list(family = c("binomial", "Beta"), delta = TRUE), class = "family")
  testthat::expect_true(beta(x))
  x$delta <- c(enabled = TRUE)
  testthat::expect_true(beta(x))
  testthat::expect_false(rank_family(x))
  testthat::expect_identical(label(x), "Hurdle Beta")
  for (delta in list(NULL, FALSE, NA, 1, "TRUE", c(TRUE, TRUE))) {
    x$delta <- delta
    testthat::expect_false(beta(x))
  }
  x <- structure(list(family_name = c("binomial", "Beta"), delta_flag = TRUE), class = "family")
  testthat::expect_false(beta(x))
})

testthat::test_that("occurrence summaries validate measured cells and retain the Bernoulli likelihood", {
  occurrence <- gllvmTMB:::.lv_hurdle_occurrence
  y <- cbind(a = c(0, 2, NA, 1), b = c(0, 0, 3, 2))
  out <- occurrence(y, "Hurdle Poisson")
  for (sparse in c(FALSE, TRUE)) {
    testthat::expect_equal(occurrence(Matrix::Matrix(y, sparse = sparse), "Hurdle Poisson"), out)
  }
  testthat::expect_identical(out$trait, c("a", "b"))
  testthat::expect_equal(out$measured, c(3, 4))
  testthat::expect_equal(out$positive, c(2, 2))
  testthat::expect_equal(out$probability, c(2 / 3, 1 / 2))
  testthat::expect_equal(out$logit, stats::qlogis(c(2 / 3, 1 / 2)))
  testthat::expect_equal(out$loglik, c(2 * log(2 / 3) + log(1 / 3), 4 * log(0.5)))
  prop <- occurrence(cbind(a = c(0, 0.2, NA, 0.5)), "Hurdle Beta", FALSE)
  testthat::expect_equal(prop$probability, 2 / 3)
  testthat::expect_equal(occurrence(cbind(a = c(0, 0.2, NaN, 0.5)), "Hurdle Beta", FALSE), prop)
  for (x in list(NULL, numeric(), 1:3, matrix(numeric(), 0, 2), matrix("x"),
                 matrix(c(0, Inf)), matrix(c(0, -1)),
                 matrix(c(0, 1.5)))) {
    testthat::expect_error(occurrence(x, "Hurdle Poisson"), "responses")
  }
  testthat::expect_error(occurrence(y, "Hurdle Beta", FALSE), "responses")
  for (x in list(NULL, "", " ", NA_character_, 1, c("a", "b"))) {
    testthat::expect_error(occurrence(y, x), "label")
  }
  for (x in list(NULL, NA, 1, "TRUE", c(TRUE, FALSE))) {
    testthat::expect_error(occurrence(y, "Hurdle Poisson", x), "count")
  }
  testthat::expect_error(occurrence(cbind(a = c(0, 0)), "Hurdle Poisson"),
                         "requires zeros and positive counts for every trait")
  testthat::expect_error(occurrence(cbind(a = c(NA_real_, NA_real_)), "Hurdle Beta", FALSE),
                         "requires zeros and positive proportions for every trait")
  testthat::expect_error(occurrence(cbind(a = c(0, 1)), "Hurdle NB2"),
                         "requires a count above one for every trait")
})

testthat::test_that("hurdle fit assembly checks positive component retention", {
  assemble <- gllvmTMB:::.lv_hurdle_fit
  extract <- gllvmTMB:::.lv_hurdle_positive_fit
  y <- cbind(a = c(0, 2, 3, NA))
  occurrence <- gllvmTMB:::.lv_hurdle_occurrence(y, "Hurdle Poisson")
  positive <- stats::lm(z ~ 1, data = data.frame(z = c(2, 3)))
  for (family in list(gllvmTMB::hurdle_poisson(), gllvmTMB::hurdle_nbinom2())) {
    fit <- assemble(family, positive, occurrence, y, c(1, 1, 2, 3))
    testthat::expect_identical(extract(fit), positive)
    testthat::expect_identical(stats::family(fit), family)
    testthat::expect_equal(stats::nobs(fit), 3)
    testthat::expect_equal(fit$n_groups, 2)
    testthat::expect_equal(as.numeric(stats::logLik(fit)),
                           as.numeric(stats::logLik(positive)) + sum(occurrence$loglik))
  }
  beta <- structure(list(family = c("binomial", "Beta"), delta = TRUE), class = "family")
  beta_fit <- assemble(beta, positive, occurrence, y / 4, c(1, 1, 2, 3))
  testthat::expect_s3_class(beta_fit, "gllvmTMB_hurdle_beta")
  testthat::expect_identical(extract(beta_fit), positive)
  testthat::expect_identical(beta_fit$positive_observed, !is.na(y) & y > 0)
  testthat::expect_error(assemble(NULL, positive, occurrence, y, 1:4), "supported hurdle family")
  testthat::expect_error(assemble(gllvmTMB::hurdle_poisson(), NULL, occurrence, y, 1:4),
                         "count fit did not retain the expected number")
  testthat::expect_error(assemble(beta, positive, occurrence, cbind(a = c(0, 0.5)), 1:2),
                         "Beta fit did not retain the expected number")
  for (x in list(NULL, 1, NA, "fit", list(), list(count_fit = 2),
                 structure(list(count_fit = positive), class = "gllvmTMB_hurdle_beta"))) {
    testthat::expect_error(extract(x), "positive component")
  }
})

testthat::test_that("TAB constructors validate cutoffs and supported links", {
  validate <- gllvmTMB:::.validate_tab_delta
  testthat::expect_error(validate(), "delta")
  testthat::expect_error(gllvmTMB::tab(), "delta")
  testthat::expect_error(gllvmTMB::zi_tab(), "delta")
  for (delta in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, -0.1, 0, 0.5, 1,
                     c(0.1, 0.2), "0.1", TRUE, list(0.1), matrix(0.1))) {
    testthat::expect_error(validate(delta), "strictly between 0 and 0.5")
  }
  for (delta in c(1e-8, 0.025, 0.499999)) {
    testthat::expect_null(validate(delta))
  }
  for (constructor in list(gllvmTMB::tab, gllvmTMB::zi_tab, gllvmTMB::zitab)) {
    family <- constructor(0.025)
    testthat::expect_s3_class(family, "family")
    testthat::expect_identical(family$link, "logit")
    testthat::expect_identical(family$delta, 0.025)
    testthat::expect_identical(constructor(0.025, "logit")$link, "logit")
    testthat::expect_error(constructor(0), "delta")
    for (link in list(NULL, character(), NA_character_, "", "probit", "log", 1,
                      FALSE, c("logit", "logit"), list("logit"), matrix("logit"))) {
      testthat::expect_error(constructor(0.025, link), "link")
    }
  }
  testthat::expect_identical(gllvmTMB::tab(0.1)$family, "tab")
  testthat::expect_identical(gllvmTMB::zi_tab(0.1)$family, "zitab")
  testthat::expect_identical(gllvmTMB::zitab, gllvmTMB::zi_tab)
})

testthat::test_that("recorded TAB means retain symmetry and the beta first moment", {
  recorded <- gllvmTMB:::.tab_recorded_mean
  for (x in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, "1", TRUE,
                 c(0, NA_real_), list(1), matrix(1))) {
    testthat::expect_error(recorded(x, 10, 0.1), "eta")
    testthat::expect_error(recorded(0, x, 0.1), "phi")
  }
  testthat::expect_error(recorded(0, 0, 0.1), "phi")
  testthat::expect_error(recorded(0, -1, 0.1), "phi")
  testthat::expect_error(recorded(0, 10, 0.5), "delta")
  testthat::expect_error(recorded(0, 10), "delta")
  testthat::expect_error(recorded(phi = 10, delta = 0.1), "eta")
  testthat::expect_error(recorded(0, delta = 0.1), "phi")
  testthat::expect_equal(recorded(0, 2, 0.1), 0.5, tolerance = 1e-12)
  testthat::expect_equal(recorded(c(-1, 1), 8, 0.1),
                         c(recorded(-1, 8, 0.1), recorded(1, 8, 0.1)))
  testthat::expect_equal(recorded(1, c(2, 8), 0.1),
                         c(recorded(1, 2, 0.1), recorded(1, 8, 0.1)))
  testthat::expect_equal(recorded(-1000, 10, 0.1), 0)
  testthat::expect_equal(recorded(1000, 10, 0.1), 1)
  for (eta in c(-3, -0.5, 0.5, 3)) {
    mu <- stats::plogis(eta)
    a <- 8 * mu
    b <- 8 * (1 - mu)
    expected <- stats::integrate(function(x) x * stats::dbeta(x, a, b),
                                 0.1, 0.9, rel.tol = 1e-10)$value +
      stats::pbeta(0.9, a, b, lower.tail = FALSE)
    testthat::expect_equal(recorded(eta, 8, 0.1), expected, tolerance = 1e-9)
    testthat::expect_equal(recorded(eta, 8, 0.1) + recorded(-eta, 8, 0.1),
                           1, tolerance = 1e-10)
  }
})

testthat::test_that("Psi search validates scalar controls before evaluating candidates", {
  limit <- gllvmTMB:::.psi_profile_limit
  evaluate <- function(x) (x - 1)^2
  bad <- list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, "1", TRUE, c(1, 2), matrix(1))
  for (x in bad) {
    testthat::expect_error(limit(x, 1, evaluate, 1), "estimate")
    testthat::expect_error(limit(1, x, evaluate, 1), "direction")
    testthat::expect_error(limit(1, 1, evaluate, x), "cutoff")
    testthat::expect_error(limit(1, 1, evaluate, 1, x), "budget")
  }
  testthat::expect_error(limit(-1, 1, evaluate, 1), "estimate")
  for (x in c(-2, 0, 0.5, 2)) {
    testthat::expect_error(limit(1, x, evaluate, 1), "direction")
  }
  for (x in list(NULL, 1, "function", list())) {
    testthat::expect_error(limit(1, 1, x, 1), "evaluate")
  }
  for (x in c(-1, 0)) testthat::expect_error(limit(1, 1, evaluate, x), "cutoff")
  for (x in c(-1, 0.5, .Machine$integer.max)) {
    testthat::expect_error(limit(1, 1, evaluate, 1, x), "budget")
  }
  testthat::expect_error(limit(direction = 1, evaluate = evaluate, cutoff = 1), "estimate")
  testthat::expect_error(limit(1, evaluate = evaluate, cutoff = 1), "direction")
  testthat::expect_error(limit(1, 1, cutoff = 1), "evaluate")
  testthat::expect_error(limit(1, 1, evaluate), "cutoff")
})

testthat::test_that("Psi search retains crossing, boundary and failure statuses", {
  limit <- gllvmTMB:::.psi_profile_limit
  evaluate <- function(x) 100 * (x - 1)^2
  for (direction in c(-1, 1)) {
    result <- limit(c(psi = 1), direction, evaluate, 1, 30L)
    testthat::expect_identical(result$status, "crossing")
    testthat::expect_equal(result$value, 1 + direction * 0.1, tolerance = 0.002)
  }
  testthat::expect_identical(limit(0, -1, evaluate, 1), list(value = 0, status = "zero_boundary"))
  testthat::expect_identical(limit(0.01, -1, function(x) 0, 1)$status, "zero_boundary")
  calls <- 0L
  flat <- function(x) {
    calls <<- calls + 1L
    0
  }
  testthat::expect_identical(limit(1, 1, flat, 1, 0L)$status, "unresolved")
  testthat::expect_identical(calls, 0L)
  testthat::expect_identical(limit(1, 1, flat, 1, 3L)$status, "unresolved")
  testthat::expect_identical(calls, 3L)
  for (x in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, "1", TRUE, c(1, 2), list(1))) {
    result <- limit(1, 1, function(value) x, 1)
    testthat::expect_identical(result, list(value = NA_real_, status = "optimizer_failure"))
  }
})

psi_guard_fixture <- function() {
  target <- stats::setNames(c(0.2, 0.3, 0.4, 0.5), rep("psi_kernel_variance", 4L))
  list(
    tmb_data = list(use_exact_pair_marginal = 1L, trait_names = c("a", "b")),
    kernel_levels = data.frame(name = c("first", "second")),
    data = data.frame(trait = factor(c("a", "b"))),
    trait_col = "trait",
    opt = list(par = target, convergence = 0L, objective = 0),
    tmb_obj = list(
      par = target,
      fn = function(p) 500 * sum((p - target)^2),
      gr = function(p) 1000 * (p - target)
    )
  )
}

testthat::test_that("Psi profile rejects invalid confidence levels and unsupported objects", {
  profile <- gllvmTMB:::.confint_named_kernel_psi_profile
  fit <- psi_guard_fixture()
  for (x in list(NULL, numeric(), NA_real_, NaN, Inf, -Inf, 0, 1, -0.1, 1.1,
                 "0.95", TRUE, c(0.9, 0.95), matrix(0.95))) {
    testthat::expect_error(profile(fit, x, "first", "a"), "level")
  }
  testthat::expect_error(profile(fit, kernel = "first", trait = "a"), "level")
  for (x in list(NULL, NA, 1, "fit", list(), list(tmb_data = 1))) {
    testthat::expect_error(profile(x, 0.95, "first", "a"),
                           class = "gllvmTMB_kernel_derived_interval_unsupported")
  }
  for (x in list(NULL, NA, NaN, Inf, 0, 1.5, "1", c(1, 1), matrix(1))) {
    fit$tmb_data$use_exact_pair_marginal <- x
    testthat::expect_error(profile(fit, 0.95, "first", "a"),
                           class = "gllvmTMB_kernel_derived_interval_unsupported")
  }
})

testthat::test_that("Psi profile validates fitted names and kernel-trait selectors", {
  profile <- gllvmTMB:::.confint_named_kernel_psi_profile
  fit <- psi_guard_fixture()
  for (x in list(NULL, character(), NA_character_, "", "unknown", 1L, TRUE,
                 c("first", "second"), matrix("first"), factor("first"))) {
    testthat::expect_error(profile(fit, 0.95, x, "a"), "one valid kernel and trait")
    testthat::expect_error(profile(fit, 0.95, "first", x), "one valid kernel and trait")
  }
  testthat::expect_error(profile(fit, 0.95, "first", matrix("a")), "one valid kernel and trait")
  for (x in list(NULL, 1, list(name = "first"), list(name = c("first", "first")),
                 list(name = c("first", NA_character_)), list(name = c("first", " ")),
                 list(name = 1:2), list(name = list("first", "second")))) {
    broken <- fit
    broken$kernel_levels <- x
    testthat::expect_error(profile(broken, 0.95, "first", "a"), "one valid kernel and trait")
  }
  for (x in list(c("b", "a"), c("a", "a"), c("a", NA_character_), 1:2, list("a", "b"))) {
    broken <- fit
    broken$tmb_data$trait_names <- x
    testthat::expect_error(profile(broken, 0.95, "first", "a"), "one valid kernel and trait")
  }
  broken <- fit
  broken$data <- NULL
  broken$tmb_data$trait_names <- NULL
  testthat::expect_error(profile(broken, 0.95, "first", "a"), "one valid kernel and trait")
})

testthat::test_that("Psi objective and stationarity guards fail before profiling", {
  profile <- gllvmTMB:::.confint_named_kernel_psi_profile
  fit <- psi_guard_fixture()
  check_block <- function(x) {
    testthat::expect_error(profile(x, 0.95, "first", "a"), "ordered direct Psi block")
  }
  check_point <- function(x) {
    testthat::expect_error(profile(x, 0.95, "first", "a"), "projected-gradient check")
  }
  for (x in list(NULL, 1, "invalid", list())) {
    broken <- fit
    broken$opt <- x
    check_block(broken)
    broken <- fit
    broken$tmb_obj <- x
    check_block(broken)
  }
  for (x in list(NULL, NA_real_, NaN, Inf, 1, "0", c(0, 0))) {
    broken <- fit
    broken$opt$convergence <- x
    check_block(broken)
  }
  for (x in list(NA_real_, NaN, Inf, -Inf, -1)) {
    broken <- fit
    broken$opt$par[1] <- x
    check_block(broken)
  }
  broken <- fit
  broken$opt$par <- as.list(broken$opt$par)
  check_block(broken)
  broken <- fit
  names(broken$opt$par)[1] <- "wrong"
  check_block(broken)
  broken <- fit
  names(broken$tmb_obj$par)[1] <- "wrong"
  check_block(broken)
  for (field in c("fn", "gr")) {
    broken <- fit
    broken$tmb_obj[[field]] <- NULL
    check_block(broken)
  }
  for (x in list(NULL, NA_real_, NaN, Inf, "0", c(0, 0), 1)) {
    broken <- fit
    broken$opt$objective <- x
    check_point(broken)
  }
  for (x in list(NULL, NA_real_, Inf, "0", c(0, 0))) {
    broken <- fit
    broken$tmb_obj$fn <- function(p) x
    check_point(broken)
  }
  for (x in list(NULL, numeric(), rep(NA_real_, 4), rep(Inf, 4), rep("0", 4), rep(1, 4))) {
    broken <- fit
    broken$tmb_obj$gr <- function(p) x
    check_point(broken)
  }
  broken <- fit
  broken$opt$par[1] <- 0
  broken$tmb_obj$fn <- function(p) 0
  broken$tmb_obj$gr <- function(p) c(-1e-5, 0, 0, 0)
  check_point(broken)
})

testthat::test_that("quadratic Psi profiles select the correct kernel-major parameter", {
  profile <- gllvmTMB:::.confint_named_kernel_psi_profile
  fit <- psi_guard_fixture()
  out <- profile(fit, 0.95, "second", "a")
  testthat::expect_s3_class(out, "data.frame")
  testthat::expect_identical(names(out), c("kernel", "trait", "estimate", "lower", "upper",
                                         "method", "lower_status", "upper_status"))
  testthat::expect_identical(out$kernel, "second")
  testthat::expect_identical(out$trait, "a")
  testthat::expect_identical(out$method, "profile")
  testthat::expect_equal(out$estimate, 0.4)
  testthat::expect_identical(out$lower_status, "crossing")
  testthat::expect_identical(out$upper_status, "crossing")
  radius <- sqrt(stats::qchisq(0.95, 1) / 1000)
  testthat::expect_equal(out$lower, 0.4 - radius, tolerance = 0.001)
  testthat::expect_equal(out$upper, 0.4 + radius, tolerance = 0.001)
  fit$data <- NULL
  fit$trait_col <- NULL
  fit$tmb_data$use_exact_pair_marginal <- TRUE
  out <- profile(fit, 0.9, "first", "b")
  testthat::expect_equal(out$estimate, 0.3)
  testthat::expect_true(out$lower < out$estimate && out$upper > out$estimate)
})
