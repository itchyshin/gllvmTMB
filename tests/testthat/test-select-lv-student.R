test_that("structured Student-t selection validates degrees of freedom and responses", {
  f <- traits(y1, y2) ~ latent(0 + trait | species)
  data <- data.frame(species = letters[1:3], y1 = c(NA, -1, 2), y2 = c(1, -2, 0))
  fixed <- suppressMessages(student(df = 7))
  run <- function(data, family = fixed, criterion = "bic", rank = 3L, ...) {
    select_lv(f, data, unit = "species", ranks = list(tip = rank),
              criterion = criterion, family = family, ...)
  }
  expect_error(run(data, suppressMessages(student())), "Invalid candidate rank vector")
  for (bad_df in list(Inf, 1, "7", c(5, 7))) {
    malformed <- fixed
    malformed$df <- bad_df
    expect_error(run(data, malformed), "supply one finite number")
  }
  expect_error(run(data, suppressMessages(student(link = "log", df = 7))), "Student-t identity")
  expect_error(run(data, criterion = "blocked_cv", rank = 0L),
               "Student-t blocked CV currently requires trait intercepts")
  expect_error(run(data, known_sigma_eps = 0.1), "Student-t rank selection cannot use known_sigma_eps")
  expect_error(run(transform(data, y2 = c(1, Inf, 0))), "finite observed values")
  expect_error(run(transform(data, y2 = as.character(y2))), "must be numeric")
})

test_that("Student-t joint scores retain signed and numerically resolved curvature", {
  df <- 7
  y <- c(sqrt(3 * df), -sqrt(3 * df))
  weight <- -(df + 1) / (8 * df)
  evaluate <- function(gap) {
    covariance <- matrix((1 - gap) / (-2 * weight), 2L, 2L)
    .lv_student_laplace(y, c(0, 0), covariance, c(1, 1), rep(df, 2))
  }
  expect_equal(evaluate(1e-4), sum(stats::dt(y, df, log = TRUE)) - log(1e-4) / 2, tolerance = 1e-10)
  expect_error(evaluate(1e-12), "conditional precision.*numerically unresolved")
  expect_error(.lv_student_laplace(c(-20, 20), c(0, 0), matrix(30, 2L, 2L), c(1, 1), c(4, 4)),
               "residual probe found a higher conditional log joint")

  # The held block is independent of the training block at zero group correlation.
  y <- c(0.2, -0.7, 1.3, 0.25, 2.7)
  mean <- rep(0, length(y))
  scale <- rep(c(0.75, 0.55), c(3L, 2L))
  dfs <- rep(c(4, 5), c(3L, 2L))
  loading <- rbind(cbind(rep(0.7, 3L), 0), cbind(0, rep(0.8, 2L)))
  cov <- tcrossprod(loading)
  evaluate <- function(i) .lv_student_laplace(y[i], mean[i], cov[i, i], scale[i], dfs[i])
  expect_equal(evaluate(1:5) - evaluate(1:3), evaluate(4:5), tolerance = 1e-10)
})

test_that("Student-t selection keeps failed training folds and withholds a winner", {
  labels <- letters[1:4]
  species <- factor(rep(labels, each = 2L))
  kernel <- 0.4^abs(outer(seq_along(labels), seq_along(labels), "-"))
  dimnames(kernel) <- list(labels, labels)
  data <- data.frame(species, y1 = rep(c(1, 2), each = 4L), y2 = seq_along(species))
  f <- traits(y1, y2) ~ 1 + phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(folds) suppressMessages(select_lv(
    f, data, unit = "species", cluster = "species", ranks = list(phy = 0L, tip = 0L),
    criterion = "blocked_cv", folds = folds, family = student(), control = gllvmTMBcontrol(se = FALSE)
  ))
  expect_error(run(rep(1:2, 4L)), "Assign every row of a unit group to the same fold")
  selected <- run(rep(1:2, each = 4L))
  expect_false(selected$complete)
  expect_null(selected$winner)
  expect_null(selected$selected_fit)
  expect_equal(nrow(selected$folds), 2L)
  expect_true(all(is.na(selected$folds$log_score)))
  expect_true(all(grepl("nonconstant measured response for every trait", selected$folds$message)))
})

test_that("Student-t blocked CV scores measured cells and audits training support", {
  data <- read.csv(system.file("extdata", "structured-rank-student-responses.csv", package = "gllvmTMB"))
  kernel <- as.matrix(read.csv(system.file("extdata", "structured-rank-student-kernel.csv",
                                           package = "gllvmTMB"), check.names = FALSE))
  labels <- unique(data$group)
  dimnames(kernel) <- rep(list(as.character(labels)), 2L)
  data$species <- factor(data$group, levels = labels)
  folds <- (data$group - 1L) %/% 6L + 1L
  for (fold in unique(folds)) {
    rows <- which(folds == fold)
    data$t1[rows[1L]] <- data$t3[rows[2L]] <- NA_real_
  }
  f <- traits(t1, t2, t3) ~ 1 +
    phylo_latent(0 + trait | species, vcv = kernel, unique = TRUE) +
    latent(0 + trait | species, unique = TRUE)
  run <- function(data) suppressMessages(select_lv(
    f, data, unit = "species", cluster = "species", ranks = list(phy = 0L, tip = 0L),
    criterion = "blocked_cv", folds = folds, family = student(df = 7),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  set.seed(121412)
  result <- run(data)
  expect_true(result$complete, info = paste(result$folds$message, collapse = "; "))
  expect_equal(result$folds$n_train, rep(426L, 4L))
  expect_equal(result$folds$n_held, rep(142L, 4L))
  expect_equal(result$folds$groups_train, rep(18L, 4L))
  expect_equal(result$folds$groups_held, rep(6L, 4L))
  expect_equal(result$table$blocked_cv, -sum(result$folds$log_score))
  expect_equal(nobs(result$selected_fit), 568L)

  data$t1[!is.na(data$t1)] <- 0
  failed <- run(data)
  expect_false(failed$complete)
  expect_null(failed$winner)
  expect_null(failed$selected_fit)
  expect_equal(failed$folds$n_held, rep(142L, 4L))
  expect_true(all(grepl("nonconstant measured response for every trait", failed$folds$message)))
})

test_that("estimated Student-t ranks audit one df per trait and the Gaussian limit", {
  trait <- c("y1", "y2")
  scale <- c(0.4, 0.6)
  df <- c(3, 12)
  report <- list(sigma_student = scale, df_student = df)
  fitted <- c(stats::setNames(log(scale), rep("log_sigma_student", 2)),
              stats::setNames(log(df - 1), rep("log_df_student", 2)))
  expect_null(.lv_student_rank_diagnostic(report, fitted, trait, NULL))
  expect_match(.lv_student_rank_diagnostic(report, fitted[-4L], trait, NULL), "one estimated degree")
  expect_match(.lv_student_rank_diagnostic(modifyList(report, list(df_student = c(3, 13))),
                                           fitted, trait, NULL), "one estimated degree")
  report$df_student[2L] <- 1000
  fitted[4L] <- log(999)
  expect_match(.lv_student_rank_diagnostic(report, fitted, trait, NULL), "Gaussian-limit diagnostic.*y2")
})

test_that("structured Student-t candidates retain their scale and fixed df contract", {
  report <- list(sigma_student = c(0.4, 0.6), df_student = c(7, 7))
  fitted <- c(log_sigma_student = log(0.4), log_sigma_student = log(0.6))
  expect_null(.lv_student_rank_diagnostic(report, fitted, c("y1", "y2"), 7))
  expect_null(.lv_student_rank_diagnostic(report, fitted, c("y1", "y2"), c(nu = 7)))
  expect_match(.lv_student_rank_diagnostic(report, fitted[1L], c("y1", "y2"), 7), "one estimated scale")
  expect_match(.lv_student_rank_diagnostic(report, c(fitted, log_df_student = log(6)), c("y1", "y2"), 7),
               "fixed degrees of freedom")
  for (scale in list(c(0.4, Inf), c(0.4, 0), c(0.4, 0.7))) {
    invalid <- modifyList(report, list(sigma_student = scale))
    expect_match(.lv_student_rank_diagnostic(invalid, fitted, c("y1", "y2"), 7), "finite positive scale matching")
  }
  for (df in list(c(7, 1), c(7, NA), c(7, Inf), c(7, 5), 7)) {
    invalid <- modifyList(report, list(df_student = df))
    expect_match(.lv_student_rank_diagnostic(invalid, fitted, c("y1", "y2"), 7), "fixed degrees of freedom")
  }
})

test_that("public Student-t rank scores use the observed cells and retain fitted trait scales", {
  skip_if_not_installed("tidyr")
  set.seed(181)
  n <- 24L
  group <- rep(seq_len(n), each = 2L)
  means <- tcrossprod(rnorm(n), c(0.6, -0.45, 0.35))
  response <- means[group, ] + matrix(rt(length(group) * 3L, df = 7), ncol = 3L) * 0.4
  colnames(response) <- c("first", "second", "third")
  data <- data.frame(species = factor(group), response)
  data$first[2L] <- NA_real_
  data$second[3L] <- NA_real_
  f <- traits(first, second, third) ~ 1 + latent(0 + trait | species, unique = TRUE)
  run <- function(ranks, criterion, response) suppressMessages(select_lv(
    f, data, unit = "species", cluster = "species", ranks = list(tip = ranks),
    criterion = criterion, family = student(df = 7), missing = miss_control(response = response),
    control = gllvmTMBcontrol(se = FALSE)
  ))
  dropped <- run(0:1, "bic", "drop")
  table <- dropped$table
  expect_true(dropped$complete, info = paste(table$message, collapse = "; "))
  expect_equal(table$nobs, rep(length(response) - 2L, 2L))
  expect_equal(table$npar, c(9, 12))
  expect_equal(table$aic, -2 * table$loglik + 2 * table$npar)
  expect_equal(table$bic, -2 * table$loglik + log(length(response) - 2L) * table$npar)
  expect_equal(table$bic_sites, -2 * table$loglik + log(n) * table$npar)
  expect_equal(dropped$winner, which.min(table$bic))
  fit <- dropped$selected_fit
  expect_s3_class(fit, "gllvmTMB_multi")
  expect_equal(fit$report$df_student, rep(7, 3L))
  expect_length(fit$report$sigma_student, 3L)
  expect_true(all(is.finite(fit$report$sigma_student) & fit$report$sigma_student > 0))
  expect_false("log_df_student" %in% names(fit$opt$par))

  included <- run(dropped$selected_ranks$tip, "bic_sites", "include")
  expect_true(included$complete, info = paste(included$table$message, collapse = "; "))
  expect_identical(included$criterion, "bic_sites")
  expect_equal(included$table$nobs, length(response) - 2L)
  expect_equal(included$table$loglik, table$loglik[dropped$winner], tolerance = 1e-6)
})
